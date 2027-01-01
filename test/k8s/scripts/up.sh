#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
IMAGE="vault-watchdogs/controller:lab"

for command_name in kind docker kubectl helm; do
  command -v "$command_name" >/dev/null || { echo "$command_name is required" >&2; exit 1; }
done

if ! kind get clusters | grep -qx watchdogs-lab; then
  kind create cluster --config "$ROOT_DIR/test/k8s/kind-config.yaml"
fi
docker build -t "$IMAGE" "$ROOT_DIR/src/watchdogs/controller"
kind load docker-image "$IMAGE" --name watchdogs-lab
kubectl --context "$CONTEXT" apply -f "$ROOT_DIR/test/k8s/lab/vault.yaml"
kubectl --context "$CONTEXT" -n vault wait --for=condition=ready pod/vault-0 --timeout=180s
helm upgrade --install watchdogs "$ROOT_DIR/charts/vault-watchdogs" \
  --kube-context "$CONTEXT" --namespace vault-watchdogs --create-namespace \
  --set image.repository=vault-watchdogs/controller --set image.tag=lab \
  --set image.pullPolicy=Never --set vault.namespace=vault \
  --set vault.service=vault-active
kubectl --context "$CONTEXT" -n vault-watchdogs rollout status deployment/vault-watchdogs --timeout=180s
echo "Lab is ready. Run: bash test/k8s/scripts/init-vault.sh"
