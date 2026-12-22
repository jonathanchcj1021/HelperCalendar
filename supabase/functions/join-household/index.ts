import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, errorBody, jsonResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, isHelperCode, isPin, newSessionToken } from "../_shared/session.ts";

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const { mode, secret, household_id } = await req.json();
  const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const householdRes = await fetch(`${url}/rest/v1/households?id=eq.${household_id}&select=*`, {
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  const [household] = await householdRes.json();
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
  await fetch(`${url}/rest/v1/sessions`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ household_id, role, token_hash: await hashToken(sessionToken) }),
  });
  return jsonResponse({ session_token: sessionToken, role, household_id }, 200, correlationId);
});
