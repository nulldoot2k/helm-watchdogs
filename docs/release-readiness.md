# Release readiness

## Current candidate

The current implementation is a release candidate for **Vault Watchdogs
Observer v0.1.0**. It is not yet the independent key/seal replacement product.

## Verified in the local Kind lab

The test cluster has one control-plane and three workers. The current release
pass includes:

- controller image build and load into Kind;
- Helm upgrade and rollout of two replicas;
- Vault pod observation;
- `/healthz`, `/readyz`, and `/metrics` endpoints;
- Kubernetes Lease leader election;
- least-privilege checks for pod and PVC deletion;
- no raw unseal key or Secret input in the released Deployment;
- Vault pod restart with PVC identity retained;
- sealed Vault observation and manual lab unseal;
- raw manifest server-side dry-run;
- Helm lint and render validation;
- fail-closed behavior when `AUTO_UNSEAL=true` is supplied to the Observer.

Run the local release gate with:

```bash
bash test/k8s/scripts/up.sh
bash test/k8s/scripts/init-vault.sh
bash test/test/run.sh suite
```

## Not release-ready for the independent Watchdogs product

These gates still fail because the implementation does not exist yet:

- Native Key Service API.
- Envelope encryption and key version lifecycle.
- Guardian threshold quorum and recovery lock.
- Watchdogs Vault seal integration.
- CRD-based incident and recovery state.
- Encrypted append-only audit journal.
- Raft identity, quorum, and PVC identity verification.
- Deterministic recovery state machine.
- Migration and rollback ceremony from Transit/KMS/Shamir.
- Security review, chaos tests, and key recovery drills.

The Observer must not be marketed as an AWS KMS or Vault Transit replacement
until these gates pass. The next implementation milestone is the independent
Key/Seal plane, followed by recovery automation.
