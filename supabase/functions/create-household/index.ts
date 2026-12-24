import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { newHouseholdCode } from "../_shared/household.ts";
import { hashToken, isPin, newHelperCode, newSessionToken } from "../_shared/session.ts";

async function insertHousehold(
  url: string,
  key: string,
  pinHash: string,
  helperCodeHash: string,
): Promise<{ id: string; household_code: string } | null> {
  for (let attempt = 0; attempt < 5; attempt += 1) {
    const householdCode = newHouseholdCode();
    const householdRes = await fetch(`${url}/rest/v1/households`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", Prefer: "return=representation" },
      body: JSON.stringify({
        pin_hash: pinHash,
        helper_code_hash: helperCodeHash,
        household_code: householdCode,
      }),
    });
    if (householdRes.status === 409) continue;
    if (!householdRes.ok) return null;
    const households = await householdRes.json();
    const household = Array.isArray(households) ? households[0] : households;
    if (!household?.id || typeof household.household_code !== "string") return null;
    return { id: household.id, household_code: household.household_code };
  }
  return null;
}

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
    const household = await insertHousehold(
      url,
      key,
      await hashSecret(pin, pepper),
      await hashSecret(helperCode, pepper),
    );
    if (!household) {
      logJson(correlationId, "error", "household_create_failed", {});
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
    return jsonResponse({
      session_token: sessionToken,
      role: "employer",
      household_id: household.id,
      household_code: household.household_code,
      helper_code: helperCode,
    }, 200, correlationId);
  })
);
