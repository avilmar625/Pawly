import assert from "node:assert/strict";
import { unstable_readConfig as readConfig } from "wrangler";

const env = process.argv[2];
assert.ok(["staging", "production"].includes(env), "Choose staging or production");
const config = readConfig({config:"wrangler.toml",env});
const {FIREBASE_PROJECT_ID:id, FIREBASE_PROJECT_NUMBER:number, APP_CHECK_APP_IDS:ids, APP_CHECK_MODE:mode} = config.vars;
assert.match(id,/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/);
assert.match(number,/^[0-9]+$/);
const production = env === "production";
assert.equal(id === "pawly-83dca",production,"Firebase project/environment mismatch");
assert.equal(number === "87732467956",production,"Firebase number/environment mismatch");
assert.equal(config.name,production ? "pawly-api" : "pawly-api-staging");
assert.ok(production ? ["enforce","monitor"].includes(mode) : mode === "enforce");
const registered = String(ids ?? "").split(",").map(id=>id.trim());
assert.ok(registered.length && registered.every(id=>new RegExp("^1:"+number+":(android|ios):[a-zA-Z0-9]+$").test(id)),
  "Set APP_CHECK_APP_IDS to the registered Firebase App IDs for this environment");
console.log("Worker environment matches its Firebase project and registered apps.");
