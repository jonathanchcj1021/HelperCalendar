import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, isPin, newHelperCode, newSessionToken } from "../_shared/session.ts";

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const { pin } = await req.json();
    if (!isPin(pin)) {
      return jsonResponse(errorBody("INVALID_PIN_FORMAT", "PIN must be 4 to 6 digits", correlationId), 400, correlationId);
    }
    const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
    const helperCode = newHelperCode();
    const sessionToken = newSessionToken();
    const url = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const householdRes = await fetch(`${url}/rest/v1/households`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", Prefer: "return=representation" },
      body: JSON.stringify({
        pin_hash: await hashSecret(pin, pepper),
        helper_code_hash: await hashSecret(helperCode, pepper),
      }),
    });
    if (!householdRes.ok) {
      logJson(correlationId, "error", "household_create_failed", { status: householdRes.status });
      return writeFailedResponse(correlationId, "Unable to create household");
    }
    const households = await householdRes.json();
    const household = Array.isArray(households) ? households[0] : households;
    if (!household?.id) {
      logJson(correlationId, "error", "household_create_failed", { status: householdRes.status });
      return writeFailedResponse(correlationId, "Unable to create household");
    }
    const sessionRes = await fetch(`${url}/rest/v1/sessions`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        household_id: household.id,
        role: "employer",
        token_hash: await hashToken(sessionToken),
      }),
    });
    if (!sessionRes.ok) {
      logJson(correlationId, "error", "session_create_failed", { status: sessionRes.status });
      return writeFailedResponse(correlationId, "Unable to create household");
    }
    logJson(correlationId, "info", "household_created", { household_id: household.id });
    return jsonResponse({ session_token: sessionToken, role: "employer", household_id: household.id, helper_code: helperCode }, 200, correlationId);
  })
);
