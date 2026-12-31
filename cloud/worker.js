// Zwischenspeicher für Lotse: nimmt verschlüsselte Zustände von Cloud-Sitzungen an und gibt sie an den Mac weiter.
// Er kennt keinen Schlüssel. Lesbar sind hier nur Zeitpunkt, Größe und eine Prüfsumme der Sitzungskennung.
const DAY = 24 * 3600 * 1000, MAX = 4096, ROWS = 500;

async function allowed(request, hash) {
  const token = (request.headers.get("Authorization") || "").replace(/^Bearer /, "");
  if (!token || !/^[0-9a-f]{64}$/.test(hash || "")) return false;
  const got = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token)));
  const want = Uint8Array.from(hash.match(/../g), (x) => parseInt(x, 16));
  return crypto.subtle.timingSafeEqual(got, want);
}
const reply = (body, status = 200) => Response.json(body, { status, headers: { "Cache-Control": "no-store" } });

export default {
  async fetch(request, env) {
    const url = new URL(request.url), now = Date.now();
    if (url.pathname !== "/s") return reply({}, 404);

    if (request.method === "POST") {
      if (!(await allowed(request, env.WRITE_HASH))) return reply({}, 401);
      const text = await request.text();
      if (text.length > MAX) return reply({}, 413);
      let j; try { j = JSON.parse(text); } catch { return reply({}, 400); }
      const { k, n, v } = j || {};
      if (!/^[0-9a-f]{32}$/.test(k) || !Number.isSafeInteger(n) || typeof v !== "string" || !/^[A-Za-z0-9+/=]{1,3000}$/.test(v)) return reply({}, 400);
      // Verspätete Meldungen überschreiben keine neueren; eine Uhr, die vorgeht, sperrt die Sitzung nicht.
      const seq = Math.min(n, now + 60000);
      await env.DB.prepare(
        "INSERT INTO s (k, n, t, rev, v) SELECT ?1, ?2, ?3, (SELECT COALESCE(MAX(rev), 0) + 1 FROM s), ?4 " +
        "WHERE (SELECT COUNT(*) FROM s) < " + ROWS + " OR EXISTS (SELECT 1 FROM s WHERE k = ?1) " +
        "ON CONFLICT (k) DO UPDATE SET n = excluded.n, t = excluded.t, rev = excluded.rev, v = excluded.v WHERE excluded.n >= s.n"
      ).bind(k, seq, now, v).run();
      return reply({ ok: true });
    }

    if (request.method === "GET") {
      if (!(await allowed(request, env.READ_HASH))) return reply({}, 401);
      let since = Number(url.searchParams.get("since")) || 0;
      const top = (await env.DB.prepare("SELECT COALESCE(MAX(rev), 0) AS r FROM s").first()).r;
      if (since > top) since = 0;      // nach dem Aufräumen beginnt die Zählung neu
      const rows = since === top ? [] : (await env.DB.prepare("SELECT k, t, v FROM s WHERE rev > ?1 AND t > ?2 ORDER BY rev").bind(since, now - DAY).all()).results;
      return reply({ rev: top, now, rows });
    }
    return reply({}, 405);
  },

  async scheduled(event, env) {
    await env.DB.prepare("DELETE FROM s WHERE t <= ?1").bind(Date.now() - DAY).run();
  },
};
