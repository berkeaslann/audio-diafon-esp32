// Diafon main firmware (Audio Bus Plus 001180, board A513_R8). ESP32-S3.
// GPIO5: talk key (1K || 100 ohm), GPIO6: door key (1K), GND: common ground. Pressing = open-drain LOW, idle = INPUT.
// GPIO7: grey DATA line (2x22K + 4.7K), read only. GPIO8: speaker (2x22K + 4.7K), read around ~0.3 V with the internal pull-up.
// GPIO9: the microphone's 2.4 V side (100K). PWM output while talking, input otherwise.
// Line: 1200 baud, inverted, 8 bit ASCII. Decoded messages go to the server; press commands are accepted only with the shared key.
// TCP 3334: audio, 16 kHz s16le mono. The client sends the shared key + "\n", gets "OK\n", then speaker audio flows.
// The other way, frames: u8 type, u16 length, data. 1: start talking (hold the key), 2: audio, 3: release, 0: nothing.
#include <WiFi.h>
#include <WebServer.h>
#include <ArduinoOTA.h>
#include <HTTPClient.h>
#include "esp_adc/adc_continuous.h"
#include "esp_adc/adc_cali.h"
#include "esp_adc/adc_oneshot.h"
#include "esp_adc/adc_cali_scheme.h"
#include "driver/gpio.h"
#include "esp_timer.h"
#include "driver/i2s_std.h"
#include "freertos/stream_buffer.h"
#include "config.h"          // copy config.example.h to config.h and fill in your own values

static const int PIN_TALK = 5, PIN_KEY = 6, PIN_MIC = 9;
static const gpio_num_t PIN_LINE = GPIO_NUM_7;
static const adc_channel_t CH[2] = {ADC_CHANNEL_6, ADC_CHANNEL_7};   // GPIO7, 8
static const uint32_t ADC_RATE = 80000, ADC_ACTUAL = 2500000 / (2500000 / ADC_RATE);   // the divider is not exact: ~80645
static const adc_atten_t ATT = ADC_ATTEN_DB_12;         // the S3 does not accept different attenuation per channel (0x102)
static const uint32_t PRESS_MS = 300, VIDEO_WAIT_MS = 2500, WIFI_RETRY_MS = 10000, AUDIO_RATE = 16000, HEARTBEAT_MS = 20000;
static const uint32_t LINE_RATE = ADC_ACTUAL / 5;           // line samples per second (the speaker gets 4 times as many)
static const float BIT = LINE_RATE / 1200.0f;            // samples per bit
static const int THRESHOLD = 40 << 4;                       // ~5 V

WebServer server(80);
WiFiServer audioSrv(3334);

// confirm: the key is held until the unit reports on the line, with its own message, that it did the job (measured ~0.4 s); ms is the longest hold here.
// During the first seconds of ringing the unit may ignore a short press (counted at 2.1 s, opened at 3.0 s): holding opens it at the first possible moment.
// Safety: without confirmation by the 3rd second the key is released and pressed once more. No confirmation means the line is closed, so this cannot cut a call.
// The door key differs: the unit sends the door message ~0.5 s AFTER the key is RELEASED (measured in 3 recordings). So it is pressed briefly and confirmed while released.
enum : uint8_t { CONFIRM_OPEN = 1, CONFIRM_DOOR = 2 };
struct Step { int pin; uint32_t ms; uint8_t confirm; };  // pin < 0: just wait
struct Message { uint32_t ms; char t[40]; bool ours; int mv; };
static const uint32_t CONFIRM_MS = 1200, DOOR_CONFIRM_MS = 1800, RING_READY_MS = 3250;
static volatile uint32_t ringStart = 0;               // first message of the ringing call, 0: not ringing
static volatile uint8_t confirmed = 0; static volatile bool remoteHungUp = false;
static bool secondTry = false, pausing = false; static int lastConfirm = 0; static uint32_t lastHeldMs = 0;   // lastConfirm: 1 on the first press, 2 on the second, -1 never confirmed, -2 the other side hung up
static Step queue_[3];
static int qLen = 0, qPos = 0;
static uint32_t stepStart = 0;

static volatile bool talkRequested = false, keyHeld = false;
static volatile uint32_t pressedAt[2] = {0, 0};        // when the key went down, 0: not pressed (0: talk, 1: door)
static void release(int pin) { pinMode(pin, INPUT); pressedAt[pin == PIN_KEY] = 0; }
static void press(int pin) { digitalWrite(pin, LOW); pressedAt[pin == PIN_KEY] = millis() | 1; pinMode(pin, OUTPUT_OPEN_DRAIN); digitalWrite(pin, LOW); }
// Watchdog: the key must not stay down even if loop() or the audio task hangs. Runs every 100 ms in a separate timer task. A reboot releases the pins anyway.
static const uint32_t WATCHDOG_MS = 3500, WATCHDOG_TALK_MS = 62000;
static volatile uint32_t watchdogCount = 0, watchdogMs = 0;
static void watchdog(void *) {
  for (int i = 0; i < 2; i++) {
    const uint32_t b = pressedAt[i], g = millis() - b;
    if (b && g < 0x80000000u && g > (!i && keyHeld ? WATCHDOG_TALK_MS : WATCHDOG_MS)) { release(i ? PIN_KEY : PIN_TALK); watchdogMs = g; watchdogCount = watchdogCount + 1; }
  }
}
static void startWatchdog() { esp_timer_create_args_t a = {}; a.callback = watchdog; a.name = "key"; static esp_timer_handle_t t; if (esp_timer_create(&a, &t) == ESP_OK) esp_timer_start_periodic(t, 100000); }
static void beginStep() { secondTry = pausing = false; stepStart = millis(); if (queue_[qPos].pin >= 0) press(queue_[qPos].pin); }
static bool startSeq(const Step *s, int n) {
  if (qLen || (keyHeld && s[0].pin == PIN_TALK)) return false;
  for (int i = 0; i < n; i++) queue_[i] = s[i];
  qLen = n; qPos = 0; confirmed = 0; remoteHungUp = false; beginStep();
  return true;
}
static void nextStep() { if (++qPos >= qLen) qLen = qPos = 0; else beginStep(); }
static void runSeq() {
  if (!qLen) return;
  Step &a = queue_[qPos]; const uint32_t elapsed = millis() - stepStart;
  if (!a.confirm) { if (elapsed >= a.ms) { if (a.pin >= 0) release(a.pin); nextStep(); } return; }
  const bool done = confirmed & a.confirm;
  if (done || remoteHungUp) { release(a.pin); lastConfirm = done ? 1 + secondTry : -2; lastHeldMs = elapsed; if (done) nextStep(); else qLen = qPos = 0; return; }
  if (pausing) { if (elapsed >= 250) { pausing = false; stepStart = millis(); press(a.pin); } return; }
  if (a.confirm == CONFIRM_DOOR && elapsed >= PRESS_MS && pressedAt[1]) release(a.pin);
  if (elapsed < a.ms) return;
  release(a.pin); if (secondTry) { lastConfirm = -1; qLen = qPos = 0; return; }
  secondTry = pausing = true; a.ms = a.confirm == CONFIRM_DOOR ? DOOR_CONFIRM_MS : CONFIRM_MS; stepStart = millis();
}
static uint32_t ringRemaining() { const uint32_t b = ringStart, g = millis() - b; return b && g < RING_READY_MS ? RING_READY_MS - g : 0; }

// ---- Grey line ----
static adc_continuous_handle_t adc = nullptr;
static adc_cali_handle_t cali[2] = {};
static StreamBufferHandle_t sb = nullptr, mb = nullptr;    // sb: speaker to server, mb: server to microphone
static volatile bool streaming = false;
static volatile uint32_t dropped = 0;
static volatile int rawNow[2], rawMin[2], rawMax[2];     // last 0.5 s

static QueueHandle_t messages = nullptr;

static int toMv(int c, int raw) { int mv = 0; if (cali[c]) adc_cali_raw_to_voltage(cali[c], raw, &mv); return mv; }

// 1200 baud inverted serial decoder, fed sample by sample.
// Line messages read "to + from + action": flat + panel + 1 = bell, flat + security + 2 = call, panel + flat + 3/4 = talk/door key.
#define M_HANGUP "C" FLAT
#define M_TALK PANEL FLAT "3AUDIO"
#define M_DOOR PANEL FLAT "4AUDIO"
static bool startsWith(const char *t, const char *b) { return !strncmp(t, b, strlen(b)); }
// Who sent it: our unit's messages end with 00 or 01 after 0D, those from the panel and security end with 0D. The voltage differs too (mv, for the log only).
static void messageDone(Message &m, int n, uint8_t tail, uint32_t sum, uint32_t count) {
  m.t[n] = 0; m.ours = tail < 2; m.mv = count ? toMv(0, sum / count) : 0;
  if (n < 3) return;
  if (m.ours) {
    if (!strcmp(m.t, M_HANGUP) || startsWith(m.t, M_TALK)) confirmed = confirmed | CONFIRM_OPEN;
    else if (startsWith(m.t, M_DOOR)) confirmed = confirmed | CONFIRM_DOOR;
  } else if (!strcmp(m.t, M_HANGUP)) remoteHungUp = true;
  if (!strcmp(m.t, M_HANGUP)) ringStart = 0;
  else if (!m.ours && startsWith(m.t, FLAT) && (!ringStart || millis() - ringStart > 45000)) ringStart = m.ms;
  xQueueSend(messages, &m, 0);
}
static void lineSample(int v) {
  static int state = 0, k = 0, n = 0; static uint8_t byte_ = 0, tail = 255; static uint32_t t = 0, idle = 0, sum = 0, count = 0; static Message m;
  const bool high = v > THRESHOLD;
  if (state == 2) { if (!high) state = 0; return; }     // bad byte: wait until the line is idle
  if (state == 0) {
    if (high) { state = 1; t = 0; k = 0; byte_ = 0; idle = 0; return; }
    if (n && ++idle > 25 * LINE_RATE / 1000) {               // 25 ms of silence: end of message
      messageDone(m, n, tail, sum, count);
      n = 0; sum = count = 0; tail = 255;
    }
    return;
  }
  t++;
  if (t < (uint32_t)((k + 0.5f) * BIT)) return;
  if (high && k <= 8) { sum += v; count++; }
  if (k == 0) { if (!high) { state = 0; return; } }
  else if (k <= 8) { if (!high) byte_ |= 1 << (k - 1); }
  else {
    if (high) { state = 2; n = 0; sum = count = 0; tail = 255; return; }
    tail = byte_;
    if (n == 0) m.ms = millis();
    if (byte_ >= 32 && byte_ < 127 && n < (int)sizeof m.t - 1) m.t[n++] = byte_;
    state = 0; idle = 0; return;
  }
  k++;
}

static volatile uint32_t squeal = 0;                     // jumps between neighbouring samples: catches a squeal (2774 Hz), ignores the slowly fading click of the key
static volatile uint32_t loud = 0;                // speaker samples over the limit (fades within 8 ms)
static const int LOUD_LIMIT = 60;                        // ADC steps: ~0.5 V at the speaker
static void adcTask(void *) {
  static uint8_t buf[1024]; static int16_t audio[128];
  int mn[2] = {4095, 4095}, mx[2] = {0, 0}, ns = 0, sum4 = 0, count4 = 0; uint32_t win = millis(); float dc = 1300;
  for (;;) {
    uint32_t len = 0;
    if (adc_continuous_read(adc, buf, sizeof buf, &len, 100) != ESP_OK) continue;
    uint32_t sum[2] = {0, 0}, cnt[2] = {0, 0};
    for (uint32_t i = 0; i + SOC_ADC_DIGI_RESULT_BYTES <= len; i += SOC_ADC_DIGI_RESULT_BYTES) {
      const adc_digi_output_data_t *p = (const adc_digi_output_data_t *)&buf[i];
      const int c = (int)p->type2.channel - (int)CH[0];
      if (c < 0 || c > 1) continue;
      const int v = p->type2.data;
      sum[c] += v; cnt[c]++; if (v < mn[c]) mn[c] = v; if (v > mx[c]) mx[c] = v;
      if (c == 0) { lineSample(v); continue; }
      sum4 += v; if (++count4 < 4) continue;                  // average of four samples: 64 -> 16 kHz
      const float x = sum4 * 0.25f; sum4 = count4 = 0; dc += (x - dc) * 0.001f;
      { static uint32_t g = 0, o = 0, k = 0; static float prev = 0; if (fabsf(x - dc) > LOUD_LIMIT) g++; if (fabsf(x - prev) > 90) o++; prev = x; if (++k >= 64) { k = 0; loud = g; squeal = o; g = o = 0; } }   // 4 ms window
      int y = (int)((x - dc) * 16); y = y > 32767 ? 32767 : y < -32768 ? -32768 : y;
      audio[ns++] = y;
      if (ns == 128) {
        ns = 0;
        if (streaming) { if (xStreamBufferSpacesAvailable(sb) >= sizeof audio) xStreamBufferSend(sb, audio, sizeof audio, 0); else dropped = dropped + 1; }
      }
    }
    for (int c = 0; c < 2; c++) if (cnt[c]) rawNow[c] = sum[c] / cnt[c];
    if (millis() - win > 500) { for (int c = 0; c < 2; c++) { rawMin[c] = mn[c]; rawMax[c] = mx[c]; mn[c] = 4095; mx[c] = 0; } win = millis(); }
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
        ok = WiFi.status() == WL_CONNECTED && post("{\"message\":\"" + t + "\",\"ours\":" + (m.ours ? "true" : "false") + ",\"mv\":" + String(m.mv) + ",\"ageMs\":" + String(millis() - m.ms) + "}") == 200;
        if (!ok) delay(400);
      }
      if (ok) sentCount = sentCount + 1; else failedCount = failedCount + 1;
    } else if (WiFi.status() == WL_CONNECTED && (lastBeat == 0 || millis() - lastBeat > HEARTBEAT_MS)) {
      lastBeat = millis();
      post("{\"heartbeat\":true,\"powered\":" + String(digitalRead(PIN_TALK) && digitalRead(PIN_KEY) ? "true" : "false") + ",\"up\":" + String(millis() / 1000) + ",\"rssi\":" + String(WiFi.RSSI()) + "}");
    }
  }
}
// ---- Talking: 125 kHz PWM on GPIO9, through 100K to the microphone. The talk key is held the whole time. ----
// The PWM comes from I2S DMA (8 MHz bit clock = 160/20, divides evenly; 64 bits = one period). The squeal heard while holding the key was not caused by it
// but by the 1K on the talk key (the pin stayed at ~0.49 V); 100 ohm in parallel with the 1K fixed it.
static volatile uint32_t talkLast = 0, talkStart = 0;
static const uint32_t TALK_TIMEOUT_MS = 1000, TALK_MAX_MS = 60000, PWM_RATE = 125000;
static i2s_chan_handle_t tx = nullptr;
static bool micOn() {
  i2s_chan_config_t cc = I2S_CHANNEL_DEFAULT_CONFIG(I2S_NUM_0, I2S_ROLE_MASTER); cc.dma_desc_num = 8; cc.dma_frame_num = 250;
  if (i2s_new_channel(&cc, &tx, nullptr) != ESP_OK) { tx = nullptr; return false; }
  i2s_std_config_t c = {};
  c.clk_cfg = I2S_STD_CLK_DEFAULT_CONFIG(PWM_RATE); c.slot_cfg = I2S_STD_MSB_SLOT_DEFAULT_CONFIG(I2S_DATA_BIT_WIDTH_32BIT, I2S_SLOT_MODE_STEREO);
  c.gpio_cfg.mclk = c.gpio_cfg.bclk = c.gpio_cfg.ws = c.gpio_cfg.din = I2S_GPIO_UNUSED; c.gpio_cfg.dout = (gpio_num_t)PIN_MIC;
  if (i2s_channel_init_std_mode(tx, &c) == ESP_OK) {
    static uint32_t mid[500]; for (int i = 0; i < 500; i += 2) { mid[i] = 0xFFFFFFFF; mid[i + 1] = 0; }   // 50%: mid voltage from the very first moment
    size_t w; for (int i = 0; i < 8; i++) i2s_channel_preload_data(tx, mid, sizeof mid, &w);
    if (i2s_channel_enable(tx) == ESP_OK) return true;
  }
  i2s_del_channel(tx); tx = nullptr; return false;
}
static void micOff() {
  if (tx) { i2s_channel_disable(tx); i2s_del_channel(tx); tx = nullptr; }
  gpio_reset_pin((gpio_num_t)PIN_MIC); gpio_set_direction((gpio_num_t)PIN_MIC, GPIO_MODE_INPUT); gpio_set_pull_mode((gpio_num_t)PIN_MIC, GPIO_FLOATING);
}
// 5 ms of audio (80 samples, 16 kHz) -> 625 PWM periods. 64 steps, the rounding error carries over to the next period. The write blocks until the DMA is full.
static void writePwm(const int16_t *x) {
  static uint32_t out[1400]; static float phase = 0, error = 0; static int16_t prev = 0; int n = 0;
  for (int i = 0; i < 80; i++) {
    for (; phase < 1; phase += (float)AUDIO_RATE / PWM_RATE) {
      const float h = 32 + (prev + (x[i] - prev) * phase) * (30.0f / 32768) + error; const int q = constrain((int)lroundf(h), 0, 64); error = h - q;
      out[n++] = q >= 32 ? 0xFFFFFFFF : q ? 0xFFFFFFFFu << (32 - q) : 0; out[n++] = q <= 32 ? 0 : 0xFFFFFFFFu << (64 - q);
    }
    phase -= 1; prev = x[i];
  }
  size_t w; i2s_channel_write(tx, out, n * 4, &w, 100);
}
// Probe mode (frame 4: mode, duration/10 ms). Tells apart what happens on GPIO9 while the key is held briefly:
// 0 input, 1 PWM silent, 2 PWM 1 kHz tone (v[2]: level in percent), 4 LEDC 312 kHz 50%.
static volatile int probeMode = -1, cutAt = -1, probeLevel = 10; static volatile uint32_t probeMs = 0;
static void probe(int mode, uint32_t ms) {
  int16_t b[80] = {}; const bool pwm = mode == 1 || mode == 2;
  keyHeld = true; cutAt = -1;
  if (pwm && !micOn()) { keyHeld = false; return; }
  if (mode == 4) { ledcAttach(PIN_MIC, 312500, 8); ledcWrite(PIN_MIC, 128); }
  auto step = [&] { if (pwm) writePwm(b); else delay(5); };
  for (int i = 0; i < 60; i++) step();
  if (mode == 2) for (int i = 0; i < 80; i++) b[i] = (int16_t)(sinf(2 * PI * i / 16) * 327 * probeLevel);
  press(PIN_TALK);
  // The sharp part of the key click lasts ~25 ms, the slow part ~100 ms. Squeal is checked after 30 ms, the general limit after 120 ms.
  int over = 0; for (uint32_t t = millis(); millis() - t < ms;) { step(); over = (millis() - t > 30 && squeal > 16) || (millis() - t > 120 && loud > 16) ? over + 1 : 0; if (over >= 2) { cutAt = millis() - t; break; } }
  release(PIN_TALK); memset(b, 0, sizeof b); for (int i = 0; i < 8; i++) step();
  if (mode == 4) ledcDetach(PIN_MIC);
  micOff(); keyHeld = false;
}
static void micTask(void *) {
  static int16_t b[80];
  for (;;) {
    if (probeMode >= 0 && !qLen && !talkRequested) { probe(probeMode, probeMs); probeMode = -1; }
    if (!talkRequested || qLen) { delay(5); continue; }
    if (!micOn()) { talkRequested = false; micOff(); continue; }
    memset(b, 0, sizeof b); for (int i = 0; i < 4; i++) writePwm(b);
    keyHeld = true; press(PIN_TALK); cutAt = -1;
    const uint32_t start = millis(); int over = 0;             // if the speaker starts to squeal (~25 ms without a break) release the key at once, so it is not heard at home
    bool primed = false;                                    // buffer 100 ms so network jitter does not reach the audio
    while (talkRequested) {
      const uint32_t t = millis();
      if (t - talkLast > TALK_TIMEOUT_MS || t - talkStart > TALK_MAX_MS) { talkRequested = false; break; }
      if (!primed && xStreamBufferBytesAvailable(mb) >= 3200) primed = true;
      const size_t n = primed ? xStreamBufferReceive(mb, b, sizeof b, 0) : 0;
      if (n < sizeof b) { memset((uint8_t *)b + n, 0, sizeof b - n); primed = false; }
      writePwm(b);
      over = millis() - start > 30 && squeal > 16 ? over + 1 : 0;
      if (over >= 5) { cutAt = millis() - start; talkRequested = false; release(PIN_TALK); xStreamBufferReset(mb); break; }
    }
    for (size_t n; (n = xStreamBufferReceive(mb, b, sizeof b, 0)) > 0;) { memset((uint8_t *)b + n, 0, sizeof b - n); writePwm(b); }
    memset(b, 0, sizeof b); for (int i = 0; i < 6; i++) writePwm(b);
    release(PIN_TALK); keyHeld = false; micOff();
  }
}
static bool keyMatches(const char *k, size_t n) {
  uint8_t diff = n != strlen(DIAFON_KEY);
  for (size_t i = 0; i < strlen(DIAFON_KEY); i++) diff |= (i < n ? k[i] : 0) ^ DIAFON_KEY[i];
  return !diff;
}
static void frame(uint8_t type, const uint8_t *v, size_t n) {
  if (type == 1 && !talkRequested && !keyHeld) { xStreamBufferReset(mb); talkStart = talkLast = millis(); talkRequested = true; }
  else if (type == 2 && talkRequested) { talkLast = millis(); xStreamBufferSend(mb, v, n, 0); }
  else if (type == 3) talkRequested = false;
  else if (type == 4 && n == 3 && probeMode < 0) { probeMs = min(100, (int)v[1]) * 10; probeLevel = min(60, (int)v[2]); probeMode = v[0]; }
}
static void audioTask(void *) {
  static uint8_t g[4099], b[1280];                      // 40 ms: every Wi-Fi packet adds a click to the audio, so keep them few and far apart
  audioSrv.begin();
  for (;;) {
    WiFiClient c = audioSrv.accept();
    if (!c) { delay(30); continue; }
    c.setNoDelay(true); c.setTimeout(2000);
    char k[80]; const size_t kn = c.readBytesUntil('\n', k, sizeof k);
    if (!keyMatches(k, kn)) { c.stop(); continue; }
    c.print("OK\n"); xStreamBufferReset(sb); dropped = 0; streaming = true; size_t gn = 0;
    while (c.connected()) {
      while (c.available() > 0) {
        const size_t need = gn < 3 ? 3 : 3 + (g[1] | g[2] << 8);
        if (need > sizeof g) { c.stop(); break; }
        if (gn < need) { const int n = c.read(g + gn, need - gn); if (n <= 0) break; gn += n; }
        if (gn >= 3 && gn == (size_t)(3 + (g[1] | g[2] << 8))) { frame(g[0], g + 3, gn - 3); gn = 0; }
      }
      if (xStreamBufferBytesAvailable(sb) < sizeof b) { delay(4); continue; }
      const size_t n = xStreamBufferReceive(sb, b, sizeof b, 0);
      if (n && c.write(b, n) != n) break;
    }
    talkRequested = false; streaming = false; c.stop();
  }
}
static int adcStatus = -1;
static bool startLine() {
  adc_continuous_handle_cfg_t h = {}; h.max_store_buf_size = 16384; h.conv_frame_size = 1024;
  if ((adcStatus = adc_continuous_new_handle(&h, &adc)) != ESP_OK) return false;
  adc_digi_pattern_config_t p[5] = {};
  for (int i = 0; i < 5; i++) { p[i].atten = ATT; p[i].channel = CH[i < 4]; p[i].unit = ADC_UNIT_1; p[i].bit_width = 12; }
  adc_continuous_config_t c = {}; c.pattern_num = 5; c.adc_pattern = p; c.sample_freq_hz = ADC_RATE;
  c.conv_mode = ADC_CONV_SINGLE_UNIT_1; c.format = ADC_DIGI_OUTPUT_FORMAT_TYPE2;
  if ((adcStatus = adc_continuous_config(adc, &c)) != ESP_OK) return false;
  for (int i = 0; i < 2; i++) {
    adc_cali_curve_fitting_config_t k = {}; k.unit_id = ADC_UNIT_1; k.chan = CH[i]; k.atten = ATT; k.bitwidth = ADC_BITWIDTH_12;
    adc_cali_create_scheme_curve_fitting(&k, &cali[i]);
  }
  sb = xStreamBufferCreate(16 * 1024, 1); mb = xStreamBufferCreate(32 * 1024, 1);
  messages = xQueueCreate(16, sizeof(Message));
  if (!sb || !mb || !messages || adc_continuous_start(adc) != ESP_OK) return false;
  xTaskCreatePinnedToCore(adcTask, "adc", 4096, nullptr, 10, nullptr, 1);
  gpio_pullup_en(GPIO_NUM_8);                             // the audio swings both ways and needs a midpoint
  xTaskCreatePinnedToCore(audioTask, "audio", 6144, nullptr, 5, nullptr, 0);
  xTaskCreatePinnedToCore(micTask, "mic", 5120, nullptr, 6, nullptr, 1);
  xTaskCreatePinnedToCore(reportTask, "report", 8192, nullptr, 4, nullptr, 0);
  return true;
}
static bool lineOk = false;

static bool allowed() {
  const String k = server.header("X-Diafon-Key");
  if (keyMatches(k.c_str(), k.length())) return true;
  server.send(403, "text/plain; charset=utf-8", "Refused"); return false;
}
static void handlePress() {
  if (!allowed()) return;
  static Step talk[] = {{PIN_TALK, PRESS_MS}}; talk[0].ms = server.hasArg("ms") ? constrain(server.arg("ms").toInt(), 40, 1000) : PRESS_MS;
  const uint32_t hold = max(CONFIRM_MS, ringRemaining());
  const Step answer[]  = {{PIN_TALK, hold, CONFIRM_OPEN}};                    // answer while ringing
  const Step key[] = {{PIN_KEY, max(DOOR_CONFIRM_MS, ringRemaining()), CONFIRM_DOOR}};
  static const Step both[] = {{PIN_TALK, PRESS_MS}, {-1, VIDEO_WAIT_MS}, {PIN_KEY, DOOR_CONFIRM_MS, CONFIRM_DOOR}};
  const String a = server.arg("a");
  bool ok;
  if (a == "talk") ok = startSeq(talk, 1);
  else if (a == "answer") ok = startSeq(answer, 1);
  else if (a == "watchdog") { if (qLen || keyHeld) ok = false; else { press(PIN_TALK); delay(5000); ok = !pressedAt[0]; } }   // watchdog test: blocks loop on purpose
  else if (a == "key") ok = startSeq(key, 1);
  else if (a == "both") ok = startSeq(both, 3);
  else { server.send(400, "text/plain; charset=utf-8", "Unknown command"); return; }
  server.send(ok ? 200 : 409, "text/plain; charset=utf-8", ok ? "Pressed" : "Busy");
}
// Idle voltage of the key pins, once at boot (before continuous ADC starts): [idle, with the internal pull-down]. Gives the line's pull-up resistance.
static int keyRaw[2][2] = {};
static void measureKeys() {
  adc_oneshot_unit_handle_t u; adc_oneshot_unit_init_cfg_t uc = {}; uc.unit_id = ADC_UNIT_1; if (adc_oneshot_new_unit(&uc, &u) != ESP_OK) return;
  adc_oneshot_chan_cfg_t cc = {}; cc.atten = ATT; cc.bitwidth = ADC_BITWIDTH_12;
  for (int i = 0; i < 2; i++) {
    const adc_channel_t c = (adc_channel_t)(ADC_CHANNEL_4 + i); const gpio_num_t g = (gpio_num_t)(PIN_TALK + i); adc_oneshot_config_channel(u, c, &cc);
    for (int k = 0; k < 2; k++) { if (k) gpio_pulldown_en(g); else gpio_pulldown_dis(g); delay(20); int t = 0, v; for (int n = 0; n < 32; n++) { adc_oneshot_read(u, c, &v); t += v; } keyRaw[i][k] = t / 32; }
    gpio_pulldown_dis(g);
  }
  adc_oneshot_del_unit(u); release(PIN_TALK); release(PIN_KEY);
}
// Resistor check: reads with the internal ~42K pull-up on and off. p=7: ~300 mV if the 4.7K is fine. p=8: the same (~295 with the line open, ~330 if broken).
static void handleCheck() {
  if (!allowed()) return;
  if (server.arg("p") == "5") { char t[90]; snprintf(t, sizeof t, "{\"talk\":[%d,%d],\"key\":[%d,%d]}", toMv(0, keyRaw[0][0]), toMv(0, keyRaw[0][1]), toMv(0, keyRaw[1][0]), toMv(0, keyRaw[1][1])); server.send(200, "application/json", t); return; }
  const int p = server.hasArg("p") ? server.arg("p").toInt() : 7;
  if (p < 7 || p > 8) { server.send(400, "text/plain", "p"); return; }
  const gpio_num_t g = (gpio_num_t)p; const int c = p - 7;
  gpio_pullup_dis(g); delay(80); const int idle = toMv(c, rawNow[c]);
  gpio_pullup_en(g); delay(80); const int up = toMv(c, rawNow[c]);
  if (p == 7) gpio_pullup_dis(g);
  char b[80]; snprintf(b, sizeof b, "{\"p\":%d,\"idle\":%d,\"pullup\":%d}", p, idle, up);
  server.send(200, "application/json", b);
}

void setup() {
  release(PIN_TALK); release(PIN_KEY);                 // first of all: pins passive
  measureKeys(); startWatchdog();
  Serial.begin(115200);
  WiFi.mode(WIFI_STA); WiFi.setSleep(false); WiFi.setAutoReconnect(true); WiFi.begin(WIFI_SSID, WIFI_PASS);
  lineOk = startLine();                                // after Wi-Fi: the audio socket needs the network stack
  static const char *hdr[] = {"X-Diafon-Key"};
  server.collectHeaders(hdr, 1);
  server.on("/", HTTP_GET, [] { server.send(200, "text/plain; charset=utf-8", "Diafon"); });
  server.on("/press", HTTP_POST, handlePress);
  server.on("/check", HTTP_POST, handleCheck);
  server.on("/state", HTTP_GET, [] {
    char b[480];
    snprintf(b, sizeof b, "{\"talk\":%d,\"key\":%d,\"line\":%d,\"lmin\":%d,\"lmax\":%d,\"spk\":[%d,%d,%d],\"talking\":%d,\"cut\":%d,\"confirm\":%d,\"heldMs\":%lu,\"watchdog\":[%lu,%lu],\"sent\":%lu,\"failed\":%lu,\"lineOk\":%d,\"adcStatus\":%d,\"rssi\":%d,\"txPower\":%d,\"streaming\":%d,\"dropped\":%lu,\"busy\":%s,\"up\":%lu,\"heap\":%u}",
             digitalRead(PIN_TALK), digitalRead(PIN_KEY), toMv(0, rawNow[0]), toMv(0, rawMin[0]), toMv(0, rawMax[0]),
             toMv(1, rawNow[1]), toMv(1, rawMin[1]), toMv(1, rawMax[1]), keyHeld, cutAt, lastConfirm, (unsigned long)lastHeldMs, (unsigned long)watchdogCount, (unsigned long)watchdogMs,
             (unsigned long)sentCount, (unsigned long)failedCount, lineOk, adcStatus, (int)WiFi.RSSI(), (int)WiFi.getTxPower(), streaming,
             (unsigned long)dropped, qLen ? "true" : "false", millis() / 1000, (unsigned)ESP.getFreeHeap());
    server.send(200, "application/json", b);
  });
  server.begin();
  ArduinoOTA.setHostname("diafon"); ArduinoOTA.setPassword(OTA_PASS);
  ArduinoOTA.onStart([] { talkRequested = false; release(PIN_TALK); release(PIN_KEY); qLen = 0; });
  ArduinoOTA.begin();
}
void loop() {
  static uint32_t tWifi = 0;
  runSeq();
  server.handleClient();
  ArduinoOTA.handle();
  const uint32_t now = millis();
  if (WiFi.status() == WL_CONNECTED) {
    tWifi = now;
    // Good signal: lower the transmit power, smaller supply pulses and less crackle in the audio.
    static uint32_t tPower = 0; static float average = 0;
    if (now - tPower > 2000) {
      tPower = now; const int g = WiFi.RSSI(); average = average ? average * 0.8f + g * 0.2f : g;
      const wifi_power_t wanted = average > -58 ? WIFI_POWER_8_5dBm : average > -66 ? WIFI_POWER_13dBm : WIFI_POWER_19_5dBm;
      if (WiFi.getTxPower() != wanted) WiFi.setTxPower(wanted);
    }
  }
  else if (now - tWifi > WIFI_RETRY_MS) { tWifi = now; WiFi.disconnect(); WiFi.begin(WIFI_SSID, WIFI_PASS); }
  delay(1);
}
