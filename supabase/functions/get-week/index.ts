import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hashToken, isUuid } from "../_shared/session.ts";
import { expandRepeatingTask, mondayOf } from "../_shared/week.ts";

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

type TaskRow = {
  id: string;
  repeats_weekly: boolean;
  repeat_days: boolean[];
  task_date: string | null;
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

function asRows<T>(data: unknown): T[] {
  if (Array.isArray(data)) return data as T[];
  if (data && typeof data === "object") return [data as T];
  return [];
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
    const body = req.method === "POST" ? await req.json() : {};
    const weekStart = body.week_start ?? mondayOf(new Date());
    if (typeof weekStart !== "string" || !DATE_RE.test(weekStart)) {
      return jsonResponse(errorBody("INVALID_WEEK_START", "week_start must be YYYY-MM-DD", correlationId), 400, correlationId);
    }
    const upsertRes = await rest("week_plans", {
      method: "POST",
      headers: { Prefer: "resolution=merge-duplicates" },
      body: JSON.stringify({ household_id: session.household_id, week_start: weekStart }),
    });
    if (!upsertRes.ok) {
      logJson(correlationId, "error", "week_plan_upsert_failed", { status: upsertRes.status });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const plans = asRows<{ id: string }>(
      await (await rest(`week_plans?household_id=eq.${session.household_id}&week_start=eq.${weekStart}&select=*`)).json(),
    );
    const plan = plans[0];
    if (!plan || !isUuid(plan.id)) {
      logJson(correlationId, "error", "week_plan_missing", { household_id: session.household_id, week_start: weekStart });
      return writeFailedResponse(correlationId, "Unable to load week");
    }
    const tasks = asRows<TaskRow>(await (await rest(`tasks?household_id=eq.${session.household_id}&select=*`)).json());
    const completions = asRows<CompletionRow>(await (await rest(`task_completions?select=*`)).json());
    const meals = asRows<unknown>(await (await rest(`meals?week_plan_id=eq.${plan.id}&select=*`)).json());
    const notes = asRows<unknown>(
      await (await rest(`notes?household_id=eq.${session.household_id}&note_date=gte.${weekStart}&select=*`)).json(),
    );
    const expanded: Array<TaskRow & { date: string; completed: boolean }> = [];
    for (const task of tasks) {
      const dates = task.repeats_weekly ? expandRepeatingTask(task.repeat_days, weekStart) : [task.task_date];
      for (const date of dates) {
        if (!date) continue;
        const done = completions.some((row) => row.task_id === task.id && row.completion_date === date && row.completed);
        expanded.push({ ...task, date, completed: done });
      }
    }
    return jsonResponse({ week_start: weekStart, role: session.role, tasks: expanded, meals, notes }, 200, correlationId);
  })
);
