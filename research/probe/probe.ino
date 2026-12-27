// Diafon probe firmware (Audio Bus Plus 001180, board A513_R8). ESP32-S3. For finding the microphone and speaker pins before soldering (find_mic.py, find_speaker.py).
// No audio; load firmware/diafon when done.
// GPIO5: talk key (1K), GPIO6: door key (1K), GND: common ground. Pressing = open-drain LOW, idle = INPUT.
// GPIO7: grey DATA line (2x22K + 4.7K). GPIO8: speaker (2x22K + 4.7K). GPIO9: microphone (100K). All three are only read.
// Line: 1200 baud, inverted, 8 bit ASCII. Decoded messages go to the server; press commands are accepted only with the shared key.
// TCP 3333: sample stream. Frame: "DFN7" / "DFN8" / "DFN9", u32 sequence, u32 ms, 1024 samples (20 kHz per channel, 8 bit).
#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoOTA.h>
#include <HTTPClient.h>
#include "esp_adc/adc_continuous.h"
#include "esp_adc/adc_cali.h"
#include "esp_adc/adc_cali_scheme.h"
#include "driver/gpio.h"
#include "freertos/stream_buffer.h"
#include "config.h"          // copy firmware/diafon/config.h here

static const int PIN_TALK = 5, PIN_KEY = 6;
static const gpio_num_t PIN_LINE = GPIO_NUM_7;
static const adc_channel_t CH[3] = {ADC_CHANNEL_6, ADC_CHANNEL_7, ADC_CHANNEL_8};   // GPIO7, 8, 9
static const uint32_t PRESS_MS = 300, VIDEO_WAIT_MS = 2500, WIFI_RETRY_MS = 10000, RATE = 60000, HEARTBEAT_MS = 20000;
static const float BIT = RATE / 3 / 1200.0f;            // samples per bit
static const int THRESHOLD = 40 << 4;                       // ~5 V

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
static volatile int rawNow[3], rawMin[3], rawMax[3];     // last 0.5 s

struct Message { uint32_t ms; char t[40]; };
static QueueHandle_t messages = nullptr;

static int toMv(int raw) { int mv = 0; if (cali) adc_cali_raw_to_voltage(cali, raw, &mv); return mv; }

// 1200 baud inverted serial decoder, fed sample by sample.
static void lineSample(int v) {
  static int state = 0, k = 0, n = 0; static uint8_t byte_ = 0; static uint32_t t = 0, idle = 0; static Message m;
  const bool high = v > THRESHOLD;
  if (state == 2) { if (!high) state = 0; return; }     // bad byte: wait until the line is idle
  if (state == 0) {
    if (high) { state = 1; t = 0; k = 0; byte_ = 0; idle = 0; return; }
    if (n && ++idle > 25 * RATE / 3 / 1000) {               // 25 ms of silence: end of message
      m.t[n] = 0; if (n >= 3) xQueueSend(messages, &m, 0);
      n = 0;
    }
    return;
  }
  t++;
  if (t < (uint32_t)((k + 0.5f) * BIT)) return;
  if (k == 0) { if (!high) { state = 0; return; } }
  else if (k <= 8) { if (!high) byte_ |= 1 << (k - 1); }
  else {
    if (high) { state = 2; n = 0; return; }
    if (n == 0) m.ms = millis();
    if (byte_ >= 32 && byte_ < 127 && n < (int)sizeof m.t - 1) m.t[n++] = byte_;
    state = 0; idle = 0; return;
  }
  k++;
}

static void adcTask(void *) {
  static uint8_t buf[1024];
  static Frame f[3]; int n[3] = {0, 0, 0}, mn[3] = {4095, 4095, 4095}, mx[3] = {0, 0, 0}; uint32_t seq[3] = {0, 0, 0}, win = millis();
  for (int c = 0; c < 3; c++) { memcpy(f[c].magic, "DFN7", 4); f[c].magic[3] = '7' + c; }
  for (;;) {
    uint32_t len = 0;
    if (adc_continuous_read(adc, buf, sizeof buf, &len, 100) != ESP_OK) continue;
    uint32_t sum[3] = {0, 0, 0}, cnt[3] = {0, 0, 0};
    for (uint32_t i = 0; i + SOC_ADC_DIGI_RESULT_BYTES <= len; i += SOC_ADC_DIGI_RESULT_BYTES) {
      const adc_digi_output_data_t *p = (const adc_digi_output_data_t *)&buf[i];
      const int c = (int)p->type2.channel - (int)CH[0];
      if (c < 0 || c > 2) continue;
      const int v = p->type2.data;
      if (c == 0) lineSample(v);
      sum[c] += v; cnt[c]++; if (v < mn[c]) mn[c] = v; if (v > mx[c]) mx[c] = v;
      f[c].s[n[c]++] = v >> 4;
      if (n[c] == (int)sizeof f[c].s) {
        n[c] = 0; f[c].seq = seq[c]++; f[c].ms = millis();
        if (streaming) {
          if (xStreamBufferSpacesAvailable(sb) >= sizeof f[c]) xStreamBufferSend(sb, &f[c], sizeof f[c], 0);
          else dropped = dropped + 1;
        }
      }
    }
    for (int c = 0; c < 3; c++) if (cnt[c]) rawNow[c] = sum[c] / cnt[c];
    if (millis() - win > 500) { for (int c = 0; c < 3; c++) { rawMin[c] = mn[c]; rawMax[c] = mx[c]; mn[c] = 4095; mx[c] = 0; } win = millis(); }
  }
}

// Sends messages and heartbeats to the server. Retries for 10 s so no message is lost.
static volatile uint32_t sentCount = 0, failedCount = 0;
static int post(const String &body) {
  HTTPClient h; h.setConnectTimeout(1500); h.setTimeout(2500);
  if (!h.begin(SERVER_URL)) return -1;
  h.addHeader("Content-Type", "application/json"); h.addHeader("X-Diafon-Key", DIAFON_KEY);
  const int status = h.POST(body); h.end(); return status;
}
static void reportTask(void *) {
  uint32_t lastBeat = 0; Message m;
  for (;;) {
    if (xQueueReceive(messages, &m, pdMS_TO_TICKS(500)) == pdTRUE) {
      bool ok = false;
      while (!ok && millis() - m.ms < 10000) {
        String t; for (const char *p = m.t; *p; p++) { if (*p == '"' || *p == '\\') t += '\\'; t += *p; }
        ok = WiFi.status() == WL_CONNECTED && post("{\"message\":\"" + t + "\",\"ageMs\":" + String(millis() - m.ms) + "}") == 200;
        if (!ok) delay(400);
      }
      if (ok) sentCount = sentCount + 1; else failedCount = failedCount + 1;
    } else if (WiFi.status() == WL_CONNECTED && (lastBeat == 0 || millis() - lastBeat > HEARTBEAT_MS)) {
      lastBeat = millis();
      post("{\"heartbeat\":true,\"powered\":" + String(digitalRead(PIN_TALK) && digitalRead(PIN_KEY) ? "true" : "false") + ",\"up\":" + String(millis() / 1000) + ",\"rssi\":" + String(WiFi.RSSI()) + "}");
    }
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
  adc_digi_pattern_config_t p[3] = {};
  for (int i = 0; i < 3; i++) { p[i].atten = ADC_ATTEN_DB_12; p[i].channel = CH[i]; p[i].unit = ADC_UNIT_1; p[i].bit_width = 12; }
  adc_continuous_config_t c = {}; c.pattern_num = 3; c.adc_pattern = p; c.sample_freq_hz = RATE;
  c.conv_mode = ADC_CONV_SINGLE_UNIT_1; c.format = ADC_DIGI_OUTPUT_FORMAT_TYPE2;
  if (adc_continuous_config(adc, &c) != ESP_OK) return false;
  adc_cali_curve_fitting_config_t k = {}; k.unit_id = ADC_UNIT_1; k.chan = CH[0]; k.atten = ADC_ATTEN_DB_12; k.bitwidth = ADC_BITWIDTH_12;
  adc_cali_create_scheme_curve_fitting(&k, &cali);
  sb = xStreamBufferCreate(96 * 1024, 1);
  messages = xQueueCreate(16, sizeof(Message));
  if (!sb || !messages || adc_continuous_start(adc) != ESP_OK) return false;
  xTaskCreatePinnedToCore(adcTask, "adc", 4096, nullptr, 10, nullptr, 1);
  xTaskCreatePinnedToCore(sendTask, "stream", 6144, nullptr, 3, nullptr, 0);
  xTaskCreatePinnedToCore(reportTask, "report", 8192, nullptr, 4, nullptr, 0);
  return true;
}
static bool lineOk = false;

static bool allowed() {
  const String k = server.header("X-Diafon-Key"); uint8_t diff = k.length() != strlen(DIAFON_KEY);
  for (size_t i = 0; i < strlen(DIAFON_KEY); i++) diff |= (i < k.length() ? k[i] : 0) ^ DIAFON_KEY[i];
  if (!diff) return true;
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
  const int p = server.hasArg("p") ? server.arg("p").toInt() : 7;                     // 7: line, 8: speaker, 9: microphone
  if (p < 7 || p > 9) { server.send(400, "text/plain", "p"); return; }
  const gpio_num_t g = (gpio_num_t)p; const int c = p - 7;
  const int before = toMv(rawNow[c]);
  gpio_pullup_en(g); delay(80); const int up = toMv(rawNow[c]);
  gpio_pullup_dis(g); delay(80);
  char b[96]; snprintf(b, sizeof b, "{\"p\":%d,\"idle\":%d,\"pullup\":%d,\"after\":%d}", p, before, up, toMv(rawNow[c]));
  server.send(200, "application/json", b);
}

void setup() {
  release(PIN_TALK); release(PIN_KEY);                 // first of all: pins passive
  Serial.begin(115200);
  WiFi.mode(WIFI_STA); WiFi.setSleep(false); WiFi.setAutoReconnect(true); WiFi.begin(WIFI_SSID, WIFI_PASS);
  lineOk = startLine();                                // after Wi-Fi: the stream socket needs the network stack
  static const char *hdr[] = {"X-Diafon-Key"};
  server.collectHeaders(hdr, 1);
  server.on("/", HTTP_GET, [] { server.send(200, "text/plain; charset=utf-8", "Diafon"); });
  server.on("/press", HTTP_POST, handlePress);
  server.on("/check", HTTP_POST, handleCheck);
  server.on("/state", HTTP_GET, [] {
    char b[360];
    snprintf(b, sizeof b, "{\"talk\":%d,\"key\":%d,\"line\":%d,\"lmin\":%d,\"lmax\":%d,\"spk\":[%d,%d,%d],\"mic\":[%d,%d,%d],\"sent\":%lu,\"failed\":%lu,\"lineOk\":%d,\"streaming\":%d,\"dropped\":%lu,\"busy\":%s,\"up\":%lu,\"heap\":%u}",
             digitalRead(PIN_TALK), digitalRead(PIN_KEY), toMv(rawNow[0]), toMv(rawMin[0]), toMv(rawMax[0]),
             toMv(rawNow[1]), toMv(rawMin[1]), toMv(rawMax[1]), toMv(rawNow[2]), toMv(rawMin[2]), toMv(rawMax[2]),
             (unsigned long)sentCount, (unsigned long)failedCount, lineOk, streaming,
             (unsigned long)dropped, qLen ? "true" : "false", millis() / 1000, (unsigned)ESP.getFreeHeap());
    server.send(200, "application/json", b);
  });
  server.begin();
  ArduinoOTA.setHostname("diafon"); ArduinoOTA.setPassword(OTA_PASS);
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
