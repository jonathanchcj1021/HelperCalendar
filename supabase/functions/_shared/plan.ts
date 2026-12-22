import { isUuid } from "./session.ts";
import { sundayOf } from "./week.ts";

export const WEEK_PLAN_CONFLICT = "household_id,week_start";
export const TASK_COMPLETION_CONFLICT = "task_id,completion_date";
export const MEAL_CONFLICT = "week_plan_id,meal_date,meal_slot";

export function asRows<T>(data: unknown): T[] {
  return Array.isArray(data) ? data as T[] : [];
}

export function upsertPath(table: string, onConflict: string): string {
  return `${table}?on_conflict=${onConflict}`;
}

export function notesWeekPath(householdId: string, weekStart: string): string {
  const weekEnd = sundayOf(weekStart);
  return `notes?household_id=eq.${householdId}&note_date=gte.${weekStart}&note_date=lte.${weekEnd}&select=*`;
}

export function completionsWeekPath(taskIds: string[], weekStart: string): string | null {
  const ids = taskIds.filter((id) => isUuid(id));
  if (ids.length === 0) return null;
  const weekEnd = sundayOf(weekStart);
  return `task_completions?task_id=in.(${ids.join(",")})&completion_date=gte.${weekStart}&completion_date=lte.${weekEnd}&select=*`;
}

export function householdRowPath(table: "tasks" | "meals" | "week_plans", id: string, householdId: string): string {
  return `${table}?id=eq.${id}&household_id=eq.${householdId}&select=id`;
}

export function belongsToHousehold(
  row: { household_id?: string } | undefined,
  householdId: string,
): boolean {
  return Boolean(row && row.household_id === householdId);
}

export function hasAffectedRows(rows: unknown[]): boolean {
  return rows.length > 0;
}

export function isTaskUpdate(id: unknown): id is string {
  return isUuid(id);
}

export async function readRows<T>(res: Response): Promise<T[] | null> {
  if (!res.ok) return null;
  const data = await res.json();
  if (!Array.isArray(data)) return null;
  return data as T[];
}
