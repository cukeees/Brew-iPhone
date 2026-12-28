// Made by Tools/lyrfix.mjs from Brew/app/js/lyrfix.js. Don't edit here.
enum LyrFixCode {
    static let source = ###"""
(function() {
/* Brew — small fixes to synced lyrics (build 66). Change the words of a line, or of the whole text, and every word that
   stays keeps its time to the millisecond; only what changed gets new times, inside the space the old words had.
   Pure functions: nothing here changes the lyrics it gets, each one returns new ones. Used by the lyrics view on the
   computer (lyredit.js) and by the phone website. */
'use strict';
const LyrFix = (() => {
  const r3 = v => Math.round(v * 1000) / 1000;
  const norm = s => { const x = String(s || '').toLowerCase().normalize('NFKD').replace(/[^\p{L}\p{N}]+/gu, ''); return x || String(s || '').trim(); };
  const clean = s => String(s == null ? '' : s).replace(/[\s\u200b\ufeff]+/g, ' ').trim(); // (build 67) a line may be as long as it is
  const copy = m => ({ ...m, lines: m.lines.map(l => ({ ...l, words: l.words ? l.words.map(w => ({ ...w })) : null })) });

  // pairs [i, j] of what stays the same in both lists, in order (longest common part)
  function same(a, b) {
    const n = a.length, m = b.length, out = [];
    let s = 0, e = 0;
    while (s < n && s < m && a[s] === b[s]) s++;
    while (e < n - s && e < m - s && a[n - 1 - e] === b[m - 1 - e]) e++;
    for (let i = 0; i < s; i++) out.push([i, i]);
    const N = n - s - e, M = m - s - e;
    if (N && M) {
      const T = new Uint16Array((N + 1) * (M + 1)), W = M + 1;
      for (let i = N - 1; i >= 0; i--) for (let j = M - 1; j >= 0; j--) T[i * W + j] = a[s + i] === b[s + j] ? T[(i + 1) * W + j + 1] + 1 : Math.max(T[(i + 1) * W + j], T[i * W + j + 1]);
      for (let i = 0, j = 0; i < N && j < M;) if (a[s + i] === b[s + j]) out.push([s + i++, s + j++]); else if (T[(i + 1) * W + j] >= T[i * W + j + 1]) i++; else j++;
    }
    for (let k = e; k > 0; k--) out.push([n - k, m - k]);
    return out;
  }
  // words glued together (lib·ra·ry) count as one
  function groups(words) {
    const out = []; let cur = null;
    for (const w of words) { if (!cur) out.push(cur = []); cur.push(w); if (w.space !== false) cur = null; }
    return out;
  }
  const textOf = g => g.map(w => w.text).join('');
  const letters = s => (String(s).match(/[\p{L}\p{N}]/gu) || []).length;
  const weight = s => Math.max(1, letters(s)) + 1;
  // "library" over the times of li·bra·ry: the same letters, maybe written differently (capitals, a comma)
  function respell(g, token) {
    if (g.length === 1 || textOf(g) === token) return g.length === 1 ? [{ ...g[0], text: token, space: true }] : g.map((w, i) => ({ ...w, space: i === g.length - 1 }));
    const want = g.map(w => letters(w.text));
    if (want.reduce((a, b) => a + b, 0) !== letters(token)) return [{ text: token, start: g[0].start, end: g[g.length - 1].end, space: true }];
    const parts = g.map(() => ''); let k = 0, left = want[0];
    for (const c of token) { if (letters(c)) { while (left === 0 && k < g.length - 1) left = want[++k]; left--; } parts[k] += c; }
    return g.map((w, i) => ({ ...w, text: parts[i], space: i === g.length - 1 })).filter(w => w.text);
  }
  function spread(tokens, a, b) {
    const sum = tokens.reduce((x, t) => x + weight(t), 0); let at = a;
    return tokens.map((t, i) => { const end = i === tokens.length - 1 ? b : at + (b - a) * weight(t) / sum, w = { text: t, start: r3(at), end: r3(Math.max(end, at)), space: true }; at = end; return w; });
  }
  // the timed words under a new text. → one list of words per token, so whole texts can be cut into lines again
  function flow(words, tokens) {
    const G = groups(words), ids = G.map(g => norm(textOf(g))), P = same(ids, tokens.map(norm)), out = tokens.map(() => null);
    const kept = G.map(() => false);
    for (const [i, j] of P) { out[j] = respell(G[i], tokens[j]); kept[i] = true; }
    let gi = 0, ti = 0;
    for (const [i, j] of [...P, [G.length, tokens.length]]) {
      const D = G.slice(gi, i), I = tokens.slice(ti, j);
      if (I.length) {
        const prev = ti > 0 ? out[ti - 1] : null, next = i < G.length ? G[i] : null;
        let ws;
        if (D.length && D.length === I.length) ws = I.map((t, k) => ({ text: t, start: D[k][0].start, end: D[k][D[k].length - 1].end, space: true }));
        else if (D.length) ws = spread(I, D[0][0].start, D[D.length - 1][D[D.length - 1].length - 1].end);
        else {
          // new words where there were none: into the pause if there is one, else they share the time of the word beside them
          const from = prev ? prev[prev.length - 1].end : null, to = next ? next[0].start : null, need = 0.12 * I.length, most = 0.4 * I.length;
          if (from != null && to != null && to - from >= need) ws = spread(I, from, Math.min(to, from + most));
          else if (from != null && to == null && prev) { const lw = prev[prev.length - 1]; ws = shareWith(lw, I, true); }
          else if (from == null && to != null) { const room = Math.min(to, most); if (room >= need) ws = spread(I, to - room, to); else ws = shareWith(next[0], I, false, w => { const o = out[j]; if (o) Object.assign(o[0], w); }); }
          else if (prev) ws = shareWith(prev[prev.length - 1], I, true);
          else ws = spread(I, 0, most);
        }
        ws.forEach((w, k) => { out[ti + k] = [w]; });
      }
      gi = i + 1; ti = j + 1;
    }
    return out;
  }
  // one word gives part of its time to new words after (or before) it
  function shareWith(w, tokens, after, put) {
    const all = after ? [w.text, ...tokens] : [...tokens, w.text], s = spread(all, w.start, Math.max(w.end, w.start + 0.1 * all.length));
    if (after) { w.end = s[0].end; return s.slice(1); }
    const own = s[s.length - 1]; if (put) put({ start: own.start, end: own.end }); return s.slice(0, -1);
  }
  function finish(l, words) {
    words[words.length - 1].space = true;
    const oldEnd = l.words && l.words.length ? l.words[l.words.length - 1].end : l.end, end = words[words.length - 1].end;
    return { ...l, words, start: r3(words[0].start), end: r3(end === oldEnd ? l.end : Math.max(end, words[0].start)), text: words.map((w, i) => w.text + (w.space !== false && i < words.length - 1 ? ' ' : '')).join('') };
  }
  // one line with other words. '' = the line goes (null)
  function line(l, text) {
    const t = clean(text); if (!t) return null;
    if (t === l.text) return { ...l };
    if (!l.words || !l.words.length) return { ...l, text: t };
    return finish(l, flow(l.words, t.split(' ')).flat());
  }
  const order = lines => lines.map((l, i) => [l, i]).sort((a, b) => a[0].start - b[0].start || a[1] - b[1]).map(x => x[0]);
  function kindOf(m) { return m.synced ? (m.lines.some(l => l.words) ? 'word' : 'line') : 'plain'; }
  function setLine(model, i, text) {
    const m = copy(model), n = line(m.lines[i], text);
    if (n) m.lines[i] = n; else { const gone = m.lines.splice(i, 1)[0], nx = m.lines[i]; if (gone && gone.section && nx && !nx.section) nx.section = gone.section; }
    m.kind = kindOf(m);
    return m.lines.length ? m : null;
  }
  // one line earlier or later (never past the lines beside it, so the order stays). → { model, by } with what it really moved
  function moveLine(model, i, d) {
    const m = copy(model), l = m.lines[i], lo = i > 0 ? m.lines[i - 1].start + 0.02 : 0, hi = i < m.lines.length - 1 ? m.lines[i + 1].start - 0.02 : Infinity;
    const to = Math.max(lo, Math.min(hi, l.start + d)), by = (d < 0 ? to < l.start : to > l.start) ? r3(to - l.start) : 0;
    l.start = r3(l.start + by); l.end = r3(l.end + by);
    if (l.words) for (const w of l.words) { w.start = r3(w.start + by); w.end = r3(w.end + by); }
    return { model: m, by };
  }
  // the text of the whole song as one box shows it: [Section] lines, then the lines
  function toText(model) { const out = []; for (const l of model.lines) { if (l.section) out.push((out.length ? '\n' : '') + `[${l.section}]`); out.push(l.text); } return out.join('\n'); }
  const SEC = /^\[([^\]]{1,300})\]$/;
  // the whole text at once: lines that stay the same are not touched; changed, split, joined and new lines get their words' times
  function text(model, full) {
    const own = new Set(model.lines.map(l => l.text)), want = []; let sec = null;
    for (const raw of String(full || '').split(/\r?\n/)) {
      const t = clean(raw); if (!t) continue;
      const m = SEC.exec(t);
      if (m && !own.has(t)) { sec = m[1].trim(); continue; }
      want.push({ text: t, section: sec }); sec = null;
    }
    if (!want.length) return null;
    const src = copy(model).lines;
    if (!model.synced) { const m = { ...model, lines: want.map(w => ({ text: w.text, section: w.section, start: NaN, end: NaN, words: null })) }; return m; }
    const P = same(src.map(l => norm(l.text)), want.map(w => norm(w.text))), out = [];
    let a = 0, b = 0;
    for (const [i, j] of [...P, [src.length, want.length]]) {
      const D = src.slice(a, i), I = want.slice(b, j);
      if (I.length) out.push(...block(D, I, out[out.length - 1] || null, src[i] || null));
      if (i < src.length) out.push({ ...line(src[i], want[j].text), section: want[j].section });
      a = i + 1; b = j + 1;
    }
    const m = { ...model, lines: order(out) }; m.kind = kindOf(m); return m;
  }
  function block(D, I, prev, next) {
    if (D.length === I.length) return D.map((l, k) => ({ ...line(l, I[k].text), section: I[k].section }));
    const words = D.length ? D.every(l => l.words) : !!((prev && prev.words) || (next && next.words));
    if (D.length && words) {
      // lines split, joined, taken out or added in between: one stream of words, cut where the new lines are
      const flat = D.flatMap(l => l.words.map((w, i) => ({ ...w, space: i === l.words.length - 1 ? true : w.space })));
      const toks = I.map(x => x.text.split(' ')), F = flow(flat, toks.flat()); let at = 0;
      return I.map((x, k) => { const ws = F.slice(at, at += toks[k].length).flat(), from = D.find(l => l.words[0].start <= ws[0].start && l.end >= ws[0].start) || D[0]; return finish({ ...from, words: null, start: 0, end: 0, section: x.section }, ws); });
    }
    // times for whole lines: they share the space the old ones had, or the pause they were put into
    let from = D.length ? D[0].start : prev ? prev.end : Math.max(0, (next ? next.start : 0) - 2.5 * I.length);
    let to = D.length ? D[D.length - 1].end : next ? next.start : from + 2.5 * I.length;
    if (!D.length && prev && to - from < 0.4 * I.length) { const mid = prev.start + (to - prev.start) / (I.length + 1); from = mid; if (prev.words) { for (const w of prev.words) { const k = (mid - prev.start) / Math.max(0.01, prev.end - prev.start); w.start = r3(prev.start + (w.start - prev.start) * Math.min(1, k)); w.end = r3(prev.start + (w.end - prev.start) * Math.min(1, k)); } } prev.end = r3(Math.min(prev.end, mid)); }
    to = Math.min(to, from + 5 * I.length);
    const sum = I.reduce((x, l) => x + weight(l.text), 0); let at = from;
    return I.map(x => { const end = at + (to - from) * weight(x.text) / sum, l = { start: r3(at), end: r3(end), text: x.text, section: x.section, bg: false, words: words ? spread(x.text.split(' '), at, end) : null }; at = end; return l; });
  }
  // what the lyrics say, as one short number: to know them again wherever they come back from (a file in the folder, another version)
  function sig(x) {
    const s = norm(typeof x === 'string' ? x.split(/\r?\n/).filter(l => !SEC.test(l.trim())).join(' ') : x && x.lines ? x.lines.map(l => l.text).join(' ') : ''); if (!s) return '';
    let h = 0x811c9dc5; for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619) >>> 0; } return h.toString(36) + '.' + s.length;
  }
  // the lyric file of changed lyrics: Brew's own JSON with everything in it (joined word parts, ad-lib lines), read back 1:1
  function raw(model, meta = {}) {
    return JSON.stringify({ title: meta.title || undefined, artist: meta.artist || undefined, lines: model.lines.map(l => ({ start: l.start, end: l.end, text: l.text, section: l.section || undefined, bg: l.bg || undefined, words: l.words ? l.words.map((w, i) => ({ text: w.text, start: w.start, end: w.end, part: w.space === false && i < l.words.length - 1 ? true : undefined })) : undefined })) });
  }
  // (build 67) how much two texts have in common, 0…1: the words they share. Under about a half it's another text, not a corrected one
  function alike(a, b) {
    const bag = x => { const m = new Map(); let n = 0; for (const w of (typeof x === 'string' ? x.split(/\r?\n/).filter(l => !SEC.test(l.trim())).join(' ') : x && x.lines ? x.lines.map(l => l.text).join(' ') : '').split(/\s+/).map(norm).filter(Boolean)) { m.set(w, (m.get(w) || 0) + 1); n++; } return [m, n]; };
    const [A, n] = bag(a), [B, m] = bag(b); if (!n || !m) return 0;
    let same = 0; for (const [w, k] of A) same += Math.min(k, B.get(w) || 0);
    return same / Math.max(n, m);
  }
  return { alike, line, setLine, moveLine, text, toText, sig, raw, clean };
})();
return function(name, json) { const r = LyrFix[name].apply(null, JSON.parse(json)); return r === undefined || r === null ? null : JSON.stringify(r); };
})()
"""###
}
