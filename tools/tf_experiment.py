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


WAIT_FOR = ["lcs.erinm@gmail.com", "goldingjo19@gmail.com"]


def add_after_accept():
    """Add each address to the internal TestFlight group (and send its TestFlight invitation) once it has
    accepted the team invitation. Polls because Apple's user list lags behind acceptance, and leaves anyone
    who is already in the group alone so nobody gets a second invitation."""
    group = tf.ensure_group(token, report, app_id, None)
    pending = list(WAIT_FOR)
    for attempt in range(21):
        members = {(t["attributes"].get("email") or "").lower() for t in asc.list_all(
            token, "/v1/betaGroups/%s/betaTesters?limit=200" % tf.quote(group["id"]))["data"]}
        for email in [e for e in pending if e.lower() in members]:
            report.add("%s is already a tester in the group; leaving it alone" % email)
            pending.remove(email)
        accepted, _ = tf.pick_testers(tf.list_users(token), pending) if pending else ([], [])
        if accepted:
            for user in accepted:
                report.add("%s is on the team: roles=%s" % (user["attributes"].get("username"), user["attributes"].get("roles")))
            tf.add_testers(token, report, app_id, group, accepted)
            done = {(u["attributes"].get("username") or "").lower() for u in accepted}
            pending = [e for e in pending if e.lower() not in done]
        if not pending:
            break
        if attempt == 0:
            report.add("Waiting for %s to accept the invitation" % ", ".join(pending))
        time.sleep(20)
    if pending:
        report.add("!! still waiting for %s; nothing was changed for them" % ", ".join(pending))
    time.sleep(15)


section("Add accepted testers to TestFlight", add_after_accept)
section("App Store Connect users", users)
section("Builds", builds)
section("TestFlight groups", groups)
section("All testers of this app", all_testers)
section("Test information", lambda: tf.describe_test_information(report, token, app_id))
report.save()
