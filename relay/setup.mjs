// Prepares the Cloudflare account for the relay: finds the account, makes the workers.dev address and the database in the EU once,
// and writes the database's ID into wrangler.jsonc of this checkout. Running it again changes nothing.
//
//   CLOUDFLARE_API_TOKEN   Workers Scripts: Edit, D1: Edit, Account Settings: Read
//
// The logs of this repository are public, and a new account is named after its owner's e-mail. So nothing about the account is printed.
import { appendFileSync, readFileSync, writeFileSync } from "node:fs";

const API = process.env.CLOUDFLARE_API_BASE ?? "https://api.cloudflare.com/client/v4";
const NAMES = ["binisoft", "binisoft-at", "binisoft-apps", "binisoft-relay", "binisoft-hera"], NAME = "hera-relay";
const config = new URL(process.env.RELAY_CONFIG ?? "./wrangler.jsonc", import.meta.url);

const stop = (text) => { console.log(`::error title=Relay::${text} Nothing was put online.`); process.exit(1); };
const hide = (text) => process.env.GITHUB_ACTIONS && text && console.log(`::add-mask::${text}`);

async function call(method, path, body) {
  const answer = await fetch(API + path, {
    method, body: body && JSON.stringify(body), signal: AbortSignal.timeout(30_000),
    headers: { Authorization: `Bearer ${process.env.CLOUDFLARE_API_TOKEN}`, "Content-Type": "application/json" },
  }).catch(() => stop("Cloudflare didn't answer."));
  const { success = false, result = null, errors = [] } = await answer.json().catch(() => ({}));
  return { done: answer.ok && success, status: answer.status, result, code: errors[0]?.code };
}
/** What must work. The message names the permission, never the account. */
async function need(what, ...request) {
  const answer = await call(...request);
  if (!answer.done) stop(`${what} didn't work (HTTP ${answer.status}, code ${answer.code ?? "none"}). Does the token have Workers Scripts: Edit, D1: Edit and Account Settings: Read?`);
  return answer.result;
}

if (!process.env.CLOUDFLARE_API_TOKEN) stop("The repository secret CLOUDFLARE_API_TOKEN is missing.");

const accounts = await need("Finding the account", "GET", "/accounts?per_page=50");
accounts.forEach(({ id, name }) => { hide(id); hide(name); });
if (accounts.length !== 1) stop(`The token sees ${accounts.length} accounts. It has to be made for exactly one.`);
const account = `/accounts/${accounts[0].id}`;

let subdomain = (await call("GET", `${account}/workers/subdomain`)).result?.subdomain, last;
// Cloudflare likes to make it from the owner's e-mail, and it would stand in every invitation. So only words that say nothing about a person
// are taken, and any other name isn't even printed.
const isHarmless = (name) => /^(binisoft|hera)(-(binisoft|hera|at|app|apps|relay|health|\d{1,2}))*$/.test(name);
if (subdomain && !isHarmless(subdomain)) stop("The account's workers.dev address has a name of its own. It would be public in every invitation, and it's often made from the e-mail. Change it at Cloudflare: Workers & Pages, Your subdomain, Change, for example to binisoft-relay or binisoft-apps-2. Then start again.");
for (const name of subdomain ? [] : NAMES) {
  last = await call("PUT", `${account}/workers/subdomain`, { subdomain: name });
  subdomain = last.result?.subdomain;
  if (subdomain) break;
}
if (!subdomain) stop(`The account has no workers.dev address, and none could be made (HTTP ${last.status}, code ${last.code ?? "none"}). Is its e-mail confirmed, and does the token have Workers Scripts: Edit? If so, choose a name at Cloudflare under Workers & Pages, for example binisoft-apps-2.`);

const find = async () => (await need("Looking for the database", "GET", `${account}/d1/database?name=${NAME}&per_page=50`)).find((one) => one.name === NAME);
const database = await find() ?? await need("Making the database", "POST", `${account}/d1/database`, { name: NAME, jurisdiction: "eu" });
// The privacy text promises the EU, and the place can't be changed afterwards.
const { jurisdiction } = await need("Reading the database", "GET", `${account}/d1/database/${database.uuid}`);
if (jurisdiction !== "eu") stop(`The database ${NAME} isn't bound to the EU. Delete it at Cloudflare, then start again.`);

const text = readFileSync(config, "utf8"), empty = '"database_id": ""';
if (!text.includes(empty)) stop("wrangler.jsonc has no empty database_id.");
writeFileSync(config, text.replace(empty, `"database_id": "${database.uuid}"`));

const host = `${NAME}.${subdomain}.workers.dev`;
if (process.env.GITHUB_ENV) appendFileSync(process.env.GITHUB_ENV, `CLOUDFLARE_ACCOUNT_ID=${accounts[0].id}\nRELAY_HOST=${host}\n`);
console.log(`Ready for ${host}, database in the EU.`);
