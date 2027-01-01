#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_RELEASE="${VAULT_RELEASE:-vault}"
STATE_DIR="$ROOT_DIR/test/k8s/.lab"
INIT_FILE="$STATE_DIR/${VAULT_RELEASE}-init.json"
if [[ ! -s "$INIT_FILE" && -s "$STATE_DIR/official-vault-init.json" ]]; then
  INIT_FILE="$STATE_DIR/official-vault-init.json"
fi

command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }
mkdir -p "$STATE_DIR"

if [[ ! -s "$INIT_FILE" ]]; then
  kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$VAULT_RELEASE-0" -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault operator init \
    -key-shares=5 -key-threshold=3 -format=json > "$INIT_FILE"
fi

unseal_if_needed() {
  local pod="$1"
  local sealed
  sealed="$(kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$pod" -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json 2>/dev/null | jq -r '.sealed' || true)"
  if [[ "$sealed" == true ]]; then
    for key in $(jq -r '.unseal_keys_b64[0:3][]' "$INIT_FILE"); do
      kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$pod" -- \
        env VAULT_ADDR=http://127.0.0.1:8200 vault operator unseal "$key" >/dev/null
    done
  fi
}

unseal_if_needed "$VAULT_RELEASE-0"

for pod in "$VAULT_RELEASE-1" "$VAULT_RELEASE-2"; do
  kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$pod" -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault operator raft join \
    "http://$VAULT_RELEASE-0.$VAULT_RELEASE-internal:8200" >/dev/null 2>&1 || true
  unseal_if_needed "$pod"
done

root_token="$(jq -r '.root_token' "$INIT_FILE")"
printf '%s\n' "$root_token" > "$STATE_DIR/${VAULT_RELEASE}-root-token.txt"
jq -r '.unseal_keys_b64[]' "$INIT_FILE" > "$STATE_DIR/${VAULT_RELEASE}-unseal-keys.txt"
chmod 600 "$INIT_FILE" "$STATE_DIR/${VAULT_RELEASE}-root-token.txt" "$STATE_DIR/${VAULT_RELEASE}-unseal-keys.txt"

kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$VAULT_RELEASE-0" -- \
  env VAULT_ADDR=http://$VAULT_RELEASE-active:8200 VAULT_TOKEN="$root_token" \
  vault operator raft list-peers
