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
