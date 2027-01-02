# Watchdogs Seal

Watchdogs is a standalone seal and recovery service for HashiCorp Vault. Vault
is the first supported integration target; `watchdogs` is the product name.

Watchdogs does not replace Vault storage, Raft, or authorization. It protects
the Vault barrier key and lets Vault recover after a pod restart without
requiring an operator to type Shamir shares on every boot.

## Client path A: migrate an existing Shamir Vault

This operation has planned downtime. Take a verified Raft/storage backup first.
The Shamir shares are read from a local protected file only; they are never put
in Helm values, a container image, Git, or a Kubernetes manifest.

Migration is a planned-downtime operation. Create and verify a restorable
backup before starting. Watchdogs never stores or receives the Shamir shares;
the migration script reads them from a protected local file and sends them to
Vault's `/sys/unseal` endpoint with `-migrate`.

First install Watchdogs in its own namespace and create the token Secret used
by the seal profile. Then merge the example values from
[`deploy/client/vault-watchdogs-seal-values.yaml`](../deploy/client/vault-watchdogs-seal-values.yaml)
into the existing Vault values file. The values file must contain the
`seal "transit"` block and `VAULT_TRANSIT_SEAL_TOKEN` environment mapping.

Run the migration only from a controlled workstation:

```bash
WATCHDOGS_BACKUP_ACK=I_HAVE_A_VERIFIED_VAULT_BACKUP \
VAULT_VALUES_FILE=/secure/vault-values-with-watchdogs-seal.yaml \
SHAMIR_KEYS_FILE=/secure/vault-unseal-shares.txt \
VAULT_NAMESPACE=vault VAULT_RELEASE=vault \
KIND_CONTEXT=production-context \
bash test/k8s/scripts/migrate-shamir-to-watchdogs.sh
```

The script stops the whole Raft StatefulSet briefly so every node loads the
new seal, migrates the configured Shamir threshold on each node, waits for
Raft rewrap to finish, and restarts every node to verify automatic recovery.
It supports a three-node or larger StatefulSet. Never commit the share file or
place it in Helm values.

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
