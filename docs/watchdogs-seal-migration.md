# Watchdogs Seal

Watchdogs is a standalone seal and recovery service for HashiCorp Vault. Vault
is the first supported integration target; `watchdogs` is the product name.

Watchdogs does not replace Vault storage, Raft, or authorization. It protects
the Vault barrier key and lets Vault recover after a pod restart without
requiring an operator to type Shamir shares on every boot.

## Client path A: existing Shamir Vault

This operation has planned downtime. Take a verified Raft/storage backup first.
The Shamir shares are read from a local protected file only; they are never put
in Helm values, a container image, Git, or a Kubernetes manifest.

The Shamir-to-Watchdogs migration is not part of the supported public release
yet. Do not run an ad-hoc migration script against a client cluster and do not
claim that Watchdogs can consume Shamir shares. Keep the existing Shamir seal
until the migration procedure has passed dedicated backup/restore and Raft
failover certification.

Watchdogs can be installed in observe-only mode beside an existing Shamir Vault.
It monitors the cluster without receiving unseal keys and without changing
Vault state.

## Client path B: install Watchdogs before Vault

Install Watchdogs first, then configure the Vault Helm release with the
Watchdogs Seal block before Vault initialization. Initialize Vault normally;
Vault stores its barrier key through Watchdogs and automatically recovers after
restart. This is the supported managed-seal path in the current release.

The Vault seal block is an upstream compatibility interface. The service,
policy, key custody, AES-GCM implementation, token handling, and operational
workflow belong to Watchdogs. The product is not HashiCorp Transit and is not
AWS KMS.

## Safety rules

- Do not put Shamir shares, Vault root tokens, or seal keys in `values.yaml`.
- Keep Watchdogs in its own namespace.
- Keep the Watchdogs seal key stable; rotation requires an explicit rewrap plan.
- Use TLS/mTLS for production traffic and Kubernetes encryption at rest.
- Treat a failed seal provider as a fail-closed incident; never auto-delete or
  mutate Vault data.
