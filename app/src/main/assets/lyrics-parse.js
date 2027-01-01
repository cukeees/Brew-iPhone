globalThis.brewParse = (function(raw) {
/* Brew — lyrics parsing & export
   Understands:
   - Word-timing JSON: { words:[{text,start,end}], lyrics:"[00:12.34]line…" }  (section markers like "[Chorus]" allowed in words)
   - Line/word JSON: { lines:[{start|time|startTimeMs, text|words, words:[…]}] }, Spotify-style, Whisper-style segments
   - LRC (standard + enhanced <mm:ss.xx> word tags), LRCLIB { syncedLyrics }
   - Plain text (unsynced)
   Output model: { synced, kind:'word'|'line'|'plain', lines:[{start,end,text,section,words:[{text,start,end,space}]|null}] } */
const Lyrics = (() => {
  const START_KEYS = ['start', 'startTime', 'start_time', 'startTimeMs', 'startMs', 'start_ms', 'time', 'timeMs', 'begin', 'beginTime', 'ts', 't', 'timestamp', 'offset', 's'];
  const END_KEYS = ['end', 'endTime', 'end_time', 'endTimeMs', 'endMs', 'end_ms', 'finish', 'stop', 'te', 'e'];
  const TEXT_KEYS = ['text', 'word', 'words', 'line', 'content', 'lyric', 'lyrics', 'value', 'w', 'txt', 'v'];
  const WORDLIST_KEYS = ['words', 'syllables', 'syllabus', 'syllable', 'parts', 'tokens', 'segments', 'chars', 'items'];
  const LINE_KEYS = ['lines', 'lyrics', 'synced', 'syncedLyrics', 'data', 'result', 'segments', 'verses', 'items', 'content'];
  const SECTION_RE = /^\s*\[([^\]]+)\]\s*$/;
  const TIMETAG_RE = /^\d+:\d+([.:,]\d+)?$/;

  const isNum = v => typeof v === 'number' && isFinite(v);
  const r3 = v => Math.round(v * 1000) / 1000;

  function parseTime(v, lrc) {
    if (typeof v === 'number') return isFinite(v) ? v : NaN;
    if (typeof v !== 'string') return NaN;
    const s = v.trim();
    if (/^-?\d+(\.\d+)?$/.test(s)) return parseFloat(s);
    let m;
    if (lrc && (m = s.match(/^(\d+):(\d+)(?:[.:,](\d+))?$/))) return (+m[1]) * 60 + (+m[2]) + (m[3] ? parseFloat('0.' + m[3]) : 0);
    if ((m = s.match(/^(?:(\d+):)?(\d+):(\d+)(?:[.,](\d+))?$/))) return (+(m[1] || 0)) * 3600 + (+m[2]) * 60 + (+m[3]) + (m[4] ? parseFloat('0.' + m[4]) : 0);
    return NaN;
  }

  function pick(o, keys) {
    for (const k of keys) if (o[k] != null && o[k] !== '') return { k, v: o[k] };
    return null;
  }
  // returns { v (seconds or raw), ms (explicit ms key) }
  function pickTime(o, keys) {
    const p = pick(o, keys);
    if (!p) return { v: NaN, ms: false };
    const ms = /ms$/i.test(p.k);
    const v = parseTime(p.v, false);
    return { v: ms && isFinite(v) ? v / 1000 : v, ms, colon: typeof p.v === 'string' && p.v.includes(':') };
  }
  function pickText(o) {
    for (const k of TEXT_KEYS) if (typeof o[k] === 'string') return o[k];
    return null;
  }
  const hasTime = o => o && typeof o === 'object' && START_KEYS.some(k => o[k] != null);
  const isMarker = s => SECTION_RE.test(s) && !TIMETAG_RE.test(SECTION_RE.exec(s)[1]);

  /* ---------- text layout (plain or LRC-ish) ---------- */
  function parseEnhanced(s) {
    if (!/<\d+:\d+(?:[.:]\d+)?>/.test(s)) return { text: s.trim(), words: null };
    const toks = s.split(/(<\d+:\d+(?:[.:]\d+)?>)/);
    const words = [];
    let t = NaN;
    for (const tok of toks) {
      const m = tok.match(/^<(.+)>$/);
      if (m) {
        t = parseTime(m[1], true);
        const last = words[words.length - 1];
        if (last && !isFinite(last.end)) last.end = t;
        continue;
      }
      if (!tok) continue;
      if (!tok.trim()) { if (words.length) words[words.length - 1].text += tok; continue; }
      words.push({ text: tok, start: t, end: NaN });
      t = NaN;
    }
    return { text: words.map(w => w.text).join('').trim(), words };
  }

  // Lines of text with optional [mm:ss.xx] tags → [{text,start,section,words?}], plus meta
  function parseTextLines(text) {
    const out = [], meta = {};
    let offset = 0, section = null, timed = 0;
    for (const raw of String(text || '').split(/\r?\n/)) {
      let rest = raw, m;
      const times = [], tags = [];
      while ((m = rest.match(/^\s*\[([^\]]*)\]/))) { tags.push(m[1]); rest = rest.slice(m[0].length); }
      for (const tg of tags) {
        const t = TIMETAG_RE.test(tg.trim()) ? parseTime(tg, true) : NaN;
        if (isFinite(t)) { times.push(t); continue; }
        const mm = tg.match(/^(ti|ar|al|au|by|offset|length|re|ve|la|id|lang|tool|#)\s*:(.*)$/i);
        if (mm && !rest.trim()) {
          const k = mm[1].toLowerCase();
          meta[k] = mm[2].trim();
          if (k === 'offset') offset = (parseFloat(mm[2]) || 0) / 1000;
        } else if (!rest.trim()) section = tg.trim();
      }
      if (times.length) timed++;
      const { text: lt, words } = parseEnhanced(rest);
      if (!times.length) {
        if (lt) { out.push({ text: lt, start: NaN, section, words }); section = null; }
        continue;
      }
      for (const t of times) {
        out.push({ text: lt, start: t, section: lt ? section : null, words: words ? words.map(w => ({ ...w })) : null });
      }
      if (lt) section = null;
    }
    if (offset) for (const l of out) {
      if (isFinite(l.start)) l.start -= offset;
      if (l.words) for (const w of l.words) { w.start -= offset; w.end -= offset; }
    }
    return { lines: out, meta, timed };
  }

  /* ---------- word helpers ---------- */
  function wordsFrom(list, autoScale = true) {
    const words = [];
    let anyMs = false, anyColon = false;
    for (const w of list) {
      if (!w || typeof w !== 'object') continue;
      const text = pickText(w);
      if (text == null || !String(text).trim()) continue;
      const s = pickTime(w, START_KEYS), e = pickTime(w, END_KEYS);
      anyMs = anyMs || s.ms; anyColon = anyColon || s.colon;
      words.push({ text: String(text), start: s.v, end: e.v, part: !!(w.part || w.isPart || w.connected || w.joined) });
    }
    if (autoScale && !anyMs && !anyColon) scaleIfMs(words);
    words.explicit = anyMs || anyColon;
    return words;
  }
  function scaleIfMs(items) {
    let max = 0;
    for (const it of items) { if (isFinite(it.start)) max = Math.max(max, it.start); if (isFinite(it.end)) max = Math.max(max, it.end); }
    if (max > 3000) for (const it of items) { it.start /= 1000; it.end /= 1000; }
  }
  function fillWordTimes(ws, lineStart, lineEnd) {
    const n = ws.length;
    if (!n) return;
    for (const w of ws) { if (!isFinite(w.start)) w.start = NaN; if (!isFinite(w.end)) w.end = NaN; }
    if (!isFinite(ws[0].start) && isFinite(lineStart)) ws[0].start = lineStart;
    let i = 0;
    while (i < n) {
      if (isFinite(ws[i].start)) { i++; continue; }
      let j = i;
      while (j < n && !isFinite(ws[j].start)) j++;
      const prev = ws[i - 1];
      const a = prev ? (isFinite(prev.end) && prev.end > prev.start ? prev.end : prev.start + 0.25) : (j < n ? ws[j].start - 0.3 * (j - i) : 0);
      const b = j < n ? ws[j].start : (isFinite(lineEnd) && lineEnd > a ? lineEnd : a + 0.3 * (j - i));
      const step = (b - a) / (j - i + (j < n ? 0 : 0));
      for (let k = i; k < j; k++) ws[k].start = a + step * (k - i);
      i = j;
    }
    for (let k = 0; k < n; k++) {
      const w = ws[k], nx = ws[k + 1];
      if (!isFinite(w.end) || w.end <= w.start) w.end = nx ? Math.max(nx.start, w.start + 0.05) : (isFinite(lineEnd) && lineEnd > w.start ? lineEnd : w.start + 0.4);
    }
  }
  const norm = s => String(s).toLowerCase().normalize('NFKD').replace(/[^\p{L}\p{N}]+/gu, '');

  // Map timed words onto a text layout, tolerant of small mismatches.
  function alignToLayout(words, layout) {
    const ws = words.filter(w => !w.marker);
    const out = [];
    let wi = 0, matched = 0, total = 0;
    for (const L of layout) {
      const toks = L.text.split(/\s+/).filter(Boolean);
      const lw = [];
      for (let k = 0; k < toks.length; k++) {
        const tok = toks[k], nt = norm(tok);
        total++;
        let p = -1;
        if (wi < ws.length) {
          if (!nt || norm(ws[wi].text) === nt) { p = wi; if (nt) matched++; }
          else {
            for (let j = wi + 1; j < Math.min(ws.length, wi + 4); j++) if (norm(ws[j].text) === nt) { p = j; matched++; break; }
            if (p < 0) {
              const nn = toks[k + 1] ? norm(toks[k + 1]) : null;
              p = nn && norm(ws[wi].text) === nn ? -2 : wi;
            }
          }
        }
        if (p >= 0) { lw.push({ text: tok, start: ws[p].start, end: ws[p].end }); wi = p + 1; }
        else lw.push({ text: tok, start: NaN, end: NaN });
      }
      out.push({ text: L.text, start: L.start, words: lw.length ? lw : null, section: L.section });
    }
    const leftover = ws.slice(wi);
    return { lines: out, quality: total ? matched / total : 0, leftover };
  }
  function bucketByTime(words, layout) {
    const ws = words.filter(w => !w.marker);
    const timed = layout.filter(l => isFinite(l.start)).sort((a, b) => a.start - b.start);
    const out = timed.map(l => ({ text: l.text, start: l.start, words: [], section: l.section }));
    let li = 0;
    for (const w of ws) {
      while (li + 1 < out.length && w.start >= out[li + 1].start - 0.12) li++;
      if (out[li]) out[li].words.push({ text: w.text, start: w.start, end: w.end });
    }
    for (const l of out) { if (!l.words.length) l.words = null; }
    return out;
  }
  function groupByGaps(words) {
    const out = [];
    let cur = null, section = null;
    for (const w of words) {
      if (w.marker) { if (cur) { out.push(cur); cur = null; } section = w.marker; continue; }
      const prev = cur && cur.words[cur.words.length - 1];
      const gap = prev ? w.start - (isFinite(prev.end) ? prev.end : prev.start) : 0;
      const n = cur ? cur.words.length : 0;
      const brk = !cur || gap > 0.85 || (gap > 0.32 && n >= 5) || n >= 10 || (prev && /[.!?]["'”’)\]]*$/.test(prev.text.trim()) && n >= 2);
      if (brk) { if (cur) out.push(cur); cur = { words: [], section, start: NaN }; section = null; }
      cur.words.push({ text: w.text, start: w.start, end: w.end, part: w.part });
    }
    if (cur) out.push(cur);
    return out;
  }

  function fromWordList(list, layoutText) {
    const words = wordsFrom(list);
    for (const w of words) if (isMarker(w.text)) w.marker = SECTION_RE.exec(w.text)[1].trim();
    const real = words.filter(w => !w.marker);
    fillWordTimes(real);
    // carry marker times
    for (let i = 0; i < words.length; i++) if (words[i].marker && !isFinite(words[i].start)) words[i].start = (words.slice(i).find(w => !w.marker) || {}).start;
    const layout = layoutText ? parseTextLines(layoutText).lines.filter(l => l.text) : [];
    if (layout.length) {
      const a = alignToLayout(words, layout);
      const timedLayout = layout.filter(l => isFinite(l.start)).length;
      if (a.quality < 0.6 && timedLayout >= layout.length * 0.8) return bucketByTime(words, layout);
      if (a.leftover.length) a.lines.push(...groupByGaps(a.leftover));
      return a.lines;
    }
    return groupByGaps(words);
  }

  /* ---------- JSON ---------- */
  function findLineArray(o, depth = 0) {
    if (Array.isArray(o)) return o.length && o.some(x => typeof x === 'string' || (x && typeof x === 'object' && (hasTime(x) || pickText(x) != null))) ? o : null;
    if (!o || typeof o !== 'object' || depth > 4) return null;
    for (const k of LINE_KEYS) if (o[k] && typeof o[k] === 'object') { const r = findLineArray(o[k], depth + 1); if (r) return r; }
    for (const k in o) if (o[k] && typeof o[k] === 'object' && !LINE_KEYS.includes(k)) { const r = findLineArray(o[k], depth + 1); if (r) return r; }
    return null;
  }
  function looksLikeFlatWords(arr) {
    const items = arr.filter(x => x && typeof x === 'object');
    if (items.length < 25) return false;
    const texts = items.map(pickText).filter(t => t != null);
    const single = texts.filter(t => !/\S\s+\S/.test(t.trim())).length;
    return single / Math.max(1, texts.length) > 0.9 && !items.some(it => WORDLIST_KEYS.some(k => Array.isArray(it[k])));
  }

  function fromJSON(obj, layoutText, prefer) {
    if (obj && typeof obj === 'object' && !Array.isArray(obj)) {
      const wl = obj.words || obj.word_segments || obj.wordSegments || obj.wordTimings;
      if (Array.isArray(wl) && wl.length && wl.some(hasTime)) {
        const own = [obj.lyrics, obj.text, obj.plainLyrics, obj.layout].find(v => typeof v === 'string' && v.trim());
        return fromWordList(wl, prefer && layoutText && layoutText.trim() ? layoutText : (own || layoutText));
      }
      for (const k of ['syncedLyrics', 'lrc', 'lyrics', 'text']) {
        if (typeof obj[k] === 'string' && /\[\d+:\d+/.test(obj[k])) return parseTextLines(obj[k]).lines;
      }
    }
    const arr = findLineArray(obj);
    if (!arr) {
      const plain = obj && typeof obj === 'object' ? [obj.plainLyrics, obj.lyrics, obj.text].find(v => typeof v === 'string') : null;
      if (plain) return parseTextLines(plain).lines;
      throw new Error('No lyric lines found in this JSON');
    }
    if (looksLikeFlatWords(arr)) return fromWordList(arr, layoutText);
    const lines = [];
    let anyMs = false, anyColon = false;
    for (const o of arr) {
      if (typeof o === 'string') { lines.push({ text: o, start: NaN }); continue; }
      if (!o || typeof o !== 'object') continue;
      const wlist = WORDLIST_KEYS.map(k => o[k]).find(v => Array.isArray(v) && v.length && typeof v[0] === 'object');
      const words = wlist ? wordsFrom(wlist, false) : null;
      let text = pickText(o);
      if (text == null && words) text = words.map(w => w.text).join(words.some(w => /\s$/.test(w.text)) ? '' : ' ');
      const s = pickTime(o, START_KEYS), e = pickTime(o, END_KEYS);
      anyMs = anyMs || s.ms; anyColon = anyColon || s.colon;
      lines.push({ text: text || '', start: s.v, end: e.v, words: words && words.length ? words : null, section: typeof o.section === 'string' ? o.section : null, bg: !!(o.background || o.bg) });
    }
    if (!anyMs && !anyColon) {
      const all = [...lines];
      for (const l of lines) if (l.words && !l.words.explicit) all.push(...l.words);
      let max = 0;
      for (const it of all) for (const v of [it.start, it.end]) if (isFinite(v)) max = Math.max(max, v);
      if (max > 3000) for (const it of all) { it.start /= 1000; it.end /= 1000; }
    } else for (const l of lines) if (l.words && !l.words.explicit) scaleIfMs(l.words);
    return lines;
  }

  /* ---------- finalize ---------- */
  function finalize(lines, fallbackLayout) {
    lines = (lines || []).filter(Boolean);
    const timed = lines.filter(l => isFinite(l.start) || (l.words && l.words.some(w => isFinite(w.start))));
    if (!timed.length) {
      const plain = lines.length ? lines : (fallbackLayout ? parseTextLines(fallbackLayout).lines : []);
      const pl = plain.filter(l => l.text && l.text.trim()).map(l => ({ text: l.text.trim(), section: l.section || null, start: NaN, end: NaN, words: null }));
      if (!pl.length) return null;
      return { synced: false, kind: 'plain', lines: pl };
    }
    for (const l of timed) {
      if (l.words && l.words.length) {
        fillWordTimes(l.words, l.start, l.end);
        if (isFinite(l.words[0].start)) l.start = l.words[0].start;
        const raw = l.words.some(w => /^\s|\s$/.test(w.text));
        l.words.forEach((w, i) => {
          const nx = l.words[i + 1];
          w.space = w.part ? false : raw ? (/\s$/.test(w.text) || (nx && /^\s/.test(nx.text))) : true;
        });
        l.words.forEach(w => { w.text = w.text.trim(); });
        l.words = l.words.filter(w => w.text);
        if (!l.words.length) l.words = null;
        else l.text = l.words.map((w, i) => w.text + (w.space && i < l.words.length - 1 ? ' ' : '')).join('');
      }
    }
    timed.sort((a, b) => a.start - b.start);
    for (let i = 0; i < timed.length; i++) {
      const l = timed[i], nx = timed[i + 1];
      const lw = l.words && l.words[l.words.length - 1];
      let end = isFinite(l.end) && l.end > l.start ? l.end : (lw ? lw.end : (nx ? nx.start : l.start + 5));
      if (!l.words && nx && end > nx.start) end = nx.start;
      if (!l.words && nx && (!isFinite(l.end) || l.end <= l.start)) end = nx.start;
      l.end = end;
    }
    const out = timed.filter(l => l.text && l.text.trim()).map(l => ({
      start: r3(Math.max(0, l.start)), end: r3(Math.max(0, l.end)), text: l.text.trim(), section: l.section || null, bg: !!l.bg,
      words: l.words ? l.words.map(w => ({ text: w.text, start: r3(Math.max(0, w.start)), end: r3(Math.max(0, w.end)), space: w.space })) : null
    }));
    if (!out.length) return null;
    return { synced: true, kind: out.some(l => l.words) ? 'word' : 'line', lines: out };
  }

  /* ---------- public ---------- */
  function parse(raw, filename = '', layoutText = '', opts = {}) {
    const s = String(raw).replace(/^﻿/, '');
    const trimmed = s.trim();
    if (!trimmed) throw new Error('The file is empty');
    let lines;
    if (/\.lrc$/i.test(filename)) lines = parseTextLines(trimmed).lines;
    else if (/^[\[{]/.test(trimmed)) {
      let obj, ok = true;
      try { obj = JSON.parse(trimmed); } catch (e) {
        ok = false;
        if (/\[\d+:\d+/.test(trimmed) || !/^\{/.test(trimmed)) lines = parseTextLines(trimmed).lines;
        else throw new Error('Not valid JSON: ' + e.message);
      }
      if (ok) lines = fromJSON(obj, layoutText, opts.preferLayout);
    } else lines = parseTextLines(trimmed).lines;
    const res = finalize(lines, layoutText);
    if (!res) throw new Error('No lyrics found in this file');
    return res;
  }
  function plain(text) {
    return finalize(parseTextLines(text).lines.map(l => ({ ...l, start: NaN })), '');
  }
  function lrcTime(t) {
    t = Math.max(0, t);
    const m = Math.floor(t / 60), s = t - m * 60;
    return `${String(m).padStart(2, '0')}:${s.toFixed(2).padStart(5, '0')}`;
  }
  function shifted(lyr, offset) {
    const sh = t => r3(Math.max(0, t + (offset || 0)));
    return lyr.lines.map(l => ({ ...l, start: sh(l.start), end: sh(l.end), words: l.words ? l.words.map(w => ({ ...w, start: sh(w.start), end: sh(w.end) })) : null }));
  }
  // Same shape as word-timing JSON files: { lyrics:"[mm:ss.xx]line", words:[{text,start,end}] }
  function toJSON(lyr, offset, meta = {}) {
    const lines = shifted(lyr, offset);
    const text = [], words = [];
    for (const l of lines) {
      if (l.section) { text.push(`[${l.section}]`); words.push({ text: `[${l.section}]`, start: l.start, end: l.start }); }
      text.push(`[${lrcTime(l.start)}]${l.text}`);
      if (l.words) for (const w of l.words) words.push({ text: w.text, start: w.start, end: w.end });
    }
    const out = { title: meta.title || undefined, artist: meta.artist || undefined, lyrics: text.join('\n'), words };
    if (!words.filter(w => !isMarker(w.text)).length) out.lines = lines.map(l => ({ start: l.start, end: l.end, text: l.text }));
    return JSON.stringify(out, null, 2);
  }
  function toLRC(lyr, offset, meta = {}) {
    const lines = shifted(lyr, offset);
    const out = [];
    if (meta.title) out.push(`[ti:${meta.title}]`);
    if (meta.artist) out.push(`[ar:${meta.artist}]`);
    if (meta.album) out.push(`[al:${meta.album}]`);
    for (const l of lines) {
      if (l.words) out.push(`[${lrcTime(l.start)}]` + l.words.map((w, i) => `<${lrcTime(w.start)}>${w.text}${w.space && i < l.words.length - 1 ? ' ' : ''}`).join('') + ` <${lrcTime(l.words[l.words.length - 1].end)}>`);
      else out.push(`[${lrcTime(l.start)}]${l.text}`);
    }
    return out.join('\n');
  }
  function toText(lyr) {
    const out = [];
    for (const l of lyr.lines) { if (l.section) out.push(`[${l.section}]`); out.push(l.text); }
    return out.join('\n');
  }
  // ad-libs = anything in (round) or [square] brackets inside a line. Shown smaller, under the line.
  // adlibFlags(words) -> [true/false per word];  splitAdlibs("go (go) higher") -> ["go higher", "(go)"]
  function adlibFlags(words) {
    let depth = 0;
    return words.map(w => {
      const t = String(w.text || ''), open = (t.match(/[([]/g) || []).length, close = (t.match(/[)\]]/g) || []).length;
      const ad = depth > 0 || open > 0;
      depth = Math.max(0, depth + open - close);
      return ad;
    });
  }
  function splitAdlibs(text) {
    const ad = [];
    const main = String(text || '').replace(/\s*[([][^)\]]*(?:[)\]]|$)/g, m => { ad.push(m.trim()); return ' '; }).replace(/\s+/g, ' ').trim();
    return [main, ad.join(' ')];
  }
  return { parse, plain, toJSON, toLRC, toText, lrcTime, adlibFlags, splitAdlibs };
})();
if (typeof module !== 'undefined') module.exports = Lyrics;

const obj = JSON.parse(raw.replace(/^\uFEFF/,''));
let input = obj && obj.model && Array.isArray(obj.model.lines) ? obj.model : obj;
if (Array.isArray(input) && input.length && input.every(w => w && (w.word || w.text) && !w.words && (w.word || w.end != null) && !/\s/.test(String(w.word || w.text).trim()))) input = {words:input};
const rows = Array.isArray(input) ? input : input && (input.lines || input.segments);
if (Array.isArray(rows)) for (const line of rows) {
  if (line && Array.isArray(line.words) && line.words.length && !line.text)
    line.text = line.words.map(w => w && (w.text || w.word || '')).join(' ').trim();
}
const model = Lyrics.parse(JSON.stringify(input),'song.json');
if (!model.lines.some(l => l.text && l.text.trim())) return null;
return JSON.stringify({model,plain:model.lines.map(l=>l.text).join('\n')});
});
