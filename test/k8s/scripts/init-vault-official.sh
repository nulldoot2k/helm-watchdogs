#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_RELEASE="${VAULT_RELEASE:-vault}"
STATE_DIR="$ROOT_DIR/test/k8s/.lab"
INIT_FILE="$STATE_DIR/${VAULT_RELEASE}-init.json"

command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }
mkdir -p "$STATE_DIR"

kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" wait \
  --for=condition=Ready pod/"$VAULT_RELEASE-0" --timeout=180s >/dev/null

status_json="$(kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$VAULT_RELEASE-0" -- \
  env VAULT_ADDR=https://127.0.0.1:8200 VAULT_CACERT=/vault/userconfig/vault-tls/ca.crt \
  vault status -format=json 2>&1 || true)"
status_json="$(printf '%s\n' "$status_json" | sed -n '/^{/,/^}/p')"
initialized="$(printf '%s\n' "$status_json" | jq -r '.initialized // empty' 2>/dev/null || true)"
if [[ -z "$initialized" ]]; then
  echo "Vault status did not return JSON" >&2
  printf '%s\n' "$status_json" >&2
  exit 1
fi

# A recreated local cluster can have an old state file while its new Vault
# data directory is empty. Never use old keys for an uninitialized cluster.
if [[ "$initialized" == false ]]; then
  kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$VAULT_RELEASE-0" -- \
    env VAULT_ADDR=https://127.0.0.1:8200 VAULT_SKIP_VERIFY=true vault operator init \
    -key-shares=5 -key-threshold=3 -format=json > "$INIT_FILE"
elif [[ "$initialized" != true || ! -s "$INIT_FILE" ]]; then
  echo "Vault initialization state cannot be determined safely" >&2
  exit 1
fi

unseal_if_needed() {
  local pod="$1"
  local sealed
  sealed="$(kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$pod" -- \
    env VAULT_ADDR=https://127.0.0.1:8200 VAULT_SKIP_VERIFY=true vault status -format=json 2>/dev/null | jq -r '.sealed' || true)"
  if [[ "$sealed" == true ]]; then
    for key in $(jq -r '.unseal_keys_b64[0:3][]' "$INIT_FILE"); do
      kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$pod" -- \
      env VAULT_ADDR=https://127.0.0.1:8200 VAULT_SKIP_VERIFY=true vault operator unseal "$key" >/dev/null
    done
  fi
}

unseal_if_needed "$VAULT_RELEASE-0"

for pod in "$VAULT_RELEASE-1" "$VAULT_RELEASE-2"; do
  joined=false
  for attempt in $(seq 1 30); do
    if kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$pod" -- \
      env VAULT_ADDR=https://127.0.0.1:8200 VAULT_SKIP_VERIFY=true vault operator raft join \
      "https://$VAULT_RELEASE-0.$VAULT_RELEASE-internal:8200" >/dev/null 2>&1; then
      joined=true
      break
    fi
    sleep 2
  done
  [[ "$joined" == true ]] || { echo "failed to join $pod to Raft" >&2; exit 1; }
  unseal_if_needed "$pod"
done

root_token="$(jq -r '.root_token' "$INIT_FILE")"
printf '%s\n' "$root_token" > "$STATE_DIR/${VAULT_RELEASE}-root-token.txt"
jq -r '.unseal_keys_b64[]' "$INIT_FILE" > "$STATE_DIR/${VAULT_RELEASE}-unseal-keys.txt"
chmod 600 "$INIT_FILE" "$STATE_DIR/${VAULT_RELEASE}-root-token.txt" "$STATE_DIR/${VAULT_RELEASE}-unseal-keys.txt"

kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" exec "$VAULT_RELEASE-0" -- \
  env VAULT_ADDR=https://$VAULT_RELEASE-active:8200 VAULT_SKIP_VERIFY=true VAULT_TOKEN="$root_token" \
  vault operator raft list-peers
