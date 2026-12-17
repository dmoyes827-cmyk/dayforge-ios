import contextlib
import importlib.util
import io
import os
import pathlib
import re
import sys
import unittest
import urllib.parse
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
spec = importlib.util.spec_from_file_location("asc_testflight", ROOT / "tools/asc_testflight.py")
tf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tf)
asc = tf.asc

BUNDLE = "com.example.app"


def quietly(function, *args, **kwargs):
    with contextlib.redirect_stdout(io.StringIO()) as output:
        result = function(*args, **kwargs)
    return result, output.getvalue()


def user(email, first, last, *roles):
    return {"id": "user-" + email, "type": "users",
            "attributes": {"username": email, "firstName": first, "lastName": last, "roles": list(roles)}}


class FakeTestFlight:
    """Just enough of the App Store Connect TestFlight API for setup()."""

    def __init__(self):
        self.users = [user("owner@example.com", "Ada", "Owner", "ACCOUNT_HOLDER", "ADMIN"),
                      user("helper@example.com", "Hal", "Helper", "APP_MANAGER"),
                      user("finance@example.com", "Fin", "Ance", "FINANCE")]
        self.groups = {}          # id -> {"resource": ..., "testers": [ids], "builds": [ids]}
        self.testers = {}         # id -> resource
        self.builds = [{"id": "b16", "type": "builds", "attributes": {"version": "16", "processingState": "VALID"}},
                       {"id": "b15", "type": "builds", "attributes": {"version": "15", "processingState": "FAILED"}}]
        self.localizations = {}
        self.build_localizations = {}
        self.review_detail = {"id": "detail-1", "type": "betaAppReviewDetails", "attributes": {}}
        self.invitations, self.calls, self.refuse = [], [], []
        self.counter = 0

    def next_id(self, prefix):
        self.counter += 1
        return "%s-%d" % (prefix, self.counter)

    def add_group(self, name, internal=True, automatic=False):
        group_id = self.next_id("group")
        self.groups[group_id] = {"testers": [], "builds": [], "resource": {
            "id": group_id, "type": "betaGroups",
            "attributes": {"name": name, "isInternalGroup": internal, "hasAccessToAllBuilds": automatic}}}
        return group_id

    def add_tester(self, email, state="NOT_INVITED", group=None):
        tester_id = self.next_id("tester")
        self.testers[tester_id] = {"id": tester_id, "type": "betaTesters",
                                   "attributes": {"email": email, "state": state, "firstName": "", "lastName": ""}}
        if group:
            self.groups[group]["testers"].append(tester_id)
        return tester_id

    def check(self, method, path):
        self.calls.append((method, path))
        for fragment in self.refuse:
            if fragment in path:
                raise asc.ApiError(403, "FORBIDDEN_ERROR: refused " + fragment)

    def list_all(self, token, path):
        self.check("GET", path)
        url = urllib.parse.urlparse(path)
        query = urllib.parse.parse_qs(url.query)
        if url.path == "/v1/apps":
            return {"data": [{"id": "app-1", "type": "apps", "attributes": {"name": "DayForge"}}], "included": []}
        if url.path == "/v1/users":
            return {"data": self.users, "included": []}
        if url.path == "/v1/betaTesters":
            email = query["filter[email]"][0]
            return {"data": [t for t in self.testers.values() if t["attributes"]["email"] == email], "included": []}
        match = re.fullmatch(r"/v1/betaGroups/([^/]+)/(betaTesters|builds)", url.path)
        if match:
            group = self.groups[match.group(1)]
            if match.group(2) == "betaTesters":
                return {"data": [self.testers[i] for i in group["testers"]], "included": []}
            return {"data": [b for b in self.builds if b["id"] in group["builds"]], "included": []}
        if url.path == "/v1/apps/app-1/betaGroups":
            return {"data": [g["resource"] for g in self.groups.values()], "included": []}
        if url.path == "/v1/apps/app-1/betaAppLocalizations":
            return {"data": list(self.localizations.values()), "included": []}
        match = re.fullmatch(r"/v1/builds/([^/]+)/betaBuildLocalizations", url.path)
        if match:
            return {"data": list(self.build_localizations.get(match.group(1), {}).values()), "included": []}
        raise AssertionError("unexpected list request " + path)

    def api(self, token, method, path, body=None):
        self.check(method, path)
        url = urllib.parse.urlparse(path)
        data = (body or {}).get("data")
        if method == "GET" and url.path == "/v1/builds":
            return {"data": self.builds, "included": []}
        if method == "GET" and url.path == "/v1/apps/app-1/betaAppReviewDetail":
            return {"data": self.review_detail}
        if method == "POST" and url.path == "/v1/betaGroups":
            group_id = self.add_group(data["attributes"]["name"], data["attributes"]["isInternalGroup"],
                                      data["attributes"].get("hasAccessToAllBuilds", False))
            return {"data": self.groups[group_id]["resource"]}
        if method == "PATCH" and url.path.startswith("/v1/betaGroups/"):
            self.groups[url.path.rsplit("/", 1)[1]]["resource"]["attributes"].update(data["attributes"])
            return {}
        if method == "POST" and url.path == "/v1/betaTesters":
            tester_id = self.add_tester(data["attributes"]["email"], state="INVITED")
            self.testers[tester_id]["attributes"].update(data["attributes"])
            for ref in data["relationships"]["betaGroups"]["data"]:
                self.groups[ref["id"]]["testers"].append(tester_id)
            return {"data": self.testers[tester_id]}
        match = re.fullmatch(r"/v1/betaGroups/([^/]+)/relationships/(betaTesters|builds)", url.path)
        if method == "POST" and match:
            group = self.groups[match.group(1)]
            group["testers" if match.group(2) == "betaTesters" else "builds"].extend(ref["id"] for ref in data)
            return {}
        if method == "POST" and url.path == "/v1/betaTesterInvitations":
            self.invitations.append(data["relationships"]["betaTester"]["data"]["id"])
            return {"data": {"id": self.next_id("invite")}}
        if method == "POST" and url.path == "/v1/betaAppLocalizations":
            item = {"id": self.next_id("loc"), "type": "betaAppLocalizations", "attributes": dict(data["attributes"])}
            self.localizations[item["id"]] = item
            return {"data": item}
        if method == "PATCH" and url.path.startswith("/v1/betaAppLocalizations/"):
            self.localizations[url.path.rsplit("/", 1)[1]]["attributes"].update(data["attributes"])
            return {}
        if method == "PATCH" and url.path.startswith("/v1/betaAppReviewDetails/"):
            self.review_detail["attributes"].update(data["attributes"])
            return {}
        if method == "POST" and url.path == "/v1/betaBuildLocalizations":
            build_id = data["relationships"]["build"]["data"]["id"]
            item = {"id": self.next_id("whatsnew"), "type": "betaBuildLocalizations", "attributes": dict(data["attributes"])}
            self.build_localizations.setdefault(build_id, {})[item["id"]] = item
            return {"data": item}
        if method == "PATCH" and url.path.startswith("/v1/betaBuildLocalizations/"):
            for items in self.build_localizations.values():
                if url.path.rsplit("/", 1)[1] in items:
                    items[url.path.rsplit("/", 1)[1]]["attributes"].update(data["attributes"])
            return {}
        raise AssertionError("unexpected request %s %s" % (method, path))


class SetupTestCase(unittest.TestCase):
    def setUp(self):
        self.fake = FakeTestFlight()
        for name in ("list_all", "api"):
            patcher = mock.patch.object(asc, name, getattr(self.fake, name))
            patcher.start()
            self.addCleanup(patcher.stop)
        environment = mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": ""})
        environment.start()
        self.addCleanup(environment.stop)

    def run_setup(self, **options):
        return quietly(tf.cmd_setup, "token", BUNDLE, options)

    def emails_in(self, group_id):
        return sorted(self.fake.testers[i]["attributes"]["email"] for i in self.fake.groups[group_id]["testers"])


class TesterSelectionTests(unittest.TestCase):
    def setUp(self):
        self.users = FakeTestFlight().users

    def test_default_is_everyone_who_may_test_internally(self):
        chosen, unknown = tf.pick_testers(self.users, None)
        self.assertEqual([u["attributes"]["username"] for u in chosen], ["owner@example.com", "helper@example.com"])
        self.assertEqual(unknown, [])

    def test_explicit_emails_ignore_case_and_report_strangers(self):
        chosen, unknown = tf.pick_testers(self.users, ["HELPER@example.com", "finance@example.com", "stranger@example.com"])
        self.assertEqual([u["attributes"]["username"] for u in chosen], ["helper@example.com"])
        self.assertEqual(unknown, ["finance@example.com", "stranger@example.com"])


class GroupTests(SetupTestCase):
    def ensure(self, name=""):
        return quietly(tf.ensure_group, "token", tf.asc.Report(), "app-1", name)[0]

    def test_existing_automatic_internal_group_is_reused_whatever_its_name(self):
        self.fake.add_group("DayForge", internal=False)
        self.fake.add_group("DayForge", internal=True, automatic=False)
        wanted = self.fake.add_group("1", internal=True, automatic=True)
        self.assertEqual(self.ensure()["id"], wanted)
        self.assertEqual(len(self.fake.groups), 3)

    def test_a_group_is_created_when_there_is_none(self):
        self.fake.add_group("DayForge", internal=False)
        group = self.ensure()
        attributes = self.fake.groups[group["id"]]["resource"]["attributes"]
        self.assertEqual(attributes["name"], tf.GROUP_NAME)
        self.assertTrue(attributes["isInternalGroup"] and attributes["hasAccessToAllBuilds"])

    def test_a_named_group_is_switched_to_automatic_distribution(self):
        existing = self.fake.add_group("Team", internal=True, automatic=False)
        self.assertEqual(self.ensure("Team")["id"], existing)
        self.assertTrue(self.fake.groups[existing]["resource"]["attributes"]["hasAccessToAllBuilds"])
        self.assertEqual(len(self.fake.groups), 1)


class TesterTests(SetupTestCase):
    def test_existing_external_tester_is_added_and_new_one_is_created_with_names(self):
        group = self.fake.add_group("1", automatic=True)
        self.fake.add_tester("helper@example.com")  # already a tester elsewhere, not in this group
        code, output = self.run_setup()
        self.assertEqual(code, 0, output)
        self.assertEqual(self.emails_in(group), ["helper@example.com", "owner@example.com"])
        created = next(t for t in self.fake.testers.values() if t["attributes"]["email"] == "owner@example.com")
        self.assertEqual((created["attributes"]["firstName"], created["attributes"]["lastName"]), ("Ada", "Owner"))
        self.assertEqual(len([t for t in self.fake.testers.values() if t["attributes"]["email"] == "helper@example.com"]), 1)

    def test_only_testers_who_have_not_accepted_are_invited(self):
        group = self.fake.add_group("1", automatic=True)
        accepted = self.fake.add_tester("owner@example.com", state="INSTALLED", group=group)
        pending = self.fake.add_tester("helper@example.com", state="INVITED", group=group)
        code, output = self.run_setup()
        self.assertEqual(code, 0, output)
        self.assertEqual(self.fake.invitations, [pending])
        self.assertNotIn(accepted, self.fake.invitations)

    def test_a_refused_invitation_is_only_a_warning(self):
        group = self.fake.add_group("1", automatic=True)
        self.fake.add_tester("owner@example.com", state="INVITED", group=group)
        self.fake.refuse = ["betaTesterInvitations"]
        code, output = self.run_setup(testers="owner@example.com")
        self.assertEqual(code, 0, output)
        self.assertIn("::warning::Could not send an invitation to owner@example.com", output)

    def test_unknown_email_is_reported_and_others_still_added(self):
        group = self.fake.add_group("1", automatic=True)
        code, output = self.run_setup(testers="owner@example.com; nobody@example.com")
        self.assertEqual(code, 0, output)
        self.assertIn("::warning::nobody@example.com is not an App Store Connect user", output)
        self.assertEqual(self.emails_in(group), ["owner@example.com"])

    def test_no_eligible_user_is_an_error(self):
        with self.assertRaises(asc.ToolError):
            self.run_setup(testers="nobody@example.com")


class BuildTests(SetupTestCase):
    def test_valid_builds_missing_from_the_group_are_added(self):
        group = self.fake.add_group("1", automatic=True)
        code, output = self.run_setup()
        self.assertEqual(code, 0, output)
        self.assertEqual(self.fake.groups[group]["builds"], ["b16"])
        self.assertIn("Builds in the group: 16", output)

    def test_builds_already_in_the_group_are_left_alone(self):
        group = self.fake.add_group("1", automatic=True)
        self.fake.groups[group]["builds"] = ["b16"]
        self.run_setup()
        self.assertFalse([c for c in self.fake.calls if c[0] == "POST" and c[1].endswith("/relationships/builds")])

    def test_what_to_test_is_set_once_for_the_newest_valid_build(self):
        self.fake.add_group("1", automatic=True)
        self.run_setup()
        self.run_setup()
        saved = self.fake.build_localizations["b16"]
        self.assertEqual([i["attributes"]["whatsNew"] for i in saved.values()], [tf.WHAT_TO_TEST])
        self.assertNotIn("b15", self.fake.build_localizations)


class TestInformationTests(SetupTestCase):
    def test_test_information_is_created_then_updated(self):
        self.fake.add_group("1", automatic=True)
        self.run_setup(feedback_email="me@example.com", privacy_url="https://example.com/privacy/")
        self.run_setup(feedback_email="me@example.com", marketing_url="https://example.com/")
        (item,) = self.fake.localizations.values()
        self.assertEqual(item["attributes"], {
            "locale": "en-US", "description": tf.BETA_DESCRIPTION, "feedbackEmail": "me@example.com",
            "privacyPolicyUrl": "https://example.com/privacy/", "marketingUrl": "https://example.com/"})

    def test_review_contact_defaults_to_the_account_holder_and_keeps_the_stored_phone(self):
        self.fake.add_group("1", automatic=True)
        self.fake.review_detail["attributes"].update(contactPhone="+61400000000", demoAccountRequired=True)
        self.run_setup(feedback_email="me@example.com")
        attributes = self.fake.review_detail["attributes"]
        self.assertEqual((attributes["contactFirstName"], attributes["contactLastName"]), ("Ada", "Owner"))
        self.assertEqual(attributes["contactEmail"], "me@example.com")
        self.assertIs(attributes["demoAccountRequired"], False)
        self.assertEqual(attributes["notes"], tf.REVIEW_NOTES)
        self.assertEqual(attributes["contactPhone"], "+61400000000")

    def test_phone_is_saved_when_given(self):
        self.fake.add_group("1", automatic=True)
        self.run_setup(contact_phone="+447700900123")
        self.assertEqual(self.fake.review_detail["attributes"]["contactPhone"], "+447700900123")

    def test_without_any_phone_the_contact_is_skipped_with_a_warning_not_an_error(self):
        self.fake.add_group("1", automatic=True)
        code, output = self.run_setup(feedback_email="me@example.com")
        self.assertEqual(code, 0)
        self.assertIn("::warning::Beta App Review contact not saved", output)
        self.assertEqual(self.fake.review_detail["attributes"], {})


class FailureTests(SetupTestCase):
    def test_one_refused_step_does_not_stop_the_others(self):
        self.fake.add_group("1", automatic=True)
        self.fake.refuse = ["betaAppLocalizations"]
        code, output = self.run_setup(feedback_email="me@example.com", contact_phone="+447700900123")
        self.assertEqual(code, 1)
        self.assertIn("::error::Saving the test information", output)
        self.assertIn("Beta App Review contact saved", output)
        self.assertIn("What to Test saved for build 16", output)


class DescribeTests(unittest.TestCase):
    def test_builds_show_state_and_export_compliance(self):
        builds = {
            "data": [
                {"attributes": {"version": "16", "uploadedDate": "2026-12-10T16:27:41-08:00", "processingState": "VALID",
                                "usesNonExemptEncryption": False},
                 "relationships": {"preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "p1"}},
                                   "buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d1"}}}},
                {"attributes": {"version": "15", "processingState": "VALID", "expired": True}, "relationships": {}},
            ],
            "included": [
                {"type": "preReleaseVersions", "id": "p1", "attributes": {"version": "1.0.0"}},
                {"type": "buildBetaDetails", "id": "d1",
                 "attributes": {"internalBuildState": "IN_BETA_TESTING", "externalBuildState": "READY_FOR_BETA_SUBMISSION"}},
            ],
        }
        first, second = tf.build_lines(builds)
        self.assertEqual(first, "- 1.0.0 (build 16)  2026-12-10T16:27  processing: VALID  internal: IN_BETA_TESTING  "
                                "external: READY_FOR_BETA_SUBMISSION  export compliance: none")
        self.assertIn("export compliance: not answered", second)
        self.assertTrue(second.endswith("(expired)"))


class WorkflowTests(unittest.TestCase):
    def test_inspect_workflow_stays_read_only(self):
        workflow = (ROOT / ".github/workflows/asc-inspect.yml").read_text()
        self.assertIn("asc_testflight.py status", workflow)
        self.assertNotIn("asc_testflight.py setup", workflow)

    def test_listing_quotes_the_test_information_the_tool_saves(self):
        listing = (ROOT / "docs/app-store-listing.md").read_text()
        for text in (tf.BETA_DESCRIPTION, tf.REVIEW_NOTES, tf.WHAT_TO_TEST):
            self.assertIn(text, listing)


if __name__ == "__main__":
    unittest.main()
