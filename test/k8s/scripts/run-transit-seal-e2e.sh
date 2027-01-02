#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTEXT="${KIND_CONTEXT:-kind-watchdogs-lab}"
WATCHDOG_NAMESPACE="${WATCHDOG_NAMESPACE:-watchdogs}"
SEAL_NAMESPACE="${WATCHDOG_SEAL_NAMESPACE:-vault-seal}"
SEAL_RELEASE="${WATCHDOG_SEAL_RELEASE:-vault-seal}"

kubectl_cmd() { kubectl --context "$CONTEXT" "$@"; }

diagnose_failure() {
  local status=$?
  if [[ "$status" -ne 0 ]]; then
    echo "managed seal E2E failed with exit code $status" >&2
    kubectl_cmd -n "$SEAL_NAMESPACE" get pods,sts,svc -o wide >&2 || true
    kubectl_cmd -n "$SEAL_NAMESPACE" get events --sort-by=.lastTimestamp >&2 || true
    for pod in "$SEAL_RELEASE-0" "$SEAL_RELEASE-1" "$SEAL_RELEASE-2"; do
      kubectl_cmd -n "$SEAL_NAMESPACE" describe pod "$pod" >&2 || true
      kubectl_cmd -n "$SEAL_NAMESPACE" logs "$pod" --all-containers --tail=120 >&2 || true
    done
  fi
  return "$status"
}
trap diagnose_failure EXIT

kubectl_cmd create namespace "$WATCHDOG_NAMESPACE" --dry-run=client -o yaml | kubectl_cmd apply -f - >/dev/null
kubectl_cmd create namespace "$SEAL_NAMESPACE" --dry-run=client -o yaml | kubectl_cmd apply -f - >/dev/null

if kubectl_cmd -n "$WATCHDOG_NAMESPACE" get secret watchdogs-transit-key >/dev/null 2>&1; then
  echo "Reusing existing managed-seal key; never rotate it implicitly in an E2E run"
else
  seal_key="$(openssl rand -base64 32 | tr -d '\n')"
  kubectl_cmd -n "$WATCHDOG_NAMESPACE" create secret generic watchdogs-transit-key \
    --from-literal=key.b64="$seal_key" >/dev/null
fi

if kubectl_cmd -n "$WATCHDOG_NAMESPACE" get secret watchdogs-transit-token >/dev/null 2>&1; then
  seal_token="$(kubectl_cmd -n "$WATCHDOG_NAMESPACE" get secret watchdogs-transit-token \
    -o jsonpath='{.data.token}' | base64 --decode)"
else
  seal_token="$(openssl rand -hex 32)"
  kubectl_cmd -n "$WATCHDOG_NAMESPACE" create secret generic watchdogs-transit-token \
    --from-literal=token="$seal_token" >/dev/null
fi
kubectl_cmd -n "$SEAL_NAMESPACE" create secret generic vault-seal-transit-auth \
  --from-literal=token="$seal_token" --dry-run=client -o yaml | kubectl_cmd apply -f - >/dev/null

helm upgrade --install watchdogs "$ROOT_DIR/charts/watchdogs" \
  --kube-context "$CONTEXT" --namespace "$WATCHDOG_NAMESPACE" \
  --set image.repository=watchdogs/controller --set image.tag=lab \
  --set image.pullPolicy=Never --set transitSeal.enabled=true \
  --set transitSeal.keyName=watchdogs-seal \
  --set transitSeal.keySecretName=watchdogs-transit-key \
  --set transitSeal.tokenSecretName=watchdogs-transit-token \
  --wait --timeout 5m >/dev/null
kubectl_cmd -n "$WATCHDOG_NAMESPACE" rollout restart deployment/watchdogs-api >/dev/null
kubectl_cmd -n "$WATCHDOG_NAMESPACE" rollout status deployment/watchdogs-api --timeout=180s >/dev/null

helm repo add hashicorp https://helm.releases.hashicorp.com >/dev/null 2>&1 || true
helm repo update >/dev/null
helm upgrade --install "$SEAL_RELEASE" hashicorp/vault --version 0.35.0 \
  --kube-context "$CONTEXT" --namespace "$SEAL_NAMESPACE" \
  --values "$ROOT_DIR/test/k8s/vault-transit-seal-values.yaml" \
  --wait --timeout 10m

for index in 0 1 2; do
  kubectl_cmd -n "$SEAL_NAMESPACE" wait pod "$SEAL_RELEASE-$index" \
    --for=condition=Ready --timeout=180s >/dev/null
done

status_json="$(kubectl_cmd -n "$SEAL_NAMESPACE" exec "$SEAL_RELEASE-0" -- \
  env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json 2>/dev/null || true)"
initialized="$(jq -r '.initialized // false' <<<"$status_json")"
if [[ "$initialized" != true ]]; then
  init_output="$(mktemp)"
  init_error="$(mktemp)"
  if ! kubectl_cmd -n "$SEAL_NAMESPACE" exec "$SEAL_RELEASE-0" -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault operator init \
    -recovery-shares=5 -recovery-threshold=3 -format=json >"$init_output" 2>"$init_error"; then
    echo "Vault managed-seal initialization failed:" >&2
    cat "$init_error" >&2
    exit 1
  fi
  mv "$init_output" /tmp/watchdogs-seal-init.json
  rm -f "$init_error"
else
  echo "Vault managed-seal cluster already initialized; reusing existing state"
fi

seal_root_token=""
if [[ -s /tmp/watchdogs-seal-init.json ]]; then
  seal_root_token="$(jq -r '.root_token // empty' /tmp/watchdogs-seal-init.json)"
fi

wait_for_unsealed() {
  for _ in $(seq 1 90); do
    all_ready=true
    for pod in "$SEAL_RELEASE-0" "$SEAL_RELEASE-1" "$SEAL_RELEASE-2"; do
      status_json="$(kubectl_cmd -n "$SEAL_NAMESPACE" exec "$pod" -- \
        env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json 2>/dev/null || true)"
      if ! jq -e '.initialized == true and .sealed == false' >/dev/null <<<"$status_json"; then
        all_ready=false
        break
      fi
    done
    [[ "$all_ready" == true ]] && return 0
    sleep 2
  done
  echo "managed-seal Vault did not become initialized and unsealed" >&2
  return 1
}

for pod in "$SEAL_RELEASE-1" "$SEAL_RELEASE-2"; do
  joined=false
  for _ in $(seq 1 30); do
    if kubectl_cmd -n "$SEAL_NAMESPACE" exec "$pod" -- \
      env VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN="$seal_root_token" vault operator raft join \
      "http://$SEAL_RELEASE-0.$SEAL_RELEASE-internal:8200" >/dev/null 2>&1; then
      joined=true
      break
    fi
    sleep 2
  done
  [[ "$joined" == true ]]
done

wait_for_unsealed

for pod in "$SEAL_RELEASE-0" "$SEAL_RELEASE-1" "$SEAL_RELEASE-2"; do
  status_json="$(kubectl_cmd -n "$SEAL_NAMESPACE" exec "$pod" -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json)"
  jq -e '.initialized == true and .sealed == false' >/dev/null <<<"$status_json"
done

for pod in "$SEAL_RELEASE-0" "$SEAL_RELEASE-1" "$SEAL_RELEASE-2"; do
  kubectl_cmd -n "$SEAL_NAMESPACE" delete pod "$pod" --wait=false >/dev/null
  kubectl_cmd -n "$SEAL_NAMESPACE" wait pod "$pod" --for=condition=Ready --timeout=180s >/dev/null
  wait_for_unsealed
done

echo "PASS managed Transit-compatible seal E2E: init, 3-node Raft, and sequential restart recovery"
