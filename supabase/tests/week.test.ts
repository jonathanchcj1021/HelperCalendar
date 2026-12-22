import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { expandRepeatingTask, isMondayWeekStart, mondayOf, weekdayIndexMonday0 } from "../functions/_shared/week.ts";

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

Deno.test("isMondayWeekStart accepts Mondays only", () => {
  assertEquals(isMondayWeekStart("2026-12-21"), true);
  assertEquals(isMondayWeekStart("2026-12-22"), false);
});