#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
STATE_DIR="$ROOT_DIR/test/k8s/.lab"
kubectl_cmd() { kubectl --context "$CONTEXT" "$@"; }

vault_token_file() {
  if [[ -s "$STATE_DIR/vault-root-token.txt" ]]; then
    printf '%s\n' "$STATE_DIR/vault-root-token.txt"
  else
    printf '%s\n' "$STATE_DIR/root-token.txt"
  fi
}

vault_unseal_file() {
  if [[ -s "$STATE_DIR/vault-unseal-keys.txt" ]]; then
    printf '%s\n' "$STATE_DIR/vault-unseal-keys.txt"
  else
    printf '%s\n' "$STATE_DIR/unseal-keys.txt"
  fi
}

case "${1:-}" in
  healthy)
    kubectl_cmd -n vault wait --for=condition=ready pod/vault-0 --timeout=60s
    kubectl_cmd -n watchdogs rollout status deployment/watchdogs-controller --timeout=60s
    echo "PASS healthy"
    ;;
  health)
    pod="$(kubectl_cmd -n watchdogs get pod \
      -l 'app.kubernetes.io/name=watchdogs,app.kubernetes.io/component=controller' \
      --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}')"
    kubectl_cmd -n watchdogs exec "$pod" -- python -c \
      'import urllib.request; assert urllib.request.urlopen("http://127.0.0.1:8080/healthz").status == 200'
    kubectl_cmd -n watchdogs exec "$pod" -- python -c \
      'import urllib.request; assert urllib.request.urlopen("http://127.0.0.1:8080/readyz").status == 200'
    kubectl_cmd -n watchdogs exec "$pod" -- python -c \
      'import urllib.request; assert b"watchdogs_observed_pods" in urllib.request.urlopen("http://127.0.0.1:8080/metrics").read()'
    echo "PASS health endpoints"
    ;;
  leader)
    holder="$(kubectl_cmd -n watchdogs get lease watchdogs-leader -o jsonpath='{.spec.holderIdentity}')"
    [[ -n "$holder" ]]
    kubectl_cmd -n watchdogs get pod \
      -l 'app.kubernetes.io/name=watchdogs,app.kubernetes.io/component=controller' \
      -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | grep -Fxq "$holder"
    kubectl_cmd -n watchdogs get pod \
      -l 'app.kubernetes.io/name=watchdogs,app.kubernetes.io/component=controller' \
      --no-headers | grep -q '1/1'
    if kubectl_cmd -n watchdogs logs deployment/watchdogs-controller --since=2m | grep -q '"status": 403'; then
      echo "FAIL leader: Lease RBAC returned 403" >&2
      exit 1
    fi
    echo "PASS leader election: $holder"
    ;;
  rbac)
    subject="system:serviceaccount:watchdogs:watchdogs"
    [[ "$(kubectl_cmd auth can-i get pods --as="$subject" -n vault)" == yes ]]
    [[ "$(kubectl_cmd auth can-i get persistentvolumeclaims --as="$subject" -n vault)" == yes ]]
    [[ "$(kubectl_cmd auth can-i get nodes --as="$subject")" == yes ]]
    [[ "$(kubectl_cmd auth can-i get leases --as="$subject" -n watchdogs)" == yes ]]
    [[ "$(kubectl_cmd auth can-i delete pods --as="$subject" -n vault)" == no ]]
    [[ "$(kubectl_cmd auth can-i delete pvc --as="$subject" -n vault)" == no ]]
    echo "PASS RBAC least privilege"
    ;;
  no-secret-input)
    if kubectl_cmd -n watchdogs get deployment watchdogs-controller -o yaml | grep -Eq 'VAULT_UNSEAL_KEY|secretRef'; then
      echo "FAIL raw secret input found" >&2
      exit 1
    fi
    echo "PASS no raw unseal key input"
    ;;
  restart)
    before="$(kubectl_cmd -n vault get pvc data-vault-0 -o jsonpath='{.metadata.uid}')"
    kubectl_cmd -n vault delete pod vault-0 --wait=true
    kubectl_cmd -n vault wait --for=condition=ready pod/vault-0 --timeout=120s
    after="$(kubectl_cmd -n vault get pvc data-vault-0 -o jsonpath='{.metadata.uid}')"
    [[ "$before" == "$after" ]]
    echo "PASS restart: PVC retained"
    ;;
  seal)
    token="$(<"$(vault_token_file)")"
    kubectl_cmd -n vault exec vault-0 -- env VAULT_ADDR=http://127.0.0.1:8200 \
      VAULT_TOKEN="$token" vault operator seal >/dev/null
    sleep 3
    while IFS= read -r key; do
      kubectl_cmd -n vault exec vault-0 -- env VAULT_ADDR=http://127.0.0.1:8200 \
        vault operator unseal "$key" >/dev/null
    done < "$(vault_unseal_file)"
    echo "PASS seal: lab Vault unsealed"
    ;;
  cleanup-check)
    kubectl_cmd -n vault get pvc data-vault-0 >/dev/null
    kubectl_cmd -n watchdogs get deployment watchdogs-controller >/dev/null
    echo "PASS cleanup-check: resources retained"
    ;;
  suite)
    for case_name in healthy health leader rbac no-secret-input restart seal cleanup-check; do
      bash "$0" "$case_name"
    done
    echo "PASS complete observer suite"
    ;;
  *)
    echo "usage: $0 {healthy|health|leader|rbac|no-secret-input|restart|seal|cleanup-check|suite}" >&2
    exit 2
    ;;
esac
