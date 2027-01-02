#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CHART_DIR="$ROOT_DIR/charts/watchdogs"
TMP_DIR="${TMPDIR:-/tmp}/watchdogs-static-$$"
trap 'rm -rf "$TMP_DIR"' EXIT
mkdir -p "$TMP_DIR"

python3 -m venv "$TMP_DIR/venv"
"$TMP_DIR/venv/bin/pip" install --quiet -r "$ROOT_DIR/src/watchdogs/controller/requirements.txt"

helm lint "$CHART_DIR"
helm template watchdogs "$CHART_DIR" -n watchdogs > "$TMP_DIR/default.yaml"
helm template watchdogs "$CHART_DIR" -n watchdogs \
  --set vault.scheme=https \
  --set vault.tls.enabled=true \
  --set vault.tls.caSecretName=watchdogs-vault-ca \
  --set keyProvider.url=https://keys.example.invalid \
  --set keyProvider.tokenSecretName=provider-token \
  --set keyProvider.tokenKey=access-token \
  --set keyProvider.caSecretName=provider-ca \
  --set keyProvider.caKey=provider-ca.crt \
  --set metrics.serviceMonitor.enabled=true \
  --set metrics.serviceMonitor.interval=30s > "$TMP_DIR/full.yaml"

grep -q 'kind: Deployment' "$TMP_DIR/default.yaml"
grep -q 'kind: Role' "$TMP_DIR/default.yaml"
grep -q 'kind: RoleBinding' "$TMP_DIR/default.yaml"
grep -q 'kind: ClusterRole' "$TMP_DIR/default.yaml"
grep -q 'kind: ClusterRoleBinding' "$TMP_DIR/default.yaml"
grep -q 'kind: Service' "$TMP_DIR/default.yaml"
grep -q 'type: ClusterIP' "$TMP_DIR/default.yaml"
grep -q 'kind: ServiceMonitor' "$TMP_DIR/full.yaml"
grep -q 'value: /var/run/watchdogs/key-provider/access-token' "$TMP_DIR/full.yaml"
grep -q 'path: access-token' "$TMP_DIR/full.yaml"
grep -q 'value: /var/run/watchdogs/key-provider-ca/provider-ca.crt' "$TMP_DIR/full.yaml"
grep -q 'path: provider-ca.crt' "$TMP_DIR/full.yaml"
grep -q 'VAULT_CA_FILE' "$TMP_DIR/full.yaml"

if grep -Eq 'VAULT_UNSEAL_KEY|VAULT_ROOT_TOKEN|unseal_keys|root_token|secretRef:' "$TMP_DIR"/*.yaml; then
  echo 'FAIL: rendered manifests contain raw Vault key/token input' >&2
  exit 1
fi

export PYTHONPYCACHEPREFIX="$TMP_DIR/pycache"
python3 -m py_compile "$ROOT_DIR/src/watchdogs/controller/app.py" \
  "$ROOT_DIR/src/watchdogs/controller/provider.py" \
  "$ROOT_DIR/src/watchdogs/controller/transit.py"
"$TMP_DIR/venv/bin/python" "$ROOT_DIR/test/test/transit_contract.py"
for script in "$ROOT_DIR"/test/test/*.sh "$ROOT_DIR"/test/k8s/scripts/*.sh; do
  bash -n "$script"
done

echo 'PASS static Helm, security contract, Python, and shell gates'
