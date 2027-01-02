#!/usr/bin/env python3
import json
import hmac
import os
import signal
import ssl
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import quote
import urllib.error
import urllib.request
from provider import configured_provider, KeyProviderError


def integer_env(name, default, minimum=1):
    try:
        value = int(os.getenv(name, str(default)))
    except ValueError as exc:
        raise SystemExit(f"{name} must be an integer") from exc
    if value < minimum:
        raise SystemExit(f"{name} must be >= {minimum}")
    return value


NS = os.getenv("WATCHDOG_NAMESPACE", "vault")
VAULT_LABEL_SELECTOR = os.getenv("VAULT_LABEL_SELECTOR", "app.kubernetes.io/name=vault")
VAULT_STATEFULSET = os.getenv("VAULT_STATEFULSET", "vault")
LEASE_NS = os.getenv("LEASE_NAMESPACE", os.getenv("POD_NAMESPACE", "watchdogs"))
POD_NAME = os.getenv("POD_NAME", "unknown")
LEASE_NAME = os.getenv("LEASE_NAME", "watchdogs-leader")
VAULT_SERVICE = os.getenv("VAULT_SERVICE", "vault-active")
VAULT_SCHEME = os.getenv("VAULT_SCHEME", "http").lower()
VAULT_PORT = integer_env("VAULT_PORT", 8200)
VAULT_CA_FILE = os.getenv("VAULT_CA_FILE", "")
VAULT_INTERNAL_SERVICE = os.getenv(
    "VAULT_INTERNAL_SERVICE", f"{VAULT_STATEFULSET}-internal.{NS}.svc"
)
VAULT_TLS_SERVER_NAME = os.getenv("VAULT_TLS_SERVER_NAME", "")
INTERVAL = integer_env("WATCHDOG_INTERVAL_SECONDS", 10)
HEALTH_PORT = integer_env("HEALTH_PORT", 8080)
MODE = os.getenv("WATCHDOG_MODE", "observe").lower()
ROLE = os.getenv("WATCHDOG_ROLE", "controller").strip().lower()
WORKER_TOKEN_FILE = os.getenv("WATCHDOG_WORKER_TOKEN_FILE", "")
KEY_PROVIDER = configured_provider()
AUTO_UNSEAL = os.getenv("AUTO_UNSEAL", "false").lower() == "true"
STOP = threading.Event()
state_lock = threading.Lock()
last_success = 0.0
last_error = ""
last_pod_count = 0

if VAULT_SCHEME not in {"http", "https"}:
    raise SystemExit("VAULT_SCHEME must be http or https")
if MODE not in {"observe", "assist", "managed"}:
    raise SystemExit("WATCHDOG_MODE must be observe, assist, or managed")
if ROLE not in {"api", "controller", "worker"}:
    raise SystemExit("WATCHDOG_ROLE must be api, controller, or worker")
if AUTO_UNSEAL:
    raise SystemExit(
        "AUTO_UNSEAL is not a controller flag; configure transitSeal in Helm values"
    )


def log(event, **fields):
    print(json.dumps({"component": "watchdogs", "event": event, **fields}, sort_keys=True), flush=True)


def request(url, method="GET", body=None, headers=None, context=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
    with urllib.request.urlopen(req, timeout=5, context=context) as response:
        raw = response.read()
        return response.status, json.loads(raw) if raw else {}


def kube(path, method="GET", body=None):
    with open("/var/run/secrets/kubernetes.io/serviceaccount/token", encoding="utf-8") as token_file:
        token = token_file.read().strip()
    ca = "/var/run/secrets/kubernetes.io/serviceaccount/ca.crt"
    context = ssl.create_default_context(cafile=ca)
    headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
    _, result = request(f"https://kubernetes.default.svc{path}", method, body, headers, context)
    return result


def record_progress(error=""):
    global last_success, last_error
    with state_lock:
        last_success = time.time()
        last_error = error


def leader_check():
    path = (
        f"/apis/coordination.k8s.io/v1/namespaces/{quote(LEASE_NS, safe='')}"
        f"/leases/{quote(LEASE_NAME, safe='')}"
    )
    now = time.time()
    now_iso = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    desired = {
        "apiVersion": "coordination.k8s.io/v1",
        "kind": "Lease",
        "metadata": {"name": LEASE_NAME, "namespace": LEASE_NS},
        "spec": {
            "holderIdentity": POD_NAME,
            "leaseDurationSeconds": 30,
            "renewTime": now_iso,
            "acquireTime": now_iso,
            "leaderTransitions": 0,
        },
    }
    try:
        lease = kube(path)
        record_progress()
    except urllib.error.HTTPError as exc:
        if exc.code != 404:
            record_progress(str(exc))
            log("lease_read_failed", pod=POD_NAME, status=exc.code)
            return False
        try:
            kube(
                f"/apis/coordination.k8s.io/v1/namespaces/{quote(LEASE_NS, safe='')}/leases",
                "POST",
                desired,
            )
            record_progress()
            log("leadership_acquired", pod=POD_NAME)
            return True
        except Exception as create_exc:
            record_progress(str(create_exc))
            log("lease_create_failed", pod=POD_NAME, error=str(create_exc))
            return False
    except Exception as exc:
        record_progress(str(exc))
        log("lease_read_failed", pod=POD_NAME, error=str(exc))
        return False

    spec = lease.get("spec", {})
    holder = spec.get("holderIdentity")
    renew = spec.get("renewTime")
    try:
        renew_time = datetime.fromisoformat(renew.replace("Z", "+00:00")).timestamp() if renew else 0
        expired = not renew or now - renew_time > int(spec.get("leaseDurationSeconds", 30))
    except (TypeError, ValueError):
        expired = True
    if holder not in (None, POD_NAME) and not expired:
        return False
    desired["metadata"]["resourceVersion"] = lease["metadata"].get("resourceVersion")
    desired["spec"]["leaderTransitions"] = int(spec.get("leaderTransitions", 0)) + (
        0 if holder == POD_NAME else 1
    )
    if holder == POD_NAME:
        desired["spec"]["acquireTime"] = spec.get("acquireTime", now_iso)
    try:
        kube(path, "PUT", desired)
        record_progress()
        if holder != POD_NAME:
            log("leadership_acquired", pod=POD_NAME)
        return True
    except Exception as update_exc:
        record_progress(str(update_exc))
        log("lease_update_failed", pod=POD_NAME, error=str(update_exc))
        return False


def vault_status(pod_ip, pod_name):
    context = None
    host = pod_ip
    if VAULT_SCHEME == "https":
        context = ssl.create_default_context(cafile=VAULT_CA_FILE or None)
        host = (VAULT_TLS_SERVER_NAME or "{pod}." + VAULT_INTERNAL_SERVICE).replace(
            "{pod}", pod_name
        )
    try:
        _, result = request(
            f"{VAULT_SCHEME}://{host}:{VAULT_PORT}/v1/sys/seal-status",
            context=context,
        )
        return result
    except Exception as exc:
        return {"error": str(exc)}


def recovery_action(pod_name, status):
    if not status.get("sealed"):
        return
    cluster_id = status.get("cluster_id") or status.get("cluster_name") or "unknown"
    if MODE == "observe":
        log("incident_detected", pod=pod_name, reason="vault_sealed", action="observe_only")
        return
    if KEY_PROVIDER is None:
        log(
            "recovery_blocked",
            pod=pod_name,
            reason="key_provider_not_configured",
            mode=MODE,
        )
        return
    try:
        provider_health = KEY_PROVIDER.health()
        if MODE == "assist":
            log(
                "recovery_action_required",
                pod=pod_name,
                reason="vault_sealed",
                provider_healthy=provider_health,
            )
            return
        operation = KEY_PROVIDER.submit_operation(
            {"action": "unseal", "cluster_id": cluster_id, "node_id": pod_name,
             "nonce": status.get("nonce", "") or "incident"}
        )
        log(
            "recovery_requested",
            pod=pod_name,
            cluster_id=cluster_id,
            operation_id=operation.get("operation_id") or operation.get("id"),
            operation_status=operation.get("status"),
        )
    except KeyProviderError as exc:
        log("recovery_provider_failed", pod=pod_name, error=str(exc))


def node_status(node_name):
    if not node_name:
        return {"name": "", "ready": None}
    try:
        node = kube(f"/api/v1/nodes/{quote(node_name, safe='')}")
        conditions = node.get("status", {}).get("conditions", [])
        ready = next((item.get("status") == "True" for item in conditions if item.get("type") == "Ready"), None)
        return {"name": node_name, "ready": ready}
    except Exception as exc:
        return {"name": node_name, "error": str(exc)}


def pvc_status(claim_name):
    if not claim_name:
        return {"name": "", "phase": None}
    try:
        pvc = kube(f"/api/v1/namespaces/{quote(NS, safe='')}/persistentvolumeclaims/{quote(claim_name, safe='')}")
        return {
            "name": claim_name,
            "uid": pvc.get("metadata", {}).get("uid"),
            "phase": pvc.get("status", {}).get("phase"),
            "storage_class": pvc.get("spec", {}).get("storageClassName"),
        }
    except Exception as exc:
        return {"name": claim_name, "error": str(exc)}


def pod_inventory(pod):
    volumes = pod.get("spec", {}).get("volumes", [])
    pvcs = [item.get("persistentVolumeClaim", {}).get("claimName") for item in volumes]
    pvcs = [claim for claim in pvcs if claim]
    return {
        "pod": pod.get("metadata", {}).get("name"),
        "node": node_status(pod.get("spec", {}).get("nodeName")),
        "pvcs": [pvc_status(claim) for claim in pvcs],
    }


def reconcile():
    global last_success, last_error, last_pod_count
    if not leader_check():
        return
    pods = kube(
        f"/api/v1/namespaces/{quote(NS, safe='')}/pods"
        f"?labelSelector={quote(VAULT_LABEL_SELECTOR, safe='=,')}"
    )
    items = pods.get("items", [])
    running = 0
    status_errors = []
    for pod in items:
        name = pod["metadata"]["name"]
        phase = pod.get("status", {}).get("phase")
        ip = pod.get("status", {}).get("podIP")
        if phase == "Running" and ip:
            running += 1
            status = vault_status(ip, name)
            if status.get("error"):
                status_errors.append(f"{name}: {status['error']}")
            else:
                recovery_action(name, status)
            inventory = pod_inventory(pod)
            log(
                "pod_status",
                pod=name,
                phase=phase,
                sealed=status.get("sealed"),
                initialized=status.get("initialized"),
                status_error=status.get("error"),
            )
            log("pod_inventory", **inventory)
        else:
            log("pod_not_ready", pod=name, phase=phase)
    if running == 0:
        log("cluster_not_ready")
        status_errors.append("no running Vault pods")
    with state_lock:
        last_pod_count = len(items)
        last_error = "; ".join(status_errors)


class HealthHandler(BaseHTTPRequestHandler):
    def do_PUT(self):
        # Vault's Transit seal uses PUT for encrypt/decrypt writes.
        self.do_POST()

    def do_GET(self):
        with state_lock:
            age = time.time() - last_success if last_success else None
            error = last_error
            pod_count = last_pod_count
        if self.path == "/healthz":
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"ok\n")
            return
        if self.path == "/readyz":
            # Stay ready while Vault is unhealthy so the watchdog can continue
            # reporting the incident instead of being removed from service.
            ready = ROLE != "controller" or (
                age is not None and age <= max(INTERVAL * 3, 30)
            )
            self.send_response(200 if ready else 503)
            self.end_headers()
            self.wfile.write(("ready\n" if ready else "not ready\n").encode())
            return
        if self.path == "/metrics":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; version=0.0.4")
            self.end_headers()
            self.wfile.write(f"watchdogs_observed_pods {pod_count}\n".encode())
            return
        if ROLE == "worker" and self.path == "/v1/operations":
            self.send_response(405)
            self.send_header("Allow", "POST")
            self.end_headers()
            return
        self.send_response(404)
        self.end_headers()

    def do_POST(self):
        if ROLE == "api" and self.path.startswith("/v1/transit/"):
            from transit import TransitError, authorized, encrypt as transit_encrypt, decrypt as transit_decrypt, key_name_allowed
            if not authorized(self.headers) or not key_name_allowed(self.path):
                log("transit_request_rejected", path=self.path)
                self.send_response(403)
                self.end_headers()
                return
            length = int(self.headers.get("Content-Length", "0"))
            if length <= 0 or length > 1024 * 1024:
                self.send_response(400)
                self.end_headers()
                return
            try:
                payload = json.loads(self.rfile.read(length))
                if self.path.startswith("/v1/transit/encrypt/"):
                    response = transit_encrypt(payload)
                elif self.path.startswith("/v1/transit/decrypt/"):
                    response = transit_decrypt(payload)
                else:
                    raise TransitError("unsupported transit operation")
                status_code = 200
                log("transit_operation", path=self.path, status=status_code)
            except (ValueError, TransitError) as exc:
                response = {"errors": [str(exc)]}
                status_code = 400
                log("transit_operation_failed", path=self.path, error=str(exc))
            self.send_response(status_code)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps(response).encode())
            return
        if ROLE != "worker" or self.path != "/v1/operations":
            self.send_response(404)
            self.end_headers()
            return
        if not WORKER_TOKEN_FILE:
            self.send_response(503)
            self.end_headers()
            return
        with open(WORKER_TOKEN_FILE, encoding="utf-8") as token_file:
            expected = token_file.read().strip()
        supplied = self.headers.get("Authorization", "")
        if not expected or not hmac.compare_digest(supplied, f"Bearer {expected}"):
            self.send_response(401)
            self.end_headers()
            return
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0 or length > 16384:
            self.send_response(400)
            self.end_headers()
            return
        try:
            payload = json.loads(self.rfile.read(length))
            if KEY_PROVIDER is None:
                raise KeyProviderError("key provider is not configured")
            operation = KEY_PROVIDER.submit_operation(payload)
            response = {
                "accepted": True,
                "operation_id": operation.get("operation_id") or operation.get("id"),
                "status": operation.get("status"),
            }
            status_code = 202
        except (ValueError, KeyProviderError) as exc:
            response = {"accepted": False, "error": str(exc)}
            status_code = 400
        except Exception as exc:
            response = {"accepted": False, "error": str(exc)}
            status_code = 502
        self.send_response(status_code)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(response).encode())

    def log_message(self, *_args):
        return


def handle_signal(signum, _frame):
    log("stopping", signal=signum)
    STOP.set()


def main():
    global last_error
    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)
    health_server = ThreadingHTTPServer(("0.0.0.0", HEALTH_PORT), HealthHandler)
    threading.Thread(target=health_server.serve_forever, daemon=True).start()
    log(
        "started",
        role=ROLE,
        namespace=NS,
        interval=INTERVAL,
        vault_service=VAULT_SERVICE,
        vault_scheme=VAULT_SCHEME,
        health_port=HEALTH_PORT,
        mode=MODE,
        vault_statefulset=VAULT_STATEFULSET,
        key_provider=bool(KEY_PROVIDER),
    )
    while not STOP.is_set():
        try:
            if ROLE == "controller":
                reconcile()
        except Exception as exc:
            with state_lock:
                last_error = str(exc)
            log("reconcile_failed", error=str(exc))
        STOP.wait(INTERVAL)
    health_server.shutdown()


if __name__ == "__main__":
    main()
