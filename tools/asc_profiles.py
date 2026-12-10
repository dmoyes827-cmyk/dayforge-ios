#!/usr/bin/env python3
"""App Store Connect helper for the DayForge pipeline.

Uses the API key that already uploads builds to TestFlight (ASC_KEY, ASC_KEY_ID and
ASC_ISSUER_ID in the environment) to look at the Apple team, so nobody has to
download and base64-encode provisioning profiles by hand.

    python3 tools/asc_profiles.py inspect [--bundle-id com.dmoyes.dayforge]

Standard library plus the openssl command line tool only.
"""
import argparse
import base64
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com"
GROUPS_KEY = "com.apple.security.application-groups"
CONTAINERS_KEY = "com.apple.developer.icloud-container-identifiers"


# --- Authentication ---------------------------------------------------------

def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(signature, size=32):
    """Convert an ASN.1 DER ECDSA signature to the raw r||s form JWT expects."""
    if signature[0] != 0x30:
        raise ValueError("not a DER sequence")
    i = 2 + (signature[1] & 0x7F if signature[1] & 0x80 else 0)
    parts = []
    for _ in range(2):
        if signature[i] != 0x02:
            raise ValueError("not a DER integer")
        length = signature[i + 1]
        parts.append(int.from_bytes(signature[i + 2:i + 2 + length], "big"))
        i += 2 + length
    return b"".join(p.to_bytes(size, "big") for p in parts)


def make_jwt(key_pem, key_id, issuer_id, now=None):
    now = int(now if now is not None else time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {"iss": issuer_id, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}
    signing_input = (
        b64url(json.dumps(header, separators=(",", ":")).encode())
        + "."
        + b64url(json.dumps(payload, separators=(",", ":")).encode())
    )
    with tempfile.NamedTemporaryFile("w", suffix=".pem") as key_file:
        key_file.write(key_pem)
        key_file.flush()
        result = subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_file.name],
            input=signing_input.encode(), capture_output=True,
        )
    if result.returncode != 0:
        raise SystemExit("Could not sign with the API key (is APP_STORE_CONNECT_API_KEY_BASE64 the .p8 file, base64 encoded?): "
                         + result.stderr.decode(errors="replace").strip())
    return signing_input + "." + b64url(der_to_raw(result.stdout))


def load_token():
    values = {name: os.environ.get(name, "").strip() for name in ("ASC_KEY", "ASC_KEY_ID", "ASC_ISSUER_ID")}
    missing = [name for name, value in values.items() if not value]
    if missing:
        raise SystemExit("Missing environment: " + ", ".join(missing))
    key_pem = base64.b64decode(values["ASC_KEY"]).decode()
    return make_jwt(key_pem, values["ASC_KEY_ID"], values["ASC_ISSUER_ID"])


# --- HTTP -------------------------------------------------------------------

class ApiError(Exception):
    def __init__(self, status, message):
        super().__init__("HTTP %s: %s" % (status, message))
        self.status = status


def api(token, method, path, body=None):
    url = path if path.startswith("http") else API + path
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(
        url, data=data, method=method,
        headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            errors = json.loads(raw).get("errors", [])
        except ValueError:
            errors = []
        detail = "; ".join("%s: %s" % (e.get("code"), e.get("detail") or e.get("title")) for e in errors)
        raise ApiError(error.code, "%s %s -> %s" % (method, path, detail or raw[:300].decode(errors="replace")))
    return json.loads(raw) if raw else {}


def list_all(token, path):
    """Follow pagination and return {'data': [...], 'included': [...]}."""
    data, included, url = [], [], path
    while url:
        page = api(token, "GET", url)
        data.extend(page.get("data", []))
        included.extend(page.get("included", []))
        url = page.get("links", {}).get("next")
    return {"data": data, "included": included}


# --- Provisioning profiles --------------------------------------------------

def parse_profile(content_b64):
    """Return the plist inside a base64 .mobileprovision (a CMS blob wrapping an XML plist)."""
    raw = base64.b64decode(content_b64)
    start, end = raw.find(b"<?xml"), raw.rfind(b"</plist>")
    if start < 0 or end < 0:
        raise ValueError("no property list found in profile")
    return plistlib.loads(raw[start:end + len(b"</plist>")])


def summarize_profile(plist):
    entitlements = plist.get("Entitlements", {})
    return {
        "name": plist.get("Name"),
        "uuid": plist.get("UUID"),
        "team": (plist.get("TeamIdentifier") or [None])[0],
        "app_id": entitlements.get("application-identifier"),
        "groups": list(entitlements.get(GROUPS_KEY, [])),
        "containers": list(entitlements.get(CONTAINERS_KEY, [])),
        "push": entitlements.get("aps-environment"),
        "certs": len(plist.get("DeveloperCertificates", [])),
    }


# --- Reporting --------------------------------------------------------------

class Report:
    def __init__(self):
        self.lines = []

    def add(self, text=""):
        print(text)
        self.lines.append(text)

    def save(self):
        path = os.environ.get("GITHUB_STEP_SUMMARY")
        if path:
            with open(path, "a") as handle:
                handle.write("```\n" + "\n".join(self.lines) + "\n```\n")


def try_list(report, label, token, path):
    try:
        return list_all(token, path)
    except ApiError as error:
        report.add("!! %s: %s" % (label, error))
        return None


def day(value):
    return (value or "?")[:10]


# --- Commands ---------------------------------------------------------------

def cmd_inspect(token, bundle_id):
    report = Report()

    report.add("== App IDs starting with %s ==" % bundle_id)
    bundles = try_list(report, "App IDs", token, "/v1/bundleIds?limit=200")
    if bundles is not None:
        mine = sorted((b for b in bundles["data"] if b["attributes"]["identifier"].startswith(bundle_id)),
                      key=lambda b: b["attributes"]["identifier"])
        if not mine:
            report.add("(none; the team has %d App IDs in total)" % len(bundles["data"]))
        for bundle in mine:
            attrs = bundle["attributes"]
            caps = try_list(report, "capabilities of " + attrs["identifier"], token,
                            "/v1/bundleIds/%s/bundleIdCapabilities?limit=200" % bundle["id"])
            names = sorted(c["attributes"]["capabilityType"] for c in caps["data"]) if caps else ["?"]
            report.add("- %s  name=%r  capabilities: %s" % (attrs["identifier"], attrs.get("name"), ", ".join(names)))

    report.add("")
    report.add("== Provisioning profiles for those App IDs ==")
    profiles = try_list(report, "profiles", token, "/v1/profiles?limit=200&include=bundleId")
    if profiles is not None:
        identifiers = {i["id"]: i["attributes"]["identifier"] for i in profiles["included"] if i["type"] == "bundleIds"}
        shown = 0
        for profile in profiles["data"]:
            attrs = profile["attributes"]
            related = (profile.get("relationships", {}).get("bundleId") or {}).get("data") or {}
            identifier = identifiers.get(related.get("id"), "?")
            if not identifier.startswith(bundle_id):
                continue
            shown += 1
            report.add("- %r  %s  %s  expires %s  for %s" % (
                attrs.get("name"), attrs.get("profileType"), attrs.get("profileState"),
                day(attrs.get("expirationDate")), identifier))
            try:
                summary = summarize_profile(parse_profile(attrs["profileContent"]))
            except (KeyError, ValueError) as error:
                report.add("    (could not read profile: %s)" % error)
                continue
            report.add("    app id: %s" % summary["app_id"])
            report.add("    app groups: %s" % (", ".join(summary["groups"]) or "-"))
            report.add("    iCloud containers: %s" % (", ".join(summary["containers"]) or "-"))
            report.add("    push (aps-environment): %s" % (summary["push"] or "-"))
            report.add("    certificates inside: %d" % summary["certs"])
        if not shown:
            report.add("(none)")

    report.add("")
    report.add("== Certificates ==")
    certs = try_list(report, "certificates", token, "/v1/certificates?limit=200")
    if certs is not None:
        for cert in certs["data"]:
            attrs = cert["attributes"]
            report.add("- %s  expires %s  serial ...%s" % (
                attrs.get("certificateType"), day(attrs.get("expirationDate")), (attrs.get("serialNumber") or "")[-6:]))
        if not certs["data"]:
            report.add("(none)")

    report.add("")
    report.add("== App Store Connect app record for %s ==" % bundle_id)
    apps = try_list(report, "apps", token, "/v1/apps?" + urllib.parse.urlencode({"filter[bundleId]": bundle_id, "limit": 10}))
    if apps is not None:
        for app in apps["data"]:
            report.add("- %r  id=%s  sku=%s" % (app["attributes"].get("name"), app["id"], app["attributes"].get("sku")))
        if not apps["data"]:
            report.add("(none; create the app in App Store Connect with this bundle ID)")

    report.save()
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    inspect = commands.add_parser("inspect", help="print App IDs, capabilities, profiles, certificates and the app record")
    inspect.add_argument("--bundle-id", default=os.environ.get("APP_BUNDLE_ID", "com.dmoyes.dayforge"))
    args = parser.parse_args(argv)

    token = load_token()
    if args.command == "inspect":
        return cmd_inspect(token, args.bundle_id)
    return 2


if __name__ == "__main__":
    sys.exit(main())
