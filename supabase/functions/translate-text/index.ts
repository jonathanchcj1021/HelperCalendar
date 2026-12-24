import { errorBody, jsonResponse, withHandler } from "../_shared/errors.ts";
import { asRows } from "../_shared/plan.ts";
import { hashToken, isUuid } from "../_shared/session.ts";
import { translatePair } from "../_shared/translate.ts";

async function rest(path: string, init: RequestInit = {}) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${url}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", ...(init.headers ?? {}) },
  });
}

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
    const sessionRes = await rest(`sessions?token_hash=eq.${await hashToken(token)}&select=*`);
    if (!sessionRes.ok) {
      return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
    }
    const [session] = asRows<{ household_id: string; role: string }>(await sessionRes.json());
    if (!session || !isUuid(session.household_id)) {
      return jsonResponse(errorBody("UNAUTHENTICATED", "Join the household first", correlationId), 401, correlationId);
    }
    const { text } = await req.json();
    const translated = await translatePair(String(text ?? ""));
    return jsonResponse(translated, 200, correlationId);
  })
);
