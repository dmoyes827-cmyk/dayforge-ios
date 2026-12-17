import json
import pathlib
import re
import unittest
from html.parser import HTMLParser
from urllib.parse import urlsplit

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
SITE_URL = "https://dmoyes827-cmyk.github.io/dayforge-ios/"


def storekit_ids():
    data = json.loads((ROOT / "DayForge/Configuration.storekit").read_text())
    ids = {p["productID"] for p in data["products"]}
    for group in data["subscriptionGroups"]:
        ids |= {s["productID"] for s in group["subscriptions"]}
    return ids


def page_for(path_in_site):
    """The file GitHub Pages serves for a path under the site root."""
    target = SITE / path_in_site.strip("/")
    return target / "index.html" if target.is_dir() else target


class PageParts(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links, self.ids = [], set()

    def handle_starttag(self, tag, attrs):
        for name, value in attrs:
            if name in ("href", "src") and value:
                self.links.append(value)
            elif name == "id" and value:
                self.ids.add(value)


def path_filter_matches(pattern, path):
    """GitHub's path filter syntax: * stays inside a folder, ** crosses folders, and **/ may match nothing."""
    regex, i = "", 0
    while i < len(pattern):
        if pattern.startswith("**/", i):
            regex, i = regex + "(?:.*/)?", i + 3
        elif pattern.startswith("**", i):
            regex, i = regex + ".*", i + 2
        elif pattern[i] == "*":
            regex, i = regex + "[^/]*", i + 1
        else:
            regex, i = regex + re.escape(pattern[i]), i + 1
    return re.fullmatch(regex, path) is not None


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


class PublicSiteTests(unittest.TestCase):
    """App Review opens the privacy and support URLs, so each one must be a real page in site/."""

    def test_links_inside_the_app_point_at_existing_pages(self):
        source = (ROOT / "DayForge/Core/AppLinks.swift").read_text()
        urls = re.findall(r'"(%s[^"]*)"' % re.escape(SITE_URL), source)
        self.assertEqual(sorted(urls), [SITE_URL + "privacy/", SITE_URL + "support/"])
        for url in urls:
            self.assertTrue(page_for(url[len(SITE_URL):]).is_file(), url)

    def test_testflight_setup_fills_in_urls_of_existing_pages(self):
        text = (ROOT / ".github/workflows/testflight-setup.yml").read_text()
        paths = re.findall(r'TF_(?:MARKETING|PRIVACY)_URL="https://\$\{owner\}\.github\.io/\$\{repo\}/([^"]*)"', text)
        self.assertEqual(sorted(paths), ["", "privacy/"])
        for path in paths:
            self.assertTrue(page_for(path).is_file(), path)

    def test_listing_urls_point_at_existing_pages(self):
        text = (ROOT / "docs/app-store-listing.md").read_text()
        urls = set(re.findall(re.escape(SITE_URL) + r"[^\s`)>\"]*", text))
        self.assertTrue({SITE_URL, SITE_URL + "privacy/", SITE_URL + "support/"} <= urls)
        for url in urls:
            self.assertTrue(page_for(url[len(SITE_URL):]).is_file(), url)

    def test_links_and_anchors_in_the_pages_resolve(self):
        pages = sorted(SITE.rglob("*.html"))
        self.assertGreaterEqual(len(pages), 4)
        for page in pages:
            parts = PageParts()
            parts.feed(page.read_text())
            for link in parts.links:
                url = urlsplit(link)
                if url.scheme or url.netloc:
                    continue
                if not url.path:
                    self.assertIn(url.fragment, parts.ids | {"top"}, "%s: %s" % (page.relative_to(ROOT), link))
                    continue
                target = (page.parent / url.path).resolve()
                target = target / "index.html" if target.is_dir() else target
                self.assertTrue(target.is_file() and SITE.resolve() in target.parents,
                                "%s: %s" % (page.relative_to(ROOT), link))

    def test_old_privacy_policy_path_redirects_to_the_policy(self):
        self.assertIn('url=../privacy/', (SITE / "privacy-policy/index.html").read_text())

    def test_site_is_published_by_the_pages_workflow(self):
        text = (ROOT / ".github/workflows/pages.yml").read_text()
        self.assertIn("path: site", text)
        self.assertIn('"site/**"', text)


class DeployTriggerTests(unittest.TestCase):
    def test_deploy_skips_only_changes_that_cannot_alter_the_app(self):
        workflow = (ROOT / ".github/workflows/testflight-deploy.yml").read_text()
        block = re.search(r"paths-ignore:\n((?:\s+- .*\n)+)", workflow)
        self.assertIsNotNone(block)
        patterns = re.findall(r'- "?([^"\n]+)"?', block.group(1))

        def ignored(path):
            return any(path_filter_matches(pattern, path) for pattern in patterns)

        for path in ["site/index.html", "docs/app-store-listing.md", "README.md", "tests/test_config.py",
                     "tools/asc_testflight.py", ".github/workflows/pages.yml"]:
            self.assertTrue(ignored(path), path)
        for path in ["DayForge/Core/AppLinks.swift", "DayForgeWidgets/Info.plist", "Shared/Palette.swift", "project.yml",
                     "DayForge.xcodeproj/project.pbxproj", "tools/asc_profiles.py", ".github/workflows/testflight-deploy.yml"]:
            self.assertFalse(ignored(path), path)


if __name__ == "__main__":
    unittest.main()
