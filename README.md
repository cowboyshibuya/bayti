# Bayti

The home you share, in one place: plans, bills, expenses, shopping, documents and notes. An iPhone app in
SwiftUI, with Supabase behind it, in English and French.

| Folder | What's in it |
|---|---|
| `ios` | The iPhone app, its widgets and its tests |
| `supabase` | The database: tables, access rules and their tests |
| `web` | The public website |
| `design` | Logos and screens |

The first version was a web app on Next.js and Convex. Its code is kept under the `web-v1` tag.

## Run the app
1. `supabase start` (needs Docker; ports 573xx)
2. `cd ios && xcodegen generate`, then open `Bayti.xcodeproj` and run

People sign in with an email and a password. To try the app, tap "Use the test account" (debug builds on the
local server only). `supabase/seed.sql` makes that account and its sample home; `supabase db reset` loads it,
but also erases everything else on the local server.

## Test it
- `supabase test db`: who may see and change what
- Tests in Xcode: storage, and several phones syncing through the local Supabase (it must be running)

## How it looks
`ios/Bayti/Design/Theme.swift` holds the colours and shared pieces. Every page sits on `Glow`, the warm light from the
old web dashboard. Anything you add, edit or confirm opens in one floating card (`Tray.swift`) that
changes height between steps. Screens from the redesign are in `design/screens`.

The app icon is logo A in purple. `design/logo/brand-kit` holds every logo as SVG (A purple, A warm, B, C); `make.py` writes them.
Expenses and bills share one form, `Features/MoneyPad.swift`.

## How sync works
The screens only read and write the phone's own SQLite copy (`LocalStore`). `SyncEngine` sends pending
edits, then fetches every row changed since the last revision it saw. Each household has one revision
counter, raised on every change; phones listen to it to know when to sync. Deletes are marked, not
erased. If two people edit the same item, the last edit to arrive wins. Notes are the exception: when
someone writes without having seen the other's latest text, the database keeps both as separate notes.

Permissions are enforced in the database (`supabase/migrations`), not only in the app.

## Bills and reminders
Paying a repeating bill creates the next one. Its id is derived from the paid bill's id, so two people
paying it at the same time still get a single next bill. Undoing the payment removes it again.

Reminders are local notifications that each phone plans from its own copy (`Reminders`). Something
added by someone else gets its reminder once this phone has synced: when the app is open, or when iOS
grants a background refresh.

## Calendar and tasks
A repeating event is one row; the phone works out the days (`Event.occurrences`), and `skips` lists the
ones removed. Editing changes the whole series. Finishing a repeating task creates the next one, like a
bill, and skips any turns that were missed.

## Documents
Each document says who can open it: everyone at home, adults (the default), chosen people, or only the
person who added it. Whoever added it decides, and an admin does once that person has left. Admins can't
open private documents, and those of someone who left stay closed unless they come back. The database
enforces this for the entry and its file (`private.can_open`), and a phone that loses access drops its
copy at the next sync. Only admins and adults can add, change or delete documents. Each
file is stored as one PDF in the private `documents` bucket, 25 MB at most. The text is read on the
phone (`DocumentReader`) and saved with the document so it can be searched. Others only see a document
once its file has been uploaded; the file is fetched when first opened, then kept on the phone.

## Widgets and Siri
Only the app touches the household's data. After each change it writes the next 14 days to a small file in
the App Group (`Shared/Snapshot.swift`); the widgets just draw that file. Ticking something in a widget
runs `TickIntent` inside the app, even when the app is closed. A change made on another phone shows up in
the widgets once this phone has synced. The widgets can't mark a bill as paid; tapping opens the app.

`ios/Bayti/App/SiriIntents.swift` holds what Siri and Shortcuts can do, and `AppShortcuts.xcstrings` the
phrases in English and French. An expense's amount is read as text (`SpokenAmount`), because Shortcuts
drops the cents of a number typed with a decimal comma. If an amount is unclear, nothing is saved.

Running on a real iPhone needs a signing team that has the App Group `group.com.cowboyshibuya.bayti`.

## Hosted server
Release builds use the hosted Supabase project in `ios/Config/Release.xcconfig` (publishable key only). Always
name it, because the Supabase tool otherwise works on the local one:

    supabase db push --remote=ngjtqypxtdmbakqbaomq
    supabase config push --workdir supabase/hosted --remote=ngjtqypxtdmbakqbaomq

Never push `supabase/config.jsonc` or `supabase/seed.sql` there: the first has limits loosened for the tests,
the second an account with a public password.

There is no email service yet, so addresses aren't confirmed and a forgotten password can't be reset by email.

## Put it on an iPhone by cable
Connect and unlock the iPhone, trust this Mac, and turn on Developer Mode (Settings > Privacy & Security). From `ios`:

    xcodebuild -project Bayti.xcodeproj -scheme Bayti -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/device -allowProvisioningUpdates build
    xcrun devicectl device install app --device <name> build/device/Build/Products/Release-iphoneos/Bayti.app

## TestFlight, later
1. Register the app in App Store Connect as `com.cowboyshibuya.bayti`.
2. Raise `CURRENT_PROJECT_VERSION` in `ios/project.yml` for each upload, run `xcodegen generate` there, then:

       xcodebuild -scheme Bayti -destination 'generic/platform=iOS' -archivePath build/Bayti.xcarchive -allowProvisioningUpdates archive
       xcodebuild -exportArchive -archivePath build/Bayti.xcarchive -exportOptionsPlist Config/ExportOptions.plist -allowProvisioningUpdates

Before the App Store: an email service for confirming addresses and resetting passwords, deleting your account inside the app, and a privacy policy.

## Website
In `web`: Astro, no tracking and almost no script. The words are in `src/copy`, in English and French; the app screens in
`src/screens` are real screenshots of a sample home (`simctl io screenshot`, 1600 px high).

```sh
cd web
bun install
bun run dev
```

`bun run deploy` puts it online on the Cloudflare Worker `bayti`, **replacing the first web app**. To let Cloudflare do it on each
push to `main`, set these in the Worker's Settings > Build: root directory `web`, build command `bun run build`, deploy command
`bunx wrangler deploy`. Until then its builds of this repo fail, and the first web app stays online.
