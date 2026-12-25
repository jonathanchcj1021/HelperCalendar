import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import {
  asRows,
  hasAffectedRows,
  helperMayMutate,
  householdRowPath,
  householdTaskPath,
  householdWeekPlanPath,
  isMealUpdate,
  isTaskUpdate,
  isUuidList,
  mealPatchPath,
  mealsDayPath,
  nextSortOrder,
  readRows,
  sameIdSet,
  sortOrderPatchPath,
  TASK_COMPLETION_CONFLICT,
  upsertPath,
} from "../_shared/plan.ts";
import { isIsoDateList, pairCopyDates } from "../_shared/copy.ts";
import { hashToken, isUuid } from "../_shared/session.ts";
import { translatePair } from "../_shared/translate.ts";
import {
  dateInWeek,
  isBoolean,
  isIsoDate,
  mondayOf,
  isMealSlot,
  isRepeatDays,
  isRequiredText,
  taskOccursOn,
} from "../_shared/week.ts";

type MutatePayload = {
  action?: string;
  id?: string;
  original_text?: string;
  task_date?: string | null;
  repeats_weekly?: boolean;
  repeat_days?: boolean[];
  task_id?: string | null;
  date?: string;
  completed?: boolean;
  dish_original?: string;
  notes_original?: string;
  week_plan_id?: string;
  meal_date?: string;
  meal_slot?: string;
  meal_time?: string | null;
  meal_id?: string;
  cooked?: boolean;
  note_date?: string;
  task_ids?: unknown;
  meal_ids?: unknown;
  source_dates?: unknown;
  target_dates?: unknown;
  replace_existing?: unknown;
};

type TaskOccurrence = {
  id: string;
  repeats_weekly: boolean;
  repeat_days: boolean[];
  task_date: string | null;
};

type WeekPlanRow = {
  id: string;
  week_start: string;
};

async function rest(path: string, init: RequestInit = {}) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${url}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", Prefer: "return=representation", ...(init.headers ?? {}) },
  });
}

function invalidId(correlationId: string): Response {
  return jsonResponse(errorBody("INVALID_ID", "Invalid id", correlationId), 400, correlationId);
}

function invalidRequest(correlationId: string, message: string): Response {
  return jsonResponse(errorBody("INVALID_REQUEST", message, correlationId), 400, correlationId);
}

function notFound(correlationId: string): Response {
  return jsonResponse(errorBody("NOT_FOUND", "Not found", correlationId), 404, correlationId);
}

async function confirmHouseholdRow(
  table: "tasks" | "meals" | "week_plans",
  id: string,
  householdId: string,
): Promise<"ok" | "missing" | "error"> {
  const res = await rest(householdRowPath(table, id, householdId));
  const rows = await readRows<{ id: string }>(res);
  if (!rows) return "error";
  return rows.length > 0 ? "ok" : "missing";
}

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
    const sessionRes = await rest(`sessions?token_hash=eq.${await hashToken(token)}&select=*`);
    if (!sessionRes.ok) {
      return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
    }
    const [session] = asRows<{ household_id: string; role: string }>(await sessionRes.json());
    if (!session || !isUuid(session.household_id)) {
      return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
    }
    let payload: MutatePayload;
    try {
      const parsed = await req.json();
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return invalidRequest(correlationId, "Request body must be a JSON object");
      }
      payload = parsed as MutatePayload;
    } catch {
      return invalidRequest(correlationId, "Request body must be JSON");
    }
    if (session.role === "helper" && !helperMayMutate(payload.action)) {
      return jsonResponse(errorBody("FORBIDDEN", "Helper cannot edit the plan", correlationId), 403, correlationId);
    }
    if (payload.action === "upsert_task") {
      if (!isRequiredText(payload.original_text)) {
        return invalidRequest(correlationId, "original_text is required");
      }
      const repeatsWeekly = Boolean(payload.repeats_weekly);
      if (repeatsWeekly) {
        if (!isRepeatDays(payload.repeat_days) || !payload.repeat_days.some(Boolean)) {
          return invalidRequest(correlationId, "repeat_days must enable at least one weekday");
        }
      } else if (!isIsoDate(payload.task_date)) {
        return invalidRequest(correlationId, "task_date must be YYYY-MM-DD");
      }
      const translated = await translatePair(payload.original_text);
      const taskFields = {
        household_id: session.household_id,
        original_text: payload.original_text,
        text_zh_hant: translated.zhHant,
        text_en: translated.en,
        translation_failed: translated.failed,
        task_date: repeatsWeekly ? (payload.task_date ?? null) : payload.task_date,
        repeats_weekly: repeatsWeekly,
        repeat_days: repeatsWeekly ? payload.repeat_days : [false, false, false, false, false, false, false],
      };
      let savedRes: Response;
      if (payload.id != null) {
        if (!isTaskUpdate(payload.id)) return invalidId(correlationId);
        const owned = await confirmHouseholdRow("tasks", payload.id, session.household_id);
        if (owned === "error") {
          logJson(correlationId, "error", "upsert_task_lookup_failed", { household_id: session.household_id });
          return writeFailedResponse(correlationId, "Unable to save task");
        }
        if (owned === "missing") return notFound(correlationId);
        savedRes = await rest(`tasks?id=eq.${payload.id}&household_id=eq.${session.household_id}`, {
          method: "PATCH",
          body: JSON.stringify(taskFields),
        });
      } else {
        const existingRes = await rest(`tasks?household_id=eq.${session.household_id}&select=sort_order`);
        const existingRows = await readRows<{ sort_order?: number | null }>(existingRes);
        if (!existingRows) {
          logJson(correlationId, "error", "upsert_task_sort_lookup_failed", { household_id: session.household_id });
          return writeFailedResponse(correlationId, "Unable to save task");
        }
        savedRes = await rest("tasks", {
          method: "POST",
          body: JSON.stringify({
            ...taskFields,
            sort_order: nextSortOrder(existingRows.map((row) => row.sort_order)),
          }),
        });
      }
      if (!savedRes.ok) {
        logJson(correlationId, "error", "upsert_task_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to save task");
      }
      const savedRows = await readRows<unknown>(savedRes);
      if (!savedRows || !hasAffectedRows(savedRows)) {
        logJson(correlationId, "error", "upsert_task_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to save task");
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse(savedRows[0], 200, correlationId);
    }
    if (payload.action === "toggle_task") {
      if (!isUuid(payload.task_id)) return invalidId(correlationId);
      if (!isIsoDate(payload.date)) return invalidRequest(correlationId, "date must be YYYY-MM-DD");
      if (!isBoolean(payload.completed)) return invalidRequest(correlationId, "completed must be a boolean");
      const taskRes = await rest(householdTaskPath(payload.task_id, session.household_id));
      const taskRows = await readRows<TaskOccurrence>(taskRes);
      if (!taskRows) {
        logJson(correlationId, "error", "toggle_task_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to toggle task");
      }
      const task = taskRows[0];
      if (!task) return notFound(correlationId);
      if (!taskOccursOn(task, payload.date)) {
        return invalidRequest(correlationId, "date must be a day this task occurs");
      }
      const savedRes = await rest(upsertPath("task_completions", TASK_COMPLETION_CONFLICT), {
        method: "POST",
        headers: { Prefer: "resolution=merge-duplicates,return=representation" },
        body: JSON.stringify({ task_id: payload.task_id, completion_date: payload.date, completed: payload.completed }),
      });
      if (!savedRes.ok) {
        logJson(correlationId, "error", "toggle_task_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to toggle task");
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse({ ok: true }, 200, correlationId);
    }
    if (payload.action === "upsert_meal") {
      if (!isUuid(payload.week_plan_id)) return invalidId(correlationId);
      if (!isRequiredText(payload.dish_original)) {
        return invalidRequest(correlationId, "dish_original is required");
      }
      if (!isIsoDate(payload.meal_date)) return invalidRequest(correlationId, "meal_date must be YYYY-MM-DD");
      if (!isMealSlot(payload.meal_slot)) {
        return invalidRequest(correlationId, "meal_slot must be breakfast, lunch, or dinner");
      }
      const planRes = await rest(householdWeekPlanPath(payload.week_plan_id, session.household_id));
      const planRows = await readRows<WeekPlanRow>(planRes);
      if (!planRows) {
        logJson(correlationId, "error", "upsert_meal_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to save meal");
      }
      const plan = planRows[0];
      if (!plan) return notFound(correlationId);
      if (!dateInWeek(payload.meal_date, plan.week_start)) {
        return invalidRequest(correlationId, "meal_date must be inside the week plan Monday-Sunday window");
      }
      const dish = await translatePair(payload.dish_original);
      const notes = await translatePair(typeof payload.notes_original === "string" ? payload.notes_original : "");
      const mealFields = {
        household_id: session.household_id,
        week_plan_id: payload.week_plan_id,
        meal_date: payload.meal_date,
        meal_slot: payload.meal_slot,
        dish_original: payload.dish_original,
        dish_zh_hant: dish.zhHant,
        dish_en: dish.en,
        notes_original: typeof payload.notes_original === "string" ? payload.notes_original : "",
        notes_zh_hant: notes.zhHant,
        notes_en: notes.en,
        meal_time: payload.meal_time ?? null,
        translation_failed: dish.failed || notes.failed,
      };
      let savedRes: Response;
      if (payload.id != null) {
        if (!isMealUpdate(payload.id)) return invalidId(correlationId);
        const owned = await confirmHouseholdRow("meals", payload.id, session.household_id);
        if (owned === "error") {
          logJson(correlationId, "error", "upsert_meal_lookup_failed", { household_id: session.household_id });
          return writeFailedResponse(correlationId, "Unable to save meal");
        }
        if (owned === "missing") return notFound(correlationId);
        savedRes = await rest(mealPatchPath(payload.id, session.household_id), {
          method: "PATCH",
          body: JSON.stringify(mealFields),
        });
      } else {
        const existingRes = await rest(
          `meals?household_id=eq.${session.household_id}&week_plan_id=eq.${payload.week_plan_id}&meal_date=eq.${payload.meal_date}&select=sort_order`,
        );
        const existingRows = await readRows<{ sort_order?: number | null }>(existingRes);
        if (!existingRows) {
          logJson(correlationId, "error", "upsert_meal_sort_lookup_failed", { household_id: session.household_id });
          return writeFailedResponse(correlationId, "Unable to save meal");
        }
        savedRes = await rest("meals", {
          method: "POST",
          body: JSON.stringify({
            ...mealFields,
            sort_order: nextSortOrder(existingRows.map((row) => row.sort_order)),
          }),
        });
      }
      if (!savedRes.ok) {
        logJson(correlationId, "error", "upsert_meal_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to save meal");
      }
      const savedRows = await readRows<unknown>(savedRes);
      if (!savedRows || !hasAffectedRows(savedRows)) {
        logJson(correlationId, "error", "upsert_meal_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to save meal");
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse(savedRows[0], 200, correlationId);
    }
    if (payload.action === "toggle_meal") {
      if (!isUuid(payload.meal_id)) return invalidId(correlationId);
      if (!isBoolean(payload.cooked)) return invalidRequest(correlationId, "cooked must be a boolean");
      const owned = await confirmHouseholdRow("meals", payload.meal_id, session.household_id);
      if (owned === "error") {
        logJson(correlationId, "error", "toggle_meal_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to toggle meal");
      }
      if (owned === "missing") return notFound(correlationId);
      const savedRes = await rest(`meals?id=eq.${payload.meal_id}&household_id=eq.${session.household_id}`, {
        method: "PATCH",
        body: JSON.stringify({ cooked: payload.cooked }),
      });
      if (!savedRes.ok) {
        logJson(correlationId, "error", "toggle_meal_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to toggle meal");
      }
      const savedRows = await readRows<unknown>(savedRes);
      if (!savedRows || !hasAffectedRows(savedRows)) {
        logJson(correlationId, "error", "toggle_meal_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to toggle meal");
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse(savedRows[0], 200, correlationId);
    }
    if (payload.action === "add_note") {
      if (!isRequiredText(payload.original_text)) {
        return invalidRequest(correlationId, "original_text is required");
      }
      if (!isIsoDate(payload.note_date)) return invalidRequest(correlationId, "note_date must be YYYY-MM-DD");
      if (payload.task_id != null && !isUuid(payload.task_id)) return invalidId(correlationId);
      if (payload.meal_id != null && !isUuid(payload.meal_id)) return invalidId(correlationId);
      if (payload.task_id) {
        const owned = await confirmHouseholdRow("tasks", payload.task_id, session.household_id);
        if (owned === "error") {
          logJson(correlationId, "error", "add_note_lookup_failed", { household_id: session.household_id });
          return writeFailedResponse(correlationId, "Unable to save note");
        }
        if (owned === "missing") return notFound(correlationId);
      }
      if (payload.meal_id) {
        const owned = await confirmHouseholdRow("meals", payload.meal_id, session.household_id);
        if (owned === "error") {
          logJson(correlationId, "error", "add_note_lookup_failed", { household_id: session.household_id });
          return writeFailedResponse(correlationId, "Unable to save note");
        }
        if (owned === "missing") return notFound(correlationId);
      }
      const translated = await translatePair(payload.original_text);
      const savedRes = await rest("notes", {
        method: "POST",
        body: JSON.stringify({
          household_id: session.household_id,
          note_date: payload.note_date,
          task_id: payload.task_id ?? null,
          meal_id: payload.meal_id ?? null,
          original_text: payload.original_text,
          text_zh_hant: translated.zhHant,
          text_en: translated.en,
          translation_failed: translated.failed,
        }),
      });
      if (!savedRes.ok) {
        logJson(correlationId, "error", "add_note_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to save note");
      }
      const savedRows = await readRows<unknown>(savedRes);
      if (!savedRows || !hasAffectedRows(savedRows)) {
        logJson(correlationId, "error", "add_note_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to save note");
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse(savedRows[0], 200, correlationId);
    }
    if (payload.action === "delete_task") {
      if (!isUuid(payload.task_id)) return invalidId(correlationId);
      const owned = await confirmHouseholdRow("tasks", payload.task_id, session.household_id);
      if (owned === "error") {
        logJson(correlationId, "error", "delete_task_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to delete task");
      }
      if (owned === "missing") return notFound(correlationId);
      const deletedRes = await rest(`tasks?id=eq.${payload.task_id}&household_id=eq.${session.household_id}`, {
        method: "DELETE",
      });
      if (!deletedRes.ok) {
        logJson(correlationId, "error", "delete_task_failed", { status: deletedRes.status });
        return writeFailedResponse(correlationId, "Unable to delete task");
      }
      const deletedRows = await readRows<unknown>(deletedRes);
      if (!deletedRows || !hasAffectedRows(deletedRows)) {
        logJson(correlationId, "error", "delete_task_failed", { status: deletedRes.status });
        return writeFailedResponse(correlationId, "Unable to delete task");
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse({ ok: true }, 200, correlationId);
    }
    if (payload.action === "reorder_tasks") {
      if (!isIsoDate(payload.date)) return invalidRequest(correlationId, "date must be YYYY-MM-DD");
      if (!isUuidList(payload.task_ids)) return invalidRequest(correlationId, "task_ids must be a unique UUID list");
      const tasksRes = await rest(
        `tasks?household_id=eq.${session.household_id}&select=id,repeats_weekly,repeat_days,task_date`,
      );
      const taskRows = await readRows<TaskOccurrence>(tasksRes);
      if (!taskRows) {
        logJson(correlationId, "error", "reorder_tasks_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to reorder tasks");
      }
      const dayIds = taskRows.filter((task) => taskOccursOn(task, payload.date as string)).map((task) => task.id);
      if (!sameIdSet(dayIds, payload.task_ids)) {
        return invalidRequest(correlationId, "task_ids must match the tasks for that date");
      }
      for (const [index, taskId] of payload.task_ids.entries()) {
        const savedRes = await rest(sortOrderPatchPath("tasks", taskId, session.household_id), {
          method: "PATCH",
          body: JSON.stringify({ sort_order: index }),
        });
        const savedRows = await readRows<unknown>(savedRes);
        if (!savedRes.ok || !savedRows || !hasAffectedRows(savedRows)) {
          logJson(correlationId, "error", "reorder_tasks_failed", { status: savedRes.status, task_id: taskId });
          return writeFailedResponse(correlationId, "Unable to reorder tasks");
        }
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse({ ok: true }, 200, correlationId);
    }
    if (payload.action === "reorder_meals") {
      if (!isIsoDate(payload.date)) return invalidRequest(correlationId, "date must be YYYY-MM-DD");
      if (!isUuidList(payload.meal_ids)) return invalidRequest(correlationId, "meal_ids must be a unique UUID list");
      const weekStart = mondayOf(new Date(`${payload.date}T00:00:00Z`));
      const plansRes = await rest(
        `week_plans?household_id=eq.${session.household_id}&week_start=eq.${weekStart}&select=id`,
      );
      const plans = await readRows<{ id: string }>(plansRes);
      const plan = plans?.[0];
      if (!plans || !plan || !isUuid(plan.id)) {
        logJson(correlationId, "error", "reorder_meals_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to reorder meals");
      }
      const mealsRes = await rest(mealsDayPath(plan.id, session.household_id, payload.date));
      const mealRows = await readRows<{ id: string }>(mealsRes);
      if (!mealRows) {
        logJson(correlationId, "error", "reorder_meals_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to reorder meals");
      }
      if (!sameIdSet(mealRows.map((meal) => meal.id), payload.meal_ids)) {
        return invalidRequest(correlationId, "meal_ids must match the meals for that date");
      }
      for (const [index, mealId] of payload.meal_ids.entries()) {
        const savedRes = await rest(sortOrderPatchPath("meals", mealId, session.household_id), {
          method: "PATCH",
          body: JSON.stringify({ sort_order: index }),
        });
        const savedRows = await readRows<unknown>(savedRes);
        if (!savedRes.ok || !savedRows || !hasAffectedRows(savedRows)) {
          logJson(correlationId, "error", "reorder_meals_failed", { status: savedRes.status, meal_id: mealId });
          return writeFailedResponse(correlationId, "Unable to reorder meals");
        }
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse({ ok: true }, 200, correlationId);
    }
    if (payload.action === "delete_meal") {
      if (!isUuid(payload.meal_id)) return invalidId(correlationId);
      const owned = await confirmHouseholdRow("meals", payload.meal_id, session.household_id);
      if (owned === "error") {
        logJson(correlationId, "error", "delete_meal_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to delete meal");
      }
      if (owned === "missing") return notFound(correlationId);
      const deletedRes = await rest(`meals?id=eq.${payload.meal_id}&household_id=eq.${session.household_id}`, {
        method: "DELETE",
      });
      if (!deletedRes.ok) {
        logJson(correlationId, "error", "delete_meal_failed", { status: deletedRes.status });
        return writeFailedResponse(correlationId, "Unable to delete meal");
      }
      const deletedRows = await readRows<unknown>(deletedRes);
      if (!deletedRows || !hasAffectedRows(deletedRows)) {
        logJson(correlationId, "error", "delete_meal_failed", { status: deletedRes.status });
        return writeFailedResponse(correlationId, "Unable to delete meal");
      }
      logJson(correlationId, "info", "plan_mutated", { household_id: session.household_id, action: payload.action });
      return jsonResponse({ ok: true }, 200, correlationId);
    }
    if (payload.action === "copy_meals") {
      if (!isUuid(payload.week_plan_id)) return invalidId(correlationId);
      if (!isIsoDateList(payload.source_dates) || !isIsoDateList(payload.target_dates)) {
        return invalidRequest(correlationId, "source_dates and target_dates must be unique YYYY-MM-DD lists");
      }
      if (typeof payload.replace_existing !== "boolean") {
        return invalidRequest(correlationId, "replace_existing must be a boolean");
      }
      const pairs = pairCopyDates(payload.source_dates, payload.target_dates);
      if (!pairs) {
        return invalidRequest(correlationId, "source_dates and target_dates cannot be paired");
      }
      const planRes = await rest(householdWeekPlanPath(payload.week_plan_id, session.household_id));
      const planRows = await readRows<WeekPlanRow>(planRes);
      if (!planRows) {
        logJson(correlationId, "error", "copy_meals_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to copy meals");
      }
      const plan = planRows[0];
      if (!plan) return notFound(correlationId);
      const dates = [...payload.source_dates, ...payload.target_dates];
      if (dates.some((date) => !dateInWeek(date, plan.week_start))) {
        return invalidRequest(correlationId, "copy dates must be inside the week plan Monday-Sunday window");
      }
      const rpcRes = await rest("rpc/copy_week_meals", {
        method: "POST",
        body: JSON.stringify({
          p_household_id: session.household_id,
          p_week_plan_id: payload.week_plan_id,
          p_pairs: pairs,
          p_replace_existing: payload.replace_existing,
        }),
      });
      if (!rpcRes.ok) {
        const detail = await rpcRes.text();
        if (detail.includes("SOURCE_EMPTY") || detail.includes("TARGET_HAS_MEALS") || detail.includes("INVALID_PAIRS") || detail.includes("DATE_OUTSIDE_WEEK")) {
          return invalidRequest(correlationId, "Unable to copy meals with the selected dates");
        }
        logJson(correlationId, "error", "copy_meals_failed", { status: rpcRes.status, household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to copy meals");
      }
      const copiedCount = await rpcRes.json();
      if (typeof copiedCount !== "number") {
        logJson(correlationId, "error", "copy_meals_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to copy meals");
      }
      logJson(correlationId, "info", "plan_mutated", {
        household_id: session.household_id,
        action: payload.action,
        copied_count: copiedCount,
      });
      return jsonResponse({ ok: true, copied_count: copiedCount }, 200, correlationId);
    }
    return jsonResponse(errorBody("UNKNOWN_ACTION", "Unknown action", correlationId), 400, correlationId);
  })
);
