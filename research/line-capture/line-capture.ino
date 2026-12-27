// Diafon line capture (Audio Bus Plus 001180, board A513_R8). ESP32-S3, no display.
// GPIO5: talk key (1K in series), GPIO6: door key (1K in series), GND: common ground.
// GPIO7: grey DATA line, 2x22K on top + 4.7K to GND (ratio 0.0965). Listen only, the line is never driven.
// TCP 3333: raw samples, 40 kHz, 8 bit. Frame: "DFN1", u32 sequence, u32 ms, 1024 samples.
#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoOTA.h>
#include "esp_adc/adc_continuous.h"
#include "esp_adc/adc_cali.h"
#include "esp_adc/adc_cali_scheme.h"
#include "driver/gpio.h"
#include "freertos/stream_buffer.h"
#include "config.h"          // copy firmware/diafon/config.h here

static const int PIN_TALK = 5, PIN_KEY = 6;
static const gpio_num_t PIN_LINE = GPIO_NUM_7;
static const adc_channel_t LINE_CH = ADC_CHANNEL_6;   // GPIO7
static const uint32_t PRESS_MS = 300, VIDEO_WAIT_MS = 2500, WIFI_RETRY_MS = 10000, RATE = 40000;

WebServer server(80);
WiFiServer streamSrv(3333);

struct Step { int pin; uint32_t ms; };                // pin < 0: just wait
static Step queue_[3];
static int qLen = 0, qPos = 0;
static uint32_t stepStart = 0;

static void release(int pin) { pinMode(pin, INPUT); }
static void press(int pin) { digitalWrite(pin, LOW); pinMode(pin, OUTPUT_OPEN_DRAIN); digitalWrite(pin, LOW); }
static void beginStep() { stepStart = millis(); if (queue_[qPos].pin >= 0) press(queue_[qPos].pin); }
static bool startSeq(const Step *s, int n) {
  if (qLen) return false;
  for (int i = 0; i < n; i++) queue_[i] = s[i];
  qLen = n; qPos = 0; beginStep();
  return true;
}
static void runSeq() {
  if (!qLen || millis() - stepStart < queue_[qPos].ms) return;
  if (queue_[qPos].pin >= 0) release(queue_[qPos].pin);
  if (++qPos >= qLen) { qLen = qPos = 0; return; }
  beginStep();
}

// ---- Grey line ----
struct __attribute__((packed)) Frame { char magic[4]; uint32_t seq, ms; uint8_t s[1024]; };
static adc_continuous_handle_t adc = nullptr;
static adc_cali_handle_t cali = nullptr;
static StreamBufferHandle_t sb = nullptr;
static volatile bool streaming = false;
static volatile uint32_t dropped = 0;
static volatile int rawNow = 0, rawMin = 0, rawMax = 0;   // last 0.5 s

static int toMv(int raw) { int mv = 0; if (cali) adc_cali_raw_to_voltage(cali, raw, &mv); return mv; }

static void adcTask(void *) {
  static uint8_t buf[1024];
  static Frame f = {{'D', 'F', 'N', '1'}, 0, 0, {0}};
  int n = 0, mn = 4095, mx = 0; uint32_t seq = 0, win = millis();
  for (;;) {
    uint32_t len = 0;
    if (adc_continuous_read(adc, buf, sizeof buf, &len, 100) != ESP_OK) continue;
    uint32_t sum = 0, cnt = 0;
    for (uint32_t i = 0; i + SOC_ADC_DIGI_RESULT_BYTES <= len; i += SOC_ADC_DIGI_RESULT_BYTES) {
      const adc_digi_output_data_t *p = (const adc_digi_output_data_t *)&buf[i];
      if (p->type2.channel != LINE_CH) continue;
      const int v = p->type2.data;
      sum += v; cnt++; if (v < mn) mn = v; if (v > mx) mx = v;
      f.s[n++] = v >> 4;
      if (n == (int)sizeof f.s) {
        n = 0; f.seq = seq++; f.ms = millis();
        if (streaming) {
          if (xStreamBufferSpacesAvailable(sb) >= sizeof f) xStreamBufferSend(sb, &f, sizeof f, 0);
          else dropped = dropped + 1;
        }
      }
    }
    if (cnt) rawNow = sum / cnt;
    if (millis() - win > 500) { rawMin = mn; rawMax = mx; mn = 4095; mx = 0; win = millis(); }
  }
}
static void sendTask(void *) {
  static uint8_t b[1440];
  streamSrv.begin();
  for (;;) {
    WiFiClient c = streamSrv.accept();
    if (!c) { delay(50); continue; }
    c.setNoDelay(true);
    xStreamBufferReset(sb); dropped = 0; streaming = true;
    while (c.connected()) {
      const size_t n = xStreamBufferReceive(sb, b, sizeof b, pdMS_TO_TICKS(200));
      if (n && c.write(b, n) != n) break;
    }
    streaming = false; c.stop(); delay(50);
  }
}
static bool startLine() {
  adc_continuous_handle_cfg_t h = {}; h.max_store_buf_size = 16384; h.conv_frame_size = 1024;
  if (adc_continuous_new_handle(&h, &adc) != ESP_OK) return false;
  adc_digi_pattern_config_t p = {}; p.atten = ADC_ATTEN_DB_12; p.channel = LINE_CH; p.unit = ADC_UNIT_1; p.bit_width = 12;
  adc_continuous_config_t c = {}; c.pattern_num = 1; c.adc_pattern = &p; c.sample_freq_hz = RATE;
  c.conv_mode = ADC_CONV_SINGLE_UNIT_1; c.format = ADC_DIGI_OUTPUT_FORMAT_TYPE2;
  if (adc_continuous_config(adc, &c) != ESP_OK) return false;
  adc_cali_curve_fitting_config_t k = {}; k.unit_id = ADC_UNIT_1; k.chan = LINE_CH; k.atten = ADC_ATTEN_DB_12; k.bitwidth = ADC_BITWIDTH_12;
  adc_cali_create_scheme_curve_fitting(&k, &cali);
  sb = xStreamBufferCreate(96 * 1024, 1);
  if (!sb || adc_continuous_start(adc) != ESP_OK) return false;
  xTaskCreatePinnedToCore(adcTask, "adc", 4096, nullptr, 10, nullptr, 1);
  xTaskCreatePinnedToCore(sendTask, "stream", 6144, nullptr, 3, nullptr, 0);
  return true;
}
static bool lineOk = false;

static const char PAGE[] PROGMEM = R"HTML(<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Intercom test</title>
<style>body{font:18px system-ui;background:#111;color:#eee;margin:0;padding:20px;max-width:480px;margin:auto}
button{width:100%;padding:20px;margin:8px 0;font-size:20px;border:0;border-radius:14px;background:#2563eb;color:#fff}
button.k{background:#16a34a}button.s{background:#444}button:disabled{opacity:.4}
.v{display:flex;gap:12px}.v div{flex:1;background:#222;border-radius:14px;padding:14px;text-align:center}
b{display:block;font-size:24px}#m{min-height:1.5em;color:#fbbf24}</style>
<h2>Intercom test</h2><div class="v"><div>Talk<b id="t">-</b></div><div>Key<b id="k">-</b></div><div>Grey (7)<b id="l">-</b></div></div>
<p id="m"></p><button onclick="g('talk')">Turn on the picture</button><button class="k" onclick="g('key')">Open the door</button>
<button class="s" onclick="g('both')">Picture + door (in order)</button>
<script>const $=i=>document.getElementById(i);
async function g(a){try{const r=await fetch('/press?a='+a,{method:'POST',headers:{'X-Diafon':'1'}});$('m').textContent=await r.text()}catch(e){$('m').textContent='No connection'}}
async function u(){try{const d=await(await fetch('/state')).json();$('t').textContent=d.talk?'ok':'0 V';$('k').textContent=d.key?'ok':'0 V';
$('l').textContent=(d.line/1000).toFixed(2)+' V';document.querySelectorAll('button').forEach(b=>b.disabled=d.busy)}catch(e){$('m').textContent='No connection'}setTimeout(u,700)}u()</script></html>)HTML";

static bool allowed() {
  if (server.hasHeader("X-Diafon")) return true;
  server.send(403, "text/plain; charset=utf-8", "Refused"); return false;
}
static void handlePress() {
  if (!allowed()) return;
  static const Step talk[] = {{PIN_TALK, PRESS_MS}};
  static const Step key[]  = {{PIN_KEY, PRESS_MS}};
  static const Step both[] = {{PIN_TALK, PRESS_MS}, {-1, VIDEO_WAIT_MS}, {PIN_KEY, PRESS_MS}};
  const String a = server.arg("a");
  bool ok;
  if (a == "talk") ok = startSeq(talk, 1);
  else if (a == "key") ok = startSeq(key, 1);
  else if (a == "both") ok = startSeq(both, 3);
  else { server.send(400, "text/plain; charset=utf-8", "Unknown command"); return; }
  server.send(ok ? 200 : 409, "text/plain; charset=utf-8", ok ? "Pressed" : "Busy");
}
// Resistor check: looks at the 4.7K with the internal ~45K pull-up. ~0.3 V if right, ~1.6 V if reversed, ~3 V if not connected.
static void handleCheck() {
  if (!allowed()) return;
  const int before = toMv(rawNow);
  gpio_pullup_en(PIN_LINE); delay(80); const int up = toMv(rawNow);
  gpio_pullup_dis(PIN_LINE); delay(80);
  char b[80]; snprintf(b, sizeof b, "{\"idle\":%d,\"pullup\":%d,\"after\":%d}", before, up, toMv(rawNow));
  server.send(200, "application/json", b);
}

void setup() {
  release(PIN_TALK); release(PIN_KEY);                 // first of all: pins passive
  Serial.begin(115200);
  WiFi.mode(WIFI_STA); WiFi.setSleep(false); WiFi.setAutoReconnect(true); WiFi.begin(WIFI_SSID, WIFI_PASS);
  lineOk = startLine();                                // after Wi-Fi: the stream socket needs the network stack
  static const char *hdr[] = {"X-Diafon"};
  server.collectHeaders(hdr, 1);
  server.on("/", HTTP_GET, [] { server.send_P(200, "text/html; charset=utf-8", PAGE); });
  server.on("/press", HTTP_POST, handlePress);
  server.on("/check", HTTP_POST, handleCheck);
  server.on("/state", HTTP_GET, [] {
    char b[220];
    snprintf(b, sizeof b, "{\"talk\":%d,\"key\":%d,\"line\":%d,\"lmin\":%d,\"lmax\":%d,\"lineOk\":%d,\"streaming\":%d,\"dropped\":%lu,\"busy\":%s,\"up\":%lu,\"heap\":%u}",
             digitalRead(PIN_TALK), digitalRead(PIN_KEY), toMv(rawNow), toMv(rawMin), toMv(rawMax), lineOk, streaming,
             (unsigned long)dropped, qLen ? "true" : "false", millis() / 1000, (unsigned)ESP.getFreeHeap());
    server.send(200, "application/json", b);
  });
  server.begin();
  ArduinoOTA.setHostname("diafon-test"); ArduinoOTA.setPassword(OTA_PASS);
  ArduinoOTA.onStart([] { release(PIN_TALK); release(PIN_KEY); qLen = 0; });
  ArduinoOTA.begin();
}
void loop() {
  static uint32_t tWifi = 0;
  runSeq();
  server.handleClient();
  ArduinoOTA.handle();
  const uint32_t now = millis();
  if (WiFi.status() == WL_CONNECTED) tWifi = now;
  else if (now - tWifi > WIFI_RETRY_MS) { tWifi = now; WiFi.disconnect(); WiFi.begin(WIFI_SSID, WIFI_PASS); }
  delay(1);
}
