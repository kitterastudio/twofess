#!/usr/bin/env node
// Twofess-ийн зураг хуваалцах замуудын тест (2026-12-10): утасны төрөл бүрийг (iPhone Safari, Android, Instagram, Facebook доторх
// хөтөч, компьютер) хөтчийн нэрээр дуурайлгаж, navigator.share-ийг хуурамчаар сольж shareBlob юу хийснийг шалгана.
//   · iPhone-д зөвхөн зураг явна (бичвэр хамт явбал Safari зургийг хаяж Instagram-д зураг очихгүй, WebKit bug 251500)
//   · Аппын доторх хөтөчид зураг томоор гарч удаан дарж хадгална, «⋯ товчоор хөтөч дээр нээ» заавартай
//   · Хөтөч эрхээ алдвал (NotAllowedError) цонхны «Хуваалцах» товчоор дахин хуваалцана
// Сервер рүү юу ч явахгүй (api.kittera.com-ийн дуудлагыг хоосон хариугаар солино).
// Ажиллуулах:  node test/share.mjs        (CHROME=<chrome-ийн зам>)
import http from 'node:http'; import fs from 'node:fs'; import path from 'node:path'; import os from 'node:os';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CHROME = process.env.CHROME || ['/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/usr/bin/google-chrome',
  '/usr/bin/google-chrome-stable', '/usr/bin/chromium', '/usr/bin/chromium-browser'].find(p => fs.existsSync(p));
if (!CHROME) { console.error('Chrome олдсонгүй. CHROME=<зам> гэж заа.'); process.exit(2); }
let src = fs.readFileSync(path.join(ROOT, 'index.html'), 'utf8');
if (!src.includes('  function saveSheet(blob, data) {')) { console.error('saveSheet олдсонгүй: тестийг шинэчил'); process.exit(2); }
src = src.replace('  function saveSheet(blob, data) {', '  window.__shareBlob = shareBlob;\n  function saveSheet(blob, data) {');
const server = http.createServer((req, res) => {
  let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (p === '/' || p === '/index.html') { res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); return res.end(src); }
  const f = path.join(ROOT, p);
  if (!f.startsWith(ROOT) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end(); }
  res.writeHead(200); fs.createReadStream(f).pipe(res);
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const APP = 'http://127.0.0.1:' + server.address().port + '/';
const prof = fs.mkdtempSync(path.join(os.tmpdir(), 'tf-share-'));
const chrome = spawn(CHROME, ['--headless=new', '--remote-debugging-port=0', '--user-data-dir=' + prof, '--no-first-run', '--disable-gpu',
  '--disable-extensions', ...(process.env.CI ? ['--no-sandbox'] : []), 'about:blank'], { stdio: 'ignore' });
const sleep = ms => new Promise(r => setTimeout(r, ms));
setTimeout(() => { console.log('TIMEOUT'); chrome.kill(); process.exit(3); }, 90000);
// CI-д Chrome анх асахдаа 10 секундээс удаж болно (2026-12-10-нд хоёр удаа дараалан унасан): 30 секунд хүлээнэ.
let port = 0; for (let i = 0; i < 300 && !port; i++) { await sleep(100); try { port = +fs.readFileSync(path.join(prof, 'DevToolsActivePort'), 'utf8').split('\n')[0]; } catch (e) {} }
if (!port) { console.error('Chrome эхэлсэнгүй'); chrome.kill(); process.exit(2); }
const ver = await (await fetch('http://127.0.0.1:' + port + '/json/version')).json();
const ws = new WebSocket(ver.webSocketDebuggerUrl); await new Promise(r => ws.onopen = r);
let seq = 0; const wait = new Map();
ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id && wait.has(m.id)) { const w = wait.get(m.id); wait.delete(m.id); m.error ? w.rej(new Error(m.error.message)) : w.res(m.result); } };
const send = (method, params = {}, sessionId) => { const id = ++seq; ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) })); return new Promise((res, rej) => wait.set(id, { res, rej })); };
const UAS = {
  iosSafari: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1',
  android: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
  igIos: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 Instagram 357.0.0.0 (iPhone15,3; iOS 18_1; en_US)',
  fbAndroid: 'Mozilla/5.0 (Linux; Android 14; Pixel 8; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/131.0.0.0 Mobile Safari/537.36 [FB_IAB/FB4A;FBAV/490.0.0.0;]',
  desktop: ''
};
// share: 'ok' | 'none' | 'notallowed-once'
const stub = mode => `(() => {
  try { if (!localStorage.getItem('tf_lang')) localStorage.setItem('tf_lang', 'mn'); } catch (e) {}
  window.__shares = []; window.__toasts = [];
  const of = window.fetch; window.fetch = (u, o) => String(u).includes('api.kittera.com') ? Promise.resolve(new Response('{}', { headers: { 'Content-Type': 'application/json' } })) : of(u, o);
  if ('${mode}' === 'none') { delete Navigator.prototype.share; delete Navigator.prototype.canShare; return; }
  let n = 0;
  Navigator.prototype.canShare = function (d) { return !!(d && d.files && d.files.length); };
  Navigator.prototype.share = function (d) { n++; window.__shares.push(Object.keys(d).sort().join(',') + (d.text ? '|text' : '') + '|files=' + (d.files ? d.files.length : 0));
    if ('${mode}' === 'notallowed-once' && n === 1) return Promise.reject(new DOMException('no gesture', 'NotAllowedError'));
    return Promise.resolve(); };
})();`;
const results = [];
async function run(name, ua, mode, check) {
  const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
  const { sessionId: S } = await send('Target.attachToTarget', { targetId, flatten: true });
  await send('Page.enable', {}, S); await send('Runtime.enable', {}, S);
  if (ua) await send('Emulation.setUserAgentOverride', { userAgent: ua }, S);
  await send('Page.addScriptToEvaluateOnNewDocument', { source: stub(mode) }, S);
  await send('Page.navigate', { url: APP }, S); await sleep(2500);
  const ev = async x => { const r = await send('Runtime.evaluate', { expression: x, awaitPromise: true, returnByValue: true }, S); if (r.exceptionDetails) throw new Error(x + ' → ' + JSON.stringify(r.exceptionDetails.exception?.description || r.exceptionDetails.text)); return r.result.value; };
  await ev(`(async () => { const c = document.createElement('canvas'); c.width = 60; c.height = 100; const b = await new Promise(r => c.toBlob(r, 'image/png')); await window.__shareBlob(b); await new Promise(r => setTimeout(r, 400)); return true; })()`);
  const st = await ev(`({ shares: window.__shares, sheet: !!document.querySelector('.sheet img.shprev.save'), img: (() => { const i = document.querySelector('.sheet img.shprev.save'); return i ? i.src.slice(0, 22) : ''; })(),
    title: document.querySelector('.sheet[aria-label="Зураг хадгалах"] h2')?.textContent || '', texts: [...document.querySelectorAll('.sheet[aria-label="Зураг хадгалах"] p')].map(p => p.textContent),
    btns: [...document.querySelectorAll('.sheet[aria-label="Зураг хадгалах"] button')].map(b => b.textContent), toast: document.getElementById('toast').textContent,
    focusIn: !!document.activeElement?.closest('.sheet[aria-label="Зураг хадгалах"]'),
    callout: (() => { const i = document.querySelector('.sheet img.shprev.save'); return i ? getComputedStyle(i).webkitTouchCallout || getComputedStyle(i).userSelect : ''; })() })`);
  let extra = null;
  if (mode === 'notallowed-once') {
    await ev(`(async () => { [...document.querySelectorAll('.sheet[aria-label="Зураг хадгалах"] button')].find(b => b.textContent === 'Хуваалцах').click(); await new Promise(r => setTimeout(r, 300)); return true; })()`);
    extra = await ev(`({ shares: window.__shares, sheetGone: !document.querySelector('.sheet[aria-label="Зураг хадгалах"]') })`);
  }
  let ok = true, why = '';
  try { check(st, extra); } catch (e) { ok = false; why = e.message; }
  results.push(ok); console.log(ok ? 'OK  ' : 'FAIL', name, JSON.stringify(st), extra ? JSON.stringify(extra) : '', why);
  await send('Target.closeTarget', { targetId });
}
const must = (c, m) => { if (!c) throw new Error(m); };
await run('iPhone Safari: зөвхөн зураг (бичвэргүй)', UAS.iosSafari, 'ok', s => { must(s.shares.length === 1 && s.shares[0] === 'files|files=1', 'iOS-д бичвэр явлаа'); must(!s.sheet, 'цонх гарах ёсгүй'); });
await run('Android Chrome: зураг + холбоос бичвэр', UAS.android, 'ok', s => { must(s.shares[0] === 'files,text|text|files=1', 'Android бичвэргүй'); must(!s.sheet, 'цонх гарах ёсгүй'); });
await run('Instagram доторх хөтөч (iPhone): зураг харуулж хадгалуулна', UAS.igIos, 'none', s => { must(s.sheet && s.img.startsWith('data:image/png'), 'зураг алга'); must(s.texts.some(t => t.includes('⋯')), 'хөтөч дээр нээх заавар алга'); must(s.btns.join() === 'Хаах', 'товч буруу ' + s.btns); must(s.focusIn, 'фокус цонхонд ороогүй'); });
await run('Facebook доторх хөтөч (Android): зураг харуулж хадгалуулна', UAS.fbAndroid, 'none', s => { must(s.sheet && s.texts.some(t => t.includes('⋯')), 'цонх/заавар алга'); });
await run('iPhone: эрх алдагдвал цонхны товчоор дахин хуваалцана', UAS.iosSafari, 'notallowed-once', (s, x) => { must(s.sheet && s.btns.join() === 'Хуваалцах,Хаах', 'товч ' + s.btns); must(!s.texts.some(t => t.includes('⋯')), 'хөтөчийн заавар илүү'); must(x.shares.length === 2 && x.shares[1] === 'files|files=1' && x.sheetGone, 'дахин хуваалцаагүй'); });
await run('Компьютер: зургийг татна', UAS.desktop, 'none', s => { must(!s.sheet && s.toast.includes('татлаа'), 'татаагүй'); });
console.log(results.every(Boolean) ? 'ALL PASS' : 'SOME FAILED');
chrome.kill(); server.close(); process.exit(results.every(Boolean) ? 0 : 1);
