import { errorBody, jsonResponse, logJson, withHandler } from "../_shared/errors.ts";
import { hashToken, sessionDeleteByTokenHashPath } from "../_shared/session.ts";

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
    const url = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const deleteRes = await fetch(`${url}/rest/v1/${sessionDeleteByTokenHashPath(await hashToken(token))}`, {
      method: "DELETE",
      headers: { apikey: key, Authorization: `Bearer ${key}` },
    });
    if (!deleteRes.ok) {
      logJson(correlationId, "error", "session_delete_failed", { status: deleteRes.status });
      return jsonResponse(errorBody("LOGOUT_FAILED", "Unable to log out", correlationId), 500, correlationId);
    }
    logJson(correlationId, "info", "session_revoked", {});
    return jsonResponse({ ok: true }, 200, correlationId);
  })
);
