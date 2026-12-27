// Diafon: turns the line messages from the ESP32 into calls, sends them to phones, kiosk and PC, and tracks who answered.
// Audio: ESP32 TCP 3334 <-> /api/diafon/audio (listening, streamed 16 kHz s16le) and /api/diafon/talk (speech chunks).
// ESP32 -> POST /api/diafon/esp (shared key). Devices -> /api/diafon/* (device key). Notification buttons -> HA event stream.
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const net = require("net");
const express = require("express");
const axios = require("axios");
const createCleaner = require("./audio-cleaner");
const apns = require("./apns");

const DEFAULTS = {
  bellDuration: 45_000, securityDuration: 90_000,   // a call ends after this long if no hang-up message arrives
  ringInterval: 9_000, maxRings: 3,      // ring again while nobody answers
  doorTimeout: 8_000, codeTtl: 10 * 60_000, espTimeout: 65_000,
  talkDuration: 180_000, talkTimeout: 900, audioPort: 3334, audioIdle: 3_000, clean: true,
  testDelay: 5_000, testDuration: 60_000, testGone: 3_000,  // the "test" buttons in the app: leaves time to lock the phone
  autoOpenMax: 60 * 60_000, autoRingAfter: 5_000,   // "open when the bell rings": longest wait for a visitor; ring as usual if the door is not confirmed by then
  openTimeout: 5_500,                         // the board holds the key until it is confirmed, at most ~4.5 s
};
const KINDS = {
  bell: { title: "🔔 Kapı çalıyor", text: "Sokak kapısından zile basıldı", missed: "Kapı çaldı, açan olmadı" },
  security: { title: "📞 Güvenlik arıyor", text: "Site güvenliği diafondan arıyor", missed: "Güvenlik aradı, cevap veren olmadı" },
};

module.exports = function diafon(app, { haUrl, haToken, winUrl, dataDir, kioskIp, pageUrl, limits = {}, appleUrls }) {
  const K = { ...DEFAULTS, ...limits };
  fs.mkdirSync(dataDir, { recursive: true });
  const dataFile = (name) => path.join(dataDir, name);
  const readJson = (name, fallback) => { try { return JSON.parse(fs.readFileSync(dataFile(name), "utf8")); } catch { return fallback; } };
  const writeJson = (name, v) => { const g = dataFile(name + ".new"); fs.writeFileSync(g, JSON.stringify(v, null, 1), { mode: 0o600 }); fs.renameSync(g, dataFile(name)); };
  const ESP_KEY = fs.readFileSync(dataFile("key"), "utf8").trim();

  // devices: whatever opened the page or the app. recipients: phones notified through the HA app (name must match the device name).
  let devices = readJson("devices.json", []);
  const settings = { recipients: [], notifyOffline: false, panel: "1=1", security: "900", logAllMessages: false, ...readJson("settings.json", {}) };
  if (!/^\d+$/.test(settings.flat || "")) throw new Error(`Diafon: "flat" is missing in ${dataFile("settings.json")} (example: "flat": "212"). Without it the bell is not recognised.`);
  kioskIp ??= settings.kioskIp;
  // Line messages read "to + from + action", followed by AUDIOAS and a checksum.
  const LINE = { bell: `${settings.flat}${settings.panel}1AUDIO`, security: `${settings.flat}${settings.security}2AUDIO`, talk: `${settings.panel}${settings.flat}3AUDIO`, door: `${settings.panel}${settings.flat}4AUDIO`, hangup: `C${settings.flat}` };
  const OUR_PREFIXES = [settings.flat, `RS${settings.flat}`, LINE.hangup, settings.panel + settings.flat];
  let history = readJson("history.json", []);
  let call = null, esp = { ip: null, lastSeen: 0 }, lastPress = null, doorWaiter = null, codes = [], hangupAt = 0, talker = null;
  let autoOpen = null, autoOpenTimer;               // {who, until}: the next bell opens the door by itself, once
  const watchers = new Map();                       // response -> device name
  const cards = new Map(), tests = new Map();   // device name -> lock screen card {id, token} / test call
  const apple = settings.apns && fs.existsSync(dataFile("apns.p8")) ? apns({ key: fs.readFileSync(dataFile("apns.p8"), "utf8"), ...settings.apns, ...(appleUrls && { urls: appleUrls }) }) : null;
  const clockTime = (t = Date.now()) => new Date(t).toLocaleTimeString("tr-TR", { hour: "2-digit", minute: "2-digit", timeZone: "Europe/Istanbul" });
  const log = (...a) => console.log("[Diafon]", ...a);
  const safeEqual = (a, b) => { const x = crypto.createHash("sha256").update(String(a)).digest(), y = crypto.createHash("sha256").update(String(b)).digest(); return crypto.timingSafeEqual(x, y); };
  const sha256 = (t) => crypto.createHash("sha256").update(t).digest("hex");

  // ---- State stream ----
  const espOnline = () => Date.now() - esp.lastSeen < K.espTimeout;
  const stateFor = (name) => { const c = (call?.hidden ? null : call) || tests.get(name)?.call || null; return ({
    call: c && { id: c.id, type: c.type, startedAt: c.startedAt, count: c.count, answer: c.answer },
    connected: espOnline(), powered: !!esp.powered, hangupAt, talker: talker?.name || null, autoOpen, history: history.slice(0, 30), now: Date.now(),
  }); };
  const broadcast = () => { for (const [r, name] of watchers) r.write(`data: ${JSON.stringify(stateFor(name))}\n\n`); };
  setInterval(() => { for (const r of watchers.keys()) r.write(": -\n\n"); }, 15_000).unref();
  let wasOnline = false;
  setInterval(() => {
    const b = espOnline(); if (b === wasOnline) return; wasOnline = b; broadcast(); log(b ? "ESP32 connected" : "ESP32 connection lost");
    if (settings.notifyOffline) notifyAll({ title: b ? "Diafon yeniden bağlandı" : "⚠️ Diafon bağlantısı koptu", message: b ? "Bildirimler çalışıyor." : "Zil çalarsa haber veremem.", tag: "diafon-status", silent: b });
  }, 5_000).unref();

  function addHistory(k) { history.unshift({ ts: Date.now(), ...k }); history = history.slice(0, 200); writeJson("history.json", history); }

  // ---- Notifications ----
  async function notifyPhone(a, { title, message, tag, silent, buttons }) {
    const data = {
      tag, group: "diafon", url: pageUrl, clickAction: pageUrl,
      push: silent ? { "interruption-level": "passive", sound: "none" }
        : { "interruption-level": "time-sensitive", sound: { name: a.sound || "default", critical: a.critical ? 1 : 0, volume: 1.0 } },
      ttl: 0, priority: "high", channel: silent ? "Diafon sonuç" : "Diafon zil",
    };
    if (buttons) data.actions = buttons;
    try { await axios.post(`${haUrl}/api/services/notify/${a.service}`, { title, message, data }, { headers: { Authorization: `Bearer ${haToken}` }, timeout: 8000 }); }
    catch (e) { log("notification failed:", a.name, e.message); }
  }
  const recipientId = (name) => name.toUpperCase().replace(/[^A-Z0-9]/g, "");
  // Phones with our own app are reached through Apple, the others through the HA app. When the app is deleted Apple rejects
  // the token, the token is dropped and that phone falls back to HA by itself.
  const appDevices = () => (apple ? devices.filter((c) => c.tokens?.alert) : []);
  const withoutEmoji = (t) => t.replace(/^[^\p{L}\p{N}]+/u, "");          // the leading emoji is only for HA notifications
  async function sendApple(c, type, appleToken, body, options) {
    const s = await apple(c.tokens.environment, type, appleToken, body, options);
    if (!s.ok) log("Apple notification failed:", c.name, type, s.status, s.reason);
    if (s.dead && c.tokens[type] === appleToken) { delete c.tokens[type]; writeJson("devices.json", devices); }
    return s.ok;
  }
  const updateCard = (c, phase, { who, count = 1, end, sound, dismissAfter = 0 } = {}) => {
    const k = cards.get(c.name), now = Math.floor(Date.now() / 1000); if (!k) return false; if (end) cards.delete(c.name);
    return sendApple(c, "card", k.token, { aps: { timestamp: now, event: end ? "end" : "update", "content-state": { phase, who, count }, ...(end && { "dismissal-date": now + dismissAfter }), ...(sound && { alert: { title: "Kapı çalıyor", body: "Sokak kapısı", sound: "bell.wav" } }) } });
  };
  const messageApple = (c, { title, message, tag, silent = true }, name) => sendApple(c, "alert", c.tokens.alert, { aps: { alert: { title: withoutEmoji(title), body: message }, ...(silent ? { "interruption-level": "passive" } : { "interruption-level": "time-sensitive", sound: "default" }), "thread-id": "diafon" } }, { priority: silent ? 5 : 10, ttl: 3600, name: name || tag });
  async function ringApple(d, c, first) {
    const suffix = c.count > 1 ? ` (${c.count} kez)` : "", left = Math.round(K.bellDuration / 1000);
    if (c.type === "security" && d.tokens.voip) { if (!first || await sendApple(d, "voip", d.tokens.voip, { id: c.id, type: c.type }, { ttl: 20 })) return true; }   // the call screen rings on its own, no need to repeat
    if (!first && cards.get(d.name)?.id === c.id) return updateCard(d, "ringing", { count: c.count, sound: true });
    if (first && c.type === "bell" && d.tokens.card) {
      sendApple(d, "card", d.tokens.card, { aps: { timestamp: Math.floor(Date.now() / 1000), event: "start", "attributes-type": "BellAttributes", attributes: { id: c.id, startedAt: c.startedAt }, "content-state": { phase: "ringing", count: c.count }, "stale-date": Math.floor(Date.now() / 1000) + 300, alert: { title: "Kapı çalıyor", body: "Sokak kapısı", sound: "silent.wav" } } }, { ttl: 20 });
    }
    return sendApple(d, "alert", d.tokens.alert, { id: c.id, type: c.type, aps: { alert: { title: withoutEmoji(KINDS[c.type].title), body: KINDS[c.type].text + suffix }, sound: "bell.wav", category: c.type === "bell" ? "BELL" : "SECURITY", "interruption-level": "time-sensitive", "thread-id": "diafon" } }, { ttl: left, name: "bell-" + c.id });
  }
  function notifyAll(b, except, c, card) {
    const u = appDevices();
    return Promise.all([
      ...settings.recipients.filter((a) => a.name !== except && !u.some((x) => x.name === a.name)).map((a) => notifyPhone(a, typeof b === "function" ? b(a) : b)),
      ...u.map((d) => {
        if (card && cards.get(d.name)?.id === c.id) return card(d);   // the lock screen card is also updated on the phone that answered
        return d.name !== except && messageApple(d, typeof b === "function" ? b(d) : b, c && "bell-" + c.id);
      }),
    ]);
  }
  const notifyPc = (g) => winUrl && axios.post(`${winUrl}/diafon`, g, { timeout: 2500 }).catch(() => {});

  function ring(c) {
    const t = KINDS[c.type], suffix = c.count > 1 ? ` (${c.count} kez)` : "";
    const ha = (a) => notifyPhone(a, {
      title: t.title, message: t.text + suffix, tag: "diafon",
      buttons: [
        ...(c.type === "bell" ? [{ action: `DIAFON_DOOR_${c.id}_${recipientId(a.name)}`, title: "Kapıyı aç", authenticationRequired: true, icon: "sfsymbols:lock.open.fill" }] : []),
        { action: `DIAFON_HANDLING_${c.id}_${recipientId(a.name)}`, title: "Ben bakıyorum", icon: "sfsymbols:hand.raised.fill" },
      ],
    });
    const u = appDevices(), first = !c.rang; c.rang = true;
    for (const a of settings.recipients) if (!u.some((d) => d.name === a.name)) ha(a);
    for (const d of u) ringApple(d, c, first).then((ok) => { const a = settings.recipients.find((x) => x.name === d.name); if (!ok && a) ha(a); });   // not delivered through Apple: use HA
    notifyPc({ event: "call", id: c.id, title: t.title, text: t.text + suffix, door: c.type === "bell", url: pageUrl });
  }

  // ---- Calls ----
  function startCall(type) {
    const now = Date.now(), auto = type === "bell" && autoOpen?.until > now;
    if (call && call.type === type) {
      call.count++; log(type, "again", call.count); armEndTimer();
      if (auto && call.answer?.kind !== "door") openForVisitor(call);
      else if (!call.hidden && !call.answer && now - call.lastRing > 4000) { call.lastRing = now; ring(call); }
      return broadcast();
    }
    if (call) endCall("new call");
    call = { id: crypto.randomBytes(4).toString("hex").toUpperCase(), type, startedAt: now, count: 1, answer: null, lastRing: now, attempts: 1 };
    log("call started:", type, call.id); armEndTimer();
    if (auto) return openForVisitor(call);
    armRingTimer(); broadcast(); ring(call);
  }
  // ---- "Open when the bell rings": armed for a few minutes, opens the door for the next bell only. Any door opening ends it. ----
  function setAutoOpen(who, minutes, reason) {
    const now = Date.now(); clearTimeout(autoOpenTimer);
    autoOpen = minutes > 0 ? { who, until: Math.min(now + K.autoOpenMax, Math.max(now, autoOpen?.until || 0) + minutes * 60_000) } : null;
    if (autoOpen) autoOpenTimer = setTimeout(() => setAutoOpen(null, 0, "time is up"), autoOpen.until - now);
    log("auto open:", autoOpen ? `${who}, ${Math.round((autoOpen.until - now) / 60_000)} min` : `off (${reason})`); broadcast();
  }
  async function openForVisitor(c) {
    const { who } = autoOpen; c.hidden = !c.rang; setAutoOpen(null, 0, "used");   // hidden: screens and phones stay quiet unless the door fails to open
    const ringNow = () => { if (call !== c || c.answer || !c.hidden) return; c.hidden = false; c.lastRing = Date.now(); armRingTimer(); broadcast(); ring(c); };
    const timer = setTimeout(ringNow, K.autoRingAfter), r = await openDoor(who, true); clearTimeout(timer);
    if (r.ok) return; log(c.id, "auto open failed:", r.text);
    if (call === c) ringNow(); else if (c.hidden) notifyAll({ title: "⚠️ Zil çaldı, kapı açılamadı", message: `${clockTime(c.startedAt)} · ${r.text}`, tag: "diafon", silent: false });
  }
  function armEndTimer(ms = call.type === "bell" ? K.bellDuration : K.securityDuration) {
    const c = call; clearTimeout(c.endTimer);
    // If the door is being opened right now, wait for the result; otherwise "Cevaplanmadı" would be sent first.
    c.endTimer = setTimeout(() => { if (call !== c) return; if (doorWaiter) armEndTimer(500); else endCall("timed out"); }, ms);
  }
  function armRingTimer() {
    const c = call; clearTimeout(c.ringTimer);
    c.ringTimer = setTimeout(() => { if (call !== c || c.answer || c.attempts >= K.maxRings) return; c.attempts++; c.lastRing = Date.now(); ring(c); armRingTimer(); }, K.ringInterval);
  }
  // kind: "handling" < "answer" | "intercom" < "door"
  const RANK = { handling: 1, answer: 2, intercom: 2, door: 3 };
  function markAnswered(who, kind, auto = false) {
    const c = call; if (!c) return;
    if (c.answer && RANK[kind] <= RANK[c.answer.kind]) return;
    c.answer = { who, kind, ts: Date.now(), ...(auto && { auto }) }; c.hidden = false; clearTimeout(c.ringTimer); if (RANK[kind] === 2) armEndTimer(K.talkDuration);
    const title = auto ? "✅ Zil çaldı, kapı açıldı" : kind === "door" ? `✅ ${who} kapıyı açtı` : kind === "handling" ? `👋 ${who} bakıyor` : kind === "answer" ? `📞 ${who} cevapladı` : "🏠 Evdeki diafondan cevaplandı";
    const place = auto ? "Zil çalınca aç" : c.type === "bell" ? "Sokak kapısı" : "Güvenlik araması";
    notifyAll((a) => ({ title: a.name === who && kind === "door" && !auto ? "✅ Kapı açıldı" : title, message: `${clockTime()} · ${place}`, tag: "diafon", silent: true }), kind === "door" ? undefined : who, c,
      (d) => (kind === "door" ? updateCard(d, "opened", { who, count: c.count, end: true, dismissAfter: 20 }) : updateCard(d, kind === "handling" ? "handling" : "answered", { who: kind === "intercom" ? "Evdeki diafon" : who, count: c.count })));
    notifyPc({ event: "result", id: c.id, title, text: `${clockTime()} · ${place}` });
    log(c.id, title); broadcast();
  }
  function endCall(reason) {
    const c = call; if (!c) return; call = null; clearTimeout(c.endTimer); clearTimeout(c.ringTimer);
    addHistory({ ts: c.startedAt, type: c.type, count: c.count, answer: c.answer }); log(c.id, "ended:", reason, c.answer ? c.answer.who : "not answered");
    if (!c.answer && !c.hidden) {
      const b = { title: `❌ Cevaplanmadı`, message: `${clockTime(c.startedAt)} · ${KINDS[c.type].missed}${c.count > 1 ? ` (${c.count} kez)` : ""}` };
      notifyAll({ ...b, tag: "diafon", silent: true }, undefined, c); notifyPc({ event: "result", id: c.id, title: b.title, text: b.message });
    }
    for (const d of appDevices()) if (cards.get(d.name)?.id === c.id) updateCard(d, c.answer ? "answered" : "ended", { who: c.answer?.who, count: c.count, end: true });
    broadcast();
  }

  // ---- Test: a fake bell or security call, only for the phone that asked. Never touches the intercom; the audio is an echo. ----
  function startTest(device, type) {
    if (tests.has(device.name)) endTest(device.name);
    const c = { id: "TEST" + crypto.randomBytes(3).toString("hex").toUpperCase(), type, startedAt: Date.now(), count: 1, answer: null };
    const d = { call: null, echo: [], echoTimer: null }; tests.set(device.name, d);
    d.timer = setTimeout(() => {
      if (call) return endTest(device.name); d.call = c; c.startedAt = Date.now(); broadcast(); log("test:", device.name, type); ringApple(device, c, true);
      d.timer = setTimeout(() => endTest(device.name), K.testDuration);
    }, K.testDelay);
  }
  function answerTest(device, kind) {
    const d = tests.get(device.name), c = d.call; c.answer = { who: device.name, kind, ts: Date.now() }; broadcast();
    if (kind === "door") { updateCard(device, "opened", { who: device.name, end: true, dismissAfter: 20 }) || messageApple(device, { title: "Kapı açıldı", message: "Denemeydi, kapıya dokunulmadı" }, "bell-" + c.id); clearTimeout(d.timer); d.timer = setTimeout(() => endTest(device.name), 4000); }
    else if (kind === "handling") updateCard(device, "handling", { who: device.name });
  }
  function endTest(name) {
    const d = tests.get(name); if (!d) return; clearTimeout(d.timer); clearTimeout(d.goneTimer); clearInterval(d.echoTimer); tests.delete(name);
    const c = devices.find((x) => x.name === name && x.tokens); if (c && d.call && cards.get(name)?.id === d.call.id) updateCard(c, "ended", { end: true }); broadcast();
  }
  const activeTest = (req) => { const d = tests.get(req.device.name); return !call && d?.call ? d : null; };
  const hasTestId = (req) => /^TEST/.test(req.body?.id || "");

  // ---- Line messages (1200 baud, plain text) ----
  // ours: sent by our own unit. The board knows from the extra byte after 0D (panel and security messages end with 0D).
  function handleLine(m, ours, mv) {
    // Other flats share the line: do not log their messages. logAllMessages is only for finding your own code during setup.
    if (!OUR_PREFIXES.some((b) => m.startsWith(b))) { if (settings.logAllMessages) log("line (not ours):", m); return; }
    log("line:", m, ours ? "(ours)" : "(theirs)", mv ? `${mv} mV` : "");
    if (m.startsWith(LINE.bell)) return startCall("bell");
    if (m.startsWith(LINE.security)) return startCall("security");
    const c = call;
    // LINE.hangup from our unit: "answered" while ringing, "hung up" while open. From the other side: always "hung up".
    if (m === LINE.hangup && ours && c && !c.connected && (c.type === "security" || c.opening)) return lineConnected(c);
    if (m === LINE.hangup) { hangupAt = Date.now(); if (c) return endCall(ours ? "hung up here" : "hung up by the other side"); return broadcast(); }
    if (m.startsWith(LINE.talk)) { if (c && !c.connected) lineConnected(c); return; }
    if (m.startsWith(LINE.door)) {
      const who = doorWaiter ? lastPress.who : "Diafon", auto = !!doorWaiter && lastPress.auto;
      if (autoOpen) setAutoOpen(null, 0, "door opened");   // the visitor is in: the next one must not walk in, too
      if (call) markAnswered(who, "door", auto);
      else { addHistory({ type: "door", answer: { who, kind: "door", ts: Date.now() } }); notifyAll({ title: `✅ ${who} kapıyı açtı`, message: `${clockTime()} · Zil çalmadan`, tag: "diafon-door", silent: true }, auto ? undefined : who); broadcast(); }
      if (doorWaiter) { doorWaiter(true); doorWaiter = null; }
    }
  }

  // The line is open. If no phone asked for it (answer or talk), someone pressed the key on the wall unit.
  function lineConnected(c) {
    c.connected = true; log(c.id, "line connected"); if (!c.opening && !talker) markAnswered("Diafon", "intercom"); broadcast();
  }

  // Door: the ESP32 presses the key; it counts as opened once the door message is seen on the line.
  async function openDoor(who, auto = false) {
    if (call?.answer?.kind === "door") return { ok: true, text: `Kapı zaten açıldı (${call.answer.who})` };
    if (doorWaiter) return { ok: false, text: "Şu an başka bir açma komutu sürüyor" };
    if (!espOnline()) return { ok: false, text: "Diafon bağlı değil" };
    const confirmation = new Promise((r) => { doorWaiter = r; });
    const timer = setTimeout(() => { if (doorWaiter) { doorWaiter(false); doorWaiter = null; } }, K.doorTimeout);
    lastPress = { who, ts: Date.now(), auto };
    try {
      await axios.post(`http://${esp.ip}/press?a=${call ? "key" : "both"}`, "", { headers: { "X-Diafon-Key": ESP_KEY }, timeout: 3000 });
      const ok = await confirmation; log("door:", who, ok ? "opened" : "no confirmation");
      return ok ? { ok, text: "Kapı açıldı" } : { ok, text: "Komut gitti ama kapının açıldığını göremedim, tekrar dene" };
    } catch (e) { log("door error:", e.message); return { ok: false, text: "Diafona ulaşamadım, tekrar dene" }; }
    finally { clearTimeout(timer); doorWaiter = null; }
  }

  // ---- Audio ----
  // The ESP32 is connected only while someone listens or talks. One talker at a time; the key is released when chunks stop.
  const listeners = new Set(); let audioSocket = null, idleTimer = null;
  const frame = (type, v = Buffer.alloc(0)) => { const h = Buffer.alloc(3); h[0] = type; h.writeUInt16LE(v.length, 1); return Buffer.concat([h, v]); };
  function connectAudio() {
    clearTimeout(idleTimer); if (audioSocket || !espOnline()) return audioSocket;
    const s = audioSocket = net.connect({ host: esp.ip, port: K.audioPort }); let ready = false, rest = Buffer.alloc(0); const clean = K.clean ? createCleaner() : (b) => b;
    s.setNoDelay(true); s.setTimeout(5000); s.write(ESP_KEY + "\n");
    s.on("data", (d) => {
      rest = rest.length ? Buffer.concat([rest, d]) : d;
      if (!ready) { const i = rest.indexOf(10); if (i < 0) return; if (rest.subarray(0, i).toString() !== "OK") return s.destroy(); ready = true; rest = rest.subarray(i + 1); log("audio connected"); }
      const n = rest.length & ~1; if (!n) return;            // do not split a sample
      const p = clean(rest.subarray(0, n)); rest = rest.subarray(n); if (!p.length) return;
      for (const r of listeners) if (r.writableLength < 64_000) r.write(p);
    });
    s.on("timeout", () => s.destroy()); s.on("error", (e) => log("audio:", e.message));
    s.on("close", () => { if (audioSocket === s) audioSocket = null; if (ready && clean.stats) { const t = clean.stats(); log(`heard: ${t.seconds.toFixed(1)} s, level ${t.speech}, hiss ${t.hiss}, gain ${t.gain}`); } endTalk(); if (listeners.size) setTimeout(connectAudio, 1000); });
    return s;
  }
  function audioIdle() { clearTimeout(idleTimer); if (!listeners.size && !talker) idleTimer = setTimeout(() => { if (!listeners.size && !talker) audioSocket?.destroy(); }, K.audioIdle); }
  function endTalk() { const k = talker; if (!k) return; clearTimeout(k.watchdog); talker = null; lastPress = { who: k.name, ts: Date.now() }; audioSocket?.write(frame(3)); log("talk ended:", k.name, `| ${(k.n / 16000).toFixed(1)} s of audio, average ${Math.round(Math.sqrt(k.squares / (k.n || 1)))}, peak ${k.peak}`); broadcast(); audioIdle(); }
  function talkChunk(name, v, last) {
    if (talker && talker.name !== name) return { ok: false, status: 409, text: `${talker.name} konuşuyor` };
    if (!talker) {
      if (last && !v.length) return { ok: true };
      const s = connectAudio(); if (!s) return { ok: false, status: 503, text: "Diafon bağlı değil" };
      talker = { name, n: 0, squares: 0, peak: 0 }; s.write(frame(1)); log("talk started:", name); if (call) markAnswered(name, "answer"); broadcast();
    }
    lastPress = { who: name, ts: Date.now() };
    for (let i = 0; i + 1 < v.length; i += 2) { const x = v.readInt16LE(i); talker.n++; talker.squares += x * x; if (Math.abs(x) > talker.peak) talker.peak = Math.abs(x); }   // level only, the audio itself is not stored
    for (let i = 0; i < (v.length & ~1); i += 4096) audioSocket?.write(frame(2, v.subarray(i, Math.min(i + 4096, v.length & ~1))));
    clearTimeout(talker.watchdog); if (last) endTalk(); else talker.watchdog = setTimeout(endTalk, K.talkTimeout);
    return { ok: true };
  }
  // Answer / listen outside: presses the talk key once. If somebody already answered it does not press again, only listens.
  // While ringing the board holds the key until the unit says it has answered; that message is awaited here.
  async function openLine(who) {
    if (!espOnline()) return { ok: false, text: "Diafon bağlı değil" };
    const c = call; if (c?.connected || (c?.answer && RANK[c.answer.kind] === 2)) { markAnswered(who, "answer"); return { ok: true, text: "Hat zaten açık" }; }
    if (!c) return pressTalkKey(who, null);
    if (c.opening) { const r = await c.opening; return r.ok ? { ok: true, text: "Hat zaten açık" } : r; }
    c.opening = pressTalkKey(who, c); try { return await c.opening; } finally { c.opening = null; }
  }
  async function pressTalkKey(who, c) {
    lastPress = { who, ts: Date.now() };
    try { await axios.post(`http://${esp.ip}/press?a=${c ? "answer" : "talk"}`, "", { headers: { "X-Diafon-Key": ESP_KEY }, timeout: 3000 }); }
    catch (e) { log("answer error:", e.message); return { ok: false, text: "Diafona ulaşamadım, tekrar dene" }; }
    if (c) {
      for (const deadline = Date.now() + K.openTimeout; Date.now() < deadline && call === c && !c.connected;) await new Promise((r) => setTimeout(r, 30));
      axios.get(`http://${esp.ip}/state`, { timeout: 2500 }).then((r) => log(c.id, `key: confirm ${r.data.confirm}, held ${r.data.heldMs} ms, pressed ${lastPress.ts - c.startedAt} ms into the call, watchdog ${r.data.watchdog}`), () => {});   // keeps timings of real calls in the log
      if (call !== c) return { ok: false, text: "Arama sona erdi" };
      if (!c.connected) { log(c.id, "the intercom did not answer"); return { ok: false, text: "Diafon açmadı, tekrar dene" }; }
    }
    log("line opened:", who); markAnswered(who, "answer"); return { ok: true, text: "Hat açık" };
  }

  // ---- Notification buttons: HA event stream ----
  async function handleAction(action) {
    const [, kind, id, whoId] = /^DIAFON_(DOOR|HANDLING)_([0-9A-F]{8})_([A-Z0-9]+)$/.exec(action || "") || [];
    const a = settings.recipients.find((x) => recipientId(x.name) === whoId);
    if (!kind || !a) return;
    if (kind === "HANDLING") return call?.id === id && markAnswered(a.name, "handling");
    const earlier = history.find((g) => g.answer?.kind === "door" && Date.now() - g.answer.ts < 60_000);
    if (call?.id !== id && earlier) return notifyPhone(a, { title: `✅ Kapı zaten açıldı`, message: `${earlier.answer.who} açtı`, tag: "diafon", silent: true });
    const r = await openDoor(a.name);
    if (!r.ok) notifyPhone(a, { title: "⚠️ Kapı açılmadı", message: r.text, tag: "diafon", buttons: [{ action, title: "Tekrar dene", authenticationRequired: true }] });
  }
  let haConnected = false;
  if (haUrl && haToken) (async function listenToHomeAssistant() {
    for (;;) {
      const aborter = new AbortController(); let watchdog;
      const feed = () => { clearTimeout(watchdog); watchdog = setTimeout(() => aborter.abort(), 90_000); };   // HA pings every 50 s
      try {
        feed();
        const r = await fetch(`${haUrl}/api/stream?restrict=mobile_app_notification_action`, { headers: { Authorization: `Bearer ${haToken}` }, signal: aborter.signal });
        if (!r.ok) throw new Error("HTTP " + r.status);
        haConnected = true; log("HA event stream connected"); let b = ""; const decoder = new TextDecoder();
        for await (const p of r.body) {
          feed(); b += decoder.decode(p, { stream: true }); let i;
          while ((i = b.indexOf("\n")) >= 0) {
            const l = b.slice(0, i).trim(); b = b.slice(i + 1);
            if (!l.startsWith("data: {")) continue;
            try { const o = JSON.parse(l.slice(6)); handleAction(o.data?.action || o.data?.actionName).catch((e) => log("action:", e.message)); } catch {}
          }
        }
      } catch (e) { if (haConnected) log("HA event stream lost:", e.message); }
      clearTimeout(watchdog); haConnected = false; await new Promise((r) => setTimeout(r, 3000));
    }
  })();

  // ---- HTTP ----
  const ip = (req) => (req.socket.remoteAddress || "").replace(/^::ffff:/, "");
  app.use("/diafon", express.static(path.join(__dirname, "web"), { setHeaders: (res) => res.setHeader("Cache-Control", "no-cache") }));
  app.post("/api/diafon/esp", (req, res) => {
    if (!safeEqual(req.get("X-Diafon-Key") || "", ESP_KEY)) return res.sendStatus(403);
    const wasOffline = !espOnline(); esp.lastSeen = Date.now();
    if (req.body?.heartbeat) { const d = esp.powered; Object.assign(esp, { ip: ip(req), powered: !!req.body.powered, up: req.body.up, rssi: req.body.rssi }); if (wasOffline || d !== esp.powered) broadcast(); }
    if (typeof req.body?.message === "string") handleLine(req.body.message.slice(0, 60), req.body.ours === true, +req.body.mv || 0);
    res.json({ ok: true });
  });
  function authenticate(req, res, next) {
    const t = req.get("X-Diafon-Device") || "";
    if (t === "kiosk" && kioskIp && ip(req) === kioskIp) { req.device = { name: "Kiosk" }; return next(); }
    const c = t.length >= 32 && devices.find((x) => safeEqual(x.keyHash, sha256(t)));
    if (!c) return res.status(401).json({ ok: false, text: "Bu cihaz eşleşmemiş" });
    req.device = c; next();
  }
  app.get("/api/diafon/stream", authenticate, (req, res) => {
    res.set({ "Content-Type": "text/event-stream", "Cache-Control": "no-store", Connection: "keep-alive" });
    res.write(`data: ${JSON.stringify(stateFor(req.device.name))}\n\n`); watchers.set(res, req.device.name); req.on("close", () => watchers.delete(res));
  });
  app.get("/api/diafon/me", authenticate, (req, res) => res.json({ ok: true, name: req.device.name, devices: [...new Set([...devices.map((c) => c.name), ...settings.recipients.map((a) => a.name)])] }));
  app.post("/api/diafon/door", authenticate, async (req, res) => {
    if (activeTest(req)) { answerTest(req.device, "door"); return res.json({ ok: true, text: "Denemeydi, kapıya dokunulmadı" }); }
    if (hasTestId(req)) return res.status(410).json({ ok: false, text: "Deneme bitti" });
    const id = req.body?.id, earlier = id && call?.id !== id && history.find((g) => g.answer?.kind === "door" && Date.now() - g.answer.ts < 60_000);   // a late tap on an old notification
    if (earlier) return res.json({ ok: true, text: `Kapı zaten açıldı (${earlier.answer.who})` });
    const r = await openDoor(req.device.name); res.status(r.ok ? 200 : 503).json(r);
  });
  app.post("/api/diafon/auto-open", authenticate, (req, res) => {   // minutes: starts or extends the wait, 0 cancels
    const n = /^\d{1,2}$/.test(String(req.body?.minutes)) ? +req.body.minutes : NaN; if (!(n <= 60)) return res.status(400).json({ ok: false, text: "Süre 0 ile 60 dakika arasında olmalı" });
    if (n && !espOnline()) return res.status(503).json({ ok: false, text: "Diafon bağlı değil" });
    if (n || autoOpen) setAutoOpen(req.device.name, n, `cancelled by ${req.device.name}`); res.json({ ok: true, until: autoOpen?.until || 0 });
  });
  app.post("/api/diafon/answer", authenticate, async (req, res) => { if (activeTest(req)) { answerTest(req.device, "answer"); log("test answered:", req.device.name); return res.json({ ok: true, text: "Deneme" }); }
    if (hasTestId(req)) return res.status(410).json({ ok: false, text: "Deneme bitti" }); const r = await openLine(req.device.name); res.status(r.ok ? 200 : 503).json(r); });
  app.get("/api/diafon/audio", authenticate, (req, res) => {
    const run = activeTest(req);
    if (run) {   // in a test you hear yourself: that is how microphone and speaker are checked
      res.set({ "Content-Type": "application/octet-stream", "Cache-Control": "no-store", "X-Accel-Buffering": "no" }); res.flushHeaders(); clearInterval(run.echoTimer); clearTimeout(run.goneTimer);
      const t0 = Date.now(); let n = 0; const echo = run.echoTimer = setInterval(() => { while (n * 40 < Date.now() - t0) { n++; const p = Buffer.alloc(1280); if (!run.talking && run.echo.length) run.echo.shift().copy(p); res.write(p); } }, 20);
      // hung up: the test is over, unless the phone opens the audio again within a moment
      req.on("close", () => { clearInterval(echo); if (run.echoTimer === echo && tests.get(req.device.name) === run) run.goneTimer = setTimeout(() => endTest(req.device.name), K.testGone); }); return;
    }
    if (!connectAudio()) return res.status(503).json({ ok: false, text: "Diafon bağlı değil" });
    res.set({ "Content-Type": "application/octet-stream", "Cache-Control": "no-store", "X-Accel-Buffering": "no" }); res.flushHeaders(); req.socket.setNoDelay(true);
    listeners.add(res); log("listening:", req.device.name); req.on("close", () => { listeners.delete(res); audioIdle(); });
  });
  app.post("/api/diafon/talk", authenticate, express.raw({ type: "application/octet-stream", limit: "96kb" }), (req, res) => {
    const run = activeTest(req);
    if (req.query.last === "1" && /^-?\d{1,15}$/.test(req.query.button) && /^-?\d{1,15}$/.test(req.query.sound)) log("talk delay:", req.device.name, `button ${req.query.button} ms, first sound ${req.query.sound} ms`);   // -1: the phone gave only silence
    if (run) { const v = Buffer.isBuffer(req.body) ? req.body : Buffer.alloc(0), last = req.query.last === "1"; run.left = Buffer.concat([run.left || Buffer.alloc(0), v]); run.talking = !last; run.heard = run.heard || { n: 0, squares: 0, peak: 0 }; for (let i = 0; i + 1 < v.length; i += 2) { const x = v.readInt16LE(i); run.heard.n++; run.heard.squares += x * x; run.heard.peak = Math.max(run.heard.peak, Math.abs(x)); }
      if (last) { const k = run.heard; run.heard = null; log("test talk:", req.device.name, `| ${(k.n / 16000).toFixed(1)} s of audio, average ${Math.round(Math.sqrt(k.squares / (k.n || 1)))}, peak ${k.peak}`); } while (run.left.length >= 1280 && run.echo.length < 500) { run.echo.push(run.left.subarray(0, 1280)); run.left = run.left.subarray(1280); } if (last) run.left = null; return res.json({ ok: true }); }
    const r = talkChunk(req.device.name, Buffer.isBuffer(req.body) ? req.body : Buffer.alloc(0), req.query.last === "1"); res.status(r.status || 200).json(r);
  });
  app.post("/api/diafon/handling", authenticate, (req, res) => {
    if (activeTest(req)) answerTest(req.device, "handling"); else if (!req.body?.id || req.body.id === call?.id) markAnswered(req.device.name, "handling");
    res.json({ ok: true });
  });
  // ---- App: tokens Apple gave to the phone ----
  app.post("/api/diafon/tokens", authenticate, (req, res) => {
    if (!req.device.keyHash) return res.sendStatus(400); const a = { ...req.device.tokens }, before = JSON.stringify(a);
    for (const t of ["alert", "voip", "card"]) if (typeof req.body?.[t] === "string") { if (/^[0-9a-f]{32,400}$/.test(req.body[t])) a[t] = req.body[t]; else delete a[t]; }
    a.environment = req.body?.environment === "sandbox" ? "sandbox" : "production";
    if (JSON.stringify(a) !== before) { req.device.tokens = a; writeJson("devices.json", devices); log("push tokens:", req.device.name, Object.keys(a).filter((k) => k !== "environment").join(", ") || "none", a.environment); }
    res.json({ ok: true });
  });
  app.post("/api/diafon/activity", authenticate, (req, res) => {
    const { id, token } = req.body || {}, c = [call, tests.get(req.device.name)?.call].find((x) => x && x.id === id);
    if (!c || c.answer?.kind === "door") return res.json({ ok: true, ended: true });
    if (!/^[0-9a-f]{32,400}$/.test(token || "")) return res.sendStatus(400);
    cards.set(req.device.name, { id, token }); log("card on screen:", req.device.name, id);
    if (c.answer) updateCard(req.device, c.answer.kind === "handling" ? "handling" : "answered", { who: c.answer.who, count: c.count });
    res.json({ ok: true });
  });
  app.post("/api/diafon/test", authenticate, (req, res) => {
    if (!apple || !req.device.tokens?.alert) return res.status(409).json({ ok: false, text: "Bu telefonda bildirimler henüz açık değil" });
    if (call) return res.status(409).json({ ok: false, text: "Şu an gerçek bir çağrı var" });
    startTest(req.device, req.body?.type === "security" ? "security" : "bell"); res.json({ ok: true, text: `${Math.round(K.testDelay / 1000)} saniye sonra gelecek, telefonu kilitle` });
  });
  app.post("/api/diafon/unpair", authenticate, (req, res) => {
    if (!req.device.keyHash) return res.sendStatus(400); endTest(req.device.name); cards.delete(req.device.name);
    devices = devices.filter((c) => c !== req.device); writeJson("devices.json", devices); log("device removed:", req.device.name); res.json({ ok: true });
  });
  app.post("/api/diafon/code", authenticate, (req, res) => { const k = createCode(); codes.push(k); res.json({ ok: true, code: k.code, ttl: K.codeTtl }); });
  app.post("/api/diafon/pair", (req, res) => {
    const fromFile = readJson("codes.json", []); if (fromFile.length) { codes.push(...fromFile); fs.unlinkSync(dataFile("codes.json")); }   // codes created on the server (pair-code.js)
    codes = codes.filter((k) => Date.now() < k.expiresAt && k.left > 0);
    const name = String(req.body?.name || "").trim().replace(/[<>"&]/g, "").slice(0, 24);
    if (!codes.length) return res.status(410).json({ ok: false, text: "Kodun süresi dolmuş, yeni kod al" });
    const code = codes.find((k) => safeEqual(req.body?.code || "", k.code));
    if (!code) { codes.forEach((k) => k.left--); return res.status(403).json({ ok: false, text: "Kod yanlış" }); }
    if (name.length < 2) return res.status(400).json({ ok: false, text: "Cihaza bir ad ver" });
    codes = codes.filter((k) => k !== code);
    const key = crypto.randomBytes(24).toString("hex");
    const type = req.body?.type === "app" ? "app" : undefined;   // the page and the app can live side by side on one phone
    devices = [...devices.filter((c) => c.name !== name || c.type !== type), { name, type, keyHash: sha256(key), pairedAt: new Date().toISOString() }]; writeJson("devices.json", devices);
    log("device paired:", name); res.json({ ok: true, name, key });
  });
  function createCode() { return { code: String(crypto.randomInt(0, 1e6)).padStart(6, "0"), expiresAt: Date.now() + K.codeTtl, left: 5 }; }
  log("ready, recipients:", settings.recipients.map((a) => a.name).join(", ") || "none", "| devices:", devices.length, "| Apple:", apple ? "ready" : "off");
  return { stateFor };
};
