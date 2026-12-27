// The server side of the iPhone app: fake Apple (h2c) + fake HA + fake ESP32. Never touches a real phone or door. node test/app.test.js
const http = require("http"), http2 = require("http2"), crypto = require("crypto"), fs = require("fs"), os = require("os"), path = require("path"), express = require("express");
const P = +process.env.TPORT || 3131, wait = (ms) => new Promise((r) => setTimeout(r, ms)), dataDir = fs.mkdtempSync(path.join(os.tmpdir(), "diafon-app-"));
const { privateKey, publicKey } = crypto.generateKeyPairSync("ec", { namedCurve: "P-256" });
fs.writeFileSync(path.join(dataDir, "key"), "test-key\n"); fs.writeFileSync(path.join(dataDir, "apns.p8"), privateKey.export({ type: "pkcs8", format: "pem" }));
fs.writeFileSync(path.join(dataDir, "settings.json"), JSON.stringify({ flat: "212", recipients: [{ name: "Ali iPhone", service: "mobile_app_ali" }, { name: "Ece iPhone", service: "mobile_app_ece" }], apns: { keyId: "KEYID12345", teamId: "TEAM123456", bundleId: "com.example.diafon" } }));
fs.writeFileSync(path.join(dataDir, "codes.json"), JSON.stringify([1, 2, 3].map((i) => ({ code: String(i).repeat(6), expiresAt: Date.now() + 6e5, left: 5 }))));
let ha = [], apple = [], pressed = [], answer = () => 200, signatureOk = true;
const A = http2.createServer(); A.on("stream", (s, h) => { let b = ""; s.on("data", (d) => (b += d)); s.on("end", () => {
  const [x, y, z] = h.authorization.slice(7).split("."), header = JSON.parse(Buffer.from(x, "base64url")), claims = JSON.parse(Buffer.from(y, "base64url"));
  signatureOk &&= crypto.verify("sha256", Buffer.from(x + "." + y), { key: publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(z, "base64url")) && header.kid === "KEYID12345" && claims.iss === "TEAM123456" && Math.abs(claims.iat - Date.now() / 1000) < 5;
  const k = { token: h[":path"].split("/").pop(), pushType: h["apns-push-type"], topic: h["apns-topic"], priority: h["apns-priority"], name: h["apns-collapse-id"], expires: +h["apns-expiration"], ...JSON.parse(b) }; apple.push(k);
  const c = answer(k); s.respond({ ":status": c === 200 ? 200 : c[0] }); s.end(c === 200 ? "" : JSON.stringify({ reason: c[1] })); }); }); A.listen(P + 5);
http.createServer((q, s) => { let b = ""; q.on("data", (c) => (b += c)); q.on("end", () => { if (q.url.startsWith("/api/stream")) return s.writeHead(200).write("\n"); if (q.url !== "/diafon") ha.push({ to: q.url.split("mobile_app_")[1], ...JSON.parse(b) }); s.end("{}"); }); }).listen(P + 1);
const esp = (g) => fetch(`http://127.0.0.1:${P}/api/diafon/esp`, { method: "POST", headers: { "Content-Type": "application/json", "X-Diafon-Key": "test-key" }, body: JSON.stringify(g) });
http.createServer((q, s) => { const a = new URL(q.url, "http://x").searchParams.get("a"); if (a) pressed.push(a); s.end("{}"); if (a === "key" || a === "both") setTimeout(() => esp({ message: "1=12124AUDIOAS24", ours: true }), 60); if (a === "answer") setTimeout(() => esp({ message: "C212", ours: true }), 60); }).listen(P + 2);
let audioConnections = 0; require("net").createServer((c) => { audioConnections++; c.on("error", () => {}); c.on("data", () => {}); }).listen(P + 4);
const axios = require("axios"); axios.interceptors.request.use((c) => { c.url = c.url.replace(/^http:\/\/127\.0\.0\.1\/(press|state)/, `http://127.0.0.1:${P + 2}/$1`); return c; });
const app = express(); app.use(express.json()); const y = `http://127.0.0.1:${P + 5}`;
require("../diafon")(app, { haUrl: `http://127.0.0.1:${P + 1}`, haToken: "x", dataDir, pageUrl: "http://t/", appleUrls: { production: y, sandbox: y }, limits: { audioPort: P + 4, audioIdle: 100, clean: false, ringInterval: 250, bellDuration: 2000, openTimeout: 700, testDelay: 80, testDuration: 3000, testGone: 300, talkTimeout: 300 } });
let passed = 0, failed = 0; const check = (name, ok, info = "") => { ok ? passed++ : failed++; console.log(ok ? "  ok   " : "  FAIL ", name, ok ? "" : typeof info === "string" ? info : JSON.stringify(info)); };
const reset = () => { ha = []; apple = []; pressed = []; }, B = "b".repeat(64), V = "a".repeat(64), K = "c".repeat(160), E = "d".repeat(160);
app.listen(P, "127.0.0.1", async () => {
  const J = (path, g, a) => fetch(`http://127.0.0.1:${P}/api/diafon/${path}`, { method: g ? "POST" : "GET", headers: { "Content-Type": "application/json", ...(a && { "X-Diafon-Device": a }) }, body: g && JSON.stringify(g) }).then(async (r) => ({ s: r.status, ...(await r.json().catch(() => ({}))) }));
  const getState = async (a) => { const k = new AbortController(), r = await fetch(`http://127.0.0.1:${P}/api/diafon/stream`, { headers: { "X-Diafon-Device": a }, signal: k.signal }), v = Buffer.from((await r.body.getReader().read()).value).toString(); k.abort(); return JSON.parse(v.slice(6)); };
  await esp({ heartbeat: true, powered: true });
  const page = (await J("pair", { name: "Ali iPhone", code: "111111" })).key, H = (await J("pair", { name: "Ali iPhone", code: "222222", type: "app" })).key, PC = (await J("pair", { name: "Ali PC", code: "333333" })).key;
  check("page and app side by side under one name", (await J("me", null, page)).s === 200 && (await J("me", null, H)).s === 200);
  check("test refused on a phone without tokens", (await J("test", {}, H)).s === 409);
  reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(80); check("goes through HA without the app", ha.length === 2 && !apple.length); await J("handling", {}, PC); await esp({ message: "C212" });
  check("unpaired device cannot register tokens", (await J("tokens", { alert: B })).s === 401);
  await J("tokens", { alert: B, environment: "production" }, H); await J("tokens", { voip: V, environment: "production" }, H); await J("tokens", { card: K, environment: "production" }, H);
  // bell
  reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(120); const id = (await getState(H)).call.id;
  const z = apple.find((x) => x.pushType === "alert"), k0 = apple.find((x) => x.pushType === "liveactivity");
  check("bell: app through Apple, Ece through HA, no doubles", apple.length === 2 && ha.length === 1 && ha[0].to === "ece", [apple, ha]);
  check("bell notification is correct", z.token === B && z.topic === "com.example.diafon" && z.aps.category === "BELL" && z.aps["interruption-level"] === "time-sensitive" && z.aps.sound === "bell.wav" && z.name === "bell-" + id && z.id === id && z.priority === "10" && z.expires > Date.now() / 1000 && z.aps.alert.title === "Kapı çalıyor", z);
  check("card is started", k0.token === K && k0.topic === "com.example.diafon.push-type.liveactivity" && k0.aps.event === "start" && k0.aps["attributes-type"] === "BellAttributes" && k0.aps.attributes.id === id && k0.aps["content-state"].phase === "ringing", k0);
  check("Apple signature is correct", signatureOk);
  check("card token is accepted", (await J("activity", { id, token: E }, H)).ended === undefined); reset(); await wait(300);
  check("repeat ring goes through the card only", apple.length === 1 && apple[0].token === E && apple[0].aps.event === "update" && apple[0].aps.alert.sound === "bell.wav", apple);
  reset(); await J("handling", { id }, H); await wait(80); check("handling shows on the card", apple.length === 1 && apple[0].aps["content-state"].phase === "handling" && !apple[0].aps.alert, apple);
  reset(); const r = await J("door", { id }, H); await wait(100); check("door opens, card ends", r.ok && pressed.join() === "key" && apple.length === 1 && apple[0].aps.event === "end" && apple[0].aps["content-state"].phase === "opened" && apple[0].aps["dismissal-date"] > Date.now() / 1000, [r, apple]);
  await esp({ message: "C212" }); await wait(50); reset(); check("old notification does not press again", (await J("door", { id }, H)).text.includes("zaten") && !pressed.length); check("card closes for a finished bell", (await J("activity", { id, token: E }, H)).ended === true);
  // security
  reset(); await esp({ message: "2129002AUDIOAS16" }); await wait(400); const g = (await getState(H)).call;
  check("security: a single call push", apple.length === 1 && apple[0].pushType === "voip" && apple[0].topic === "com.example.diafon.voip" && apple[0].id === g.id, apple);
  reset(); await esp({ message: "C212" }); await wait(80); check("missed call is silent", apple.length === 1 && apple[0].aps["interruption-level"] === "passive" && apple[0].aps.alert.title === "Cevaplanmadı" && !apple[0].aps.sound, apple);
  // test
  reset(); audioConnections = 0; check("test starts", (await J("test", { type: "bell" }, H)).ok); await wait(180); const d = (await getState(H)).call;
  check("test is visible only to the one who asked", d?.id.startsWith("TEST") && (await getState(PC)).call === null && apple.length === 2 && !ha.length, [d, apple.length]);
  const dk = await J("door", { id: d.id }, H); await wait(100); check("test does not open the door", dk.ok && !pressed.length && (await getState(H)).call.answer.kind === "door", dk);
  await J("test", { type: "security" }, H); await wait(180); const d2 = (await getState(H)).call; check("test call", apple.at(-1).pushType === "voip" && apple.at(-1).id === d2.id); await J("answer", {}, H);
  const aborter = new AbortController(), o = (await fetch(`http://127.0.0.1:${P}/api/diafon/audio`, { headers: { "X-Diafon-Device": H }, signal: aborter.signal })).body.getReader(); const tone = Buffer.alloc(9600); for (let i = 0; i < 4800; i++) tone.writeInt16LE(1234, i * 2);
  for (const last of ["", "?last=1"]) await fetch(`http://127.0.0.1:${P}/api/diafon/talk${last}`, { method: "POST", headers: { "X-Diafon-Device": H, "Content-Type": "application/octet-stream" }, body: last ? Buffer.alloc(0) : tone });
  let echoed = 0; for (const t = Date.now(); Date.now() - t < 700;) { const v = (await o.read()).value; for (let i = 0; i + 1 < v.length; i += 2) if (v[i] === 0xd2 && v[i + 1] === 4) echoed++; } aborter.abort();
  check("test echoes your voice, never reaches the intercom", echoed >= 4400 && !pressed.length && !audioConnections, [echoed, pressed, audioConnections]);
  await esp({ message: "2121=11AUDIOAS21" }); await wait(80); check("a real bell overrides the test", (await getState(H)).call.type === "bell" && !(await getState(H)).call.id.startsWith("TEST")); await J("handling", {}, PC); await esp({ message: "C212" }); await wait(2800);
  check("button of a finished test does not open the door", (await J("door", { id: d2.id }, H)).s === 410 && !pressed.length);
  check("answering a finished test does not open the line", (await J("answer", { id: d2.id }, H)).s === 410 && !pressed.length);
  {   // hanging up ends the test at once; opening the audio again within a moment does not
    const listen = async () => { const k = new AbortController(); await fetch(`http://127.0.0.1:${P}/api/diafon/audio`, { headers: { "X-Diafon-Device": H }, signal: k.signal }); return k; };
    await J("test", { type: "security" }, H); await wait(180); const t = (await getState(H)).call; await J("answer", {}, H);
    const first = await listen(); await wait(50); first.abort(); await wait(100); const second = await listen(); await wait(450); check("test survives a short break of the audio", (await getState(H)).call?.id === t.id);
    second.abort(); await wait(450); check("hanging up ends the test", (await getState(H)).call === null);
  }
  // Apple errors
  reset(); answer = (x) => (x.pushType === "alert" ? [500, "InternalServerError"] : 200); await esp({ message: "2121=11AUDIOAS21" }); await wait(120); check("falls back to HA when Apple fails", ha.some((b) => b.to === "ali" && b.title.includes("Kapı çalıyor"))); answer = () => 200; await J("handling", {}, PC); await esp({ message: "C212" }); await wait(80);
  reset(); answer = () => [410, "Unregistered"]; await esp({ message: "2121=11AUDIOAS21" }); await wait(120); answer = () => 200; await J("handling", {}, PC); await esp({ message: "C212" }); await wait(80);
  const saved = JSON.parse(fs.readFileSync(path.join(dataDir, "devices.json"))).find((c) => c.type === "app"); check("token of a deleted app is forgotten", !saved.tokens.alert, saved.tokens);
  reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(80); check("phone falls back to HA", ha.filter((b) => b.to === "ali").length === 1 && !apple.length, apple); await esp({ message: "C212" });
  await J("unpair", {}, H); check("unpaired phone is locked out, page stays", (await J("me", null, H)).s === 401 && (await J("me", null, page)).s === 200);
  console.log(failed ? `RESULT: ${failed} FAILED, ${passed} passed` : `RESULT: all passed (${passed})`); fs.rmSync(dataDir, { recursive: true }); process.exit(failed ? 1 : 0);
});
