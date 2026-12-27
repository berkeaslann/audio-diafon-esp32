// First run: creates the shared key, the server settings and the board's config.h. Never touches existing files, never prints secrets.
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const dataDir = process.env.DIAFON_DATA || path.join(__dirname, "data"), sketch = path.join(__dirname, "..", "firmware", "diafon");
const create = (file, content) => { if (fs.existsSync(file)) return console.log("exists ", file); fs.writeFileSync(file, content, { mode: 0o600 }); console.log("created", file); };
fs.mkdirSync(dataDir, { recursive: true, mode: 0o700 });
create(path.join(dataDir, "key"), crypto.randomBytes(24).toString("hex") + "\n");
create(path.join(dataDir, "settings.json"), fs.readFileSync(path.join(__dirname, "settings.example.json"), "utf8"));
const key = fs.readFileSync(path.join(dataDir, "key"), "utf8").trim();
if (fs.existsSync(sketch)) create(path.join(sketch, "config.h"), fs.readFileSync(path.join(sketch, "config.example.h"), "utf8")
  .replace("long-random-key", key).replace("long-random-password", crypto.randomBytes(12).toString("hex")).replace(/^\/\/ Copy this.*\n\/\/ "npm.*\n/m, "// Secret: not in git.\n"));
console.log("\nNext: your flat code (flat) in settings.json, your Wi-Fi details and the server address in config.h.");
