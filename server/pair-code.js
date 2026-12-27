// One-time pairing code for a new phone or computer, valid for 10 minutes.
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const file = path.join(process.env.DIAFON_DATA || path.join(__dirname, "data"), "codes.json");
const code = String(crypto.randomInt(0, 1e6)).padStart(6, "0");
let codes = []; try { codes = JSON.parse(fs.readFileSync(file, "utf8")).filter((c) => c.expiresAt > Date.now()); } catch {}
fs.writeFileSync(file, JSON.stringify([...codes, { code, expiresAt: Date.now() + 10 * 60_000, left: 5 }]), { mode: 0o600 });
console.log(`Kod: ${code}  (10 dakika, tek kullanım)`);
