#!/usr/bin/env bash
set -euo pipefail

CONTEXT="${KIND_CONTEXT:-kind-watchdogs-lab}"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_RELEASE="${VAULT_RELEASE:-vault}"
VAULT_VALUES_FILE="${VAULT_VALUES_FILE:-}"
SHAMIR_KEYS_FILE="${SHAMIR_KEYS_FILE:-}"
BACKUP_ACK="${WATCHDOGS_BACKUP_ACK:-}"

die() { echo "ERROR: $*" >&2; exit 1; }
kubectl_cmd() { kubectl --context "$CONTEXT" "$@"; }

[[ "$BACKUP_ACK" == I_HAVE_A_VERIFIED_VAULT_BACKUP ]] || die 'set WATCHDOGS_BACKUP_ACK=I_HAVE_A_VERIFIED_VAULT_BACKUP'
[[ -n "$VAULT_VALUES_FILE" && -f "$VAULT_VALUES_FILE" ]] || die 'VAULT_VALUES_FILE must point to Vault values'
[[ -n "$SHAMIR_KEYS_FILE" && -f "$SHAMIR_KEYS_FILE" ]] || die 'SHAMIR_KEYS_FILE must point to protected shares'
grep -q 'seal "transit"' "$VAULT_VALUES_FILE" || die 'Vault values lack seal "transit"'
grep -q 'VAULT_TRANSIT_SEAL_TOKEN' "$VAULT_VALUES_FILE" || die 'Vault values lack VAULT_TRANSIT_SEAL_TOKEN'

SHAMIR_KEYS=()
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -n "$line" ]] && SHAMIR_KEYS+=("$line")
done < "$SHAMIR_KEYS_FILE"

status="$(kubectl_cmd -n "$VAULT_NAMESPACE" exec "$VAULT_RELEASE-0" -- env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json 2>/dev/null || true)"
REPLICAS="$(kubectl_cmd -n "$VAULT_NAMESPACE" get statefulset "$VAULT_RELEASE" -o jsonpath='{.spec.replicas}')"
REPLICAS="${REPLICAS:-3}"
THRESHOLD="$(jq -r '.t // 0' <<<"$status")"
(( THRESHOLD > 0 )) || die 'could not determine the Shamir threshold'
(( ${#SHAMIR_KEYS[@]} >= THRESHOLD )) || die "at least $THRESHOLD Shamir shares are required"
resume=false
if jq -e '.initialized == true and .type == "transit" and .migration == true' >/dev/null <<<"$status"; then
  resume=true
elif ! jq -e '.initialized == true and .type == "shamir" and .sealed == false' >/dev/null <<<"$status"; then
  die 'Vault must be initialized, unsealed, and Shamir, or already in migration mode'
fi

if [[ "$resume" != true ]]; then
  echo 'Applying Watchdogs Seal configuration'
  helm upgrade "$VAULT_RELEASE" hashicorp/vault --kube-context "$CONTEXT" --namespace "$VAULT_NAMESPACE" --reuse-values --values "$VAULT_VALUES_FILE" --wait --timeout 10m >/dev/null

  echo 'Restarting all Raft nodes to load the new seal configuration'
  kubectl_cmd -n "$VAULT_NAMESPACE" scale statefulset/"$VAULT_RELEASE" --replicas=0 >/dev/null
  kubectl_cmd -n "$VAULT_NAMESPACE" wait pod --all --for=delete --timeout=180s >/dev/null
  kubectl_cmd -n "$VAULT_NAMESPACE" scale statefulset/"$VAULT_RELEASE" --replicas="$REPLICAS" >/dev/null
  for index in $(seq 0 $((REPLICAS - 1))); do
    kubectl_cmd -n "$VAULT_NAMESPACE" wait pod/"$VAULT_RELEASE-$index" --for=condition=Ready --timeout=180s >/dev/null
  done
fi

echo 'Submitting Shamir shares with -migrate'
for index in $(seq 0 $((REPLICAS - 1))); do
  pod="$VAULT_RELEASE-$index"
  for ((key_index = 0; key_index < THRESHOLD; key_index++)); do
    share="${SHAMIR_KEYS[$key_index]}"
    kubectl_cmd -n "$VAULT_NAMESPACE" exec "$pod" -- env VAULT_ADDR=http://127.0.0.1:8200 vault operator unseal -migrate "$share" >/dev/null
  done
done

echo 'Waiting for seal rewrap to finish'
done_count=0
for _ in $(seq 1 90); do
  done_count=0
  for index in $(seq 0 $((REPLICAS - 1))); do
    status="$(kubectl_cmd -n "$VAULT_NAMESPACE" exec "$VAULT_RELEASE-$index" -- env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json 2>/dev/null || true)"
    if jq -e '.initialized == true and .sealed == false and .type == "transit" and .migration == false' >/dev/null <<<"$status"; then done_count=$((done_count + 1)); fi
  done
  [[ "$done_count" == "$REPLICAS" ]] && break
  sleep 2
done
[[ "$done_count" == "$REPLICAS" ]] || die 'seal migration did not complete on all Vault nodes'

echo 'Verifying sequential restart recovery'
for index in $(seq 0 $((REPLICAS - 1))); do
  pod="$VAULT_RELEASE-$index"
  kubectl_cmd -n "$VAULT_NAMESPACE" delete pod "$pod" --wait=false >/dev/null
  kubectl_cmd -n "$VAULT_NAMESPACE" wait pod/"$pod" --for=condition=Ready --timeout=180s >/dev/null
  status=''
  for _ in $(seq 1 60); do
    status="$(kubectl_cmd -n "$VAULT_NAMESPACE" exec "$pod" -- env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json 2>/dev/null || true)"
    jq -e '.initialized == true and .sealed == false and .type == "transit"' >/dev/null <<<"$status" && break
    sleep 2
  done
  jq -e '.initialized == true and .sealed == false and .type == "transit"' >/dev/null <<<"$status" || die "$pod did not auto-unseal"
done

echo 'PASS Shamir -> Watchdogs Seal migration and sequential restart recovery'
