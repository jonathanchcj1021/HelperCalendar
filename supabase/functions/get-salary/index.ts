import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { readRows } from "../_shared/plan.ts";
import {
  canManageSalary,
  normalizeYear,
  SALARY_RECEIPT_BUCKET,
  salaryPaymentsYearPath,
  salaryReceiptsPaymentPath,
} from "../_shared/salary.ts";
import { loadHouseholdSession, serviceRest } from "../_shared/session-auth.ts";

type PaymentRow = {
  id: string;
  pay_month: string;
  amount_hkd: number | string;
  paid_on: string;
  note: string;
};

type ReceiptRow = {
  id: string;
  payment_id: string;
  storage_path: string;
  content_type: string;
};

async function signReceiptUrl(url: string, key: string, path: string): Promise<string | null> {
  const res = await fetch(`${url}/storage/v1/object/sign/${SALARY_RECEIPT_BUCKET}/${path}`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ expiresIn: 3600 }),
  });
  if (!res.ok) return null;
  const body = await res.json() as { signedURL?: string };
  if (!body.signedURL) return null;
  return body.signedURL.startsWith("http") ? body.signedURL : `${url}/storage/v1${body.signedURL}`;
}

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const { url, key, rest } = serviceRest();
    const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
    const session = await loadHouseholdSession(rest, token);
    if (!session) {
      return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
    }
    if (!canManageSalary(session.role)) {
      return jsonResponse(errorBody("FORBIDDEN", "Helper cannot view salary records", correlationId), 403, correlationId);
    }
    let yearValue: unknown = new Date().getUTCFullYear();
    if (req.method === "POST") {
      try {
        const parsed = await req.json();
        if (parsed && typeof parsed === "object" && !Array.isArray(parsed) && "year" in parsed) {
          yearValue = (parsed as { year?: unknown }).year ?? yearValue;
        }
      } catch {
        return jsonResponse(errorBody("INVALID_REQUEST", "Request body must be JSON", correlationId), 400, correlationId);
      }
    }
    const year = normalizeYear(yearValue);
    if (year == null) {
      return jsonResponse(errorBody("INVALID_REQUEST", "year must be a four-digit year", correlationId), 400, correlationId);
    }
    const paymentsRes = await rest(salaryPaymentsYearPath(session.household_id, year));
    const payments = await readRows<PaymentRow>(paymentsRes);
    if (!payments) {
      logJson(correlationId, "error", "salary_payments_read_failed", { household_id: session.household_id });
      return writeFailedResponse(correlationId, "Unable to load salary records");
    }
    const receiptsPath = salaryReceiptsPaymentPath(session.household_id, payments.map((row) => row.id));
    let receipts: ReceiptRow[] = [];
    if (receiptsPath) {
      const receiptsRes = await rest(receiptsPath);
      const receiptRows = await readRows<ReceiptRow>(receiptsRes);
      if (!receiptRows) {
        logJson(correlationId, "error", "salary_receipts_read_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to load salary records");
      }
      receipts = receiptRows;
    }
    const signed = [];
    for (const payment of payments) {
      const paymentReceipts = [];
      for (const receipt of receipts.filter((row) => row.payment_id === payment.id)) {
        const signedUrl = await signReceiptUrl(url, key, receipt.storage_path);
        if (!signedUrl) {
          logJson(correlationId, "error", "salary_receipt_sign_failed", { receipt_id: receipt.id });
          return writeFailedResponse(correlationId, "Unable to load salary records");
        }
        paymentReceipts.push({
          id: receipt.id,
          url: signedUrl,
          content_type: receipt.content_type,
        });
      }
      signed.push({
        id: payment.id,
        pay_month: payment.pay_month,
        amount_hkd: typeof payment.amount_hkd === "number" ? payment.amount_hkd.toFixed(2) : String(payment.amount_hkd),
        paid_on: payment.paid_on,
        note: payment.note ?? "",
        receipts: paymentReceipts,
      });
    }
    logJson(correlationId, "info", "salary_year_loaded", { household_id: session.household_id, year });
    return jsonResponse({ year, payments: signed }, 200, correlationId);
  })
);
