# DayForge: App Store listing

Everything to type into App Store Connect, in the order it asks. Text in code blocks is paste-ready.

## URLs

These are public pages (GitHub Pages, published from `site/` by the **Deploy site** workflow), so App Review can open them even though this repository is private.

| App Store Connect field | Paste |
|---|---|
| Marketing URL | `https://dmoyes827-cmyk.github.io/dayforge-ios/` |
| Support URL | `https://dmoyes827-cmyk.github.io/dayforge-ios/support/` |
| Privacy Policy URL | `https://dmoyes827-cmyk.github.io/dayforge-ios/privacy/` |
| Terms of Use (EULA) | Leave the default. Apple's standard EULA applies, the paywall links it, and the description below repeats the link. |

The contact address on those pages is `dmoyes827@gmail.com`. To change it, edit the pages under `site/` and the `feedback_email` default in the **TestFlight setup** workflow.

## App Information (App Store tab, App Information)

| Field | Value |
|---|---|
| Name | `DayForge: Daily Planner` (23 of 30 characters) |
| Subtitle | `Plan, invoice, follow up fast.` (30 of 30) |
| Primary category | Productivity |
| Secondary category | Business |
| Content Rights | No, it does not contain, show or access third-party content |
| Age Rating | Answer None or No to every question. The result is 4+. |
| Privacy Policy URL | the one above |

## Pricing and Availability

- Price: Free. The money comes from the in-app purchases below.
- Availability: every country and region, or the ones you pick.
- Agreements, Tax and Banking: the **Paid Apps** agreement must be Active before paid products can go on sale.
- EU: App Store Connect asks you to declare your trader status (Business, Compliance). Without it the app is not offered in the EU.

## App Privacy (App Privacy, Get Started)

- Privacy Policy URL: the one above.
- "Do you or your third-party partners collect data from this app?" Answer **No, we do not collect data from this app**. Plans, tasks and clients stay on the device and in the user's own private iCloud, which the developer cannot read. There are no analytics, ads or third-party SDKs.
- Tracking: none. The privacy manifest in the app says the same.

## Version 1.0 page

| Field | Value |
|---|---|
| Promotional text | below (129 of 170 characters) |
| Description | below |
| Keywords | below (96 of 100 characters) |
| Support URL, Marketing URL | the URLs above |
| Version | `1.0` |
| Copyright | `2026 Dylan Moyes` |
| Build | the newest build in the list. Each upload appears a few minutes after it is processed. |
| Screenshots | iPhone 6.9" set, see the plan at the end |
| Version Release | your choice. After release, add the App Store link (`https://apps.apple.com/app/id6845493449`) to `site/index.html`. |

### Promotional text

```
Say it once. DayForge turns your voice into tasks, client reminders and invoice drafts, then plans your day around your meetings.
```

### Description

```
DayForge is the daily command center for small businesses. One Today screen brings your calendar, tasks, client follow-ups and unpaid invoices together, and plans the day for you.

Plan my day. Tap once. DayForge ranks what matters and drops it into the gaps between your meetings. Planning runs on your device.

Just say it. "Call Sam tomorrow 3pm, invoice Acme 450 dollars, follow up with Priya Friday." Review, tap, done.

Always in view. Home and Lock Screen widgets, a Live Activity for your current focus block, and Siri Shortcuts.

Never let a client go cold. Set a check-in cadence per client and get nudged when one is due.

Get paid. Create invoices, export polished PDFs, track what is outstanding.

Private by design. Your data stays on your device and in your own iCloud. No ads, no tracking, no accounts.

PLANS
- Free: Today view, up to 15 active tasks
- Pro: AI planning, voice capture, widgets, Live Activities, calendar export
- Business: Pro plus client CRM, invoices with PDF export and plan sharing

Subscriptions renew automatically unless cancelled at least 24 hours before the end of the period. Manage them in your Apple ID settings.

Terms of Use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: https://dmoyes827-cmyk.github.io/dayforge-ios/privacy/
```

### Keywords

```
planner,daily,schedule,invoice,crm,clients,tasks,voice,small business,freelance,follow up,widget
```

### App Review Information

| Field | Value |
|---|---|
| Sign-in required | Off |
| First and last name | `Dylan` and `Moyes` |
| Phone | your mobile with the country code (`+61...`) |
| Email | `dmoyes827@gmail.com` |

Notes:

```
No account or sign-in is needed. DayForge works offline, and the Free plan includes the Today screen with up to 15 active tasks.

Paid features: Pro and Business are auto-renewable subscriptions in the group "DayForge Plans". Open More and tap the plan card at the top, or tap any locked feature, to see the paywall. Please test purchases with a sandbox account. Restore Purchases is on the paywall and under More > About.

TestFlight and review builds also show a Developer section (More > Developer > Unlock tier) that lets the developer try Pro and Business without paying. It only appears in TestFlight and review builds and is not in the public App Store release.

Calendar, Microphone and Speech Recognition permissions are requested only when a feature needs them (planning around meetings, voice capture). Voice is processed on the device where supported. Team sharing sends the day's plan through the system share sheet. The developer runs no servers and receives no user data.
```

## In-App Purchases

Create the subscription group first, then the products. Use each display name as its reference name. Descriptions are 45 characters or fewer, which App Store Connect enforces.

| Product ID | Type | Display name | Description | Price |
|---|---|---|---|---|
| `com.dayforge.pro.monthly` | Auto-renewable, 1 month (group "DayForge Plans") | DayForge Pro Monthly | `AI planning, voice, widgets, Live Activities` | $9.99 |
| `com.dayforge.pro.yearly` | Auto-renewable, 1 year (same group) | DayForge Pro Yearly | `All Pro features for a year. Best value.` | $79.99 |
| `com.dayforge.business.monthly` | Auto-renewable, 1 month (same group, higher level) | DayForge Business | `Clients, invoices, PDF export, team sharing` | $24.99 |
| `com.dayforge.addon.themes` | Non-consumable | Theme Pack | `Aurora, Sunset, Midnight and Graphite themes.` | $4.99 |
| `com.dayforge.addon.templates` | Non-consumable | Invoice Templates | `Modern, Bold and Minimal invoice PDF layouts.` | $4.99 |
| `com.dayforge.addon.aiboost10` | Consumable | AI Boost | `10 AI day plans, no subscription needed.` | $1.99 |

- Subscription group display name: `DayForge Plans`.
- Group level order: Business (1), Pro Yearly (2), Pro Monthly (2).
- Every product needs a review screenshot. A screenshot of the paywall (More, then the plan card) works for all six.
- Attach the products to the 1.0 version on its page (In-App Purchases and Subscriptions) before you submit it.

## TestFlight (TestFlight tab, Test Information)

Internal testers (people on your App Store Connect team) need none of this and get no Beta App Review. The **TestFlight setup** workflow puts them in an internal group, sends the invitation and fills in the form below. Anyone outside the team is an external tester: fill the form in, add them to an external group, attach a build and submit it for Beta App Review (about a day for the first build).

If the form shows a language other than English (US), such as English (Australia), paste the same values there or add English (US) with "Add language".

| Field | Value |
|---|---|
| Feedback Email | `dmoyes827@gmail.com` |
| Marketing URL | the URL above |
| Privacy Policy URL | the URL above |
| Contact information | the same name, phone and email as App Review Information |
| Sign-in required | Off |

Beta App Description:

```
DayForge is a daily command center for small businesses. One Today screen brings together your calendar, tasks, client follow-ups and unpaid invoices, and plans the day around your meetings. Try Plan my day, voice capture (tap the microphone and say a task), the widgets, and the Live Activity.

To try every paid feature without paying: More > Developer > Unlock tier.
```

Review notes:

```
No sign-in is required. Everything works offline. To see the paid features without buying, open More > Developer > Unlock tier and choose Pro or Business.
```

What to Test (per build):

```
Plan my day, voice capture, widgets and the focus Live Activity, clients and invoices (PDF export), and the paywall. More > Developer > Unlock tier unlocks Pro or Business for testing.
```

## Screenshots plan (iPhone 6.9", 1320 x 2868)

DayForge 1.0 is iPhone-only, so no iPad screenshots are needed. App Store Connect scales the 6.9" set down for smaller iPhones.

1. **Today:** "Your whole day, one screen" (Today with plan applied)
2. **Plan my day:** "Plans itself around your meetings" (schedule with focus blocks)
3. **Voice capture:** "Just say it" (parsed intents list)
4. **Widgets and Live Activity:** "Always one glance away" (home, lock screen, Dynamic Island)
5. **Clients:** "Never let a client go cold"
6. **Invoices:** "Get paid faster" (invoice and PDF)

Use the Forge theme in dark mode for 1 to 3 and light mode for 4 to 6. Seed realistic demo data with the developer override on Business.
