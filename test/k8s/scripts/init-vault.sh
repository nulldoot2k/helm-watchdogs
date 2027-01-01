#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
STATE_DIR="$ROOT_DIR/test/k8s/.lab"
INIT_FILE="$STATE_DIR/init.json"
command -v jq >/dev/null || { echo "jq is required" >&2; exit 1; }
mkdir -p "$STATE_DIR"

initialized="false"
if [[ -s "$INIT_FILE" ]]; then
  status_json="$(kubectl --context "$CONTEXT" -n vault exec vault-0 -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault status -format=json 2>/dev/null || true)"
  initialized="$(printf '%s' "$status_json" | jq -r '.initialized // false')"
fi

if [[ "$initialized" != "true" ]]; then
  rm -f "$INIT_FILE" "$STATE_DIR/unseal-keys.txt" "$STATE_DIR/root-token.txt"
  kubectl --context "$CONTEXT" -n vault exec vault-0 -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault operator init \
    -key-shares=3 -key-threshold=3 -format=json > "$INIT_FILE"
fi

for key in $(jq -r '.unseal_keys_b64[]' "$INIT_FILE"); do
  kubectl --context "$CONTEXT" -n vault exec vault-0 -- \
    env VAULT_ADDR=http://127.0.0.1:8200 vault operator unseal "$key" >/dev/null
done
jq -r '.unseal_keys_b64[]' "$INIT_FILE" > "$STATE_DIR/unseal-keys.txt"
jq -r '.root_token' "$INIT_FILE" > "$STATE_DIR/root-token.txt"
chmod 600 "$STATE_DIR"/*.txt "$INIT_FILE"
