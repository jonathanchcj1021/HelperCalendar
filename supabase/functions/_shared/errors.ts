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