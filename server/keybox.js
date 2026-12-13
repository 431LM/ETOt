/* Versiegelte Server-Schlüssel (eToro) – ohne SSH auf den Server bringen, ohne Klartext im öffentlichen Repository.
 *
 * Ablauf:
 *  1. Der Worker erzeugt beim ersten Start ein RSA-Schlüsselpaar in TOI_DATA/keybox.pem (nur der Server kennt den
 *     privaten Teil) und zeigt den öffentlichen Teil unter /api/etoro → keybox.pub.
 *  2. Die Schlüssel werden mit diesem öffentlichen Teil versiegelt (RSA-OAEP-SHA256 + AES-256-GCM):
 *       ETORO_API_KEY=… ETORO_USER_KEY=… node server/keybox.js seal <pub.pem> > server/etoro-keys.sealed.json
 *     Die Datei ist ohne den privaten Server-Schlüssel wertlos und darf ins Repository.
 *  3. Beim Start entsiegelt der Worker die Datei und setzt nur ETORO_API_KEY / ETORO_USER_KEY.
 *     Werte aus /etc/toi/env haben immer Vorrang.
 */
"use strict";
const fs = require("fs"), path = require("path"), crypto = require("crypto");

const ALLOWED = ["ETORO_API_KEY", "ETORO_USER_KEY"];
const fpOf = (pubPem) => crypto.createHash("sha256").update(crypto.createPublicKey(pubPem).export({ type: "spki", format: "der" })).digest("hex").slice(0, 16);

/** Schlüsselpaar laden oder anlegen (Datei 0600). */
function init(dir) {
  const file = path.join(dir, "keybox.pem");
  let priv;
  try { priv = fs.readFileSync(file, "utf8"); crypto.createPrivateKey(priv); }
  catch (e) {
    priv = crypto.generateKeyPairSync("rsa", { modulusLength: 3072 }).privateKey.export({ type: "pkcs8", format: "pem" });
    fs.writeFileSync(file, priv, { mode: 0o600 });
  }
  const pub = crypto.createPublicKey(priv).export({ type: "spki", format: "pem" });
  return { priv, pub, fp: fpOf(pub) };
}

function seal(pubPem, secrets) {
  const data = {}; for (const k of ALLOWED) if (secrets[k]) data[k] = String(secrets[k]).trim();
  if (Object.keys(data).length !== ALLOWED.length) throw new Error("keybox: beide Schlüssel nötig (" + ALLOWED.join(", ") + ")");
  const key = crypto.randomBytes(32), iv = crypto.randomBytes(12), c = crypto.createCipheriv("aes-256-gcm", key, iv);
  const ct = Buffer.concat([c.update(JSON.stringify(data), "utf8"), c.final()]);
  const ek = crypto.publicEncrypt({ key: pubPem, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: "sha256" }, key);
  return { v: 1, alg: "RSA-OAEP-256+A256GCM", fp: fpOf(pubPem), ek: ek.toString("base64"), iv: iv.toString("base64"), tag: c.getAuthTag().toString("base64"), ct: ct.toString("base64") };
}

function unseal(privPem, box) {
  const key = crypto.privateDecrypt({ key: privPem, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: "sha256" }, Buffer.from(box.ek, "base64"));
  const d = crypto.createDecipheriv("aes-256-gcm", key, Buffer.from(box.iv, "base64")); d.setAuthTag(Buffer.from(box.tag, "base64"));
  return JSON.parse(Buffer.concat([d.update(Buffer.from(box.ct, "base64")), d.final()]).toString("utf8"));
}

/** Versiegelte Datei öffnen und fehlende erlaubte Variablen in env setzen. Gibt einen Status ohne Werte zurück. */
function load(kb, file, env = process.env) {
  const st = { file: path.basename(file), present: false, loaded: [], error: null };
  let box; try { box = JSON.parse(fs.readFileSync(file, "utf8")); st.present = true; } catch (e) { return st; }
  try {
    if (box.fp !== kb.fp) throw new Error(`für anderen Server-Schlüssel versiegelt (${box.fp} ≠ ${kb.fp})`);
    const data = unseal(kb.priv, box);
    for (const k of ALLOWED) if (data[k] && !env[k]) { env[k] = data[k]; st.loaded.push(k); }
  } catch (e) { st.error = "keybox: " + (e.message || e); }
  return st;
}

module.exports = { init, seal, unseal, load, fpOf, ALLOWED };

if (require.main === module && process.argv[2] === "seal") {
  const pub = fs.readFileSync(process.argv[3], "utf8");
  process.stdout.write(JSON.stringify(seal(pub, process.env), null, 1) + "\n");
}
