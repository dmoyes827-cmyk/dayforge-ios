#!/usr/bin/env python3
"""App Store Connect helper for the DayForge pipeline.

Uses the API key that already uploads builds to TestFlight (ASC_KEY, ASC_KEY_ID and
ASC_ISSUER_ID in the environment) so nobody has to download and base64-encode
provisioning profiles by hand.

    inspect   read-only report of App IDs, capabilities, profiles, certificates and
              the App Store Connect app record
    ensure    find (or create) App Store profiles for the app and its widget and write
              app.mobileprovision and widget.mobileprovision to --out
    install   validate those two files, install them for Xcode and export the build
              settings (UUIDs, App Group, iCloud container) to a GitHub env file

The signing certificate is read from CERT_P12 and CERT_PASSWORD (base64 .p12) unless
--cert-sha1 is given. Standard library plus the openssl command line tool only.
"""
import argparse
import base64
import hashlib
import json
import os
import plistlib
import re
import shutil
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
CI_PREFIX = "DayForge CI "


class ToolError(Exception):
    """A problem the user can act on; printed without a traceback."""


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
        raise ToolError("Could not sign with the API key (is APP_STORE_CONNECT_API_KEY_BASE64 the .p8 file, base64 encoded?): "
                        + result.stderr.decode(errors="replace").strip())
    return signing_input + "." + b64url(der_to_raw(result.stdout))


def load_token():
    values = {name: os.environ.get(name, "").strip() for name in ("ASC_KEY", "ASC_KEY_ID", "ASC_ISSUER_ID")}
    missing = [name for name, value in values.items() if not value]
    if missing:
        raise ToolError("Missing environment: " + ", ".join(missing))
    try:
        key_pem = base64.b64decode(values["ASC_KEY"]).decode()
    except ValueError:
        raise ToolError("ASC_KEY is not valid base64 of the .p8 key file")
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
    attempts = 3 if method == "GET" else 1
    for attempt in range(attempts):
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                raw = response.read()
            return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as error:
            raw = error.read()
            try:
                errors = json.loads(raw).get("errors", [])
            except ValueError:
                errors = []
            detail = "; ".join("%s: %s" % (e.get("code"), e.get("detail") or e.get("title")) for e in errors)
            api_error = ApiError(error.code, "%s %s -> %s" % (method, path, detail or raw[:300].decode(errors="replace")))
            if method == "GET" and error.code in {429, 500, 502, 503, 504} and attempt + 1 < attempts:
                time.sleep(2 ** attempt)
                continue
            raise api_error
        except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
            if method == "GET" and attempt + 1 < attempts:
                time.sleep(2 ** attempt)
                continue
            raise ToolError("App Store Connect %s %s failed after %d attempt(s): %s" %
                            (method, path, attempt + 1, error)) from error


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

def parse_profile_bytes(raw):
    """Return the plist inside a .mobileprovision (a CMS blob wrapping an XML plist)."""
    start, end = raw.find(b"<?xml"), raw.rfind(b"</plist>")
    if start < 0 or end < 0:
        raise ValueError("no property list found in profile")
    return plistlib.loads(raw[start:end + len(b"</plist>")])


def parse_profile(content_b64):
    return parse_profile_bytes(base64.b64decode(content_b64))


def sha1_hex(der):
    return hashlib.sha1(der).hexdigest()


def summarize_profile(plist):
    entitlements = plist.get("Entitlements", {})
    certificates = plist.get("DeveloperCertificates", [])
    return {
        "name": plist.get("Name"),
        "uuid": plist.get("UUID"),
        "team": (plist.get("TeamIdentifier") or [None])[0],
        "app_id": entitlements.get("application-identifier"),
        "groups": list(entitlements.get(GROUPS_KEY, [])),
        "containers": list(entitlements.get(CONTAINERS_KEY, [])),
        "push": entitlements.get("aps-environment"),
        "certs": len(certificates),
        "cert_sha1s": {sha1_hex(bytes(c)) for c in certificates},
    }


def profile_problems(summary, team_id, bundle_id, full):
    """What a profile lacks for bundle_id. `full` also requires iCloud and push (the app, not the widget)."""
    problems = []
    if summary["team"] != team_id:
        problems.append("belongs to team %s, not %s" % (summary["team"], team_id))
    expected = "%s.%s" % (team_id, bundle_id)
    if summary["app_id"] != expected:
        problems.append("is for %s but must be for %s" % (summary["app_id"], expected))
    if not summary["groups"]:
        problems.append("has no App Group")
    if full and not summary["containers"]:
        problems.append("has no iCloud container")
    if full and not summary["push"]:
        problems.append("has no Push Notifications")
    return problems


def choose_groups(app_groups, widget_groups, bundle_id):
    """Return (app_group, widget_group, shared). The two only share data when they use one group."""
    preferred = "group." + bundle_id
    shared = [g for g in app_groups if g in widget_groups]
    if shared:
        group = preferred if preferred in shared else sorted(shared)[0]
        return group, group, True

    def first(groups):
        return preferred if preferred in groups else sorted(groups)[0]
    return first(app_groups), first(widget_groups), False


def choose_container(containers, bundle_id):
    preferred = "iCloud." + bundle_id
    return preferred if preferred in containers else sorted(containers)[0]


# --- Signing certificate ----------------------------------------------------

def p12_certificate(p12_b64, password):
    """Describe the leaf certificate inside a base64 .p12: sha1, serial, expiry, kind."""
    try:
        blob = base64.b64decode(p12_b64)
    except ValueError:
        raise ToolError("The certificate secret is not valid base64")
    env = dict(os.environ, DF_P12_PASSWORD=password)
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "cert.p12")
        with open(path, "wb") as handle:
            handle.write(blob)
        output = b""
        for extra in ([], ["-legacy"]):
            result = subprocess.run(
                ["openssl", "pkcs12", "-in", path, "-nokeys", "-clcerts", "-passin", "env:DF_P12_PASSWORD"] + extra,
                capture_output=True, env=env)
            if result.returncode == 0 and b"BEGIN CERTIFICATE" in result.stdout:
                output = result.stdout
                break
    if not output:
        raise ToolError("Could not read the certificate secret (wrong password, or not a .p12 file)")
    der = subprocess.run(["openssl", "x509", "-outform", "DER"], input=output, capture_output=True, check=True).stdout
    text = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-serial", "-enddate", "-subject"],
                          input=der, capture_output=True, check=True).stdout.decode(errors="replace")
    fields = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
    kind = re.search(r"CN\s*=\s*([^:,/]+)", fields.get("subject", ""))
    return {
        "sha1": sha1_hex(der),
        "serial": fields.get("serial", "").strip(),
        "expires": fields.get("notAfter", "").strip(),
        "kind": kind.group(1).strip() if kind else "?",
    }


def resolve_cert_hashes(explicit, report=None):
    """SHA-1 fingerprints of the signing certificate, from --cert-sha1 or the CERT_P12 secret."""
    if explicit:
        return {h.strip().lower().replace(":", "") for h in explicit.split(",") if h.strip()}
    p12, password = os.environ.get("CERT_P12", "").strip(), os.environ.get("CERT_PASSWORD", "")
    if not p12:
        return set()
    try:
        info = p12_certificate(p12, password)
    except (ToolError, subprocess.CalledProcessError) as error:
        print("::warning::%s" % error)
        return set()
    if report:
        report.add("Signing certificate: %s, serial ...%s, expires %s" % (info["kind"], info["serial"][-6:], info["expires"]))
    return {info["sha1"]}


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


def describe_certificate(attrs):
    return "%s ...%s expires %s" % (attrs.get("certificateType"), (attrs.get("serialNumber") or "")[-6:],
                                    day(attrs.get("expirationDate")))


def certificate_hashes(items):
    """Map the SHA-1 of each App Store Connect certificate to the certificate resource."""
    hashes = {}
    for item in items:
        content = item["attributes"].get("certificateContent")
        if content:
            hashes[sha1_hex(base64.b64decode(content))] = item
    return hashes


# --- Profiles from the API --------------------------------------------------

def bundle_ids_path(bundle_id):
    identifiers = ",".join((bundle_id, bundle_id + ".widgets"))
    query = urllib.parse.urlencode({"filter[identifier]": identifiers, "limit": 200})
    return "/v1/bundleIds?" + query


def load_profiles(token, bundles):
    profiles = []
    for bundle in bundles:
        identifier = bundle["attributes"]["identifier"]
        path = "/v1/bundleIds/%s/profiles?limit=200" % urllib.parse.quote(bundle["id"], safe="")
        result = list_all(token, path)
        for item in result["data"]:
            attrs = item["attributes"]
            info = {
                "id": item["id"], "name": attrs.get("name") or "", "state": attrs.get("profileState"),
                "type": attrs.get("profileType"), "expires": attrs.get("expirationDate") or "",
                "bundle": identifier, "content": attrs.get("profileContent"),
            }
            try:
                info["summary"] = summarize_profile(parse_profile(info["content"]))
            except (TypeError, ValueError):
                info["summary"] = None
            profiles.append(info)
    return profiles


def pick_profile(profiles, bundle_id, team_id, full, cert_hashes):
    """Best ACTIVE App Store profile for bundle_id, plus why the others were skipped."""
    usable, reasons = [], []
    for info in profiles:
        if info["bundle"] != bundle_id or info["type"] != "IOS_APP_STORE":
            continue
        if info["summary"] is None:
            reasons.append("%r could not be read" % info["name"])
            continue
        problems = profile_problems(info["summary"], team_id, bundle_id, full)
        if info["state"] != "ACTIVE":
            problems.append("is %s" % (info["state"] or "not active").lower())
        if cert_hashes and not (info["summary"]["cert_sha1s"] & cert_hashes):
            problems.append("does not include your signing certificate")
        if problems:
            reasons.append("%r %s" % (info["name"], ", ".join(problems)))
        else:
            usable.append(info)
    usable.sort(key=lambda p: p["expires"], reverse=True)
    return (usable[0] if usable else None), reasons


def create_profile(token, report, profiles, bundle, certificates, team_id, full, cert_hashes, ci_name):
    """Create a fresh App Store profile (deleting our own stale one of the same name)."""
    bundle_id = bundle["attributes"]["identifier"]
    by_hash = certificate_hashes(certificates)
    cert = next((by_hash[digest] for digest in sorted(cert_hashes) if digest in by_hash), None)
    if cert is None:
        raise ToolError("Your signing certificate (APPLE_DISTRIBUTION_CERTIFICATE_BASE64) is not a current certificate of this "
                        "Apple team, so a profile for it cannot be created. Create an Apple Distribution certificate, "
                        "export it as .p12 and update the certificate secrets.")
    for old in profiles:
        if old["name"] == ci_name and old["bundle"] == bundle_id:
            api(token, "DELETE", "/v1/profiles/" + old["id"])
            report.add("%s: removed stale profile %r" % (bundle_id, ci_name))
    body = {"data": {
        "type": "profiles",
        "attributes": {"name": ci_name, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle["id"]}},
            "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]},
        },
    }}
    created = api(token, "POST", "/v1/profiles", body)["data"]
    attrs = created["attributes"]
    info = {
        "id": created["id"], "name": attrs.get("name"), "state": attrs.get("profileState"), "type": "IOS_APP_STORE",
        "expires": attrs.get("expirationDate") or "", "bundle": bundle_id, "content": attrs["profileContent"],
        "created": True,
    }
    info["summary"] = summarize_profile(parse_profile(info["content"]))
    missing = profile_problems(info["summary"], team_id, bundle_id, full)
    if missing:
        raise ToolError("Created profile %r for %s but it %s. Fix the App ID in the Apple Developer portal "
                        "(Identifiers > %s > Capabilities), then run the deploy again."
                        % (info["name"], bundle_id, ", ".join(missing), bundle_id))
    report.add("%s: created profile %r" % (bundle_id, info["name"]))
    return info


def ensure_profile(token, report, profiles, bundles, certificates, bundle_id, team_id, full, cert_hashes, ci_name, force=False):
    bundle = bundles.get(bundle_id)
    if bundle is None:
        raise ToolError("App ID %s does not exist. Create it under Certificates, Identifiers & Profiles > Identifiers." % bundle_id)
    if not force:
        found, reasons = pick_profile(profiles, bundle_id, team_id, full, cert_hashes)
        if found:
            report.add("%s: using profile %r (expires %s)" % (bundle_id, found["name"], day(found["expires"])))
            return found
        for reason in reasons:
            report.add("%s: skipped profile %s" % (bundle_id, reason))
    if not cert_hashes:
        raise ToolError("No usable App Store profile for %s, and the signing certificate is unknown so a new one cannot be created." % bundle_id)
    return create_profile(token, report, profiles, bundle, certificates, team_id, full, cert_hashes, ci_name)


def describe_builds(builds):
    """One line per build, from /v1/builds requested with include=preReleaseVersion,buildBetaDetail."""
    included = {(item["type"], item["id"]): item.get("attributes", {}) for item in builds.get("included", [])}

    def related(build, name):
        ref = (build.get("relationships", {}).get(name) or {}).get("data")
        return included.get((ref["type"], ref["id"]), {}) if ref else {}

    lines = []
    for build in builds.get("data", []):
        attrs = build["attributes"]
        lines.append("- %s (build %s)  uploaded %s  processing: %s  TestFlight, internal testers: %s%s" % (
            related(build, "preReleaseVersion").get("version", "?"), attrs.get("version", "?"),
            (attrs.get("uploadedDate") or "?")[:16], attrs.get("processingState", "?"),
            related(build, "buildBetaDetail").get("internalBuildState", "-"),
            "  (expired)" if attrs.get("expired") else ""))
    return lines


# --- Commands ---------------------------------------------------------------

def cmd_inspect(token, bundle_id):
    report = Report()
    p12_hash = None
    p12, password = os.environ.get("CERT_P12", "").strip(), os.environ.get("CERT_PASSWORD", "")
    if p12:
        report.add("== Certificate in the APPLE_DISTRIBUTION_CERTIFICATE_BASE64 secret ==")
        try:
            info = p12_certificate(p12, password)
            p12_hash = info["sha1"]
            report.add("%s, serial ...%s, expires %s" % (info["kind"], info["serial"][-6:], info["expires"]))
        except (ToolError, subprocess.CalledProcessError) as error:
            report.add("!! %s" % error)
        report.add("")

    report.add("== App IDs starting with %s ==" % bundle_id)
    bundles = try_list(report, "App IDs", token, bundle_ids_path(bundle_id))
    mine = []
    if bundles is not None:
        mine = sorted((b for b in bundles["data"] if b["attributes"]["identifier"].startswith(bundle_id)),
                      key=lambda b: b["attributes"]["identifier"])
        if not mine:
            report.add("(none; the team has %d App IDs in total)" % len(bundles["data"]))
        for bundle in mine:
            attrs = bundle["attributes"]
            caps = try_list(report, "capabilities of " + attrs["identifier"], token,
                            "/v1/bundleIds/%s/bundleIdCapabilities" % bundle["id"])
            names = sorted(c["attributes"]["capabilityType"] for c in caps["data"]) if caps else ["?"]
            report.add("- %s  name=%r  capabilities: %s" % (attrs["identifier"], attrs.get("name"), ", ".join(names)))

    certs = try_list(report, "certificates", token, "/v1/certificates?limit=200")
    known = certificate_hashes(certs["data"]) if certs is not None else {}

    report.add("")
    report.add("== Provisioning profiles for those App IDs ==")
    try:
        profiles = load_profiles(token, mine) if mine else []
    except (ApiError, ToolError) as error:
        report.add("!! profiles: %s" % error)
        profiles = []
    shown = 0
    for profile in profiles:
        if not profile["bundle"].startswith(bundle_id):
            continue
        shown += 1
        report.add("- %r  %s  %s  expires %s  for %s" % (
            profile["name"], profile["type"], profile["state"], day(profile["expires"]), profile["bundle"]))
        summary = profile["summary"]
        if summary is None:
            report.add("    (could not read profile)")
            continue
        report.add("    app id: %s" % summary["app_id"])
        report.add("    app groups: %s" % (", ".join(summary["groups"]) or "-"))
        report.add("    iCloud containers: %s" % (", ".join(summary["containers"]) or "-"))
        report.add("    push (aps-environment): %s" % (summary["push"] or "-"))
        for digest in sorted(summary["cert_sha1s"]):
            cert = known.get(digest)
            label = describe_certificate(cert["attributes"]) if cert else "not a current certificate of this team"
            report.add("    certificate: %s%s" % (label, "  <- your secret's certificate" if digest == p12_hash else ""))
    if not shown:
        report.add("(none)")

    report.add("")
    report.add("== Certificates (revoked ones are not listed by Apple) ==")
    if certs is not None:
        for digest, cert in known.items():
            report.add("- %s%s" % (describe_certificate(cert["attributes"]), "  <- your secret's certificate" if digest == p12_hash else ""))
        if not certs["data"]:
            report.add("(none)")
        if p12_hash and p12_hash not in known:
            report.add("!! The certificate in your secret is NOT among these (revoked, expired or from another team)")

    report.add("")
    report.add("== App Store Connect app record for %s ==" % bundle_id)
    apps = try_list(report, "apps", token, "/v1/apps?" + urllib.parse.urlencode({"filter[bundleId]": bundle_id, "limit": 10}))
    if apps is not None:
        for app in apps["data"]:
            report.add("- %r  id=%s  sku=%s" % (app["attributes"].get("name"), app["id"], app["attributes"].get("sku")))
        if not apps["data"]:
            report.add("(none; create the app in App Store Connect with this bundle ID)")
        else:
            report.add("")
            report.add("== Latest builds uploaded (newest first) ==")
            query = urllib.parse.urlencode({"filter[app]": apps["data"][0]["id"], "sort": "-uploadedDate", "limit": 5,
                                            "include": "preReleaseVersion,buildBetaDetail"})
            try:
                lines = describe_builds(api(token, "GET", "/v1/builds?" + query))
            except ApiError as error:
                lines = ["!! builds: %s" % error]
            for line in lines or ["(none yet; an upload takes a few minutes to appear)"]:
                report.add(line)

    report.save()
    return 0


def targets(bundle_id):
    """(label, bundle ID, needs iCloud and push, name for profiles we create, output file)"""
    return (("app", bundle_id, True, CI_PREFIX + "App Store", "app.mobileprovision"),
            ("widget", bundle_id + ".widgets", False, CI_PREFIX + "Widgets App Store", "widget.mobileprovision"))


def cmd_ensure(token, bundle_id, team_id, cert_sha1, out_dir):
    report = Report()
    cert_hashes = resolve_cert_hashes(cert_sha1, report)
    bundles = {b["attributes"]["identifier"]: b for b in list_all(token, bundle_ids_path(bundle_id))["data"]}
    certificates = list_all(token, "/v1/certificates?limit=200")["data"]
    target_bundles = [bundles[identifier] for _, identifier, *_ in targets(bundle_id) if identifier in bundles]
    profiles = load_profiles(token, target_bundles)

    chosen, failures = {}, []
    for label, identifier, full, ci_name, _ in targets(bundle_id):
        try:
            chosen[label] = ensure_profile(token, report, profiles, bundles, certificates, identifier, team_id, full,
                                           cert_hashes, ci_name)
        except (ToolError, ApiError) as error:
            failures.append(str(error))

    if len(chosen) == 2 and cert_hashes:
        _, _, shared = choose_groups(chosen["app"]["summary"]["groups"], chosen["widget"]["summary"]["groups"], bundle_id)
        if not shared:
            # An App ID may have been changed after its profile was made; fresh profiles pick that up
            report.add("The app and widget profiles share no App Group; regenerating them in case the App IDs changed")
            for label, identifier, full, ci_name, _ in targets(bundle_id):
                if chosen[label].get("created"):
                    continue
                try:
                    chosen[label] = ensure_profile(token, report, profiles, bundles, certificates, identifier, team_id,
                                                   full, cert_hashes, ci_name, force=True)
                except (ToolError, ApiError) as error:
                    print("::warning::Could not regenerate the %s profile: %s" % (label, error))

    if not failures:
        os.makedirs(out_dir, exist_ok=True)
        for label, _, _, _, filename in targets(bundle_id):
            with open(os.path.join(out_dir, filename), "wb") as handle:
                handle.write(base64.b64decode(chosen[label]["content"]))
    report.save()
    for failure in failures:
        print("::error::" + failure)
    return 1 if failures else 0


def cmd_install(bundle_id, team_id, directory, profiles_dir, env_file):
    report = Report()
    summaries, errors = {}, []
    for label, identifier, full, _, filename in targets(bundle_id):
        path = os.path.join(directory, filename)
        try:
            with open(path, "rb") as handle:
                summary = summarize_profile(parse_profile_bytes(handle.read()))
        except (OSError, ValueError) as error:
            errors.append("Cannot read the %s profile (%s): %s" % (label, filename, error))
            continue
        summaries[label] = (summary, path)
        report.add("%s profile: name=%r app id=%s" % (label, summary["name"], summary["app_id"]))
        report.add("  app groups: %s" % (", ".join(summary["groups"]) or "-"))
        report.add("  iCloud containers: %s" % (", ".join(summary["containers"]) or "-"))
        for problem in profile_problems(summary, team_id, identifier, full):
            errors.append("The %s profile '%s' %s. Use the profile for %s, or let the workflow fetch it from App Store Connect."
                          % (label, summary["name"], problem, identifier))
    if errors:
        for error in errors:
            print("::error::" + error)
        return 1

    app, widget = summaries["app"][0], summaries["widget"][0]
    app_group, widget_group, shared = choose_groups(app["groups"], widget["groups"], bundle_id)
    container = choose_container(app["containers"], bundle_id)
    if not shared:
        print("::warning::The app profile (%s) and widget profile (%s) share no App Group, so widgets will not see the "
              "app's data yet. In the Apple Developer portal open Identifiers > %s.widgets > App Groups, tick %s, save, "
              "and run the deploy again; the profile is regenerated automatically."
              % (", ".join(app["groups"]), ", ".join(widget["groups"]), bundle_id, app_group))
    report.add("Building with App Group %s (app) / %s (widget) and iCloud container %s" % (app_group, widget_group, container))

    os.makedirs(profiles_dir, exist_ok=True)
    lines = []
    for label, (summary, path) in summaries.items():
        shutil.copyfile(path, os.path.join(profiles_dir, summary["uuid"] + ".mobileprovision"))
        lines += ["%s_UUID=%s" % (label.upper(), summary["uuid"]), "%s_NAME=%s" % (label.upper(), summary["name"])]
    lines += ["DAYFORGE_APP_GROUP=" + app_group, "DAYFORGE_WIDGET_GROUP=" + widget_group,
              "DAYFORGE_ICLOUD_CONTAINER=" + container]
    if env_file:
        with open(env_file, "a") as handle:
            handle.write("\n".join(lines) + "\n")
    report.save()
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    default_bundle = os.environ.get("APP_BUNDLE_ID", "com.dmoyes.dayforge")
    default_team = os.environ.get("APPLE_TEAM_ID", "")

    inspect = commands.add_parser("inspect", help="print App IDs, capabilities, profiles, certificates and the app record")
    inspect.add_argument("--bundle-id", default=default_bundle)

    ensure = commands.add_parser("ensure", help="find or create the App Store profiles and write them to --out")
    ensure.add_argument("--bundle-id", default=default_bundle)
    ensure.add_argument("--team-id", default=default_team)
    ensure.add_argument("--cert-sha1", default="", help="comma separated SHA-1 of the signing certificate (default: from CERT_P12)")
    ensure.add_argument("--out", required=True)

    install = commands.add_parser("install", help="validate profiles in --dir, install them and export build settings")
    install.add_argument("--bundle-id", default=default_bundle)
    install.add_argument("--team-id", default=default_team)
    install.add_argument("--dir", required=True)
    install.add_argument("--profiles-dir", default=os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles"))
    install.add_argument("--github-env", default=os.environ.get("GITHUB_ENV", ""))
    args = parser.parse_args(argv)

    try:
        if args.command == "install":
            return cmd_install(args.bundle_id, args.team_id, args.dir, args.profiles_dir, args.github_env)
        token = load_token()
        if args.command == "inspect":
            return cmd_inspect(token, args.bundle_id)
        if args.command == "ensure":
            if not args.team_id:
                raise ToolError("--team-id (or APPLE_TEAM_ID) is required")
            return cmd_ensure(token, args.bundle_id, args.team_id, args.cert_sha1, args.out)
    except ToolError as error:
        print("::error::%s" % error)
        return 1
    except ApiError as error:
        print("::error::App Store Connect rejected the request: %s" % error)
        return 1
    return 2


if __name__ == "__main__":
    sys.exit(main())
