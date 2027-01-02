#!/usr/bin/env bash
set -euo pipefail

CONTEXT="kind-watchdogs-lab"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_STATEFULSET="${VAULT_STATEFULSET:-vault}"
WATCHDOG_NAMESPACE="${WATCHDOG_NAMESPACE:-watchdogs}"
WATCHDOG_LEASE_NAME="${WATCHDOG_LEASE_NAME:-watchdogs-leader}"
STATE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../k8s/.lab" && pwd)"
REPORT_DIR="${REPORT_DIR:-$STATE_DIR/reports}"

# The top-level invocation tees all output into one timestamped report.
# Nested case invocations inherit the same stream and do not create duplicates.
if [[ -z "${WATCHDOGS_REPORT_CHILD:-}" ]]; then
  mkdir -p "$REPORT_DIR"
  REPORT_FILE="${REPORT_FILE:-$REPORT_DIR/production-$(date -u +%Y%m%dT%H%M%SZ).log}"
  export REPORT_FILE
  export WATCHDOGS_REPORT_CHILD=1
  exec 3>&1
  exec >"$REPORT_FILE" 2>&1
  report_exit() {
    local status=$?
    cat "$REPORT_FILE" >&3
    exit "$status"
  }
  trap report_exit EXIT
fi

if [[ "${1:-}" == managed-auto-unseal ]]; then
  seal_namespace="${WATCHDOG_SEAL_NAMESPACE:-vault-seal}"
  seal_statefulset="${WATCHDOG_SEAL_STATEFULSET:-vault-seal}"
  kubectl --context "$CONTEXT" -n "$seal_namespace" get statefulset "$seal_statefulset" >/dev/null 2>&1 || {
    echo "SKIP managed auto-unseal (E2E Vault seal cluster is not installed)"
    echo "REPORT: ${REPORT_FILE:-unavailable}"
    exit 2
  }
  for index in 0 1 2; do
    status_json="$(kubectl --context "$CONTEXT" -n "$seal_namespace" exec "$seal_statefulset-$index" -- \
      env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json)"
    jq -e '.initialized == true and .sealed == false' >/dev/null <<<"$status_json"
  done
  echo "PASS Watchdogs managed seal provider auto-unsealed all 3 Vault nodes"
  exit 0
fi

command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }

token_file() {
  local file="$STATE_DIR/$VAULT_STATEFULSET-root-token.txt"
  [[ -s "$file" ]] || file="$STATE_DIR/official-vault-root-token.txt"
  [[ -s "$file" ]] || { echo "Vault root token file not found" >&2; exit 1; }
  printf '%s\n' "$file"
}

kubectl_cmd() {
  kubectl --context "$CONTEXT" "$@"
}

restore_vault() {
  VAULT_NAMESPACE="$VAULT_NAMESPACE" VAULT_RELEASE="$VAULT_STATEFULSET" \
    bash "$STATE_DIR/../scripts/init-vault-official.sh" >/dev/null
}

wait_for_raft() {
  local attempts=60
  while (( attempts > 0 )); do
    if bash "$0" raft >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
    ((attempts--))
  done
  bash "$0" raft
}

case "${1:-}" in
  vault)
    kubectl_cmd -n "$VAULT_NAMESPACE" wait \
      --for=condition=ready pod/"$VAULT_STATEFULSET-0" \
      --timeout=120s
    for index in 0 1 2; do
      kubectl_cmd -n "$VAULT_NAMESPACE" wait \
        --for=condition=ready pod/"$VAULT_STATEFULSET-$index" \
        --timeout=120s
    done
    pvcs="$(kubectl_cmd -n "$VAULT_NAMESPACE" get pvc \
      -l app.kubernetes.io/instance="$VAULT_STATEFULSET" \
      -o json)"
    [[ "$(jq '.items | length' <<<"$pvcs")" -eq 3 ]]
    [[ "$(jq '[.items[] | select(.status.phase == "Bound")] | length' <<<"$pvcs")" -eq 3 ]]
    [[ "$(jq '[.items[].metadata.uid] | unique | length' <<<"$pvcs")" -eq 3 ]]
    echo "PASS Vault HA pods and PVCs"
    ;;
  raft)
    token="$(<"$(token_file)")"
    peers="$(kubectl_cmd -n "$VAULT_NAMESPACE" exec "$VAULT_STATEFULSET-0" -- \
      env VAULT_ADDR=https://$VAULT_STATEFULSET-active:8200 VAULT_CACERT=/vault/userconfig/vault-tls/ca.crt VAULT_TOKEN="$token" \
      vault operator raft list-peers)"
    [[ "$(printf '%s\n' "$peers" | grep -c "$VAULT_STATEFULSET-")" -eq 3 ]]
    printf '%s\n' "$peers" | grep -q leader
    echo "PASS Raft has 3 peers and a leader"
    ;;
  vault-health)
    token="$(<"$(token_file)")"
    for index in 0 1 2; do
      status_json="$(kubectl_cmd -n "$VAULT_NAMESPACE" exec \
        "$VAULT_STATEFULSET-$index" -- env VAULT_ADDR=https://127.0.0.1:8200 VAULT_CACERT=/vault/userconfig/vault-tls/ca.crt \
        VAULT_TOKEN="$token" vault status -format=json)"
      jq -e '.initialized == true and .sealed == false' >/dev/null <<<"$status_json"
    done
    echo "PASS all Vault pods report initialized and unsealed"
    ;;
  watchdog-health)
    kubectl_cmd -n "$WATCHDOG_NAMESPACE" rollout status \
      deployment/watchdogs-controller --timeout=120s >/dev/null
    pod=""
    for _ in {1..30}; do
      holder="$(kubectl_cmd -n "$WATCHDOG_NAMESPACE" get lease "$WATCHDOG_LEASE_NAME" \
        -o jsonpath='{.spec.holderIdentity}')"
      if [[ -n "$holder" ]] && kubectl_cmd -n "$WATCHDOG_NAMESPACE" get pod "$holder" >/dev/null 2>&1; then
        pod="$holder"
        break
      fi
      sleep 1
    done
    [[ -n "$pod" ]]
    ready=false
    for _ in {1..60}; do
      if kubectl_cmd -n "$WATCHDOG_NAMESPACE" exec "$pod" -- python -c \
        'import urllib.request; assert urllib.request.urlopen("http://127.0.0.1:8080/readyz").status == 200' \
        >/dev/null 2>&1; then
        ready=true
        break
      fi
      sleep 2
    done
    [[ "$ready" == true ]]
    observed="$(kubectl_cmd -n "$WATCHDOG_NAMESPACE" exec "$pod" -- python -c \
      'import urllib.request; print(urllib.request.urlopen("http://127.0.0.1:8080/metrics").read().decode())')"
    printf '%s\n' "$observed" | awk '$1 == "watchdogs_observed_pods" && $2 >= 3 { found=1 } END { exit(found ? 0 : 1) }'
    echo "PASS Watchdogs remains ready and observes 3 Vault pods"
    ;;
  watchdogs)
    holder="$(kubectl_cmd -n "$WATCHDOG_NAMESPACE" get lease "$WATCHDOG_LEASE_NAME" -o jsonpath='{.spec.holderIdentity}')"
    [[ -n "$holder" ]]
    logs="$(for pod in $(kubectl_cmd -n "$WATCHDOG_NAMESPACE" get pods \
      -l 'app.kubernetes.io/name=watchdogs,app.kubernetes.io/component=controller' \
      -o jsonpath='{.items[*].metadata.name}'); do
      kubectl_cmd -n "$WATCHDOG_NAMESPACE" logs "$pod" --since=2m
    done)"
    for index in 0 1 2; do
      printf '%s\n' "$logs" | grep -q "\"pod\": \"$VAULT_STATEFULSET-$index\""
    done
    printf '%s\n' "$logs" | grep -q '\"event\": \"pod_inventory\"'
    echo "PASS Watchdogs observes all Vault pods and PVC inventory"
    ;;
  watchdog-safety)
    subject="system:serviceaccount:$WATCHDOG_NAMESPACE:watchdogs"
    [[ "$(kubectl_cmd auth can-i delete pods --as="$subject" -n "$VAULT_NAMESPACE")" == no ]]
    [[ "$(kubectl_cmd auth can-i delete persistentvolumeclaims --as="$subject" -n "$VAULT_NAMESPACE")" == no ]]
    if kubectl_cmd -n "$WATCHDOG_NAMESPACE" get deployment watchdogs-controller -o yaml \
      | grep -Eq 'VAULT_UNSEAL_KEY|secretRef'; then
      echo "FAIL Watchdogs deployment contains raw secret input" >&2
      exit 1
    fi
    echo "PASS Watchdogs cannot delete Vault data and has no raw key input"
    ;;
  restart)
    pvc_uid="$(kubectl_cmd -n "$VAULT_NAMESPACE" get pvc \
      "data-$VAULT_STATEFULSET-0" -o jsonpath='{.metadata.uid}')"
    kubectl_cmd -n "$VAULT_NAMESPACE" delete pod "$VAULT_STATEFULSET-0" --wait=true
    kubectl_cmd -n "$VAULT_NAMESPACE" wait \
      --for=condition=ready pod/"$VAULT_STATEFULSET-0" --timeout=180s
    new_uid="$(kubectl_cmd -n "$VAULT_NAMESPACE" get pvc \
      "data-$VAULT_STATEFULSET-0" -o jsonpath='{.metadata.uid}')"
    [[ "$pvc_uid" == "$new_uid" ]]
    restore_vault
    wait_for_raft
    bash "$0" vault-health
    bash "$0" watchdog-health
    echo "PASS Vault restart retained PVC identity"
    ;;
  failure-recovery)
    # Exercise a follower restart first, then the current leader. Each step
    # must preserve the PVC and restore a 3-member Raft quorum.
    token="$(<"$(token_file)")"
    for target in "$VAULT_STATEFULSET-1" "$VAULT_STATEFULSET-0"; do
      pvc_uid="$(kubectl_cmd -n "$VAULT_NAMESPACE" get pvc \
        "data-$target" -o jsonpath='{.metadata.uid}')"
      if [[ "$target" == "$VAULT_STATEFULSET-0" ]]; then
        peers="$(kubectl_cmd -n "$VAULT_NAMESPACE" exec "$VAULT_STATEFULSET-0" -- \
          env VAULT_ADDR=https://$VAULT_STATEFULSET-active:8200 VAULT_CACERT=/vault/userconfig/vault-tls/ca.crt VAULT_TOKEN="$token" \
          vault operator raft list-peers)"
        leader="$(printf '%s\n' "$peers" | awk '/leader/ { print $1; exit }')"
        [[ -n "$leader" ]] && target="$leader"
        pvc_name="data-$target"
        pvc_uid="$(kubectl_cmd -n "$VAULT_NAMESPACE" get pvc "$pvc_name" -o jsonpath='{.metadata.uid}')"
      fi
      kubectl_cmd -n "$VAULT_NAMESPACE" delete pod "$target" --wait=true
      kubectl_cmd -n "$VAULT_NAMESPACE" wait --for=condition=ready \
        pod/"$target" --timeout=180s >/dev/null
      new_uid="$(kubectl_cmd -n "$VAULT_NAMESPACE" get pvc \
        "data-$target" -o jsonpath='{.metadata.uid}')"
      [[ "$pvc_uid" == "$new_uid" ]]
      restore_vault
      wait_for_raft
      bash "$0" vault-health
      bash "$0" watchdog-health
    done
    echo "PASS follower and leader restart recovered without PVC or quorum loss"
    ;;
  suite)
    bash "$0" vault
    bash "$0" vault-health
    bash "$0" raft
    bash "$0" watchdog-health
    bash "$0" watchdogs
    bash "$0" watchdog-safety
    bash "$0" restart
    bash "$0" failure-recovery
    echo "REPORT: ${REPORT_FILE:-unavailable}"
    exit 0
    ;;
  *)
    echo "usage: $0 {vault|vault-health|raft|watchdog-health|watchdogs|watchdog-safety|restart|failure-recovery|managed-auto-unseal|suite}" >&2
    exit 2
    ;;
esac

if [[ -n "${REPORT_FILE:-}" ]]; then
  echo "REPORT: $REPORT_FILE"
fi
