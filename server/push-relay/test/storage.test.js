'use strict';
// Файл токенов: испорченный не затирается, есть предыдущая копия: node --test

const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');

const KEY = 'test-push-key-0123456789';
const TOKEN = 'ab'.repeat(32);

function tmpDir() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'push-relay-store-'));
  test.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  return dir;
}

function stored(...names) {
  const rec = { e: 'production', i: 60, m: 'silent', l: Date.now(), r: Date.now() };
  return JSON.stringify({ v: 1, tokens: Object.fromEntries(names.map((n) => [n, rec])) });
}

const savedTokens = (file) => Object.keys(JSON.parse(fs.readFileSync(file, 'utf8')).tokens);

function start(file) {
  const port = 20000 + Math.floor(Math.random() * 20000);
  const child = spawn(process.execPath, [path.join(__dirname, '..', 'server.js')], {
    env: { PATH: process.env.PATH, PORT: String(port), HOST: '127.0.0.1', DATA_FILE: file, PUSH_API_KEY: KEY },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let out = '';
  child.stdout.on('data', (d) => { out += d; });
  child.stderr.on('data', (d) => { out += d; });
  const exited = new Promise((resolve) => { child.on('exit', resolve); });
  const url = `http://127.0.0.1:${port}/push`;
  return {
    out: () => out,
    exited,
    async total() {
      for (let i = 0; i < 50; i++) {
        try {
          return (await (await fetch(`${url}/healthz`)).json()).tokens.total;
        } catch (_) { await new Promise((r) => setTimeout(r, 100)); }
      }
      throw new Error(`служба не ответила: ${out}`);
    },
    async register(token) {
      const r = await fetch(`${url}/register`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', 'x-api-key': KEY },
        body: JSON.stringify({ token, env: 'production', interval: 60, mode: 'silent' }),
      });
      assert.strictEqual(r.status, 204);
    },
    // Остановка сохраняет токены в файл.
    stop() {
      child.kill('SIGTERM');
      return exited;
    },
  };
}

test('первый запуск без файла — пусто, без лишних файлов и сообщений', async () => {
  const dir = tmpDir();
  const file = path.join(dir, 'data', 'tokens.json');
  const s = start(file);
  try {
    assert.strictEqual(await s.total(), 0);
    await s.register(TOKEN);
  } finally {
    await s.stop();
  }
  assert.deepStrictEqual(savedTokens(file), [TOKEN]);
  assert.deepStrictEqual(fs.readdirSync(path.dirname(file)), ['tokens.json']);
  assert.doesNotMatch(s.out(), /не удалось/);
});

test('испорченный файл отложен, токены — из предыдущей копии', async () => {
  const dir = tmpDir();
  const file = path.join(dir, 'tokens.json');
  const broken = stored(TOKEN, 'cd'.repeat(32)).slice(0, -20);
  fs.writeFileSync(file, broken);
  fs.writeFileSync(`${file}.bak`, stored(TOKEN));
  const s = start(file);
  try {
    assert.strictEqual(await s.total(), 1);
  } finally {
    await s.stop();
  }
  const bad = fs.readdirSync(dir).filter((n) => n.startsWith('tokens.json.bad-'));
  assert.strictEqual(bad.length, 1);
  assert.strictEqual(fs.readFileSync(path.join(dir, bad[0]), 'utf8'), broken);
  assert.deepStrictEqual(savedTokens(file), [TOKEN]);
  assert.match(s.out(), /из предыдущей копии/);
  assert.doesNotMatch(s.out(), /abab/, 'токены — не в журнал');
});

test('испорчен, а копии нет: файл сохранён рядом и не затёрт', async () => {
  for (const broken of ['', '{"v":1', '[]', '{"v":1,"tokens":["x"]}']) {
    const dir = tmpDir();
    const file = path.join(dir, 'tokens.json');
    fs.writeFileSync(file, broken);
    const s = start(file);
    try {
      assert.strictEqual(await s.total(), 0);
    } finally {
      await s.stop();
    }
    const bad = fs.readdirSync(dir).filter((n) => n.startsWith('tokens.json.bad-'));
    assert.strictEqual(bad.length, 1, broken);
    assert.strictEqual(fs.readFileSync(path.join(dir, bad[0]), 'utf8'), broken);
  }
});

test('сохранение держит предыдущую копию; пропал основной файл — из неё', async () => {
  const dir = tmpDir();
  const file = path.join(dir, 'tokens.json');
  fs.writeFileSync(file, stored(TOKEN));
  const s = start(file);
  try {
    assert.strictEqual(await s.total(), 1);
    await s.register('cd'.repeat(32));
  } finally {
    await s.stop();
  }
  assert.strictEqual(savedTokens(file).length, 2);
  assert.deepStrictEqual(savedTokens(`${file}.bak`), [TOKEN]);

  fs.rmSync(file);
  const again = start(file);
  try {
    assert.strictEqual(await again.total(), 1);
  } finally {
    await again.stop();
  }
});

// У root прав хватает всегда — проверка для обычного пользователя (как в CI).
test('нет прав и отложить нельзя — служба не запускается, файл цел', { skip: process.getuid() === 0 }, async () => {
  const dir = tmpDir();
  const file = path.join(dir, 'tokens.json');
  fs.writeFileSync(file, stored(TOKEN));
  fs.chmodSync(file, 0o000);
  fs.chmodSync(dir, 0o500);
  const s = start(file);
  try {
    assert.strictEqual(await s.exited, 1);
    assert.match(s.out(), /запуск остановлен/);
  } finally {
    fs.chmodSync(dir, 0o700);
    fs.chmodSync(file, 0o600);
  }
  assert.deepStrictEqual(savedTokens(file), [TOKEN]);
});
