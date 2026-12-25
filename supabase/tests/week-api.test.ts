import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  asRows,
  belongsToHousehold,
  completionsWeekPath,
  getWeekBody,
  hasAffectedRows,
  helperMayMutate,
  householdRowPath,
  householdTaskPath,
  householdWeekPlanPath,
  isMealUpdate,
  isTaskUpdate,
  mealPatchPath,
  mealsInWeek,
  mealsWeekPath,
  notesWeekPath,
  readRows,
  TASK_COMPLETION_CONFLICT,
  upsertPath,
  WEEK_PLAN_CONFLICT,
} from "../functions/_shared/plan.ts";
import {
  datesForTask,
  dateInWeek,
  isBoolean,
  isIsoDate,
  isMealSlot,
  isMondayWeekStart,
  isRepeatDays,
  isRequiredText,
  sundayOf,
  taskOccursOn,
} from "../functions/_shared/week.ts";
import { errorBody } from "../functions/_shared/errors.ts";

const HOUSEHOLD = "550e8400-e29b-41d4-a716-446655440000";
const OTHER_HOUSEHOLD = "660e8400-e29b-41d4-a716-446655440000";
const TASK_A = "770e8400-e29b-41d4-a716-446655440000";
const TASK_B = "880e8400-e29b-41d4-a716-446655440000";
const WEEK_START = "2026-12-21";
const WEEK_PLAN = "990e8400-e29b-41d4-a716-446655440000";

Deno.test("PostgREST upserts include on_conflict unique keys", () => {
  assertEquals(upsertPath("week_plans", WEEK_PLAN_CONFLICT), "week_plans?on_conflict=household_id,week_start");
  assertEquals(
    upsertPath("task_completions", TASK_COMPLETION_CONFLICT),
    "task_completions?on_conflict=task_id,completion_date",
  );
});

Deno.test("upsert_meal inserts a new dish unless an existing meal id is provided", () => {
  assertEquals(isMealUpdate(undefined), false);
  assertEquals(isMealUpdate(null), false);
  assertEquals(isMealUpdate("not-a-uuid"), false);
  assertEquals(isMealUpdate(TASK_A), true);
  assertEquals(
    mealPatchPath(TASK_A, HOUSEHOLD),
    `meals?id=eq.${TASK_A}&household_id=eq.${HOUSEHOLD}`,
  );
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
  assertEquals(helperMayMutate("toggle_task"), true);
  assertEquals(helperMayMutate("toggle_meal"), true);
  assertEquals(helperMayMutate("add_note"), true);
  assertEquals(helperMayMutate("upsert_task"), false);
  assertEquals(helperMayMutate("delete_task"), false);
  assertEquals(helperMayMutate("upsert_meal"), false);
  assertEquals(helperMayMutate("delete_meal"), false);
});

Deno.test("get-week returns week_plan_id for upsert_meal", () => {
  const body = getWeekBody(WEEK_START, WEEK_PLAN, "employer", [], [], [], "HC7K2M9P");
  assertEquals(body.week_plan_id, WEEK_PLAN);
  assertEquals(body.week_start, WEEK_START);
  assertEquals(body.role, "employer");
  assertEquals(body.household_code, "HC7K2M9P");
});

Deno.test("get-week keeps meals inside Monday-Sunday", () => {
  assertEquals(
    mealsWeekPath(WEEK_PLAN, HOUSEHOLD, WEEK_START),
    `meals?week_plan_id=eq.${WEEK_PLAN}&household_id=eq.${HOUSEHOLD}&meal_date=gte.2026-12-21&meal_date=lte.2026-12-27&select=*`,
  );
  assertEquals(
    mealsInWeek(
      [
        { meal_date: "2026-12-21", meal_slot: "breakfast" },
        { meal_date: "2026-12-27", meal_slot: "dinner" },
        { meal_date: "2026-12-20", meal_slot: "lunch" },
        { meal_date: "2026-12-28", meal_slot: "dinner" },
      ],
      WEEK_START,
    ),
    [
      { meal_date: "2026-12-21", meal_slot: "breakfast" },
      { meal_date: "2026-12-27", meal_slot: "dinner" },
    ],
  );
});

Deno.test("upsert_meal requires breakfast/lunch/dinner and a date inside the week plan", () => {
  assertEquals(isMealSlot("breakfast"), true);
  assertEquals(isMealSlot("lunch"), true);
  assertEquals(isMealSlot("dinner"), true);
  assertEquals(isMealSlot("brunch"), false);
  assertEquals(isMealSlot(""), false);
  assertEquals(isMealSlot(undefined), false);
  assertEquals(dateInWeek("2026-12-21", WEEK_START), true);
  assertEquals(dateInWeek("2026-12-27", WEEK_START), true);
  assertEquals(dateInWeek("2026-12-20", WEEK_START), false);
  assertEquals(dateInWeek("2026-12-28", WEEK_START), false);
  assertEquals(
    householdWeekPlanPath(WEEK_PLAN, HOUSEHOLD),
    `week_plans?id=eq.${WEEK_PLAN}&household_id=eq.${HOUSEHOLD}&select=id,week_start`,
  );
});

Deno.test("toggle_task requires a date the task actually occurs on", () => {
  const oneOff = { repeats_weekly: false, repeat_days: [false, false, false, false, false, false, false], task_date: "2026-12-23" };
  assertEquals(taskOccursOn(oneOff, "2026-12-23"), true);
  assertEquals(taskOccursOn(oneOff, "2026-12-24"), false);
  assertEquals(taskOccursOn(oneOff, "not-a-date"), false);
  const repeating = {
    repeats_weekly: true,
    repeat_days: [true, false, true, false, false, false, false],
    task_date: null,
  };
  assertEquals(taskOccursOn(repeating, "2026-12-21"), true);
  assertEquals(taskOccursOn(repeating, "2026-12-23"), true);
  assertEquals(taskOccursOn(repeating, "2026-12-22"), false);
  assertEquals(
    householdTaskPath(TASK_A, HOUSEHOLD),
    `tasks?id=eq.${TASK_A}&household_id=eq.${HOUSEHOLD}&select=id,repeats_weekly,repeat_days,task_date`,
  );
});

Deno.test("mutate-plan rejects missing text, dates, and non-boolean cooked", () => {
  assertEquals(isRequiredText("Wash dishes"), true);
  assertEquals(isRequiredText(""), false);
  assertEquals(isRequiredText("   "), false);
  assertEquals(isRequiredText(undefined), false);
  assertEquals(isIsoDate("2026-12-23"), true);
  assertEquals(isIsoDate("2026-12-23T00:00:00Z"), false);
  assertEquals(isIsoDate(undefined), false);
  assertEquals(isBoolean(true), true);
  assertEquals(isBoolean(false), true);
  assertEquals(isBoolean("true"), false);
  assertEquals(isBoolean(undefined), false);
  assertEquals(isRepeatDays([true, false, false, false, false, false, false]), true);
  assertEquals(isRepeatDays([true, false]), false);
  assertEquals(isRepeatDays(undefined), false);
  const invalid = errorBody("INVALID_REQUEST", "cooked must be a boolean", "corr-validate-1");
  assertEquals(invalid.code, "INVALID_REQUEST");
  assertEquals(invalid.message, "cooked must be a boolean");
  assertEquals(invalid.correlation_id, "corr-validate-1");
});
