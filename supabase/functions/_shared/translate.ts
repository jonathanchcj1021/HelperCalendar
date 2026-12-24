export async function translatePair(original: string): Promise<{ zhHant: string | null; en: string | null; failed: boolean }> {
  const endpoint = Deno.env.get("TRANSLATE_API_URL");
  if (!endpoint) {
    return { zhHant: original, en: original, failed: true };
  }
  try {
    const response = await fetch(endpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ text: original, targets: ["zh-Hant", "en"] }),
    });
    if (!response.ok) return { zhHant: original, en: original, failed: true };
    const data = await response.json();
    return { zhHant: data["zh-Hant"] ?? original, en: data.en ?? original, failed: false };
  } catch {
    return { zhHant: original, en: original, failed: true };
  }
}
