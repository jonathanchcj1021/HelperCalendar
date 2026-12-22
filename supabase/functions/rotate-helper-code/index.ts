import { corsHeaders } from "../_shared/cors.ts";
import { correlationIdFrom, errorBody, jsonResponse } from "../_shared/errors.ts";
import { hashSecret } from "../_shared/hash.ts";
import { hashToken, newHelperCode } from "../_shared/session.ts";

Deno.serve(async (req) => {
  const correlationId = correlationIdFrom(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const pepper = Deno.env.get("AUTH_PEPPER") ?? "dev-pepper";
  const sessionRes = await fetch(`${url}/rest/v1/sessions?token_hash=eq.${await hashToken(token)}&select=*`, {
    headers: { apikey: key, Authorization: `Bearer ${key}` },
  });
  const [session] = await sessionRes.json();
  if (!session || session.role !== "employer") {
    return jsonResponse(errorBody("FORBIDDEN", "Only family members can rotate the invite code", correlationId), 403, correlationId);
  }
  const helperCode = newHelperCode();
  await fetch(`${url}/rest/v1/households?id=eq.${session.household_id}`, {
    method: "PATCH",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ helper_code_hash: await hashSecret(helperCode, pepper) }),
  });
  return jsonResponse({ helper_code: helperCode }, 200, correlationId);
});
