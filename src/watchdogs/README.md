# Watchdogs source tree

This directory contains the controller source. Helm packaging, Vault examples,
and integration tests remain outside this directory.

```text
src/watchdogs/
└── controller/        observation, health, metrics and leader election
```

The controller is intentionally observe-only in `v0.1.0`. It does not receive
raw unseal material and does not mutate Vault resources.
