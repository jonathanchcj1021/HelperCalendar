import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { jsonResponse, withHandler, writeFailedResponse } from "../functions/_shared/errors.ts";
import { helperMayMutate } from "../functions/_shared/plan.ts";
import { isUuid } from "../functions/_shared/session.ts";

function helperCan(action: string): boolean {
  return helperMayMutate(action);
}

Deno.test("helper cannot edit plan content", () => {
  assertEquals(helperCan("upsert_task"), false);
  assertEquals(helperCan("toggle_task"), true);
});

Deno.test("helper may only toggle tasks, toggle meals, and add notes", () => {
  assertEquals(helperCan("toggle_task"), true);
  assertEquals(helperCan("toggle_meal"), true);
  assertEquals(helperCan("add_note"), true);
  assertEquals(helperCan("upsert_task"), false);
  assertEquals(helperCan("delete_task"), false);
  assertEquals(helperCan("upsert_meal"), false);
  assertEquals(helperCan("delete_meal"), false);
  assertEquals(helperCan("unknown"), false);
});

Deno.test("helper cannot delete a meal", () => {
  assertEquals(helperMayMutate("delete_meal"), false);
  assertEquals(helperMayMutate("toggle_meal"), true);
});

Deno.test("ids must be UUIDs before PostgREST filters", () => {
  assertEquals(isUuid("550e8400-e29b-41d4-a716-446655440000"), true);
  assertEquals(isUuid("not-a-uuid"), false);
  assertEquals(isUuid("1)or(true"), false);
  assertEquals(isUuid("550e8400-e29b-41d4-a716-446655440000&select=*"), false);
  assertEquals(isUuid(undefined), false);
});

Deno.test("mutate-plan responses include X-Correlation-ID", async () => {
  const correlationId = "corr-mutate-1";
  const res = await withHandler(
    new Request("https://example.com", {
      method: "OPTIONS",
      headers: { "X-Correlation-ID": correlationId },
    }),
    async () => new Response("should-not-run"),
  );
  assertEquals(res.status, 200);
  assertEquals(res.headers.get("X-Correlation-ID"), correlationId);
  const json = jsonResponse({ ok: true }, 200, correlationId);
  assertEquals(json.headers.get("X-Correlation-ID"), correlationId);
  const failed = writeFailedResponse(correlationId, "Unable to save task");
  assertEquals(failed.headers.get("X-Correlation-ID"), correlationId);
  const body = await failed.json();
  assertEquals(body.code, "WRITE_FAILED");
  assertEquals(body.correlation_id, correlationId);
});
