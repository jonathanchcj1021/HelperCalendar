import { errorBody, jsonResponse, logJson, withHandler, writeFailedResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { householdLookupPath, normalizeHouseholdLookup } from "../_shared/household.ts";
import {
  joinAttemptWindowStartIso,
  joinAttemptsCountPath,
  joinAttemptsExceeded,
} from "../_shared/join.ts";
import { hashToken, isHelperCode, isPin, isUuid, newSessionToken } from "../_shared/session.ts";

async function rest(path: string, init: RequestInit = {}) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${url}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", ...(init.headers ?? {}) },
  });
}

async function recordFailedAttempt(householdId: string): Promise<void> {
  await rest("join_attempts", {
    method: "POST",
    body: JSON.stringify({ household_id: householdId }),
  });
}

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const body = await req.json();
    const { mode, secret } = body ?? {};
    const lookup = normalizeHouseholdLookup(body?.household_code ?? body?.household_id);
    if (!lookup) {
      return jsonResponse(errorBody("INVALID_HOUSEHOLD_ID", "Unable to join household", correlationId), 400, correlationId);
    }
    const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
    const householdRes = await rest(householdLookupPath(lookup));
    if (!householdRes.ok) {
      return jsonResponse(errorBody("JOIN_FAILED", "Unable to join household", correlationId), 401, correlationId);
    }
    const households = await householdRes.json();
    const household = Array.isArray(households) ? households[0] : undefined;
    if (!household || !isUuid(household.id)) {
      return jsonResponse(errorBody("JOIN_FAILED", "Unable to join household", correlationId), 401, correlationId);
    }
    const householdId = household.id as string;
    const attemptsRes = await rest(joinAttemptsCountPath(householdId, joinAttemptWindowStartIso()));
    if (!attemptsRes.ok) {
      return jsonResponse(errorBody("JOIN_FAILED", "Unable to join household", correlationId), 401, correlationId);
    }
    const attempts = await attemptsRes.json();
    const recentCount = Array.isArray(attempts) ? attempts.length : 0;
    if (joinAttemptsExceeded(recentCount)) {
      return jsonResponse(errorBody("TOO_MANY_ATTEMPTS", "Too many join attempts", correlationId), 429, correlationId);
    }
    if (mode === "employer") {
      if (!isPin(secret) || household.pin_hash !== await hashSecret(secret, pepper)) {
        await recordFailedAttempt(householdId);
        return jsonResponse(errorBody("INVALID_PIN", "Unable to join household", correlationId), 401, correlationId);
      }
    } else if (mode === "helper") {
      if (!isHelperCode(secret) || household.helper_code_hash !== await hashSecret(secret, pepper)) {
        await recordFailedAttempt(householdId);
        return jsonResponse(errorBody("INVALID_INVITE", "Use the helper invite code", correlationId), 401, correlationId);
      }
    } else {
      return jsonResponse(errorBody("INVALID_MODE", "Unknown join mode", correlationId), 400, correlationId);
    }
    const sessionToken = newSessionToken();
    const role = mode === "helper" ? "helper" : "employer";
    const sessionRes = await rest("sessions", {
      method: "POST",
      body: JSON.stringify({ household_id: householdId, role, token_hash: await hashToken(sessionToken) }),
    });
    if (!sessionRes.ok) {
      logJson(correlationId, "error", "session_create_failed", { status: sessionRes.status, household_id: householdId, role });
      return writeFailedResponse(correlationId, "Unable to join household");
    }
    logJson(correlationId, "info", "household_joined", { household_id: householdId, role });
    return jsonResponse({
      session_token: sessionToken,
      role,
      household_id: householdId,
      household_code: household.household_code ?? null,
    }, 200, correlationId);
  })
);
