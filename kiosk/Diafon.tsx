import React, { useEffect, useRef, useState } from 'react';
import { Check, Hand, LockOpen, PhoneMissed } from 'lucide-react';

// Diafon: covers the screen during a bell or security call, shows the result briefly, then closes.
type Answer = { who: string; kind: 'door' | 'handling' | 'intercom' | 'answer'; ts: number; auto?: boolean };
type Call = { id: string; type: 'bell' | 'security'; startedAt: number; count: number; answer: Answer | null };
type State = { call: Call | null; connected: boolean; history: { ts: number; type: string; answer: Answer | null }[]; now: number };

const HEADERS = { 'X-Diafon-Device': 'kiosk', 'Content-Type': 'application/json' };
const RESULT_MS = 8000;

const clockTime = (t: number) => new Date(t).toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' });
const resultText = (c: Answer | null) =>
  !c ? 'Cevaplanmadı' : c.auto ? 'Zil çaldı, kapı açıldı' : c.kind === 'door' ? `${c.who} kapıyı açtı` : c.kind === 'intercom' ? 'Evdeki diafondan cevaplandı' : c.kind === 'answer' ? `${c.who} cevapladı` : `${c.who} bakıyor`;

export default function Diafon() {
  const [state, setState] = useState<State | null>(null);
  const [result, setResult] = useState<{ answer: Answer | null; type: Call['type']; startedAt: number } | null>(null);
  const [message, setMessage] = useState('');
  const [opening, setOpening] = useState(false);
  const previous = useRef<Call | null>(null);
  const hideTimer = useRef<number | null>(null);

  useEffect(() => {
    let stopped = false;
    let aborter: AbortController;
    (async () => {
      while (!stopped) {
        aborter = new AbortController();
        let watchdog = 0;
        const feed = () => { window.clearTimeout(watchdog); watchdog = window.setTimeout(() => aborter.abort(), 40000); };
        try {
          feed();
          const r = await fetch('/api/diafon/stream', { headers: HEADERS, signal: aborter.signal });
          if (r.ok && r.body) {
            const reader = r.body.getReader();
            const decoder = new TextDecoder();
            let b = '';
            for (;;) {
              const { done, value } = await reader.read();
              if (done) break;
              feed();
              b += decoder.decode(value, { stream: true });
              let i;
              while ((i = b.indexOf('\n\n')) >= 0) {
                const p = b.slice(0, i);
                b = b.slice(i + 2);
                if (p.startsWith('data: ')) setState(JSON.parse(p.slice(6)));
              }
            }
          }
        } catch { /* reconnect */ }
        window.clearTimeout(watchdog);
        if (!stopped) await new Promise((r) => setTimeout(r, 2000));
      }
    })();
    return () => { stopped = true; aborter?.abort(); };
  }, []);

  // Show the result for a few seconds once the call is answered or over.
  useEffect(() => {
    if (!state) return;
    const c = state.call;
    const o = previous.current;
    if (c && !c.answer) { setResult(null); if (o?.id !== c.id) setMessage(''); }
    const opened = c?.answer?.auto && c.id !== o?.id ? c : null;   // opened by itself: there was no ringing screen before it
    if (opened || (o && !o.answer && (!c || c.id !== o.id || c.answer))) {
      const e = (opened ?? o)!;
      const answer = c?.id === e.id ? c.answer : state.history.find((g) => g.ts === e.startedAt)?.answer ?? null;
      setResult({ answer, type: e.type, startedAt: e.startedAt });
      if (hideTimer.current) window.clearTimeout(hideTimer.current);
      hideTimer.current = window.setTimeout(() => setResult(null), RESULT_MS);
    }
    previous.current = c;
  }, [state]);

  const c = state?.call && !state.call.answer ? state.call : null;
  if (!c && !result) return null;

  const send = async (action: string) => {
    if (opening) return;
    setOpening(true);
    setMessage(action === 'door' ? 'Açılıyor...' : '');
    try {
      const d = await (await fetch(`/api/diafon/${action}`, { method: 'POST', headers: HEADERS, body: '{}' })).json();
      if (!d.ok) setMessage(d.text || 'Olmadı, tekrar dene');
    } catch { setMessage('Sunucuya ulaşamadım, tekrar dene'); }
    setOpening(false);
  };

  if (!c && result) {
    const missed = !result.answer;
    return (
      <div className="fixed inset-0 z-[100] flex flex-col items-center justify-center gap-6 bg-[#020617]/95 text-slate-100 font-sans select-none" onClick={() => setResult(null)}>
        <div className={`h-32 w-32 rounded-full flex items-center justify-center ${missed ? 'bg-red-500/20 text-red-300' : 'bg-emerald-500/20 text-emerald-300'}`}>
          {missed ? <PhoneMissed size={60} /> : result.answer!.kind === 'handling' ? <Hand size={60} /> : <Check size={68} />}
        </div>
        <div className="text-6xl font-semibold tracking-tight text-center px-12">{resultText(result.answer)}</div>
        <div className="text-3xl text-slate-400">{result.type === 'bell' ? 'Sokak kapısı' : 'Site güvenliği'}, {clockTime(result.startedAt)}</div>
      </div>
    );
  }

  return (
    <div className="fixed inset-0 z-[100] flex flex-col justify-between bg-[#122a63] text-white font-sans select-none p-14">
      <div className="flex items-start justify-between gap-8">
        <div>
          <div className="flex items-center gap-7">
            <span className="h-6 w-6 rounded-full bg-white animate-ping" />
            <h1 className="text-7xl font-semibold tracking-tight">{c!.type === 'bell' ? 'Kapı çalıyor' : 'Güvenlik arıyor'}</h1>
          </div>
          <p className="mt-5 text-3xl text-blue-100/80">
            {c!.type === 'bell' ? 'Sokak kapısından zile basıldı' : 'Site güvenliği diafondan arıyor'}{c!.count > 1 ? `, ${c!.count} kez` : ''}
          </p>
        </div>
        <div className="text-5xl font-medium tabular-nums text-blue-100/80">{clockTime(c!.startedAt)}</div>
      </div>
      <div className="flex flex-col gap-6">
        <div className="h-10 text-center text-3xl text-amber-200" role="status">{message}</div>
        <div className="flex gap-6">
          {c!.type === 'bell' && (
            <button disabled={opening} onClick={() => send('door')} className="flex-[2] h-60 rounded-[2rem] bg-emerald-500 text-white text-6xl font-semibold flex items-center justify-center gap-8 transition-transform active:scale-[0.98] disabled:opacity-60">
              <LockOpen size={72} /> Kapıyı aç
            </button>
          )}
          <button disabled={opening} onClick={() => send('handling')} className="flex-1 h-60 rounded-[2rem] bg-white/15 text-white text-4xl font-medium flex items-center justify-center gap-5 transition-transform active:scale-[0.98] disabled:opacity-60">
            <Hand size={48} /> Ben bakıyorum
          </button>
        </div>
      </div>
    </div>
  );
}
