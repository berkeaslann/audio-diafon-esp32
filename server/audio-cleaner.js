// Intercom audio cleaner: streamed 16 kHz s16le mono. Removes clicks, 200-3600 Hz band, notches 800 Hz and harmonics, reduces steady hiss,
// then levels the speech: the unit's speaker signal is far too quiet for a phone and differs between the street panel and security. Latency 32 ms. Speech stays above the hiss floor and passes; the floor is tracked continuously.
const N = 512, H = 256, B = N / 2 + 1, RATE = 16000;
const WINDOW = Float64Array.from({ length: N }, (_, i) => Math.sin(Math.PI * (i + 0.5) / N));   // applied twice, adds up to 1
const COS = Float64Array.from({ length: N / 2 }, (_, i) => Math.cos(2 * Math.PI * i / N)), SIN = Float64Array.from({ length: N / 2 }, (_, i) => Math.sin(2 * Math.PI * i / N));
function fft(re, im, inverse) {
  for (let i = 1, j = 0; i < N; i++) { let b = N >> 1; for (; j & b; b >>= 1) j ^= b; j ^= b; if (i < j) { let t = re[i]; re[i] = re[j]; re[j] = t; t = im[i]; im[i] = im[j]; im[j] = t; } }
  for (let u = 2; u <= N; u <<= 1) for (let i = 0, a = N / u; i < N; i += u) for (let k = 0; k < u / 2; k++) {
    const c = COS[k * a], s = inverse ? SIN[k * a] : -SIN[k * a], p = i + k, q = p + u / 2, x = re[q] * c - im[q] * s, y = re[q] * s + im[q] * c;
    re[q] = re[p] - x; im[q] = im[p] - y; re[p] += x; im[p] += y;
  }
  if (inverse) for (let i = 0; i < N; i++) { re[i] /= N; im[i] /= N; }
}
function biquad(type, f, q) {
  const w = 2 * Math.PI * f / RATE, c = Math.cos(w), al = Math.sin(w) / (2 * q), a0 = 1 + al;
  const b = type === "highpass" ? [(1 + c) / 2, -(1 + c), (1 + c) / 2] : type === "lowpass" ? [(1 - c) / 2, 1 - c, (1 - c) / 2] : [1, -2 * c, 1];
  const [b0, b1, b2, a1, a2] = [b[0] / a0, b[1] / a0, b[2] / a0, -2 * c / a0, (1 - al) / a0]; let x1 = 0, x2 = 0, y1 = 0, y2 = 0;
  return (x) => { const y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2; x2 = x1; x1 = x; y2 = y1; y1 = y; return y; };
}
// Automatic level: every speech frame moves the gain towards `target`; pauses keep it, so hiss is not pulled up between words.
// `maxGain` and `maxHiss` (rms of the remaining hiss after the gain) are the upper limits. LIMIT rounds off loud sounds such as the opening beep.
// Speech must stay SPEECH times above the hiss floor's power for HOLD frames (16 ms each); Wi-Fi crackle is shorter than a syllable.
const LIMIT = 9000, START_GAIN = 4, SPEECH = 5, HOLD = 5;
module.exports = function createCleaner({ floor = 0.2, oversubtract = 1.5, level = true, target: wanted = 2200, maxGain = 30, maxHiss = 150 } = {}) {
  const chain = [biquad("highpass", 200, 0.71), biquad("highpass", 200, 0.71), biquad("lowpass", 3600, 0.71), biquad("lowpass", 3600, 0.71), ...[800, 1600, 2400, 3200].map((f) => biquad("notch", f, 25))];
  let input = new Float64Array(N), output = new Float64Array(N), filled = 0, deviation = 60, o1 = 0, o2 = 0;
  const power = new Float64Array(B), gains = new Float64Array(B).fill(1), minimum = new Float64Array(B).fill(Infinity), candidate = new Float64Array(B).fill(Infinity); let frames = 0;
  let gain = level ? START_GAIN : 1, applied = gain, speech = 0, hiss = 0, rawSpeech = 0, speechFrames = 0, above = 0;
  const re = new Float64Array(N), im = new Float64Array(N), target = new Float64Array(B);
  const clean = function (chunk) {
    const n = chunk.length >> 1, out = [];
    for (let i = 0; i < n; i++) {
      let x = chunk.readInt16LE(i * 2);
      // Click: a sample that breaks away from its neighbours (Wi-Fi bursts). Speech does not jump this fast.
      const predicted = 2 * o1 - o2, diff = Math.abs(x - o1); if (diff > 6 * deviation && Math.abs(x - predicted) > 6 * deviation) { const y = o1; deviation += Math.min(diff, 8 * deviation) * 0.002; x = y; } else deviation += (Math.max(8, diff * 1.25) - deviation) * 0.002;
      o2 = o1; o1 = x; for (const s of chain) x = s(x);
      input[N - H + filled++] = x; if (filled < H) continue; filled = 0;
      for (let k = 0; k < N; k++) { re[k] = input[k] * WINDOW[k]; im[k] = 0; } fft(re, im, false);
      const newWindow = ++frames % 94 === 0;                 // lowest value over ~1.5 s: the hiss floor
      let heard = 0, quiet = 0;
      for (let k = 0; k < B; k++) {
        const p = re[k] * re[k] + im[k] * im[k]; power[k] = frames === 1 ? p : power[k] * 0.8 + p * 0.2; if (power[k] < candidate[k]) candidate[k] = power[k];
        if (newWindow) { minimum[k] = candidate[k]; candidate[k] = power[k]; } const t = Math.min(minimum[k], candidate[k]) * 1.8; if (k > 9 && k < 109) { heard += p; quiet += t; }   // 300-3400 Hz
        target[k] = Math.max(floor, 1 - Math.sqrt(oversubtract * t / (0.5 * p + 0.5 * power[k] + 1e-9)));
      }
      for (let k = 0; k < B; k++) { const g = (target[Math.max(0, k - 1)] + 2 * target[k] + target[Math.min(B - 1, k + 1)]) / 4; gains[k] += (g - gains[k]) * (g > gains[k] ? 0.7 : 0.25); re[k] *= gains[k]; im[k] *= gains[k]; if (k && k < N / 2) { re[N - k] = re[k]; im[N - k] = -im[k]; } }
      fft(re, im, true); for (let k = 0; k < N; k++) output[k] += re[k] * WINDOW[k];
      const from = applied; let ramp = H;
      if (level) {
        let e = 0; for (let k = 0; k < H; k++) e += output[k] * output[k]; const rms = Math.sqrt(e / H);
        above = frames > 12 && heard > SPEECH * quiet ? above + 1 : 0;
        if (above >= HOLD) {
          speech = rms > speech ? speech + (rms - speech) * 0.5 : speech + (rms - speech) * 0.02; rawSpeech += heard; speechFrames++;
          const g = Math.max(1, Math.min(maxGain, maxHiss / Math.max(hiss, 1), wanted / Math.max(speech, 1)));
          gain = g < gain ? g : Math.min(g, gain * 1.12);      // down at once, up ~6 dB in 100 ms
        } else if (heard < 1.5 * quiet) hiss += (rms - hiss) * (hiss ? 0.05 : 1);
        applied = Math.max(Math.min(1, gain), Math.min(gain, 1.6 * wanted / Math.max(rms, 1))); if (applied < from) ramp = 32;   // sudden loud sound (key click, beep): turn down within 2 ms
      }
      const b = Buffer.alloc(H * 2); for (let k = 0; k < H; k++) { const v = output[k] * (from + (applied - from) * Math.min(1, k / ramp)); b.writeInt16LE(Math.round(level ? LIMIT * Math.tanh(v / LIMIT) : Math.max(-32768, Math.min(32767, v))), k * 2); } out.push(b);
      output.copyWithin(0, H); output.fill(0, N - H); input.copyWithin(0, H);
    }
    return Buffer.concat(out);
  };
  // For the log, numbers only: seconds of speech, its level at the board (rms), the remaining hiss, the gain.
  clean.stats = () => ({ seconds: speechFrames * H / RATE, speech: Math.round(Math.sqrt(rawSpeech / (speechFrames || 1)) / 256), hiss: Math.round(hiss), gain: +gain.toFixed(1) });
  return clean;
};
if (require.main === module) {                               // node audio-cleaner.js input.wav output.wav
  const fs = require("fs"), g = fs.readFileSync(process.argv[2]), t = module.exports(), p = [g.subarray(0, 44)]; for (let i = 44; i < g.length; i += 1280) p.push(t(g.subarray(i, Math.min(g.length, i + 1280))));
  const c = Buffer.concat(p); c.writeUInt32LE(c.length - 8, 4); c.writeUInt32LE(c.length - 44, 40); fs.writeFileSync(process.argv[3], c);
}
