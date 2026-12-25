import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { helperMayMutate, isUuidList, mealsDayPath, nextSortOrder, sameIdSet, sortBySortOrder } from "../functions/_shared/plan.ts";

const TASK_A = "770e8400-e29b-41d4-a716-446655440000";
const TASK_B = "880e8400-e29b-41d4-a716-446655440000";

Deno.test("reorder ids must be a non-empty list of unique UUIDs", () => {
  assertEquals(isUuidList([TASK_A, TASK_B]), true);
  assertEquals(isUuidList([]), false);
  assertEquals(isUuidList([TASK_A, TASK_A]), false);
  assertEquals(isUuidList([TASK_A, "not-a-uuid"]), false);
  assertEquals(isUuidList("770e8400-e29b-41d4-a716-446655440000"), false);
  assertEquals(isUuidList([TASK_A, "1)or(true"]), false);
});

Deno.test("next sort order appends after the current maximum", () => {
  assertEquals(nextSortOrder([]), 0);
  assertEquals(nextSortOrder([0, 2, 1]), 3);
  assertEquals(nextSortOrder([undefined, 4]), 5);
});

Deno.test("helper cannot reorder tasks or meals", () => {
  assertEquals(helperMayMutate("reorder_tasks"), false);
  assertEquals(helperMayMutate("reorder_meals"), false);
  assertEquals(helperMayMutate("toggle_task"), true);
});

Deno.test("reorder ids must match the current day set", () => {
  assertEquals(sameIdSet([TASK_A, TASK_B], [TASK_B, TASK_A]), true);
  assertEquals(sameIdSet([TASK_A], [TASK_A, TASK_B]), false);
  assertEquals(sameIdSet([TASK_A, TASK_B], [TASK_A]), false);
});

Deno.test("meal reorder lookup stays scoped to week plan and date", () => {
  assertEquals(
    mealsDayPath("660e8400-e29b-41d4-a716-446655440000", "550e8400-e29b-41d4-a716-446655440000", "2026-12-25"),
    "meals?week_plan_id=eq.660e8400-e29b-41d4-a716-446655440000&household_id=eq.550e8400-e29b-41d4-a716-446655440000&meal_date=eq.2026-12-25&select=id",
  );
});

Deno.test("week rows sort by sort_order then id", () => {
  assertEquals(
    sortBySortOrder([
      { id: TASK_B, sort_order: 1 },
      { id: TASK_A, sort_order: 0 },
    ]).map((row) => row.id),
    [TASK_A, TASK_B],
  );
});
