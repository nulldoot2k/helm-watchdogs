# Agent Rules for Vault Watchdogs

These rules apply to every agent working in this repository.

## 1. Request handling

- Read the entire conversation and repository context before acting.
- Maintain a checklist of every unfinished request. Do not silently replace an
  older unfinished request with the newest message.
- Complete the current request, then continue the remaining checklist unless a
  real blocker requires user input.
- Ask a question only when the missing decision changes scope, safety, or the
  resulting API. Otherwise make the smallest reasonable assumption and state it.
- Never claim that work is complete, tested, released, or production-ready
  without direct evidence.
- Report failures plainly, including the exact cause and the next corrective
  action.

## 2. Git, release, and destructive-action policy

- Never run `git commit`, `git push`, create/delete tags, publish packages, or
  create a release unless the user explicitly authorizes that action in the
  current task.
- Local edits, builds, linting, tests, and read-only inspection are allowed
  when they are part of the requested work.
- Before a commit or push, show the files and diff that will be included and
  ask for explicit confirmation unless the user has already explicitly asked
  to commit/push/release.
- Never include client values, kubeconfig files, Vault root tokens, unseal
  keys, private keys, generated certificates, or local test state in Git.
- `vault-tls` and every certificate generated for a local cluster are disposable
  developer fixtures only. They must never be committed, packaged, embedded in
  an image, or reused by a client. Client deployments must use a CA/certificate
  owned by the client; client labs may generate their own separate fixture.
- Preserve unrelated user changes. Do not reset, checkout, clean, or delete
  broad paths to get a clean tree.
- Before destructive operations, identify the exact target, explain impact,
  and obtain confirmation unless the user explicitly requested that exact
  deletion.

## 3. Product boundaries

- Vault Watchdogs is a lightweight, stateless controller. It must not require a
  database, PVC, CRD, Prometheus, KMS, Transit, or HSM for its core observer
  path.
- Vault owns durable data and PVCs. Watchdogs must not delete Vault pods/PVCs
  by default and must never receive raw unseal keys.
- Automatic recovery is only allowed through an explicitly configured,
  authenticated external key provider. Never invent or log key material.
- Clearly distinguish these capabilities in documentation and release notes:
  observer mode, assisted recovery, managed provider workflow, and a complete
  KMS/Transit replacement.

## 4. Developer and client separation

- Developer workflow uses a disposable local Kubernetes cluster, local images,
  test fixtures, and `test/` scripts.
- Client workflow uses only the public Helm repository, published image, and a
  client-owned `values.yaml`.
- Never require a client to build source, use developer kubeconfig, copy private
  keys, or depend on files under `test/`.
- A public/open-source distribution may expose source, signed/versioned tags,
  Helm charts, release notes, and public image artifacts. It must never expose
  secrets, private certificates, root tokens, unseal keys, kubeconfigs, or local
  cluster state. If the source is private, do not describe the project as open
  source; distinguish public artifacts from private source clearly.
- Keep developer defaults and client installation examples separate. A client
  must be able to install with `helm upgrade --install` after configuring Vault
  namespace, service, TLS CA, and optional provider settings.

## 5. Engineering standards

- Prefer the smallest clear implementation with standard-library/runtime
  dependencies where practical.
- Keep the controller fast and bounded: timeouts, retries with backoff,
  bounded logs, bounded remediation attempts, and no unbounded goroutines,
  queues, or polling loops.
- Use least-privilege RBAC and secure pod defaults: non-root, read-only root
  filesystem, dropped capabilities, no privilege escalation, and explicit
  resource requests/limits.
- Treat TLS verification as mandatory when TLS is enabled. Do not disable
  verification to make a test pass. Support per-pod DNS/SNI derivation and an
  explicit `serverName` override.
- Keep values, schema, templates, documentation, and tests synchronized.
- Do not add configuration fields that are not wired, tested, and documented.

## 6. Required validation

Before calling a change ready:

1. Run Helm lint and render both default and TLS configurations.
2. Validate `values.schema.json` and Python syntax/tests.
3. Build the image and verify the required platforms, at minimum
   `linux/amd64` and `linux/arm64`.
4. Install from the same public chart/image a client will use, not only from a
   local checkout.
5. Validate Vault HA: three pods, three Bound PVCs, initialized/unsealed
   state, and a three-member Raft quorum.
6. Validate Watchdogs readiness, leader election, Vault pod/PVC observation,
   RBAC safety, TLS connectivity, and absence of raw key input.
7. Restart a Vault follower and leader. Confirm PVC identity, quorum, Vault
   health, and Watchdogs readiness remain intact.
8. Verify the public Helm index, chart version, chart digest, image manifest,
   and rendered client manifest before announcing a release.

Any failed gate means the release is not ready. A local test pass is not proof
that a public artifact is correct.

## 7. Communication and handoff

- Lead with the current outcome, then list evidence and remaining blockers.
- Use exact commands and expected output for client-facing instructions.
- Never hide a workaround behind production language. Label workarounds,
  local-only assumptions, manual publication, and untested provider paths.
- End a completed task with the changed files, validation performed, and the
  safe next action.

## 8. Competitive and market intelligence

- Treat market monitoring as an ongoing product workstream, not a one-time
  research task. Track AWS KMS, Vault Transit, Vault ecosystem tooling, secret
  management, HA/recovery controllers, observability, and new security tools.
- For every comparison, record the source URL, publisher, date checked,
  product/version, capability evidence, and whether the claim was tested.
- Separate facts, vendor claims, benchmark results, and our own inference.
  Never claim Watchdogs is safer, faster, or stronger without evidence.
- Maintain a capability-gap review: what competitors add, what Watchdogs does
  today, what is missing, and whether the response is code, documentation,
  benchmark, integration, or an explicit decision not to compete.
- Market research must not silently change the product contract. Proposed
  changes still require tests, security review, compatibility review, and an
  explicit release decision.
