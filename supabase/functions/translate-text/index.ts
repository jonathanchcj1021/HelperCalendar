import { jsonResponse, withHandler } from "../_shared/errors.ts";
import { translatePair } from "../_shared/translate.ts";

Deno.serve((req) =>
  withHandler(req, async (req, correlationId) => {
    const { text } = await req.json();
    const translated = await translatePair(String(text ?? ""));
    return jsonResponse(translated, 200, correlationId);
  })
);
