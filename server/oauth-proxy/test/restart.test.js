'use strict';
// Сервер входа перезапустился или их несколько (01.01.2027); провайдер
// недоступен — это не отказ во входе: node --test
// Нужен express: npm ci (без него проверки пропускаются).

const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const http = require('http');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');

let hasExpress = true;
try { require.resolve('express', { paths: [path.join(__dirname, '..')] }); } catch (_) { hasExpress = false; }
const opts = { skip: !hasExpress && 'нет express (npm ci)' };

const KEY = 'test-api-key-0123456789';
const APP = 'com.ogneliss.mail://oauth';

/** Провайдер: [answer] — чем отвечать на запрос токена. */
const provider = { answer: null, asked: [] };
let stub;

test.before(async () => {
  stub = http.createServer((q, r) => {
    let body = '';
    q.on('data', (d) => { body += d; });
    q.on('end', () => {
      if (q.url.includes('userinfo')) {
        r.setHeader('content-type', 'application/json');
        return r.end('{"email":"ivan@mail.example","name":"Иван"}');
      }
      const params = Object.fromEntries(new URLSearchParams(body));
      provider.asked.push(params);
      const a = provider.answer(params);
      if (!a) return undefined; // молчит
      if (a === 'drop') return q.socket.destroy();
      r.statusCode = a.status || 200;
      if (a.headers) for (const [k, v] of Object.entries(a.headers)) r.setHeader(k, v);
      return r.end(typeof a.body === 'string' ? a.body : JSON.stringify(a.body));
    });
  });
  await new Promise((ok) => stub.listen(0, '127.0.0.1', ok));
});

test.after(() => { stub.closeAllConnections(); stub.close(); });

/** Копия сервера: у всех одни и те же ключи. */
async function copy() {
  const proc = spawn(process.execPath, ['--require', path.join(__dirname, 'provider-stub.js'), path.join(__dirname, '..', 'server.js')], {
    env: {
      PATH: process.env.PATH,
      PORT: '0',
      HOST: '127.0.0.1',
      BASE_URL: 'https://oauth.example.test',
      STATE_SECRET: 'state-secret-0123456789',
      ENC_SECRET: 'enc-secret-0123456789',
      PROXY_API_KEY: KEY,
      GOOGLE_CLIENT_ID: 'gid',
      GOOGLE_CLIENT_SECRET: 'gsecret',
      MAILRU_CLIENT_ID: 'mid',
      MAILRU_CLIENT_SECRET: 'msecret',
      BIMI: '0',
      DATA_DIR: path.join(os.tmpdir(), `oauth-restart-${process.pid}`),
      PROVIDER_STUB: `http://127.0.0.1:${stub.address().port}`,
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  const exited = new Promise((ok) => { proc.on('exit', ok); });
  test.after(() => proc.kill('SIGKILL'));
  const base = await new Promise((resolve, reject) => {
    let out = '';
    const t = setTimeout(() => reject(new Error(`сервер не запустился: ${out}`)), 10000);
    proc.stdout.on('data', (d) => {
      out += d;
      const m = /listening on 127\.0\.0\.1:(\d+)/.exec(out);
      if (m) { clearTimeout(t); resolve(`http://127.0.0.1:${m[1]}`); }
    });
    proc.stderr.on('data', (d) => { out += d; });
  });
  const post = (p, body) => fetch(base + p, {
    method: 'POST',
    headers: { 'x-api-key': KEY, 'Content-Type': 'application/json', connection: 'close' },
    body: JSON.stringify(body),
  });
  return {
    exited,
    term: () => proc.kill('SIGTERM'),
    async login(name) {
      const verifier = crypto.randomBytes(32).toString('base64url');
      const cc = crypto.createHash('sha256').update(verifier).digest('base64url');
      const r = await fetch(`${base}/oauth/${name}/login?redirect=${encodeURIComponent(APP)}&cc=${cc}`, { redirect: 'manual' });
      assert.strictEqual(r.status, 302);
      const set = r.headers.get('set-cookie');
      return {
        verifier,
        set,
        cookie: set ? set.split(';')[0] : '',
        state: new URL(r.headers.get('location')).searchParams.get('state'),
      };
    },
    callback: (l, cookie = l.cookie) => fetch(`${base}/callback?state=${encodeURIComponent(l.state)}&code=c1`,
      { redirect: 'manual', headers: cookie ? { cookie: `other=1; ${cookie}` } : {} }),
    exchange: (oc, cv) => post('/exchange', { oc, cv }),
    token: (rt) => post('/token', { rt, provider: 'google' }),
  };
}

const granted = (p) => ({ body: { access_token: `at-${p.grant_type}`, refresh_token: `rt-${p.code || 'next'}`, expires_in: 3600 } });
const codeOf = (r) => new URL(r.headers.get('location')).searchParams.get('oc');

for (const name of ['google', 'mailru']) {
  test(`${name}: вход начат до перезапуска — заканчивается после`, opts, async () => {
    provider.answer = granted;
    const before = await copy();
    const login = await before.login(name);
    before.term();
    await before.exited;
    const after = await copy();
    const back = await after.callback(login);
    assert.strictEqual(back.status, 302, await back.text());
    const r = await after.exchange(codeOf(back), login.verifier);
    assert.strictEqual(r.status, 200);
    const t = await r.json();
    assert.strictEqual(t.access_token, 'at-authorization_code');
    assert.strictEqual(t.provider, name);
  });
}

test('Mail.ru: без своей cookie чужой вход после перезапуска не принимается', opts, async () => {
  provider.answer = granted;
  const first = await copy();
  const mine = await first.login('mailru');
  const other = await first.login('mailru');
  assert.match(mine.set, /HttpOnly/i);
  assert.match(mine.set, /Secure/i);
  assert.match(mine.set, /SameSite=Lax/i);
  assert.strictEqual(Buffer.from(mine.state, 'base64url').length, 32);
  const second = await copy();
  assert.strictEqual((await second.callback(mine, '')).status, 400);
  assert.strictEqual((await second.callback(mine, other.cookie)).status, 400);
  assert.strictEqual((await second.callback(mine, `${mine.cookie.slice(0, -3)}abc`)).status, 400);
  assert.strictEqual((await second.callback(mine)).status, 302);
});

test('остановка ждёт обмена кода, который уже у приложения', opts, async () => {
  provider.answer = granted;
  const s = await copy();
  const login = await s.login('google');
  const oc = codeOf(await s.callback(login));
  const t0 = Date.now();
  s.term();
  await new Promise((ok) => setTimeout(ok, 500));
  const r = await s.exchange(oc, login.verifier);
  assert.strictEqual(r.status, 200);
  await s.exited;
  assert.ok(Date.now() - t0 < 5000, 'обменяли — ждать больше нечего');
});

test('остановка без незавершённых входов — сразу', opts, async () => {
  const s = await copy();
  const t0 = Date.now();
  s.term();
  await s.exited;
  assert.ok(Date.now() - t0 < 1500);
});

test('две копии: обновление токена — на любой; обмен кода — только на своей', opts, async () => {
  provider.answer = granted;
  const [a, b] = await Promise.all([copy(), copy()]);
  const login = await a.login('google');
  const oc = codeOf(await a.callback(login));
  assert.strictEqual((await b.exchange(oc, login.verifier)).status, 400);
  const first = await (await a.exchange(oc, login.verifier)).json();
  // Провайдер сменил refresh-токен: новый записала одна копия, читает другая.
  const next = await (await b.token(first.rt)).json();
  assert.strictEqual(next.access_token, 'at-refresh_token');
  provider.asked.length = 0;
  assert.strictEqual((await a.token(next.rt)).status, 200);
  assert.strictEqual(provider.asked[0].refresh_token, 'rt-next');
});

test('провайдер недоступен — 503, вход отозван — 400', opts, async () => {
  provider.answer = granted;
  const s = await copy();
  const login = await s.login('google');
  const { rt } = await (await s.exchange(codeOf(await s.callback(login)), login.verifier)).json();
  for (const [what, answer, status] of [
    ['молчит', null, 503],
    ['обрыв', 'drop', 503],
    ['502 страницей', { status: 502, body: '<html>Bad gateway</html>' }, 503],
    ['429', { status: 429, body: { error: 'rate_limited' } }, 503],
    ['temporarily_unavailable', { status: 400, body: { error: 'temporarily_unavailable' } }, 503],
    ['отозван', { status: 400, body: { error: 'invalid_grant' } }, 400],
    ['отозван, но 500', { status: 500, body: { error: 'invalid_grant' } }, 400],
  ]) {
    provider.answer = () => answer;
    const r = await s.token(rt);
    assert.strictEqual(r.status, status, what);
    if (status === 503) assert.ok(Number(r.headers.get('retry-after')) > 0, what);
    else assert.match((await r.json()).error, /invalid_grant/, what);
  }
});
