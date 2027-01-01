'use strict';
// ============================================================================
// Ogneliss Push Relay — «будильник» для iPhone (Ogneliss Mail 1.7.2) и
// Android (1.9.x)
//
// Раз в выбранный интервал (15, 30 или 60 минут) отправляет пустой сигнал
// «проверь почту»: на iPhone — через Apple Push Notification service (APNs),
// на Android — через Firebase Cloud Messaging (FCM, API HTTP v1). Получив
// его, приложение само, с телефона, проверяет почтовые ящики. Зачем — в
// docs/plan/IOS_BACKGROUND_DELIVERY.md и docs/guides/ANDROID_PUSH_SETUP.md,
// установка — README.md рядом.
//
// Что хранится (файл DATA_FILE): токен уведомлений APNs или FCM (случайный,
// свой у каждой установки приложения), окружение (production / sandbox /
// fcm), интервал, вид сигнала, время последнего сигнала и регистрации.
// Ни адресов, ни учётных данных, ни писем; к почтовым серверам служба не
// обращается. Журнал запросов с IP-адресами не ведётся (в nginx для /push —
// access_log off), в журнал службы пишутся только счётчики.
//
// Эндпоинты (под BASE_PATH, по умолчанию /push):
//   GET  /healthz      — {ok, ready, fcm}; изнутри контейнера — ещё число
//                        токенов, готовность ключей и счётчики (без токенов)
//   POST /register     — {token, env, interval, mode[, platform]} → 204
//   POST /unregister   — {token[, platform]} → 204
//   POST /probe        — только изнутри контейнера: принимают ли Apple и
//                        Google ключи
//
// platform 'android' — токен FCM (регистр букв сохраняется, окружение fcm);
// platform 'unifiedpush' (1.10.x) — адрес Web Push от распространителя
// UnifiedPush на телефоне без сервисов Google, с ключами {p256dh, auth}
// (окружение up, webpush.js); без него — токен APNs, как в 1.7.2.
//   GET  /vapid        — открытый ключ VAPID для регистрации UnifiedPush
//                        (404 — ключ не задан, тогда регистрация без VAPID)
//
// Виды сигнала iPhone:
//   silent — content-available, приоритет 5 (этап 1, без права Apple на
//            фильтрацию уведомлений): iOS пропускает 2–3 в час, поэтому не
//            чаще раза в MIN_SILENT_MINUTES (по умолчанию 20) минут;
//   alert  — видимый push с mutable-content для расширения уведомлений
//            (этап 2, после одобрения права фильтрации).
// Виды сигнала Android (сообщение только с данными {w: '1'}, без
// уведомления):
//   normal — обычный приоритет FCM (по умолчанию): в глубоком сне (Doze)
//            Android доставит сигнал в ближайшее окно обслуживания;
//   high   — высокий приоритет: будит сразу. Google понижает приоритет
//            приложениям, чьи срочные сообщения не ведут к видимому
//            уведомлению, а сигнал «проверь почту» чаще всего пустой, —
//            поэтому high только по выбору сборки (PUSH_WAKE_ANDROID_PRIORITY).
//
// Node.js >= 18. Зависимостей нет: http, http2, crypto и fetch из Node.
// ============================================================================

const http = require('http');
const webpush = require('./webpush');
const http2 = require('http2');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

// ── Настройки из окружения ──
const PORT = parseInt(process.env.PORT || '8788', 10);
const HOST = process.env.HOST || '127.0.0.1';
const BASE_PATH = (process.env.BASE_PATH || '/push').replace(/\/+$/, '');
const DATA_FILE = process.env.DATA_FILE || path.join(__dirname, 'data', 'tokens.json');
const API_KEY = process.env.PUSH_API_KEY || '';
// Без ключа приложения служба не запускается (безопасность, этап 2,
// 24.11.2026): раньше пустой PUSH_API_KEY молча открывал /register и
// /unregister всем. Служба только во внутренней сети, без доступа извне, —
// явная переменная PUSH_ALLOW_NO_KEY=1.
const ALLOW_NO_KEY = /^(1|true|yes|on)$/i.test(String(process.env.PUSH_ALLOW_NO_KEY || '').trim());
if (!ALLOW_NO_KEY && API_KEY.length < 16) {
  console.error('push-relay: PUSH_API_KEY не задан или короче 16 символов — запуск остановлен '
    + '(служба только во внутренней сети — PUSH_ALLOW_NO_KEY=1)');
  process.exit(1);
}
if (!API_KEY) console.warn('push-relay: PUSH_API_KEY не задан, PUSH_ALLOW_NO_KEY=1 — регистрация без ключа (только внутренняя сеть)');
const TEAM_ID = process.env.APNS_TEAM_ID || '';
const TOPIC = process.env.APNS_TOPIC || 'com.ogneliss.mail';
const KEYS = {
  production: {
    id: process.env.APNS_KEY_ID || '',
    file: process.env.APNS_KEY_FILE || '',
  },
  // Ключ Sandbox — для сборок из Xcode. Не задан — тот же, что Production
  // (подходит ключ «для обоих окружений»).
  sandbox: {
    id: process.env.APNS_SANDBOX_KEY_ID || process.env.APNS_KEY_ID || '',
    file: process.env.APNS_SANDBOX_KEY_FILE || process.env.APNS_KEY_FILE || '',
  },
};
const APNS_HOSTS = {
  production: process.env.APNS_URL_PRODUCTION || 'https://api.push.apple.com',
  sandbox: process.env.APNS_URL_SANDBOX || 'https://api.sandbox.push.apple.com',
};
const MIN_SILENT_MINUTES = Math.max(20, parseInt(process.env.MIN_SILENT_MINUTES || '20', 10));
const EXPIRE_DAYS = Math.max(7, parseInt(process.env.EXPIRE_DAYS || '30', 10));
const MAX_TOKENS = Math.max(100, parseInt(process.env.MAX_TOKENS || '200000', 10));
const TICK_MS = Math.max(1000, parseInt(process.env.TICK_MS || '30000', 10));
// Одновременных отправок — у каждой службы сигналов свои: молчащие адреса
// UnifiedPush не задерживают Android и iPhone (замер 01.01.2027: 200 таких
// адресов впереди списка — за 50 секунд ни одного сигнала остальным). 50 — чтобы 200 тысяч телефонов успевали за 15 минут.
const PARALLEL = { fcm: 50, apns: 50, up: 20 };
// Узел UnifiedPush не ответил столько раз подряд — до следующего шага его
// остальные адреса не трогаем.
const UP_HOST_FAILS = 5;
const INTERVALS = [15, 30, 60];

// FCM (Android, 1.9.x): ключ сервисного аккаунта Firebase (JSON из консоли
// Firebase). Проект — из ключа; FCM_PROJECT_ID — если ключ от другого
// проекта с правом отправки. FCM_URL — только для автотестов.
const FCM_SA_FILE = process.env.FCM_SERVICE_ACCOUNT_FILE || '';
const FCM_PROJECT = process.env.FCM_PROJECT_ID || '';
const FCM_URL = (process.env.FCM_URL || 'https://fcm.googleapis.com').replace(/\/+$/, '');
const FCM_SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';
// Приоритет сигналов FCM для всех (2.7.10): «normal» или «high»; пусто —
// как выбрало приложение при регистрации. Решение владельца 01.12.2026:
// сигналы — высокого приоритета (будят и в глубоком сне); если Google
// начнёт их понижать или телефоны — разряжаться, вернуть обычный можно
// здесь, без новой сборки приложения.
const FCM_PRIORITY = /^(normal|high)$/i.test(String(process.env.FCM_PRIORITY || '').trim())
  ? String(process.env.FCM_PRIORITY).trim().toLowerCase()
  : '';
// Токен FCM: буквы, цифры, «:», «_», «-» (обычно около 160 символов).
const FCM_TOKEN_RE = /^[A-Za-z0-9_:-]{32,512}$/;

// UnifiedPush (1.10.x): ключ VAPID (PEM, EC P-256) — подпись сигналов для
// распространителей, которые её требуют. Не задан — сигналы без подписи
// (ntfy и NextPush принимают и так).
const VAPID_FILE = process.env.VAPID_PRIVATE_KEY_FILE || '';
const VAPID_SUBJECT = process.env.VAPID_SUBJECT || 'https://www.ogneliss.ru';
let vapid = null;
try {
  if (VAPID_FILE) vapid = webpush.loadVapid(fs.readFileSync(VAPID_FILE, 'utf8'));
} catch (e) {
  process.stdout.write(`${new Date().toISOString()} push-relay: ключ VAPID не прочитан — ${e.message}\n`);
}
// Ключи получателя: p256dh — 65 байт, auth — 16 байт (base64url).
const UP_KEY_RE = /^[A-Za-z0-9_-]{86,88}$/;
const UP_AUTH_RE = /^[A-Za-z0-9_-]{22,24}$/;

function log(msg) {
  // Только служебные сообщения и счётчики — без токенов и IP.
  process.stdout.write(`${new Date().toISOString()} push-relay: ${msg}\n`);
}

// ── Хранилище токенов ──
// token → { e: env, i: interval, m: mode, l: last sent ms, r: registered ms }
// Окружение fcm — токен Android, production / sandbox — токен iPhone.
let tokens = new Map();

// Предыдущая исправная копия: из неё — если основной файл не читается.
const BACKUP_FILE = `${DATA_FILE}.bak`;

// Токены из файла; null — файла нет. Не читается или не тот вид — ошибка.
function readTokens(file) {
  let text;
  try {
    text = fs.readFileSync(file, 'utf8');
  } catch (e) {
    if (e.code === 'ENOENT') return null;
    throw e;
  }
  const isMap = (x) => Boolean(x) && typeof x === 'object' && !Array.isArray(x);
  let raw;
  // Без текста ошибки JSON: в нём бывает кусок файла, то есть токен.
  try { raw = JSON.parse(text); } catch (_) { throw new Error('не JSON'); }
  if (!isMap(raw) || !isMap(raw.tokens) || !Object.values(raw.tokens).every(isMap)) throw new Error('нет списка токенов');
  const map = new Map();
  for (const t of Object.keys(raw.tokens)) map.set(t, raw.tokens[t]);
  return map;
}

// Нечитаемый файл — в сторону, с меткой времени: следующее сохранение не
// должно затереть единственную копию. Не вышло — служба не запускается.
function setAside(file) {
  const aside = `${file}.bad-${new Date().toISOString().replace(/[:.]/g, '-')}`;
  try {
    fs.renameSync(file, aside);
    log(`нечитаемый файл сохранён: ${aside}`);
  } catch (e) {
    log(`${file} не читается, и отложить его не удалось (${e.code || e.message}) — запуск остановлен, чтобы не потерять токены`);
    process.exit(1);
  }
}

function load() {
  for (const file of [DATA_FILE, BACKUP_FILE]) {
    try {
      const got = readTokens(file);
      if (!got) continue; // нет файла: первый запуск — норма
      tokens = got;
      log(`загружено токенов: ${tokens.size}${file === BACKUP_FILE ? ' — из предыдущей копии' : ''}`);
      return;
    } catch (e) {
      log(`не удалось прочитать ${file}: ${e.code || e.message}`);
      setAside(file);
    }
  }
  tokens = new Map();
}

// Запись на диск. Новый телефон, другой выбор, удаление — через несколько
// секунд; время последнего сигнала и отметка «приложение живо» — через десять
// минут: потеряются при сбое — телефон получит лишний сигнал, и только. Раньше
// файл целиком (20 МБ на 100 тысяч телефонов) писался после каждого шага.
const SAVE_LAZY_MS = 10 * 60 * 1000;
// Служба останавливается: новых отправок и фоновых записей нет.
let stopping = false;
let saveTimer = null;
let saveAt = 0;
let saving = null;

function saveIn(ms) {
  const at = Date.now() + ms;
  if (saveTimer && saveAt <= at) return;
  if (saveTimer) clearTimeout(saveTimer);
  saveAt = at;
  saveTimer = setTimeout(() => {
    saveTimer = null;
    save();
  }, ms);
}

// Чем больше файл, тем реже: 5 секунд до 10 тысяч телефонов, 50 — на 100 тысячах.
function saveSoon() { saveIn(Math.max(5000, tokens.size / 2)); }
function saveLater() { saveIn(SAVE_LAZY_MS); }

// Файл кусками по тысяче телефонов: целиком в памяти он занимал бы сотни
// мегабайт, а запись останавливала бы службу.
function* fileChunks() {
  let part = '{"v":1,"tokens":{';
  let n = 0;
  for (const [t, rec] of tokens) {
    part += `${n ? ',' : ''}${JSON.stringify(t)}:${JSON.stringify(rec)}`;
    if (++n % 1000 === 0) {
      yield part;
      part = '';
    }
  }
  yield `${part}}}`;
}

// Готовый временный файл — на место основного. Прежний — предыдущей копией:
// его написала или прочитала при запуске эта же служба, значит он исправен.
function swapIn(tmp) {
  if (fs.existsSync(DATA_FILE)) fs.renameSync(DATA_FILE, BACKUP_FILE);
  fs.renameSync(tmp, DATA_FILE);
}

function save() {
  if (saving) {
    saving.then(() => saveSoon());
    return;
  }
  saving = (async () => {
    const tmp = `${DATA_FILE}.tmp`;
    let f = null;
    try {
      fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true });
      f = await fs.promises.open(tmp, 'w', 0o600);
      for (const part of fileChunks()) await f.writeFile(part);
      await f.sync();
      await f.close();
      f = null;
      if (!stopping) swapIn(tmp);
    } catch (e) {
      log(`не удалось сохранить токены: ${e.code || e.message}`);
      if (f) await f.close().catch(() => {});
      // Диск освободится — данные ещё в памяти.
      if (!stopping) saveLater();
    } finally {
      saving = null;
    }
  })();
}

// При остановке — сразу и до конца.
function saveNow() {
  const tmp = `${DATA_FILE}.stop.tmp`;
  let fd = null;
  try {
    fs.mkdirSync(path.dirname(DATA_FILE), { recursive: true });
    fd = fs.openSync(tmp, 'w', 0o600);
    for (const part of fileChunks()) fs.writeFileSync(fd, part);
    fs.fsyncSync(fd);
    fs.closeSync(fd);
    fd = null;
    swapIn(tmp);
  } catch (e) {
    log(`не удалось сохранить токены: ${e.code || e.message}`);
    if (fd !== null) try { fs.closeSync(fd); } catch (_) { /* уже закрыт */ }
  }
}

// ── JWT для APNs (ES256, обновление раз в 40 минут) ──
const jwtCache = {};

function b64url(buf) {
  return Buffer.from(buf).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
}

function keyReady(env) {
  const k = KEYS[env];
  return Boolean(TEAM_ID && k.id && k.file && fs.existsSync(k.file));
}

function jwt(env) {
  const now = Math.floor(Date.now() / 1000);
  const c = jwtCache[env];
  if (c && now - c.iat < 40 * 60) return c.token;
  const k = KEYS[env];
  const pem = fs.readFileSync(k.file, 'utf8');
  const head = b64url(JSON.stringify({ alg: 'ES256', kid: k.id }));
  const claims = b64url(JSON.stringify({ iss: TEAM_ID, iat: now }));
  const data = `${head}.${claims}`;
  const sig = crypto.sign('sha256', Buffer.from(data), { key: pem, dsaEncoding: 'ieee-p1363' });
  const token = `${data}.${b64url(sig)}`;
  jwtCache[env] = { token, iat: now };
  return token;
}

// ── Соединения HTTP/2 с APNs (по одному на окружение) ──
const sessions = {};

function session(env) {
  const old = sessions[env];
  if (old && !old.closed && !old.destroyed) return old;
  const s = http2.connect(APNS_HOSTS[env]);
  s.on('error', (e) => log(`APNs ${env}: ${e.message}`));
  s.on('goaway', () => {
    try { s.close(); } catch (_) { /* уже закрыто */ }
  });
  s.on('close', () => {
    if (sessions[env] === s) delete sessions[env];
  });
  // Без сигналов 10 минут — закрыть, при следующем откроется заново.
  s.setTimeout(10 * 60 * 1000, () => s.close());
  sessions[env] = s;
  return s;
}

function effectiveMinutes(rec) {
  return rec.m === 'silent' ? Math.max(rec.i, MIN_SILENT_MINUTES) : rec.i;
}

function payload(rec) {
  if (rec.m === 'alert') {
    // Этап 2: видимый push для расширения уведомлений. Если расширение не
    // успело ответить, iOS покажет этот текст тихо (passive).
    return {
      aps: {
        alert: { 'title-loc-key': 'PUSH_WAKE_TITLE', 'loc-key': 'PUSH_WAKE_BODY' },
        'mutable-content': 1,
        'interruption-level': 'passive',
      },
      w: 1,
    };
  }
  return { aps: { 'content-available': 1 }, w: 1 };
}

function send(token, rec) {
  return new Promise((resolve) => {
    let s;
    try {
      s = session(rec.e);
    } catch (e) {
      resolve({ status: 0, reason: e.message });
      return;
    }
    const silent = rec.m !== 'alert';
    const ttl = Math.min(effectiveMinutes(rec) * 60, 15 * 60);
    let req;
    try {
      req = s.request({
        ':method': 'POST',
        ':path': `/3/device/${token}`,
        authorization: `bearer ${jwt(rec.e)}`,
        'apns-topic': TOPIC,
        'apns-push-type': silent ? 'background' : 'alert',
        'apns-priority': silent ? '5' : '10',
        // Не дошёл за интервал — не нужен: следующий придёт сам.
        'apns-expiration': String(Math.floor(Date.now() / 1000) + ttl),
        'apns-collapse-id': 'ogneliss-wake',
        'content-type': 'application/json',
      });
    } catch (e) {
      resolve({ status: 0, reason: e.message });
      return;
    }
    let status = 0;
    let body = '';
    req.setTimeout(15000, () => {
      try { req.close(http2.constants.NGHTTP2_CANCEL); } catch (_) { /* уже закрыт */ }
    });
    req.on('response', (h) => { status = h[':status'] || 0; });
    req.setEncoding('utf8');
    req.on('data', (c) => { if (body.length < 2048) body += c; });
    req.on('end', () => {
      let reason = '';
      try { reason = JSON.parse(body).reason || ''; } catch (_) { /* пустое тело */ }
      resolve({ status, reason });
    });
    req.on('error', (e) => resolve({ status: 0, reason: e.message }));
    req.end(JSON.stringify(payload(rec)));
  });
}

// ── FCM HTTP v1 (Android, 1.9.x) ──
// Токен доступа OAuth2 — по JWT, подписанному ключом сервисного аккаунта
// (RS256, crypto из Node, без библиотек Google). Живёт час; обновляем за 5
// минут до конца.
let saCache = null; // { mtime, sa } — файл ключа заменили — перечитать
let fcmAuth = null; // { token, exp }
let fcmAuthPending = null;

function fcmAccount() {
  if (!FCM_SA_FILE) return null;
  try {
    const st = fs.statSync(FCM_SA_FILE);
    if (saCache && saCache.mtime === st.mtimeMs) return saCache.sa;
    const j = JSON.parse(fs.readFileSync(FCM_SA_FILE, 'utf8'));
    const ok = j && j.type === 'service_account' && j.client_email && j.private_key && (FCM_PROJECT || j.project_id);
    const sa = ok
      ? {
          email: j.client_email,
          key: j.private_key,
          project: FCM_PROJECT || j.project_id,
          tokenUri: j.token_uri || 'https://oauth2.googleapis.com/token',
        }
      : null;
    saCache = { mtime: st.mtimeMs, sa };
    fcmAuth = null;
    return sa;
  } catch (_) {
    return null;
  }
}

function fcmReady() {
  return Boolean(fcmAccount());
}

async function fcmAccessToken(sa) {
  const now = Math.floor(Date.now() / 1000);
  if (fcmAuth && fcmAuth.exp - 300 > now) return fcmAuth.token;
  // Шаг отправляет до PARALLEL сигналов разом — токен запрашиваем один раз.
  if (fcmAuthPending) return fcmAuthPending;
  fcmAuthPending = (async () => {
    const head = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
    const claims = b64url(JSON.stringify({ iss: sa.email, scope: FCM_SCOPE, aud: sa.tokenUri, iat: now, exp: now + 3600 }));
    const data = `${head}.${claims}`;
    const sig = crypto.sign('sha256', Buffer.from(data), sa.key);
    const r = await fetch(sa.tokenUri, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        assertion: `${data}.${b64url(sig)}`,
      }).toString(),
      signal: AbortSignal.timeout(15000),
    });
    let j = {};
    try { j = await r.json(); } catch (_) { /* не JSON */ }
    if (!r.ok || !j.access_token) throw new Error(`OAuth ${r.status} ${j.error || ''}`.trim());
    fcmAuth = { token: j.access_token, exp: now + (parseInt(j.expires_in, 10) || 3600) };
    return fcmAuth.token;
  })();
  try {
    return await fcmAuthPending;
  } finally {
    fcmAuthPending = null;
  }
}

// Сообщение только с данными, без уведомления: приложение (PushWakeFcm.kt)
// ставит проверку почты, а уведомления показывает само — о новых письмах.
function fcmMessage(token, rec) {
  const ttl = Math.min(effectiveMinutes(rec) * 60, 15 * 60);
  return {
    token,
    data: { w: '1' },
    android: {
      priority: (FCM_PRIORITY || rec.m) === 'high' ? 'HIGH' : 'NORMAL',
      // Не дошёл за интервал — не нужен: следующий придёт сам.
      ttl: `${ttl}s`,
      // Телефон был без связи — из накопившихся сигналов доставят один.
      collapse_key: 'ogneliss-wake',
    },
  };
}

async function sendFcm(token, rec, validateOnly = false) {
  const sa = fcmAccount();
  if (!sa) return { status: 0, reason: 'no_service_account' };
  let access;
  try {
    access = await fcmAccessToken(sa);
  } catch (e) {
    return { status: 0, reason: e.name === 'TimeoutError' ? 'OAuth timeout' : e.message };
  }
  try {
    const body = { message: fcmMessage(token, rec) };
    if (validateOnly) body.validate_only = true;
    const r = await fetch(`${FCM_URL}/v1/projects/${encodeURIComponent(sa.project)}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${access}`, 'content-type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15000),
    });
    const text = (await r.text()).slice(0, 4096);
    if (r.ok) return { status: 200, reason: '' };
    // Причина — errorCode из FcmError (UNREGISTERED, INVALID_ARGUMENT …),
    // иначе общий статус Google (PERMISSION_DENIED, UNAUTHENTICATED …).
    let reason = '';
    try {
      const err = JSON.parse(text).error || {};
      const d = (err.details || []).find((x) => x && x.errorCode);
      reason = (d && d.errorCode) || err.status || '';
    } catch (_) { /* не JSON */ }
    if (r.status === 401) fcmAuth = null;
    return { status: r.status, reason };
  } catch (e) {
    return { status: 0, reason: e.name === 'TimeoutError' ? 'timeout' : e.message };
  }
}

// Токен больше не действует — удалить. UNREGISTERED: приложение удалено или
// токен отозван. INVALID_ARGUMENT: сообщение у нас постоянное, поэтому
// неверным может быть только токен.
function fcmGone(r) {
  return r.reason === 'UNREGISTERED' || (r.status === 400 && r.reason === 'INVALID_ARGUMENT');
}

function apnsGone(r) {
  return r.status === 410 || ['BadDeviceToken', 'DeviceTokenNotForTopic', 'Unregistered'].includes(r.reason);
}

function ready(env) {
  if (env === 'up') return true; // UnifiedPush ключей сервера не требует
  return env === 'fcm' ? fcmReady() : keyReady(env);
}

function sendAny(t, rec) {
  if (rec.e === 'up') {
    return webpush.send(rec, t, {
      vapid,
      subject: VAPID_SUBJECT,
      urgency: rec.m === 'high' ? 'high' : 'normal',
      ttl: (rec.i || 15) * 60,
    });
  }
  return rec.e === 'fcm' ? sendFcm(t, rec) : send(t, rec);
}

function goneAny(rec, r) {
  if (rec.e === 'up') return webpush.gone(r);
  return rec.e === 'fcm' ? fcmGone(r) : apnsGone(r);
}

// ── Плановая отправка ──
const stats = { sent: 0, failed: 0, removed: 0, lastTick: null, lastError: null };
const kindOf = (env) => (env === 'fcm' || env === 'up' ? env : 'apns');
// Какие службы сигналов ещё отправляют прошлый шаг.
const busy = new Set();
// Неудачи подряд у адреса UnifiedPush (только в памяти).
const upFails = new Map();

function tick() {
  const now = Date.now();
  stats.lastTick = new Date(now).toISOString();
  // Не обновлялись EXPIRE_DAYS дней — приложение удалено или функция
  // выключена без связи с сервером.
  const expireBefore = now - EXPIRE_DAYS * 24 * 3600 * 1000;
  // Готовы ли ключи — один раз на шаг: проверка читает файл.
  const can = { fcm: ready('fcm'), up: ready('up'), production: ready('production'), sandbox: ready('sandbox') };
  const due = { fcm: [], apns: [], up: [] };
  let expired = 0;
  for (const [t, rec] of tokens) {
    if ((rec.r || 0) < expireBefore) {
      tokens.delete(t);
      upFails.delete(t);
      expired++;
      continue;
    }
    const kind = kindOf(rec.e);
    if (busy.has(kind) || !can[rec.e]) continue;
    if (now - (rec.l || 0) >= effectiveMinutes(rec) * 60 * 1000) due[kind].push(t);
  }
  if (expired) {
    stats.removed += expired;
    saveSoon();
  }
  for (const kind of Object.keys(due)) if (due[kind].length) sendDue(kind, due[kind]);
}

// Очередь одной службы сигналов: освободился один — берёт следующий, не
// дожидаясь самого медленного.
async function sendDue(kind, due) {
  busy.add(kind);
  const silentHosts = new Map();
  let next = 0;
  let removed = 0;
  const worker = async () => {
    while (next < due.length && !stopping) {
      const t = due[next++];
      const rec = tokens.get(t);
      if (!rec) continue; // отписались, пока ждали очереди
      const host = kind === 'up' ? hostOf(t) : '';
      if (host && (silentHosts.get(host) || 0) >= UP_HOST_FAILS) {
        retryIn(rec, 60 * 1000);
        continue;
      }
      const r = await sendAny(t, rec);
      if (host) silentHosts.set(host, r.status === 0 ? (silentHosts.get(host) || 0) + 1 : 0);
      if (r.status === 200) {
        rec.l = Date.now();
        upFails.delete(t);
        stats.sent++;
      } else if (goneAny(rec, r)) {
        tokens.delete(t);
        upFails.delete(t);
        stats.removed++;
        removed++;
      } else {
        stats.failed++;
        stats.lastError = `${kind === 'fcm' ? 'FCM ' : kind === 'up' ? 'UnifiedPush ' : ''}${r.status} ${r.reason}`.trim();
        if (kind === 'apns' && ['ExpiredProviderToken', 'InvalidProviderToken'].includes(r.reason)) delete jwtCache[rec.e];
        // Повтор — через минуту, а не на каждом шаге (TooManyRequests,
        // QUOTA_EXCEEDED, сбой сети, ошибки Apple и Google). Свой сервер
        // UnifiedPush молчит — каждый раз вдвое реже, но не реже раза в час.
        let wait = 60 * 1000;
        if (kind === 'up') {
          const n = (upFails.get(t) || 0) + 1;
          upFails.set(t, n);
          wait = Math.min(60, 2 ** Math.min(n - 1, 6)) * 60 * 1000;
        }
        retryIn(rec, wait);
      }
    }
  };
  try {
    await Promise.all(Array.from({ length: Math.min(PARALLEL[kind], due.length) }, worker));
  } catch (e) {
    stats.lastError = e.message;
    log(`ошибка шага: ${e.message}`);
  } finally {
    busy.delete(kind);
    if (removed) saveSoon();
    else saveLater();
  }
}

function hostOf(url) {
  try { return new URL(url).host; } catch (_) { return ''; }
}

// Следующая попытка — через ms: время «последнего сигнала» сдвигается так,
// чтобы срок наступил тогда.
function retryIn(rec, ms) {
  rec.l = Date.now() - effectiveMinutes(rec) * 60 * 1000 + ms;
}

// ── HTTP API ──
const hits = new Map(); // IP → запросов за текущую минуту (только в памяти)
setInterval(() => hits.clear(), 60 * 1000).unref();

function clientIp(req) {
  // За Nginx Proxy Manager: X-Real-IP ставит сам прокси ($remote_addr), а в
  // X-Forwarded-For первое значение может прислать кто угодно — берём
  // последнее, добавленное прокси.
  const real = String(req.headers['x-real-ip'] || '').trim();
  if (real) return real;
  const xf = String(req.headers['x-forwarded-for'] || '').split(',').map((s) => s.trim()).filter(Boolean);
  return xf.length ? xf[xf.length - 1] : (req.socket.remoteAddress || '');
}

function safeEqual(a, b) {
  const x = Buffer.from(String(a));
  const y = Buffer.from(String(b));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}

function reply(res, code, obj) {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Cache-Control', 'no-store');
  if (obj === undefined) {
    res.statusCode = code;
    res.end();
    return;
  }
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.statusCode = code;
  res.end(JSON.stringify(obj));
}

function readJson(req) {
  return new Promise((resolve) => {
    let data = '';
    req.setEncoding('utf8');
    req.on('data', (c) => {
      data += c;
      if (data.length > 2048) {
        req.destroy();
        resolve(null);
      }
    });
    req.on('end', () => {
      try { resolve(JSON.parse(data)); } catch (_) { resolve(null); }
    });
    req.on('error', () => resolve(null));
  });
}

// Запрос изнутри контейнера (docker exec … wget http://127.0.0.1:…), а не
// через Nginx Proxy Manager: прокси подключается со своего адреса в сети
// Docker и всегда добавляет X-Real-IP.
function isLocal(req) {
  const a = req.socket.remoteAddress || '';
  const loop = a === '127.0.0.1' || a === '::1' || a === '::ffff:127.0.0.1';
  return loop && !req.headers['x-real-ip'] && !req.headers['x-forwarded-for'];
}

function healthz(full) {
  // Снаружи — только «жива ли служба и готов ли ключ APNs»: число установок
  // посторонним знать незачем. Подробно — изнутри (install-push-relay.sh check).
  if (!full) return { ok: true, ready: keyReady('production'), fcm: fcmReady() };
  const count = { total: tokens.size, production: 0, sandbox: 0, fcm: 0, up: 0, silent: 0, alert: 0, normal: 0, high: 0 };
  for (const rec of tokens.values()) {
    count[rec.e] = (count[rec.e] || 0) + 1;
    count[rec.m] = (count[rec.m] || 0) + 1;
  }
  return {
    ok: true,
    tokens: count,
    keys: { production: keyReady('production'), sandbox: keyReady('sandbox'), team: Boolean(TEAM_ID), fcm: fcmReady(), vapid: Boolean(vapid) },
    topic: TOPIC,
    fcmProject: fcmReady() ? fcmAccount().project : null,
    apiKey: Boolean(API_KEY),
    minSilentMinutes: MIN_SILENT_MINUTES,
    sent: stats.sent,
    failed: stats.failed,
    removed: stats.removed,
    lastTick: stats.lastTick,
    lastError: stats.lastError,
  };
}

// Проверка ключа APNs без телефона (install-push-relay.sh check): сигнал на
// заведомо несуществующий токен. Apple сначала проверяет подпись (ключ, Team
// ID, Bundle ID) и только потом токен: ответ 400 BadDeviceToken значит «ключ
// принят», 403 InvalidProviderToken — ключ или Team ID неверны, 400
// TopicDisallowed / DeviceTokenNotForTopic — ключ не для этого Bundle ID.
async function probe() {
  const out = {};
  for (const env of ['production', 'sandbox']) {
    if (!keyReady(env)) {
      out[env] = { ready: false };
      continue;
    }
    const r = await send('0'.repeat(64), { e: env, i: 15, m: 'silent' });
    out[env] = { ready: true, status: r.status, reason: r.reason, keyOk: r.status === 400 && r.reason === 'BadDeviceToken' };
  }
  // FCM: проверочное сообщение (validate_only — Google ничего не отправляет)
  // на заведомо неверный токен. Google сначала проверяет ключ и право
  // отправки: 400 INVALID_ARGUMENT или UNREGISTERED значит «ключ принят»,
  // 401 / 403 — ключ отозван, нет права или не включён FCM API.
  if (!fcmReady()) {
    out.fcm = { ready: false };
  } else {
    const r = await sendFcm(`probe:${'x'.repeat(140)}`, { e: 'fcm', i: 15, m: 'normal' }, true);
    out.fcm = {
      ready: true,
      status: r.status,
      reason: r.reason,
      keyOk: (r.status === 400 && r.reason === 'INVALID_ARGUMENT') || r.reason === 'UNREGISTERED',
    };
  }
  return out;
}

// Приложение при каждом запуске повторяет ту же регистрацию — с записью можно
// не спешить.
function saveRegistration(old, now) {
  const same = old && ['e', 'i', 'm', 'k', 'a'].every((f) => old[f] === now[f]);
  if (same) saveLater();
  else saveSoon();
}

const server = http.createServer(async (req, res) => {
  let p = (req.url || '/').split('?')[0];
  if (BASE_PATH && (p === BASE_PATH || p.startsWith(`${BASE_PATH}/`))) p = p.slice(BASE_PATH.length) || '/';

  const ip = clientIp(req);
  const n = (hits.get(ip) || 0) + 1;
  hits.set(ip, n);
  if (n > 60) return reply(res, 429, { error: 'too_many_requests' });

  const local = isLocal(req);
  if (req.method === 'GET' && (p === '/healthz' || p === '/')) return reply(res, 200, healthz(local));
  if (req.method === 'POST' && p === '/probe' && local) return reply(res, 200, await probe());
  // Открытый ключ VAPID — не секрет: приложение передаёт его распространителю.
  if (req.method === 'GET' && p === '/vapid') {
    return vapid ? reply(res, 200, { key: vapid.publicKey }) : reply(res, 404, { error: 'no_vapid' });
  }
  if (req.method !== 'POST' || (p !== '/register' && p !== '/unregister')) return reply(res, 404, { error: 'not_found' });
  if (API_KEY && !safeEqual(req.headers['x-api-key'] || '', API_KEY)) return reply(res, 401, { error: 'unauthorized' });

  const body = await readJson(req);
  // UnifiedPush (1.10.x): токен — адрес Web Push, ключи — p256dh и auth.
  if (body && body.platform === 'unifiedpush') {
    const url = typeof body.token === 'string' ? body.token.trim() : '';
    if (p === '/unregister') {
      if (tokens.delete(url)) saveSoon();
      return reply(res, 204);
    }
    const bad = await webpush.checkEndpoint(url);
    if (bad) return reply(res, 400, { error: 'bad_endpoint', reason: bad });
    const k = typeof body.p256dh === 'string' ? body.p256dh.trim().replace(/=+$/, '') : '';
    const a = typeof body.auth === 'string' ? body.auth.trim().replace(/=+$/, '') : '';
    if (!UP_KEY_RE.test(k) || !UP_AUTH_RE.test(a)) return reply(res, 400, { error: 'bad_keys' });
    const old = tokens.get(url);
    if (!old && tokens.size >= MAX_TOKENS) return reply(res, 503, { error: 'full' });
    const now = Date.now();
    tokens.set(url, {
      e: 'up',
      i: INTERVALS.includes(body.interval) ? body.interval : 15,
      m: body.mode === 'high' ? 'high' : 'normal',
      k,
      a,
      l: old && !upFails.has(url) ? old.l : now - Math.floor(Math.random() * 60 * 1000),
      r: now,
    });
    upFails.delete(url);
    saveRegistration(old, tokens.get(url));
    return reply(res, 204);
  }
  // Android (1.9.x): токен FCM — с сохранением регистра букв.
  const android = Boolean(body && body.platform === 'android');
  const raw = body && typeof body.token === 'string' ? body.token.trim() : '';
  const token = android ? raw : raw.toLowerCase();
  if (!(android ? FCM_TOKEN_RE : /^[0-9a-f]{64,200}$/).test(token)) return reply(res, 400, { error: 'bad_token' });

  if (p === '/unregister') {
    if (tokens.delete(token)) saveSoon();
    return reply(res, 204);
  }

  const env = android ? 'fcm' : body.env === 'sandbox' ? 'sandbox' : 'production';
  const interval = INTERVALS.includes(body.interval) ? body.interval : 15;
  const mode = android ? (body.mode === 'high' ? 'high' : 'normal') : body.mode === 'alert' ? 'alert' : 'silent';
  const old = tokens.get(token);
  if (!old && tokens.size >= MAX_TOKENS) return reply(res, 503, { error: 'full' });
  const now = Date.now();
  tokens.set(token, {
    e: env,
    i: interval,
    m: mode,
    // Новый токен — первый сигнал через интервал (с разбросом до минуты,
    // чтобы установки не будились все разом).
    l: old ? old.l : now - Math.floor(Math.random() * 60 * 1000),
    r: now,
  });
  saveRegistration(old, tokens.get(token));
  return reply(res, 204);
});

function shutdown() {
  if (stopping) return;
  stopping = true;
  if (saveTimer) clearTimeout(saveTimer);
  saveNow();
  for (const s of Object.values(sessions)) {
    try { s.close(); } catch (_) { /* уже закрыто */ }
  }
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3000).unref();
}

process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);

load();
if (!TEAM_ID || !keyReady('production')) {
  log('ключ APNs не настроен (APNS_TEAM_ID, APNS_KEY_ID, APNS_KEY_FILE) — регистрации принимаются, сигналы не отправляются');
}
if (!fcmReady()) {
  log('ключ FCM не настроен (FCM_SERVICE_ACCOUNT_FILE) — регистрации Android принимаются, сигналы не отправляются');
}
if (!vapid) log('ключ VAPID не задан (VAPID_PRIVATE_KEY_FILE) — сигналы UnifiedPush без подписи');
server.listen(PORT, HOST, () => log(`слушает ${HOST}:${PORT}${BASE_PATH}, тема ${TOPIC}`));
setInterval(() => { tick(); }, TICK_MS);
setInterval(() => {
  log(`токенов ${tokens.size}, отправлено ${stats.sent}, ошибок ${stats.failed}, удалено ${stats.removed}`);
}, 60 * 60 * 1000).unref();
