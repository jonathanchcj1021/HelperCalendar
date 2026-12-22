import { corsHeaders } from "./cors.ts";

export function errorBody(
  code: string,
  message: string,
  correlationId: string,
  details: Record<string, unknown> = {},
) {
  return { code, message, correlation_id: correlationId, details };
}

export function correlationIdFrom(req: Request): string {
  return req.headers.get("X-Correlation-ID") ?? crypto.randomUUID();
}

export function jsonResponse(body: unknown, status: number, correlationId: string): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "X-Correlation-ID": correlationId,
    },
  });
}

export function optionsResponse(correlationId: string): Response {
  return new Response("ok", {
    headers: {
      ...corsHeaders,
      "X-Correlation-ID": correlationId,
    },
  });
}

export function logJson(
  correlationId: string,
  level: "info" | "error" | "warn",
  message: string,
  extra: Record<string, unknown> = {},
): void {
  console.log(JSON.stringify({
    correlation_id: correlationId,
    timestamp: new Date().toISOString(),
    level,
    message,
    ...extra,
  }));
}

export function writeFailedResponse(correlationId: string, message: string): Response {
  return jsonResponse(errorBody("WRITE_FAILED", message, correlationId), 500, correlationId);
}

export async function withHandler(
  req: Request,
  handler: (req: Request, correlationId: string) => Promise<Response>,
): Promise<Response> {
  const correlationId = correlationIdFrom(req);
  try {
    if (req.method === "OPTIONS") return optionsResponse(correlationId);
    return await handler(req, correlationId);
  } catch (error) {
    logJson(correlationId, "error", "unhandled_error", {
      error: error instanceof Error ? error.message : String(error),
    });
    return jsonResponse(
      errorBody("INTERNAL_ERROR", "An unexpected error occurred", correlationId),
      500,
      correlationId,
    );
  }
}
