# Vault seal integration boundary

Watchdogs reads `sys/seal-status` and `sys/health`, and the API role can expose
the narrow Transit-compatible encrypt/decrypt operations used by Vault's
documented `seal "transit"` stanza.

It never accepts, stores, reconstructs, logs, or sends raw unseal/recovery
shares, and never calls `/v1/sys/unseal`.

The client still configures Vault itself through the documented Transit seal
stanza. The Watchdogs service is a compatibility endpoint, not an HSM and not
a claim of native Vault seal code. The three-node E2E test is required before
release.

Run the contract tests:

```bash
PYTHONPATH=src/watchdogs/integrations/vault \
  python3 -m unittest discover -s src/watchdogs/integrations/vault -p 'test_*.py'
```
