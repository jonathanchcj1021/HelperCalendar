import { asRows } from "./plan.ts";
import { hashToken, isUuid } from "./session.ts";

export type HouseholdSession = {
  household_id: string;
  role: string;
};

export async function loadHouseholdSession(
  rest: (path: string, init?: RequestInit) => Promise<Response>,
  token: string,
): Promise<HouseholdSession | null> {
  if (!token) return null;
  const sessionRes = await rest(`sessions?token_hash=eq.${await hashToken(token)}&select=*`);
  if (!sessionRes.ok) return null;
  const [session] = asRows<HouseholdSession>(await sessionRes.json());
  if (!session || !isUuid(session.household_id)) return null;
  return session;
}

export function serviceRest() {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return {
    url,
    key,
    rest(path: string, init: RequestInit = {}) {
      return fetch(`${url}/rest/v1/${path}`, {
        ...init,
        headers: {
          apikey: key,
          Authorization: `Bearer ${key}`,
          "Content-Type": "application/json",
          Prefer: "return=representation",
          ...(init.headers ?? {}),
        },
      });
    },
  };
}
