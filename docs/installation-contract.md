# Installation contract

This is the supported `v0.2.1` contract. Watchdogs is an independent,
observe-only controller installed beside an existing Kubernetes Vault cluster.
It does not replace Vault seal, Transit, KMS, or HSM in this release.

## Required installation inputs

The client declares:

- Vault namespace
- Vault Service name
- Vault StatefulSet name
- Vault pod label selector
- Vault HTTP or HTTPS configuration

The client does not provide raw production keys in Helm values or manifests.

## Canonical installation flow

```text
install Vault
  -> initialize and unseal Vault
  -> install Watchdogs in a separate namespace
  -> verify pod, seal, Raft and PVC observation
  -> run failure and upgrade tests
```

## Release artifacts

Every release must publish:

- Helm chart
- rendered raw manifests
- compatibility matrix
- upgrade and uninstall runbook
- signed image and checksum metadata
