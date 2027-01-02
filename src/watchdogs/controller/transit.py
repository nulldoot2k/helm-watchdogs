"""Minimal Vault Transit-compatible seal endpoint.

This is deliberately limited to the encrypt/decrypt operations used by Vault's
transit seal. It never exposes key material and requires an explicit token.
The key is supplied as a mounted Kubernetes Secret; production clusters should
protect that Secret with KMS-backed etcd encryption and strict RBAC.
"""

import base64
import binascii
import os
import secrets
from urllib.parse import unquote

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.exceptions import InvalidTag


class TransitError(ValueError):
    pass


def _read_key():
    path = os.getenv("WATCHDOG_TRANSIT_KEY_FILE", "")
    if not path:
        raise TransitError("WATCHDOG_TRANSIT_KEY_FILE is not configured")
    try:
        with open(path, "rb") as key_file:
            raw = key_file.read().strip()
    except OSError as exc:
        raise TransitError("transit key is unavailable") from exc
    try:
        key = base64.b64decode(raw, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise TransitError("transit key must be base64 encoded") from exc
    if len(key) not in (16, 24, 32):
        raise TransitError("transit key must be 128, 192, or 256 bits")
    return key


def authorized(headers):
    expected = os.getenv("WATCHDOG_TRANSIT_TOKEN", "")
    supplied = headers.get("X-Vault-Token", "")
    return bool(expected) and secrets.compare_digest(supplied, expected)


def encrypt(payload):
    plaintext = payload.get("plaintext")
    if not isinstance(plaintext, str) or not plaintext:
        raise TransitError("plaintext must be base64 encoded")
    try:
        data = base64.b64decode(plaintext, validate=True)
    except binascii.Error as exc:
        raise TransitError("plaintext must be base64 encoded") from exc
    aad_value = payload.get("associated_data", "")
    try:
        aad = base64.b64decode(aad_value, validate=True) if aad_value else None
    except binascii.Error as exc:
        raise TransitError("associated_data must be base64 encoded") from exc
    nonce = os.urandom(12)
    ciphertext = AESGCM(_read_key()).encrypt(nonce, data, aad)
    return {"data": {"ciphertext": "vault:v1:" + base64.b64encode(nonce + ciphertext).decode()}}


def decrypt(payload):
    ciphertext = payload.get("ciphertext")
    if not isinstance(ciphertext, str) or not ciphertext.startswith("vault:v1:"):
        raise TransitError("ciphertext must use vault:v1 format")
    try:
        wrapped = base64.b64decode(ciphertext.removeprefix("vault:v1:"), validate=True)
    except binascii.Error as exc:
        raise TransitError("invalid ciphertext") from exc
    if len(wrapped) < 13:
        raise TransitError("invalid ciphertext")
    aad_value = payload.get("associated_data", "")
    try:
        aad = base64.b64decode(aad_value, validate=True) if aad_value else None
        data = AESGCM(_read_key()).decrypt(wrapped[:12], wrapped[12:], aad)
    except InvalidTag as exc:
        raise TransitError("ciphertext authentication failed") from exc
    except (binascii.Error, ValueError) as exc:
        raise TransitError("invalid ciphertext") from exc
    return {"data": {"plaintext": base64.b64encode(data).decode()}}


def key_name_allowed(path):
    prefix = "/v1/transit/"
    if not path.startswith(prefix):
        return False
    parts = path[len(prefix):].split("/")
    return len(parts) == 2 and parts[0] in {"encrypt", "decrypt"} and unquote(parts[1]) == os.getenv("WATCHDOG_TRANSIT_KEY_NAME", "watchdogs-seal")
