import json
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


def storekit_ids():
    data = json.loads((ROOT / "DayForge/Configuration.storekit").read_text())
    ids = {p["productID"] for p in data["products"]}
    for group in data["subscriptionGroups"]:
        ids |= {s["productID"] for s in group["subscriptions"]}
    return ids


class ConfigTests(unittest.TestCase):
    def test_storekit_has_all_products(self):
        self.assertEqual(storekit_ids(), {
            "com.dayforge.pro.monthly", "com.dayforge.pro.yearly", "com.dayforge.business.monthly",
            "com.dayforge.addon.themes", "com.dayforge.addon.templates", "com.dayforge.addon.aiboost10"})

    def test_product_ids_match_code(self):
        source = (ROOT / "DayForge/Core/Entitlements.swift").read_text()
        for product_id in storekit_ids():
            self.assertIn(f'"{product_id}"', source)

    def test_workflow_uses_expected_runner_and_secrets(self):
        text = (ROOT / ".github/workflows/testflight-deploy.yml").read_text()
        self.assertIn("vars.DEPLOY_RUNNER || 'macos-26'", text)
        self.assertIn("vars.CI_RUNNER || 'macos-26'", (ROOT / ".github/workflows/ci.yml").read_text())
        for name in ["APPLE_DISTRIBUTION_CERTIFICATE_BASE64", "APPLE_PROVISIONING_PROFILE_BASE64",
                     "APPLE_WIDGET_PROVISIONING_PROFILE_BASE64", "APP_STORE_CONNECT_API_KEY_BASE64"]:
            self.assertIn(name, text)

    def test_icon_is_1024_png(self):
        icon = ROOT / "DayForge/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
        header = icon.read_bytes()[:26]
        self.assertEqual(header[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(int.from_bytes(header[16:20], "big"), 1024)
        self.assertEqual(int.from_bytes(header[20:24], "big"), 1024)
        # App Store Connect rejects icons with an alpha channel (colour types 4 and 6)
        self.assertNotIn(header[25], (4, 6))

    def test_signing_settings_flow_from_profiles_to_the_build(self):
        workflow = (ROOT / ".github/workflows/testflight-deploy.yml").read_text()
        project = (ROOT / "project.yml").read_text()
        self.assertIn("tools/asc_profiles.py ensure", workflow)
        self.assertIn("tools/asc_profiles.py install", workflow)
        for name in ["DAYFORGE_APP_GROUP", "DAYFORGE_WIDGET_GROUP", "DAYFORGE_ICLOUD_CONTAINER"]:
            self.assertIn('%s="$%s"' % (name, name), workflow)
            self.assertIn("    %s:" % name, project)

    def test_privacy_manifests_exist(self):
        for path in ["DayForge/PrivacyInfo.xcprivacy", "DayForgeWidgets/PrivacyInfo.xcprivacy"]:
            self.assertTrue((ROOT / path).exists(), path)


if __name__ == "__main__":
    unittest.main()
