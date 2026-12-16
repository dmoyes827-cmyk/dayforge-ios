#!/usr/bin/env python3
"""TestFlight helper for the DayForge pipeline.

Uses the API key that already uploads builds (ASC_KEY, ASC_KEY_ID and ASC_ISSUER_ID in the
environment), so nobody has to click through App Store Connect.

    status    read-only report: builds, TestFlight groups and testers, test information
    setup     make the uploaded builds installable: create an internal TestFlight group that
              receives every build automatically, add the account holder to it, and fill in
              the test information (description, feedback email, URLs, review contact)

Standard library only (plus the openssl command line tool used by asc_profiles).
"""
import argparse
import os
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_profiles as asc  # noqa: E402

LOCALE = "en-US"
GROUP_NAME = "DayForge Team"
# Roles App Store Connect accepts for internal testers
INTERNAL_ROLES = ("ACCOUNT_HOLDER", "ADMIN", "APP_MANAGER", "DEVELOPER", "MARKETING")

BETA_DESCRIPTION = (
    "DayForge is a daily command center for small businesses. One Today screen brings together "
    "your calendar, tasks, client follow-ups and unpaid invoices, and plans the day around your meetings. "
    "Try Plan my day, voice capture (tap the microphone and say a task), the widgets, and the Live Activity.\n\n"
    "To try every paid feature without paying: More > Developer > Unlock tier."
)
REVIEW_NOTES = (
    "No sign-in is required. Everything works offline. To see the paid features without buying, "
    "open More > Developer > Unlock tier and choose Pro or Business."
)
WHAT_TO_TEST = (
    "Plan my day, voice capture, widgets and the focus Live Activity, clients and invoices (PDF export), "
    "and the paywall. More > Developer > Unlock tier unlocks Pro or Business for testing."
)


# --- Helpers ----------------------------------------------------------------

def person(attrs):
    name = " ".join(part for part in (attrs.get("firstName"), attrs.get("lastName")) if part)
    return name or "(no name)"


def quote(identifier):
    return urllib.parse.quote(identifier, safe="")


def find_app(token, bundle_id):
    query = urllib.parse.urlencode({"filter[bundleId]": bundle_id, "limit": 10})
    apps = asc.list_all(token, "/v1/apps?" + query)["data"]
    if not apps:
        raise asc.ToolError("No App Store Connect app has the bundle ID %s. Create the app record first (see the README)." % bundle_id)
    return apps[0]


def list_users(token):
    return asc.list_all(token, "/v1/users?limit=200")["data"]


def can_test_internally(user):
    return any(role in INTERNAL_ROLES for role in user["attributes"].get("roles") or [])


def pick_testers(users, requested):
    """Which App Store Connect users join the internal group.

    requested is None (everyone on the team who may test internally) or a list of Apple ID emails."""
    eligible = [user for user in users if can_test_internally(user)]
    if requested is None:
        return eligible, []
    wanted = {email.lower() for email in requested}
    chosen = [user for user in eligible if (user["attributes"].get("username") or "").lower() in wanted]
    found = {(user["attributes"].get("username") or "").lower() for user in chosen}
    return chosen, sorted(wanted - found)


def build_lines(builds):
    """One line per build, from /v1/builds requested with include=preReleaseVersion,buildBetaDetail."""
    included = {(item["type"], item["id"]): item.get("attributes", {}) for item in builds.get("included", [])}

    def related(build, name):
        ref = (build.get("relationships", {}).get(name) or {}).get("data")
        return included.get((ref["type"], ref["id"]), {}) if ref else {}

    lines = []
    for build in builds.get("data", []):
        attrs = build["attributes"]
        detail = related(build, "buildBetaDetail")
        encryption = attrs.get("usesNonExemptEncryption")
        lines.append("- %s (build %s)  %s  processing: %s  internal: %s  external: %s  export compliance: %s%s" % (
            related(build, "preReleaseVersion").get("version", "?"), attrs.get("version", "?"),
            (attrs.get("uploadedDate") or "?")[:16], attrs.get("processingState", "?"),
            detail.get("internalBuildState", "-"), detail.get("externalBuildState", "-"),
            "not answered" if encryption is None else ("uses non-exempt encryption" if encryption else "none"),
            "  (expired)" if attrs.get("expired") else ""))
    return lines


def latest_builds(token, app_id, limit=5):
    query = urllib.parse.urlencode({"filter[app]": app_id, "sort": "-uploadedDate", "limit": limit,
                                    "include": "preReleaseVersion,buildBetaDetail"})
    return asc.api(token, "GET", "/v1/builds?" + query)


def list_or_warn(report, label, token, path):
    try:
        return asc.list_all(token, path)["data"]
    except asc.ApiError as error:
        report.add("!! %s: %s" % (label, error))
        return None


def single_or_warn(report, label, token, path):
    try:
        return asc.api(token, "GET", path).get("data")
    except asc.ApiError as error:
        report.add("!! %s: %s" % (label, error))
        return None


# --- status -----------------------------------------------------------------

def describe_groups(report, token, app_id):
    groups = list_or_warn(report, "TestFlight groups", token, "/v1/apps/%s/betaGroups?limit=200" % app_id)
    if groups is None:
        return
    if not groups:
        report.add("(no TestFlight groups yet, so nobody can install a build; run the TestFlight setup workflow)")
    for group in groups:
        attrs = group["attributes"]
        kind = "internal" if attrs.get("isInternalGroup") else "external"
        testers = list_or_warn(report, "testers of " + attrs.get("name", "?"), token,
                               "/v1/betaGroups/%s/betaTesters?limit=200" % quote(group["id"]))
        builds = list_or_warn(report, "builds of " + attrs.get("name", "?"), token,
                              "/v1/betaGroups/%s/builds?limit=200" % quote(group["id"]))
        report.add("- %r  %s  all builds automatically: %s  testers: %s  builds: %s" % (
            attrs.get("name"), kind, "yes" if attrs.get("hasAccessToAllBuilds") else "no",
            "?" if testers is None else len(testers), "?" if builds is None else len(builds)))
        for tester in testers or []:
            tester_attrs = tester["attributes"]
            report.add("    tester: %s <%s>  %s" % (person(tester_attrs), tester_attrs.get("email"), tester_attrs.get("state") or "-"))
        for build in builds or []:
            report.add("    build %s  processing: %s" % (build["attributes"].get("version"), build["attributes"].get("processingState")))


def describe_test_information(report, token, app_id):
    localizations = list_or_warn(report, "test information", token, "/v1/apps/%s/betaAppLocalizations?limit=50" % app_id)
    for item in localizations or []:
        attrs = item["attributes"]
        report.add("- %s: feedback email %s, marketing URL %s, privacy policy URL %s" % (
            attrs.get("locale"), attrs.get("feedbackEmail") or "(empty)", attrs.get("marketingUrl") or "(empty)",
            attrs.get("privacyPolicyUrl") or "(empty)"))
        report.add("    description: %s" % ((attrs.get("description") or "(empty)").replace("\n", " ")[:120]))
    if localizations == []:
        report.add("(test information has not been filled in)")
    detail = single_or_warn(report, "beta app review contact", token, "/v1/apps/%s/betaAppReviewDetail" % app_id)
    if detail:
        attrs = detail["attributes"]
        report.add("- review contact: %s %s, phone %s, email %s, sign-in required: %s" % (
            attrs.get("contactFirstName") or "(empty)", attrs.get("contactLastName") or "", attrs.get("contactPhone") or "(empty)",
            attrs.get("contactEmail") or "(empty)", "yes" if attrs.get("demoAccountRequired") else "no"))


def cmd_status(token, bundle_id):
    report = asc.Report()
    app = find_app(token, bundle_id)
    app_id = app["id"]
    report.add("== TestFlight for %s (%s, app id %s) ==" % (app["attributes"].get("name"), bundle_id, app_id))
    report.add("")
    report.add("== Latest builds (newest first) ==")
    try:
        lines = build_lines(latest_builds(token, app_id))
    except asc.ApiError as error:
        lines = ["!! builds: %s" % error]
    for line in lines or ["(none yet)"]:
        report.add(line)
    report.add("")
    report.add("== TestFlight groups ==")
    describe_groups(report, token, app_id)
    report.add("")
    report.add("== Test information ==")
    describe_test_information(report, token, app_id)
    report.add("")
    report.add("== App Store Connect users who can be internal testers ==")
    users = list_or_warn(report, "users", token, "/v1/users?limit=200")
    for user in users or []:
        attrs = user["attributes"]
        report.add("- %s <%s>  roles: %s%s" % (person(attrs), attrs.get("username"), ", ".join(attrs.get("roles") or []) or "-",
                                               "" if can_test_internally(user) else "  (cannot test internally)"))
    report.save()
    return 0


# --- setup ------------------------------------------------------------------

def ensure_group(token, report, app_id, name):
    """The internal group builds go to: the one called name; with no name, any internal group that
    already receives every build; otherwise a new one."""
    groups = asc.list_all(token, "/v1/apps/%s/betaGroups?limit=200" % app_id)["data"]
    internal = [group for group in groups if group["attributes"].get("isInternalGroup")]
    if name:
        match = next((group for group in internal if group["attributes"].get("name") == name), None)
    else:
        match = next((group for group in internal if group["attributes"].get("hasAccessToAllBuilds")), None)
    if match:
        label = match["attributes"].get("name")
        if match["attributes"].get("hasAccessToAllBuilds"):
            report.add("Using the existing group %r (every build is added automatically)" % label)
        else:
            asc.api(token, "PATCH", "/v1/betaGroups/" + quote(match["id"]), {
                "data": {"type": "betaGroups", "id": match["id"], "attributes": {"hasAccessToAllBuilds": True}}})
            report.add("Group %r: every build is now added automatically" % label)
        return match
    label = name or GROUP_NAME
    created = asc.api(token, "POST", "/v1/betaGroups", {"data": {
        "type": "betaGroups",
        "attributes": {"name": label, "isInternalGroup": True, "hasAccessToAllBuilds": True, "feedbackEnabled": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]
    report.add("Group %r created (internal, every build is added automatically)" % label)
    return created


def send_invitation(token, report, app_id, tester, email):
    try:
        asc.api(token, "POST", "/v1/betaTesterInvitations", {"data": {
            "type": "betaTesterInvitations",
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}},
                              "betaTester": {"data": {"type": "betaTesters", "id": tester["id"]}}}}})
        report.add("Invitation email sent to %s" % email)
    except asc.ApiError as error:
        report.add("::warning::Could not send an invitation to %s: %s" % (email, error))


def add_testers(token, report, app_id, group, users):
    """Put App Store Connect users in the internal group and (re)send the invitation to anyone who has
    not accepted yet. Returns the testers."""
    members = {t["attributes"].get("email", "").lower(): t
               for t in asc.list_all(token, "/v1/betaGroups/%s/betaTesters?limit=200" % quote(group["id"]))["data"]}
    testers = []
    for user in users:
        attrs = user["attributes"]
        email = attrs.get("username") or ""
        tester = members.get(email.lower())
        if tester:
            report.add("Tester %s is already in the group" % email)
        else:
            existing = asc.list_all(token, "/v1/betaTesters?" + urllib.parse.urlencode({"filter[email]": email, "limit": 5}))["data"]
            if existing:
                tester = existing[0]
                asc.api(token, "POST", "/v1/betaGroups/%s/relationships/betaTesters" % quote(group["id"]),
                        {"data": [{"type": "betaTesters", "id": tester["id"]}]})
            else:
                tester = asc.api(token, "POST", "/v1/betaTesters", {"data": {
                    "type": "betaTesters",
                    "attributes": {"email": email, "firstName": attrs.get("firstName") or "", "lastName": attrs.get("lastName") or ""},
                    "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group["id"]}]}}}})["data"]
            report.add("Tester %s (%s) added to the group" % (email, person(attrs)))
        if (tester.get("attributes", {}).get("state") or "NOT_INVITED") in ("NOT_INVITED", "INVITED"):
            send_invitation(token, report, app_id, tester, email)
        testers.append(tester)
    return testers


def newest_valid_build(token, app_id):
    for build in latest_builds(token, app_id, limit=10).get("data", []):
        if build["attributes"].get("processingState") == "VALID" and not build["attributes"].get("expired"):
            return build
    return None


def add_builds(token, report, group, app_id):
    """Make sure the newest valid builds are in the group even when automatic distribution is slow to apply."""
    in_group = {b["id"] for b in asc.list_all(token, "/v1/betaGroups/%s/builds?limit=200" % quote(group["id"]))["data"]}
    for build in latest_builds(token, app_id, limit=10).get("data", []):
        attrs = build["attributes"]
        if attrs.get("processingState") != "VALID" or attrs.get("expired") or build["id"] in in_group:
            continue
        try:
            asc.api(token, "POST", "/v1/betaGroups/%s/relationships/builds" % quote(group["id"]),
                    {"data": [{"type": "builds", "id": build["id"]}]})
            report.add("Build %s added to the group" % attrs.get("version"))
        except asc.ApiError as error:
            report.add("::warning::Could not add build %s to the group: %s" % (attrs.get("version"), error))
    final = asc.list_all(token, "/v1/betaGroups/%s/builds?limit=200" % quote(group["id"]))["data"]
    return sorted(int(b["attributes"].get("version") or 0) for b in final)


def fill_test_information(token, report, app_id, info):
    """Create or update the en-US beta app localization (the 'Test Information' form)."""
    attributes = {key: value for key, value in info.items() if value}
    if not attributes:
        return
    existing = asc.list_all(token, "/v1/apps/%s/betaAppLocalizations?limit=50" % app_id)["data"]
    current = next((item for item in existing if item["attributes"].get("locale") == LOCALE), None)
    if current:
        asc.api(token, "PATCH", "/v1/betaAppLocalizations/" + quote(current["id"]),
                {"data": {"type": "betaAppLocalizations", "id": current["id"], "attributes": attributes}})
    else:
        asc.api(token, "POST", "/v1/betaAppLocalizations", {"data": {
            "type": "betaAppLocalizations", "attributes": dict(attributes, locale=LOCALE),
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})
    report.add("Test information saved (%s)" % ", ".join(sorted(attributes)))


def fill_review_contact(token, report, app_id, contact):
    attributes = {key: value for key, value in contact.items() if value is not None and value != ""}
    if not attributes:
        return
    detail = asc.api(token, "GET", "/v1/apps/%s/betaAppReviewDetail" % app_id)["data"]
    if not (attributes.get("contactPhone") or detail["attributes"].get("contactPhone")):
        # App Store Connect rejects the update while no phone number is on file
        report.add("::warning::Beta App Review contact not saved: no phone number yet. "
                   "Run this workflow again with contact_phone (only external testers need it).")
        return
    asc.api(token, "PATCH", "/v1/betaAppReviewDetails/" + quote(detail["id"]),
            {"data": {"type": "betaAppReviewDetails", "id": detail["id"], "attributes": attributes}})
    report.add("Beta App Review contact saved (%s)" % ", ".join(sorted(attributes)))


def fill_whats_new(token, report, app_id, text):
    """'What to Test' for the newest valid build, shown in the TestFlight app."""
    build = newest_valid_build(token, app_id)
    if not build:
        return
    version = build["attributes"].get("version")
    existing = asc.list_all(token, "/v1/builds/%s/betaBuildLocalizations?limit=50" % quote(build["id"]))["data"]
    current = next((item for item in existing if item["attributes"].get("locale") == LOCALE), None)
    if current and current["attributes"].get("whatsNew") == text:
        report.add("What to Test is already set for build %s" % version)
        return
    if current:
        asc.api(token, "PATCH", "/v1/betaBuildLocalizations/" + quote(current["id"]),
                {"data": {"type": "betaBuildLocalizations", "id": current["id"], "attributes": {"whatsNew": text}}})
    else:
        asc.api(token, "POST", "/v1/betaBuildLocalizations", {"data": {
            "type": "betaBuildLocalizations", "attributes": {"locale": LOCALE, "whatsNew": text},
            "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})
    report.add("What to Test saved for build %s" % version)


def split_emails(value):
    return [part.strip() for part in (value or "").replace(";", ",").split(",") if part.strip()]


def cmd_setup(token, bundle_id, options):
    report = asc.Report()
    app = find_app(token, bundle_id)
    app_id = app["id"]
    report.add("== Setting up TestFlight for %s (%s) ==" % (app["attributes"].get("name"), bundle_id))

    users = list_users(token)
    testers, unknown = pick_testers(users, split_emails(options.get("testers")) or None)
    for email in unknown:
        report.add("::warning::%s is not an App Store Connect user who can test internally. Add them under Users and Access first." % email)
    if not testers:
        raise asc.ToolError("No App Store Connect user to add as a tester")
    holder = next((user["attributes"] for user in users if "ACCOUNT_HOLDER" in (user["attributes"].get("roles") or [])), {})

    failures = []

    def step(label, function, *args):
        try:
            return function(*args)
        except asc.ApiError as error:
            failures.append(label)
            report.add("::error::%s: %s" % (label, error))
            return None

    group = step("Finding or creating the TestFlight group", ensure_group, token, report, app_id, options.get("group"))
    if group:
        step("Adding testers", add_testers, token, report, app_id, group, testers)
        versions = step("Adding builds to the group", add_builds, token, report, group, app_id)
        report.add("Builds in the group: %s" % (", ".join(str(v) for v in versions) if versions else "none yet"))

    step("Saving the test information", fill_test_information, token, report, app_id, {
        "description": options.get("description") or BETA_DESCRIPTION,
        "feedbackEmail": options.get("feedback_email"),
        "marketingUrl": options.get("marketing_url"),
        "privacyPolicyUrl": options.get("privacy_url"),
    })
    step("Saving the review contact", fill_review_contact, token, report, app_id, {
        "contactFirstName": options.get("contact_first_name") or holder.get("firstName"),
        "contactLastName": options.get("contact_last_name") or holder.get("lastName"),
        "contactEmail": options.get("contact_email") or options.get("feedback_email"),
        "contactPhone": options.get("contact_phone"),
        "demoAccountRequired": False,
        "notes": REVIEW_NOTES,
    })
    step("Saving What to Test", fill_whats_new, token, report, app_id, WHAT_TO_TEST)

    report.add("")
    report.add("Testers: " + ", ".join("%s <%s>" % (person(u["attributes"]), u["attributes"].get("username")) for u in testers))
    report.add("On the iPhone, open the TestFlight app signed in with one of those Apple IDs. DayForge appears within a minute or two;")
    report.add("if an invitation email arrives, open it and tap View in TestFlight, then Accept and Install.")
    report.save()
    return 1 if failures else 0


# --- Command line -----------------------------------------------------------

def env(name, default=""):
    return os.environ.get(name, default).strip()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    default_bundle = env("APP_BUNDLE_ID", "com.dmoyes.dayforge")

    status = commands.add_parser("status", help="print builds, groups, testers and test information")
    status.add_argument("--bundle-id", default=default_bundle)

    setup = commands.add_parser("setup", help="create the internal group, add testers and fill in the test information")
    setup.add_argument("--bundle-id", default=default_bundle)
    setup.add_argument("--group", default=env("TF_GROUP"),
                       help="name of the internal group (default: reuse the internal group that gets every build, "
                            "or create %r)" % GROUP_NAME)
    setup.add_argument("--testers", default=env("TF_TESTERS"),
                       help="Apple ID emails, comma separated (default: everyone on the team who can test)")
    setup.add_argument("--description", default=env("TF_DESCRIPTION"), help="beta app description (default: built in)")
    setup.add_argument("--feedback-email", default=env("TF_FEEDBACK_EMAIL"))
    setup.add_argument("--marketing-url", default=env("TF_MARKETING_URL"))
    setup.add_argument("--privacy-url", default=env("TF_PRIVACY_URL"))
    setup.add_argument("--contact-first-name", default=env("TF_CONTACT_FIRST_NAME"))
    setup.add_argument("--contact-last-name", default=env("TF_CONTACT_LAST_NAME"))
    setup.add_argument("--contact-email", default=env("TF_CONTACT_EMAIL"))
    setup.add_argument("--contact-phone", default=env("TF_CONTACT_PHONE"))
    args = parser.parse_args(argv)

    try:
        token = asc.load_token()
        if args.command == "status":
            return cmd_status(token, args.bundle_id)
        options = {name: getattr(args, name) for name in (
            "group", "testers", "description", "feedback_email", "marketing_url", "privacy_url",
            "contact_first_name", "contact_last_name", "contact_email", "contact_phone")}
        return cmd_setup(token, args.bundle_id, options)
    except asc.ToolError as error:
        print("::error::%s" % error)
        return 1
    except asc.ApiError as error:
        print("::error::App Store Connect rejected the request: %s" % error)
        return 1


if __name__ == "__main__":
    sys.exit(main())
