#!/usr/bin/env node
// Twofess-ийн үндсэн урсгалын автомат тест (2026-12-09).
//   Бүртгүүлэхээс өмнө эхний асуултад хариулах → имэйлээр бүртгүүлэх (хариулт өөрөө илгээгдэнэ) → хайртаа урих → хайрт нь
//   холбоосоор орж, хариулаад бүртгүүлэх → хоёулаа хариултаа харах → сэтгэл санаа → хонх → хуваалцах карт →
//   «Бүртгэлтэй юу? Нэвтрэх» → Google-ээр нэвтрэх (Google руу шилжих, буцаж ирэх, нэр батлах).
// Хөтөч = Chrome (headless), Chrome DevTools Protocol-оор. Нэмэлт сан СУУЛГАХГҮЙ: Node 22+ (WebSocket, fetch).
// Сервер = ЖИНХЭНЭ api.kittera.com. Үүссэн хос «туршилт» (is_test) бөгөөд төгсгөлд бүртгэлүүд устгагдана.
// Хуурамчаар солих зүйл (жинхэнэ имэйл явуулахгүй, Google бүртгэлгүй ажиллахын тулд):
//   tf_email_login (код илгээх), tf_email_login_verify (кодыг шалгах), tf_social_start/finish (Google-ийн токен шалгах),
//   tf_state-ийн «имэйл холбосон» тэмдэг. Тэдгээрийн серверийн дүрэм db/twofess_email_test.sql, twofess_google_test.sql-д.
// Ажиллуулах:  node test/e2e.mjs        (CHROME=<chrome-ийн зам>  HEADFUL=1 бол цонхтой)
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const API = 'https://api.kittera.com/rpc/';
const CHROME = process.env.CHROME || [
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/usr/bin/google-chrome', '/usr/bin/google-chrome-stable', '/usr/bin/chromium', '/usr/bin/chromium-browser'
].find(p => fs.existsSync(p));
if (!CHROME) { console.error('Chrome олдсонгүй. CHROME=<зам> гэж заа.'); process.exit(2); }

const tokens = [];          // төгсгөлд устгах бүртгэлүүд
const log = (...a) => console.log('·', ...a);
const sleep = ms => new Promise(r => setTimeout(r, ms));
let failed = false;

async function api(fn, body) {
  const r = await fetch(API + fn, { method: 'POST', headers: { 'Content-Type': 'application/json', 'Prefer': 'params=single-object' },
    body: JSON.stringify(body) });
  return r.json();
}

// ── Апп-ыг локал серверээс өгнө (засварласан кодыг шалгана) ──
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.svg': 'image/svg+xml', '.png': 'image/png',
  '.woff2': 'font/woff2', '.webmanifest': 'application/manifest+json', '.jpg': 'image/jpeg' };
const server = http.createServer((req, res) => {
  let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (p.endsWith('/')) p += 'index.html';
  const f = path.join(ROOT, p);
  if (!f.startsWith(ROOT) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'Content-Type': TYPES[path.extname(f)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
  fs.createReadStream(f).pipe(res);
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const APP = 'http://127.0.0.1:' + server.address().port + '/';

// ── Chrome + CDP ──
const prof = fs.mkdtempSync(path.join(os.tmpdir(), 'tf-e2e-'));
const chrome = spawn(CHROME, [
  ...(process.env.HEADFUL ? [] : ['--headless=new']), '--remote-debugging-port=0', '--user-data-dir=' + prof,
  '--no-first-run', '--no-default-browser-check', '--disable-gpu', '--disable-extensions',
  ...(process.env.CI ? ['--no-sandbox'] : []), 'about:blank'
], { stdio: 'ignore' });
let port = 0;
for (let i = 0; i < 100 && !port; i++) {
  await sleep(100);
  try { port = +fs.readFileSync(path.join(prof, 'DevToolsActivePort'), 'utf8').split('\n')[0]; } catch (e) {}
}
if (!port) { console.error('Chrome эхэлсэнгүй'); process.exit(2); }
const ver = await (await fetch('http://127.0.0.1:' + port + '/json/version')).json();
const ws = new WebSocket(ver.webSocketDebuggerUrl);
await new Promise((res, rej) => { ws.onopen = res; ws.onerror = rej; });
let seq = 0;
const wait = new Map(), handlers = [];
ws.onmessage = e => {
  const m = JSON.parse(e.data);
  if (m.id && wait.has(m.id)) { const w = wait.get(m.id); wait.delete(m.id); m.error ? w.rej(new Error(m.error.message)) : w.res(m.result); return; }
  if (m.method) handlers.forEach(h => h(m));
};
function send(method, params = {}, sessionId) {
  const id = ++seq;
  ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
  return new Promise((res, rej) => wait.set(id, { res, rej }));
}
const b64 = s => Buffer.from(s).toString('base64');
const CORS = [{ name: 'Content-Type', value: 'application/json' }, { name: 'Access-Control-Allow-Origin', value: '*' }];

// Нэг хэрэглэгч = тусдаа хөтчийн профайл (cookie, localStorage тусдаа), утасны дэлгэц.
async function user(label, lang = 'mn') {
  const { browserContextId } = await send('Target.createBrowserContext');
  const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId });
  const { sessionId: S } = await send('Target.attachToTarget', { targetId, flatten: true });
  const u = { label, S, rpc: [], google: null, tokens: [], failNextAnswer: false, acceptDialog: true, dialogs: [] };
  await send('Page.enable', {}, S);
  await send('Runtime.enable', {}, S);
  await send('Network.enable', {}, S);
  await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true }, S);
  await send('Emulation.setTimezoneOverride', { timezoneId: lang === 'en' ? 'America/New_York' : 'Asia/Ulaanbaatar' }, S).catch(() => {});
  await send('Emulation.setLocaleOverride', { locale: lang === 'en' ? 'en-US' : 'mn-MN' }, S).catch(() => {});
  await send('Page.addScriptToEvaluateOnNewDocument', { source:
    "try{if(!localStorage.getItem('tf_lang'))localStorage.setItem('tf_lang','" + lang + "')}catch(e){}" }, S);
  await send('Browser.grantPermissions', { origin: APP.slice(0, -1), browserContextId,
    permissions: ['clipboardReadWrite', 'clipboardSanitizedWrite'] }).catch(() => {});
  await send('Fetch.enable', { patterns: [
    { urlPattern: '*/rpc/tf_email_login', requestStage: 'Request' },
    { urlPattern: '*/rpc/tf_email_login_verify', requestStage: 'Request' },
    { urlPattern: '*/rpc/tf_social_start', requestStage: 'Request' },
    { urlPattern: '*/rpc/tf_social_finish', requestStage: 'Request' },
    { urlPattern: '*/rpc/tf_answer', requestStage: 'Request' },
    { urlPattern: '*/rpc/tf_state', requestStage: 'Response' },
    { urlPattern: 'https://accounts.google.com/*', requestStage: 'Request' }
  ] }, S);
  handlers.push(async m => {
    if (m.sessionId !== S) return;
    if (m.method === 'Page.javascriptDialogOpening') {
      u.dialogs.push(m.params.message);
      return send('Page.handleJavaScriptDialog', { accept: u.acceptDialog }, S);
    }
    if (m.method === 'Network.requestWillBeSent' && m.params.request.url.startsWith(API)) u.rpc.push(m.params.request.url.slice(API.length));
    if (m.method !== 'Fetch.requestPaused') return;
    const p = m.params, url = p.request.url, rid = p.requestId;
    const fulfill = body => send('Fetch.fulfillRequest', { requestId: rid, responseCode: 200, responseHeaders: CORS, body: b64(JSON.stringify(body)) }, S);
    try {
      // CORS-ийн урьдчилсан (OPTIONS) хүсэлтийг жинхэнэ сервер хариулна.
      if (p.request.method === 'OPTIONS') return send('Fetch.continueRequest', { requestId: rid }, S);
      if (url.startsWith('https://accounts.google.com/')) { u.google = url; return send('Fetch.failRequest', { requestId: rid, errorReason: 'Aborted' }, S); }
      if (url.endsWith('/rpc/tf_answer') && u.failNextAnswer) {
        u.failNextAnswer = false;
        return send('Fetch.failRequest', { requestId: rid, errorReason: 'Failed' }, S);
      }
      if (url.endsWith('/rpc/tf_state') && p.responseStatusCode) {
        const r = await send('Fetch.getResponseBody', { requestId: rid }, S);
        const j = JSON.parse(r.base64Encoded ? Buffer.from(r.body, 'base64').toString() : r.body);
        if (j.ok && !j.email) j.email = 'e***@example.com';   // имэйл холбосон гэж үзнэ (код явуулахгүй)
        return send('Fetch.fulfillRequest', { requestId: rid, responseCode: 200, responseHeaders: CORS, body: b64(JSON.stringify(j)) }, S);
      }
      const body = JSON.parse(p.request.postData || '{}');
      if (url.endsWith('/rpc/tf_email_login')) return fulfill({ ok: true });
      if (url.endsWith('/rpc/tf_email_login_verify')) {
        if (body.code !== '123456') return fulfill({ ok: false, why: 'code' });
        if (!body.name) return fulfill({ ok: false, why: 'new' });
        const r = body.invite ? await api('tf_join', { invite: body.invite, name: body.name, device: body.device })
          : await api('tf_create', { name: body.name, test: true, device: body.device });
        if (r.ok) { tokens.push(r.token); u.tokens.push(r.token); }
        return fulfill(r.ok ? { ok: true, token: r.token, created: true } : r);
      }
      if (url.endsWith('/rpc/tf_social_start')) return fulfill(body.cred === 'e2e.id.token' ? { ok: true, id: 1, key: 'k' } : { ok: false, why: 'bad' });
      if (url.endsWith('/rpc/tf_social_finish')) {
        const r = await api('tf_create', { name: 'Google User', test: true, device: body.device });
        if (r.ok) { tokens.push(r.token); u.tokens.push(r.token); }
        return fulfill(r.ok ? { ok: true, token: r.token, created: true } : r);
      }
      return send('Fetch.continueRequest', { requestId: rid }, S);
    } catch (e) {
      console.error('mock алдаа', url, e.message);
      send('Fetch.continueRequest', { requestId: rid }, S).catch(() => {});
    }
  });
  u.ev = async expr => {
    const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true }, S);
    if (r.exceptionDetails) throw new Error(label + ': ' + (r.exceptionDetails.exception && r.exceptionDetails.exception.description || r.exceptionDetails.text));
    return r.result.value;
  };
  u.size = (width, height) => send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 2, mobile: true }, S);
  // Дэлгэцийн зураг (CI дээр «e2e-screens» болж хадгалагдана, зөвхөн туршилтын хос).
  u.shot = async name => {
    await sleep(600);
    const r = await send('Page.captureScreenshot', { format: 'png' }, S).catch(() => null);
    if (r) fs.writeFileSync(path.join(os.tmpdir(), 'tf-shot-' + name + '.png'), Buffer.from(r.data, 'base64'));
  };
  u.until = async (expr, what, ms = 20000) => {
    const end = Date.now() + ms;
    for (;;) {
      let v = null;
      try { v = await u.ev(expr); } catch (e) {}
      if (v) return v;
      if (Date.now() > end) {
        const shot = await send('Page.captureScreenshot', { format: 'png' }, S).catch(() => null);
        if (shot) fs.writeFileSync(path.join(os.tmpdir(), 'tf-e2e-fail.png'), Buffer.from(shot.data, 'base64'));
        throw new Error(label + ': хүлээгээд болсонгүй: ' + what + ' (дэлгэц: ' + path.join(os.tmpdir(), 'tf-e2e-fail.png') + ')');
      }
      await sleep(200);
    }
  };
  u.go = url => send('Page.navigate', { url }, S);
  u.type = (sel, v) => u.ev(`(() => { const e = document.querySelector(${JSON.stringify(sel)}); e.focus(); e.value = ${JSON.stringify(v)};
    e.dispatchEvent(new Event('input', { bubbles: true })); return 1; })()`);
  u.click = sel => u.ev(`(() => { document.querySelector(${JSON.stringify(sel)}).click(); return 1; })()`);
  u.submit = sel => u.ev(`(() => { document.querySelector(${JSON.stringify(sel)}).requestSubmit(); return 1; })()`);
  u.visible = sel => `(() => { const e = document.querySelector(${JSON.stringify(sel)}); return !!e && !!(e.offsetWidth || e.offsetHeight || e.getClientRects().length); })()`;
  u.text = sel => `((document.querySelector(${JSON.stringify(sel)}) || {}).innerText || '')`;
  return u;
}

async function step(name, fn) {
  const t = Date.now();
  try { await fn(); log('OK', name, '(' + ((Date.now() - t) / 1000).toFixed(1) + 'с)'); }
  catch (e) { failed = true; console.error('✗', name, '\n ', e.message); throw e; }
}

try {
  const A = await user('А'), B = await user('Б'), G = await user('Google');
  let code = '';

  await step('А бүртгүүлэхээс өмнө эхний асуултад хариулна', async () => {
    await A.go(APP);
    await A.until(A.visible('#welcome-slot #try #f-try'), 'нүүр хуудасны асуулт');
    if (await A.ev(A.visible('#a-email'))) throw new Error('хариулахаас өмнө бүртгэл гарлаа');
    await A.type('#in-try', 'Хариулт А');
    await A.submit('#f-try');
    await A.until(`${A.text('#try-mine')}.includes('Хариулт А')`, 'хадгалсан хариулт');
  });

  await step('Холболт тасарсан ч А-гийн эхний хариулт ноорогт үлдэнэ', async () => {
    await A.until(A.visible('#welcome-slot #a-email'), 'нүүр хуудасны имэйлийн маягт');
    await A.type('#in-aemail', 'e2e-a@example.com');
    await A.submit('#a-email');
    await A.until(A.visible('#a-code'), 'код оруулах талбар');
    await A.type('#in-acode', '123456');
    await A.until(A.visible('#a-name'), 'нэр асуух талбар');
    await A.type('#in-aname', 'Тест А');
    A.failNextAnswer = true;
    await A.submit('#a-name');
    await A.until(A.visible('#invite'), 'хайртаа урих карт');
    await A.until(`${A.text('#err-ans')}.includes('Нооргийг хадгаллаа')`, 'ноорог хадгалсны тайлбар');
    await A.go(APP);
    await A.until(`document.querySelector('#in-ans').value === 'Хариулт А'`, 'дахин нээхэд хадгалагдсан ноорог');
  });

  await step('А хайртаа урина (холбоосыг хуулна)', async () => {
    const link = await A.ev(A.text('#inv-link'));
    code = (/[?&]j=([a-z0-9]{8})/.exec(link) || [])[1];
    if (!code) throw new Error('урилгын код олдсонгүй: ' + link);
    await A.click('#b-copy-inv');
    const end = Date.now() + 5000;
    while (!A.rpc.includes('tf_invited') && Date.now() < end) await sleep(200);
    if (!A.rpc.includes('tf_invited')) throw new Error('tf_invited дуудагдсангүй');
  });

  await step('Урилгын хуудсанд А хариулсан эсэхийг зөв тайлбарлана', async () => {
    await B.go(APP + '?j=' + code);
    await B.until(`${B.text('#join-slot #try-from')}.includes('чамтай хамт хариулахыг хүсэж байна')`, 'А хараахан хариулаагүй үеийн урилга');
    await B.type('#in-try', 'Хариулт Б');
    await B.submit('#f-try');
    await B.until(`${B.text('#try-next')}.includes('Хайрт чинь хариулсны дараа')`, 'А хариулахыг хүлээх тайлбар');
    await A.submit('#f-answer');
    await A.until(`${A.text('#answers')}.includes('Хариулт А')`, 'ноорог дахин илгээгдсэн');
    await B.go(APP + '?j=' + code);
    await B.until(`${B.text('#join-slot #try-from')}.includes('Тест А хариулчихсан')`, 'А хариулсны дараах урилга');
    await B.until(`${B.text('#try-next')}.includes('Тэгээд хоёулаа хариултаа харна')`, 'хариултууд нээгдэх тайлбар');
    if ((await B.ev('document.body.innerText')).includes('Хариулт А')) throw new Error('урилгын хуудсанд А-гийн хариулт харагдлаа');
  });

  await step('Б бүртгүүлээд нэгдэнэ, хоёулаа хариултаа харна', async () => {
    await B.until(B.visible('#join-slot #a-email'), 'урилгын хуудасны имэйлийн маягт');
    await B.type('#in-aemail', 'e2e-b@example.com');
    await B.submit('#a-email');
    await B.until(B.visible('#a-code'), 'код оруулах талбар');
    await B.type('#in-acode', '123456');
    await B.until(B.visible('#a-name'), 'нэр асуух талбар');
    await B.type('#in-aname', 'Тест Б');
    await B.submit('#a-name');
    await B.until(`${B.text('#pair')}.includes('Тест А')`, 'хос болсон (толгойд хайртын нэр)');
    await B.until(`${B.text('#answers')}.includes('Хариулт А') && ${B.text('#answers')}.includes('Хариулт Б')`, 'хоёр хариулт');
    // Хариулт нээгдэх мөч (аудит 2026-12-09): хоёр хүний төлөв, ярилцах санал, хуваалцах нь туслах холбоос.
    await B.until(`${B.text('#duo')}.includes('Чи хариулсан') && ${B.text('#duo')}.includes('Тест А хариулсан')`, 'хоёр хүний төлөв');
    await B.until(B.visible('#answers .talk'), 'ярилцах санал');
    if (await B.ev("!!document.querySelector('#answers .shl')")) throw new Error('хуваалцах товч гол хэсэгт үлдлээ');
  });

  await step('Б сэтгэл санаагаа хуваалцана, А харна', async () => {
    await B.until(B.visible('#mood .mgrid'), 'сэтгэл санааны товч');
    await B.click('#mood .mgrid button[aria-label="Сайхан"]');
    await B.until(`${B.text('#mood')}.includes('Сайхан')`, 'сонгосон сэтгэл санаа');
    await A.go(APP);
    await A.until(`${A.text('#answers')}.includes('Хариулт Б')`, 'А дээр хайртын хариулт нээгдсэн');
    await A.until(`${A.text('#mood')}.includes('Тест Б') && ${A.text('#mood')}.includes('Сайхан')`, 'А дээр хайртын сэтгэл санаа');
  });

  await step('А хонхноос хайртын үйлдлийг харна, мөр дарахад холбогдох хуудас нээгдэнэ', async () => {
    await A.until(`${A.visible('#b-bell')} && !document.getElementById('bell-n').hidden`, 'хонхны тоо');
    await A.click('#b-bell');
    await A.until(`[...document.querySelectorAll('.bl-row.new')].some(r => r.textContent.includes('Тест Б') && r.textContent.includes('сэтгэл санаагаа'))`, 'хонхонд хайртын сэтгэл санаа');
    await A.until(`document.getElementById('bell-n').hidden`, 'нээхэд тоо арилсан');
    await A.ev(`(() => { [...document.querySelectorAll('.bl-row')].find(r => r.textContent.includes('сэтгэл санаагаа')).click(); return 1; })()`);
    await A.until(`!document.querySelector('.sheet-bg') && document.querySelector('.tab.on').dataset.tab === 'today'`, 'мөр дарахад өнөөдрийн хуудас');
    await A.click('#b-bell');
    await A.until(`(() => { const r = [...document.querySelectorAll('.bl-row')].find(r => r.textContent.includes('сэтгэл санаагаа')); return !!r && !r.classList.contains('new'); })()`, 'дарсан мөр уншсан болсон');
    await A.click('.bl-sheet .sx');
    await A.until(`!document.querySelector('.sheet-bg')`, 'хонх хаагдсан');
  });

  await step('Хариултын хуваалцах карт нээгдэнэ', async () => {
    await A.click('#today-thread .shl');
    await A.until(`(() => { const i = document.querySelector('.sheet .shprev'); return !!i && i.complete && i.naturalWidth === 1080; })()`, 'зураг');
    await A.click('.sheet .btn.ghost');
  });

  await step('Хамтдаа хэсэгт уулзалт эхэнд гарч, хэрэгтэй хэсгээ тусад нь нээнэ', async () => {
    await A.click('.tab[data-tab="us"]');
    await A.until(A.visible('#meet .us-setup button'), 'уулзах өдөр нэмэх товч');
    if (await A.ev("document.querySelectorAll('.us-tool[open]').length") !== 0) throw new Error('Дэд хэсгүүд анхнаасаа нээлттэй байна');
    await A.click('#meet .us-setup button');
    const day = await A.ev("new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Ulaanbaatar' }).format(new Date())");
    await A.type('#meet input[type="date"]', day);
    await A.submit('#meet form');
    await A.until("document.querySelector('#us-agenda').firstElementChild.id === 'meet' && document.querySelector('#meet .big')?.textContent.includes('Өнөөдөр')", 'товлосон уулзалт эхэнд гарсан');
    await A.click('.us-tool:has(#memories) > summary');
    await A.until(A.visible('#memories button'), 'дурсамж нээгдсэн');
    // Хавтан дарахад тэр хэсэг л харагдана (2026-12-10): бусад хавтан, ой, уулзалт нуугдана.
    if (await A.ev(A.visible('#us-agenda')) || await A.ev(A.visible('.us-tool:has(#dates)'))) throw new Error('Дэд хэсэг нээгдэхэд бусад нь нуугдаагүй');
    await A.click('#memories button');
    await A.type('#memories input[aria-label="Гарчиг"]', 'Туршилтын дурсамж');
    await A.click('.us-tool:has(#memories) > summary');
    await A.click('.us-tool:has(#memories) > summary');
    if (await A.ev("document.querySelector('#memories input[aria-label=Гарчиг]').value") !== 'Туршилтын дурсамж') throw new Error('Дурсамжийн ноорог алга боллоо');
    await A.click('#memories form .btn.ghost');
    await A.click('.us-tool:has(#dates) > summary');
    await A.until(A.visible('#dates button'), 'болзооны санаа нээгдсэн');
    await A.click('.us-tool:has(#ltest) > summary');
    await A.until(A.visible('#ltest button'), 'хайрын хэлний тест нээгдсэн');
    await A.click('#ltest .btn.wide');
    for (let i = 1; i <= 30; i++) {
      await A.until(`(document.querySelector('#ltest .qnum') || {}).textContent === '${i} / 30'`, 'хайрын хэлний асуулт ' + i);
      if (i === 3) { // «Өмнөх асуулт» буцаана
        await A.click('#ltest .row .linkbtn');
        await A.until(`(document.querySelector('#ltest .qnum') || {}).textContent === '2 / 30'`, 'хайрын хэлний өмнөх асуулт');
        await A.click('#ltest .opt');
        await A.until(`(document.querySelector('#ltest .qnum') || {}).textContent === '3 / 30'`, 'хайрын хэлний асуулт 3 дахин');
      }
      await A.click('#ltest .opt');
    }
    await A.until(A.visible('#ltest .lhead'), 'хайрын хэлний дүн гарсан');
    if (!/\d+\/12/.test(await A.ev("document.querySelector('#ltest .lall .lbars').textContent"))) throw new Error('хайрын хэлний оноо алга');
    if (!/хайрын хэл/i.test(await A.ev("document.querySelector('#ltest .step').textContent"))) throw new Error('«Чиний хайрын хэл» гарчиг алга');
    // Дүн таарсан эсэх (нэг даралт), хайртын хэлийг таах
    await A.until(A.visible('#ltest .lfit .ftag'), 'хайрын хэлний «таарч байна уу» асуулт');
    await A.click('#ltest .lfit .ftag');
    await A.until("!document.querySelector('#ltest .lfit')", 'хайрын хэлний «таарч байна уу» хадгалагдсан');
    await A.until(A.visible('#ltest .lguess .ftag'), 'хайртын хэлийг таах');
    await A.click('#ltest .lguess .ftag');
    await A.until("(document.querySelector('#ltest') || {}).textContent.includes('Чиний таамаг')", 'таамаг хадгалагдсан');
    await A.click('.us-tool:has(#badges) > summary');
    await A.until(A.visible('#badges .bdg'), 'шагнал нээгдсэн');
    if (!/\d+ \/ \d+/.test(await A.ev(A.text('#us-sub-badge')))) throw new Error('шагналын хавтан дээр тоо алга');
    await A.click('.us-tool:has(#badges) > summary');
    await A.until(A.visible('#anniv .us-setup button') + ' && ' + A.visible('.us-tool:has(#dates)'), 'хавтан руу буцсан');
    await A.click('#anniv .us-setup button');
    await A.type('#anniv input[type="date"]', day);
    await A.submit('#anniv form');
    await A.until(A.visible('#anniv .big'), 'ойн огноо хадгалагдсан');
    await A.click('#meet .links button:last-child');
    await A.until("document.querySelector('#us-agenda').firstElementChild.id === 'anniv'", 'уулзалтыг арилгахад ой эхэнд гарсан');
  });

  await step('Хувийн зураг, «Хэн нь илүү?», 7 хоногийн даалгавар, зөвлөмж', async () => {
    // Хувийн зураг: А зураг оруулна → толгой, бүртгэл дээр; Б «Хамтдаа»-гийн хосын толгойд хоёр дугуй зураг харна.
    await A.click('#b-account');
    await A.until(A.visible('#b-av'), 'зураг нэмэх холбоос');
    await A.ev(`(() => { const c = document.createElement('canvas'); c.width = 300; c.height = 200; const g = c.getContext('2d');
      g.fillStyle = '#7c4dff'; g.fillRect(0, 0, 300, 200);
      c.toBlob(b => { const dt = new DataTransfer(); dt.items.add(new File([b], 'a.png', { type: 'image/png' }));
        const i = document.querySelector('#in-av'); i.files = dt.files; i.dispatchEvent(new Event('change')); }); return 1; })()`);
    await A.until(A.visible('#acc-avatar img') + ' && ' + A.visible('#b-av-del'), 'зураг хадгалагдсан');
    await A.click('#b-acc-back');
    await A.until(A.visible('#avatar img'), 'толгойд зураг');
    await B.go(APP);
    await B.until(B.visible('#v-main'), 'Б үндсэн дэлгэц');
    await B.click('.tab[data-tab="us"]');
    await B.until(B.visible('#anniv .av2 img'), 'Б хосын толгойд А-гийн зураг');

    // «Хэн нь илүү?»: А өөрийгөө сонгоно, Б А-г сонгоно → санал нийллээ
    await A.click('.tab[data-tab="play"]');
    await A.until(A.visible('#who-tool'), '«Хэн нь илүү?» хавтан');
    await A.click('#who-tool > summary');
    await A.until(A.visible('#who .who-btn'), '«Хэн нь илүү?» сонголт');
    await A.click('#who .who-btn');
    await A.until("(document.querySelector('#who .qnum') || {}).textContent === 'Асуулт 2 / 10'", '«Хэн нь илүү?» дараагийн асуулт');
    await A.until(`${A.text('#who')}.includes('хайртынхаа хариуг хүлээж')`, 'А-д сонголт нь хайртыг хүлээж байгаа нь харагдана');
    await A.ev('(window.__same = 1)');   // А-гийн дэлгэц нээлттэй хэвээр: үр дүн өөрөө гарч ирэхийг доор шалгана
    await B.click('.tab[data-tab="play"]');
    await B.until(`${B.text('#us-sub-who')}.includes('хүлээж')`, 'Б-д А сонгоод хүлээж байна');
    // «Дараагийнх» карт хайрт хүлээж буй «Хэн нь илүү?»-г санал болгоно (2026-12-10: өмнө нь зөвхөн багцыг, «Хэн нь илүү?» доор нуугддаг байв)
    await B.until(B.visible('#play-next') + ` && ${B.text('#play-next')}.includes('Хэн нь илүү')`, 'Б-гийн «Дараагийнх» картад «Хэн нь илүү?»');
    await B.click('#play-next .btn');
    await B.until(B.visible('#who .who-btn'), 'Б-гийн сонголт');
    await B.ev("(document.querySelectorAll('#who .who-btn')[1].click(), 1)");
    await B.until(`${B.text('#who .gfresh')}.includes('Санал нийллээ')`, '«Хэн нь илүү?» дүн асуултын дээр');
    await B.shot('who-result');
    // 2026-12-25: хоёулаа өдрийн асуултаа хариулчихсан үед хайртын хариу нээлттэй дэлгэц дээр огт гарч ирдэггүй байв.
    await A.until(`window.__same === 1 && ${A.text('#who .gfresh')}.includes('Санал нийллээ')`, 'А-гийн нээлттэй дэлгэц дээр дүн өөрөө гарна');
    await A.shot('who-live');
    await A.click('#who-tool > summary');
    await B.click('#who-tool > summary');

    // «Хэр сайн мэдэх вэ?»: А хариулаад таана → Б хариулна → А-гийн нээлттэй дэлгэц дээр дүн өөрөө гарна.
    // Бага дэлгэц дээр (375×667) хоёр дахь алхам харагдах ёстой: өмнө нь дэлгэцийн доор нуугдаж, товч ажиллаагүй мэт санагддаг байв.
    for (const u of [A, B]) await u.size(375, 667);
    await A.click('#quiz-tool > summary');
    await A.until(A.visible('#quiz .opt'), '«Хэр сайн мэдэх вэ?» сонголт');
    await A.shot('quiz-1');
    await A.click('#quiz .opt');
    await A.until("(() => { const r = document.querySelector('#quiz .gstep2')?.getBoundingClientRect(); return r && r.bottom <= innerHeight + 1 && r.top >= 0; })()", 'хоёр дахь алхам дэлгэц дээр бүтэн харагдана');
    await A.shot('quiz-2');
    await A.click('#quiz .gstep2 .opt');
    await A.until(`${A.text('#quiz .gfresh')}.includes('Хадгаллаа')`, 'хариулт хадгалагдсаныг хэлнэ');
    await A.until("(() => { const r = document.querySelector('#quiz .q')?.getBoundingClientRect(); return r && r.top >= 0 && r.bottom <= innerHeight; })()", 'дараагийн асуулт дэлгэц дээр');
    await A.shot('quiz-saved');
    await B.click('#quiz-tool > summary');
    await B.until(`${B.text('#quiz')}.includes('чамайг хүлээж байна')`, 'Б-д А хүлээж байгаа нь харагдана');
    await B.click('#quiz .opt');
    await B.until(B.visible('#quiz .gstep2 .opt'), 'Б-гийн хоёр дахь алхам');
    await B.click('#quiz .gstep2 .opt');
    await B.until(`${B.text('#quiz .gfresh')}.includes('чи зөв таалаа')`, 'Б зөв таасан нь шууд гарна');
    await A.until(`window.__same === 1 && ${A.text('#quiz .gfresh')}.includes('чи зөв таалаа')`, 'А-гийн нээлттэй дэлгэц дээр таасан дүн өөрөө гарна');
    await A.shot('quiz-live');
    // Хамгийн нарийн утсанд (320) шинэ карт, асуулт хажуу тийш гарахгүй.
    await A.size(320, 568);
    await A.until("document.documentElement.scrollWidth <= 320 && [...document.querySelectorAll('#quiz .gfresh, #quiz .opt')].every(e => { const r = e.getBoundingClientRect(); return r.left >= 0 && r.right <= 320 && e.scrollWidth <= e.clientWidth; })", '320 өргөнд багтана');
    for (const u of [A, B]) { await u.size(390, 844); await u.click('#quiz-tool > summary'); }

    // 7 хоногийн даалгавар: А «Хийлээ» → Б-д «хийчихсэн»
    await A.click('.tab[data-tab="us"]');
    await A.until(A.visible('#week-tool'), '7 хоногийн даалгаврын хавтан');
    await A.click('#week-tool > summary');
    await A.until(A.visible('#week .btn.wide'), '«Хийлээ» товч');
    await A.click('#week .btn.wide');
    await A.until(`${A.text('#week .wk-st')}.includes('хийсэн')`, 'даалгавар тэмдэглэгдсэн');
    await A.click('#week-tool > summary');
    await B.click('.tab[data-tab="us"]');
    await B.until(`${B.text('#us-sub-week')}.includes('хийчихсэн')`, 'Б-д А хийсэн гэж харагдана');

    // Хосын зөвлөмж: өдөр бүр нэг нээгдэнэ. Хос дөнгөж үүссэн тул зөвхөн өнөөдрийнх, маргаашийнх харагдахгүй
    // (өдрөөр нээгдэхийг db/twofess_play2_test.sql шалгана).
    await A.until(A.visible('#tips-tool'), 'зөвлөмжийн хавтан');
    await A.click('#tips-tool > summary');
    await A.until(A.visible('#tips .tip-today h3') + " && document.querySelectorAll('#tips details.tip').length === 0 && " +
      A.text('#tips .tip-prog') + ".includes(' 1 нь нээгдсэн')", 'эхний өдөр зөвхөн өнөөдрийн зөвлөмж');
    await A.click('#tips-tool > summary');
    await A.click('.tab[data-tab="today"]');
    // «Өнөөдөр» табад өдрийн зөвлөмж ҮРГЭЛЖ ХАРАГДАНА (Хамтдаа-гийн онцлохтой ижил), санал (мэдэгдэл г.м.) түүнийг нуухгүй.
    // ⛔ Бичвэрийг биш, харагдаж байгааг шалга: нуугдсан картын бичвэр ч уншигддаг тул өмнөх шалгалт нуугдсан картыг давуулсан.
    await A.until(`${A.visible('#ctip .lday')} && ${A.text('#ctip .lday')} === ${A.text('#tips .tip-today h3')}`, 'Өнөөдөр табад өдрийн зөвлөмж харагдана');
    // CEO-гийн хос яг ийм байдалд зөвлөмжийг хараагүй: мэдэгдэл асаагаагүй хосод «Мэдэгдэл асаах» санал гарна. Тэр үед ч зөвлөмж харагдана.
    // headless Chrome мэдэгдлийг «denied» гэдэг тул санал гарахгүй: энэ шалгалтад л энгийн утасны төлөвийг («default») дуурайна.
    const { identifier: permStub } = await send('Page.addScriptToEvaluateOnNewDocument',
      { source: "try { Object.defineProperty(Notification, 'permission', { get: () => 'default' }); } catch (e) {}" }, A.S);
    await A.ev("(localStorage.removeItem('tf_hint'), location.reload(), 1)");
    await A.until(A.visible('#acc-hint') + ' && ' + A.visible('#ctip .lday'), 'мэдэгдлийн санал ба зөвлөмж зэрэг харагдана');
    await A.until("['acc-hint', 'about', 'season', 'lltip'].filter(id => !document.getElementById(id).hidden).length === 1", 'нэг удаад нэг санал');
    await send('Page.removeScriptToEvaluateOnNewDocument', { identifier: permStub }, A.S);
    if (await A.ev("!!document.querySelector('#ctip .linkbtn')")) throw new Error('эхний өдөр «Өмнөх зөвлөмжүүд» гарлаа');
    await B.click('.tab[data-tab="today"]');
  });

  await step('Асуулт солиход ноорог, зураг зөвхөн баталсны дараа арилна', async () => {
    const draftUser = await user('Ноорог');
    const account = await api('tf_create', { name: 'Тест Ноорог', test: true });
    if (!account.ok) throw new Error('Туршилтын бүртгэл үүссэнгүй');
    tokens.push(account.token);
    await draftUser.go(APP + '#t=' + account.token);
    await draftUser.until(draftUser.visible('#b-skip'), 'асуулт солих товч');
    const question = await draftUser.ev(draftUser.text('#qtext'));
    await draftUser.type('#in-ans', 'Ноорог');
    await draftUser.ev(`(async () => {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 64;
      const blob = await new Promise(done => canvas.toBlob(done, 'image/png'));
      const transfer = new DataTransfer();
      transfer.items.add(new File([blob], 'draft-test.png', { type: 'image/png' }));
      const input = document.querySelector('#in-photo');
      input.files = transfer.files;
      input.dispatchEvent(new Event('change'));
    })()`);
    await draftUser.until(draftUser.visible('#ans-mprev img'), 'зураг хавсаргасан');
    draftUser.acceptDialog = false;
    await draftUser.click('#b-skip');
    if (!draftUser.dialogs.at(-1)?.includes('хавсралт чинь арилна')) throw new Error('Ноорог арилгахыг сануулсангүй');
    if (draftUser.rpc.includes('tf_skip') || await draftUser.ev("document.querySelector('#in-ans').value") !== 'Ноорог' ||
        !await draftUser.ev(draftUser.visible('#ans-mprev img'))) throw new Error('Болиход ноорог үлдсэнгүй');
    draftUser.acceptDialog = true;
    await draftUser.click('#b-skip');
    await draftUser.until(`${draftUser.text('#qtext')} !== ${JSON.stringify(question)}`, 'шинэ асуулт');
    if (await draftUser.ev("document.querySelector('#in-ans').value") || await draftUser.ev(draftUser.visible('#ans-mprev img'))) {
      throw new Error('Хуучин асуултын ноорог, зураг шинэ асуултад шилжлээ');
    }
  });

  await step('Google: Google руу зөв шилжинэ, буцаж ирээд нэвтэрнэ', async () => {
    await G.go(APP);
    await G.until(G.visible('#b-have'), 'нүүр хуудасны «Нэвтрэх»');
    await G.click('#b-have');
    await G.until(G.visible('#welcome-slot #a-email'), 'нэвтрэх маягт');
    const on = await G.ev(`(() => { const b = document.querySelector('#b-google'); return !!b && !!(b.offsetWidth || b.offsetHeight); })()`);
    if (!on) { log('Google товч харагдахгүй (tf_config.google_client хоосон): алгаслаа'); return; }
    await G.click('#b-google');
    const end = Date.now() + 10000;
    while (!G.google && Date.now() < end) await sleep(100);
    if (!G.google) throw new Error('Google руу шилжсэнгүй');
    const q = new URL(G.google).searchParams;
    if (!/\.apps\.googleusercontent\.com$/.test(q.get('client_id') || '')) throw new Error('client_id буруу: ' + q.get('client_id'));
    if (q.get('redirect_uri') !== APP || q.get('response_type') !== 'id_token' || !q.get('nonce') || !q.get('state'))
      throw new Error('Google руу буруу параметр: ' + G.google);
    // Google-ээс буцаж ирэх нь шинэ ачаалалт (ижил хуудсанд # солих нь дахин ачаалдаггүй).
    await G.go('about:blank');
    await sleep(300);
    await G.go(APP + '#id_token=e2e.id.token&state=' + q.get('state'));
    await G.until(G.visible('#v-name'), 'нэр батлах дэлгэц');
    await G.type('#in-gname', 'Тест Г');
    await G.submit('#f-gname');
    await G.until(G.visible('#invite'), 'хайртаа урих карт');
  });

  await step('English: гадаад утсанд англиар нээгдэж, хэл солих товч ажиллана', async () => {
    const E = await user('en', 'en');
    await E.go(APP);
    await E.until(E.visible('#b-have'), 'welcome');
    await E.until(`/[a-z]/i.test(document.querySelector('#v-welcome h1')?.textContent || '')`, 'English heading');
    const cyr = await E.ev(`(() => { const w = document.querySelector('#v-welcome'); return (w.innerText.match(/[\\u0400-\\u04FF][^\\n]*/g) || []).filter(l => !/Монгол хэл/.test(l) && !/\\?$/.test(l.trim())); })()`);
    if (cyr.length) throw new Error('Англи нүүрэнд кирилл үлдсэн: ' + cyr.slice(0, 3).join(' | '));
    // Асуулт өгөгдлийн сангаас ирдэг: db-deploy (main) дараа англиар ирэх ёстой.
    const info = await api('tf_info', { lang: 'en' }).catch(e => ({ err: String(e) }));
    log('Сервер tf_info(en).q0: ' + (info && (info.q0 || info.err || JSON.stringify(info)).slice(0, 80)) +
      (/[\u0400-\u04FF]/.test(info && info.q0 || '') ? '  (сервер хараахан шинэчлэгдээгүй)' : '  (англи OK)'));
    await E.click('[data-lang-toggle]');
    await sleep(800);
    await E.until(`localStorage.getItem('tf_lang') === 'mn'`, 'хэл монгол болсон');
  });

  console.log(failed ? 'АМЖИЛТГҮЙ' : 'БҮГД АМЖИЛТТАЙ');
} catch (e) {
  failed = true;
  console.log('АМЖИЛТГҮЙ');
} finally {
  for (const t of tokens) { try { await api('tf_delete_account', { token: t }); } catch (e) {} }
  log('туршилтын ' + tokens.length + ' бүртгэл устгагдлаа');
  try { ws.close(); } catch (e) {}
  chrome.kill();
  server.close();
  try { fs.rmSync(prof, { recursive: true, force: true }); } catch (e) {}
  process.exit(failed ? 1 : 0);
}
