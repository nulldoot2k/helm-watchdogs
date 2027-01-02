#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONTEXT="kind-watchdogs-lab"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
WATCHDOG_NAMESPACE="${WATCHDOG_NAMESPACE:-watchdogs}"
WATCHDOG_RELEASE="${WATCHDOG_RELEASE:-watchdogs}"
HELM_KUBE_CONTEXT="${HELM_KUBE_CONTEXT:-kind-watchdogs-lab}"
STATE_DIR="$ROOT_DIR/test/k8s/.lab"
if [[ -z "${WATCHDOGS_REPORT_CHILD:-}" ]]; then
  REPORT_DIR="${REPORT_DIR:-$STATE_DIR/reports}"
  mkdir -p "$REPORT_DIR"
  REPORT_FILE="${REPORT_FILE:-$REPORT_DIR/watchdogs-upgrade-$(date -u +%Y%m%dT%H%M%SZ).log}"
  exec 3>&1
  exec >"$REPORT_FILE" 2>&1
  report_exit() {
    local status=$?
    cat "$REPORT_FILE" >&3
    exit "$status"
  }
  trap report_exit EXIT
fi
CHART_REF="${CHART_REF:-$ROOT_DIR/charts/watchdogs}"
CHART_ARGS=("$CHART_REF")
case "$CHART_REF" in
  /*|./*|../*) ;;
  *) CHART_ARGS+=(--version "${CHART_VERSION:-0.1.6}") ;;
esac
if [[ -n "${IMAGE_REPOSITORY:-}" ]]; then
  CHART_ARGS+=(--set "image.repository=${IMAGE_REPOSITORY}")
  CHART_ARGS+=(--set "image.tag=${IMAGE_TAG:-split-dev}")
  CHART_ARGS+=(--set "image.pullPolicy=${IMAGE_PULL_POLICY:-Never}")
fi

snapshot() {
  local pods_file="$1" pvcs_file="$2"
  kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" get pods \
    -l app.kubernetes.io/instance=vault \
    -o jsonpath='{range .items[*]}{.metadata.name}={.metadata.uid}{"\n"}{end}' | sort > "$pods_file"
  kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" get pvc \
    -l app.kubernetes.io/instance=vault \
    -o jsonpath='{range .items[*]}{.metadata.name}={.metadata.uid}{"\n"}{end}' | sort > "$pvcs_file"
}

before_pods="$(mktemp)"
before_pvcs="$(mktemp)"
after_pods="$(mktemp)"
after_pvcs="$(mktemp)"
trap 'rm -f "$before_pods" "$before_pvcs" "$after_pods" "$after_pvcs"' EXIT

snapshot "$before_pods" "$before_pvcs"
helm upgrade "$WATCHDOG_RELEASE" "${CHART_ARGS[@]}" \
  --kube-context "$HELM_KUBE_CONTEXT" --namespace "$WATCHDOG_NAMESPACE" --reuse-values \
  --set watchdog.intervalSeconds=11 --wait --timeout 5m
kubectl --context "$CONTEXT" -n "$WATCHDOG_NAMESPACE" rollout status \
  deployment/watchdogs-controller --timeout=120s
snapshot "$after_pods" "$after_pvcs"

cmp -s "$before_pods" "$after_pods" || {
  echo "FAIL Vault pod identity changed during Watchdogs upgrade"
  diff -u "$before_pods" "$after_pods" || true
  exit 1
}
cmp -s "$before_pvcs" "$after_pvcs" || {
  echo "FAIL Vault PVC identity changed during Watchdogs upgrade"
  diff -u "$before_pvcs" "$after_pvcs" || true
  exit 1
}

helm upgrade "$WATCHDOG_RELEASE" "${CHART_ARGS[@]}" \
  --kube-context "$HELM_KUBE_CONTEXT" --namespace "$WATCHDOG_NAMESPACE" --reuse-values \
  --set watchdog.intervalSeconds=10 --wait --timeout 5m
kubectl --context "$CONTEXT" -n "$WATCHDOG_NAMESPACE" rollout status \
  deployment/watchdogs-controller --timeout=120s
helm --kube-context "$HELM_KUBE_CONTEXT" -n "$WATCHDOG_NAMESPACE" status "$WATCHDOG_RELEASE"
kubectl --context "$CONTEXT" -n "$VAULT_NAMESPACE" get pods,pvc
echo "PASS Watchdogs upgrade did not restart or alter Vault pods/PVCs"
echo "REPORT: $REPORT_FILE"
