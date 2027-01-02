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
helm repo add watchdogs \
  https://nulldoot2k.github.io/watchdogs
helm repo update
```

Check available releases:

```bash
helm search repo watchdogs/watchdogs --versions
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
  tls:
    enabled: true
    caSecretName: watchdogs-vault-ca
    caKey: ca.crt
    serverName: ""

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

When TLS is enabled, `watchdogs-vault-ca` must already exist in the
`watchdogs` namespace and contain only the client-owned public CA at the
configured `caKey`. Never copy Vault's private TLS key or unseal material.

The optional `metrics.serviceMonitor.enabled` setting requires the
Prometheus Operator `ServiceMonitor` CRD. Leave it `false` when the cluster
does not run that operator; the built-in `/metrics` endpoint remains available.

## Render before installing

```bash
helm template watchdogs \
  watchdogs/watchdogs \
  --namespace watchdogs \
  --values watchdogs-values.yaml
```

## Install

```bash
helm upgrade --install watchdogs \
  watchdogs/watchdogs \
  --version 0.1.6 \
  --namespace watchdogs \
  --create-namespace \
  --values watchdogs-values.yaml \
  --wait
```

Watchdogs is installed in `watchdogs`, not in the Vault namespace. Its
ServiceAccount receives only the permissions required to observe the declared
Vault namespace, read node/PVC identity, and maintain its leader Lease.

## Verify the installation

```bash
kubectl -n watchdogs get pods
kubectl -n watchdogs get lease watchdogs-leader
kubectl -n watchdogs rollout status deployment/watchdogs
kubectl -n watchdogs logs deployment/watchdogs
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
helm upgrade watchdogs \
  watchdogs/watchdogs \
  --namespace watchdogs \
  --values watchdogs-values.yaml \
  --wait

helm uninstall watchdogs --namespace watchdogs
```

Uninstalling Watchdogs removes Watchdogs resources only. It must not remove the
Vault namespace, Vault StatefulSet, Vault PVCs, or Vault data.
