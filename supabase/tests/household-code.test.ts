import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  householdLookupPath,
  isHouseholdCode,
  newHouseholdCode,
  normalizeHouseholdLookup,
} from "../functions/_shared/household.ts";

Deno.test("household code is 8 characters from the unambiguous alphabet", () => {
  const original = crypto.getRandomValues.bind(crypto);
  let called = false;
  crypto.getRandomValues = <T extends ArrayBufferView>(array: T): T => {
    called = true;
    return original(array);
  };
  try {
    const code = newHouseholdCode();
    assertEquals(isHouseholdCode(code), true);
    assertEquals(code.length, 8);
    assertEquals(/[01OI]/.test(code), false);
    assertEquals(called, true);
  } finally {
    crypto.getRandomValues = original;
  }
});

Deno.test("household lookup accepts a short code or a legacy UUID", () => {
  assertEquals(isHouseholdCode("HC7K2M9P"), true);
  assertEquals(isHouseholdCode("hc7k2m9p"), true);
  assertEquals(isHouseholdCode("HC7K2M9"), false);
  assertEquals(isHouseholdCode("HC7K2M90"), false);
  assertEquals(isHouseholdCode("550e8400-e29b-41d4-a716-446655440000"), false);
  assertEquals(normalizeHouseholdLookup(" hc7k2m9p "), { kind: "code", value: "HC7K2M9P" });
  assertEquals(
    normalizeHouseholdLookup("550e8400-e29b-41d4-a716-446655440000"),
    { kind: "id", value: "550e8400-e29b-41d4-a716-446655440000" },
  );
  assertEquals(normalizeHouseholdLookup("not-a-code"), null);
  assertEquals(normalizeHouseholdLookup("1)or(true"), null);
});

Deno.test("household lookup paths stay parameterized and scoped", () => {
  assertEquals(
    householdLookupPath({ kind: "code", value: "HC7K2M9P" }),
    "households?household_code=eq.HC7K2M9P&select=*",
  );
  assertEquals(
    householdLookupPath({ kind: "id", value: "550e8400-e29b-41d4-a716-446655440000" }),
    "households?id=eq.550e8400-e29b-41d4-a716-446655440000&select=*",
  );
});
