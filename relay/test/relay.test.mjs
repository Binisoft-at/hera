import { test, before, after, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { Miniflare } from "miniflare";

const script = readFileSync(new URL("../src/index.js", import.meta.url), "utf8"), schema = readFileSync(new URL("../migrations/0001_box.sql", import.meta.url), "utf8");
const ID = "ab".repeat(16), TOKEN = "cd".repeat(32), OTHER = "ef".repeat(32);
// The limits as they go online.
const { ratelimits } = JSON.parse(readFileSync(new URL("../wrangler.jsonc", import.meta.url), "utf8").replace(/^\s*\/\/.*$/gm, ""));
const limits = Object.fromEntries(ratelimits.map(({ name, namespace_id: namespace, simple }) => [name, { type: "rate-limit", namespace, simple }]));
let relay, db;

const start = (texts) => new Miniflare({ workers: [{ config: {
  name: "relay", compatibilityDate: "2026-12-01",
  manifest: { mainModule: "index.js", modules: { "index.js": { type: "esm", contents: script } } },
  env: { DB: { type: "d1", id: "relay" }, ...limits, ...Object.fromEntries(Object.entries(texts).map(([name, value]) => [name, { type: "text", value }])) },
} }] });

before(async () => {
  relay = start({ APP_ID: "TEAM123456.at.binisoft.hera", APP_LINK: "https://example.org/hera" });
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
  assert.equal(answer.headers.get("cache-control"), "no-store, no-transform");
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

test("whoever has the invitation link can't put another answer in the place of the first one", async () => {
  const first = { "If-None-Match": "*" }, other = "\0" + "M".repeat(13);
  await call("PUT", { body: "Jonas", headers: first });
  assert.equal((await call("PUT", { body: other })).status, 404, "replacing it");
  assert.equal((await call("DELETE")).status, 204);
  assert.equal((await call("PUT", { body: other, headers: first })).status, 412, "deleting it and answering again");
  assert.equal((await call("PUT", { body: other })).status, 404, "deleting it and replacing it");
  assert.equal(text(await (await call("GET")).arrayBuffer()), "Jonas");
});

test("the inviter can close an answered invitation, and it stays closed", async () => {
  const first = { "If-None-Match": "*" };
  for (const closing of ["\0", "\0" + "J".repeat(12)]) {
    const tag = (await call("PUT", { body: "Jonas has said yes", headers: first })).headers.get("etag");
    assert.equal((await call("PUT", { body: closing, token: OTHER })).status, 404);
    assert.equal((await call("PUT", { body: closing })).status, 204);
    const now = await call("GET", { headers: { "If-None-Match": tag } });
    assert.equal(now.status, 200, "whoever waits sees that something is new");
    assert.equal(text(await now.arrayBuffer()), closing);
    assert.equal((await call("DELETE")).status, 204);
    assert.equal((await call("PUT", { body: "Mallory", headers: first })).status, 412);
    assert.equal((await call("PUT", { body: "Mallory, who is late" })).status, 404);
    assert.equal(text(await (await call("GET")).arrayBuffer()), closing);
    await db.prepare("DELETE FROM box").run();
  }
});

test("a parcel goes only where its sender has looked: nothing late covers what came after it", async () => {
  const put = (body, after, more = {}) => call("PUT", { body, headers: { "Hera-After": after }, ...more }), there = async () => text(await (await call("GET")).arrayBuffer());
  const one = await put("one", "none"), first = one.headers.get("etag");
  assert.equal(one.status, 204);
  assert.equal((await put("late", "none")).status, 412, "it isn't empty any more");
  assert.equal((await put("two", first)).status, 204);
  for (const after of [first, "none", '"something"']) assert.equal((await put("late", after)).status, 412);
  assert.equal(await there(), "two");
  const second = (await call("GET")).headers.get("etag");
  assert.equal((await put("theirs", second, { token: OTHER })).status, 412, "the wrong token looks the same");
  assert.equal((await put("three", `W/${second}`)).status, 204, "somebody on the way has made the tag a weak one");
  assert.equal(await there(), "three");
  assert.equal((await put("alone", second, { id: "01".repeat(16) })).status, 412, "nothing is there");
  assert.equal((await db.prepare("SELECT count(*) AS n FROM box").first()).n, 1);
});

test("with a look first, the answer to an invitation is as safe as without", async () => {
  await call("PUT", { body: "Jonas has said yes", headers: { "If-None-Match": "*" } });
  const tag = (await call("GET")).headers.get("etag");
  assert.equal((await call("PUT", { body: "Mallory, who is late", headers: { "Hera-After": tag } })).status, 412);
  assert.equal((await call("PUT", { body: "Mallory", headers: { "Hera-After": "none" } })).status, 412);
  assert.equal((await call("PUT", { body: "\0", headers: { "Hera-After": tag } })).status, 204, "closing it");
  assert.equal((await call("PUT", { body: "Mallory, who is late" })).status, 404, "it stays the box of an invitation");
});

test("what has run out is no longer there, also before the daily job", async () => {
  for (const headers of [{ "Hera-After": "none" }, { "If-None-Match": "*" }, {}]) {
    await call("PUT", { body: "old, and long enough", headers: { "If-None-Match": "*" }, token: OTHER });
    const tag = (await call("GET", { token: OTHER })).headers.get("etag");
    await db.prepare("UPDATE box SET until = 1").run();
    assert.equal((await call("PUT", { body: "late", headers: { "Hera-After": tag }, token: OTHER })).status, 412);
    assert.equal((await call("PUT", { body: "new, and long enough", headers })).status, 204);
    assert.equal(text(await (await call("GET")).arrayBuffer()), "new, and long enough");
    assert.equal((await db.prepare("SELECT once FROM box").first()).once, headers["If-None-Match"] ? 1 : 0);
    await db.prepare("DELETE FROM box").run();
  }
});

test("nothing new costs no download", async () => {
  const tag = (await call("PUT", { body: "one" })).headers.get("etag");
  assert.equal((await call("GET", { headers: { "If-None-Match": tag } })).status, 304);
  assert.equal((await call("GET", { headers: { "If-None-Match": `W/${tag}` } })).status, 304);
  await call("PUT", { body: "two" });
  assert.equal((await call("GET", { headers: { "If-None-Match": tag } })).status, 200);
});

test("after 22 days without news a parcel is gone", async () => {
  await call("PUT", { body: "old" });
  const left = (await db.prepare("SELECT until FROM box").first()).until - Date.now() / 1000;
  assert.ok(Math.abs(left - 22 * 86_400) < 5);
  await db.prepare("UPDATE box SET until = 1").run();
  assert.equal((await call("GET")).status, 404);
  await (await relay.getWorker()).scheduled({ cron: "23 3 * * *" });
  assert.equal((await db.prepare("SELECT count(*) AS n FROM box").first()).n, 0);
});

test("the database knows neither the token nor who called", async () => {
  await call("PUT", { body: "x", ip: "203.0.113.7" });
  const row = await db.prepare("SELECT hex(id) AS id, hex(lock) AS lock, hex(body) AS body, tag, until FROM box").first();
  assert.deepEqual(Object.keys(await db.prepare("SELECT * FROM box").first()), ["id", "lock", "body", "tag", "until", "once"]);
  assert.ok(!JSON.stringify(row).toLowerCase().includes(TOKEN) && !JSON.stringify(row).includes("203.0.113"));
});

/** How many of these callers, one after the other, get through. */
const through = async (method, ips) => {
  let count = 0;
  for (const ip of ips) if ((await call(method, { ip, body: method === "PUT" ? "x" : undefined })).status !== 429) count++;
  return count;
};
const many = (count, ip) => Array.from({ length: count }, (_, i) => ip(i.toString(16)));
/** Miniflare starts to count again with every full minute, and that must not fall into a test. */
const early = async () => { const left = 60_000 - Date.now() % 60_000; if (left < 5_000) await new Promise((done) => setTimeout(done, left + 50)); };

test("too many requests are turned away, and storing sooner than the rest", async () => {
  await early();
  assert.equal(await through("GET", many(70, () => "198.51.100.1")), 60);
  assert.equal(await through("PUT", ["198.51.100.1"]), 0);
  assert.equal(await through("GET", ["198.51.100.2"]), 1);
  assert.equal(await through("PUT", many(30, () => "198.51.100.3")), 20);
  assert.equal(await through("GET", ["198.51.100.3"]), 1, "reading still works");
});

test("a whole IPv6 /64 counts as one caller, however it is written", async () => {
  await early();
  assert.equal(await through("PUT", many(30, (i) => `2001:db8:0:7::${i}`)), 20);
  assert.equal(await through("PUT", ["2001:db8:0:7:a:b:c:d", "2001:DB8::7:0:0:1:2", "2001:0db8:0000:0007::ff"]), 0);
  assert.equal(await through("PUT", ["2001:db8:0:8::1", "2001:db8::7", "2001:db8:7::1", "::1"]), 4, "the neighbours");
});

test("IPv4 written as IPv6 counts as IPv4, each address on its own", async () => {
  await early();
  assert.equal(await through("PUT", many(20, () => "203.0.113.200")), 20);
  assert.equal(await through("PUT", ["::ffff:203.0.113.200", "::ffff:cb00:71c8", "0:0:0:0:0:FFFF:203.0.113.200"]), 0);
  assert.equal(await through("PUT", ["::ffff:203.0.113.201", "203.0.113.202"]), 2);
});

test("strange addresses and methods", async () => {
  for (const path of ["/", "/v1/box/", "/v1/box/xyz", `/v1/box/${ID}/more`, `/v1/box/${ID.toUpperCase()}`]) assert.equal((await relay.dispatchFetch("https://relay.test" + path)).status, 404);
  assert.equal((await call("POST", { body: "x" })).status, 405);
});

const read = async (from, language) => {
  const page = await from.dispatchFetch("https://relay.test/i", { headers: language ? { "Accept-Language": language } : {} });
  return { page, html: await page.text() };
};

test("links belong to Hera, and the page keeps the secret in the browser", async () => {
  const list = await (await relay.dispatchFetch("https://relay.test/.well-known/apple-app-site-association")).json();
  assert.deepEqual(list.applinks.details[0].appIDs, ["TEAM123456.at.binisoft.hera"]);
  const { page, html } = await read(relay);
  assert.match(page.headers.get("content-security-policy"), /default-src 'none'.*script-src 'sha256-/);
  // The browser runs the script only if the hash is the one of exactly this text.
  const sum = createHash("sha256").update(html.match(/<script>(.*?)<\/script>/s)[1]).digest("base64");
  assert.ok(page.headers.get("content-security-policy").includes(`'sha256-${sum}'`));
  assert.equal(page.headers.get("referrer-policy"), "no-referrer");
  assert.ok(html.includes("hera://circle/"));
});

test("the page says what to do with and without Hera, in the language of the phone", async () => {
  const without = start({ APP_ID: "", APP_LINK: "" });
  try {
    for (const [language, lang, words, get, ask] of [
      ["de-AT,de;q=0.9,en;q=0.8", "de", ["In Hera öffnen", "Dann aktualisiere Hera", "iPhone oder iPad", "auf diese Seite zurück"], "Hera laden", "Frag die Person"],
      ["en-US,en;q=0.9,de;q=0.8", "en", ["Open in Hera", "Then update Hera", "iPhone or iPad", "back to this page"], "Get Hera", "Ask the person"],
      [null, "en", ["Open in Hera"], "Get Hera", "Ask the person"]]) {
      const linked = (await read(relay, language)).html, plain = (await read(without, language)).html;
      for (const html of [linked, plain]) for (const word of [`<html lang="${lang}">`, ...words]) assert.ok(html.includes(word), word);
      assert.ok(linked.includes(`<a href="https://example.org/hera">${get}</a>`) && !linked.includes(ask));
      assert.ok(plain.includes(ask) && !plain.includes("<a "));
    }
  } finally { await without.dispose(); }
});

test("the check for the relay that is online passes, also twice within a minute", async () => {
  const address = await relay.ready, script = new URL("../check.mjs", import.meta.url).pathname;
  const env = { PATH: process.env.PATH, RELAY_HOST: "relay.test", RELAY_BASE: address.origin, RELAY_WAIT: "1", APP_ID: "TEAM123456.at.binisoft.hera" };
  for (const _ of [1, 2]) {
    const { code, out } = await new Promise((done) => execFile(process.execPath, [script], { env }, (error, out, err) => done({ code: error?.code ?? 0, out: out + err })));
    assert.equal(code, 0, out);
    assert.match(out, /relay\.test is online/);
  }
  const left = await db.prepare("SELECT length(body) AS size, once FROM box").all();
  assert.deepEqual(left.results, [{ size: 1, once: 1 }, { size: 1, once: 1 }], "one byte each");
});
