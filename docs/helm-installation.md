# Install Watchdogs with Helm

This is the client-facing installation guide for Vault Watchdogs. The client
installs Vault first, then installs Watchdogs in a separate namespace and
declares which Vault cluster Watchdogs is allowed to observe and manage.

Watchdogs does not guess a Vault cluster by scanning the whole Kubernetes
cluster. Explicit values are a safety boundary.

## Requirements

- Kubernetes cluster with the supported version for the Watchdogs release.
- Helm 3.6 or newer.
- Vault already installed in Kubernetes.
- A Vault namespace, StatefulSet, service, and pod label selector.
- An external key service when `assist` or `managed` mode is enabled.

The client does not put a root token, Shamir shares, or raw key material in
Helm values.

## Add the repository

```bash
helm repo add vault-watchdogs \
  https://nulldoot2k.github.io/helm-watchdogs
helm repo update
```

Check available releases:

```bash
helm search repo vault-watchdogs/vault-watchdogs --versions
```

## Prepare client values

For the common Vault installation:

```yaml
vault:
  namespace: vault
  statefulSet: vault
  service: vault-active
  labelSelector: "app.kubernetes.io/name=vault"
  scheme: https
  port: 8200

watchdog:
  replicas: 2
  intervalSeconds: 10
  healthPort: 8080
  mode: observe

keyProvider:
  url: ""
  tokenSecretName: ""
```

If the client uses a different Vault release name or namespace, only these
discovery values change. A comma-containing label selector must be placed in a
values file instead of being passed through an unescaped `--set` expression.

## Render before installing

```bash
helm template vault-watchdogs \
  vault-watchdogs/vault-watchdogs \
  --namespace vault-watchdogs \
  --values watchdogs-values.yaml
```

## Install

```bash
helm upgrade --install vault-watchdogs \
  vault-watchdogs/vault-watchdogs \
  --version 0.1.0 \
  --namespace vault-watchdogs \
  --create-namespace \
  --values watchdogs-values.yaml \
  --wait
```

Watchdogs is installed in `vault-watchdogs`, not in the Vault namespace. Its
ServiceAccount receives only the permissions required to observe the declared
Vault namespace, read node/PVC identity, and maintain its leader Lease.

## Verify the installation

```bash
kubectl -n vault-watchdogs get pods
kubectl -n vault-watchdogs get lease vault-watchdogs-leader
kubectl -n vault-watchdogs rollout status deployment/vault-watchdogs
kubectl -n vault-watchdogs logs deployment/vault-watchdogs
```

Expected behavior in `observe` mode:

- Vault pods are discovered only through the configured selector.
- Node and PVC identity are recorded in structured events.
- Seal and health status are observed.
- No pod or PVC is deleted.
- No raw key is read from a Kubernetes Secret.

## Operating modes

```text
observe  -> monitor and explain
assist   -> propose a safe action and wait for approval
managed  -> execute policy-approved safe actions and verify recovery
```

Start with `observe`. Enable `assist` or `managed` only after the client has
configured the external key service, TLS/mTLS, policy, approval workflow, and
recovery test plan.

## Upgrade and uninstall

```bash
helm repo update
helm upgrade vault-watchdogs \
  vault-watchdogs/vault-watchdogs \
  --namespace vault-watchdogs \
  --values watchdogs-values.yaml \
  --wait

helm uninstall vault-watchdogs --namespace vault-watchdogs
```

Uninstalling Watchdogs removes Watchdogs resources only. It must not remove the
Vault namespace, Vault StatefulSet, Vault PVCs, or Vault data.
