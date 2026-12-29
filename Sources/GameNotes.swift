import Foundation
import JavaScriptCore

// Made by Tools/game-notes.mjs from Brew's game.js, syl.js and taps.js: change those, not this file.
// The lyrics go in as text (an argument, never as script); the notes come back as [seconds, lane, syllable, the same as it is written, line, 1 = the last one of its word].
enum GameNotes {
    static func make(_ song:Data) -> [(t:Double,lane:Int,word:String,part:String,line:Int,last:Bool)] {
        guard let text = String(data:song,encoding:.utf8), let context = JSContext(), let f = context.evaluateScript(source),
              let back = f.call(withArguments:[text]), !back.isUndefined, !back.isNull, let s = back.toString(), let data = s.data(using:.utf8),
              let list = try? JSONSerialization.jsonObject(with:data) as? [[Any]] else { return [] }
        return list.compactMap { n in
            guard n.count == 6, let t = (n[0] as? NSNumber)?.doubleValue, let lane = (n[1] as? NSNumber)?.intValue, (0..<4).contains(lane), t.isFinite else { return nil }
            return (t:t,lane:lane,word:n[2] as? String ?? "",part:n[3] as? String ?? "",line:(n[4] as? NSNumber)?.intValue ?? -1,last:(n[5] as? NSNumber)?.intValue == 1)
        }
    }
    private static let source = ###"""
(function (raw) {
/* Brew — splits an English word into syllables for the rhythm game ("library" → lib, ra, ry).
   Rules (vowel groups, silent e, consonant blends) plus a small list of words that are sung
   differently from how they're spelled (ev-ery-body, dia-monds, i'-ma).
   Shared by desktop and phone. Joining the pieces always gives back the original word.
   splitV1 is the first version, kept so taps made with it can be carried over (see Game.taps). */
'use strict';
const Syl = (() => {
  const ONSETS = new Set(['bl', 'br', 'ch', 'cl', 'cr', 'dr', 'dw', 'fl', 'fr', 'gl', 'gr', 'kn', 'ph', 'pl', 'pr', 'qu', 'sc', 'sh', 'sk', 'sl', 'sm', 'sn', 'sp', 'st', 'sw', 'th', 'tr', 'tw', 'wh', 'wr', 'chr', 'phr', 'sch', 'scr', 'shr', 'spl', 'spr', 'squ', 'str', 'thr']);
  const SPLIT_VV = new Set(['ia', 'io', 'iu', 'ua', 'uo', 'eo', 'ea_', 'ie_']);
  const DIGRAPH = new Set(['th', 'sh', 'ch', 'ph', 'wh', 'qu']);
  // e that goes quiet before these endings: lone|ly, care|ful, home|less, move|ment
  const QUIET_E_BEFORE = /^(ly|ful|fully|less|lessly|ness|ment|ments|liness)$/;
  function splitV1(word) { return rules(word, false); }
  function rules(word, v2) {
    // hyphenated words: split each part (Rolls-Royce → Rolls- · Royce)
    if (/\p{L}-\p{L}/u.test(word)) {
      const bits = (String(word).match(/[^-]*-|[^-]+$/g) || [String(word)]);
      return bits.flatMap(b => rules(b, v2));
    }
    const m = String(word).match(/^([^\p{L}]*)([\p{L}'’]+)([^\p{L}]*)$/u);
    if (!m) return [word];
    const [, pre, core, post] = m;
    const low = core.toLowerCase();
    if (low.replace(/['’]/g, '').length <= 3 || core === core.toUpperCase() && core.length <= 5) return [word];
    const vow = c => 'aeiouàáâäèéêëìíîïòóôöùúûü'.includes(c);
    // v2: the u in "qu" belongs to the q (squad, quick, quality), it isn't a vowel of its own
    const isV = i => (vow(low[i]) && !(v2 && low[i] === 'u' && low[i - 1] === 'q' && vow(low[i + 1] || ''))) || (low[i] === 'y' && i > 0 && !vow(low[i - 1]));
    // vowel groups
    const g = [];
    for (let i = 0; i < low.length;) {
      if (!isV(i)) { i++; continue; }
      let j = i + 1;
      while (j < low.length && isV(j)) {
        const pair = low[j - 1] + low[j];
        // li-on, ra-di-o … but not na-tion, spe-cial, peo-ple
        if (SPLIT_VV.has(pair) && !/[tcsx]/.test(low[j - 2] || '') && !(pair === 'eo' && low[j + 1] === 'p')
          // v2: re-gion, gor-geous, pi-geon, mil-lion — g and ll swallow the i/e
          && !(v2 && (low[j - 2] === 'g' || (pair === 'io' && low.slice(j - 3, j - 1) === 'll')))) break;
        j++;
      }
      g.push([i, j]);
      i = j;
    }
    // silent final e (make, ride), and -es / -ed that don't add a syllable (makes, played)
    if (g.length > 1) {
      const last = g[g.length - 1], end = low.replace(/['’]+$/, '');
      const silentE = last[0] === end.length - 1 && low[last[0]] === 'e' && last[1] - last[0] === 1 && !/[^aeiouy]le$/.test(end) && end.length > 3;
      const silentEs = last[0] === end.length - 2 && last[1] - last[0] === 1 && /e[sd]$/.test(end) && !/([tdsxz]|[cs]h|g)e[sd]$/.test(end) && !(end.endsWith('ed') && /([td]|[^aeiouyl]r)ed$/.test(end));
      let quiet = silentE || silentEs;
      if (v2) {
        // -ed only adds a syllable after t or d (want-ed, need-ed) — raised, used, missed, changed stay one;
        // -es adds one after s, x, z, ch, sh, ce, ge (fa-ces, pa-ges) — makes, hates, rides stay one;
        // after consonant + l the "le" is the syllable (ta-bles, strug-gled), so nothing goes quiet
        const lastE = last[0] === end.length - 2 && last[1] - last[0] === 1 && low[last[0]] === 'e';
        if (lastE && /ed$/.test(end)) quiet = !/[td]ed$/.test(end) && !/[^aeiouy]led$/.test(end);
        else if (lastE && /es$/.test(end)) quiet = !/([sxzcg]|[cs]h)es$/.test(end) && !/[^aeiouy]les$/.test(end);
      }
      if (quiet) g.pop();
    }
    // v2: a lone e between "vowel + one consonant" and an ending like -ly / -ful / -less is quiet (lone-ly, care-ful)
    if (v2) for (let k = g.length - 1; k >= 1; k--) {
      const [a, b] = g[k];
      if (b - a !== 1 || low[a] !== 'e') continue;
      const rest = low.slice(b).replace(/['’]+$/, ''), prev = g[k - 1];
      if (!QUIET_E_BEFORE.test(rest) || a - prev[1] !== 1) continue;
      if (prev[0] === 0 && low[0] === 'e' && prev[1] === 1) continue; // el-e-ment keeps its e
      g.splice(k, 1);
    }
    // v2: the e of "loose", "goose", "house", "noise", "cheese" stays quiet inside a longer word
    // (loose-leaf, goose-bumps, house-wife, noise-ma-ker) — two vowels + s + e + a consonant, with more word after it
    if (v2) for (let k = g.length - 2; k >= 1; k--) {
      const [a, b] = g[k], prev = g[k - 1];
      if (b - a !== 1 || low[a] !== 'e' || low[a - 1] !== 's' || prev[1] !== a - 1 || prev[1] - prev[0] < 2) continue;
      if (!low[b] || vow(low[b]) || low[b] === 'y') continue;
      g.splice(k, 1);
    }
    // "-ing" / "-in'" after a vowel is its own syllable (see-in', go-ing)
    const ing = low.match(/(ing|in['’])$/);
    if (ing && g.length) {
      const at = low.length - ing[0].length;
      const k = g.findIndex(x => x[0] < at && x[1] > at);
      if (k >= 0 && at > 0) { const [a, b] = g[k]; g.splice(k, 1, [a, at], [at, b]); }
    }
    if (g.length < 2) return [word];
    // where to cut between vowel groups
    const cuts = [];
    for (let k = 0; k < g.length - 1; k++) {
      const a = g[k][1], b = g[k + 1][0], cons = low.slice(a, b).replace(/['’]/g, '');
      let cut;
      if (k === g.length - 2 && b === low.length - 1 && /[^aeiouy]le$/.test(low)) cut = b - 2; // ta-ble, lit-tle, peo-ple
      else if (v2 && k === g.length - 2 && b === low.length - 2 && /[^aeiouy]le[sd]$/.test(low)) cut = b - 2; // ta-bles, strug-gled
      else if (b - a === 0) cut = b;                         // vowel next to vowel
      else if (cons.length === 1) cut = (cons === 'x' ? b : a); // V-CV (ta-ble), but ex-it
      else {
        let on = 1;                                     // longest blend that can start a syllable
        if (cons.length === 2 && DIGRAPH.has(cons)) on = 2;                 // some-thing, fa-ther
        else for (let n = Math.min(3, cons.length - 1); n >= 2; n--) if (ONSETS.has(cons.slice(-n))) { on = n; break; }
        if (/^(ck|ng)$/.test(cons.slice(0, 2)) && cons.length - on < 2) on = Math.max(0, cons.length - 2);
        cut = b - on;
      }
      cuts.push(cut);
    }
    const parts = [];
    let p = 0;
    for (const c of cuts) { if (c > p && c < core.length) { parts.push(core.slice(p, c)); p = c; } }
    parts.push(core.slice(p));
    const out = parts.filter(Boolean);
    if (out.length < 2) return [word];
    out[0] = pre + out[0];
    out[out.length - 1] += post;
    return out;
  }
  // how these are actually sung ("|" = syllable break). Keys are lowercase with straight apostrophes.
  const WORDS = {};
  `ev|er nev|er for|ev|er what|ev|er when|ev|er wher|ev|er how|ev|er who|ev|er wha|tev|a
   ev|ery ev|ery|bod|y ev|ery|thing ev|ery|one ev|ery|day ev|ery|where ev|ery|time
   no|bod|y some|bod|y an|y|bod|y some|thing some|one some|where some|times some|how
   an|y|thing an|y|one an|y|more an|y|way noth|ing noth|in'
   dia|mond dia|monds dia|mond's sev|en heav|en dev|il lev|el clev|er riv|er giv|en
   dif|ferent dif|ference fav|orite fav|orites busi|ness choc|olate cam|era fam|ily eve|ning eve|nings ev|ery|one's
   cre|ate cre|ates cre|at|ed cre|at|ing cre|a|tion cre|a|tive cre|a|tor
   re|al|ize re|al|ized re|al|iz|ing re|al|ise re|al|ised re|al|i|ty
   na|ked wick|ed crook|ed
   hun|dred hun|dreds sa|cred kin|dred rag|ged rug|ged jag|ged wretch|ed be|lov|ed learn|ed dog|ged
   el|e|ment el|e|ments el|e|men|ta|ry ex|am|ine gen|u|ine an|i|mal an|i|mals en|e|my en|e|mies po|em po|ems po|et
   on|ion on|ions
   mon|ey hon|ey bod|y lov|ing lov|in' liv|ing liv|in' giv|ing giv|in'
   life|style life|time in|side out|side to|night to|day to|mor|row
   im|ma i'|ma i|ma gon|na wan|na got|ta fin|na try|na lem|me gim|me kin|da out|ta
   shaw|ty hom|ie hom|ies cause cuz yeah ooh woah whoa
   be|ing see|ing do|ing go|ing fire fired hire tired wire hour hours our flour power pow|er
   real real|ly qui|et i|de|a i|de|as
   a|go an|y e|go sa|mo|an sa|mo|ans for|gi|a|to for|gi|a|tos
   base|ball base|ment base|line horse|shoe horse|shoes horse|back else|where nose|bleed rose|bud case|work
   some|thing's use|ful use|less home|work`.split(/\s+/).filter(Boolean).forEach(w => { WORDS[w.replace(/\|/g, '')] = w.split('|'); });
  const SUFFIX = /^(.*\p{L})(['’](?:s|re|ve|ll|d|m|t))$/u; // life's, they're, we've, i'll …
  // endings that ARE a syllable when they follow a consonant: did|n't, could|n't, should|'ve, it|'ll, that|'d
  // (but don't, can't, won't, ain't, I've, we'll, she'd stay one)
  const SYLLABIC = /^(.*[b-df-hj-np-tv-xzB-DF-HJ-NP-TV-XZ])(n['’]t|['’](?:ve|ll|d))$/iu;
  // all-capital words that are spelled out letter by letter
  const SPELLED = new Set('ok ai og ak ap ar ac eu id ig ot od ep ev ufo usa cia fbi nba ceo ovo icu atl amg nyc ny nypd ysl yg ymca xo uk iv io'.split(' '));
  const NOT_SPELLED = new Set('wrld hmm hm mm mmm mhm shh sh psst pst brr grr skrt skrrt brrt prrt tsk nth zzz'.split(' '));
  function isAbbrev(w) {
    const k = w.toLowerCase();
    if (NOT_SPELLED.has(k)) return false;
    if (SPELLED.has(k)) return true;
    // no vowels at all (SRC, TV, DJ, MVP, BMW, DM) → letters; but not sounds like "brrr" / "skrrt" (a doubled letter)
    return !/[aeiouy]/.test(k) && !/(.)\1/.test(k);
  }
  const letters = p => p.replace(/[^\p{L}]/gu, '');
  function split(word) {
    if (/\p{L}-\p{L}/u.test(word)) return (String(word).match(/[^-]*-|[^-]+$/g) || [String(word)]).flatMap(b => split(b));
    const m = String(word).match(/^([^\p{L}]*)([\p{L}'’]+)([^\p{L}]*)$/u);
    if (!m) return [word];
    const [, pre, core, post] = m;
    const key = core.toLowerCase().replace(/’/g, "'");
    let parts;
    const ab = core.match(/^(\p{Lu}{2,})((?:['’]\p{L}+)?)$/u);
    const tail = core.match(SYLLABIC);
    if (ab && isAbbrev(ab[1])) {
      // SRC, TV, DJ, NBA → one syllable per letter (S-R-C); an ending like 's sticks to the last letter
      parts = [...ab[1]]; parts[parts.length - 1] += ab[2];
    } else if (tail && !WORDS[key]) {
      // didn't → did-n't, should've → should-'ve, it'll → it-'ll: after a consonant these endings are sung as their own syllable
      parts = split(tail[1]).concat(tail[2]);
    } else if (WORDS[key]) {
      // same letters as the original, just cut where the word list says
      parts = []; let p = 0;
      for (const w of WORDS[key]) { parts.push(core.slice(p, p + w.length)); p += w.length; }
    } else {
      const sx = core.match(SUFFIX);
      if (sx && !WORDS[key]) {                       // life's → life + 's: the ending never adds a syllable
        const base = split(sx[1]);
        parts = base.slice(); parts[parts.length - 1] += sx[2];
      } else {
        parts = rules(core, true);
        // a single vowel stuck in the middle is usually sung together with the one before (di-a-monds → dia-monds)
        for (let k = parts.length - 2; k >= 1; k--) {
          if (letters(parts[k]).length === 1 && /[aeiouy]/i.test(letters(parts[k]))) { parts[k - 1] += parts[k]; parts.splice(k, 1); }
        }
      }
    }
    parts = parts.filter(Boolean);
    if (parts.length < 2) return [word];
    parts[0] = pre + parts[0];
    parts[parts.length - 1] += post;
    return parts;
  }

  // Taps were made against one way of splitting; this carries them over to another.
  // old/new: [{ wi, text }] in order; taps: [[start, end] | null] for old. A new syllable starts
  // when the old syllable it begins in starts (or part-way through it, if an old one got cut in two)
  // and ends where its last letter ended — so merged syllables keep the time you tapped first.
  function carryTaps(oldList, taps, newList) {
    const out = newList.map(() => null);
    const byWord = (list, vals) => { const m = new Map(); list.forEach((x, i) => { if (!m.has(x.wi)) m.set(x.wi, []); m.get(x.wi).push({ text: x.text, i, v: vals ? vals[i] : null }); }); return m; };
    const om = byWord(oldList, taps), nm = byWord(newList);
    // match the words of the old and new lyrics by their letters (longest common sequence), so a word added or
    // removed earlier in the song (other lyrics, an ad-lib…) doesn't shift every tap after it onto the wrong word
    const ow = [...om.keys()], nw = [...nm.keys()];
    const key = (m, wi) => m.get(wi).map(o => letters(o.text)).join('');
    const ok = ow.map(wi => key(om, wi)), nk = nw.map(wi => key(nm, wi));
    const A = ok.length, B = nk.length, L = Array.from({ length: A + 1 }, () => new Uint16Array(B + 1));
    for (let i = A - 1; i >= 0; i--) for (let j = B - 1; j >= 0; j--) L[i][j] = ok[i] && ok[i] === nk[j] ? L[i + 1][j + 1] + 1 : Math.max(L[i + 1][j], L[i][j + 1]);
    const toOld = new Map();
    for (let i = 0, j = 0; i < A && j < B;) {
      if (ok[i] && ok[i] === nk[j]) { toOld.set(nw[j], ow[i]); i++; j++; }
      else if (L[i + 1][j] >= L[i][j + 1]) i++; else j++;
    }
    for (const [wi, nps] of nm) {
      const ops = om.get(toOld.get(wi));
      if (!ops || ops.map(o => letters(o.text)).join('') !== nps.map(o => letters(o.text)).join('')) continue; // lyrics changed
      let a = 0; for (const o of ops) { o.a = a; a += letters(o.text).length; o.b = a; }
      const at = (c, endSide) => {   // time at letter position c
        const o = ops.find(x => endSide ? (c > x.a && c <= x.b) : (c >= x.a && c < x.b)) || (endSide ? ops[ops.length - 1] : ops[0]);
        if (!o.v) return null;
        const [s, e] = o.v;
        if (c <= o.a) return s;
        if (c >= o.b) return e;              // whole old syllables keep exactly what you tapped
        const span = Math.max(e - s, 0.12 * (o.b - o.a)); // an old syllable cut in two: share its time
        return s + span * (c - o.a) / (o.b - o.a);
      };
      let c = 0;
      for (const n of nps) {
        const len = letters(n.text).length, s = at(c, false), e = at(c + len, true);
        if (s != null) out[n.i] = [Math.round(s * 1000) / 1000, Math.round(Math.max(s + 0.1, e ?? s + 0.1) * 1000) / 1000];
        c += len;
      }
    }
    return out;
  }
  return { split, splitV1, carryTaps };
})();
if (typeof module !== 'undefined') module.exports = Syl;

/* Brew — your tapped syllable timings (Edit details → Tap syllables). Shared by the rhythm game, the tapper and the
   lyrics view (desktop, website and the phone player). Needs syl.js. */
'use strict';
const Taps = {
  // the sung words that become game notes (ad-libs in ( ) or [ ] left out), in time order
  words(t) {
    const L = t.lyrics, raw = [];
    if (!L || !L.synced || L.kind !== 'word') return raw;
    L.lines.forEach((line, li) => {
      if (line.bg || !line.words) return;
      let depth = 0; // ad-libs close at the end of a line, so one missing ")" can't swallow the rest of the song
      line.words.forEach((w, wk) => {
        const txt = w.text;
        const opens = (txt.match(/[(\[]/g) || []).length, closes = (txt.match(/[)\]]/g) || []).length;
        const inAdlib = depth > 0 || opens > 0;
        depth = Math.max(0, depth + opens - closes);
        if (inAdlib) return;
        if (!/[\p{L}\p{N}]/u.test(txt) || !isFinite(w.start)) return;
        raw.push({ t: w.start, end: w.end, word: txt.replace(/[.,!?;:"“”]+$/g, ''), li, wk, lane: 0, hit: null });
      });
    });
    raw.sort((a, b) => a.t - b.t);
    raw.forEach((n, i) => { n.wi = i; });
    return raw;
  },
  // every syllable, in order: { wi: word index, k: syllable index in the word, n: syllables in the word, text }
  syllables(t, splitter = Syl.split) {
    const out = [];
    for (const w of this.words(t)) {
      const parts = splitter(w.word);
      parts.forEach((p, k) => out.push({ wi: w.wi, k, n: parts.length, text: p, li: w.li }));
    }
    return out;
  },
  sig(list) { let h = 2166136261; for (const c of list.map(x => x.text).join('|')) { h ^= c.charCodeAt(0); h = Math.imul(h, 16777619); } return list.length + ':' + (h >>> 0).toString(36); },
  // the taps for the current lyrics, or null if there are none / they can't be matched any more
  get(t) {
    const st = t.sylTap;
    if (!st || !Array.isArray(st.taps)) return null;
    const list = this.syllables(t), sig = this.sig(list);
    if (st.sig === sig) return { list, taps: st.taps };
    // the lyrics changed since you tapped (other words, words split differently…): carry the taps over
    const ck = st.sig + '>' + sig;
    if (st._carry && st._carry.k === ck) return { list, taps: st._carry.taps };
    let old = null;
    if (Array.isArray(st.split) && st.split.length === st.taps.length) old = st.split.map(([wi, text]) => ({ wi, text }));
    else { const v1 = this.syllables(t, Syl.splitV1); if (this.sig(v1) === st.sig) old = v1; }
    if (!old) return null;
    const taps = Syl.carryTaps(old, st.taps, list);
    Object.defineProperty(st, '_carry', { value: { k: ck, taps }, enumerable: false, configurable: true, writable: true });
    return { list, taps };
  },
  // the song's word-synced lyrics with every tapped word moved to when you tapped it (for the lyrics view)
  lyrics(t) {
    const tp = this.get(t);
    if (!tp || !tp.taps.some(Boolean)) return null;
    const key = (t.sylTap.at || 0) + '|' + tp.taps.length;
    if (t._tapLyr && t._tapLyr.src === t.lyrics && t._tapLyr.key === key) return t._tapLyr.out;
    const span = new Map(); // word index -> [start, end] from its tapped syllables
    tp.list.forEach((s, i) => {
      const v = tp.taps[i]; if (!v) return;
      const cur = span.get(s.wi);
      span.set(s.wi, cur ? [Math.min(cur[0], v[0]), Math.max(cur[1], v[1])] : [v[0], v[1]]);
    });
    const moved = new Map(); // "line:word" -> [start, end]
    for (const w of this.words(t)) { const sp = span.get(w.wi); if (sp) moved.set(w.li + ':' + w.wk, [sp[0], Math.max(sp[1], sp[0] + 0.05)]); }
    let carry = 0; // lines with nothing tapped (an ad-lib line…) move like the line before them
    const lines = t.lyrics.lines.map((l, li) => {
      if (!l.words || !l.words.length) return carry ? Object.assign({}, l, { start: l.start + carry, end: l.end + carry }) : l;
      // tapped words go where you tapped them; the rest (ad-libs, untapped words) move along with the nearest tapped word
      const ws = l.words.map(w => Object.assign({}, w));
      const firstShift = (() => { for (let k = 0; k < ws.length; k++) { const m = moved.get(li + ':' + k); if (m) return m[0] - ws[k].start; } return carry; })();
      let shift = firstShift;
      ws.forEach((w, k) => {
        const m = moved.get(li + ':' + k);
        if (m) { shift = m[0] - w.start; w.start = m[0]; w.end = m[1]; }
        else if (shift && isFinite(w.start)) { w.start += shift; if (isFinite(w.end)) w.end += shift; }
      });
      carry = shift;
      const ok = ws.filter(w => isFinite(w.start));
      return Object.assign({}, l, { words: ws, start: ok.length ? Math.min(...ok.map(w => w.start)) : l.start, end: ok.length ? Math.max(...ok.map(w => isFinite(w.end) ? w.end : w.start)) : l.end });
    });
    const out = Object.assign({}, t.lyrics, { lines, tapped: true });
    Object.defineProperty(t, '_tapLyr', { value: { src: t.lyrics, key, out }, enumerable: false, configurable: true, writable: true });
    return out;
  }
};
if (typeof module !== 'undefined') module.exports = Taps;

function seed(str) {
  let h = 2166136261;
  for (const c of String(str)) { h ^= c.charCodeAt(0); h = Math.imul(h, 16777619); }
  return () => { h ^= h << 13; h ^= h >>> 17; h ^= h << 5; return ((h >>> 0) % 100000) / 100000; };
}

const Game = { PERFECT: 0.07, OKAY: 0.15, HOLD_MIN: 0.6, HOLD_MAX: 1.5, HOLD_MAX_TAP: 8, STALL: 3.5,
  // the sung words / syllables / your taps: taps.js (shared with the lyrics view and the phone)
  words(t) { return Taps.words(t); },
  syllables(t, splitter) { return Taps.syllables(t, splitter); },
  sylSig(list) { return Taps.sig(list); },
  taps(t) { return Taps.get(t); },
  chart(t, syl = true, useTaps = true) {
    let notes = [];
    const raw = this.words(t);
    if (!raw.length) return notes;
    const rng = seed(t.id + t.title);
    // every sung word is a note. Words that land (almost) together become a chord — two keys at once —
    // and a clump of 3+ words with the same time (timing the aligner couldn't split) is spread out evenly.
    const CHORD = 0.05;
    for (let i = 0; i < raw.length;) {
      let j = i + 1;
      while (j < raw.length && raw[j].t - raw[i].t < CHORD) j++;
      const grp = raw.slice(i, j), t0 = grp[0].t;
      if (grp.length === 2) { grp[1].t = t0; }
      else if (grp.length > 2) {
        const until = j < raw.length ? raw[j].t : t0 + grp.length * 0.15;
        const step = Math.min(0.15, (until - t0) / grp.length);
        if (step >= 0.09) grp.forEach((n, k) => { n.t = t0 + k * step; });
        else { // no room to spread: pairs of chords
          const slots = Math.ceil(grp.length / 2), st = Math.min(0.15, (until - t0) / slots);
          grp.forEach((n, k) => { n.t = t0 + Math.floor(k / 2) * st; });
        }
      }
      notes.push(...grp);
      i = j;
    }
    // syllable mode: every syllable of a word is its own note, spread over the time the word is sung
    // (longer syllables get a bit more time). Nothing is merged, however fast it gets.
    if (syl) {
      const out = [];
      for (let i = 0; i < notes.length; i++) {
        const n = notes[i], parts = Syl.split(n.word);
        if (parts.length < 2) { n.k = 0; n.part = parts[0]; out.push(n); continue; }
        let nextT = Infinity;
        for (let j = i + 1; j < notes.length; j++) if (notes[j].t > n.t) { nextT = notes[j].t; break; }
        const dur = isFinite(n.end) && n.end > n.t ? n.end - n.t : 0.14 * parts.length;
        let span = Math.max(Math.min(dur, (nextT - n.t) * 0.9), 0.03 * (parts.length - 1));
        const len = parts.map(p => p.replace(/[^\p{L}]/gu, '').length || 1), tot = len.reduce((a, b) => a + b, 0);
        // a long, stretched word: the first syllables come quickly and the last one is held out
        const long = dur >= this.HOLD_MIN + 0.17 * (parts.length - 1) + 0.1;
        const lastAt = long ? Math.min(0.17 * (parts.length - 1), dur * 0.45) : span * (tot - len[len.length - 1]) / tot;
        let acc = 0;
        parts.forEach((p, k) => {
          const at = n.t + lastAt * acc / (tot - len[len.length - 1]);
          out.push({ t: at, end: k === parts.length - 1 ? n.end : undefined, wi: n.wi, li: n.li, wk: n.wk, k, part: p, word: p + (k < parts.length - 1 && !p.endsWith('-') ? '-' : ''), lane: 0, hit: null });
          acc += len[k];
        });
      }
      notes = out.sort((a, b) => a.t - b.t);
    }
    // your own tapped timing wins over the lyric file's (and over the guessed syllable timing)
    const tp = useTaps && this.taps(t);
    if (tp) {
      const off = t.lyricsOffset || 0, by = new Map();
      tp.list.forEach((x, i) => { const v = tp.taps[i]; if (v) by.set(x.wi + ':' + x.k, v); });
      for (const n of notes) {
        if (syl) {
          const v = by.get(n.wi + ':' + (n.k || 0));
          if (v) { n.t = v[0] - off; n.end = v[1] > v[0] + 0.05 ? v[1] - off : undefined; n.tapped = true; }
        } else {
          const ks = tp.list.filter(x => x.wi === n.wi).map(x => by.get(x.wi + ':' + x.k));
          if (ks[0]) { n.t = ks[0][0] - off; const l = ks[ks.length - 1]; n.end = l ? l[1] - off : undefined; n.tapped = true; }
        }
      }
      notes.sort((a, b) => a.t - b.t);
    }
    // hold notes: a word that's sung long becomes a note you hold down. Capped at HOLD_MAX, always let go
    // before the next note, and a "word" that lasts ages (usually the aligner stretching it over a pause) stays a tap.
    for (let i = 0; i < notes.length; i++) {
      const n = notes[i];
      if (!isFinite(n.end) || (notes[i - 1] && notes[i - 1].t === n.t) || (notes[i + 1] && notes[i + 1].t === n.t)) continue;
      const dur = n.end - n.t;
      // a hold you tapped in yourself is kept as you made it: it can run under other notes (two vocals at once)
      if (n.tapped) { if (dur >= this.HOLD_MIN) n.tail = n.t + Math.min(dur, this.HOLD_MAX_TAP); continue; }
      if (dur > this.STALL) continue;
      let nextT = Infinity;
      for (let j = i + 1; j < notes.length; j++) if (notes[j].t > n.t) { nextT = notes[j].t; break; }
      const tail = Math.min(n.end, n.t + this.HOLD_MAX, nextT - 0.15);
      if (tail - n.t >= this.HOLD_MIN) n.tail = tail;
    }
    // lanes: random but repeatable. A lane is never used twice within 0.2 s (one finger can't do that),
    // fast runs stay close together, and the notes of a chord always sit in different lanes.
    // A line that comes back (a chorus, a hook) gets the same lanes it had the first time, like real rhythm games.
    const byLine = new Map();
    for (const n of notes) { if (n.li == null) continue; if (!byLine.has(n.li)) byLine.set(n.li, []); byLine.get(n.li).push(n); }
    for (const grp of byLine.values()) {
      const key = grp.length + ':' + grp.map(n => String(n.word).toLowerCase().replace(/[^\p{L}\p{N}]/gu, '')).join(' ');
      grp.forEach((n, p) => { n.lk = key; n.lp = p; });
    }
    const patterns = new Map(), firstOf = new Map();
    const lastAt = [-9, -9, -9, -9];
    let last = -1, lastT = -9;
    for (let i = 0; i < notes.length;) {
      let j = i + 1;
      while (j < notes.length && notes[j].t === notes[i].t) j++;
      const used = [];
      for (let k = i; k < j; k++) {
        const n = notes[k], gap = n.t - lastT;
        let free = [0, 1, 2, 3].filter(l => !used.includes(l) && n.t - lastAt[l] >= 0.2);
        if (!free.length) free = [0, 1, 2, 3].filter(l => !used.includes(l));
        if (!free.length) free = [0, 1, 2, 3];
        if (gap < 0.3 && free.length > 1) free = free.filter(l => l !== last);
        if (j - i === 1 && gap < 0.16 && last >= 0) { const near = free.filter(l => Math.abs(l - last) <= 2); if (near.length) free = near; }
        n.lane = free[Math.floor(rng() * free.length)];
        // repeated line: reuse the lane it had last time, as long as that lane isn't busy right now
        const pat = n.lk && patterns.get(n.lk);
        if (pat && firstOf.get(n.lk) !== n.li && pat[n.lp] != null) {
          const want = pat[n.lp];
          if (!used.includes(want) && n.t - lastAt[want] >= 0.12) n.lane = want;
        }
        if (n.lk && !patterns.has(n.lk)) { patterns.set(n.lk, []); firstOf.set(n.lk, n.li); }
        if (n.lk && firstOf.get(n.lk) === n.li) patterns.get(n.lk)[n.lp] = n.lane;
        if (j - i > 1) n.chord = true;
        used.push(n.lane);
        lastAt[n.lane] = n.tail || n.t;
      }
      last = notes[j - 1].lane; lastT = notes[i].t;
      i = j;
    }
    return notes;
  },
};
const t = JSON.parse(raw); return JSON.stringify(Game.chart(t).map((n, i, a) => [n.t, n.lane, n.word, n.part == null ? n.word : n.part, n.li == null ? -1 : n.li, a[i + 1] && a[i + 1].li === n.li && a[i + 1].wi === n.wi ? 0 : 1]));
})
"""###
}
