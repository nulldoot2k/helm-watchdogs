# Vault Watchdogs

Vault Watchdogs is a lightweight Kubernetes controller for operating HashiCorp
Vault safely. The current `v0.2.2` candidate observes an existing Vault
cluster, exposes health and metrics, and can provide a narrowly scoped
Transit-compatible seal endpoint for Vault auto-unseal.

It is deliberately non-destructive: it does not receive unseal keys, delete
Vault resources, or mutate Vault state. Vault remains the system of record and
Watchdogs can be installed and removed independently.

## Current capabilities

- Vault pod, seal-status, node, Raft and PVC observation
- Kubernetes Lease leader election for multiple replicas
- Health and readiness probes plus Prometheus-compatible metrics
- Least-privilege Kubernetes RBAC
- Transit-compatible seal provider with AES-GCM, token authentication, and
  key material mounted from a Kubernetes Secret
- Helm chart and rendered Kubernetes manifest installation

This release is not an HSM and must not be marketed as hardware-backed AWS KMS
equivalence. The managed seal profile requires Kubernetes Secret encryption at
rest, strict RBAC, rotation, and an external root-of-trust for production.

## Supported installation

The default profile is observation-only. The managed seal profile is opt-in and
uses `transitSeal.enabled=true`; it does not accept Shamir shares or Vault root
tokens.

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
  --version 0.2.2 \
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
  https://github.com/nulldoot2k/watchdogs/releases/download/v0.2.2/install.yaml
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

## Roadmap

Native Vault seal integration, HSM-backed custody, migration workflows, and a
durable audit plane remain separate hardening work. The managed profile in this
release is the tested Transit-compatible provider described in
[`docs/managed-seal-e2e.md`](docs/managed-seal-e2e.md).

For architecture, security, migration, and installation details, see the
[documentation](docs/), including the [Helm installation guide](docs/helm-installation.md).
