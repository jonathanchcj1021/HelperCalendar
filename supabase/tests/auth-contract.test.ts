import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { errorBody, withHandler, writeFailedResponse } from "../functions/_shared/errors.ts";
import { isUuid, newHelperCode } from "../functions/_shared/session.ts";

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

Deno.test("OPTIONS echoes X-Correlation-ID", async () => {
  const correlationId = "corr-options-1";
  const res = await withHandler(
    new Request("https://example.com", {
      method: "OPTIONS",
      headers: { "X-Correlation-ID": correlationId },
    }),
    async () => new Response("should-not-run"),
  );
  assertEquals(res.status, 200);
  assertEquals(res.headers.get("X-Correlation-ID"), correlationId);
  assertEquals(await res.text(), "ok");
});

Deno.test("uncaught errors return error JSON with correlation id", async () => {
  const correlationId = crypto.randomUUID();
  const res = await withHandler(
    new Request("https://example.com", {
      method: "POST",
      headers: { "X-Correlation-ID": correlationId },
    }),
    async () => {
      throw new Error("boom");
    },
  );
  assertEquals(res.status, 500);
  assertEquals(res.headers.get("X-Correlation-ID"), correlationId);
  const body = await res.json();
  assertEquals(body.code, "INTERNAL_ERROR");
  assertEquals(body.message, "An unexpected error occurred");
  assertEquals(body.correlation_id, correlationId);
  assertEquals(typeof body.details, "object");
});

Deno.test("errorBody has code, message, correlation_id, details", () => {
  const body = errorBody("INVALID_PIN", "Unable to join household", "cid-1", { reason: "mismatch" });
  assertEquals(body, {
    code: "INVALID_PIN",
    message: "Unable to join household",
    correlation_id: "cid-1",
    details: { reason: "mismatch" },
  });
});

Deno.test("failed writes return error JSON without session token or helper code", async () => {
  const correlationId = "cid-write";
  const res = writeFailedResponse(correlationId, "Unable to create household");
  assertEquals(res.status, 500);
  assertEquals(res.headers.get("X-Correlation-ID"), correlationId);
  const body = await res.json();
  assertEquals(body.code, "WRITE_FAILED");
  assertEquals(body.message, "Unable to create household");
  assertEquals(body.correlation_id, correlationId);
  assertEquals(typeof body.details, "object");
  assertEquals("session_token" in body, false);
  assertEquals("helper_code" in body, false);
});

Deno.test("household_id must be a UUID before PostgREST filters", () => {
  assertEquals(isUuid("550e8400-e29b-41d4-a716-446655440000"), true);
  assertEquals(isUuid("not-a-uuid"), false);
  assertEquals(isUuid("1)or(true"), false);
  assertEquals(isUuid("550e8400-e29b-41d4-a716-446655440000&select=*"), false);
  assertEquals(isUuid(undefined), false);
});

Deno.test("newHelperCode is 6 digits from crypto.getRandomValues", () => {
  const original = crypto.getRandomValues.bind(crypto);
  let called = false;
  crypto.getRandomValues = <T extends ArrayBufferView>(array: T): T => {
    called = true;
    return original(array);
  };
  try {
    const code = newHelperCode();
    assertEquals(helperCodeOk(code), true);
    assertEquals(called, true);
  } finally {
    crypto.getRandomValues = original;
  }
});
