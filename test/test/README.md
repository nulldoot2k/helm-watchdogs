# Watchdogs test cases

Run from the repository root with the local Kind cluster running.

## healthy

Checks Vault and Watchdogs readiness and verifies that the controller observes
the Vault pod. No mutation is expected.

## health

Checks `/healthz`, `/readyz`, and the Prometheus text endpoint from inside the
controller pod.

## leader

Checks that one replica owns the Lease and that the controller has not received
Lease RBAC errors.

## rbac

Checks that the service account can observe Vault and maintain its Lease, but
cannot delete pods or PVCs.

## no-secret-input

Checks that the released Deployment does not receive raw unseal keys or a
Kubernetes Secret reference.

## restart

Deletes only the Vault pod, waits for StatefulSet recovery, and verifies that
the existing PVC remains present.

## seal

Seals Vault with the lab root token, verifies that the controller observes the
sealed state while auto-unseal is disabled, then unseals Vault with lab shares.
This tests observation only, not Watchdogs key management.

## cleanup-check

Verifies that the Vault PVC and Watchdogs resources still exist.

## suite

Runs the complete observer release gate.

## 3-workload contract

The chart contract is intentionally small: one API deployment, one controller
deployment, and two worker replicas by default. The test verifies that all
three roles render, that the default replica topology is present, and that no
raw Vault key/token input is rendered.

    bash test/test/run-3workload-contract.sh

## provider/key-custody contract

The offline provider test uses a local HTTP mock. It verifies the feasible
contract without pretending to perform Vault recovery: health is available,
the operation contains only `action`, `cluster_id`, `node_id`, and `nonce`, raw
key fields are rejected, and the provider returns only an operation handle and
status.

    python3 test/test/provider_contract.py

This is a metadata-provider contract. The managed seal integration is verified
separately by the three-node Vault E2E cluster.

## release report

Run the complete local gate. It writes a timestamped report under
`test/k8s/.lab/reports/` and prints an explicit `RESULT PASS` or `RESULT FAIL`.
Unavailable infrastructure is recorded as `SKIP`; any skipped runtime gate
makes the overall result `RESULT FAIL (incomplete ...)`.
Managed auto-unseal is a separate required gate. A missing E2E cluster is
recorded as `SKIP`, never as a passing production-like check.

    bash test/test/run-release-gate.sh

## production-like deployment

For the official three-node Vault Helm deployment:

    bash test/k8s/scripts/install-vault-official.sh
    bash test/k8s/scripts/init-vault-official.sh
    bash test/test/run-production.sh suite

This verifies Vault HA Raft, three PVCs, Watchdogs discovery, and PVC retention
after a Vault pod restart.

The managed seal E2E profile uses `test/k8s/vault-transit-seal-values.yaml` and
checks three-node auto-unseal and Raft recovery.

The production-like suite also runs these bounded failure cases:

- all three PVCs are Bound and have distinct identities;
- each Vault pod reports initialized and unsealed through the Vault API;
- Watchdogs readiness and observed-pod metrics are healthy;
- Watchdogs has no permission to delete Vault pods/PVCs and receives no raw
  unseal key input;
- a follower restart preserves its PVC and restores the three-member quorum;
- the current Raft leader is restarted, then a new leader/quorum is verified;
- Watchdogs remains ready after each Vault recovery and does not need delete
  permission on Vault resources.
- managed auto-unseal is a separate required gate and is reported as `PASS` only
  when all three nodes are initialized and unsealed.

Run the focused failure checks with:

    bash test/test/run-production.sh watchdog-health
    bash test/test/run-production.sh failure-recovery
