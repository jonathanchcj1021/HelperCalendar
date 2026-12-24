export const SALARY_RECEIPT_BUCKET = "salary-receipts";
export const MAX_RECEIPT_COUNT = 5;
export const MAX_RECEIPT_BYTES = 5 * 1024 * 1024;
export const SALARY_PAYMENT_CONFLICT = "household_id,pay_month";

const PAY_MONTH_RE = /^(\d{4})-(0[1-9]|1[0-2])$/;
const AMOUNT_RE = /^\d+(\.\d{1,2})?$/;
const RECEIPT_TYPES = new Set(["image/jpeg", "image/png", "image/heic", "image/heif"]);

export function canManageSalary(role: string | undefined): boolean {
  return role === "employer";
}

export function isPayMonth(value: unknown): value is string {
  return typeof value === "string" && PAY_MONTH_RE.test(value);
}

export function isSalaryYear(value: unknown): boolean {
  const year = typeof value === "number" ? value : typeof value === "string" && /^\d{4}$/.test(value) ? Number(value) : NaN;
  return Number.isInteger(year) && year >= 2000 && year <= 2100;
}

export function normalizeYear(value: unknown): number | null {
  if (!isSalaryYear(value)) return null;
  return typeof value === "number" ? value : Number(value);
}

export function isAmountHkd(value: unknown): boolean {
  return normalizeAmountHkd(value) != null;
}

export function normalizeAmountHkd(value: unknown): string | null {
  const raw = typeof value === "number" ? String(value) : typeof value === "string" ? value.trim() : "";
  if (!AMOUNT_RE.test(raw)) return null;
  const amount = Number(raw);
  if (!Number.isFinite(amount) || amount <= 0) return null;
  return amount.toFixed(2);
}

export function allowedReceiptType(value: unknown): boolean {
  return typeof value === "string" && RECEIPT_TYPES.has(value.toLowerCase());
}

export function receiptLimitReached(count: number): boolean {
  return count >= MAX_RECEIPT_COUNT;
}

export function monthsForYear(year: number): string[] {
  return Array.from({ length: 12 }, (_, index) => `${year}-${String(index + 1).padStart(2, "0")}`);
}

export function salaryPaymentsYearPath(householdId: string, year: number): string {
  return `salary_payments?household_id=eq.${householdId}&pay_month=gte.${year}-01&pay_month=lte.${year}-12&select=*`;
}

export function salaryPaymentMonthPath(householdId: string, payMonth: string): string {
  return `salary_payments?household_id=eq.${householdId}&pay_month=eq.${payMonth}&select=*`;
}

export function salaryReceiptsPaymentPath(householdId: string, paymentIds: string[]): string | null {
  if (paymentIds.length === 0) return null;
  return `salary_receipts?household_id=eq.${householdId}&payment_id=in.(${paymentIds.join(",")})&select=*`;
}

export function salaryReceiptPath(householdId: string, payMonth: string, receiptId: string): string {
  return `${householdId}/${payMonth}/${receiptId}`;
}

export function salaryReceiptRowPath(id: string, householdId: string): string {
  return `salary_receipts?id=eq.${id}&household_id=eq.${householdId}&select=*`;
}
