#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CHART_DIR="$ROOT_DIR/charts/watchdogs"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/watchdogs-3workload.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

helm lint "$CHART_DIR"
helm template watchdogs "$CHART_DIR" --namespace watchdogs > "$TMP_DIR/rendered.yaml"

rendered="$TMP_DIR/rendered.yaml"
for role in api controller worker; do
  grep -q "name: watchdogs-$role" "$rendered"
  grep -q "value: \"$role\"" "$rendered"
done

[[ "$(grep -c '^kind: Deployment$' "$rendered")" -eq 3 ]]
grep -q 'replicas: 1' "$rendered"
grep -q 'replicas: 2' "$rendered"
grep -q 'kind: Service' "$rendered"
grep -Fq 'resources: ["leases"]' "$rendered"

if grep -Eq 'VAULT_UNSEAL_KEY|VAULT_ROOT_TOKEN|unseal_keys|root_token|secretRef:' "$rendered"; then
  echo 'FAIL 3-workload render contains raw Vault key/token input' >&2
  exit 1
fi

echo 'PASS chart renders api/controller/worker deployments'
echo 'PASS chart renders default replicas api=1, controller=1, worker=2'
echo 'PASS rendered 3-workload contract has no raw Vault key/token input'
