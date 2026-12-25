import { isIsoDate } from "./week.ts";

export type CopyMealPair = {
  source: string;
  target: string;
};

export function isIsoDateList(value: unknown): value is string[] {
  if (!Array.isArray(value) || value.length === 0) return false;
  const seen = new Set<string>();
  for (const item of value) {
    if (!isIsoDate(item) || seen.has(item)) return false;
    seen.add(item);
  }
  return true;
}

export function pairCopyDates(sourceDates: string[], targetDates: string[]): CopyMealPair[] | null {
  if (!isIsoDateList(sourceDates) || !isIsoDateList(targetDates)) return null;
  const sources = [...sourceDates].sort();
  const targets = [...targetDates].sort();
  const sourceSet = new Set(sources);
  if (targets.some((date) => sourceSet.has(date))) return null;
  if (sources.length === 1) {
    return targets.map((target) => ({ source: sources[0], target }));
  }
  if (sources.length !== targets.length) return null;
  return sources.map((source, index) => ({ source, target: targets[index] }));
}
