export const JOIN_ATTEMPT_LIMIT = 8;
export const JOIN_ATTEMPT_WINDOW_MS = 15 * 60 * 1000;

export function joinAttemptsExceeded(recentCount: number): boolean {
  return recentCount >= JOIN_ATTEMPT_LIMIT;
}

export function joinAttemptWindowStartIso(nowMs: number = Date.now()): string {
  return new Date(nowMs - JOIN_ATTEMPT_WINDOW_MS).toISOString();
}

export function joinAttemptsCountPath(householdId: string, windowStartIso: string): string {
  return `join_attempts?household_id=eq.${householdId}&created_at=gte.${encodeURIComponent(windowStartIso)}&select=created_at`;
}
