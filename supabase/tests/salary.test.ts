import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  allowedReceiptType,
  canManageSalary,
  isAmountHkd,
  isPayMonth,
  isSalaryYear,
  monthsForYear,
  receiptLimitReached,
  salaryPaymentsYearPath,
  salaryReceiptPath,
} from "../functions/_shared/salary.ts";

const HOUSEHOLD = "550e8400-e29b-41d4-a716-446655440000";
const RECEIPT = "770e8400-e29b-41d4-a716-446655440000";

Deno.test("only employer can manage salary records", () => {
  assertEquals(canManageSalary("employer"), true);
  assertEquals(canManageSalary("helper"), false);
  assertEquals(canManageSalary(undefined), false);
});

Deno.test("pay month must be YYYY-MM", () => {
  assertEquals(isPayMonth("2026-12"), true);
  assertEquals(isPayMonth("2026-13"), false);
  assertEquals(isPayMonth("2026-00"), false);
  assertEquals(isPayMonth("2026-12-01"), false);
  assertEquals(isPayMonth("26-12"), false);
});

Deno.test("salary year must be a four-digit year", () => {
  assertEquals(isSalaryYear(2026), true);
  assertEquals(isSalaryYear("2026"), true);
  assertEquals(isSalaryYear(1999), false);
  assertEquals(isSalaryYear(2101), false);
  assertEquals(isSalaryYear("year"), false);
});

Deno.test("amount must be a positive HKD value with at most two decimals", () => {
  assertEquals(isAmountHkd("4990.00"), true);
  assertEquals(isAmountHkd(4990), true);
  assertEquals(isAmountHkd("0"), false);
  assertEquals(isAmountHkd("-1"), false);
  assertEquals(isAmountHkd("12.345"), false);
  assertEquals(isAmountHkd("abc"), false);
});

Deno.test("receipt uploads accept jpeg png and heic under the size and count limits", () => {
  assertEquals(allowedReceiptType("image/jpeg"), true);
  assertEquals(allowedReceiptType("image/png"), true);
  assertEquals(allowedReceiptType("image/heic"), true);
  assertEquals(allowedReceiptType("application/pdf"), false);
  assertEquals(receiptLimitReached(4), false);
  assertEquals(receiptLimitReached(5), true);
});

Deno.test("salary queries stay scoped to household and year", () => {
  assertEquals(monthsForYear(2026)[0], "2026-01");
  assertEquals(monthsForYear(2026)[11], "2026-12");
  assertEquals(
    salaryPaymentsYearPath(HOUSEHOLD, 2026),
    `salary_payments?household_id=eq.${HOUSEHOLD}&pay_month=gte.2026-01&pay_month=lte.2026-12&select=*`,
  );
  assertEquals(
    salaryReceiptPath(HOUSEHOLD, "2026-12", RECEIPT),
    `${HOUSEHOLD}/2026-12/${RECEIPT}`,
  );
});
