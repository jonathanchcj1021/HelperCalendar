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