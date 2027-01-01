# Installation experience

> This document describes the supported installation experience for the
> observe-only `v0.1.0` release. Managed recovery is future work.

## Product rule

Internal architecture may be complex. Client installation must be simple,
safe, and reversible. A client should not need to understand the controller,
Guardian quorum, database schema, or seal implementation to install the
product.

## Helm: recommended path

For a Kubernetes Vault deployment, the normal installation is:

```bash
helm repo add vault-watchdogs https://nulldoot2k.github.io/helm-watchdogs
helm repo update
helm install watchdogs vault-watchdogs/vault-watchdogs \
  --namespace vault-watchdogs \
  --create-namespace \
  --set vault.namespace=vault
```

The chart uses the standard Vault Helm names by default. A client overrides
discovery only when the Vault deployment is non-standard:

```bash
helm install watchdogs vault-watchdogs/vault-watchdogs \
  -n vault-watchdogs --create-namespace \
  --set vault.namespace=security \
  --set vault.statefulSet=custom-vault
```

## Raw manifest: one command

The project publishes a rendered, versioned installation manifest:

```bash
kubectl apply -f \
  https://github.com/nulldoot2k/helm-watchdogs/releases/download/v0.1.0/install.yaml
```

The manifest creates only Watchdogs resources. It must not delete or mutate
Vault resources during installation.

## Verification

After installation, verify the deployment and controller logs:

```bash
kubectl -n vault-watchdogs get pods,svc
kubectl -n vault-watchdogs logs deploy/vault-watchdogs
```

## Safety defaults

- Initial policy is `observe`.
- Vault data and PVCs are never deleted by install or uninstall.
- Failed preflight leaves the existing Vault untouched.
- Uninstall removes Watchdogs resources only.

## Upgrade and rollback

```bash
helm upgrade watchdogs vault-watchdogs/watchdogs -n watchdogs
helm rollback watchdogs 1 -n watchdogs
```

The controller has no database migration step in this release.

## Distribution contract

Every release publishes:

- Helm chart with a short quick-start
- one rendered raw manifest
- version compatibility matrix
- preflight and migration commands
- upgrade and rollback instructions
- uninstall safety statement
