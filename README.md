# DayForge

A daily command center for small businesses. One **Today** screen merges your calendar, tasks, client follow-ups, invoices and voice notes, and an on-device planner ranks and schedules the day around your meetings.

- **Free:** Today view, up to 15 active tasks.
- **Pro** ($9.99/mo or $79.99/yr): AI planning, voice capture, widgets, Live Activities, add plan to calendar.
- **Business** ($24.99/mo): everything in Pro plus client CRM, invoices with PDF export and plan sharing.
- **Add-ons:** Theme Pack, Invoice Templates (non-consumable), AI Boost (10 plans, consumable).

Stack: SwiftUI, SwiftData (+ CloudKit when signed in to iCloud), StoreKit 2, EventKit, Speech, WidgetKit, ActivityKit, App Intents, Apple Foundation Models (iOS 26, with a heuristic fallback).

## Project layout

| Path | Purpose |
|---|---|
| `project.yml` | XcodeGen spec. `DayForge.xcodeproj` is generated from it (`xcodegen generate`) and committed. |
| `DayForge/` | App target: `Core` (pure logic), `Models`, `Services`, `Views`, `Intents`, `Resources` |
| `DayForgeWidgets/` | Widget + Live Activity extension |
| `Shared/` | Code shared by app and widgets |
| `DayForgeTests/` | XCTest unit tests |
| `tests/` | Python checks for the config, workflows, site links and TestFlight tooling |
| `tools/` | Pipeline helpers: signing profiles, TestFlight setup, icon generator |
| `site/` | Public website (home, privacy policy, support) published to GitHub Pages |
| `docs/` | App Store listing and every field to fill in, screenshot plan |

## Testing Pro / Business without paying

1. **Developer override (easiest).** Debug and TestFlight builds show **More → Developer → Unlock tier**. Pick Pro or Business and everything unlocks instantly, including add-ons. It is hidden in App Store release builds.
2. **Xcode StoreKit testing.** The `DayForge` scheme uses `DayForge/Configuration.storekit`, so purchases from Xcode are free and local.
3. **TestFlight sandbox.** Real purchase flow, no charge.

## Required GitHub configuration

Repository **variables**:

| Name | Value |
|---|---|
| `APP_BUNDLE_ID` | `com.dmoyes.dayforge` |
| `APPLE_TEAM_ID` | `KT3DHHDP8A` |
| `XCODE_PROJECT` | `DayForge.xcodeproj` (optional) |
| `XCODE_SCHEME` | `DayForge` (optional) |
| `BUILD_NUMBER_OFFSET` | `0` (optional) |

Repository **secrets**:

| Name | What it is |
|---|---|
| `APPLE_DISTRIBUTION_CERTIFICATE_BASE64` | Apple Distribution `.p12`, base64 (same as PodFind) |
| `APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD` | Its password (same as PodFind) |
| `APP_STORE_CONNECT_API_KEY_BASE64` | `.p8` API key, base64 (same as PodFind) |
| `APP_STORE_CONNECT_KEY_ID` | Key ID (same as PodFind) |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID (same as PodFind) |
| `APPLE_PROVISIONING_PROFILE_BASE64` | *Optional fallback.* App Store profile for `com.dmoyes.dayforge`, base64 |
| `APPLE_WIDGET_PROVISIONING_PROFILE_BASE64` | *Optional fallback.* App Store profile for `com.dmoyes.dayforge.widgets`, base64 |

If a required secret is missing, the TestFlight workflow skips with a warning instead of failing. Pushes to `main` upload a build, except pushes that only touch the site, docs, tests or tooling (see `paths-ignore` in `testflight-deploy.yml`), so those don't spend a build number. `ci.yml` builds and tests every PR on a simulator.

### Provisioning profiles are fetched automatically

The deploy uses the App Store Connect API key to find the App Store profile for each bundle ID that includes your signing certificate (`tools/asc_profiles.py ensure`). If none qualifies it creates `DayForge CI App Store` / `DayForge CI Widgets App Store`, which needs a key with the Admin or App Manager role. The two profile secrets are only used if that lookup fails, so you never need to download or base64-encode a profile by hand. Each deploy's summary lists the profiles, the App Group and the iCloud container it used.

To see what Apple has for your account (App IDs, capabilities, profiles, certificates, app record), run the **Inspect Apple account** workflow from the Actions tab. It changes nothing.

Repository variables `DEPLOY_RUNNER` (deploys) and `CI_RUNNER` (the PR build and tests) pick the runner. Both default to `macos-26`; set them to `macos-15-intel` if macOS 26 runners are queued for long. That image has Xcode 26.3, which is enough to build, test and upload.

## Apple Developer setup

- App IDs `com.dmoyes.dayforge` and `com.dmoyes.dayforge.widgets`.
- On the app ID enable **iCloud (CloudKit)** with container `iCloud.com.dmoyes.dayforge`, **App Groups** `group.com.dmoyes.dayforge`, and **Push Notifications**.
- **Widget data:** also tick `group.com.dmoyes.dayforge` under App Groups on the widget ID `com.dmoyes.dayforge.widgets` (Identifiers > that ID > App Groups > Configure). Until then the widget builds and installs but has its own empty group, so it cannot show the app's data. The next deploy picks up the change by itself (the old widget profile goes invalid and a new one is created); no secret needs to change.
- Subscription group "DayForge Plans" and products: `com.dayforge.pro.monthly`, `com.dayforge.pro.yearly`, `com.dayforge.business.monthly`, `com.dayforge.addon.themes`, `com.dayforge.addon.templates`, `com.dayforge.addon.aiboost10`.

## Public website

`site/` holds the home page, privacy policy and support page. The **Deploy site** workflow publishes it to GitHub Pages whenever `site/` changes on `main` (GitHub Pages must have its source set to GitHub Actions), and you can run it by hand from the Actions tab.

| Page | URL |
|---|---|
| Home (Marketing URL) | https://dmoyes827-cmyk.github.io/dayforge-ios/ |
| Privacy Policy URL | https://dmoyes827-cmyk.github.io/dayforge-ios/privacy/ |
| Support URL | https://dmoyes827-cmyk.github.io/dayforge-ios/support/ |

The repository is private but these pages are public, which App Review needs. The app links to them from `DayForge/Core/AppLinks.swift`, and a test fails if any link points at a page missing from `site/`. The contact address on the pages is `dmoyes827@gmail.com`. After release, add the App Store link to `site/index.html`.

## TestFlight on your iPhone

Run **TestFlight setup** from the Actions tab. It creates an internal group that receives every build, adds everyone on your App Store Connect team, re-sends the invitation and fills in Test Information. Then, on the iPhone (iOS 17 or later), open the TestFlight app signed in with the invited Apple ID, tap **Accept** and then **Install**. **Inspect Apple account** lists the builds, groups and testers: a tester shows `INVITED` until they accept. People outside your team need external testing and Beta App Review (about a day for the first build).

## Before you submit for App Review

- [ ] The widget App Group is ticked on `com.dmoyes.dayforge.widgets` (see Apple Developer setup) and a build was deployed afterwards.
- [ ] The **Paid Apps** agreement, tax and bank details are Active (Agreements, Tax and Banking).
- [ ] The three public pages above open in a browser.
- [ ] The subscription group and the six products exist, each with a review screenshot, and are attached to version 1.0.
- [ ] Every field in `docs/app-store-listing.md` is filled in, including App Privacy and the EU trader status.
- [ ] The 6.9" iPhone screenshots are uploaded and the newest build is selected on the version page.

## Regenerating the project and icon

```sh
xcodegen generate
python3 tools/make_icon.py DayForge/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
```
