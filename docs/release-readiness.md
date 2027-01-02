# Release readiness

## Current candidate

The current implementation is a release candidate for **Watchdogs v0.2.0**.
It provides observation plus an opt-in Transit-compatible managed seal profile.

## Release gate result

Run:

```bash
bash test/test/run-release-gate.sh
```

The command exports a timestamped log to `test/k8s/.lab/reports/` and prints
one of:

```text
RESULT PASS
RESULT FAIL (<number> gate(s))
```

`SKIP` means the required infrastructure was unavailable; it is not a passing
release gate. The unified command returns `RESULT FAIL (incomplete ...)` when
any required runtime gate is skipped.

## Verified contract gates

The current test suite explicitly covers:

- three rendered workloads: API, controller, and worker;
- default topology of one API, one controller, and two workers;
- no raw Vault key/token input in rendered manifests;
- provider health and metadata-only recovery operation contract;
- rejection of raw key fields by the provider boundary;
- operation-handle/status response semantics;
- static Helm, Python, and shell checks.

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

## Explicit release blockers

These gates remain **FAIL** for the independent Watchdogs product:

- Native HSM/KMS custody and hardware-backed root of trust.
- Full key version lifecycle and rotation ceremony.
- Guardian threshold quorum and recovery lock.
- CRD-based incident and recovery state.
- Encrypted append-only audit journal.
- Raft identity, quorum, and PVC identity verification.
- Deterministic recovery state machine.
- Migration and rollback ceremony from Transit/KMS/Shamir.
- Security review, chaos tests, and key recovery drills.

The managed seal E2E is a Transit-compatible provider test, not proof of HSM
or AWS KMS equivalence. The release must be marketed with that boundary.
