import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import {
  asRows,
  hasAffectedRows,
  householdRowPath,
  isTaskUpdate,
  MEAL_CONFLICT,
  readRows,
  TASK_COMPLETION_CONFLICT,
  upsertPath,
} from "../_shared/plan.ts";
import { hashToken, isUuid } from "../_shared/session.ts";
import { translatePair } from "../_shared/translate.ts";

const helperActions = new Set(["toggle_task", "toggle_meal", "add_note"]);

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
    const payload = await req.json() as MutatePayload;
    if (session.role === "helper" && !helperActions.has(payload.action ?? "")) {
      return jsonResponse(errorBody("FORBIDDEN", "Helper cannot edit the plan", correlationId), 403, correlationId);
    }
    if (payload.action === "upsert_task") {
      const translated = await translatePair(String(payload.original_text ?? ""));
      const taskFields = {
        household_id: session.household_id,
        original_text: payload.original_text,
        text_zh_hant: translated.zhHant,
        text_en: translated.en,
        translation_failed: translated.failed,
        task_date: payload.task_date ?? null,
        repeats_weekly: Boolean(payload.repeats_weekly),
        repeat_days: payload.repeat_days ?? [false, false, false, false, false, false, false],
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
        savedRes = await rest("tasks", {
          method: "POST",
          body: JSON.stringify(taskFields),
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
      const owned = await confirmHouseholdRow("tasks", payload.task_id, session.household_id);
      if (owned === "error") {
        logJson(correlationId, "error", "toggle_task_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to toggle task");
      }
      if (owned === "missing") return notFound(correlationId);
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
      const owned = await confirmHouseholdRow("week_plans", payload.week_plan_id, session.household_id);
      if (owned === "error") {
        logJson(correlationId, "error", "upsert_meal_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to save meal");
      }
      if (owned === "missing") return notFound(correlationId);
      const dish = await translatePair(String(payload.dish_original ?? ""));
      const notes = await translatePair(payload.notes_original ?? "");
      const savedRes = await rest(upsertPath("meals", MEAL_CONFLICT), {
        method: "POST",
        headers: { Prefer: "resolution=merge-duplicates,return=representation" },
        body: JSON.stringify({
          household_id: session.household_id,
          week_plan_id: payload.week_plan_id,
          meal_date: payload.meal_date,
          meal_slot: payload.meal_slot,
          dish_original: payload.dish_original,
          dish_zh_hant: dish.zhHant,
          dish_en: dish.en,
          notes_original: payload.notes_original ?? "",
          notes_zh_hant: notes.zhHant,
          notes_en: notes.en,
          meal_time: payload.meal_time ?? null,
          translation_failed: dish.failed || notes.failed,
        }),
      });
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
      const translated = await translatePair(String(payload.original_text ?? ""));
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
    return jsonResponse(errorBody("UNKNOWN_ACTION", "Unknown action", correlationId), 400, correlationId);
  })
);
