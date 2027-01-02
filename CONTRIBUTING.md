# Contributing to Vault Watchdogs

Vault Watchdogs is a public repository, but `main` and release artifacts are
maintainer-controlled.

## Pull requests

- Contributors submit a branch and pull request; direct pushes to `main` are
  not allowed.
- A maintainer must approve every pull request.
- Required CI checks must pass before merge.
- Security-sensitive changes require explicit maintainer review.
- Do not include Vault root tokens, unseal keys, private keys, certificates,
  kubeconfigs, `.env` files, or generated local reports.

## Release policy

- Only maintainers create version tags and publish releases.
- A release requires Helm lint/render, image multi-architecture validation,
  clean-cluster integration tests, Vault HA tests, Watchdogs upgrade tests, and
  public artifact verification.
- Beta capabilities must not be described as production-ready features.

## Local development

Use the disposable Kind environment under `test/`. All generated state stays
local and is ignored by Git.
