// Hera's relay: a letterbox for sealed parcels. It can't open them, knows no names and keeps only the newest one per box.
//
//   PUT    /v1/box/<id>   store; with "If-None-Match: *" only if the box is empty
//   GET    /v1/box/<id>   the parcel, or 304 with a known ETag
//   DELETE /v1/box/<id>
//   GET    /i             page behind an invitation when Hera isn't installed; the secret stands behind "#" and never gets here
//
// The box and its token are random-looking numbers that both phones derive from their shared key ("Authorization: Bearer <64 hex>").

const DAY = 86_400, KEEP = 30 * DAY, LARGEST = 65_536;
const now = () => Math.floor(Date.now() / 1000);
const bytes = (hex) => Uint8Array.from(hex.match(/../g), (pair) => parseInt(pair, 16));
const answer = (status, body = null, headers = {}) => new Response(body, { status, headers: { "Cache-Control": "no-store", ...headers } });

export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname;
    if (path === "/.well-known/apple-app-site-association") return association(env);
    if (path === "/i" && request.method === "GET") return page(env);
    const id = path.match(/^\/v1\/box\/([0-9a-f]{32})$/)?.[1];
    const token = request.headers.get("Authorization")?.match(/^Bearer ([0-9a-f]{64})$/)?.[1];
    if (!id) return answer(404);
    if (!token) return answer(401);
    if (env.LIMIT && !(await env.LIMIT.limit({ key: request.headers.get("CF-Connecting-IP") ?? "" })).success) return answer(429);
    return box(request, env.DB, bytes(id), new Uint8Array(await crypto.subtle.digest("SHA-256", bytes(token))));
  },

  /** Once a day: whatever nobody has renewed for 30 days goes. */
  async scheduled(_event, env) {
    await env.DB.prepare("DELETE FROM box WHERE until <= ?").bind(now()).run();
  },
};

async function box(request, db, id, lock) {
  switch (request.method) {
    case "GET": {
      const row = await db.prepare("SELECT body, tag FROM box WHERE id = ? AND lock = ? AND until > ?").bind(id, lock, now()).first();
      // The same answer for "empty" and "wrong token", so nobody can find out which boxes exist.
      if (!row) return answer(404);
      if (request.headers.get("If-None-Match") === row.tag) return answer(304, null, { ETag: row.tag });
      return answer(200, new Uint8Array(row.body), { ETag: row.tag, "Content-Type": "application/octet-stream" });
    }
    case "PUT": {
      const body = await read(request);
      if (!body) return answer(413);
      const first = request.headers.get("If-None-Match") === "*", tag = `"${crypto.randomUUID()}"`;
      const change = first ? "DO NOTHING" : "DO UPDATE SET body = excluded.body, tag = excluded.tag, until = excluded.until WHERE lock = excluded.lock";
      const done = await db.prepare(`INSERT INTO box (id, lock, body, tag, until) VALUES (?, ?, ?, ?, ?) ON CONFLICT (id) ${change}`)
        .bind(id, lock, body, tag, now() + KEEP).run();
      if (done.meta.changes === 0) return answer(first ? 412 : 404);
      return answer(204, null, { ETag: tag });
    }
    case "DELETE":
      await db.prepare("DELETE FROM box WHERE id = ? AND lock = ?").bind(id, lock).run();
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

async function page(env) {
  const sum = btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(OPEN)))));
  const get = env.APP_LINK ? `<p><a href="${env.APP_LINK}">Hera laden · Get Hera</a></p>` : "";
  const html = `<!doctype html><html lang="de"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><meta name="color-scheme" content="light dark"><title>Hera</title>
<style>body{font:17px/1.5 system-ui;max-width:26rem;margin:15vh auto 0;padding:0 1.5rem}button{font:600 17px system-ui;padding:.9rem 1.6rem;border:0;border-radius:99px;background:CanvasText;color:Canvas}</style>
<h1>Eine Einladung zu Hera</h1><p>Jemand möchte dir ausgewählte Werte zeigen. Öffne diese Seite auf deinem iPhone.</p>
<p lang="en">Someone would like to share a few numbers with you. Open this page on your iPhone.</p>
<p><button id="open">In Hera öffnen · Open in Hera</button></p>${get}<script>${OPEN}</script></html>`;
  return answer(200, html, {
    "Content-Type": "text/html; charset=utf-8",
    "Content-Security-Policy": `default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-${sum}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
  });
}
