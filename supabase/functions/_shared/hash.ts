export async function hashSecret(secret: string, pepper: string): Promise<string> {
  const data = new TextEncoder().encode(`${pepper}:${secret}`);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
}