import { test } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { execFile } from "node:child_process";
import { copyFileSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const setup = new URL("../setup.mjs", import.meta.url).pathname, check = new URL("../check.mjs", import.meta.url).pathname;
const ACCOUNT = "0123456789abcdef0123456789abcdef", OWNER = "somebody@example.org's Account", DATABASE = "11111111-2222-3333-4444-555555555555";

const run = (script, env) => new Promise((done) => execFile(process.execPath, [script], { env: { PATH: process.env.PATH, ...env } },
  (error, out, err) => done({ code: error?.code ?? 0, out: out + err })));
const listen = (answer) => new Promise((done) => { const server = createServer(answer).listen(0, "127.0.0.1", () => done({ server, base: `http://127.0.0.1:${server.address().port}` })); });

/** A made-up Cloudflare that remembers what was made. */
async function start(state, env = {}) {
  const folder = mkdtempSync(join(tmpdir(), "relay-")), config = join(folder, "wrangler.jsonc"), asked = [];
  copyFileSync(new URL("../wrangler.jsonc", import.meta.url), config);
  writeFileSync(join(folder, "env"), "");
  const { server, base } = await listen(async (request, response) => {
    let body = "";
    for await (const part of request) body += part;
    asked.push(`${request.method} ${request.url} ${body}`);
    const [status, result, code] = reply(request, body && JSON.parse(body));
    response.writeHead(status).end(JSON.stringify({ success: status < 300, result, errors: code ? [{ code }] : [] }));
  });
  const reply = ({ method, url }, body) => {
    if (url.startsWith("/accounts?")) return state.accounts ? [200, state.accounts] : [403, null, 10000];
    if (url.endsWith("/workers/subdomain")) {
      if (method === "PUT") return state.taken?.includes(body.subdomain) ? [409, null, 10031] : [200, { subdomain: state.subdomain = body.subdomain }];
      return state.subdomain ? [200, { subdomain: state.subdomain }] : [404, null, 10007];
    }
    if (method === "POST") return [200, state.database = { name: body.name, uuid: DATABASE, jurisdiction: body.jurisdiction }];
    if (url.endsWith(DATABASE)) return [200, state.database];
    return [200, state.database ? [{ name: state.database.name, uuid: DATABASE }] : []];
  };
  const result = await run(setup, { CLOUDFLARE_API_TOKEN: "t", CLOUDFLARE_API_BASE: base, RELAY_CONFIG: pathToFileURL(config).href, GITHUB_ENV: join(folder, "env"), ...env });
  server.close();
  return { ...result, asked, config: readFileSync(config, "utf8"), env: readFileSync(join(folder, "env"), "utf8") };
}
const fresh = () => ({ accounts: [{ id: ACCOUNT, name: OWNER }] });

test("a new account gets an address and a database in the EU, once", async () => {
  const state = { ...fresh(), taken: ["binisoft"] }, first = await start(state);
  assert.equal(first.code, 0, first.out);
  assert.match(first.out, /Ready for hera-relay\.binisoft-at\.workers\.dev/);
  assert.deepEqual(state.database, { name: "hera-relay", uuid: DATABASE, jurisdiction: "eu" });
  assert.match(first.config, new RegExp(`"database_id": "${DATABASE}"`));
  assert.equal(first.env, `CLOUDFLARE_ACCOUNT_ID=${ACCOUNT}\nRELAY_HOST=hera-relay.binisoft-at.workers.dev\n`);
  const second = await start(state);
  assert.equal(second.code, 0, second.out);
  assert.deepEqual(second.asked.filter((line) => !line.startsWith("GET")), [], "nothing is made twice");
});

test("nothing about the account gets into the public log", async () => {
  const plain = await start(fresh());
  assert.ok(![ACCOUNT, "somebody", DATABASE].some((word) => plain.out.includes(word)), plain.out);
  // At GitHub the words are first named as secret; from then on GitHub itself takes them out.
  const hidden = await start(fresh(), { GITHUB_ACTIONS: "true" });
  assert.deepEqual(hidden.out.split("\n").slice(0, 2), [`::add-mask::${ACCOUNT}`, `::add-mask::${OWNER}`]);
});

test("whatever is missing stops it with a sentence", async () => {
  const cases = [[fresh(), { CLOUDFLARE_API_TOKEN: "" }, /CLOUDFLARE_API_TOKEN is missing/], [{}, {}, /HTTP 403, code 10000/],
    [{ accounts: [{ id: "a", name: "b" }, { id: "c", name: "d" }] }, {}, /exactly one/],
    ...["jane-doe", "binisoft-jane-doe", "herajane-doe", "binisoft-1990"].map((subdomain) => [{ ...fresh(), subdomain }, {}, /Your subdomain, Change/]),
    [{ ...fresh(), taken: ["binisoft", "binisoft-at", "binisoft-apps", "binisoft-relay", "binisoft-hera"] }, {}, /no workers\.dev address/],
    [{ ...fresh(), subdomain: "binisoft", database: { name: "hera-relay", uuid: DATABASE } }, {}, /isn't bound to the EU/]];
  for (const [state, env, words] of cases) {
    const { code, out, env: written } = await start(state, env);
    assert.equal(code, 1);
    assert.match(out, words);
    assert.match(out, /Nothing was put online/);
    assert.ok(!/jane-doe|1990/.test(out), "the name itself stays out of the public log");
    assert.equal(written, "");
  }
});

test("a name chosen by hand from harmless words is taken as it is", async () => {
  for (const subdomain of ["binisoft-relay", "binisoft-apps-2", "hera-health"]) {
    const { code, out } = await start({ ...fresh(), subdomain });
    assert.equal(code, 0, out);
    assert.ok(out.includes(`Ready for hera-relay.${subdomain}.workers.dev`), out);
  }
});

test("the check notices a relay that changes what it was given", async () => {
  const { server, base } = await listen((request, response) => response.writeHead(request.url === "/i" ? 200 : request.method === "GET" ? 404 : 204).end());
  const { code, out } = await run(check, { RELAY_HOST: "relay.test", RELAY_BASE: base, RELAY_WAIT: "1" });
  server.close();
  assert.equal(code, 1);
  assert.match(out, /a second answer to an invitation/);
});
