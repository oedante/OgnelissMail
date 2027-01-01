'use strict';
// Много телефонов и сбои (01.01.2027): молчащие адреса UnifiedPush не
// задерживают остальных, заполненный диск не портит файл: node --test

const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');

const KEY = 'test-push-key-0123456789';

function tmpDir() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'push-relay-load-'));
  test.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return dir;
}

/** Google и серверы UnifiedPush: /dead — молчит, остальное — принято. */
async function stub() {
  const hits = { fcm: 0, dead: 0 };
  const s = http.createServer((q, r) => {
    q.resume();
    q.on('end', () => {
      if (q.url === '/token') {
        r.setHeader('content-type', 'application/json');
        r.end('{"access_token":"x","expires_in":3600}');
      } else if (q.url.startsWith('/dead')) {
        hits.dead++;
      } else {
        hits.fcm++;
        r.end('{}');
      }
    });
  });
  await new Promise((ok) => s.listen(0, '127.0.0.1', ok));
  test.after(() => { s.closeAllConnections(); s.close(); });
  return { hits, url: `http://127.0.0.1:${s.address().port}` };
}

function account(dir, url) {
  const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
  const file = path.join(dir, 'sa.json');
  fs.writeFileSync(file, JSON.stringify({
    type: 'service_account', client_email: 'a@b', project_id: 'p', token_uri: `${url}/token`,
    private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
  }));
  return file;
}

function start(env) {
  const port = 20000 + Math.floor(Math.random() * 20000);
  const child = spawn(process.execPath, [path.join(__dirname, '..', 'server.js')], {
    env: {
      PATH: process.env.PATH, PORT: String(port), HOST: '127.0.0.1', PUSH_API_KEY: KEY,
      TICK_MS: '1000', UP_ALLOW_LOCAL_FOR_TESTS: '1', ...env,
    },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let out = '';
  child.stdout.on('data', (d) => { out += d; });
  child.stderr.on('data', (d) => { out += d; });
  const exited = new Promise((ok) => { child.on('exit', ok); });
  return {
    out: () => out,
    url: `http://127.0.0.1:${port}/push`,
    stop() { child.kill('SIGTERM'); return exited; },
  };
}

async function until(what, ms) {
  const end = Date.now() + ms;
  while (!what()) {
    if (Date.now() > end) return false;
    await new Promise((ok) => setTimeout(ok, 50));
  }
  return true;
}

const fcmToken = () => crypto.randomBytes(75).toString('hex');

test('молчащие адреса UnifiedPush не задерживают Android', async () => {
  const dir = tmpDir();
  const google = await stub();
  const ecdh = crypto.createECDH('prime256v1');
  ecdh.generateKeys();
  const keys = { k: ecdh.getPublicKey().toString('base64url'), a: crypto.randomBytes(16).toString('base64url') };
  const tokens = {};
  const r = Date.now();
  // Молчащие — первыми в списке, их больше, чем одновременных отправок.
  for (let i = 0; i < 100; i++) tokens[`${google.url}/dead${i}`] = { e: 'up', i: 15, m: 'normal', ...keys, l: 0, r };
  for (let i = 0; i < 300; i++) tokens[fcmToken()] = { e: 'fcm', i: 15, m: 'high', l: 0, r };
  const file = path.join(dir, 'tokens.json');
  fs.writeFileSync(file, JSON.stringify({ v: 1, tokens }));
  const s = start({ DATA_FILE: file, FCM_SERVICE_ACCOUNT_FILE: account(dir, google.url), FCM_URL: google.url });
  try {
    assert.ok(await until(() => google.hits.fcm === 300, 8000), `дошло ${google.hits.fcm} из 300: ${s.out()}`);
    assert.ok(google.hits.dead > 0 && google.hits.dead <= 20, `молчащим — ${google.hits.dead}`);
  } finally {
    await s.stop();
  }
  // Никто не потерян, и время сигнала записано.
  const saved = JSON.parse(fs.readFileSync(file, 'utf8')).tokens;
  assert.strictEqual(Object.keys(saved).length, 400);
  assert.ok(Object.values(saved).filter((x) => x.e === 'fcm').every((x) => x.l >= r));
});

test('диск заполнен: прежний файл цел, служба работает', { skip: !fs.existsSync('/dev/full') && 'нет /dev/full' }, async () => {
  const dir = tmpDir();
  const file = path.join(dir, 'tokens.json');
  const before = JSON.stringify({ v: 1, tokens: { ['ab'.repeat(32)]: { e: 'production', i: 60, m: 'silent', l: Date.now(), r: Date.now() } } });
  fs.writeFileSync(file, before);
  // Запись во временные файлы — «нет места».
  fs.symlinkSync('/dev/full', `${file}.tmp`);
  fs.symlinkSync('/dev/full', `${file}.stop.tmp`);
  const s = start({ DATA_FILE: file });
  const ok = () => fetch(`${s.url}/healthz`).then((x) => x.json()).catch(() => null);
  try {
    let h = null;
    await until(() => { ok().then((x) => { h = x; }); return h; }, 5000);
    const reg = await fetch(`${s.url}/register`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-api-key': KEY },
      body: JSON.stringify({ platform: 'android', token: fcmToken(), interval: 15 }),
    });
    assert.strictEqual(reg.status, 204);
    assert.ok(await until(() => /не удалось сохранить токены: ENOSPC/.test(s.out()), 9000), s.out());
    assert.strictEqual((await ok()).tokens.total, 2);
  } finally {
    await s.stop();
  }
  assert.strictEqual(fs.readFileSync(file, 'utf8'), before);
});
