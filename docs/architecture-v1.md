# Watchdogs v1 Architecture

## Product boundary

Watchdogs is a Kubernetes-native Vault operations and resilience control
plane. Its value is continuous context-aware supervision: observe, correlate,
diagnose, choose the smallest safe action, execute it under policy, and verify
the result.

It is not an HSM and must not claim AWS KMS-level hardware custody without an
HSM-backed deployment and independent cryptographic validation.

## Runtime layers

```text
Client/API -> API -> Controller -> Worker -> Vault
                         |          |
                         |          +-- provider/seal operation
                         +-- observe, correlate, policy, leader election
```

### API

Stateless client-facing surface for health, metrics, incident status, and
explicit action requests. It never receives or returns raw key material.

### Controller

The only layer that watches Vault and owns the reconciliation loop. It reads
Vault pod, node, PVC, seal, and Raft context; correlates an incident; applies a
deterministic policy; and submits an idempotent operation to the worker.
Only the Lease holder may initiate a mutating operation.

### Worker

Stateless execution layer with two replicas by default. It validates a short-
lived, signed operation, enforces retry/deadline/idempotency rules, calls the
configured key/seal provider, and returns an operation result. It never scans
Vault independently and never stores plaintext key material.

## Default footprint

```text
watchdogs-api:        Deployment, 1 replica
watchdogs-controller: Deployment, 1 replica
watchdogs-worker:     Deployment, 2 replicas
```

Clients may raise API/controller replicas to 2+ and worker replicas to 3+.
There is no database, CRD, or Watchdogs PVC in the default profile.

## Key custody boundary

The default profile uses an external key/seal provider contract. A standalone
key-custody profile may be added later, but it must declare a durable encrypted
state and a root-of-trust. A system cannot recover a key after process and node
loss while storing no durable trust material anywhere.

## Safety invariants

- No raw key in controller/API logs, metrics, Kubernetes events, or responses.
- No PVC delete or Raft membership mutation as an automatic first action.
- Recovery requires cluster identity, quorum, policy, deadline, and idempotency
  checks.
- Every operation has an ID, nonce, expiry, signature, and audit outcome.
- Vault remains the owner of its Raft data and PVCs.
