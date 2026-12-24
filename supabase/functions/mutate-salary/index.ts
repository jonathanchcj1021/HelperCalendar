import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hasAffectedRows, readRows, upsertPath } from "../_shared/plan.ts";
import {
  canManageSalary,
  isPayMonth,
  normalizeAmountHkd,
  SALARY_PAYMENT_CONFLICT,
  SALARY_RECEIPT_BUCKET,
  salaryPaymentMonthPath,
  salaryReceiptRowPath,
  salaryReceiptsPaymentPath,
} from "../_shared/salary.ts";
import { isUuid } from "../_shared/session.ts";
import { isIsoDate } from "../_shared/week.ts";
import { loadHouseholdSession, serviceRest } from "../_shared/session-auth.ts";

type MutatePayload = {
  action?: string;
  pay_month?: string;
  amount_hkd?: unknown;
  paid_on?: string;
  note?: string;
  receipt_id?: string;
};

type PaymentRow = { id: string; pay_month: string };
type ReceiptRow = { id: string; storage_path: string; payment_id: string };

async function deleteStorageObject(url: string, key: string, path: string): Promise<boolean> {
  const res = await fetch(`${url}/storage/v1/object/${SALARY_RECEIPT_BUCKET}/${path}`, {
    method: "DELETE",
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  return res.ok || res.status === 404;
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
      return jsonResponse(errorBody("FORBIDDEN", "Helper cannot edit salary records", correlationId), 403, correlationId);
    }
    let payload: MutatePayload;
    try {
      const parsed = await req.json();
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return jsonResponse(errorBody("INVALID_REQUEST", "Request body must be a JSON object", correlationId), 400, correlationId);
      }
      payload = parsed as MutatePayload;
    } catch {
      return jsonResponse(errorBody("INVALID_REQUEST", "Request body must be JSON", correlationId), 400, correlationId);
    }

    if (payload.action === "upsert_payment") {
      if (!isPayMonth(payload.pay_month)) {
        return jsonResponse(errorBody("INVALID_REQUEST", "pay_month must be YYYY-MM", correlationId), 400, correlationId);
      }
      const amount = normalizeAmountHkd(payload.amount_hkd);
      if (!amount) {
        return jsonResponse(errorBody("INVALID_REQUEST", "amount_hkd must be a positive amount", correlationId), 400, correlationId);
      }
      if (!isIsoDate(payload.paid_on)) {
        return jsonResponse(errorBody("INVALID_REQUEST", "paid_on must be YYYY-MM-DD", correlationId), 400, correlationId);
      }
      const savedRes = await rest(upsertPath("salary_payments", SALARY_PAYMENT_CONFLICT), {
        method: "POST",
        headers: { Prefer: "resolution=merge-duplicates,return=representation" },
        body: JSON.stringify({
          household_id: session.household_id,
          pay_month: payload.pay_month,
          amount_hkd: amount,
          paid_on: payload.paid_on,
          note: typeof payload.note === "string" ? payload.note : "",
          updated_at: new Date().toISOString(),
        }),
      });
      const savedRows = await readRows<unknown>(savedRes);
      if (!savedRes.ok || !savedRows || !hasAffectedRows(savedRows)) {
        logJson(correlationId, "error", "salary_upsert_failed", { status: savedRes.status });
        return writeFailedResponse(correlationId, "Unable to save salary record");
      }
      logJson(correlationId, "info", "salary_payment_upserted", {
        household_id: session.household_id,
        pay_month: payload.pay_month,
      });
      return jsonResponse(savedRows[0], 200, correlationId);
    }

    if (payload.action === "delete_payment") {
      if (!isPayMonth(payload.pay_month)) {
        return jsonResponse(errorBody("INVALID_REQUEST", "pay_month must be YYYY-MM", correlationId), 400, correlationId);
      }
      const paymentRes = await rest(salaryPaymentMonthPath(session.household_id, payload.pay_month));
      const payments = await readRows<PaymentRow>(paymentRes);
      if (!payments) {
        logJson(correlationId, "error", "salary_delete_lookup_failed", { household_id: session.household_id });
        return writeFailedResponse(correlationId, "Unable to delete salary record");
      }
      const payment = payments[0];
      if (!payment) {
        return jsonResponse(errorBody("NOT_FOUND", "Not found", correlationId), 404, correlationId);
      }
      const receiptsPath = salaryReceiptsPaymentPath(session.household_id, [payment.id]);
      if (receiptsPath) {
        const receiptsRes = await rest(receiptsPath);
        const receipts = await readRows<ReceiptRow>(receiptsRes);
        if (!receipts) {
          return writeFailedResponse(correlationId, "Unable to delete salary record");
        }
        for (const receipt of receipts) {
          const removed = await deleteStorageObject(url, key, receipt.storage_path);
          if (!removed) {
            logJson(correlationId, "error", "salary_receipt_storage_delete_failed", { receipt_id: receipt.id });
            return writeFailedResponse(correlationId, "Unable to delete salary record");
          }
        }
      }
      const deletedRes = await rest(`salary_payments?id=eq.${payment.id}&household_id=eq.${session.household_id}`, {
        method: "DELETE",
      });
      const deletedRows = await readRows<unknown>(deletedRes);
      if (!deletedRes.ok || !deletedRows || !hasAffectedRows(deletedRows)) {
        logJson(correlationId, "error", "salary_delete_failed", { status: deletedRes.status });
        return writeFailedResponse(correlationId, "Unable to delete salary record");
      }
      logJson(correlationId, "info", "salary_payment_deleted", {
        household_id: session.household_id,
        pay_month: payload.pay_month,
      });
      return jsonResponse({ ok: true }, 200, correlationId);
    }

    if (payload.action === "delete_receipt") {
      if (!isUuid(payload.receipt_id)) {
        return jsonResponse(errorBody("INVALID_ID", "Invalid id", correlationId), 400, correlationId);
      }
      const receiptRes = await rest(salaryReceiptRowPath(payload.receipt_id, session.household_id));
      const receipts = await readRows<ReceiptRow>(receiptRes);
      if (!receipts) {
        return writeFailedResponse(correlationId, "Unable to delete receipt");
      }
      const receipt = receipts[0];
      if (!receipt) {
        return jsonResponse(errorBody("NOT_FOUND", "Not found", correlationId), 404, correlationId);
      }
      const removed = await deleteStorageObject(url, key, receipt.storage_path);
      if (!removed) {
        return writeFailedResponse(correlationId, "Unable to delete receipt");
      }
      const deletedRes = await rest(`salary_receipts?id=eq.${receipt.id}&household_id=eq.${session.household_id}`, {
        method: "DELETE",
      });
      const deletedRows = await readRows<unknown>(deletedRes);
      if (!deletedRes.ok || !deletedRows || !hasAffectedRows(deletedRows)) {
        return writeFailedResponse(correlationId, "Unable to delete receipt");
      }
      logJson(correlationId, "info", "salary_receipt_deleted", {
        household_id: session.household_id,
        receipt_id: receipt.id,
      });
      return jsonResponse({ ok: true }, 200, correlationId);
    }

    return jsonResponse(errorBody("UNKNOWN_ACTION", "Unknown action", correlationId), 400, correlationId);
  })
);
