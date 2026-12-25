import { isUuid } from "./session.ts";
import { dateInWeek, sundayOf } from "./week.ts";

export const WEEK_PLAN_CONFLICT = "household_id,week_start";
export const TASK_COMPLETION_CONFLICT = "task_id,completion_date";
export const HELPER_MUTATE_ACTIONS = new Set(["toggle_task", "toggle_meal", "add_note"]);

export function helperMayMutate(action: string | undefined): boolean {
  return HELPER_MUTATE_ACTIONS.has(action ?? "");
}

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

export function mealsWeekPath(weekPlanId: string, householdId: string, weekStart: string): string {
  const weekEnd = sundayOf(weekStart);
  return `meals?week_plan_id=eq.${weekPlanId}&household_id=eq.${householdId}&meal_date=gte.${weekStart}&meal_date=lte.${weekEnd}&select=*`;
}

export function mealsDayPath(weekPlanId: string, householdId: string, mealDate: string): string {
  return `meals?week_plan_id=eq.${weekPlanId}&household_id=eq.${householdId}&meal_date=eq.${mealDate}&select=id`;
}

export function mealsInWeek<T extends { meal_date?: string }>(meals: T[], weekStart: string): T[] {
  return meals.filter((meal) => typeof meal.meal_date === "string" && dateInWeek(meal.meal_date, weekStart));
}

export function getWeekBody<TTask, TMeal, TNote>(
  weekStart: string,
  weekPlanId: string,
  role: string,
  tasks: TTask[],
  meals: TMeal[],
  notes: TNote[],
  householdCode: string | null = null,
): {
  week_start: string;
  week_plan_id: string;
  role: string;
  household_code: string | null;
  tasks: TTask[];
  meals: TMeal[];
  notes: TNote[];
} {
  return {
    week_start: weekStart,
    week_plan_id: weekPlanId,
    role,
    household_code: householdCode,
    tasks,
    meals,
    notes,
  };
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

export function householdTaskPath(id: string, householdId: string): string {
  return `tasks?id=eq.${id}&household_id=eq.${householdId}&select=id,repeats_weekly,repeat_days,task_date`;
}

export function householdWeekPlanPath(id: string, householdId: string): string {
  return `week_plans?id=eq.${id}&household_id=eq.${householdId}&select=id,week_start`;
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

export function isMealUpdate(id: unknown): id is string {
  return isUuid(id);
}

export function isUuidList(value: unknown): value is string[] {
  if (!Array.isArray(value) || value.length === 0) return false;
  const seen = new Set<string>();
  for (const item of value) {
    if (!isUuid(item) || seen.has(item)) return false;
    seen.add(item);
  }
  return true;
}

export function nextSortOrder(values: Array<number | undefined | null>): number {
  let max = -1;
  for (const value of values) {
    if (typeof value === "number" && Number.isFinite(value) && value > max) {
      max = value;
    }
  }
  return max + 1;
}

export function sameIdSet(left: string[], right: string[]): boolean {
  if (left.length !== right.length) return false;
  const expected = new Set(left);
  if (expected.size !== left.length) return false;
  return right.every((id) => expected.has(id));
}

export function sortBySortOrder<T extends { id: string; sort_order?: number | null }>(rows: T[]): T[] {
  return [...rows].sort((lhs, rhs) => {
    const left = typeof lhs.sort_order === "number" ? lhs.sort_order : 0;
    const right = typeof rhs.sort_order === "number" ? rhs.sort_order : 0;
    if (left !== right) return left - right;
    return lhs.id.localeCompare(rhs.id);
  });
}

export function sortOrderPatchPath(table: "tasks" | "meals", id: string, householdId: string): string {
  return `${table}?id=eq.${id}&household_id=eq.${householdId}`;
}

export function mealPatchPath(id: string, householdId: string): string {
  return `meals?id=eq.${id}&household_id=eq.${householdId}`;
}

export async function readRows<T>(res: Response): Promise<T[] | null> {
  if (!res.ok) return null;
  const data = await res.json();
  if (!Array.isArray(data)) return null;
  return data as T[];
}
