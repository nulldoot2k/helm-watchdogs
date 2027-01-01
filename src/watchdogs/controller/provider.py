"""Key-provider boundary for Watchdogs.

The controller never receives or stores raw key material. A client can attach
an external key service through this interface; the Observer release does not
invoke mutating key operations yet.
"""

import json
import os
import ssl
import urllib.request


class KeyProviderError(RuntimeError):
    pass


class KeyProvider:
    def health(self):
        raise NotImplementedError

    def begin_unseal(self, cluster_id, node_id, nonce):
        raise NotImplementedError


class ExternalHTTPKeyProvider(KeyProvider):
    """Short-lived operation-handle API for a client-owned key service."""

    def __init__(self, endpoint, ca_file="", token_file=""):
        self.endpoint = endpoint.rstrip("/")
        self.ca_file = ca_file
        self.token_file = token_file

    def _request(self, path, method="GET", body=None):
        data = None if body is None else json.dumps(body).encode()
        headers = {"Content-Type": "application/json"}
        if self.token_file:
            with open(self.token_file, encoding="utf-8") as token_file:
                headers["Authorization"] = f"Bearer {token_file.read().strip()}"
        context = ssl.create_default_context(cafile=self.ca_file or None)
        request = urllib.request.Request(
            f"{self.endpoint}{path}", data=data, method=method, headers=headers
        )
        try:
            with urllib.request.urlopen(request, timeout=5, context=context) as response:
                raw = response.read()
                return json.loads(raw) if raw else {}
        except Exception as exc:
            raise KeyProviderError(str(exc)) from exc

    def health(self):
        return self._request("/v1/health")

    def begin_unseal(self, cluster_id, node_id, nonce):
        return self._request(
            "/v1/unseal/sessions",
            "POST",
            {"cluster_id": cluster_id, "node_id": node_id, "nonce": nonce},
        )


def configured_provider():
    endpoint = os.getenv("KEY_PROVIDER_URL", "").strip()
    if not endpoint:
        return None
    return ExternalHTTPKeyProvider(
        endpoint,
        os.getenv("KEY_PROVIDER_CA_FILE", ""),
        os.getenv("KEY_PROVIDER_TOKEN_FILE", ""),
    )
