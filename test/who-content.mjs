// «Хэн нь илүү?»-гийн агуулгын шалгалт (2026-12-25), сүлжээ, DB хэрэггүй: node test/who-content.mjs
// Дугаар завсаргүй, давхардсан асуулт алга, урт нь дэлгэцэнд багтана, асуулт бүр index.html-ийн GQ-д англи орчуулгатай.
import { readFileSync } from 'node:fs';
const read = f => readFileSync(new URL('../' + f, import.meta.url), 'utf8');
const rows = [];
for (const f of ['db/twofess_play2_content.sql', 'db/twofess_who_content.sql']) {
  const block = read(f).match(/insert into tf_who_q \(n, q, live\) values\n([\s\S]*?)\non conflict/)[1];
  for (const line of block.split('\n')) {
    const m = line.match(/^  \((\d+), '((?:[^']|'')+)', (?:true|false)\),?$/);
    if (!m) throw new Error(f + ': танигдахгүй мөр ' + line);
    rows.push({ n: +m[1], q: m[2].replaceAll("''", "'") });
  }
}
const GQ = new Function('return ' + read('index.html').match(/var GQ = (\{[\s\S]*?\n  \});/)[1])();
const bad = [], norm = s => s.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim(), mn = new Map(), en = new Map();
rows.forEach(({ n, q }, i) => {
  if (n !== i) bad.push('дугаар ' + n + ', хүлээсэн нь ' + i);
  if (q.length < 8 || q.length > 80 || !q.endsWith('?')) bad.push(n + ' урт эсвэл төгсгөл: ' + q);
  const e = GQ[q];
  if (!e || /[А-Яа-яЁёӨөҮү|]/.test(e) || e.length > 90) bad.push(n + ' англи орчуулга: ' + q + ' → ' + e);
  for (const [m, s] of [[mn, norm(q)], [en, norm(e || 'n' + n)]]) {
    if (m.has(s)) bad.push(n + ' нь ' + m.get(s) + '-тэй давхардсан: ' + q);
    m.set(s, n);
  }
});
const known = new Set(rows.map(r => r.q));
for (const k of Object.keys(GQ)) if (!k.includes('|') && !known.has(k)) bad.push('GQ-д илүү түлхүүр: ' + k);
if (bad.length) { console.error(bad.join('\n')); process.exit(1); }
console.log('«Хэн нь илүү?» ' + rows.length + ' асуулт: дугаар, давхардал, урт, англи орчуулга зөв.');
