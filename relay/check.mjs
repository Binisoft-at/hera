// Tries the relay that is online, the way two phones use it, with two boxes nobody else can know. One is empty again afterwards, the one
// with the answer keeps a single byte until it runs out. 10 PUTs, so it can run twice in a minute.
//   RELAY_HOST=hera-relay.example.workers.dev node check.mjs
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";

const host = process.env.RELAY_HOST, base = process.env.RELAY_BASE ?? `https://${host}`, appID = process.env.APP_ID;
const box = () => `${base}/v1/box/${randomBytes(16).toString("hex")}`, invitation = box(), numbers = box(), parcel = randomBytes(20_000);
// The app's own name: Cloudflare turns callers away that look like a bare library.
const name = { "User-Agent": "Binisoft-Circle/1" }, token = () => ({ Authorization: `Bearer ${randomBytes(32).toString("hex")}`, ...name });
const mine = token(), signal = () => AbortSignal.timeout(20_000);
const call = (box, method, headers = {}, body) => fetch(box, { method, body, headers: { ...mine, ...headers }, redirect: "error", signal: signal() });

// A new address needs a few minutes until everybody knows it. Whoever asked too early may be told "no such name" for half an hour.
const until = Date.now() + Number(process.env.RELAY_WAIT ?? 2400) * 1000;
for (;;) {
  const status = await fetch(`${base}/i`, { headers: name, signal: signal() }).then((answer) => answer.status, () => 0);
  if (status === 200) break;
  if (Date.now() > until) { console.log(`::error title=Relay::${host} is uploaded but doesn't answer yet (HTTP ${status}). A new address can take a while: start this again in an hour.`); process.exit(1); }
  await new Promise((done) => setTimeout(done, 10_000));
}

try {
  const first = { "If-None-Match": "*" };
  assert.equal((await call(invitation, "GET")).status, 404, "an empty box");
  const put = await call(invitation, "PUT", first, parcel);
  assert.equal(put.status, 204, "the first answer to an invitation");
  assert.equal((await call(invitation, "PUT", first, "late")).status, 412, "a second answer to an invitation");
  assert.equal((await call(invitation, "PUT", {}, randomBytes(100))).status, 404, "replacing the first answer");
  assert.equal((await call(invitation, "DELETE")).status, 204);
  const got = await call(invitation, "GET"), tag = got.headers.get("etag");
  assert.equal(got.status, 200, "the first answer stays");
  assert.deepEqual(Buffer.from(await got.arrayBuffer()), parcel, "every byte comes back");
  assert.equal(tag, put.headers.get("etag"), "the tag comes back as it is");
  assert.equal((await call(invitation, "GET", { "If-None-Match": tag })).status, 304, "nothing new");
  assert.equal((await call(invitation, "GET", token())).status, 404, "somebody else");
  assert.equal((await call(invitation, "PUT", {}, Buffer.alloc(13))).status, 204, "closing the invitation");
  const largest = await call(numbers, "PUT", { "Hera-After": "none" }, Buffer.alloc(65_536, 1));
  assert.equal(largest.status, 204, "the largest parcel");
  assert.equal((await call(numbers, "PUT", { "Hera-After": "none" }, "late")).status, 412, "a parcel that thinks the box is empty");
  const seen = (await call(numbers, "GET")).headers.get("etag");
  assert.equal((await call(numbers, "PUT", { "Hera-After": seen }, "next")).status, 204, "the next one, by whoever has seen the last");
  assert.equal((await call(numbers, "PUT", { "Hera-After": seen }, "late")).status, 412, "the next one, by whoever hasn't");
  assert.equal((await call(numbers, "PUT", {}, Buffer.alloc(65_537, 1))).status, 413, "too large");
} finally {
  assert.equal((await call(invitation, "PUT", {}, Buffer.alloc(1))).status, 204, "leaving one byte");
  assert.equal((await call(numbers, "DELETE")).status, 204, "tidying up");
}
assert.equal((await call(numbers, "GET")).status, 404, "gone");

if (appID) {
  const links = await fetch(`${base}/.well-known/apple-app-site-association`, { headers: name, redirect: "error", signal: signal() });
  assert.equal(links.status, 200);
  assert.match(links.headers.get("content-type"), /^application\/json/);
  assert.deepEqual((await links.json()).applinks.details[0].appIDs, [appID], "links belong to Hera");
}
console.log(`::notice title=Relay::${host} is online, and a parcel went there and back.`);
