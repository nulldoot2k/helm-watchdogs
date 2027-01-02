# Managed seal E2E

Watchdogs exposes a deliberately narrow Transit-compatible endpoint from the
API workload. Vault calls it during auto-unseal; Watchdogs never receives or
returns Shamir shares or Vault root tokens.

The E2E test uses a separate three-node Vault cluster in `vault-seal` and
verifies:

1. Vault initializes with a Transit seal pointed at `watchdogs.watchdogs.svc`.
2. All three nodes join Raft and report `sealed=false` without manual keys.
3. Each node restarts and auto-unseals again.
4. The provider outage/recovery scenario is run separately and must be
   recorded as a failed-closed result before a production release.

The provider key is mounted from a Kubernetes Secret. For production, that
Secret must be protected by Kubernetes encryption at rest, narrow RBAC,
rotation, backup, and preferably an external root-of-trust. A local Secret is
not an HSM and must not be marketed as hardware-backed KMS custody.

The client-facing installation enables it explicitly:

```yaml
transitSeal:
  enabled: true
  keyName: watchdogs-seal
  keySecretName: watchdogs-transit-key
  keySecretKey: key.b64
  tokenSecretName: watchdogs-transit-token
  tokenSecretKey: token
```

The release gate treats a missing E2E cluster as `SKIP`, never as `PASS`.
