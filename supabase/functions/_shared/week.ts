const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export function mondayOf(date: Date): string {
  const utc = new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));
  const day = utc.getUTCDay();
  const diff = day === 0 ? -6 : 1 - day;
  utc.setUTCDate(utc.getUTCDate() + diff);
  return utc.toISOString().slice(0, 10);
}

export function isIsoDate(value: unknown): value is string {
  if (typeof value !== "string" || !DATE_RE.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(parsed.getTime()) && parsed.toISOString().slice(0, 10) === value;
}

export function isMondayWeekStart(value: unknown): value is string {
  return isIsoDate(value) && mondayOf(new Date(`${value}T00:00:00Z`)) === value;
}

export function sundayOf(weekStart: string): string {
  const start = new Date(`${weekStart}T00:00:00Z`);
  start.setUTCDate(start.getUTCDate() + 6);
  return start.toISOString().slice(0, 10);
}

export function dateInWeek(date: string, weekStart: string): boolean {
  if (!isIsoDate(date) || !isMondayWeekStart(weekStart)) return false;
  const weekEnd = sundayOf(weekStart);
  return date >= weekStart && date <= weekEnd;
}

export function datesForTask(
  task: { repeats_weekly: boolean; repeat_days: boolean[]; task_date: string | null },
  weekStart: string,
): string[] {
  if (task.repeats_weekly) return expandRepeatingTask(task.repeat_days, weekStart);
  if (task.task_date && dateInWeek(task.task_date, weekStart)) return [task.task_date];
  return [];
}

export function weekdayIndexMonday0(date: Date): number {
  const day = date.getUTCDay();
  return day === 0 ? 6 : day - 1;
}

export function isMealSlot(value: unknown): value is "breakfast" | "lunch" | "dinner" {
  return value === "breakfast" || value === "lunch" || value === "dinner";
}

export function isRequiredText(value: unknown): value is string {
  return typeof value === "string" && value.trim().length > 0;
}

export function isBoolean(value: unknown): value is boolean {
  return typeof value === "boolean";
}

export function isRepeatDays(value: unknown): value is boolean[] {
  return Array.isArray(value) && value.length === 7 && value.every((day) => typeof day === "boolean");
}

export function taskOccursOn(
  task: { repeats_weekly: boolean; repeat_days: boolean[]; task_date: string | null },
  date: string,
): boolean {
  if (!isIsoDate(date)) return false;
  if (task.repeats_weekly) {
    if (!Array.isArray(task.repeat_days)) return false;
    return Boolean(task.repeat_days[weekdayIndexMonday0(new Date(`${date}T00:00:00Z`))]);
  }
  return task.task_date === date;
}

export function expandRepeatingTask(repeatDays: boolean[], weekStart: string): string[] {
  const start = new Date(`${weekStart}T00:00:00Z`);
  const dates: string[] = [];
  for (let i = 0; i < 7; i += 1) {
    if (!repeatDays[i]) continue;
    const current = new Date(start);
    current.setUTCDate(start.getUTCDate() + i);
    dates.push(current.toISOString().slice(0, 10));
  }
  return dates;
}