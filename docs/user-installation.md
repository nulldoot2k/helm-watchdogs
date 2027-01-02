# Installing Vault Watchdogs

This document is for users installing the released `watchdogs` product.
The default install provides Vault monitoring. The managed seal profile is
opt-in and requires the transitSeal values from `docs/managed-seal-e2e.md`.

## Helm installation

For the public Helm repository:

```bash
helm repo add watchdogs \
  https://nulldoot2k.github.io/watchdogs
helm repo update

helm install watchdogs \
  watchdogs/watchdogs \
  --version 0.2.2 \
  --namespace watchdogs \
  --create-namespace
```

The same chart is also published as an OCI artifact:

```bash
helm install watchdogs \
  oci://ghcr.io/nulldoot2k/watchdogs/watchdogs \
  --version 0.2.2 \
  --namespace watchdogs \
  --create-namespace
```

Use a values file only for deployment-specific settings:

```bash
helm install watchdogs \
  watchdogs/watchdogs \
  --version 0.2.2 \
  --namespace watchdogs \
  --create-namespace \
  -f watchdogs-values.yaml
```

The chart must not require raw keys in `values.yaml`, command-line flags, or
environment variables.

## Manifest installation

Each release publishes a rendered, versioned manifest:

```bash
kubectl apply -f \
  https://github.com/nulldoot2k/watchdogs/releases/download/v0.2.2/install.yaml
```

The manifest creates Watchdogs resources only. It does not delete Vault pods,
PVCs, namespaces, or existing Vault configuration.

## Local chart development

For contributors testing a checkout:

```bash
helm lint charts/watchdogs
helm install watchdogs ./charts/watchdogs \
  --namespace watchdogs \
  --create-namespace
```

## Upgrade and uninstall

```bash
helm upgrade watchdogs \
  watchdogs/watchdogs \
  --version 0.2.2 \
  --namespace watchdogs

helm uninstall watchdogs --namespace watchdogs
```

Uninstall removes Watchdogs resources only. Vault data and PVCs are not part of
the Watchdogs release lifecycle.

## Before production

Read the compatibility, migration, security, backup, and rollback sections of
the release documentation before enabling managed recovery.
