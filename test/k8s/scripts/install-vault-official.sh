#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_RELEASE="${VAULT_RELEASE:-vault}"
VAULT_CHART_VERSION="0.35.0"

helm repo add hashicorp https://helm.releases.hashicorp.com >/dev/null 2>&1 || true
helm repo update >/dev/null

helm upgrade --install "$VAULT_RELEASE" hashicorp/vault \
  --version "$VAULT_CHART_VERSION" \
  --kube-context "$CONTEXT" \
  --namespace "$VAULT_NAMESPACE" \
  --create-namespace \
  --values "$ROOT_DIR/test/k8s/vault-official-values.yaml" \
  --wait --timeout 10m

kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" get pods,pvc,svc -o wide
echo "Official Vault chart deployed. Run: bash test/k8s/scripts/init-vault-official.sh"
