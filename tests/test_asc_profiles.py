import base64
import contextlib
import hashlib
import importlib.util
import io
import os
import pathlib
import plistlib
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("asc_profiles", ROOT / "tools/asc_profiles.py")
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)

TEAM = "TEAM123456"
BUNDLE = "com.example.app"
SIGNING_CERT = b"signing-certificate"
OTHER_CERT = b"some-other-certificate"


def fake_profile(entitlements, name="Test", team=TEAM, uuid="1111-2222", certs=(b"a", b"b")):
    plist = plistlib.dumps({
        "Name": name, "UUID": uuid, "TeamIdentifier": [team],
        "DeveloperCertificates": list(certs), "Entitlements": entitlements,
    })
    return base64.b64encode(b"\x30\x82binary-header" + plist + b"\x00trailer").decode()


def app_entitlements(group="group.com.example.app"):
    return {"application-identifier": "%s.%s" % (TEAM, BUNDLE), asc.GROUPS_KEY: [group],
            asc.CONTAINERS_KEY: ["iCloud.com.example.app"], "aps-environment": "production"}


def widget_entitlements(*groups):
    return {"application-identifier": "%s.%s.widgets" % (TEAM, BUNDLE),
            asc.GROUPS_KEY: list(groups or ["group.com.example.app.widgets"])}


def summary_of(entitlements, **kwargs):
    return asc.summarize_profile(asc.parse_profile(fake_profile(entitlements, **kwargs)))


def quietly(function, *args, **kwargs):
    with contextlib.redirect_stdout(io.StringIO()) as output:
        result = function(*args, **kwargs)
    return result, output.getvalue()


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


class ProblemTests(unittest.TestCase):
    def test_complete_profiles_have_no_problems(self):
        self.assertEqual(asc.profile_problems(summary_of(app_entitlements()), TEAM, BUNDLE, full=True), [])
        self.assertEqual(asc.profile_problems(summary_of(widget_entitlements()), TEAM, BUNDLE + ".widgets", full=False), [])

    def test_widget_profile_is_not_an_app_profile(self):
        problems = asc.profile_problems(summary_of(widget_entitlements()), TEAM, BUNDLE, full=True)
        text = "\n".join(problems)
        for expected in ("must be for", "iCloud", "Push"):
            self.assertIn(expected, text)

    def test_other_team_and_missing_group_are_reported(self):
        summary = summary_of({"application-identifier": "OTHER." + BUNDLE}, team="OTHER")
        self.assertEqual(len(asc.profile_problems(summary, TEAM, BUNDLE, full=False)), 3)


class ChoiceTests(unittest.TestCase):
    def test_shared_group_is_used_by_both(self):
        self.assertEqual(asc.choose_groups(["group.other", "group.com.example.app"], ["group.com.example.app"], BUNDLE),
                         ("group.com.example.app", "group.com.example.app", True))

    def test_any_shared_group_is_better_than_none(self):
        self.assertEqual(asc.choose_groups(["group.zeta", "group.alpha"], ["group.zeta", "group.alpha", "group.x"], BUNDLE),
                         ("group.alpha", "group.alpha", True))

    def test_unshared_groups_each_keep_their_own(self):
        self.assertEqual(asc.choose_groups(["group.com.example.app"], ["group.com.example.app.widgets"], BUNDLE),
                         ("group.com.example.app", "group.com.example.app.widgets", False))

    def test_container_prefers_the_default_name(self):
        self.assertEqual(asc.choose_container(["iCloud.z", "iCloud.com.example.app"], BUNDLE), "iCloud.com.example.app")
        self.assertEqual(asc.choose_container(["iCloud.z", "iCloud.a"], BUNDLE), "iCloud.a")

    def test_explicit_fingerprints_are_normalised(self):
        self.assertEqual(asc.resolve_cert_hashes("AB:CD:EF, 0123"), {"abcdef", "0123"})


def profile_info(bundle, name, entitlements, state="ACTIVE", ptype="IOS_APP_STORE", expires="2027-01-01", certs=(SIGNING_CERT,)):
    return {"id": name, "name": name, "state": state, "type": ptype, "expires": expires, "bundle": bundle,
            "summary": summary_of(entitlements, name=name, certs=certs)}


class PickProfileTests(unittest.TestCase):
    def pick(self, profiles, cert=SIGNING_CERT):
        return asc.pick_profile(profiles, BUNDLE, TEAM, True, {hashlib.sha1(cert).hexdigest()} if cert else set())

    def test_latest_valid_profile_wins(self):
        older = profile_info(BUNDLE, "older", app_entitlements(), expires="2026-01-01")
        newer = profile_info(BUNDLE, "newer", app_entitlements(), expires="2027-01-01")
        found, reasons = self.pick([older, newer])
        self.assertEqual((found["name"], reasons), ("newer", []))

    def test_unusable_profiles_are_skipped_with_a_reason(self):
        found, reasons = self.pick([
            profile_info(BUNDLE, "inactive", app_entitlements(), state="INVALID"),
            profile_info(BUNDLE, "development", app_entitlements(), ptype="IOS_APP_DEVELOPMENT"),
            profile_info(BUNDLE, "widget", widget_entitlements()),
            profile_info(BUNDLE, "foreign cert", app_entitlements(), certs=(OTHER_CERT,)),
            profile_info(BUNDLE + ".widgets", "other app", widget_entitlements()),
        ])
        self.assertIsNone(found)
        text = "\n".join(reasons)
        self.assertIn("'inactive' is invalid", text)
        self.assertIn("'widget' is for", text)
        self.assertIn("'foreign cert' does not include your signing certificate", text)
        # Other profile types and other App IDs are not even considered
        self.assertNotIn("development", text)
        self.assertNotIn("other app", text)

    def test_any_certificate_is_accepted_when_it_is_unknown(self):
        found, _ = self.pick([profile_info(BUNDLE, "p", app_entitlements(), certs=(OTHER_CERT,))], cert=None)
        self.assertEqual(found["name"], "p")


class InstallTests(unittest.TestCase):
    def setUp(self):
        tmp = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, ignore_errors=True)
        self.source, self.installed, self.env = tmp / "src", tmp / "installed", tmp / "env"
        self.source.mkdir()

    def write(self, filename, entitlements, name, uuid):
        (self.source / filename).write_bytes(base64.b64decode(fake_profile(entitlements, name=name, uuid=uuid)))

    def install(self):
        return quietly(asc.cmd_install, BUNDLE, TEAM, str(self.source), str(self.installed), str(self.env))

    def env_values(self):
        return dict(line.split("=", 1) for line in self.env.read_text().splitlines())

    def test_installs_profiles_and_exports_build_settings(self):
        self.write("app.mobileprovision", app_entitlements(), "App Profile", "AAAA-1111")
        self.write("widget.mobileprovision", widget_entitlements("group.com.example.app"), "Widget Profile", "BBBB-2222")
        code, output = self.install()
        self.assertEqual(code, 0, output)
        self.assertTrue((self.installed / "AAAA-1111.mobileprovision").exists())
        self.assertTrue((self.installed / "BBBB-2222.mobileprovision").exists())
        self.assertEqual(self.env_values(), {
            "APP_UUID": "AAAA-1111", "APP_NAME": "App Profile", "WIDGET_UUID": "BBBB-2222", "WIDGET_NAME": "Widget Profile",
            "DAYFORGE_APP_GROUP": "group.com.example.app", "DAYFORGE_WIDGET_GROUP": "group.com.example.app",
            "DAYFORGE_ICLOUD_CONTAINER": "iCloud.com.example.app"})
        self.assertNotIn("::warning::", output)

    def test_widget_keeps_its_own_group_when_nothing_is_shared(self):
        self.write("app.mobileprovision", app_entitlements(), "App Profile", "AAAA-1111")
        self.write("widget.mobileprovision", widget_entitlements(), "Widget Profile", "BBBB-2222")
        code, output = self.install()
        self.assertEqual(code, 0, output)
        self.assertIn("::warning::", output)
        values = self.env_values()
        self.assertEqual(values["DAYFORGE_APP_GROUP"], "group.com.example.app")
        self.assertEqual(values["DAYFORGE_WIDGET_GROUP"], "group.com.example.app.widgets")

    def test_widget_profile_in_the_app_slot_is_an_error(self):
        # What blocked the first deploy: the widget's profile stored as the app's
        self.write("app.mobileprovision", widget_entitlements(), "DayForge Widgets", "BBBB-2222")
        self.write("widget.mobileprovision", widget_entitlements(), "DayForge Widgets", "BBBB-2222")
        code, output = self.install()
        self.assertEqual(code, 1)
        self.assertIn("::error::The app profile 'DayForge Widgets' is for %s.%s.widgets but must be for %s.%s"
                      % (TEAM, BUNDLE, TEAM, BUNDLE), output)
        self.assertFalse(self.env.exists())

    def test_missing_profile_files_are_reported(self):
        code, output = self.install()
        self.assertEqual(code, 1)
        self.assertIn("Cannot read the app profile", output)
        self.assertIn("Cannot read the widget profile", output)


class ApiRetryTests(unittest.TestCase):
    def test_get_retries_transient_timeout(self):
        response = mock.MagicMock()
        response.__enter__.return_value = response
        response.read.return_value = b'{"data":[]}'
        with mock.patch.object(asc.urllib.request, "urlopen",
                               side_effect=[TimeoutError("timed out"), response]) as urlopen, \
             mock.patch.object(asc.time, "sleep"):
            result = asc.api("token", "GET", "/v1/bundleIds")
        self.assertEqual(result, {"data": []})
        self.assertEqual(urlopen.call_count, 2)

    def test_non_get_request_is_not_retried(self):
        with mock.patch.object(asc.urllib.request, "urlopen", side_effect=TimeoutError("timed out")) as urlopen:
            with self.assertRaisesRegex(asc.ToolError, "failed after 1 attempt"):
                asc.api("token", "POST", "/v1/profiles", {"data": {}})
        self.assertEqual(urlopen.call_count, 1)

    def test_get_timeout_exhaustion_is_bounded_and_clear(self):
        with mock.patch.object(asc.urllib.request, "urlopen", side_effect=TimeoutError("timed out")) as urlopen, \
             mock.patch.object(asc.time, "sleep") as sleep:
            with self.assertRaisesRegex(asc.ToolError, "failed after 3 attempt"):
                asc.api("token", "GET", "/v1/bundleIds")
        self.assertEqual(urlopen.call_count, 3)
        self.assertEqual([call.args[0] for call in sleep.call_args_list], [1, 2])


class FakeAppStoreConnect:
    """Just enough of the App Store Connect API for ensure()."""

    def __init__(self):
        self.bundles = {BUNDLE: "bundle-app", BUNDLE + ".widgets": "bundle-widget"}
        self.widget_groups = ["group.com.example.app.widgets"]
        self.profiles, self.created, self.deleted = [], [], []
        self.list_paths = []
        self.reject_creation = False
        self.counter = 0

    def add_profile(self, bundle, name, entitlements, state="ACTIVE", certs=(SIGNING_CERT,)):
        self.counter += 1
        self.profiles.append({
            "id": "profile-%d" % self.counter, "type": "profiles",
            "attributes": {"name": name, "profileState": state, "profileType": "IOS_APP_STORE",
                           "expirationDate": "2027-01-01T00:00:00Z",
                           "profileContent": fake_profile(entitlements, name=name, uuid=name.upper().replace(" ", "-"), certs=certs)},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": self.bundles[bundle]}}},
        })

    def list_all(self, token, path):
        self.list_paths.append(path)
        if path.startswith("/v1/bundleIds/") and "/profiles?" in path:
            resource_id = path.split("/")[3]
            return {"data": [profile for profile in self.profiles
                             if profile["relationships"]["bundleId"]["data"]["id"] == resource_id],
                    "included": []}
        if path.startswith("/v1/bundleIds"):
            return {"data": [{"id": i, "type": "bundleIds", "attributes": {"identifier": n}} for n, i in self.bundles.items()],
                    "included": []}
        if path.startswith("/v1/certificates"):
            return {"data": [{"id": "cert-1", "type": "certificates", "attributes": {
                "certificateContent": base64.b64encode(SIGNING_CERT).decode(), "certificateType": "DISTRIBUTION",
                "serialNumber": "0123456789", "expirationDate": "2027-12-07T00:00:00Z"}}], "included": []}
        if path.startswith("/v1/profiles"):
            return {"data": list(self.profiles),
                    "included": [{"id": i, "type": "bundleIds", "attributes": {"identifier": n}} for n, i in self.bundles.items()]}
        raise AssertionError("unexpected list request " + path)

    def api(self, token, method, path, body=None):
        if method == "DELETE" and path.startswith("/v1/profiles/"):
            profile_id = path.rsplit("/", 1)[1]
            self.deleted += [p["attributes"]["name"] for p in self.profiles if p["id"] == profile_id]
            self.profiles = [p for p in self.profiles if p["id"] != profile_id]
            return {}
        if method == "POST" and path == "/v1/profiles":
            if self.reject_creation:
                raise asc.ApiError(403, "FORBIDDEN_ERROR: this key may not create profiles")
            reference = body["data"]["relationships"]["bundleId"]["data"]["id"]
            identifier = next(n for n, i in self.bundles.items() if i == reference)
            entitlements = app_entitlements() if identifier == BUNDLE else widget_entitlements(*self.widget_groups)
            name = body["data"]["attributes"]["name"]
            self.add_profile(identifier, name, entitlements)
            self.created.append(name)
            return {"data": self.profiles[-1]}
        raise AssertionError("unexpected request %s %s" % (method, path))


class EnsureTests(unittest.TestCase):
    def setUp(self):
        self.out = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.out, ignore_errors=True)
        self.fake = FakeAppStoreConnect()
        for name in ("list_all", "api"):
            patcher = mock.patch.object(asc, name, getattr(self.fake, name))
            patcher.start()
            self.addCleanup(patcher.stop)
        environment = mock.patch.dict(os.environ, {"CERT_P12": "", "GITHUB_STEP_SUMMARY": ""})
        environment.start()
        self.addCleanup(environment.stop)

    def ensure(self, cert_sha1=hashlib.sha1(SIGNING_CERT).hexdigest()):
        return quietly(asc.cmd_ensure, "token", BUNDLE, TEAM, cert_sha1, str(self.out))

    def written(self, filename):
        return asc.summarize_profile(asc.parse_profile_bytes((self.out / filename).read_bytes()))

    def test_uses_existing_profiles_without_creating_any(self):
        self.fake.add_profile(BUNDLE, "App Store", app_entitlements())
        self.fake.add_profile(BUNDLE + ".widgets", "Widgets", widget_entitlements("group.com.example.app"))
        code, output = self.ensure()
        self.assertEqual(code, 0, output)
        self.assertEqual(self.fake.created, [])
        self.assertEqual(self.written("app.mobileprovision")["name"], "App Store")
        self.assertEqual(self.written("widget.mobileprovision")["name"], "Widgets")
        self.assertIn("filter%5Bidentifier%5D=com.example.app%2Ccom.example.app.widgets",
                      self.fake.list_paths[0])
        profile_paths = [path for path in self.fake.list_paths if "/profiles?" in path]
        self.assertEqual(len(profile_paths), 2)
        self.assertTrue(any("/bundle-app/profiles?" in path for path in profile_paths))
        self.assertTrue(any("/bundle-widget/profiles?" in path for path in profile_paths))

    def test_regenerates_profiles_when_the_groups_are_not_shared(self):
        self.fake.add_profile(BUNDLE, "App Store", app_entitlements())
        self.fake.add_profile(BUNDLE + ".widgets", "Widgets", widget_entitlements())
        # The widget App ID has meanwhile been given the app's group in the Apple Developer portal
        self.fake.widget_groups = ["group.com.example.app", "group.com.example.app.widgets"]
        code, output = self.ensure()
        self.assertEqual(code, 0, output)
        self.assertEqual(sorted(self.fake.created), ["DayForge CI App Store", "DayForge CI Widgets App Store"])
        self.assertIn("group.com.example.app", self.written("widget.mobileprovision")["groups"])

    def test_keeps_the_existing_profiles_when_regenerating_is_refused(self):
        self.fake.add_profile(BUNDLE, "App Store", app_entitlements())
        self.fake.add_profile(BUNDLE + ".widgets", "Widgets", widget_entitlements())
        self.fake.reject_creation = True
        code, output = self.ensure()
        self.assertEqual(code, 0, output)
        self.assertIn("::warning::Could not regenerate", output)
        self.assertEqual(self.written("app.mobileprovision")["name"], "App Store")

    def test_creates_a_profile_when_none_includes_the_signing_certificate(self):
        self.fake.add_profile(BUNDLE, "App Store", app_entitlements(), certs=(OTHER_CERT,))
        self.fake.add_profile(BUNDLE, "DayForge CI App Store", app_entitlements(), state="INVALID")
        self.fake.add_profile(BUNDLE + ".widgets", "Widgets", widget_entitlements("group.com.example.app"))
        code, output = self.ensure()
        self.assertEqual(code, 0, output)
        self.assertEqual(self.fake.deleted, ["DayForge CI App Store"])
        self.assertEqual(self.fake.created, ["DayForge CI App Store"])
        self.assertEqual(self.written("app.mobileprovision")["name"], "DayForge CI App Store")
        self.assertEqual(self.written("widget.mobileprovision")["name"], "Widgets")

    def test_missing_app_id_is_reported_and_nothing_is_written(self):
        del self.fake.bundles[BUNDLE + ".widgets"]
        self.fake.add_profile(BUNDLE, "App Store", app_entitlements())
        code, output = self.ensure()
        self.assertEqual(code, 1)
        self.assertIn("::error::App ID %s.widgets does not exist" % BUNDLE, output)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_profile_creation_refused_by_apple_is_an_error(self):
        self.fake.add_profile(BUNDLE, "App Store", app_entitlements())
        self.fake.reject_creation = True
        code, output = self.ensure()
        self.assertEqual(code, 1)
        self.assertIn("::error::HTTP 403", output)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_unknown_certificate_cannot_create_profiles(self):
        code, output = self.ensure(cert_sha1="")
        self.assertEqual(code, 1)
        self.assertIn("signing certificate is unknown", output)
        self.assertEqual(self.fake.created, [])


@unittest.skipUnless(shutil.which("openssl"), "openssl is required")
class CertificateTests(unittest.TestCase):
    def make_p12(self, password):
        tmp = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, tmp, ignore_errors=True)
        key, cert, p12 = tmp / "key.pem", tmp / "cert.pem", tmp / "cert.p12"
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", str(key), "-out", str(cert),
                        "-subj", "/CN=Apple Distribution: Test (TEAM123456)", "-days", "2"], check=True, capture_output=True)
        subprocess.run(["openssl", "pkcs12", "-export", "-inkey", str(key), "-in", str(cert), "-out", str(p12),
                        "-passout", "pass:" + password], check=True, capture_output=True)
        der = subprocess.run(["openssl", "x509", "-in", str(cert), "-outform", "DER"], check=True, capture_output=True).stdout
        return base64.b64encode(p12.read_bytes()).decode(), hashlib.sha1(der).hexdigest()

    def test_reads_the_certificate_fingerprint(self):
        p12, expected = self.make_p12("s3cret")
        info = asc.p12_certificate(p12, "s3cret")
        self.assertEqual(info["sha1"], expected)
        self.assertEqual(info["kind"], "Apple Distribution")

    def test_wrong_password_is_a_clear_error(self):
        p12, _ = self.make_p12("s3cret")
        with self.assertRaises(asc.ToolError):
            asc.p12_certificate(p12, "nope")


class BuildListTests(unittest.TestCase):
    def test_builds_show_version_processing_and_testflight_state(self):
        builds = {
            "data": [
                {"attributes": {"version": "7", "uploadedDate": "2026-12-10T20:33:41-08:00", "processingState": "VALID"},
                 "relationships": {"preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "p1"}},
                                   "buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "b1"}}}},
                {"attributes": {"version": "6", "processingState": "INVALID", "expired": True}, "relationships": {}},
            ],
            "included": [
                {"type": "preReleaseVersions", "id": "p1", "attributes": {"version": "1.0.0"}},
                {"type": "buildBetaDetails", "id": "b1", "attributes": {"internalBuildState": "READY_FOR_BETA_TESTING"}},
            ],
        }
        first, second = asc.describe_builds(builds)
        self.assertEqual(first, "- 1.0.0 (build 7)  uploaded 2026-12-10T20:33  processing: VALID  "
                                "TestFlight, internal testers: READY_FOR_BETA_TESTING")
        self.assertIn("(build 6)", second)
        self.assertIn("processing: INVALID", second)
        self.assertTrue(second.endswith("(expired)"))

    def test_no_builds_gives_no_lines(self):
        self.assertEqual(asc.describe_builds({"data": []}), [])


if __name__ == "__main__":
    unittest.main()
