import { test, before, after, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { readFileSync } from "node:fs";
import { Miniflare } from "miniflare";

const script = readFileSync(new URL("../src/index.js", import.meta.url), "utf8"), schema = readFileSync(new URL("../migrations/0001_box.sql", import.meta.url), "utf8");
const ID = "ab".repeat(16), TOKEN = "cd".repeat(32), OTHER = "ef".repeat(32);
let relay, db;

before(async () => {
  relay = new Miniflare({ workers: [{ config: {
    name: "relay", compatibilityDate: "2026-12-01",
    manifest: { mainModule: "index.js", modules: { "index.js": { type: "esm", contents: script } } },
    env: { DB: { type: "d1", id: "relay" }, LIMIT: { type: "rate-limit", namespace: "1", simple: { limit: 60, period: 60 } },
      APP_ID: { type: "text", value: "TEAM123456.at.binisoft.hera" }, APP_LINK: { type: "text", value: "https://example.org/hera" } },
  } }] });
  db = await relay.getD1Database("DB");
  await db.prepare(schema.replace(/--.*$/gm, "")).run();
});
beforeEach(() => db.prepare("DELETE FROM box").run());
after(() => relay.dispose());

let caller = 0;
const call = (method, { id = ID, token = TOKEN, body, headers = {}, ip = `10.0.0.${++caller}` } = {}) =>
  relay.dispatchFetch(`https://relay.test/v1/box/${id}`, { method, body, headers: { ...(token && { Authorization: `Bearer ${token}` }), "CF-Connecting-IP": ip, ...headers } });
const text = (bytes) => new TextDecoder().decode(bytes);

test("a parcel can be stored, read, replaced and deleted", async () => {
  assert.equal((await call("GET")).status, 404);
  assert.equal((await call("PUT", { body: "one" })).status, 204);
  assert.equal((await call("PUT", { body: "two" })).status, 204);
  const answer = await call("GET");
  assert.equal(answer.status, 200);
  assert.equal(text(await answer.arrayBuffer()), "two");
  assert.equal(answer.headers.get("cache-control"), "no-store");
  assert.equal((await db.prepare("SELECT count(*) AS n FROM box").first()).n, 1);
  assert.equal((await call("DELETE")).status, 204);
  assert.equal((await call("GET")).status, 404);
});

test("every byte comes back unchanged, up to 64 KB and not more", async () => {
  const body = Uint8Array.from({ length: 65_536 }, (_, i) => i % 256);
  assert.equal((await call("PUT", { body })).status, 204);
  assert.deepEqual(new Uint8Array(await (await call("GET")).arrayBuffer()), body);
  assert.equal((await call("PUT", { body: new Uint8Array(65_537) })).status, 413);
  assert.equal((await call("PUT", { body: "" })).status, 413);
});

test("without the right token a box looks empty and stays as it is", async () => {
  await call("PUT", { body: "mine" });
  assert.equal((await call("GET", { token: OTHER })).status, 404);
  assert.equal((await call("PUT", { token: OTHER, body: "theirs" })).status, 404);
  assert.equal((await call("DELETE", { token: OTHER })).status, 204);
  assert.equal(text(await (await call("GET")).arrayBuffer()), "mine");
  assert.equal((await call("GET", { token: null })).status, 401);
});

test("only the first answer to an invitation is taken", async () => {
  const first = { "If-None-Match": "*" };
  assert.equal((await call("PUT", { body: "Jonas", headers: first })).status, 204);
  assert.equal((await call("PUT", { body: "Mallory", headers: first })).status, 412);
  assert.equal(text(await (await call("GET")).arrayBuffer()), "Jonas");
});

test("nothing new costs no download", async () => {
  const tag = (await call("PUT", { body: "one" })).headers.get("etag");
  assert.equal((await call("GET", { headers: { "If-None-Match": tag } })).status, 304);
  await call("PUT", { body: "two" });
  assert.equal((await call("GET", { headers: { "If-None-Match": tag } })).status, 200);
});

test("after 30 days without news a parcel is gone", async () => {
  await call("PUT", { body: "old" });
  const left = (await db.prepare("SELECT until FROM box").first()).until - Date.now() / 1000;
  assert.ok(Math.abs(left - 30 * 86_400) < 5);
  await db.prepare("UPDATE box SET until = 1").run();
  assert.equal((await call("GET")).status, 404);
  await (await relay.getWorker()).scheduled({ cron: "23 3 * * *" });
  assert.equal((await db.prepare("SELECT count(*) AS n FROM box").first()).n, 0);
});

test("the database knows neither the token nor who called", async () => {
  await call("PUT", { body: "x", ip: "203.0.113.7" });
  const row = await db.prepare("SELECT hex(id) AS id, hex(lock) AS lock, hex(body) AS body, tag, until FROM box").first();
  assert.deepEqual(Object.keys(await db.prepare("SELECT * FROM box").first()), ["id", "lock", "body", "tag", "until"]);
  assert.ok(!JSON.stringify(row).toLowerCase().includes(TOKEN) && !JSON.stringify(row).includes("203.0.113"));
});

test("too many requests are turned away", async () => {
  const all = [];
  for (let i = 0; i < 70; i++) all.push((await call("GET", { ip: "198.51.100.1" })).status);
  assert.ok(all.includes(429));
  assert.equal((await call("GET", { ip: "198.51.100.2" })).status, 404);
});

test("strange addresses and methods", async () => {
  for (const path of ["/", "/v1/box/", "/v1/box/xyz", `/v1/box/${ID}/more`, `/v1/box/${ID.toUpperCase()}`]) assert.equal((await relay.dispatchFetch("https://relay.test" + path)).status, 404);
  assert.equal((await call("POST", { body: "x" })).status, 405);
});

test("links belong to Hera, and the page keeps the secret in the browser", async () => {
  const list = await (await relay.dispatchFetch("https://relay.test/.well-known/apple-app-site-association")).json();
  assert.deepEqual(list.applinks.details[0].appIDs, ["TEAM123456.at.binisoft.hera"]);
  const page = await relay.dispatchFetch("https://relay.test/i"), html = await page.text();
  assert.match(page.headers.get("content-security-policy"), /default-src 'none'.*script-src 'sha256-/);
  assert.equal(page.headers.get("referrer-policy"), "no-referrer");
  assert.ok(html.includes("hera://circle/") && html.includes("https://example.org/hera"));
});

test("the check for the relay that is online passes", async () => {
  const address = await relay.ready, script = new URL("../check.mjs", import.meta.url).pathname;
  const env = { PATH: process.env.PATH, RELAY_HOST: "relay.test", RELAY_BASE: address.origin, RELAY_WAIT: "1", APP_ID: "TEAM123456.at.binisoft.hera" };
  const { code, out } = await new Promise((done) => execFile(process.execPath, [script], { env }, (error, out, err) => done({ code: error?.code ?? 0, out: out + err })));
  assert.equal(code, 0, out);
  assert.match(out, /relay\.test is online/);
  assert.equal((await db.prepare("SELECT count(*) AS n FROM box").first()).n, 0);
});
