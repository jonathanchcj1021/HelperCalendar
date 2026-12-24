import { hashSecret } from "./hash.ts";

export function newSessionToken(): string {
  return crypto.randomUUID();
}

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_RE.test(value);
}

export function newHelperCode(): string {
  const buf = new Uint32Array(1);
  crypto.getRandomValues(buf);
  return String(100000 + (buf[0] % 900000));
}

export async function hashToken(token: string): Promise<string> {
  return hashSecret(token, Deno.env.get("AUTH_PEPPER") ?? "dev-pepper");
}

export function sessionDeleteByTokenHashPath(tokenHash: string): string {
  return `sessions?token_hash=eq.${tokenHash}`;
}

export function isPin(value: string): boolean {
  return /^[0-9]{4,6}$/.test(value);
}

export function isHelperCode(value: string): boolean {
  return /^[0-9]{6}$/.test(value);
}
