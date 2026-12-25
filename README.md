# HelperCalendar

Household week planner for family members and a helper.

- Family joins with the household PIN and plans daily todos and 2–3 meals.
- Helper joins with a 6-digit invite code, checks off tasks, marks meals cooked, and leaves notes.
- Family can record monthly helper salary in HKD and upload receipt photos.
- Data lives in Supabase. iPhone uses SwiftUI. Android uses Jetpack Compose.

## Prerequisites

- [Supabase CLI](https://supabase.com/docs/guides/cli) and Docker (for local Supabase)
- [Deno](https://deno.land/) at `/Users/lume/.deno/bin/deno` or on your `PATH`
- Xcode 27.2 (or matching simulator runtime) for iOS
- Android SDK and JDK for Android builds

## Backend

Start local Supabase, apply migrations, serve Edge Functions, and run unit tests:

```bash
npx supabase start
npx supabase db reset
npx supabase functions serve --no-verify-jwt
deno test supabase/tests
```

If `deno` is not on `PATH`, use the full path:

```bash
/Users/lume/.deno/bin/deno test supabase/tests
```

After `supabase start`, run `npx supabase status` and copy the **API URL** and **anon key** into the mobile apps (see below).

### Edge Functions and JWT verification

v1 clients authenticate with a **custom household session token** (`Authorization: Bearer <session_token>` from `create-household` / `join-household`), not Supabase Auth JWTs. For **local** `supabase functions serve --no-verify-jwt` and **hosted** projects, each function must accept those requests without Supabase JWT verification. This repo’s `supabase/config.toml` sets `verify_jwt = false` for every function (use the dashboard equivalent when deploying if you omit the stanzas):

```toml
[functions.create-household]
verify_jwt = false

[functions.join-household]
verify_jwt = false

[functions.get-week]
verify_jwt = false

[functions.mutate-plan]
verify_jwt = false

[functions.rotate-helper-code]
verify_jwt = false

[functions.translate-text]
verify_jwt = false

[functions.logout]
verify_jwt = false

[functions.get-salary]
verify_jwt = false

[functions.mutate-salary]
verify_jwt = false

[functions.upload-salary-receipt]
verify_jwt = false
```

### Secrets

Set these Edge Function secrets (local `.env` for `supabase functions serve`, and the hosted project dashboard before deploy):

- **`AUTH_PEPPER`** — pepper used when hashing household PINs, helper invite codes, and session tokens. If it is missing, the functions fall back to `dev-pepper` **only for local development**. Set a unique `AUTH_PEPPER` before any hosted deploy.
- **`TRANSLATE_API_URL`** — HTTP endpoint used by translation (`POST` JSON `{ text, targets: ["zh-Hant", "en"] }`). If it is unset, stored text is kept untranslated and marked `translation_failed`.

Database writes still go through Edge Functions using the service role; RLS blocks direct anon access to tables.

### Join requires a household code

`join-household` expects JSON with `mode` (`employer` or `helper`), `secret` (PIN or 6-digit helper code), and **`household_id`** or **`household_code`**. The public household code is 8 characters. A legacy UUID `household_id` is still accepted. The apps show the household code on create and in Settings; other members type that code to join.

Failed PIN or invite checks are recorded in `join_attempts`. Eight or more failures for the same household in 15 minutes return HTTP 429 with error code `TOO_MANY_ATTEMPTS`.

`POST /logout` deletes the current session row for the bearer token. The iOS and Android Settings screens call it before clearing the local session; if the call fails, the apps still clear local session and cached household data.

### Realtime vs polling

Tables are on the Realtime publication, but **RLS has no public SELECT policies**, so clients using the anon key cannot receive Realtime events. The iOS and Android week screens **poll `get-week` about every 4 seconds** while visible (and reload after local writes) so a second phone sees helper/family changes without live subscriptions.

### Error responses and correlation IDs

Successful and error JSON responses from Edge Functions include an **`X-Correlation-ID`** header. Error bodies use:

- `code` — machine-readable error code
- `message` — human-readable message
- `correlation_id` — same value as the header
- `details` — optional object (may be empty)

Example check against a running local stack (with `npx supabase functions serve --no-verify-jwt`, or `verify_jwt = false` in `config.toml`):

```bash
curl -i -X POST "http://127.0.0.1:54321/functions/v1/join-household" \
  -H "Content-Type: application/json" \
  -H "X-Correlation-ID: test-correlation-1" \
  -d '{"mode":"employer","secret":"12","household_id":"00000000-0000-0000-0000-000000000000"}'
```

Confirm the response header `X-Correlation-ID` and JSON fields `code`, `message`, `correlation_id`, and `details`.

## Mobile configuration (Supabase URL and anon key)

The iOS and Android apps default to the hosted HelperCalendar project:

- URL: `https://wftymboymcenmrbqppyi.supabase.co`
- Publishable key: set in `ios/HelperCalendar/Info.plist` and `android/app/build.gradle.kts`

Point both apps at your project (local or hosted) if you need a different backend. Environment variables still override the defaults.

### iOS

Edit `ios/HelperCalendar/Info.plist` keys **`SUPABASE_URL`** and **`SUPABASE_ANON_KEY`**, or set environment variables **`SUPABASE_URL`** / **`SUPABASE_ANON_KEY`** when launching from Xcode. `AppConfig.swift` resolves each value in order: **environment variables first**, then **Info.plist**, then built-in placeholder fallbacks.

For Simulator, use the URL from `npx supabase status` (often `http://127.0.0.1:54321`). `NSAllowsArbitraryLoads` is enabled for local HTTP.

Regenerate the Xcode project after editing `ios/project.yml`:

```bash
cd ios && xcodegen generate
```

### Android

`android/app/build.gradle.kts` defines `BuildConfig.SUPABASE_URL` and `BuildConfig.SUPABASE_ANON_KEY` from environment variables **`SUPABASE_URL`** and **`SUPABASE_ANON_KEY`**, with placeholder defaults if unset. Export them before Gradle, for example:

```bash
export SUPABASE_URL="http://10.0.2.2:54321"   # emulator → host machine
export SUPABASE_ANON_KEY="<anon key from supabase status>"
cd android && ./gradlew assembleDebug
```

Use `10.0.2.2` on the Android emulator to reach the host’s local Supabase; use your LAN IP or hosted URL on a physical device.

## iOS

Unit tests on the iOS Simulator (this environment):

```bash
DEVELOPER_DIR=/Applications/Xcode-27.2.app/Contents/Developer \
  xcodebuild test \
  -project ios/HelperCalendar.xcodeproj \
  -scheme HelperCalendar \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2'
```

Open the app in Simulator from Xcode, or build/run with the same `DEVELOPER_DIR` and destination.

### TestFlight (internal)

Archive **HelperCalendar** in Xcode (`Product` → `Archive`), upload to App Store Connect, and distribute via **TestFlight** to internal testers. Configure production `SUPABASE_URL` / `SUPABASE_ANON_KEY` in the plist or xcconfig before archiving.

## Android

```bash
cd android && ./gradlew testDebugUnitTest assembleDebug
```

Debug APK: `android/app/build/outputs/apk/debug/app-debug.apk` — sideload for **internal testing** (Play Console internal track is optional; store listing is out of scope).

## End-to-end verification (manual)

1. **Backend:** `npx supabase start`, `db reset`, `functions serve --no-verify-jwt`; `deno test supabase/tests` → all pass.
2. **Configure** both apps with URL and anon key from `supabase status`.
3. **Phone A:** Create household with a PIN; note **`household_code`** and helper code from the response / Settings.
4. **Phone B (family):** Join with same household code, PIN, mode employer.
5. **Phone C (helper):** Join with household code, 6-digit helper code, mode helper.
6. **Employer:** Add a task and a meal for the current week (Monday-start).
7. **Helper:** Toggle the task and mark the meal cooked; add a note.
8. **Employer (other device):** Within ~4s polling, week view updates without pull-to-refresh.
9. **Offline:** Disable network on one device; cached week remains read-only; mutations show errors and keep drafts until back online.
10. **Errors:** Trigger a bad join; verify `X-Correlation-ID` and error JSON shape (`code`, `message`, `correlation_id`, `details`).
11. **Language:** Switch 中文 / English in Settings; UI strings update.
12. **Employer:** Rotate helper code; old code rejected, new code works once.

## Spec coverage (implementation map)

| Capability | Tasks |
|------------|-------|
| Native iOS + Android | 5–6 |
| Supabase store and week APIs | 2–4 |
| PIN vs helper invite roles | 3 |
| Weekly repeating tasks | 1, 4 |
| Meals with notes | 4 |
| Auto translation + fallback | 4 |
| High-contrast week-first UI | 5–6 |
| Offline read-only | 5–6 |
| Error correlation IDs | 3–4 |
| TestFlight / internal Android install | this README |
| Public store listing | out of scope |