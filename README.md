# Watchdogs

Watchdogs is a lightweight Kubernetes service for operating HashiCorp Vault
safely. Vault is the first supported integration target. Watchdogs provides
observation, incident detection, and its own managed seal service for Vault
auto-recovery.

It is deliberately non-destructive: it does not delete Vault resources or
mutate Vault data. Vault remains the system of record and Watchdogs can be
installed and removed independently.

## Current capabilities

- Vault pod, seal-status, node, Raft and PVC observation
- Kubernetes Lease leader election for multiple replicas
- Health and readiness probes plus Prometheus-compatible metrics
- Least-privilege Kubernetes RBAC
- Watchdogs Seal service with AES-GCM, token authentication, and explicit key
  custody controls
- Helm chart and rendered Kubernetes manifest installation

Watchdogs is not an HSM and must not be marketed as hardware-backed AWS KMS
equivalence. Production custody requires Kubernetes Secret encryption at rest,
strict RBAC, key rotation, and an external root-of-trust.

## Supported installation

The default profile is observation-only. The managed Watchdogs Seal profile is
opt-in. It does not accept Shamir shares or Vault root tokens through Helm.

The Vault installation must already exist. By default Watchdogs looks for Vault
pods in namespace `vault` and service `vault-active`; override these values for
another installation.

## Install with Helm

```bash
helm repo add watchdogs \
  https://nulldoot2k.github.io/watchdogs
helm repo update

helm show values watchdogs/watchdogs > values.yaml
# Edit values.yaml when the Vault installation is non-standard.

helm install watchdogs \
  watchdogs/watchdogs \
  --version 0.2.15 \
  --namespace watchdogs \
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
  https://github.com/nulldoot2k/watchdogs/releases/download/v0.2.15/install.yaml
```

## Upgrade

```bash
helm repo update
helm upgrade watchdogs \
  watchdogs/watchdogs \
  --namespace watchdogs
```

## Uninstall

```bash
helm uninstall watchdogs \
  --namespace watchdogs
```

Uninstalling Watchdogs removes Watchdogs resources only. It does not delete
Vault data, Vault PVCs, or the Vault namespace.

## Seal migration

For an existing Shamir Vault, use Watchdogs in observe-only mode. Shamir-to-Watchdogs
seal migration is not yet a supported release operation. See the [Watchdogs Seal guide](docs/watchdogs-seal-migration.md).
For a new Vault, install Watchdogs first and configure the Watchdogs Seal
profile before Vault initialization.

For architecture, security, migration, and installation details, see the
[documentation](docs/), including the [Helm installation guide](docs/helm-installation.md).
