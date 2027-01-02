# Watchdogs source tree

This directory contains the controller source. Helm packaging, Vault examples,
and integration tests remain outside this directory.

```text
src/watchdogs/
└── controller/        observation, health, metrics and leader election
```

The default profile is observe-only. The API role additionally exposes the
opt-in Transit-compatible seal endpoint; it never receives Shamir shares or
Vault root tokens.
