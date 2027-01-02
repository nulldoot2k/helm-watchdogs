# Competitive Landscape

This document is maintained as a product workstream. It is not marketing copy.

## Update policy

- Review at least monthly and before every minor/major release.
- Check primary product documentation and release notes first.
- Record the exact date, product version, source URL, and evidence.
- Mark each statement as `fact`, `vendor claim`, `our test`, or `inference`.
- Convert meaningful gaps into a roadmap item, benchmark, integration test, or
  an explicit decision not to compete.

## Comparison dimensions

| Dimension | Watchdogs | AWS KMS | Vault Transit | Other tool |
|---|---|---|---|---|
| Key management boundary | TBD | TBD | TBD | TBD |
| Cryptographic operations | TBD | TBD | TBD | TBD |
| Vault health monitoring | TBD | TBD | TBD | TBD |
| Raft/PVC awareness | TBD | N/A | N/A | TBD |
| Incident correlation | TBD | TBD | TBD | TBD |
| Safe recovery workflow | TBD | TBD | TBD | TBD |
| Policy-based remediation | TBD | TBD | TBD | TBD |
| Data-safety verification | TBD | TBD | TBD | TBD |
| Deployment footprint | TBD | TBD | TBD | TBD |
| Kubernetes integration | TBD | TBD | TBD | TBD |

## Evidence log

| Checked at (UTC) | Product/version | Source | Type | Finding | Action |
|---|---|---|---|---|---|
| 2027-01-02 | Watchdogs v0.2.15 | Local release gate | our test | Vault HA/TLS observation, managed seal E2E, and Watchdogs upgrade safety pass | Keep as regression gate |

