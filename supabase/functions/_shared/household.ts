const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export const HOUSEHOLD_CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
export const HOUSEHOLD_CODE_LENGTH = 8;

export type HouseholdLookup =
  | { kind: "id"; value: string }
  | { kind: "code"; value: string };

export function isHouseholdCode(value: unknown): boolean {
  if (typeof value !== "string") return false;
  const normalized = value.trim().toUpperCase();
  if (normalized.length !== HOUSEHOLD_CODE_LENGTH) return false;
  for (const char of normalized) {
    if (!HOUSEHOLD_CODE_ALPHABET.includes(char)) return false;
  }
  return true;
}

export function newHouseholdCode(): string {
  const buf = new Uint8Array(HOUSEHOLD_CODE_LENGTH);
  crypto.getRandomValues(buf);
  let code = "";
  for (const byte of buf) {
    code += HOUSEHOLD_CODE_ALPHABET[byte % HOUSEHOLD_CODE_ALPHABET.length];
  }
  return code;
}

export function normalizeHouseholdLookup(value: unknown): HouseholdLookup | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  if (UUID_RE.test(trimmed)) return { kind: "id", value: trimmed };
  const code = trimmed.toUpperCase();
  if (isHouseholdCode(code)) return { kind: "code", value: code };
  return null;
}

export function householdLookupPath(lookup: HouseholdLookup): string {
  if (lookup.kind === "id") {
    return `households?id=eq.${lookup.value}&select=*`;
  }
  return `households?household_code=eq.${lookup.value}&select=*`;
}
