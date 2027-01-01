# Vault Watchdogs

Vault Watchdogs is a lightweight Kubernetes controller for operating HashiCorp
Vault safely. The current `v0.1.1` release observes an existing Vault cluster,
reports health and seal state, inventories Raft pods and PVCs, and exposes
health and metrics endpoints.

It is deliberately non-destructive: it does not receive unseal keys, delete
Vault resources, or mutate Vault state. Vault remains the system of record and
Watchdogs can be installed and removed independently.

## Current capabilities

- Vault pod, seal-status, node, Raft and PVC observation
- Kubernetes Lease leader election for multiple replicas
- Health and readiness probes plus Prometheus-compatible metrics
- Least-privilege Kubernetes RBAC
- External key-provider integration boundary for a future managed mode
- Helm chart and rendered Kubernetes manifest installation

The current release is an operations observer. It is not an AWS KMS, Vault
Transit, HSM, or native Vault seal replacement. Managed recovery and key
operations are tracked separately and are not enabled by this release.

## Supported installation

The current released controller is an observe-only Kubernetes deployment. It
discovers Vault pods, reads seal status, and records structured logs. It does
not require unseal keys and does not delete pods or PVCs by default.

The Vault installation must already exist. By default Watchdogs looks for Vault
pods in namespace `vault` and service `vault-active`; override these values for
another installation.

## Install with Helm

```bash
helm repo add vault-watchdogs \
  https://nulldoot2k.github.io/helm-watchdogs
helm repo update

helm show values vault-watchdogs/vault-watchdogs > values.yaml
# Edit values.yaml when the Vault installation is non-standard.

helm install vault-watchdogs \
  vault-watchdogs/vault-watchdogs \
  --version 0.1.0 \
  --namespace vault-watchdogs \
  --create-namespace \
  --values values.yaml \
  --wait
```

## Verification environment

The disposable Kind environment and integration tests are in [`test/`](test/).
They verify the supported observer contract; generated test keys must never be
used for a real cluster.

```bash
bash test/k8s/scripts/up.sh
bash test/k8s/scripts/init-vault.sh
bash test/test/run.sh healthy
```

## Install with a Kubernetes manifest

```bash
kubectl apply -f \
  https://github.com/nulldoot2k/helm-watchdogs/releases/download/v0.1.1/install.yaml
```

## Upgrade

```bash
helm repo update
helm upgrade vault-watchdogs \
  vault-watchdogs/vault-watchdogs \
  --namespace vault-watchdogs
```

## Uninstall

```bash
helm uninstall vault-watchdogs \
  --namespace vault-watchdogs
```

Uninstalling Watchdogs removes Watchdogs resources only. It does not delete
Vault data, Vault PVCs, or the Vault namespace.

## Roadmap

Managed recovery, native key/seal operations, migration workflows, and a
durable audit plane require additional security design and independent tests.
They are not part of `v0.1.1` and must not be enabled by changing values.

For architecture, security, migration, and installation details, see the
[documentation](docs/), including the [Helm installation guide](docs/helm-installation.md).
