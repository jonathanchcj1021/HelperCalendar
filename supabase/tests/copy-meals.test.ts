import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { helperMayMutate } from "../functions/_shared/plan.ts";
import { isIsoDateList, pairCopyDates } from "../functions/_shared/copy.ts";

Deno.test("helper cannot copy meals", () => {
  assertEquals(helperMayMutate("copy_meals"), false);
});

Deno.test("copy date lists must be unique ISO dates", () => {
  assertEquals(isIsoDateList(["2026-12-21", "2026-12-22"]), true);
  assertEquals(isIsoDateList([]), false);
  assertEquals(isIsoDateList(["2026-12-21", "2026-12-21"]), false);
  assertEquals(isIsoDateList(["21-12-2026"]), false);
});

Deno.test("one source day copies onto every target day", () => {
  assertEquals(
    pairCopyDates(["2026-12-21"], ["2026-12-23", "2026-12-24", "2026-12-25"]),
    [
      { source: "2026-12-21", target: "2026-12-23" },
      { source: "2026-12-21", target: "2026-12-24" },
      { source: "2026-12-21", target: "2026-12-25" },
    ],
  );
});

Deno.test("equal source and target counts pair in given order", () => {
  assertEquals(
    pairCopyDates(["2026-12-21", "2026-12-22"], ["2026-12-24", "2026-12-25"]),
    [
      { source: "2026-12-21", target: "2026-12-24" },
      { source: "2026-12-22", target: "2026-12-25" },
    ],
  );
});

Deno.test("copy pairing rejects overlapping or mismatched dates", () => {
  assertEquals(pairCopyDates(["2026-12-21"], ["2026-12-21"]), null);
  assertEquals(pairCopyDates(["2026-12-21", "2026-12-22"], ["2026-12-24"]), null);
  assertEquals(pairCopyDates([], ["2026-12-24"]), null);
});
