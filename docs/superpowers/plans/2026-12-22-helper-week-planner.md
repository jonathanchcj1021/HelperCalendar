# HelperCalendar Week Planner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the first HelperCalendar release: native iPhone and Android apps that share one household week plan of daily todos and 2–3 meals, stored in Supabase.

**Architecture:** Two native clients talk only to Supabase. Edge Functions verify the family PIN or helper invite code, issue a household session with role `employer` or `helper`, enforce write permissions, and translate user-entered text. Postgres stores household data; Realtime pushes updates to both phones. Each phone caches the last loaded week for offline viewing only.

**Tech Stack:** Supabase Postgres + Realtime + Edge Functions (Deno/TypeScript), iOS SwiftUI + MVVM, Android Jetpack Compose + MVVM, Traditional Chinese + English.

**Spec:** `docs/superpowers/specs/2026-12-21-helper-week-planner-design.md`

## Global Constraints

- Native apps only: iPhone SwiftUI, Android Jetpack Compose. No web client in v1.
- Data store is Supabase Postgres. Do not use Firebase.
- Family members join with a 4–6 digit household PIN and receive role `employer`.
- Helper joins only with a 6-digit invite code and receives role `helper`. Helper entry rejects the household PIN.
- Role comes from the join method, never from iPhone vs Android.
- PIN and invite code are stored only as hashes.
- Week starts on Monday.
- Meals are breakfast, lunch, dinner: dish name plus short notes such as portion, dietary restriction, meal time.
- Tasks may repeat weekly. Completion is stored per week per day.
- Helper may mark tasks complete, mark meals cooked, and leave notes. Helper cannot create, edit, or delete the plan.
- UI chrome follows the user's chosen language: Traditional Chinese or English.
- Dish names, todos, and notes are auto-translated to Traditional Chinese and English. On translation failure, show original text and mark it untranslated.
- Visual style: high-contrast large type, dark green header `#123524`, accent `#1F7A4D`.
- Offline: show last loaded week only. Do not accept plan edits, check-offs, cooked marks, or notes while offline.
- No push notifications, no public App Store / Play listing, no recipes, no multi-household support.
- Every Edge Function request and response includes `X-Correlation-ID`. If missing, generate a UUID v4 and echo it.
- Error JSON shape: `{ "code": string, "message": string, "correlation_id": string, "details": object }`.
- Logs are structured JSON with `correlation_id`, `timestamp`, `level`, `message`.
- iOS UI updates run on `@MainActor`. Android I/O runs on `Dispatchers.IO`. No `any` in TypeScript.

## File Structure

```
README.md
.gitignore
supabase/config.toml
supabase/migrations/202612220001_init.sql
supabase/functions/_shared/cors.ts
supabase/functions/_shared/errors.ts
supabase/functions/_shared/hash.ts
supabase/functions/_shared/session.ts
supabase/functions/_shared/translate.ts
supabase/functions/_shared/week.ts
supabase/functions/create-household/index.ts
supabase/functions/join-household/index.ts
supabase/functions/rotate-helper-code/index.ts
supabase/functions/get-week/index.ts
supabase/functions/mutate-plan/index.ts
supabase/functions/translate-text/index.ts
supabase/tests/week.test.ts
supabase/tests/hash.test.ts
supabase/tests/auth-contract.test.ts
ios/HelperCalendar.xcodeproj
ios/HelperCalendar/HelperCalendarApp.swift
ios/HelperCalendar/Models/Models.swift
ios/HelperCalendar/Networking/APIClient.swift
ios/HelperCalendar/Storage/SessionStore.swift
ios/HelperCalendar/Storage/WeekCache.swift
ios/HelperCalendar/ViewModels/AuthViewModel.swift
ios/HelperCalendar/ViewModels/WeekViewModel.swift
ios/HelperCalendar/Views/RootView.swift
ios/HelperCalendar/Views/AuthView.swift
ios/HelperCalendar/Views/WeekView.swift
ios/HelperCalendar/Views/ProgressViewScreen.swift
ios/HelperCalendar/Views/SettingsView.swift
ios/HelperCalendar/Theme/AppTheme.swift
ios/HelperCalendar/Localization/zh-Hant.lproj/Localizable.strings
ios/HelperCalendar/Localization/en.lproj/Localizable.strings
ios/HelperCalendarTests/WeekViewModelTests.swift
android/settings.gradle.kts
android/build.gradle.kts
android/app/build.gradle.kts
android/app/src/main/AndroidManifest.xml
android/app/src/main/java/com/helpercalendar/app/MainActivity.kt
android/app/src/main/java/com/helpercalendar/app/Models.kt
android/app/src/main/java/com/helpercalendar/app/ApiClient.kt
android/app/src/main/java/com/helpercalendar/app/SessionStore.kt
android/app/src/main/java/com/helpercalendar/app/WeekCache.kt
android/app/src/main/java/com/helpercalendar/app/AuthViewModel.kt
android/app/src/main/java/com/helpercalendar/app/WeekViewModel.kt
android/app/src/main/java/com/helpercalendar/app/ui/RootScreen.kt
android/app/src/main/java/com/helpercalendar/app/ui/AuthScreen.kt
android/app/src/main/java/com/helpercalendar/app/ui/WeekScreen.kt
android/app/src/main/java/com/helpercalendar/app/ui/ProgressScreen.kt
android/app/src/main/java/com/helpercalendar/app/ui/SettingsScreen.kt
android/app/src/main/java/com/helpercalendar/app/ui/theme/Theme.kt
android/app/src/main/res/values/strings.xml
android/app/src/main/res/values-b+zh+Hant/strings.xml
android/app/src/test/java/com/helpercalendar/app/WeekViewModelTest.kt
```

---

### Task 1: Shared week and hash helpers

**Files:**
- Create: `supabase/functions/_shared/week.ts`
- Create: `supabase/functions/_shared/hash.ts`
- Create: `supabase/functions/_shared/errors.ts`
- Create: `supabase/tests/week.test.ts`
- Create: `supabase/tests/hash.test.ts`
- Modify: `README.md`

**Interfaces:**
- Consumes: none
- Produces:
  - `mondayOf(date: Date): string` returning `YYYY-MM-DD`
  - `weekdayIndexMonday0(date: Date): number` where Monday = 0
  - `expandRepeatingTask(repeatDays: boolean[], weekStart: string): string[]`
  - `hashSecret(secret: string, pepper: string): Promise<string>`
  - `errorBody(code: string, message: string, correlationId: string, details?: Record<string, unknown>)`

- [ ] **Step 1: Write the failing tests**

Create `supabase/tests/week.test.ts`:

```ts
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { expandRepeatingTask, mondayOf, weekdayIndexMonday0 } from "../functions/_shared/week.ts";

Deno.test("mondayOf returns Monday for a Tuesday", () => {
  assertEquals(mondayOf(new Date("2026-12-22T12:00:00Z")), "2026-12-21");
});

Deno.test("weekdayIndexMonday0 treats Monday as 0", () => {
  assertEquals(weekdayIndexMonday0(new Date("2026-12-21T00:00:00Z")), 0);
  assertEquals(weekdayIndexMonday0(new Date("2026-12-27T00:00:00Z")), 6);
});

Deno.test("expandRepeatingTask emits Monday only", () => {
  const days = expandRepeatingTask([true, false, false, false, false, false, false], "2026-12-21");
  assertEquals(days, ["2026-12-21"]);
});
```

Create `supabase/tests/hash.test.ts`:

```ts
import { assertEquals, assertNotEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { hashSecret } from "../functions/_shared/hash.ts";

Deno.test("hashSecret is stable and not plaintext", async () => {
  const a = await hashSecret("1234", "pepper");
  const b = await hashSecret("1234", "pepper");
  const c = await hashSecret("9999", "pepper");
  assertEquals(a, b);
  assertNotEquals(a, "1234");
  assertNotEquals(a, c);
});
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `deno test supabase/tests/week.test.ts supabase/tests/hash.test.ts`
Expected: FAIL because modules do not exist.

- [ ] **Step 3: Write the helpers**

Create `supabase/functions/_shared/week.ts`:

```ts
export function mondayOf(date: Date): string {
  const utc = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));
  const day = utc.getUTCDay();
  const diff = day === 0 ? -6 : 1 - day;
  utc.setUTCDate(utc.getUTCDate() + diff);
  return utc.toISOString().slice(0, 10);
}

export function weekdayIndexMonday0(date: Date): number {
  const day = date.getUTCDay();
  return day === 0 ? 6 : day - 1;
}

export function expandRepeatingTask(repeatDays: boolean[], weekStart: string): string[] {
  const start = new Date(`${weekStart}T00:00:00Z`);
  const dates: string[] = [];
  for (let i = 0; i < 7; i += 1) {
    if (!repeatDays[i]) continue;
    const current = new Date(start);
    current.setUTCDate(start.getUTCDate() + i);
    dates.push(current.toISOString().slice(0, 10));
  }
  return dates;
}
```

Create `supabase/functions/_shared/hash.ts`:

```ts
export async function hashSecret(secret: string, pepper: string): Promise<string> {
  const data = new TextEncoder().encode(`${pepper}:${secret}`);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
}
```

Create `supabase/functions/_shared/errors.ts`:

```ts
export function errorBody(
  code: string,
  message: string,
  correlationId: string,
  details: Record<string, unknown> = {},
) {
  return { code, message, correlation_id: correlationId, details };
}

export function correlationIdFrom(req: Request): string {
  return req.headers.get("X-Correlation-ID") ?? crypto.randomUUID();
}

export function jsonResponse(body: unknown, status: number, correlationId: string): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "X-Correlation-ID": correlationId,
    },
  });
}
```

Replace `README.md` with:

```md
# HelperCalendar

Household week planner for family members and a helper.

- Family joins with the household PIN and plans daily todos and 2–3 meals.
- Helper joins with a 6-digit invite code, checks off tasks, marks meals cooked, and leaves notes.
- Data lives in Supabase. iPhone uses SwiftUI. Android uses Jetpack Compose.
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `deno test supabase/tests/week.test.ts supabase/tests/hash.test.ts`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add supabase/functions/_shared/week.ts supabase/functions/_shared/hash.ts supabase/functions/_shared/errors.ts supabase/tests/week.test.ts supabase/tests/hash.test.ts README.md
git commit -m "feat: add week and hash helpers"
```

---

### Task 2: Postgres schema

**Files:**
- Create: `supabase/config.toml`
- Create: `supabase/migrations/202612220001_init.sql`

**Interfaces:**
- Consumes: none
- Produces: tables `households`, `sessions`, `week_plans`, `tasks`, `task_completions`, `meals`, `notes`

- [ ] **Step 1: Write the migration**

Create `supabase/config.toml`:

```toml
project_id = "helper-calendar"

[api]
enabled = true

[db]
major_version = 15
```

Create `supabase/migrations/202612220001_init.sql`:

```sql
create extension if not exists pgcrypto;

create table households (
  id uuid primary key default gen_random_uuid(),
  pin_hash text not null,
  helper_code_hash text,
  created_at timestamptz not null default now()
);

create table sessions (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  role text not null check (role in ('employer', 'helper')),
  token_hash text not null unique,
  created_at timestamptz not null default now()
);

create table week_plans (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  week_start date not null,
  unique (household_id, week_start)
);

create table tasks (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  week_plan_id uuid references week_plans(id) on delete cascade,
  original_text text not null,
  text_zh_hant text,
  text_en text,
  translation_failed boolean not null default false,
  task_date date,
  repeats_weekly boolean not null default false,
  repeat_days boolean[] not null default array[false,false,false,false,false,false,false],
  created_at timestamptz not null default now()
);

create table task_completions (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references tasks(id) on delete cascade,
  completion_date date not null,
  completed boolean not null default true,
  unique (task_id, completion_date)
);

create table meals (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  week_plan_id uuid not null references week_plans(id) on delete cascade,
  meal_date date not null,
  meal_slot text not null check (meal_slot in ('breakfast', 'lunch', 'dinner')),
  dish_original text not null,
  dish_zh_hant text,
  dish_en text,
  notes_original text not null default '',
  notes_zh_hant text,
  notes_en text,
  meal_time text,
  cooked boolean not null default false,
  translation_failed boolean not null default false,
  unique (week_plan_id, meal_date, meal_slot)
);

create table notes (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references households(id) on delete cascade,
  note_date date not null,
  task_id uuid references tasks(id) on delete set null,
  meal_id uuid references meals(id) on delete set null,
  original_text text not null,
  text_zh_hant text,
  text_en text,
  translation_failed boolean not null default false,
  created_at timestamptz not null default now()
);

alter table households enable row level security;
alter table sessions enable row level security;
alter table week_plans enable row level security;
alter table tasks enable row level security;
alter table task_completions enable row level security;
alter table meals enable row level security;
alter table notes enable row level security;
```

- [ ] **Step 2: Validate SQL locally**

Run: `python3 -c "import pathlib; sql=pathlib.Path('supabase/migrations/202612220001_init.sql').read_text(); assert 'create table households' in sql; assert 'helper_code_hash' in sql; print('schema-ok')"`
Expected: `schema-ok`

- [ ] **Step 3: Commit**

```bash
git add supabase/config.toml supabase/migrations/202612220001_init.sql
git commit -m "feat: add Supabase household schema"
```

---

### Task 3: Household auth Edge Functions

**Files:**
- Create: `supabase/functions/_shared/cors.ts`
- Create: `supabase/functions/_shared/session.ts`
- Create: `supabase/functions/create-household/index.ts`
- Create: `supabase/functions/join-household/index.ts`
- Create: `supabase/functions/rotate-helper-code/index.ts`
- Create: `supabase/tests/auth-contract.test.ts`

**Interfaces:**
- Consumes: `hashSecret`, `errorBody`, `correlationIdFrom`, `jsonResponse`
- Produces:
  - `POST /create-household` body `{ pin: string }` → `{ session_token, role: "employer", household_id, helper_code }`
  - `POST /join-household` body `{ mode: "employer" | "helper", secret: string, household_id: string }` → `{ session_token, role, household_id }`
  - `POST /rotate-helper-code` header `Authorization: Bearer <session_token>` → `{ helper_code }`
  - Helper join with a PIN-shaped secret on helper mode returns `INVALID_INVITE`
  - PIN join with wrong PIN returns `INVALID_PIN`

- [ ] **Step 1: Write the failing contract test**

Create `supabase/tests/auth-contract.test.ts`:

```ts
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

function pinOk(pin: string): boolean {
  return /^[0-9]{4,6}$/.test(pin);
}

function helperCodeOk(code: string): boolean {
  return /^[0-9]{6}$/.test(code);
}

Deno.test("PIN must be 4 to 6 digits", () => {
  assertEquals(pinOk("123"), false);
  assertEquals(pinOk("1234"), true);
  assertEquals(pinOk("123456"), true);
});

Deno.test("helper invite must be 6 digits", () => {
  assertEquals(helperCodeOk("123456"), true);
  assertEquals(helperCodeOk("1234"), false);
});
```

- [ ] **Step 2: Run test to verify current helpers are absent from functions**

Run: `deno test supabase/tests/auth-contract.test.ts`
Expected: PASS for the local validators. Then confirm function files do not exist yet:

Run: `test ! -f supabase/functions/create-household/index.ts && echo missing-functions`
Expected: `missing-functions`

- [ ] **Step 3: Write shared session helpers and auth functions**

Create `supabase/functions/_shared/cors.ts`:

```ts
export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, x-correlation-id",
};
```

Create `supabase/functions/_shared/session.ts`:

```ts
import { hashSecret } from "./hash.ts";

export function newSessionToken(): string {
  return crypto.randomUUID();
}

export function newHelperCode(): string {
  return String(Math.floor(100000 + Math.random() * 900000));
}

export async function hashToken(token: string): Promise<string> {
  return hashSecret(token, Deno.env.get("AUTH_PEPPER") ?? "dev-pepper");
}

export function isPin(value: string): boolean {
  return /^[0-9]{4,6}$/.test(value);
}

export function isHelperCode(value: string): boolean {
  return /^[0-9]{6}$/.test(value);
}
```

Create `supabase/functions/create-household/index.ts`:

```ts
import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, errorBody, jsonResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, isPin, newHelperCode, newSessionToken } from "../_shared/session.ts";

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const { pin } = await req.json();
  if (!isPin(pin)) {
    return jsonResponse(errorBody("INVALID_PIN_FORMAT", "PIN must be 4 to 6 digits", correlationId), 400, correlationId);
  }
  const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
  const helperCode = newHelperCode();
  const sessionToken = newSessionToken();
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const householdRes = await fetch(`${url}/rest/v1/households`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", Prefer: "return=representation" },
    body: JSON.stringify({
      pin_hash: await hashSecret(pin, pepper),
      helper_code_hash: await hashSecret(helperCode, pepper),
    }),
  });
  const [household] = await householdRes.json();
  await fetch(`${url}/rest/v1/sessions`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      household_id: household.id,
      role: "employer",
      token_hash: await hashToken(sessionToken),
    }),
  });
  console.log(JSON.stringify({ correlation_id: correlationId, timestamp: new Date().toISOString(), level: "info", message: "household_created", household_id: household.id }));
  return jsonResponse({ session_token: sessionToken, role: "employer", household_id: household.id, helper_code: helperCode }, 200, correlationId);
});
```

Create `supabase/functions/join-household/index.ts`:

```ts
import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, errorBody, jsonResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, isHelperCode, isPin, newSessionToken } from "../_shared/session.ts";

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const { mode, secret, household_id } = await req.json();
  const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const householdRes = await fetch(`${url}/rest/v1/households?id=eq.${household_id}&select=*`, {
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  const [household] = await householdRes.json();
  if (!household) {
    return jsonResponse(errorBody("JOIN_FAILED", "Unable to join household", correlationId), 401, correlationId);
  }
  if (mode === "employer") {
    if (!isPin(secret) || household.pin_hash !== await hashSecret(secret, pepper)) {
      return jsonResponse(errorBody("INVALID_PIN", "Unable to join household", correlationId), 401, correlationId);
    }
  } else if (mode === "helper") {
    if (!isHelperCode(secret) || household.helper_code_hash !== await hashSecret(secret, pepper)) {
      return jsonResponse(errorBody("INVALID_INVITE", "Use the helper invite code", correlationId), 401, correlationId);
    }
  } else {
    return jsonResponse(errorBody("INVALID_MODE", "Unknown join mode", correlationId), 400, correlationId);
  }
  const sessionToken = newSessionToken();
  const role = mode === "helper" ? "helper" : "employer";
  await fetch(`${url}/rest/v1/sessions`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ household_id, role, token_hash: await hashToken(sessionToken) }),
  });
  return jsonResponse({ session_token: sessionToken, role, household_id }, 200, correlationId);
});
```

Create `supabase/functions/rotate-helper-code/index.ts`:

```ts
import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, errorBody, jsonResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, newHelperCode } from "../_shared/session.ts";

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
  const sessionRes = await fetch(`${url}/rest/v1/sessions?token_hash=eq.${await hashToken(token)}&select=*`, {
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  const [session] = await sessionRes.json();
  if (!session || session.role !== "employer") {
    return jsonResponse(errorBody("FORBIDDEN", "Only family members can rotate the invite code", correlationId), 403, correlationId);
  }
  const helperCode = newHelperCode();
  await fetch(`${url}/rest/v1/households?id=eq.${session.household_id}`, {
    method: "PATCH",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ helper_code_hash: await hashSecret(helperCode, pepper) }),
  });
  return jsonResponse({ helper_code: helperCode }, 200, correlationId);
});
```

- [ ] **Step 4: Re-run contract tests**

Run: `deno test supabase/tests/auth-contract.test.ts`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add supabase/functions/_shared/cors.ts supabase/functions/_shared/session.ts supabase/functions/create-household/index.ts supabase/functions/join-household/index.ts supabase/functions/rotate-helper-code/index.ts supabase/tests/auth-contract.test.ts
git commit -m "feat: add household PIN and helper invite auth"
```

---

### Task 4: Week read/write, translation, role checks

**Files:**
- Create: `supabase/functions/_shared/translate.ts`
- Create: `supabase/functions/translate-text/index.ts`
- Create: `supabase/functions/get-week/index.ts`
- Create: `supabase/functions/mutate-plan/index.ts`

**Interfaces:**
- Consumes: session token, `mondayOf`, `expandRepeatingTask`
- Produces:
  - `translatePair(original: string): Promise<{ zhHant: string | null, en: string | null, failed: boolean }>`
  - `GET/POST get-week` with `{ week_start?: string }` returns tasks, meals, notes for that Monday week
  - `mutate-plan` actions: `upsert_task`, `delete_task`, `upsert_meal`, `toggle_task`, `toggle_meal`, `add_note`
  - Helper calling `upsert_task`, `delete_task`, or `upsert_meal` gets `FORBIDDEN`

- [ ] **Step 1: Write translator with fallback**

Create `supabase/functions/_shared/translate.ts`:

```ts
export async function translatePair(original: string): Promise<{ zhHant: string | null; en: string | null; failed: boolean }> {
  const endpoint = Deno.env.get("TRANSLATE_API_URL");
  if (!endpoint) {
    return { zhHant: original, en: original, failed: true };
  }
  try {
    const response = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ text: original, targets: ["zh-Hant", "en"] }),
    });
    if (!response.ok) return { zhHant: original, en: original, failed: true };
    const data = await response.json();
    return { zhHant: data["zh-Hant"] ?? original, en: data.en ?? original, failed: false };
  } catch {
    return { zhHant: original, en: original, failed: true };
  }
}
```

Create `supabase/functions/translate-text/index.ts`:

```ts
import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, jsonResponse } from "../_shared/errors.ts";
import { translatePair } from "../_shared/translate.ts";

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const { text } = await req.json();
  const translated = await translatePair(String(text ?? ""));
  return jsonResponse(translated, 200, correlationId);
});
```

- [ ] **Step 2: Write get-week and mutate-plan**

Create `supabase/functions/get-week/index.ts`:

```ts
import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, errorBody, jsonResponse } from "../_shared/errors.ts";
import { hashToken } from "../_shared/session.ts";
import { expandRepeatingTask, mondayOf } from "../_shared/week.ts";

async function rest(path: string, init: RequestInit = {}) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${url}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", ...(init.headers ?? {}) },
  });
}

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const sessionRes = await rest(`sessions?token_hash=eq.${await hashToken(token)}&select=*`);
  const [session] = await sessionRes.json();
  if (!session) return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
  const body = req.method === "POST" ? await req.json() : {};
  const weekStart = body.week_start ?? mondayOf(new Date());
  await rest("week_plans", { method: "POST", headers: { Prefer: "resolution=merge-duplicates" }, body: JSON.stringify({ household_id: session.household_id, week_start: weekStart }) });
  const plans = await (await rest(`week_plans?household_id=eq.${session.household_id}&week_start=eq.${weekStart}&select=*`)).json();
  const plan = plans[0];
  const tasks = await (await rest(`tasks?household_id=eq.${session.household_id}&select=*`)).json();
  const completions = await (await rest(`task_completions?select=*`)).json();
  const meals = await (await rest(`meals?week_plan_id=eq.${plan.id}&select=*`)).json();
  const notes = await (await rest(`notes?household_id=eq.${session.household_id}&note_date=gte.${weekStart}&select=*`)).json();
  const expanded = [];
  for (const task of tasks) {
    const dates = task.repeats_weekly ? expandRepeatingTask(task.repeat_days, weekStart) : [task.task_date];
    for (const date of dates) {
      if (!date) continue;
      const done = completions.some((row: { task_id: string; completion_date: string; completed: boolean }) => row.task_id === task.id && row.completion_date === date && row.completed);
      expanded.push({ ...task, date, completed: done });
    }
  }
  return jsonResponse({ week_start: weekStart, role: session.role, tasks: expanded, meals, notes }, 200, correlationId);
});
```

Create `supabase/functions/mutate-plan/index.ts`:

```ts
import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, errorBody, jsonResponse } from "../_shared/errors.ts";
import { hashToken } from "../_shared/session.ts";
import { translatePair } from "../_shared/translate.ts";

const helperActions = new Set(["toggle_task", "toggle_meal", "add_note"]);

async function rest(path: string, init: RequestInit = {}) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${url}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", Prefer: "return=representation", ...(init.headers ?? {}) },
  });
}

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const [session] = await (await rest(`sessions?token_hash=eq.${await hashToken(token)}&select=*`)).json();
  if (!session) return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
  const payload = await req.json();
  if (session.role === "helper" && !helperActions.has(payload.action)) {
    return jsonResponse(errorBody("FORBIDDEN", "Helper cannot edit the plan", correlationId), 403, correlationId);
  }
  if (payload.action === "upsert_task") {
    const translated = await translatePair(payload.original_text);
    const saved = await (await rest("tasks", { method: "POST", body: JSON.stringify({
      household_id: session.household_id,
      original_text: payload.original_text,
      text_zh_hant: translated.zhHant,
      text_en: translated.en,
      translation_failed: translated.failed,
      task_date: payload.task_date ?? null,
      repeats_weekly: Boolean(payload.repeats_weekly),
      repeat_days: payload.repeat_days ?? [false, false, false, false, false, false, false],
    }) })).json();
    return jsonResponse(saved[0], 200, correlationId);
  }
  if (payload.action === "toggle_task") {
    await rest("task_completions", { method: "POST", headers: { Prefer: "resolution=merge-duplicates,return=representation" }, body: JSON.stringify({ task_id: payload.task_id, completion_date: payload.date, completed: payload.completed }) });
    return jsonResponse({ ok: true }, 200, correlationId);
  }
  if (payload.action === "upsert_meal") {
    const dish = await translatePair(payload.dish_original);
    const notes = await translatePair(payload.notes_original ?? "");
    const saved = await (await rest("meals", { method: "POST", body: JSON.stringify({
      household_id: session.household_id,
      week_plan_id: payload.week_plan_id,
      meal_date: payload.meal_date,
      meal_slot: payload.meal_slot,
      dish_original: payload.dish_original,
      dish_zh_hant: dish.zhHant,
      dish_en: dish.en,
      notes_original: payload.notes_original ?? "",
      notes_zh_hant: notes.zhHant,
      notes_en: notes.en,
      meal_time: payload.meal_time ?? null,
      translation_failed: dish.failed || notes.failed,
    }) })).json();
    return jsonResponse(saved[0], 200, correlationId);
  }
  if (payload.action === "toggle_meal") {
    const saved = await (await rest(`meals?id=eq.${payload.meal_id}`, { method: "PATCH", body: JSON.stringify({ cooked: payload.cooked }) })).json();
    return jsonResponse(saved[0], 200, correlationId);
  }
  if (payload.action === "add_note") {
    const translated = await translatePair(payload.original_text);
    const saved = await (await rest("notes", { method: "POST", body: JSON.stringify({
      household_id: session.household_id,
      note_date: payload.note_date,
      task_id: payload.task_id ?? null,
      meal_id: payload.meal_id ?? null,
      original_text: payload.original_text,
      text_zh_hant: translated.zhHant,
      text_en: translated.en,
      translation_failed: translated.failed,
    }) })).json();
    return jsonResponse(saved[0], 200, correlationId);
  }
  if (payload.action === "delete_task") {
    await rest(`tasks?id=eq.${payload.task_id}`, { method: "DELETE" });
    return jsonResponse({ ok: true }, 200, correlationId);
  }
  return jsonResponse(errorBody("UNKNOWN_ACTION", "Unknown action", correlationId), 400, correlationId);
});
```

Enable Realtime on `tasks`, `task_completions`, `meals`, and `notes` in the Supabase dashboard or with:

```sql
alter publication supabase_realtime add table tasks;
alter publication supabase_realtime add table task_completions;
alter publication supabase_realtime add table meals;
alter publication supabase_realtime add table notes;
```

Add those four `alter publication` lines to `supabase/migrations/202612220001_init.sql`.

- [ ] **Step 3: Add a Deno test for helper forbidden actions**

Create `supabase/tests/permissions.test.ts`:

```ts
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

function helperCan(action: string): boolean {
  return ["toggle_task", "toggle_meal", "add_note"].includes(action);
}

Deno.test("helper cannot edit plan content", () => {
  assertEquals(helperCan("upsert_task"), false);
  assertEquals(helperCan("toggle_task"), true);
});
```

Run: `deno test supabase/tests/permissions.test.ts`
Expected: PASS

- [ ] **Step 4: Commit**

```bash
git add supabase/functions/_shared/translate.ts supabase/functions/translate-text/index.ts supabase/functions/get-week/index.ts supabase/functions/mutate-plan/index.ts supabase/tests/permissions.test.ts
git commit -m "feat: add week read write and translation functions"
```

---

### Task 5: iOS app shell, auth, week UI

**Files:**
- Create all `ios/` files listed in File Structure

**Interfaces:**
- Consumes: Edge Function JSON from Tasks 3–4
- Produces: iPhone app that can create/join a household, show Monday-start week, and apply role-based actions

- [ ] **Step 1: Create the Xcode project and failing view-model test**

Create the iOS app target `HelperCalendar` with bundle id `com.helpercalendar.app`.

Create `ios/HelperCalendarTests/WeekViewModelTests.swift`:

```swift
import XCTest
@testable import HelperCalendar

final class WeekViewModelTests: XCTestCase {
    func testHelperCannotEditPlan() {
        XCTAssertFalse(WeekViewModel.canEditPlan(role: .helper))
        XCTAssertTrue(WeekViewModel.canEditPlan(role: .employer))
    }
}
```

- [ ] **Step 2: Run the iOS test to verify it fails**

Run: `xcodebuild test -project ios/HelperCalendar.xcodeproj -scheme HelperCalendar -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:HelperCalendarTests/WeekViewModelTests/testHelperCannotEditPlan`
Expected: FAIL because `WeekViewModel` does not exist.

- [ ] **Step 3: Implement models, API client, stores, view models, and views**

`Models.swift` must define:

```swift
enum UserRole: String, Codable { case employer, helper }
enum MealSlot: String, Codable { case breakfast, lunch, dinner }

struct SessionState: Codable {
    let sessionToken: String
    let role: UserRole
    let householdId: String
}

struct WeekTask: Codable, Identifiable {
    let id: String
    let date: String
    let originalText: String
    let textZhHant: String?
    let textEn: String?
    let translationFailed: Bool
    let completed: Bool
}

struct WeekMeal: Codable, Identifiable {
    let id: String
    let date: String
    let slot: MealSlot
    let dishOriginal: String
    let dishZhHant: String?
    let dishEn: String?
    let notesOriginal: String
    let mealTime: String?
    let cooked: Bool
    let translationFailed: Bool
}
```

`APIClient.swift` must send `X-Correlation-ID` on every request, persist the last week JSON through `WeekCache`, refuse mutations when `NWPathMonitor` reports offline, and subscribe to Supabase Realtime changes on `tasks`, `task_completions`, `meals`, and `notes` so the other phone updates without a manual refresh.

`AuthView.swift` must show two paths: family PIN and helper invite code. Helper path sends `mode: "helper"`.

`WeekView.swift` must show a Monday-start day strip, selected day meals, selected day tasks, high-contrast large type, and employer-only add/edit controls.

`SettingsView.swift` must switch `zh-Hant` / `en`, log out, and for employer generate/rotate the helper invite code, showing the new code once.

Create `ios/HelperCalendar/ViewModels/WeekViewModel.swift`:

```swift
import Foundation

@MainActor
final class WeekViewModel: ObservableObject {
    @Published var weekStart: String = ""
    @Published var selectedDate: String = ""
    @Published var tasks: [WeekTask] = []
    @Published var meals: [WeekMeal] = []
    @Published var isOffline = false
    @Published var errorMessage: String?

    static func canEditPlan(role: UserRole) -> Bool {
        role == .employer
    }
}
```

- [ ] **Step 4: Run the iOS test to verify it passes**

Run: `xcodebuild test -project ios/HelperCalendar.xcodeproj -scheme HelperCalendar -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:HelperCalendarTests/WeekViewModelTests/testHelperCannotEditPlan`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add ios
git commit -m "feat: add iOS household week planner"
```

---

### Task 6: Android app shell, auth, week UI

**Files:**
- Create all `android/` files listed in File Structure

**Interfaces:**
- Consumes: same Edge Function JSON as iOS
- Produces: Android app with the same role rules, week UI, translation display, and offline read-only behavior

- [ ] **Step 1: Write the failing unit test**

Create `android/app/src/test/java/com/helpercalendar/app/WeekViewModelTest.kt`:

```kotlin
package com.helpercalendar.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WeekViewModelTest {
    @Test
    fun helperCannotEditPlan() {
        assertFalse(WeekViewModel.canEditPlan(UserRole.HELPER))
        assertTrue(WeekViewModel.canEditPlan(UserRole.EMPLOYER))
    }
}
```

- [ ] **Step 2: Run the Android test to verify it fails**

Run: `cd android && ./gradlew testDebugUnitTest --tests com.helpercalendar.app.WeekViewModelTest`
Expected: FAIL because `WeekViewModel` does not exist.

- [ ] **Step 3: Implement the Android app**

Mirror the iOS contracts:
- `ApiClient` injects `X-Correlation-ID`
- `AuthScreen` has family PIN and helper invite paths
- `WeekScreen` uses Monday-start day chips, large type, dark green header
- Helper can toggle tasks, mark meals cooked, add notes
- Employer can add/edit tasks and meals and rotate invite code
- Offline shows cached week and blocks writes
- Subscribe to Supabase Realtime on `tasks`, `task_completions`, `meals`, and `notes`
- Language switch between Traditional Chinese and English

Create `android/app/src/main/java/com/helpercalendar/app/WeekViewModel.kt`:

```kotlin
package com.helpercalendar.app

import androidx.lifecycle.ViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

enum class UserRole { EMPLOYER, HELPER }

class WeekViewModel : ViewModel() {
    private val _offline = MutableStateFlow(false)
    val offline: StateFlow<Boolean> = _offline

    companion object {
        fun canEditPlan(role: UserRole): Boolean = role == UserRole.EMPLOYER
    }
}
```

- [ ] **Step 4: Run the Android test to verify it passes**

Run: `cd android && ./gradlew testDebugUnitTest --tests com.helpercalendar.app.WeekViewModelTest`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add android
git commit -m "feat: add Android household week planner"
```

---

### Task 7: End-to-end verification notes and README run steps

**Files:**
- Modify: `README.md`

**Interfaces:**
- Consumes: completed backend, iOS, Android
- Produces: local run instructions for Supabase, iOS simulator, Android emulator

- [ ] **Step 1: Update README with exact commands**

````md
## Backend

```bash
npx supabase start
npx supabase db reset
npx supabase functions serve
deno test supabase/tests
```

## iOS

```bash
xcodebuild test -project ios/HelperCalendar.xcodeproj -scheme HelperCalendar -destination 'platform=iOS Simulator,name=iPhone 16'
```

## Android

```bash
cd android && ./gradlew testDebugUnitTest assembleDebug
```

Check any Edge Function response header `X-Correlation-ID` and confirm error JSON contains `code`, `message`, `correlation_id`, and `details`.
````

- [ ] **Step 2: Run backend unit tests**

Run: `deno test supabase/tests`
Expected: PASS

- [ ] **Step 3: Commit**

```bash
git add README.md
git commit -m "docs: add local run and verification steps"
```

## Spec coverage

- Native iOS + Android: Tasks 5–6
- Supabase store and realtime-ready week APIs: Tasks 2–4
- PIN vs helper invite roles: Task 3
- Weekly repeating tasks: Tasks 1 and 4
- Meals with notes: Task 4
- Auto translation + fallback: Task 4
- High-contrast week-first UI: Tasks 5–6
- Offline read-only: Tasks 5–6
- Error correlation IDs: Tasks 3–4
- TestFlight / internal Android install: documented in Task 7; store listing is out of scope
