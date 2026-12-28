// The lyric fixing code of the computer version (Brew/app/js/lyrfix.js), put into the app as it is: node Tools/lyrfix.mjs <lyrfix.js>
import fs from 'node:fs';
const src = fs.readFileSync(process.argv[2], 'utf8').replace(/^if \(typeof module.*$/m, '').trim();
if (src.includes('"""')) throw new Error('quotes');
fs.writeFileSync(new URL('../Sources/LyrFixCode.swift', import.meta.url), `// Made by Tools/lyrfix.mjs from Brew/app/js/lyrfix.js. Don't edit here.\nenum LyrFixCode {\n    static let source = ###"""\n(function() {\n${src}\nreturn function(name, json) { const r = LyrFix[name].apply(null, JSON.parse(json)); return r === undefined || r === null ? null : JSON.stringify(r); };\n})()\n"""###\n}\n`);
