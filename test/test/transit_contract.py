#!/usr/bin/env python3
import base64
import os
import tempfile
import unittest

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).parents[2] / "src/watchdogs/controller"))
import transit


class TransitContract(unittest.TestCase):
    def setUp(self):
        self.key = base64.b64encode(b"w" * 32).decode()
        self.tmp = tempfile.NamedTemporaryFile(mode="w", delete=False)
        self.tmp.write(self.key)
        self.tmp.close()
        os.environ["WATCHDOG_TRANSIT_KEY_FILE"] = self.tmp.name
        os.environ["WATCHDOG_TRANSIT_TOKEN"] = "test-token"

    def tearDown(self):
        os.unlink(self.tmp.name)
        os.environ.pop("WATCHDOG_TRANSIT_KEY_FILE", None)
        os.environ.pop("WATCHDOG_TRANSIT_TOKEN", None)

    def test_encrypt_decrypt_round_trip(self):
        plain = base64.b64encode(b"vault seal payload").decode()
        encrypted = transit.encrypt({"plaintext": plain})["data"]["ciphertext"]
        self.assertTrue(encrypted.startswith("vault:v1:"))
        decrypted = transit.decrypt({"ciphertext": encrypted})["data"]["plaintext"]
        self.assertEqual(decrypted, plain)

    def test_bad_associated_data_is_rejected(self):
        plain = base64.b64encode(b"payload").decode()
        with self.assertRaises(transit.TransitError):
            transit.encrypt({"plaintext": plain, "associated_data": "not-base64"})

    def test_token_is_required(self):
        self.assertFalse(transit.authorized({"X-Vault-Token": "wrong"}))
        self.assertTrue(transit.authorized({"X-Vault-Token": "test-token"}))


if __name__ == "__main__":
    unittest.main()
