#!/usr/bin/env python3
"""Offline contract tests for the external key-provider boundary."""

import importlib.util
import json
import pathlib
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[2]
PROVIDER_PATH = ROOT / "src" / "watchdogs" / "controller" / "provider.py"
SPEC = importlib.util.spec_from_file_location("watchdogs_provider", PROVIDER_PATH)
provider = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(provider)


class MockProvider(BaseHTTPRequestHandler):
    calls = []

    def do_GET(self):  # noqa: N802
        self.calls.append((self.command, self.path, self.headers.get("Authorization"), None))
        if self.path != "/v1/health":
            self.send_error(404)
            return
        self._json(200, {"healthy": True, "provider": "mock"})

    def do_POST(self):  # noqa: N802
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length))
        self.calls.append((self.command, self.path, self.headers.get("Authorization"), body))
        if self.path != "/v1/unseal/sessions":
            self.send_error(404)
            return
        self._json(202, {"operation_id": "mock-op-001", "status": "accepted"})

    def _json(self, status, body):
        raw = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *_args):
        return


def with_server():
    server = HTTPServer(("127.0.0.1", 0), MockProvider)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def check_raw_key_rejection():
    valid = {"action": "unseal", "cluster_id": "c1", "node_id": "vault-0", "nonce": "n1"}
    provider.validate_operation(valid)
    for field in sorted(provider._RAW_KEY_FIELDS):
        payload = dict(valid)
        payload[field] = "must-never-be-accepted"
        try:
            provider.validate_operation(payload)
        except provider.KeyProviderError:
            continue
        raise AssertionError(f"raw key field was accepted: {field}")


def check_metadata_only_http_contract():
    MockProvider.calls = []
    server = with_server()
    try:
        client = provider.ExternalHTTPKeyProvider(f"http://127.0.0.1:{server.server_port}")
        assert client.health()["healthy"] is True
        result = client.submit_operation(
            {"action": "unseal", "cluster_id": "c1", "node_id": "vault-0", "nonce": "n1"}
        )
        assert result == {"operation_id": "mock-op-001", "status": "accepted"}
        post_calls = [call for call in MockProvider.calls if call[0] == "POST"]
        assert len(post_calls) == 1
        _, path, _, body = post_calls[0]
        assert path == "/v1/unseal/sessions"
        assert body == {"cluster_id": "c1", "node_id": "vault-0", "nonce": "n1"}
    finally:
        server.shutdown()
        server.server_close()


def main():
    check_raw_key_rejection()
    print("PASS provider rejects raw key fields")
    check_metadata_only_http_contract()
    print("PASS provider submits metadata-only operation and returns handle/status")
    print("PASS provider contract suite")


if __name__ == "__main__":
    main()
