"use strict";
const test = require("node:test"), assert = require("node:assert"), fs = require("fs"), os = require("os"), path = require("path");
const KB = require("../../server/keybox.js");

test("keybox: versiegeln/entsiegeln, env-Vorrang, falscher Server-Schlüssel", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "kb-")), kb = KB.init(dir);
  assert.strictEqual(KB.init(dir).fp, kb.fp, "Schlüsselpaar bleibt über Neustarts gleich");
  assert.strictEqual(fs.statSync(path.join(dir, "keybox.pem")).mode & 0o777, 0o600);
  const box = KB.seal(kb.pub, { ETORO_API_KEY: "a1-geheim-wert", ETORO_USER_KEY: "u1-geheim-wert", OTHER: "x" });
  assert.ok(!JSON.stringify(box).includes("u1-geheim-wert") && !JSON.stringify(box).includes("OTHER"));
  const f = path.join(dir, "s.json"); fs.writeFileSync(f, JSON.stringify(box));
  const env = { ETORO_API_KEY: "fromEnv" }, st = KB.load(kb, f, env);
  assert.deepStrictEqual(st.loaded, ["ETORO_USER_KEY"]); assert.strictEqual(env.ETORO_API_KEY, "fromEnv"); assert.strictEqual(env.ETORO_USER_KEY, "u1-geheim-wert"); assert.strictEqual(env.OTHER, undefined);
  const other = KB.init(fs.mkdtempSync(path.join(os.tmpdir(), "kb-"))), env2 = {};
  assert.match(KB.load(other, f, env2).error, /anderen Server-Schlüssel/); assert.deepStrictEqual(env2, {});
  assert.strictEqual(KB.load(kb, path.join(dir, "fehlt.json"), {}).present, false);
  assert.throws(() => KB.seal(kb.pub, { ETORO_API_KEY: "a" }));
});
