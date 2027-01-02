#!/usr/bin/env bash
set -euo pipefail

CONTEXT="kind-watchdogs-lab"
NAMESPACE="${VAULT_NAMESPACE:-vault}"
STATE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.lab" && pwd)"
CERT_DIR="$STATE_DIR/vault-tls"
mkdir -p "$CERT_DIR"

kubectl --context "$CONTEXT" create namespace "$NAMESPACE" \
  --dry-run=client -o yaml | kubectl --context "$CONTEXT" apply -f - >/dev/null

openssl req -x509 -nodes -newkey rsa:2048 -days 2 \
  -keyout "$CERT_DIR/tls.key" \
  -out "$CERT_DIR/tls.crt" \
  -subj "/CN=vault" \
  -addext "subjectAltName=DNS:vault,DNS:vault-active,DNS:vault-active.$NAMESPACE.svc,DNS:*.vault-internal.$NAMESPACE.svc,DNS:*.vault.$NAMESPACE.svc,IP:127.0.0.1" \
  >/dev/null 2>&1
cp "$CERT_DIR/tls.crt" "$CERT_DIR/ca.crt"

kubectl --context "$CONTEXT" -n "$NAMESPACE" create secret generic vault-tls \
  --from-file=tls.crt="$CERT_DIR/tls.crt" \
  --from-file=tls.key="$CERT_DIR/tls.key" \
  --from-file=ca.crt="$CERT_DIR/ca.crt" \
  --dry-run=client -o yaml | kubectl --context "$CONTEXT" apply -f - >/dev/null
echo "Created disposable local Vault TLS secret in $NAMESPACE"
