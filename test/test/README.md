# PoC test cases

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

## production-like deployment

For the official three-node Vault Helm deployment:

    bash test/k8s/scripts/install-vault-official.sh
    bash test/k8s/scripts/init-vault-official.sh
    bash test/test/run-production.sh suite

This verifies Vault HA Raft, three PVCs, Watchdogs discovery, and PVC retention
after a Vault pod restart.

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

Run the focused failure checks with:

    bash test/test/run-production.sh watchdog-health
    bash test/test/run-production.sh failure-recovery
