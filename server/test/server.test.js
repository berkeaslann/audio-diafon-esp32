// End-to-end test with a fake HA and a fake ESP32. Never touches a real phone or door. node test/server.test.js [--interactive]
const http = require("http"), fs = require("fs"), os = require("os"), path = require("path"), express = require("express");
const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), "diafon-")); fs.writeFileSync(path.join(dataDir, "key"), "test-key\n");
fs.writeFileSync(path.join(dataDir, "settings.json"), JSON.stringify({ flat: "212", recipients: [{ name: "Ali iPhone", service: "mobile_app_ali" }, { name: "Ece iPhone", service: "mobile_app_ece" }], ...(process.env.APNS && { apns: JSON.parse(process.env.APNS) }) }));
if (process.env.APNS_P8) fs.symlinkSync(process.env.APNS_P8, path.join(dataDir, "apns.p8"));   // with --interactive: real test notifications to a simulator
fs.writeFileSync(path.join(dataDir, "codes.json"), JSON.stringify([{ code: "123456", expiresAt: Date.now() + 6e5, left: 5 }]));
const P = +process.env.TPORT || 3111, wait = (ms) => new Promise((r) => setTimeout(r, ms)), interactive = process.argv.includes("--interactive");
let inSecurityCall = false, openDelay = 0; let notifications = [], pc = [], pressed = [], haStream = null, boardWorks = true;
const readBody = (q) => new Promise((r) => { let b = ""; q.on("data", (c) => (b += c)); q.on("end", () => r(b)); });
http.createServer(async (q, s) => {   // HA + PC
  const b = await readBody(q);
  if (q.url.startsWith("/api/stream")) { s.writeHead(200, { "Content-Type": "text/event-stream" }); s.write("data: ping\n\n"); haStream = s; return; }
  if (q.url === "/diafon") pc.push(JSON.parse(b)); else notifications.push({ to: q.url.split("mobile_app_")[1], ...JSON.parse(b) });
  s.end("{}");
}).listen(P + 1);
const esp = (g, k = "test-key") => fetch(`http://127.0.0.1:${P}/api/diafon/esp`, { method: "POST", headers: { "Content-Type": "application/json", "X-Diafon-Key": k }, body: JSON.stringify(g) }).then((r) => r.status);
http.createServer((q, s) => {         // ESP32 (test port instead of 80)
  if (q.headers["x-diafon-key"] !== "test-key") { s.statusCode = 403; return s.end(); }
  const a = new URL(q.url, "http://x").searchParams.get("a"); pressed.push(a); s.end("Pressed");
  // Like the board: after "answer" the unit's own message follows (openDelay: delay in 100 ms steps; above 3 it never comes).
  if (boardWorks) setTimeout(async () => { if (a === "talk") return esp({ message: "1=12123AUDIOAS23", ours: true });
    if (a === "answer") return openDelay > 3 ? 0 : setTimeout(() => esp({ message: inSecurityCall ? "C212" : "1=12123AUDIOAS23", ours: true }), openDelay * 100);
    if (a === "both") await esp({ message: "1=12123AUDIOAS23", ours: true }); await esp({ message: "1=12124AUDIOAS24", ours: true }); await wait(100); await esp({ message: "C212", ours: true }); }, 150);
}).listen(P + 2);
const net = require("net"); let frames = [], audioKey = "";
net.createServer((c) => {             // ESP32 audio port: key + OK, then counting samples; collects incoming frames
  let b = Buffer.alloc(0), ready = false, n = 0, t; c.on("error", () => {}); c.on("close", () => clearInterval(t));
  c.on("data", (d) => { b = Buffer.concat([b, d]);
    if (!ready) { const i = b.indexOf(10); if (i < 0) return; audioKey = b.subarray(0, i).toString(); if (audioKey !== "test-key") return c.destroy(); ready = true; b = b.subarray(i + 1); c.write("OK\n");
      t = setInterval(() => { const v = Buffer.alloc(321); for (let k = 0; k < 160; k++) v.writeInt16LE(interactive ? Math.round(9000 * Math.sin(2 * Math.PI * 440 * n++ / 16000)) : n++ % 30000, k * 2); c.write(v.subarray(0, 101)); c.write(v.subarray(101, 320)); }, 10); }
    while (b.length >= 3 && b.length >= 3 + b.readUInt16LE(1)) { const u = b.readUInt16LE(1); frames.push([b[0], u]); b = b.subarray(3 + u); } });
}).listen(P + 4);
const axios = require("axios"); axios.interceptors.request.use((c) => { c.url = c.url.replace(/^http:\/\/127\.0\.0\.1\/press/, `http://127.0.0.1:${P + 2}/press`); return c; });
const app = express(); app.use(express.json()); if (process.env.UI) app.use(express.static(process.env.UI));
require("../diafon")(app, { haUrl: `http://127.0.0.1:${P + 1}`, haToken: "x", winUrl: `http://127.0.0.1:${P + 1}`, dataDir, pageUrl: "http://t/diafon/", kioskIp: interactive ? "127.0.0.1" : "127.0.0.9", limits: interactive ? { audioPort: P + 4, testDuration: 15_000 } : { audioPort: P + 4, audioIdle: 200, clean: false, openTimeout: 700, talkTimeout: 300, talkDuration: 3000, bellDuration: 1500, securityDuration: 1500, ringInterval: 500, doorTimeout: 700, autoRingAfter: 400 } });
let passed = 0, failed = 0; const check = (name, ok, info = "") => { ok ? passed++ : failed++; console.log(ok ? "  ok   " : "  FAIL ", name, ok ? "" : info); };
const reset = () => { notifications = []; pc = []; pressed = []; };
app.listen(P, "127.0.0.1", async () => {
  const J = (path, g, h = {}) => fetch(`http://127.0.0.1:${P}/api/diafon/${path}`, { method: g ? "POST" : "GET", headers: { "Content-Type": "application/json", ...h }, body: g && JSON.stringify(g) }).then(async (r) => ({ s: r.status, ...(await r.json().catch(() => ({}))) }));
  check("wrong ESP key is refused", (await esp({ heartbeat: true }, "wrong")) === 403);
  check("unpaired device cannot open the door", (await J("door", {})).s === 401); check("fake kiosk is refused", (await J("door", {}, { "X-Diafon-Device": "kiosk" })).s === 401);
  check("wrong code is refused", (await J("pair", { name: "X1", code: "000000" })).s === 403);
  const e = await J("pair", { name: "Ali PC", code: "123456" }), H = { "X-Diafon-Device": e.key }; check("pairing", e.ok && e.key.length === 48);
  check("a code cannot be used twice", (await J("pair", { name: "X2", code: "123456" })).s === 410);
  check("door stays shut while the ESP is offline", (await J("door", {}, H)).text === "Diafon bağlı değil"); await esp({ heartbeat: true, powered: true });
  if (interactive) { console.log("KEY", e.key); process.stdin.on("data", async (d) => { for (const m of String(d).trim().split("\n")) await esp({ message: m }); }); setInterval(() => esp({ heartbeat: true, powered: true }), 20000);
    http.createServer(async (q, s) => { await esp({ message: decodeURIComponent(q.url.slice(1)) }); s.end("ok"); }).listen(P + 3, "127.0.0.1"); return; }
  reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(100);
  check("bell: reaches two phones and the PC", notifications.length === 2 && pc.length === 1 && notifications.every((b) => b.title.includes("Kapı çalıyor")), JSON.stringify(notifications));
  check("bell: door button asks to unlock the phone", notifications[0].data.actions[0].title === "Kapıyı aç" && notifications[0].data.actions[0].authenticationRequired === true && notifications[0].data.push["interruption-level"] === "time-sensitive");
  const ece = notifications.find((b) => b.to === "ece").data.actions[0].action; await wait(1300); check("rings at most 3 times without an answer", notifications.length === 6, notifications.length);
  reset(); haStream.write(`data: ${JSON.stringify({ event_type: "mobile_app_notification_action", data: { action: ece } })}\n\n`); await wait(500);
  check("Ece opens from the notification", pressed.join() === "key" && notifications.find((b) => b.to === "ali")?.title === "✅ Ece iPhone kapıyı açtı", JSON.stringify([pressed, notifications]));
  check("Ece gets 'Kapı açıldı'", notifications.find((b) => b.to === "ece")?.title === "✅ Kapı açıldı"); check("results are silent", notifications.every((b) => b.data.push["interruption-level"] === "passive"));
  check("no 'Cevaplanmadı' afterwards", !notifications.some((b) => b.title.includes("Cevaplanmadı")));
  reset(); await esp({ message: "2129002AUDIOAS16" }); await wait(60); check("security: no door button", notifications[0].title.includes("Güvenlik arıyor") && notifications[0].data.actions.length === 1);
  await esp({ message: "C212" }); await wait(80); check("security hangs up: Cevaplanmadı", notifications.filter((b) => b.title === "❌ Cevaplanmadı").length === 2);
  await wait(1000); reset(); await esp({ message: "2121=11AUDIOAS21" }); await esp({ message: "2121=11AUDIOAS21" }); await wait(1700); check("timeout: Cevaplanmadı (2 kez)", notifications.some((b) => b.title === "❌ Cevaplanmadı" && b.message.includes("2 kez")));
  reset(); await esp({ message: "2121=11AUDIOAS21" }); await esp({ message: "1=12123AUDIOAS23", ours: true }); await wait(80); check("answered on the wall unit", notifications.some((b) => b.title.includes("Evdeki diafondan"))); await esp({ message: "C212" });
  reset(); const k = await J("door", {}, H); await wait(100); check("open from the PC without a bell", k.ok && pressed.join() === "both" && notifications.length === 2 && notifications[0].title === "✅ Ali PC kapıyı açtı", JSON.stringify([k, pressed, notifications]));
  await wait(1000); boardWorks = false; reset(); const k2 = await J("door", {}, H); check("never says 'opened' without confirmation", !k2.ok && k2.s === 503, JSON.stringify(k2));
  // ---- audio ----
  boardWorks = true; await wait(1000); const U = `http://127.0.0.1:${P}/api/diafon/`; const talk = (h, v, last) => fetch(U + "talk" + (last ? "?last=1" : ""), { method: "POST", headers: { ...h, "Content-Type": "application/octet-stream" }, body: v }).then(async (r) => ({ s: r.status, ...(await r.json()) }));
  check("unpaired device cannot listen", (await fetch(U + "audio")).status === 401); check("unpaired device cannot talk", (await talk({}, Buffer.alloc(320))).s === 401);
  const getState = async () => { const a = new AbortController(), r = await fetch(U + "stream", { headers: H, signal: a.signal }), v = Buffer.from((await r.body.getReader().read()).value).toString(); a.abort(); return JSON.parse(v.slice(6)); };
  reset(); await esp({ message: "2129002AUDIOAS16" }); await wait(60); const k0 = (await getState()).hangupAt; inSecurityCall = true; openDelay = 2; const answered = await J("answer", {}, H); await wait(300);
  check("security: one tap answers even if the line opens late", answered.ok && pressed.join() === "answer" && notifications.filter((b) => b.title === "📞 Ali PC cevapladı").length === 2 && !notifications.some((b) => b.title.includes("Evdeki")), JSON.stringify([answered, pressed, notifications.map((b) => b.title)]));
  const d1 = await getState();
  check("security: our C212 opens the line, does not end the call", d1.call?.answer?.kind === "answer" && d1.hangupAt === k0, JSON.stringify([d1.call, d1.hangupAt, k0]));
  const aborter = new AbortController(), dr = await fetch(U + "audio", { headers: H, signal: aborter.signal }), o = dr.body.getReader(); let received = Buffer.alloc(0); while (received.length < 6400) received = Buffer.concat([received, (await o.read()).value]);
  const first = received.readInt16LE(0); let inOrder = true; for (let i = 1; i < 3000; i++) if (received.readInt16LE(i * 2) !== (first + i) % 30000) inOrder = false; check("listening: audio complete and in order", inOrder && audioKey === "test-key");
  frames = []; await talk(H, Buffer.alloc(3200)); await talk(H, Buffer.alloc(5000)); await talk(H, Buffer.alloc(0), true); await wait(80);
  check("talking: press, audio, release in order", JSON.stringify(frames) === "[[1,0],[2,3200],[2,4096],[2,904],[3,0]]", JSON.stringify(frames));
  frames = []; await talk(H, Buffer.alloc(320)); await J("code", {}, H).then(async (k) => { const m = await J("pair", { name: "Ece iPhone", code: k.code }); const c = await talk({ "X-Diafon-Device": m.key }, Buffer.alloc(320)); check("one talker at a time", c.s === 409 && c.text === "Ali PC konuşuyor", JSON.stringify(c)); });
  { const t = require("../audio-cleaner")({ level: false }), n = 48000, g = Buffer.alloc(n * 2); let h = 1; for (let i = 0; i < n; i++) { h = (h * 16807) % 2147483647; g.writeInt16LE(Math.round((h / 2147483647 - .5) * 80 + (i > 32000 ? 1500 * Math.sin(2 * Math.PI * 1000 * i / 16000) : 0)), i * 2); }
    const p = []; for (let i = 0; i < g.length; i += 1282) p.push(t(g.subarray(i, i + 1282))); const c = Buffer.concat(p), e = (a, b) => { let x = 0; for (let i = a; i < b; i++) x += c.readInt16LE(i * 2) ** 2; return Math.sqrt(x / (b - a)); };
    check("cleaner: hiss reduced, voice passes", c.length > 94000 && e(20000, 31000) < 9 && e(36000, 46000) > 800, JSON.stringify([c.length, e(20000, 31000), e(36000, 46000)])); }
  {   // automatic level: bursts of a 700 Hz "voice" between pauses, over the measured hiss
    const run = (amp, click) => { const t = require("../audio-cleaner")(), n = 96000, g = Buffer.alloc(n * 2); let h = 1;
      for (let i = 0; i < n; i++) { h = (h * 16807) % 2147483647; const on = i > 32000 && i % 8000 < 5000; g.writeInt16LE(Math.max(-32768, Math.min(32767, Math.round((h / 2147483647 - .5) * 80 + (on ? amp * Math.sin(2 * Math.PI * 700 * i / 16000) : 0) + (click && i >= 86400 && i < 87200 ? 3000 * Math.sin(2 * Math.PI * 400 * i / 16000) : 0)))), i * 2); }
      const p = []; for (let i = 0; i < g.length; i += 1280) p.push(t(g.subarray(i, i + 1280))); const c = Buffer.concat(p), x = (a, b) => Array.from({ length: b - a }, (_, i) => c.readInt16LE((a + i) * 2));
      return { rms: (a, b) => Math.sqrt(x(a, b).reduce((s, v) => s + v * v, 0) / (b - a)), peak: (a, b) => Math.max(...x(a, b).map(Math.abs)), stats: t.stats() }; };
    const low = run(150), loud = run(6000), click = run(150, true);
    { const t = require("../audio-cleaner")(), n = 128000, g = Buffer.alloc(n * 2); let h = 1;   // Wi-Fi crackle: 25 ms bursts over the hiss, no voice
      for (let i = 0; i < n; i++) { h = (h * 16807) % 2147483647; g.writeInt16LE(Math.round((h / 2147483647 - .5) * (i > 32000 && i % 4000 < 400 ? 400 : 50)), i * 2); } for (let i = 0; i < g.length; i += 1280) t(g.subarray(i, i + 1280));
      check("level: crackle is not taken for a voice", t.stats().gain <= 4 && t.stats().seconds === 0, JSON.stringify(t.stats())); }
    check("level: quiet voice becomes loud", low.rms(73500, 76500) > 900, JSON.stringify([low.rms(73500, 76500), low.stats])); check("level: loud voice stays below the limit", loud.peak(40000, 90000) <= 9000 && loud.rms(73500, 76500) > 1200, JSON.stringify([loud.peak(40000, 90000), loud.rms(73500, 76500)]));
    check("level: hiss in the pauses stays low", low.rms(78500, 79800) < 200, low.rms(78500, 79800)); check("level: a sudden loud sound is not amplified", click.peak(86400, 87600) <= 9000 && click.rms(86700, 87200) < 4000, JSON.stringify([click.peak(86400, 87600), click.rms(86700, 87200)]));
  }
  reset(); await esp({ message: "1349002AUDIOAS19" }); await wait(60); check("another flat's call is not notified", notifications.length === 0);
  await wait(500); check("key is released when audio stops", frames.at(-1)[0] === 3, JSON.stringify(frames)); aborter.abort(); await esp({ message: "C212" }); await wait(100); check("security: second C212 ends the call", (await getState()).call === null);
  await esp({ message: "2129002AUDIOAS16" }); await wait(60); await talk(H, Buffer.alloc(320)); await esp({ message: "C212", ours: true }); await talk(H, Buffer.alloc(0), true); await wait(60); const d2 = await getState(); pressed = []; const cv2 = await J("answer", {}, H);
  check("security: talking right away also opens the line", d2.call?.answer?.kind === "answer" && cv2.ok && !pressed.length, JSON.stringify([d2.call, cv2, pressed])); await esp({ message: "C212" }); await wait(60);
  reset(); await esp({ message: "2129002AUDIOAS16" }); await wait(60); await esp({ message: "C212", ours: true }); await wait(80); const d3 = await getState();
  check("security: opening on the wall unit is noticed", d3.call?.answer?.kind === "intercom" && notifications.some((b) => b.title.includes("Evdeki diafondan")), JSON.stringify(d3.call));
  await esp({ message: "C212", ours: true }); await wait(80); check("security: our second C212 hangs up", (await getState()).call === null && !notifications.some((b) => b.title.includes("Cevaplanmadı")));
  reset(); await esp({ message: "2129002AUDIOAS16" }); await wait(60); openDelay = 9; const c4 = J("answer", {}, H); await wait(200); await esp({ message: "C212" }); const r4 = await c4; await wait(60);
  check("security: caller gives up while we answer, not 'answered'", !r4.ok && r4.text === "Arama sona erdi" && notifications.some((b) => b.title === "❌ Cevaplanmadı"), JSON.stringify([r4, notifications.map((b) => b.title)]));
  reset(); await esp({ message: "2129002AUDIOAS16" }); await wait(60); const r5 = await J("answer", {}, H), d5 = await getState(); openDelay = 0;
  check("security: never says 'opened' if the unit does not answer", !r5.ok && r5.text === "Diafon açmadı, tekrar dene" && d5.call && !d5.call.answer, JSON.stringify([r5, d5.call])); await esp({ message: "C212" }); await wait(60);
  reset(); inSecurityCall = false; await esp({ message: "2121=11AUDIOAS21" }); await wait(60); const r6 = await J("answer", {}, H), d6 = await getState(); check("bell answered from the phone", r6.ok && pressed.join() === "answer" && d6.call?.answer?.kind === "answer", JSON.stringify([r6, pressed, d6.call]));
  const r7 = await J("door", {}, H); await wait(300); check("bell: door opens after answering and the call ends", r7.ok && pressed.join() === "answer,key" && (await getState()).call === null, JSON.stringify([r7, pressed]));
  // ---- open when the bell rings ----
  const titles = () => notifications.map((b) => b.title); await wait(300);
  check("auto open: unpaired device cannot arm it", (await J("auto-open", { minutes: 10 })).s === 401 && (await J("auto-open", { minutes: 600 }, H)).s === 400 && (await getState()).autoOpen === null);
  await J("auto-open", { minutes: 10 }, H); const w1 = (await getState()).autoOpen; await J("auto-open", { minutes: 10 }, H); const w2 = (await getState()).autoOpen; await J("auto-open", { minutes: 60 }, H); const w3 = (await getState()).autoOpen;
  check("auto open: 10 min, +10 min, at most 60 min", w1.who === "Ali PC" && Math.abs(w1.until - Date.now() - 6e5) < 2000 && w2.until - w1.until === 6e5 && Math.abs(w3.until - Date.now() - 36e5) < 2000, JSON.stringify([w1, w2, w3]));
  await J("auto-open", { minutes: 0 }, H); reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(300); check("auto open: cancelled, bell rings as usual", !pressed.length && titles()[0]?.includes("Kapı çalıyor"), JSON.stringify([pressed, titles()])); await esp({ message: "C212" });
  await J("auto-open", { minutes: 10 }, H); await wait(50); reset(); await esp({ message: "2129002AUDIOAS16" }); await wait(100); check("auto open: a security call never opens the door", !pressed.length && titles()[0]?.includes("Güvenlik") && (await getState()).autoOpen); await esp({ message: "C212" }); await wait(50);
  reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(40); const hiddenCall = (await getState()).call; await wait(500); const h1 = (await getState());
  check("auto open: opens once without ringing", pressed.join() === "key" && hiddenCall === null && notifications.length === 2 && titles().every((x) => x === "✅ Zil çaldı, kapı açıldı") && pc.every((x) => x.event !== "call") && h1.autoOpen === null && h1.history[0].answer.auto === true, JSON.stringify([pressed, hiddenCall, titles(), pc, h1.autoOpen, h1.history[0]]));
  reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(200); check("auto open: the second bell rings as usual", !pressed.length && titles()[0]?.includes("Kapı çalıyor")); await J("door", {}, H); await wait(200);
  await J("auto-open", { minutes: 10 }, H); await J("door", {}, H); await wait(300); check("auto open: opening the door by hand ends the wait", (await getState()).autoOpen === null);
  await J("auto-open", { minutes: 10 }, H); boardWorks = false; reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(550); const h2 = await getState();
  check("auto open: rings when the door does not open", titles().filter((x) => x.includes("Kapı çalıyor")).length === 2 && h2.call && !h2.call.answer && h2.autoOpen === null, JSON.stringify([titles(), h2.call])); await wait(300); await esp({ message: "C212" }); await wait(60);
  await J("auto-open", { minutes: 10 }, H); reset(); await esp({ message: "2121=11AUDIOAS21" }); await wait(60); await esp({ message: "C212" }); await wait(800);
  check("auto open: audible warning when the visitor gave up and the door stayed shut", titles().join() === "⚠️ Zil çaldı, kapı açılamadı,⚠️ Zil çaldı, kapı açılamadı" && notifications[0].data.push["interruption-level"] === "time-sensitive", JSON.stringify(titles())); boardWorks = true;
  const g = JSON.parse(fs.readFileSync(path.join(dataDir, "history.json"))); check("history is kept", g.length === 18 && g[0].answer === null && g.filter((x) => x.answer?.auto).length === 1, g.length);
  console.log(failed ? `RESULT: ${failed} FAILED, ${passed} passed` : `RESULT: all passed (${passed})`); fs.rmSync(dataDir, { recursive: true }); process.exit(failed ? 1 : 0);
});
