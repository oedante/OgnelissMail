'use strict';
// Подключается к серверу в тестах (--require): запросы к провайдерам уходят в
// заглушку PROVIDER_STUB, а ждать ответа сервер готов секунду, а не 15.
const real = globalThis.fetch;
globalThis.fetch = (url, opts) => {
  const u = new URL(url);
  const to = new URL(process.env.PROVIDER_STUB);
  return real(`${to.origin}/${u.host}${u.pathname}${u.search}`, opts);
};
const timeout = AbortSignal.timeout;
AbortSignal.timeout = (ms) => timeout.call(AbortSignal, Math.min(ms, 1000));
