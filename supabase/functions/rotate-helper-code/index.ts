import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, isUuid, newHelperCode } from "../_shared/session.ts";

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
    const url = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
    const sessionRes = await fetch(`${url}/rest/v1/sessions?token_hash=eq.${await hashToken(token)}&select=*`, {
      headers: { apikey: key, Authorization: `Bearer ${key}` },
    });
    if (!sessionRes.ok) {
      return jsonResponse(errorBody("FORBIDDEN", "Only family members can rotate the invite code", correlationId), 403, correlationId);
    }
    const sessions = await sessionRes.json();
    const session = Array.isArray(sessions) ? sessions[0] : undefined;
    if (!session || session.role !== "employer") {
      return jsonResponse(errorBody("FORBIDDEN", "Only family members can rotate the invite code", correlationId), 403, correlationId);
    }
    if (!isUuid(session.household_id)) {
      return jsonResponse(errorBody("FORBIDDEN", "Only family members can rotate the invite code", correlationId), 403, correlationId);
    }
    const helperCode = newHelperCode();
    const patchRes = await fetch(`${url}/rest/v1/households?id=eq.${session.household_id}`, {
      method: "PATCH",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({ helper_code_hash: await hashSecret(helperCode, pepper) }),
    });
    if (!patchRes.ok) {
      logJson(correlationId, "error", "helper_code_rotate_failed", {
        status: patchRes.status,
        household_id: session.household_id,
      });
      return writeFailedResponse(correlationId, "Unable to rotate invite code");
    }
    logJson(correlationId, "info", "helper_code_rotated", { household_id: session.household_id });
    return jsonResponse({ helper_code: helperCode }, 200, correlationId);
  })
);
