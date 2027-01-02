# Release gate

## Distribution decision

The project will eventually be released as the community product
`watchdogs`. The public name, chart name, image names, documentation, and
release artifacts must use `watchdogs` consistently.

The `v0.2.15` release may be distributed only after the observer and managed
seal E2E gates pass. It is a Transit-compatible seal provider, not an HSM.

## Gate status (current audit)

The gate is evaluated by `bash test/test/run-release-gate.sh`. The latest
result must be attached as a timestamped report; an unavailable Kind cluster
is recorded as `SKIP`, not as a passing runtime test.

| Gate | Status | Evidence/meaning |
|---|---|---|
| Static Helm/security/Python/shell checks | PASS when the script is green | `test/test/run-static.sh` |
| API/controller/worker topology | PASS when the chart contract is green | `test/test/run-3workload-contract.sh` |
| Provider metadata contract | PASS when the mock contract is green | `test/test/provider_contract.py` |
| Vault HA/TLS/Raft/PVC runtime suite | PASS only on an available Kind cluster | `test/test/run-production.sh suite` |
| Watchdogs upgrade isolation | PASS only after an installed release is upgraded | `test/test/run-watchdogs-upgrade.sh` |
| Transit-compatible key/seal E2E | PASS only with the managed seal cluster | Three Vault nodes auto-unseal and recover after restart |

## Public release is allowed only after

- Transit-compatible Watchdogs seal service is implemented.
- AES-GCM operation API and authentication are tested.
- Guardian quorum and recovery lock are tested.
- Controller recovery state machine is complete.
- Node, pod, PVC, and Raft failure scenarios pass.
- Production Kubernetes Secret protection, rotation, and external root-of-trust
  are configured; the local test Secret is not a production credential.
- Helm and raw manifest installation are both tested from a clean cluster.
- Upgrade, rollback, and uninstall safety are verified.
- Images and charts have versioned, reproducible builds.
- Security and resource tests pass.
- Community documentation and migration runbooks are complete.

## Current phase

Release candidate:

```text
source implementation -> isolated Kubernetes validation -> Helm apply -> failure tests
```

The current release must be described as Watchdogs observation plus an opt-in
Transit-compatible managed seal provider. Do not describe it as HSM-backed KMS
or native Vault seal code.
