import { hashSecret } from "./hash.ts";

export function newSessionToken(): string {
  return crypto.randomUUID();
}

export function newHelperCode(): string {
  return String(Math.floor(100000 + Math.random() * 900000));
}

export async function hashToken(token: string): Promise<string> {
  return hashSecret(token, Deno.env.get("AUTH_PEPPER") ?? "dev-pepper");
}

export function isPin(value: string): boolean {
  return /^[0-9]{4,6}$/.test(value);
}

export function isHelperCode(value: string): boolean {
  return /^[0-9]{6}$/.test(value);
}
