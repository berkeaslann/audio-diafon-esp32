// Windows notification: shows a ringing toast when the server sends POST /diafon. node notifier.js  (no packages needed)
// Accepts requests only from the server's address: DIAFON_SERVER_IP=192.168.1.10
const http = require("http"), path = require("path"), { execFile } = require("child_process");
const allowed = process.env.DIAFON_SERVER_IP, port = +process.env.PORT || 4000;
if (!allowed) { console.error("DIAFON_SERVER_IP gerekli"); process.exit(1); }
http.createServer((req, res) => {
  const reply = (status) => { res.writeHead(status, { "Content-Type": "application/json" }); res.end(JSON.stringify({ ok: status === 200 })); };
  if (req.method !== "POST" || req.url !== "/diafon") return reply(404);
  if (req.socket.remoteAddress.replace(/^::ffff:/, "") !== allowed) return reply(403);
  let body = ""; req.on("data", (c) => { body += c; if (body.length > 4096) req.destroy(); });
  req.on("end", () => {
    let message; try { message = JSON.parse(body); } catch { return reply(400); }
    const { event, title, text, door, url } = message || {};
    if (!title || (url && !/^https?:\/\/[\w.:-]+\/diafon\/$/.test(url))) return reply(400);
    const input = JSON.stringify({ event, title: String(title).slice(0, 80), text: String(text || "").slice(0, 160), door: !!door, url });
    execFile("powershell", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", path.join(__dirname, "notify.ps1")],
      { env: { ...process.env, DIAFON_INPUT: input }, windowsHide: true, timeout: 15000 }, (e) => e && console.error("notification:", e.message));
    reply(200);
  });
}).listen(port, () => console.log("Diafon notifier, port", port));
