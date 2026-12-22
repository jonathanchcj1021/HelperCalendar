import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, isHelperCode, isPin, isUuid, newSessionToken } from "../_shared/session.ts";

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const { mode, secret, household_id } = await req.json();
    if (!isUuid(household_id)) {
      return jsonResponse(errorBody("INVALID_HOUSEHOLD_ID", "Unable to join household", correlationId), 400, correlationId);
    }
    const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
    const url = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const householdRes = await fetch(`${url}/rest/v1/households?id=eq.${household_id}&select=*`, {
      headers: { apikey: key, Authorization: `Bearer ${key}` },
    });
    if (!householdRes.ok) {
      return jsonResponse(errorBody("JOIN_FAILED", "Unable to join household", correlationId), 401, correlationId);
    }
    const households = await householdRes.json();
    const household = Array.isArray(households) ? households[0] : undefined;
    if (!household) {
      return jsonResponse(errorBody("JOIN_FAILED", "Unable to join household", correlationId), 401, correlationId);
    }
    if (mode === "employer") {
      if (!isPin(secret) || household.pin_hash !== await hashSecret(secret, pepper)) {
        return jsonResponse(errorBody("INVALID_PIN", "Unable to join household", correlationId), 401, correlationId);
      }
    } else if (mode === "helper") {
      if (!isHelperCode(secret) || household.helper_code_hash !== await hashSecret(secret, pepper)) {
        return jsonResponse(errorBody("INVALID_INVITE", "Use the helper invite code", correlationId), 401, correlationId);
      }
    } else {
      return jsonResponse(errorBody("INVALID_MODE", "Unknown join mode", correlationId), 400, correlationId);
    }
    const sessionToken = newSessionToken();
    const role = mode === "helper" ? "helper" : "employer";
    const sessionRes = await fetch(`${url}/rest/v1/sessions`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({ household_id, role, token_hash: await hashToken(sessionToken) }),
    });
    if (!sessionRes.ok) {
      logJson(correlationId, "error", "session_create_failed", { status: sessionRes.status, household_id, role });
      return writeFailedResponse(correlationId, "Unable to join household");
    }
    logJson(correlationId, "info", "household_joined", { household_id, role });
    return jsonResponse({ session_token: sessionToken, role, household_id }, 200, correlationId);
  })
);
