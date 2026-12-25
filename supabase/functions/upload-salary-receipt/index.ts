import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hasAffectedRows, readRows } from "../_shared/plan.ts";
import {
  allowedReceiptType,
  canManageSalary,
  isPayMonth,
  MAX_RECEIPT_BYTES,
  receiptLimitReached,
  SALARY_RECEIPT_BUCKET,
  salaryPaymentMonthPath,
  salaryReceiptPath,
  salaryReceiptsPaymentPath,
} from "../_shared/salary.ts";
import { loadHouseholdSession, serviceRest } from "../_shared/session-auth.ts";

type PaymentRow = { id: string; pay_month: string };
type ReceiptRow = { id: string };

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const { url, key, rest } = serviceRest();
    const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
    const session = await loadHouseholdSession(rest, token);
    if (!session) {
      return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
    }
    if (!canManageSalary(session.role)) {
      return jsonResponse(errorBody("FORBIDDEN", "Helper cannot upload salary receipts", correlationId), 403, correlationId);
    }
    let form: FormData;
    try {
      form = await req.formData();
    } catch {
      return jsonResponse(errorBody("INVALID_REQUEST", "Request body must be multipart form data", correlationId), 400, correlationId);
    }
    const payMonth = form.get("pay_month");
    const file = form.get("file");
    if (!isPayMonth(payMonth)) {
      return jsonResponse(errorBody("INVALID_REQUEST", "pay_month must be YYYY-MM", correlationId), 400, correlationId);
    }
    if (!(file instanceof File)) {
      return jsonResponse(errorBody("INVALID_REQUEST", "file is required", correlationId), 400, correlationId);
    }
    const contentType = (file.type || "image/jpeg").toLowerCase();
    if (!allowedReceiptType(contentType)) {
      return jsonResponse(errorBody("INVALID_REQUEST", "file must be jpeg, png, or heic", correlationId), 400, correlationId);
    }
    if (file.size <= 0 || file.size > MAX_RECEIPT_BYTES) {
      return jsonResponse(errorBody("INVALID_REQUEST", "file must be between 1 byte and 5 MB", correlationId), 400, correlationId);
    }
    const paymentRes = await rest(salaryPaymentMonthPath(session.household_id, payMonth));
    const payments = await readRows<PaymentRow>(paymentRes);
    if (!payments) {
      return writeFailedResponse(correlationId, "Unable to upload receipt");
    }
    const payment = payments[0];
    if (!payment) {
      return jsonResponse(errorBody("INVALID_REQUEST", "Save the monthly salary before uploading a receipt", correlationId), 400, correlationId);
    }
    const receiptsPath = salaryReceiptsPaymentPath(session.household_id, [payment.id]);
    const receiptsRes = receiptsPath ? await rest(receiptsPath) : null;
    const receipts = receiptsRes ? await readRows<ReceiptRow>(receiptsRes) : [];
    if (!receipts) {
      return writeFailedResponse(correlationId, "Unable to upload receipt");
    }
    if (receiptLimitReached(receipts.length)) {
      return jsonResponse(errorBody("INVALID_REQUEST", "Each month can keep at most 5 receipts", correlationId), 400, correlationId);
    }
    const receiptId = crypto.randomUUID();
    const storagePath = salaryReceiptPath(session.household_id, payMonth, receiptId);
    const uploadRes = await fetch(`${url}/storage/v1/object/${SALARY_RECEIPT_BUCKET}/${storagePath}`, {
      method: "POST",
      headers: {
        apikey: key,
        Authorization: `Bearer ${key}`,
        "Content-Type": contentType,
        "x-upsert": "false",
      },
      body: file,
    });
    if (!uploadRes.ok) {
      logJson(correlationId, "error", "salary_receipt_upload_failed", { status: uploadRes.status });
      return writeFailedResponse(correlationId, "Unable to upload receipt");
    }
    const savedRes = await rest("salary_receipts", {
      method: "POST",
      body: JSON.stringify({
        id: receiptId,
        payment_id: payment.id,
        household_id: session.household_id,
        storage_path: storagePath,
        content_type: contentType,
        byte_size: file.size,
      }),
    });
    const savedRows = await readRows<unknown>(savedRes);
    if (!savedRes.ok || !savedRows || !hasAffectedRows(savedRows)) {
      await fetch(`${url}/storage/v1/object/${SALARY_RECEIPT_BUCKET}/${storagePath}`, {
        method: "DELETE",
        headers: { apikey: key, Authorization: `Bearer ${key}` },
      });
      logJson(correlationId, "error", "salary_receipt_row_failed", { status: savedRes.status });
      return writeFailedResponse(correlationId, "Unable to upload receipt");
    }
    logJson(correlationId, "info", "salary_receipt_uploaded", {
      household_id: session.household_id,
      pay_month: payMonth,
      receipt_id: receiptId,
    });
    return jsonResponse(savedRows[0], 200, correlationId);
  })
);
