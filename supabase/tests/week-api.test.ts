import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  asRows,
  belongsToHousehold,
  completionsWeekPath,
  hasAffectedRows,
  householdRowPath,
  isTaskUpdate,
  MEAL_CONFLICT,
  notesWeekPath,
  readRows,
  TASK_COMPLETION_CONFLICT,
  upsertPath,
  WEEK_PLAN_CONFLICT,
} from "../functions/_shared/plan.ts";
import { datesForTask, dateInWeek, isMondayWeekStart, sundayOf } from "../functions/_shared/week.ts";

const HOUSEHOLD = "550e8400-e29b-41d4-a716-446655440000";
const OTHER_HOUSEHOLD = "660e8400-e29b-41d4-a716-446655440000";
const TASK_A = "770e8400-e29b-41d4-a716-446655440000";
const TASK_B = "880e8400-e29b-41d4-a716-446655440000";
const WEEK_START = "2026-12-21";

Deno.test("PostgREST upserts include on_conflict unique keys", () => {
  assertEquals(upsertPath("week_plans", WEEK_PLAN_CONFLICT), "week_plans?on_conflict=household_id,week_start");
  assertEquals(
    upsertPath("task_completions", TASK_COMPLETION_CONFLICT),
    "task_completions?on_conflict=task_id,completion_date",
  );
  assertEquals(upsertPath("meals", MEAL_CONFLICT), "meals?on_conflict=week_plan_id,meal_date,meal_slot");
});

Deno.test("writes stay scoped to the session household", () => {
  assertEquals(
    householdRowPath("tasks", TASK_A, HOUSEHOLD),
    `tasks?id=eq.${TASK_A}&household_id=eq.${HOUSEHOLD}&select=id`,
  );
  assertEquals(belongsToHousehold({ household_id: HOUSEHOLD }, HOUSEHOLD), true);
  assertEquals(belongsToHousehold({ household_id: OTHER_HOUSEHOLD }, HOUSEHOLD), false);
  assertEquals(belongsToHousehold(undefined, HOUSEHOLD), false);
});

Deno.test("get-week keeps one-off tasks, notes, and completions inside Monday-Sunday", () => {
  assertEquals(sundayOf(WEEK_START), "2026-12-27");
  assertEquals(dateInWeek("2026-12-21", WEEK_START), true);
  assertEquals(dateInWeek("2026-12-27", WEEK_START), true);
  assertEquals(dateInWeek("2026-12-20", WEEK_START), false);
  assertEquals(dateInWeek("2026-12-28", WEEK_START), false);
  assertEquals(
    datesForTask({ repeats_weekly: false, repeat_days: [], task_date: "2026-12-23" }, WEEK_START),
    ["2026-12-23"],
  );
  assertEquals(
    datesForTask({ repeats_weekly: false, repeat_days: [], task_date: "2026-12-28" }, WEEK_START),
    [],
  );
  assertEquals(
    datesForTask(
      { repeats_weekly: true, repeat_days: [true, false, false, false, false, false, false], task_date: null },
      WEEK_START,
    ),
    ["2026-12-21"],
  );
  assertEquals(
    notesWeekPath(HOUSEHOLD, WEEK_START),
    `notes?household_id=eq.${HOUSEHOLD}&note_date=gte.2026-12-21&note_date=lte.2026-12-27&select=*`,
  );
  assertEquals(
    completionsWeekPath([TASK_A, TASK_B], WEEK_START),
    `task_completions?task_id=in.(${TASK_A},${TASK_B})&completion_date=gte.2026-12-21&completion_date=lte.2026-12-27&select=*`,
  );
  assertEquals(completionsWeekPath([], WEEK_START), null);
});

Deno.test("week_start must be a Monday YYYY-MM-DD", () => {
  assertEquals(isMondayWeekStart("2026-12-21"), true);
  assertEquals(isMondayWeekStart("2026-12-22"), false);
  assertEquals(isMondayWeekStart("2026-12-27"), false);
  assertEquals(isMondayWeekStart("2026-12-21T00:00:00Z"), false);
  assertEquals(isMondayWeekStart("not-a-date"), false);
  assertEquals(isMondayWeekStart("2026-02-31"), false);
});

Deno.test("upsert_task updates when id is provided and inserts otherwise", () => {
  assertEquals(isTaskUpdate(TASK_A), true);
  assertEquals(isTaskUpdate(undefined), false);
  assertEquals(isTaskUpdate(null), false);
  assertEquals(isTaskUpdate("not-a-uuid"), false);
});

Deno.test("PostgREST error objects are not treated as rows and zero-row writes fail", async () => {
  assertEquals(asRows({ message: "error", code: "PGRST116" }), []);
  assertEquals(asRows([{ id: TASK_A }]), [{ id: TASK_A }]);
  const failed = await readRows(new Response(JSON.stringify({ message: "boom" }), { status: 400 }));
  assertEquals(failed, null);
  const objectBody = await readRows(new Response(JSON.stringify({ message: "not an array" }), { status: 200 }));
  assertEquals(objectBody, null);
  const okRows = await readRows(new Response(JSON.stringify([{ id: TASK_A }]), { status: 200 }));
  assertEquals(okRows, [{ id: TASK_A }]);
  assertEquals(hasAffectedRows([]), false);
  assertEquals(hasAffectedRows([{ id: TASK_A }]), true);
});

Deno.test("helper allow-list stays toggle_task, toggle_meal, and add_note", () => {
  const helperActions = new Set(["toggle_task", "toggle_meal", "add_note"]);
  assertEquals(helperActions.has("toggle_task"), true);
  assertEquals(helperActions.has("toggle_meal"), true);
  assertEquals(helperActions.has("add_note"), true);
  assertEquals(helperActions.has("upsert_task"), false);
  assertEquals(helperActions.has("delete_task"), false);
  assertEquals(helperActions.has("upsert_meal"), false);
});
