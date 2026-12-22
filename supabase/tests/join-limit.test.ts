import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { errorBody } from "../functions/_shared/errors.ts";
import {
  JOIN_ATTEMPT_LIMIT,
  JOIN_ATTEMPT_WINDOW_MS,
  joinAttemptWindowStartIso,
  joinAttemptsCountPath,
  joinAttemptsExceeded,
} from "../functions/_shared/join.ts";
import { sessionDeleteByTokenHashPath } from "../functions/_shared/session.ts";

Deno.test("join is blocked at 8 failed attempts", () => {
  assertEquals(JOIN_ATTEMPT_LIMIT, 8);
  assertEquals(joinAttemptsExceeded(7), false);
  assertEquals(joinAttemptsExceeded(8), true);
  assertEquals(joinAttemptsExceeded(9), true);
});

Deno.test("join attempt window is the last 15 minutes", () => {
  assertEquals(JOIN_ATTEMPT_WINDOW_MS, 15 * 60 * 1000);
  const nowMs = Date.parse("2026-12-22T12:00:00.000Z");
  assertEquals(joinAttemptWindowStartIso(nowMs), "2026-12-22T11:45:00.000Z");
});

Deno.test("join attempt count path scopes household and window", () => {
  const householdId = "550e8400-e29b-41d4-a716-446655440000";
  const windowStart = "2026-12-22T11:45:00.000Z";
  assertEquals(
    joinAttemptsCountPath(householdId, windowStart),
    `join_attempts?household_id=eq.${householdId}&created_at=gte.${encodeURIComponent(windowStart)}&select=created_at`,
  );
});

Deno.test("TOO_MANY_ATTEMPTS error JSON uses the standard shape", () => {
  const body = errorBody("TOO_MANY_ATTEMPTS", "Too many join attempts", "cid-join");
  assertEquals(body.code, "TOO_MANY_ATTEMPTS");
  assertEquals(body.message, "Too many join attempts");
  assertEquals(body.correlation_id, "cid-join");
  assertEquals(typeof body.details, "object");
});

Deno.test("logout deletes the session row by token hash", () => {
  assertEquals(
    sessionDeleteByTokenHashPath("abc123def"),
    "sessions?token_hash=eq.abc123def",
  );
});
