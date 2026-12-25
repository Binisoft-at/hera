// Tries the relay that is online, the way two phones use it, with a box nobody else can know. Afterwards the box is empty again.
//   RELAY_HOST=hera-relay.example.workers.dev node check.mjs
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";

const host = process.env.RELAY_HOST, base = process.env.RELAY_BASE ?? `https://${host}`, appID = process.env.APP_ID;
const box = `${base}/v1/box/${randomBytes(16).toString("hex")}`, parcel = randomBytes(20_000);
// The app's own name: Cloudflare turns callers away that look like a bare library.
const name = { "User-Agent": "Binisoft-Circle/1" }, token = () => ({ Authorization: `Bearer ${randomBytes(32).toString("hex")}`, ...name });
const mine = token(), signal = () => AbortSignal.timeout(20_000);
const call = (method, headers = {}, body) => fetch(box, { method, body, headers: { ...mine, ...headers }, redirect: "error", signal: signal() });

// A new address needs a few minutes until everybody knows it.
const until = Date.now() + Number(process.env.RELAY_WAIT ?? 600) * 1000;
for (;;) {
  const status = await fetch(`${base}/i`, { headers: name, signal: signal() }).then((answer) => answer.status, () => 0);
  if (status === 200) break;
  if (Date.now() > until) { console.log(`::error title=Relay::${host} doesn't answer (HTTP ${status}).`); process.exit(1); }
  await new Promise((done) => setTimeout(done, 10_000));
}

try {
  assert.equal((await call("GET")).status, 404, "an empty box");
  const put = await call("PUT", { "If-None-Match": "*" }, parcel);
  assert.equal(put.status, 204, "the first parcel");
  assert.equal((await call("PUT", { "If-None-Match": "*" }, "late")).status, 412, "a second answer to an invitation");
  const got = await call("GET"), tag = got.headers.get("etag");
  assert.equal(got.status, 200);
  assert.deepEqual(Buffer.from(await got.arrayBuffer()), parcel, "every byte comes back");
  assert.equal(tag, put.headers.get("etag"), "the tag comes back as it is");
  assert.equal((await call("GET", { "If-None-Match": tag })).status, 304, "nothing new");
  assert.equal((await call("GET", token())).status, 404, "somebody else");
  assert.equal((await call("PUT", {}, Buffer.alloc(65_536, 1))).status, 204, "the largest parcel");
  assert.equal((await call("PUT", {}, Buffer.alloc(65_537, 1))).status, 413, "too large");
} finally {
  assert.equal((await call("DELETE")).status, 204, "tidying up");
}
assert.equal((await call("GET")).status, 404, "gone");

if (appID) {
  const links = await fetch(`${base}/.well-known/apple-app-site-association`, { headers: name, redirect: "error", signal: signal() });
  assert.equal(links.status, 200);
  assert.match(links.headers.get("content-type"), /^application\/json/);
  assert.deepEqual((await links.json()).applinks.details[0].appIDs, [appID], "links belong to Hera");
}
console.log(`::notice title=Relay::${host} is online, and a parcel went there and back.`);
