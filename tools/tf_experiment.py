import os, sys, time, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_profiles as asc
import asc_testflight as tf

token = asc.load_token()
app = tf.find_app(token, os.environ.get("APP_BUNDLE_ID", "com.dmoyes.dayforge"))
app_id = app["id"]
report = asc.Report()


def section(title, function):
    report.add("")
    report.add("== %s ==" % title)
    try:
        function()
    except asc.ApiError as error:
        report.add("!! %s" % error)


def users():
    for user in asc.list_all(token, "/v1/users?limit=200")["data"]:
        a = user["attributes"]
        report.add("- %s  roles=%s  allAppsVisible=%s" % (a.get("username"), a.get("roles"), a.get("allAppsVisible")))
    for invite in asc.list_all(token, "/v1/userInvitations?limit=200")["data"]:
        a = invite["attributes"]
        report.add("- PENDING INVITATION %s  roles=%s  expires=%s" % (a.get("email"), a.get("roles"), a.get("expirationDate")))


def builds():
    query = urllib.parse.urlencode({"filter[app]": app_id, "sort": "-uploadedDate", "limit": 10,
                                    "include": "preReleaseVersion,buildBetaDetail,betaAppReviewSubmission"})
    page = asc.api(token, "GET", "/v1/builds?" + query)
    included = {(i["type"], i["id"]): i.get("attributes", {}) for i in page.get("included", [])}
    for build in page["data"]:
        a = build["attributes"]
        rel = build.get("relationships", {})

        def look(name):
            ref = (rel.get(name) or {}).get("data")
            return included.get((ref["type"], ref["id"]), {}) if ref else {}

        detail, review = look("buildBetaDetail"), look("betaAppReviewSubmission")
        report.add("- build %s  %s  internal=%s  external=%s  betaReview=%s  autoNotify=%s%s" % (
            a.get("version"), a.get("processingState"), detail.get("internalBuildState"), detail.get("externalBuildState"),
            review.get("betaReviewState") or "-", detail.get("autoNotifyEnabled"), "  EXPIRED" if a.get("expired") else ""))


def groups():
    for group in asc.list_all(token, "/v1/apps/%s/betaGroups?limit=200" % app_id)["data"]:
        a = group["attributes"]
        report.add("- %r id=%s  internal=%s  allBuilds=%s  publicLink=%s  created=%s" % (
            a.get("name"), group["id"], a.get("isInternalGroup"), a.get("hasAccessToAllBuilds"),
            a.get("publicLink") if a.get("publicLinkEnabled") else "off", (a.get("createdDate") or "")[:16]))
        for tester in asc.list_all(token, "/v1/betaGroups/%s/betaTesters?limit=200" % group["id"])["data"]:
            t = tester["attributes"]
            report.add("    tester %s  id=%s  state=%s  inviteType=%s" % (t.get("email"), tester["id"], t.get("state"), t.get("inviteType")))
        versions = sorted(int(b["attributes"].get("version") or 0)
                          for b in asc.list_all(token, "/v1/betaGroups/%s/builds?limit=200" % group["id"])["data"])
        report.add("    builds in group: %s" % (versions or "none"))


def all_testers():
    for tester in asc.list_all(token, "/v1/betaTesters?" + urllib.parse.urlencode(
            {"filter[apps]": app_id, "include": "betaGroups", "limit": 200}))["data"]:
        t = tester["attributes"]
        names = [g["id"] for g in (tester["relationships"]["betaGroups"].get("data") or [])]
        report.add("- %s  id=%s  state=%s  inviteType=%s  groups=%s" % (t.get("email"), tester["id"], t.get("state"), t.get("inviteType"), names))


INVITE_EMAIL = "lcs.erinm@gmail.com"


def find_invitation(wanted):
    for invite in asc.list_all(token, "/v1/userInvitations?limit=200")["data"]:
        if (invite["attributes"].get("email") or "").lower() == wanted:
            return invite
    return None


def invite_second_email():
    """Invite Erin's second address to the team (Marketing, this app only). Does nothing if that address
    is already a user or already has a pending invitation."""
    wanted = INVITE_EMAIL.lower()
    for user in asc.list_all(token, "/v1/users?limit=200")["data"]:
        if (user["attributes"].get("username") or "").lower() == wanted:
            report.add("%s is already on the team: roles=%s (nothing to send)" % (INVITE_EMAIL, user["attributes"].get("roles")))
            return
    old = find_invitation(wanted)
    if old:
        report.add("A pending invitation already exists (expires %s); nothing to send" % old["attributes"].get("expirationDate"))
        return
    created = asc.api(token, "POST", "/v1/userInvitations", {"data": {
        "type": "userInvitations",
        "attributes": {"email": INVITE_EMAIL, "firstName": "Erin", "lastName": "Moyes",
                       "roles": ["MARKETING"], "allAppsVisible": False},
        "relationships": {"visibleApps": {"data": [{"type": "apps", "id": app_id}]}}}})["data"]["attributes"]
    report.add("Invitation sent to %s: roles=%s expires=%s" % (created.get("email"), created.get("roles"), created.get("expirationDate")))
    # Apple's list endpoints lag a little behind a new invitation, so poll before checking it
    for _ in range(8):
        time.sleep(15)
        invite = find_invitation(wanted)
        if invite:
            visible = asc.list_all(token, "/v1/userInvitations/%s/visibleApps" % invite["id"])["data"]
            report.add("Listed as pending; can see only: %s" % ", ".join(
                "%s (%s)" % (x["attributes"].get("name"), x["attributes"].get("bundleId")) for x in visible))
            return
    report.add("!! the new invitation is not listed yet; check again in a few minutes")


section("Invite Erin's second email", invite_second_email)
section("App Store Connect users", users)
section("Builds", builds)
section("TestFlight groups", groups)
section("All testers of this app", all_testers)
section("Test information", lambda: tf.describe_test_information(report, token, app_id))
report.save()
