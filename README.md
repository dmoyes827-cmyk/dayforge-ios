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
| `tests/` | Python checks for the config and workflow |
| `docs/` | App Store listing, privacy policy, support page, screenshot plan |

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

If a required secret is missing, the TestFlight workflow skips with a warning instead of failing. Pushes to `main` upload a build; `ci.yml` builds and tests every PR on a simulator.

### Provisioning profiles are fetched automatically

The deploy uses the App Store Connect API key to find the App Store profile for each bundle ID that includes your signing certificate (`tools/asc_profiles.py ensure`). If none qualifies it creates `DayForge CI App Store` / `DayForge CI Widgets App Store`, which needs a key with the Admin or App Manager role. The two profile secrets are only used if that lookup fails, so you never need to download or base64-encode a profile by hand. Each deploy's summary lists the profiles, the App Group and the iCloud container it used.

To see what Apple has for your account (App IDs, capabilities, profiles, certificates, app record), run the **Inspect Apple account** workflow from the Actions tab. It changes nothing.

Repository variables `DEPLOY_RUNNER` (deploys) and `CI_RUNNER` (the PR build and tests) pick the runner. Both default to `macos-26`; set them to `macos-15-intel` if macOS 26 runners are queued for long. That image has Xcode 26.3, which is enough to build, test and upload.

## Apple Developer setup

- App IDs `com.dmoyes.dayforge` and `com.dmoyes.dayforge.widgets`.
- On the app ID enable **iCloud (CloudKit)** with container `iCloud.com.dmoyes.dayforge`, **App Groups** `group.com.dmoyes.dayforge`, and **Push Notifications**.
- **Widget data:** also tick `group.com.dmoyes.dayforge` under App Groups on the widget ID `com.dmoyes.dayforge.widgets` (Identifiers > that ID > App Groups > Configure). Until then the widget builds and installs but has its own empty group, so it cannot show the app's data. The next deploy picks up the change by itself (the old widget profile goes invalid and a new one is created); no secret needs to change.
- Subscription group "DayForge Plans" and products: `com.dayforge.pro.monthly`, `com.dayforge.pro.yearly`, `com.dayforge.business.monthly`, `com.dayforge.addon.themes`, `com.dayforge.addon.templates`, `com.dayforge.addon.aiboost10`.

## Regenerating the project and icon

```sh
xcodegen generate
python3 tools/make_icon.py DayForge/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
```
