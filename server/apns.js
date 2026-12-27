// Apple push notifications (APNs): plain HTTP/2 + ES256, no package. Key: data/apns.p8 (secret), identifiers in settings.json "apns".
const http2 = require("http2");
const crypto = require("crypto");

const APPLE_URLS = { production: "https://api.push.apple.com", sandbox: "https://api.sandbox.push.apple.com" };
const TOPICS = { alert: ["alert", ""], voip: ["voip", ".voip"], card: ["liveactivity", ".push-type.liveactivity"] };

module.exports = function apns({ key, keyId, teamId, bundleId, urls = APPLE_URLS }) {
  let jwt = null, jwtTs = 0; const sessions = {};
  const b64 = (v) => Buffer.from(JSON.stringify(v)).toString("base64url");
  function providerToken() {   // Apple rejects renewing more often than every 20 min and tokens older than 60 min
    if (jwt && Date.now() - jwtTs < 40 * 60_000) return jwt;
    const g = b64({ alg: "ES256", kid: keyId }) + "." + b64({ iss: teamId, iat: Math.floor(Date.now() / 1000) });
    jwt = g + "." + crypto.sign("sha256", Buffer.from(g), { key: key, dsaEncoding: "ieee-p1363" }).toString("base64url"); jwtTs = Date.now(); return jwt;
  }
  function session(environment) {
    const e = sessions[environment]; if (e && !e.closed && !e.destroyed) return e;
    const s = sessions[environment] = http2.connect(urls[environment]); const forget = () => { if (sessions[environment] === s) delete sessions[environment]; };
    s.on("error", forget); s.on("close", forget); s.on("goaway", forget); s.setTimeout(5 * 60_000, () => s.close()); s.unref(); return s;
  }
  function sendOnce(environment, type, token, body, { priority = 10, ttl = 0, name } = {}) {
    return new Promise((resolve, reject) => {
      const s = session(environment), [pushType, suffix] = TOPICS[type]; const timer = setTimeout(() => { s.destroy(); reject(new Error("timed out")); }, 6000);
      const r = s.request({
        ":method": "POST", ":path": "/3/device/" + token, authorization: "bearer " + providerToken(), "apns-topic": bundleId + suffix, "apns-push-type": pushType,
        "apns-priority": String(priority), "apns-expiration": String(ttl ? Math.floor(Date.now() / 1000) + ttl : 0), ...(name ? { "apns-collapse-id": name } : {}),
      });
      let status = 0, b = ""; r.on("response", (h) => { status = h[":status"]; }); r.setEncoding("utf8"); r.on("data", (d) => { b += d; });
      r.on("end", () => { clearTimeout(timer); let reason = ""; try { reason = JSON.parse(b).reason; } catch {} resolve({ ok: status === 200, status, reason }); });
      r.on("error", (e) => { clearTimeout(timer); reject(e); }); r.end(JSON.stringify(body));
    });
  }
  // An idle connection may be dead: retries once on a new one. Result: { ok, status, reason, dead } (dead: the token is no longer valid)
  return async function send(environment, type, token, body, options) {
    for (let i = 0; ; i++) {
      try {
        const s = await sendOnce(environment === "sandbox" ? "sandbox" : "production", type, token, body, options);
        if (s.reason === "ExpiredProviderToken") { jwt = null; if (!i) continue; }
        return { ...s, dead: s.status === 410 || s.reason === "BadDeviceToken" || s.reason === "DeviceTokenNotForTopic" };
      } catch (e) { if (i) return { ok: false, status: 0, reason: e.message, dead: false }; }
    }
  };
};
