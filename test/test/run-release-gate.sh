#!/usr/bin/env bash
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REPORT_DIR="${REPORT_DIR:-$ROOT_DIR/test/k8s/.lab/reports}"
mkdir -p "$REPORT_DIR"
REPORT_FILE="${REPORT_FILE:-$REPORT_DIR/release-gate-$(date -u +%Y%m%dT%H%M%SZ).log}"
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

failures=0
skips=0
run_gate() {
  local name="$1"
  shift
  echo
  echo "===== $name ====="
  "$@"
  local status=$?
  if [[ "$status" -eq 0 ]]; then
    echo "PASS $name"
  elif [[ "$status" -eq 2 ]]; then
    echo "SKIP $name"
    skips=$((skips + 1))
  else
    echo "FAIL $name"
    failures=$((failures + 1))
  fi
}

run_gate "static Helm/security/Python/shell" bash "$ROOT_DIR/test/test/run-static.sh"
run_gate "3-workload chart contract" bash "$ROOT_DIR/test/test/run-3workload-contract.sh"
run_gate "provider/key-custody contract" python3 "$ROOT_DIR/test/test/provider_contract.py"
run_gate "managed auto-unseal support" bash "$ROOT_DIR/test/test/run-production.sh" managed-auto-unseal

if kubectl --context kind-watchdogs-lab cluster-info >/dev/null 2>&1; then
  runtime_namespace="${WATCHDOG_NAMESPACE:-}"
  if [[ -z "$runtime_namespace" ]]; then
    for candidate in watchdogs; do
      if kubectl --context kind-watchdogs-lab -n "$candidate" get deployment watchdogs-controller >/dev/null 2>&1; then
        runtime_namespace="$candidate"
        break
      fi
    done
  fi
  if [[ -n "$runtime_namespace" ]]; then
    export WATCHDOG_NAMESPACE="$runtime_namespace"
    run_gate "Vault/Watchdogs production-like suite" bash "$ROOT_DIR/test/test/run-production.sh" suite
    if helm status watchdogs -n "$runtime_namespace" >/dev/null 2>&1; then
      run_gate "Watchdogs upgrade isolation" bash "$ROOT_DIR/test/test/run-watchdogs-upgrade.sh"
    else
      echo "SKIP Watchdogs upgrade isolation (Helm release watchdogs is not installed in $runtime_namespace)"
      skips=$((skips + 1))
    fi
  else
    echo "SKIP Vault/Watchdogs production-like suite (Vault is available but no watchdogs-controller deployment is installed)"
    echo "SKIP Watchdogs upgrade isolation (Watchdogs is not installed)"
    skips=$((skips + 2))
  fi
else
  echo "SKIP Vault/Watchdogs production-like suite (kind-watchdogs-lab is unavailable)"
  echo "SKIP Watchdogs upgrade isolation (kind-watchdogs-lab is unavailable)"
  skips=$((skips + 2))
fi

echo
if (( failures == 0 && skips == 0 )); then
  echo "RESULT PASS"
  echo "REPORT: $REPORT_FILE"
  exit 0
fi
if (( failures == 0 )); then
  echo "RESULT FAIL (incomplete: $skips runtime gate(s) skipped)"
else
  echo "RESULT FAIL ($failures failed, $skips skipped)"
fi
echo "REPORT: $REPORT_FILE"
exit 1
