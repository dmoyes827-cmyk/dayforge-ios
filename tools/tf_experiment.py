import json, os, sys, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_profiles as asc
import asc_testflight as tf

EMAIL = os.environ.get("EXP_EMAIL", "dylanmoyes403@gmail.com")
token = asc.load_token()
app = tf.find_app(token, os.environ.get("APP_BUNDLE_ID", "com.dmoyes.dayforge"))
app_id = app["id"]
groups = asc.list_all(token, "/v1/apps/%s/betaGroups?limit=200" % app_id)["data"]
internal = next(g for g in groups if g["attributes"].get("isInternalGroup") and g["attributes"].get("hasAccessToAllBuilds"))
print("internal group:", internal["id"], json.dumps(internal["attributes"]))

def show(label, fn):
    try:
        result = fn()
        print("OK  ", label, json.dumps(result)[:600])
        return True
    except asc.ApiError as error:
        print("FAIL", label, error)
        return False

q = urllib.parse.urlencode({"filter[email]": EMAIL, "include": "betaGroups,apps", "limit": 5})
found = asc.api(token, "GET", "/v1/betaTesters?" + q)
for t in found["data"]:
    print("tester:", t["id"], json.dumps(t["attributes"]))
    print("  relationships:", json.dumps({k: [d["id"] for d in (v.get("data") or [])] for k, v in t.get("relationships", {}).items() if isinstance(v.get("data"), list)}))
for inc in found.get("included", []):
    print("  included:", inc["type"], inc["id"], json.dumps(inc.get("attributes", {}))[:200])
if not found["data"]:
    sys.exit(0)
tester = found["data"][0]

ok = show("B: POST /betaTesters/{id}/relationships/betaGroups -> internal group",
          lambda: asc.api(token, "POST", "/v1/betaTesters/%s/relationships/betaGroups" % tester["id"],
                          {"data": [{"type": "betaGroups", "id": internal["id"]}]}))
if not ok:
    show("C: POST /betaTesters with existing email + internal group",
         lambda: asc.api(token, "POST", "/v1/betaTesters", {"data": {
             "type": "betaTesters", "attributes": {"email": EMAIL, "firstName": "dylan", "lastName": "moyes"},
             "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": internal["id"]}]}}}}))
members = asc.list_all(token, "/v1/betaGroups/%s/betaTesters?limit=200" % internal["id"])["data"]
print("members now:", [(m["attributes"].get("email"), m["attributes"].get("state")) for m in members])
