import base64
import importlib.util
import pathlib
import plistlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("asc_profiles", ROOT / "tools/asc_profiles.py")
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)


def fake_profile(entitlements, name="Test", team="TEAM123456"):
    plist = plistlib.dumps({
        "Name": name, "UUID": "1111-2222", "TeamIdentifier": [team],
        "DeveloperCertificates": [b"a", b"b"], "Entitlements": entitlements,
    })
    return base64.b64encode(b"\x30\x82binary-header" + plist + b"\x00trailer").decode()


@unittest.skipUnless(shutil.which("openssl"), "openssl is required")
class JwtTests(unittest.TestCase):
    def test_signature_verifies_with_the_public_key(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            ec = tmp / "ec.pem"
            subprocess.run(["openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(ec)],
                           check=True, capture_output=True)
            pkcs8 = subprocess.run(["openssl", "pkcs8", "-topk8", "-nocrypt", "-in", str(ec)],
                                   check=True, capture_output=True).stdout.decode()
            pub = tmp / "pub.pem"
            subprocess.run(["openssl", "ec", "-in", str(ec), "-pubout", "-out", str(pub)],
                           check=True, capture_output=True)

            token = asc.make_jwt(pkcs8, "KEYID12345", "issuer-uuid", now=1_700_000_000)
            header, payload, signature = token.split(".")
            raw = base64.urlsafe_b64decode(signature + "=" * (-len(signature) % 4))
            self.assertEqual(len(raw), 64)

            # Re-encode r||s as DER so openssl can verify it.
            def der_int(value):
                body = value.lstrip(b"\x00") or b"\x00"
                if body[0] & 0x80:
                    body = b"\x00" + body
                return b"\x02" + bytes([len(body)]) + body
            body = der_int(raw[:32]) + der_int(raw[32:])
            sig = tmp / "sig.der"
            sig.write_bytes(b"\x30" + bytes([len(body)]) + body)
            message = tmp / "message"
            message.write_bytes((header + "." + payload).encode())
            verdict = subprocess.run(["openssl", "dgst", "-sha256", "-verify", str(pub), "-signature", str(sig), str(message)],
                                     capture_output=True)
            self.assertEqual(verdict.returncode, 0, verdict.stdout + verdict.stderr)

    def test_der_to_raw_pads_short_integers(self):
        der = b"\x30\x08\x02\x02\x01\x02\x02\x02\x03\x04"
        raw = asc.der_to_raw(der)
        self.assertEqual(raw, (b"\x00" * 30 + b"\x01\x02") + (b"\x00" * 30 + b"\x03\x04"))

    def test_der_to_raw_strips_sign_byte(self):
        der = b"\x30\x44\x02\x21\x00" + b"\xff" * 32 + b"\x02\x1f" + b"\x01" * 31
        raw = asc.der_to_raw(der)
        self.assertEqual(raw[:32], b"\xff" * 32)
        self.assertEqual(raw[32:], b"\x00" + b"\x01" * 31)


class ProfileTests(unittest.TestCase):
    def test_summary_reads_entitlements(self):
        summary = asc.summarize_profile(asc.parse_profile(fake_profile({
            "application-identifier": "TEAM123456.com.example.app",
            asc.GROUPS_KEY: ["group.com.example.app"],
            asc.CONTAINERS_KEY: ["iCloud.com.example.app"],
            "aps-environment": "production",
        })))
        self.assertEqual(summary["team"], "TEAM123456")
        self.assertEqual(summary["app_id"], "TEAM123456.com.example.app")
        self.assertEqual(summary["groups"], ["group.com.example.app"])
        self.assertEqual(summary["containers"], ["iCloud.com.example.app"])
        self.assertEqual(summary["push"], "production")
        self.assertEqual(summary["certs"], 2)

    def test_summary_defaults_when_capabilities_are_missing(self):
        summary = asc.summarize_profile(asc.parse_profile(fake_profile({"application-identifier": "T.x"})))
        self.assertEqual((summary["groups"], summary["containers"], summary["push"]), ([], [], None))

    def test_profile_without_plist_is_rejected(self):
        with self.assertRaises(ValueError):
            asc.parse_profile(base64.b64encode(b"not a profile").decode())


if __name__ == "__main__":
    unittest.main()
