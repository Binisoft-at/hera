// Hera's relay: a letterbox for sealed parcels. It can't open them, knows no names and keeps only the newest one per box.
//
//   PUT    /v1/box/<id>   store; with "If-None-Match: *" only if the box is empty, and from then on at most 13 bytes may replace it;
//                         with "Hera-After: <ETag>" only in the place of that parcel, with "Hera-After: none" only if the box is empty.
//                         So nothing that comes late, or from a device that hasn't seen the newest, ever covers what came after it
//   GET    /v1/box/<id>   the parcel, or 304 with a known ETag
//   DELETE /v1/box/<id>   leaves a box stored with "If-None-Match: *" as it is
//   GET    /i             page behind an invitation when the link doesn't open Hera by itself; the secret stands behind "#" and never gets here
//
// The box and its token are random-looking numbers that both phones derive from their shared key ("Authorization: Bearer <64 hex>").

// 22 days, up to one more until the daily job runs, and 7 in which Cloudflare can bring a deleted row back (free plan):
// never more than the promised 30.
const DAY = 86_400, KEEP = 22 * DAY, LARGEST = 65_536;
// Everybody with the invitation link has the key to its box. This is how much may still replace the answer in there: enough for the one
// who invited to close it (a zero byte, and the first 12 bytes of the answer that counted), too little for another answer.
const CLOSING = 13;
const now = () => Math.floor(Date.now() / 1000);
const bytes = (hex) => Uint8Array.from(hex.match(/../g), (pair) => parseInt(pair, 16));
/** Something on the way may have made a tag a weak one. */
const named = (tag) => tag?.replace(/^W\//, "");
const answer = (status, body = null, headers = {}) => new Response(body, { status, headers: { "Cache-Control": "no-store, no-transform", ...headers } });

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    if (path === "/.well-known/apple-app-site-association") return association(env);
    if (path === "/i" && request.method === "GET") return page(request, env);
    const id = path.match(/^\/v1\/box\/([0-9a-f]{32})$/)?.[1];
    const token = request.headers.get("Authorization")?.match(/^Bearer ([0-9a-f]{64})$/)?.[1];
    if (!id) return answer(404);
    if (!token) return answer(401);
    const key = caller(request.headers.get("CF-Connecting-IP") ?? "");
    for (const limit of request.method === "PUT" ? [env.LIMIT, env.LIMIT_PUT] : [env.LIMIT]) {
      if (!(await limit.limit({ key })).success) return answer(429);
    }
    return box(request, env.DB, bytes(id), new Uint8Array(await crypto.subtle.digest("SHA-256", bytes(token))));
  },

  /** Once a day: whatever nobody has renewed for 22 days goes. */
  async scheduled(_event, env) {
    await env.DB.prepare("DELETE FROM box WHERE until <= ?").bind(now()).run();
  },
};

/** Who a request counts for: IPv4 as it is, also when it's written as IPv6. Of IPv6 the /64, because every home has at least a whole one. */
function caller(ip) {
  if (!ip.includes(":")) return ip;
  // The URL parser writes them all the same way: small letters, no zeros in front, no dots.
  const [left, right = []] = new URL(`http://[${ip}]`).hostname.slice(1, -1).split("::").map((half) => half ? half.split(":") : []);
  const groups = [...left, ...Array(8 - left.length - right.length).fill("0"), ...right];
  if (groups.slice(0, 6).join(":") !== "0:0:0:0:0:ffff") return groups.slice(0, 4).join(":");
  return groups.slice(6).map((group) => parseInt(group, 16)).flatMap((pair) => [pair >> 8, pair & 255]).join(".");
}

async function box(request, db, id, lock) {
  switch (request.method) {
    case "GET": {
      const row = await db.prepare("SELECT body, tag FROM box WHERE id = ? AND lock = ? AND until > ?").bind(id, lock, now()).first();
      // The same answer for "empty" and "wrong token", so nobody can find out which boxes exist.
      if (!row) return answer(404);
      if (named(request.headers.get("If-None-Match")) === row.tag) return answer(304, null, { ETag: row.tag });
      return answer(200, new Uint8Array(row.body), { ETag: row.tag, "Content-Type": "application/octet-stream" });
    }
    case "PUT": {
      const body = await read(request);
      if (!body) return answer(413);
      const first = request.headers.get("If-None-Match") === "*", after = named(request.headers.get("Hera-After"));
      const tag = `"${crypto.randomUUID()}"`, until = now() + KEEP;
      const done = await (after && after !== "none"
        ? db.prepare(`UPDATE box SET body = ?1, tag = ?2, until = ?3 WHERE id = ?4 AND lock = ?5 AND tag = ?6 AND until > ?7 AND (once = 0 OR length(?1) <= ${CLOSING})`)
          .bind(body, tag, until, id, lock, after, now())
        // What has run out is no longer there, also before the daily job has been by.
        : db.prepare(`INSERT INTO box (id, lock, body, tag, until, once) VALUES (?1, ?2, ?3, ?4, ?5, ?6) ON CONFLICT (id) DO UPDATE
          SET lock = excluded.lock, body = excluded.body, tag = excluded.tag, until = excluded.until, once = iif(box.until <= ?7, excluded.once, box.once)
          WHERE box.until <= ?7 ${first || after ? "" : `OR box.lock = excluded.lock AND (box.once = 0 OR length(excluded.body) <= ${CLOSING})`}`)
          .bind(id, lock, body, tag, until, first ? 1 : 0, now())).run();
      if (done.meta.changes === 0) return answer(first || after ? 412 : 404);
      return answer(204, null, { ETag: tag });
    }
    case "DELETE":
      await db.prepare("DELETE FROM box WHERE id = ? AND lock = ? AND once = 0").bind(id, lock).run();
      return answer(204);
    default:
      return answer(405);
  }
}

/** 1 byte to 64 KB, and never more in memory than that. */
async function read(request) {
  if (Number(request.headers.get("Content-Length") ?? 0) > LARGEST || !request.body) return null;
  const parts = [];
  let size = 0;
  for await (const part of request.body) {
    size += part.length;
    if (size > LARGEST) return null;
    parts.push(part);
  }
  return size === 0 ? null : new Uint8Array(await new Blob(parts).arrayBuffer());
}

/** Tells the iPhone that links to /i belong to Hera. Without the ID of the app there is nothing to tell. */
function association(env) {
  if (!env.APP_ID) return answer(404);
  const details = [{ appIDs: [env.APP_ID], components: [{ "/": "/i", comment: "Invitations" }] }];
  return Response.json({ applinks: { details } }, { headers: { "Cache-Control": "max-age=3600" } });
}

const OPEN = `document.getElementById("open").onclick=()=>{location.href="hera://circle/"+location.hash.slice(1)}`;

const WORDS = {
  de: { title: "Eine Einladung zu Hera", why: "Jemand möchte dir ausgewählte Werte zeigen. Dafür brauchst du Hera auf einem iPhone oder iPad.",
    open: "In Hera öffnen", nothing: "Passiert nichts? Dann aktualisiere Hera.",
    without: "Du hast Hera noch nicht?", get: "Hera laden", ask: "Frag die Person, die dich eingeladen hat, wie du Hera bekommst.",
    back: "Komm danach auf diese Seite zurück und tippe auf „In Hera öffnen“." },
  en: { title: "An invitation to Hera", why: "Someone would like to show you a few chosen numbers. You need Hera on an iPhone or iPad for this.",
    open: "Open in Hera", nothing: "Nothing happens? Then update Hera.",
    without: "Don’t have Hera yet?", get: "Get Hera", ask: "Ask the person who invited you how to get Hera.",
    back: "Then come back to this page and tap “Open in Hera”." },
};

/** Can't know whether Hera is there, so it says both: open it, or get it first and come back. In the language the phone asks for. */
async function page(request, env) {
  const sum = btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(OPEN)))));
  const lang = /^de\b/i.test(request.headers.get("Accept-Language") ?? "") ? "de" : "en", say = WORDS[lang];
  const html = `<!doctype html><html lang="${lang}"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><meta name="color-scheme" content="light dark"><title>Hera</title>
<style>body{font:17px/1.5 system-ui;max-width:26rem;margin:9vh auto 2rem;padding:0 1.5rem}h1,p{text-wrap:balance}h1{font-size:1.75rem;line-height:1.2}h2{font-size:17px;margin:2.5rem 0 .5rem}ol{margin:0;padding-left:1.3rem}li{margin:.4rem 0}
button{font:600 17px system-ui;padding:.9rem 1.6rem;border:0;border-radius:99px;background:CanvasText;color:Canvas}</style>
<h1>${say.title}</h1><p>${say.why}</p>
<p><button id="open">${say.open}</button></p><p>${say.nothing}</p>
<h2>${say.without}</h2>
<ol><li>${env.APP_LINK ? `<a href="${env.APP_LINK}">${say.get}</a>` : say.ask}</li><li>${say.back}</li></ol><script>${OPEN}</script></html>`;
  return answer(200, html, {
    "Content-Type": "text/html; charset=utf-8",
    "Content-Security-Policy": `default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-${sum}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
  });
}
