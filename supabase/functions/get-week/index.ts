import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import {
  asRows,
  completionsWeekPath,
  getWeekBody,
  mealsInWeek,
  mealsWeekPath,
  notesWeekPath,
  readRows,
  sortBySortOrder,
  upsertPath,
  WEEK_PLAN_CONFLICT,
} from "../_shared/plan.ts";
import { hashToken, isUuid } from "../_shared/session.ts";
import { datesForTask, isMondayWeekStart, mondayOf } from "../_shared/week.ts";

type TaskRow = {
  id: string;
  repeats_weekly: boolean;
  repeat_days: boolean[];
  task_date: string | null;
  sort_order?: number | null;
};

type CompletionRow = {
  task_id: string;
  completion_date: string;
  completed: boolean;
};

async function rest(path: string, init: RequestInit = {}) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${url}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", ...(init.headers ?? {}) },
  });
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
    let body: { week_start?: unknown } = {};
    if (req.method === "POST") {
      try {
        const parsed = await req.json();
        if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
          body = parsed as { week_start?: unknown };
        } else {
          return jsonResponse(errorBody("INVALID_REQUEST", "Request body must be a JSON object", correlationId), 400, correlationId);
        }
      } catch {
        return jsonResponse(errorBody("INVALID_REQUEST", "Request body must be JSON", correlationId), 400, correlationId);
      }
    }
    let weekStart = mondayOf(new Date());
    if (body.week_start != null) {
      if (!isMondayWeekStart(body.week_start)) {
        return jsonResponse(
          errorBody("INVALID_WEEK_START", "week_start must be a Monday in YYYY-MM-DD", correlationId),
          400,
          correlationId,
        );
      }
      weekStart = body.week_start;
    }
    const upsertRes = await rest(upsertPath("week_plans", WEEK_PLAN_CONFLICT), {
      method: "POST",
      headers: { Prefer: "resolution=merge-duplicates" },
      body: JSON.stringify({ household_id: session.household_id, week_start: weekStart }),
    });
    if (!upsertRes.ok) {
      logJson(correlationId, "error", "week_plan_upsert_failed", { status: upsertRes.status });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const plansRes = await rest(
      `week_plans?household_id=eq.${session.household_id}&week_start=eq.${weekStart}&select=*`,
    );
    const plans = await readRows<{ id: string; household_id: string }>(plansRes);
    if (!plans) {
      logJson(correlationId, "error", "week_plan_read_failed", { status: plansRes.status });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const plan = plans[0];
    if (!plan || !isUuid(plan.id) || plan.household_id !== session.household_id) {
      logJson(correlationId, "error", "week_plan_missing", { household_id: session.household_id, week_start: weekStart });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const tasksRes = await rest(`tasks?household_id=eq.${session.household_id}&select=*`);
    const tasks = await readRows<TaskRow>(tasksRes);
    if (!tasks) {
      logJson(correlationId, "error", "tasks_read_failed", { status: tasksRes.status });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const householdTaskIds = tasks.map((task) => task.id).filter((id) => isUuid(id));
    const completionsPath = completionsWeekPath(householdTaskIds, weekStart);
    let completions: CompletionRow[] = [];
    if (completionsPath) {
      const completionsRes = await rest(completionsPath);
      const completionRows = await readRows<CompletionRow>(completionsRes);
      if (!completionRows) {
        logJson(correlationId, "error", "completions_read_failed", { status: completionsRes.status });
        return writeFailedResponse(correlationId, "Unable to load week");
      }
      completions = completionRows;
    }
    const mealsRes = await rest(mealsWeekPath(plan.id, session.household_id, weekStart));
    const mealRows = await readRows<{ meal_date?: string }>(mealsRes);
    if (!mealRows) {
      logJson(correlationId, "error", "meals_read_failed", { status: mealsRes.status });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const meals = sortBySortOrder(
      mealsInWeek(mealRows, weekStart) as Array<{ id: string; meal_date?: string; sort_order?: number | null }>,
    );
    const notesRes = await rest(notesWeekPath(session.household_id, weekStart));
    const notes = await readRows<unknown>(notesRes);
    if (!notes) {
      logJson(correlationId, "error", "notes_read_failed", { status: notesRes.status });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const householdRes = await rest(`households?id=eq.${session.household_id}&select=household_code`);
    const householdRows = await readRows<{ household_code?: string }>(householdRes);
    if (!householdRows) {
      logJson(correlationId, "error", "household_code_read_failed", { household_id: session.household_id });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const householdCode = householdRows[0]?.household_code ?? null;
    const expanded: Array<TaskRow & { date: string; completed: boolean }> = [];
    for (const task of tasks) {
      for (const date of datesForTask(task, weekStart)) {
        const done = completions.some((row) => row.task_id === task.id && row.completion_date === date && row.completed);
        expanded.push({ ...task, date, completed: done });
      }
    }
    expanded.sort((lhs, rhs) => {
      if (lhs.date !== rhs.date) return lhs.date.localeCompare(rhs.date);
      const left = typeof lhs.sort_order === "number" ? lhs.sort_order : 0;
      const right = typeof rhs.sort_order === "number" ? rhs.sort_order : 0;
      if (left !== right) return left - right;
      return lhs.id.localeCompare(rhs.id);
    });
    return jsonResponse(getWeekBody(weekStart, plan.id, session.role, expanded, meals, notes, householdCode), 200, correlationId);
  })
);
