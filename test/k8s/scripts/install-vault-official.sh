#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_RELEASE="${VAULT_RELEASE:-vault}"
VAULT_CHART_VERSION="0.35.0"

helm repo add hashicorp https://helm.releases.hashicorp.com >/dev/null 2>&1 || true
helm repo update >/dev/null

if ! helm --kube-context "$CONTEXT" -n "$VAULT_NAMESPACE" status "$VAULT_RELEASE" >/dev/null 2>&1 \
  && kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" get configmap vault-config >/dev/null 2>&1; then
  cat >&2 <<'EOF'
ERROR: an unmanaged ConfigMap/vault-config already exists in the Vault namespace.
The namespace was likely created by an older lab manifest, not by this Helm release.
Delete/recreate the disposable Kind cluster, or remove that ConfigMap only after
confirming it contains no state, then run this installer again.
EOF
  exit 1
fi

helm upgrade --install "$VAULT_RELEASE" hashicorp/vault \
  --version "$VAULT_CHART_VERSION" \
  --kube-context "$CONTEXT" \
  --namespace "$VAULT_NAMESPACE" \
  --create-namespace \
  --values "$ROOT_DIR/test/k8s/vault-official-values.yaml" \
  --wait --timeout 10m

kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" get pods,pvc,svc -o wide
echo "Official Vault chart deployed. Run: bash test/k8s/scripts/init-vault-official.sh"
