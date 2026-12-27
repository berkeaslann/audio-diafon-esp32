// Diafon key test (Audio Bus Plus 001180, board A513_R8). ESP32-S3 + ILI9341.
// GPIO5: talk key signal (1K in series), GPIO6: door key signal (1K in series), GND: common ground of the keys.
// Pins idle as INPUT; "pressing" = open-drain LOW. 3.3 V is never driven onto the line.
#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoOTA.h>
#include <TFT_eSPI.h>
#include "config.h"          // copy firmware/diafon/config.h here

static const int PIN_TALK = 5, PIN_KEY = 6;
static const uint32_t PRESS_MS = 300, VIDEO_WAIT_MS = 2500, WIFI_RETRY_MS = 10000;

TFT_eSPI tft;
WebServer server(80);
struct Step { int pin; uint32_t ms; };          // pin < 0: just wait
static Step queue_[3];
static int qLen = 0, qPos = 0;
static uint32_t stepStart = 0;
static int mvTalk = 0, mvKey = 0;
static const char *lastAction = "none";

static void release(int pin) { pinMode(pin, INPUT); }
static void press(int pin) { digitalWrite(pin, LOW); pinMode(pin, OUTPUT_OPEN_DRAIN); digitalWrite(pin, LOW); }

static void beginStep() {
  stepStart = millis();
  if (queue_[qPos].pin >= 0) press(queue_[qPos].pin);
}
static bool startSeq(const Step *s, int n, const char *name) {
  if (qLen) return false;
  for (int i = 0; i < n; i++) queue_[i] = s[i];
  qLen = n; qPos = 0; lastAction = name;
  Serial.printf("[key] %s\n", name);
  beginStep();
  return true;
}
static void runSeq() {
  if (!qLen || millis() - stepStart < queue_[qPos].ms) return;
  if (queue_[qPos].pin >= 0) release(queue_[qPos].pin);
  if (++qPos >= qLen) { qLen = qPos = 0; return; }
  beginStep();
}
static int readMv(int pin) {
  uint32_t t = 0;
  for (int i = 0; i < 16; i++) t += analogReadMilliVolts(pin);
  return t / 16;
}

static const char PAGE[] PROGMEM = R"HTML(<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Intercom test</title>
<style>body{font:18px system-ui;background:#111;color:#eee;margin:0;padding:20px;max-width:480px;margin:auto}
button{width:100%;padding:20px;margin:8px 0;font-size:20px;border:0;border-radius:14px;background:#2563eb;color:#fff}
button.k{background:#16a34a}button.s{background:#444}button:disabled{opacity:.4}
.v{display:flex;gap:12px}.v div{flex:1;background:#222;border-radius:14px;padding:14px;text-align:center}
b{display:block;font-size:28px}#m{min-height:1.5em;color:#fbbf24}</style>
<h2>Intercom test</h2><div class="v"><div>Talk (5)<b id="t">-</b></div><div>Key (6)<b id="k">-</b></div></div>
<p id="m"></p><button onclick="g('talk')">Turn on the picture</button><button class="k" onclick="g('key')">Open the door</button>
<button class="s" onclick="g('both')">Picture + door (in order)</button>
<script>const $=i=>document.getElementById(i);
async function g(a){try{const r=await fetch('/press?a='+a,{method:'POST',headers:{'X-Diafon':'1'}});$('m').textContent=await r.text()}catch(e){$('m').textContent='No connection'}}
async function u(){try{const d=await(await fetch('/state')).json();$('t').textContent=(d.talk/1000).toFixed(2)+' V';$('k').textContent=(d.key/1000).toFixed(2)+' V';
document.querySelectorAll('button').forEach(b=>b.disabled=d.busy)}catch(e){$('m').textContent='No connection'}setTimeout(u,700)}u()</script></html>)HTML";

static void handlePress() {
  if (!server.hasHeader("X-Diafon")) { server.send(403, "text/plain; charset=utf-8", "Refused"); return; }
  static const Step talk[] = {{PIN_TALK, PRESS_MS}};
  static const Step key[]  = {{PIN_KEY, PRESS_MS}};
  static const Step both[] = {{PIN_TALK, PRESS_MS}, {-1, VIDEO_WAIT_MS}, {PIN_KEY, PRESS_MS}};
  const String a = server.arg("a");
  bool ok;
  if (a == "talk") ok = startSeq(talk, 1, "talk");
  else if (a == "key") ok = startSeq(key, 1, "door");
  else if (a == "both") ok = startSeq(both, 3, "talk+door");
  else { server.send(400, "text/plain; charset=utf-8", "Unknown command"); return; }
  server.send(ok ? 200 : 409, "text/plain; charset=utf-8", ok ? "Pressed" : "Busy");
}

static void drawStatic() {
  tft.fillScreen(TFT_BLACK);
  tft.setTextColor(TFT_YELLOW, TFT_BLACK); tft.drawString("DIAFON TEST", 10, 8, 4);
  tft.setTextColor(TFT_LIGHTGREY, TFT_BLACK);
  tft.drawString("Talk (5)", 10, 80, 2); tft.drawString("Door (6)", 170, 80, 2);
}
static void drawLive() {
  char b[40];
  tft.setTextPadding(300);
  tft.setTextColor(TFT_CYAN, TFT_BLACK);
  tft.drawString(WiFi.status() == WL_CONNECTED ? "http://" + WiFi.localIP().toString() : String("Waiting for Wi-Fi"), 10, 44, 4);
  tft.setTextPadding(140); tft.setTextColor(TFT_WHITE, TFT_BLACK);
  snprintf(b, sizeof b, "%d.%02d V", mvTalk / 1000, (mvTalk % 1000) / 10); tft.drawString(b, 10, 104, 4);
  snprintf(b, sizeof b, "%d.%02d V", mvKey / 1000, (mvKey % 1000) / 10);   tft.drawString(b, 170, 104, 4);
  tft.setTextPadding(300); tft.setTextColor(TFT_GREEN, TFT_BLACK);
  snprintf(b, sizeof b, "%s %s", qLen ? "PRESSING:" : "Last:", lastAction); tft.drawString(b, 10, 170, 4);
}

void setup() {
  release(PIN_TALK); release(PIN_KEY);           // first of all: pins passive
  Serial.begin(115200);
  analogSetPinAttenuation(PIN_TALK, ADC_11db); analogSetPinAttenuation(PIN_KEY, ADC_11db);
  tft.init(); tft.setRotation(1); drawStatic();
  WiFi.mode(WIFI_STA); WiFi.setSleep(false); WiFi.setAutoReconnect(true); WiFi.begin(WIFI_SSID, WIFI_PASS);
  static const char *hdr[] = {"X-Diafon"};
  server.collectHeaders(hdr, 1);
  server.on("/", HTTP_GET, [] { server.send_P(200, "text/html; charset=utf-8", PAGE); });
  server.on("/press", HTTP_POST, handlePress);
  server.on("/state", HTTP_GET, [] {
    char b[96]; snprintf(b, sizeof b, "{\"talk\":%d,\"key\":%d,\"busy\":%s,\"up\":%lu}", mvTalk, mvKey, qLen ? "true" : "false", millis() / 1000);
    server.send(200, "application/json", b);
  });
  server.begin();
  ArduinoOTA.setHostname("diafon-test"); ArduinoOTA.setPassword(OTA_PASS);
  ArduinoOTA.onStart([] { release(PIN_TALK); release(PIN_KEY); qLen = 0; });
  ArduinoOTA.begin();
}

void loop() {
  static uint32_t tMeas = 0, tWifi = 0;
  runSeq();
  server.handleClient();
  ArduinoOTA.handle();
  const uint32_t now = millis();
  if (now - tMeas > 400) {
    tMeas = now;
    if (!qLen) { mvTalk = readMv(PIN_TALK); mvKey = readMv(PIN_KEY); }
    drawLive();
  }
  if (WiFi.status() == WL_CONNECTED) tWifi = now;
  else if (now - tWifi > WIFI_RETRY_MS) { tWifi = now; WiFi.disconnect(); WiFi.begin(WIFI_SSID, WIFI_PASS); }
}
