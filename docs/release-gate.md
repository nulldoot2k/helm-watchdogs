# Release gate

## Distribution decision

The project will eventually be released as the community product
`vault-watchdogs`. The public name, chart name, image names, documentation, and
release artifacts must use `vault-watchdogs` consistently.

The `v0.1.0` Observer release may be distributed after the observer gates pass.
The independent key/seal product has a separate release gate below.

## Public release is allowed only after

- Native Watchdogs key and seal service is implemented.
- Cryptographic operation API is tested.
- Guardian quorum and recovery lock are tested.
- Controller recovery state machine is complete.
- Node, pod, PVC, and Raft failure scenarios pass.
- No production key is stored in Kubernetes Secret or `.env`.
- Helm and raw manifest installation are both tested from a clean cluster.
- Upgrade, rollback, and uninstall safety are verified.
- Images and charts have versioned, reproducible builds.
- Security and resource tests pass.
- Community documentation and migration runbooks are complete.

## Current phase

Observer release candidate:

```text
source implementation -> isolated Kubernetes validation -> Helm apply -> failure tests
```

The current release must be described as an Observer. Do not describe it as a
KMS, Transit, HSM, or native seal replacement until the independent key/seal
gates pass.
