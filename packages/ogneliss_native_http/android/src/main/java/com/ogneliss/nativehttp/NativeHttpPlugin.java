package com.ogneliss.nativehttp;

// HTTP-запросы через сетевой стек Android (HttpsURLConnection: OkHttp внутри
// системы, TLS — Conscrypt), а не через dart:io (BoringSSL Dart VM).
//
// Зачем: анти-бот шлюз перед корпоративным Exchange (например, ServicePipe)
// различает клиентов не только по User-Agent, но и по «отпечатку»
// TLS-рукопожатия. Почтовые приложения Android проходят, Dart-клиент получает
// 403 при любом User-Agent. Используется в режиме «Совместимость со шлюзом»
// (lib/core/network/native_android_http_client.dart).
//
// Оформлен плагином (FlutterPlugin), а не регистрацией в MainActivity:
// Flutter подключает плагины пакетов к каждому движку, включая фоновый движок
// WorkManager. Прежний Kotlin-объект регистрировался только в MainActivity,
// и в фоне каждый запрос заканчивался MissingPluginException.

import android.app.Activity;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.security.KeyChain;
import android.util.Base64;

import androidx.annotation.NonNull;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.KeyManager;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocketFactory;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public class NativeHttpPlugin implements FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private static final String CHANNEL = "ogneliss/native_http";

    // Общие для всех движков процесса: запросы независимы, состояние не хранится.
    private static final ExecutorService POOL = Executors.newCachedThreadPool();
    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    private MethodChannel channel;
    // Аватар для уведомлений без видеокарты (AvatarPainter, 08.11.2026) —
    // тоже во всех движках, поэтому в этом же плагине.
    private MethodChannel avatarChannel;
    // Ярлыки бесед уведомлений (ConversationShortcuts, 18.11.2026) — тоже во
    // всех движках: письма фоновой проверки показывает фоновый движок.
    private MethodChannel messengerChannel;
    // «Копировать код» из уведомления (CodeClipboard, 19.12.2026) — кнопка
    // уведомления выполняется в фоновом движке.
    private MethodChannel codeChannel;

    // Сертификат клиента из KeyChain (2.6.5): контекст приложения — для
    // ключа и цепочки (и в фоновом движке), окно — для выбора сертификата.
    private static volatile Context appContext;
    private Activity activity;

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        activity = null;
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onDetachedFromActivity() {
        activity = null;
    }

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        appContext = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
        avatarChannel = new MethodChannel(binding.getBinaryMessenger(), AvatarPainter.CHANNEL);
        avatarChannel.setMethodCallHandler(new AvatarPainter());
        messengerChannel = new MethodChannel(binding.getBinaryMessenger(), ConversationShortcuts.CHANNEL);
        messengerChannel.setMethodCallHandler(new ConversationShortcuts(binding.getApplicationContext()));
        codeChannel = new MethodChannel(binding.getBinaryMessenger(), CodeClipboard.CHANNEL);
        codeChannel.setMethodCallHandler(new CodeClipboard(binding.getApplicationContext()));
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
        if (avatarChannel != null) avatarChannel.setMethodCallHandler(null);
        avatarChannel = null;
        if (messengerChannel != null) messengerChannel.setMethodCallHandler(null);
        messengerChannel = null;
        if (codeChannel != null) codeChannel.setMethodCallHandler(null);
        codeChannel = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if ("deviceUserCas".equals(call.method)) {
            // ЦС, установленные пользователем/ИБ на устройство: Dart (BoringSSL)
            // системное хранилище не читает — отдаём их явно.
            POOL.execute(() -> {
                List<byte[]> list;
                try {
                    list = deviceUserCas();
                } catch (Exception e) {
                    list = Collections.emptyList();
                }
                final List<byte[]> out = list;
                MAIN.post(() -> result.success(out));
            });
            return;
        }
        if ("proxyFor".equals(call.method)) {
            // Прокси для адреса (2.6.5): как у системного сетевого стека —
            // прокси сети Wi-Fi или мобильной сети, PAC (через локальный
            // прокси PacProxyService), глобальный прокси политики устройства.
            final String target = orDefault(call.<String>argument("url"), "");
            POOL.execute(() -> {
                final List<Map<String, Object>> out = proxyFor(target);
                MAIN.post(() -> result.success(out));
            });
            return;
        }
        if ("chooseClientAlias".equals(call.method)) {
            // Системное окно выбора сертификата (установленные на устройство и
            // выданные организацией). Выбор даёт приложению доступ к ключу.
            final Activity a = activity;
            if (a == null) {
                result.success(null);
                return;
            }
            final String host = call.argument("host");
            final Integer port = call.argument("port");
            final String preselect = call.argument("alias");
            try {
                KeyChain.choosePrivateKeyAlias(a, alias -> MAIN.post(() -> result.success(alias)),
                        new String[]{"RSA", "EC"}, null, host, port != null ? port : 443, preselect);
            } catch (Exception e) {
                result.error("KEYCHAIN", e.getClass().getSimpleName() + ": " + e.getMessage(), null);
            }
            return;
        }
        if ("clientAliasInfo".equals(call.method)) {
            // Сведения о сертификате по псевдониму; null — нет доступа или
            // сертификата (удалён, организация отозвала).
            final String alias = call.argument("alias");
            POOL.execute(() -> {
                Map<String, Object> out = null;
                try {
                    final Context ctx = appContext;
                    final X509Certificate[] chain =
                            ctx == null || alias == null ? null : KeyChain.getCertificateChain(ctx, alias);
                    if (chain != null && chain.length > 0) {
                        final X509Certificate leaf = chain[0];
                        out = new HashMap<>();
                        out.put("subject", leaf.getSubjectX500Principal().getName());
                        out.put("issuer", leaf.getIssuerX500Principal().getName());
                        out.put("notAfter", leaf.getNotAfter().getTime());
                        out.put("sha256", Base64.encodeToString(
                                MessageDigest.getInstance("SHA-256").digest(leaf.getEncoded()), Base64.NO_WRAP));
                    }
                } catch (Exception ignored) {
                    out = null;
                }
                final Map<String, Object> res = out;
                MAIN.post(() -> result.success(res));
            });
            return;
        }
        if (!"send".equals(call.method)) {
            result.notImplemented();
            return;
        }
        final String method = orDefault(call.<String>argument("method"), "GET");
        final String url = orDefault(call.<String>argument("url"), "");
        final Map<String, String> headers = orDefault(call.<Map<String, String>>argument("headers"),
                Collections.<String, String>emptyMap());
        final byte[] body = call.argument("body");
        final Integer timeoutArg = call.argument("timeoutMs");
        final int timeoutMs = timeoutArg != null ? timeoutArg : 120_000;
        final List<String> trustedList = orDefault(call.<List<String>>argument("trustedSha256"),
                Collections.<String>emptyList());
        final Set<String> trusted = new HashSet<>(trustedList);
        final Boolean acceptAnyArg = call.argument("acceptAny");
        final boolean acceptAny = acceptAnyArg != null && acceptAnyArg;
        // Закрепление администратора (08.11.2026): сверяется и после успешной
        // системной проверки. strict=false — правил нет.
        final Boolean strictArg = call.argument("strict");
        final boolean strict = strictArg != null && strictArg;
        final Set<String> strictPins = new HashSet<>(orDefault(call.<List<String>>argument("strictSha256"),
                Collections.<String>emptyList()));
        // Дополнительные ЦС приложения (встроенные Минцифры, импортированные).
        final List<byte[]> extraCas = orDefault(call.<List<byte[]>>argument("extraCas"),
                Collections.<byte[]>emptyList());
        // Организация запретила доверять сертификатам самому (MDM
        // allow_user_cert_trust, 2.2.0): только системные ЦС, без
        // установленных на устройство пользователем.
        final Boolean systemOnlyArg = call.argument("systemOnly");
        final boolean systemOnly = systemOnlyArg != null && systemOnlyArg;
        // Сертификат клиента из KeyChain для этого сервера (2.6.5); null — без.
        final String clientAlias = call.argument("clientAlias");

        POOL.execute(() -> {
            final X509Certificate[] rejected = new X509Certificate[1];
            try {
                final Map<String, Object> res =
                        send(method, url, headers, body, timeoutMs, trusted, acceptAny, extraCas,
                                strict, strictPins, systemOnly, clientAlias, rejected);
                MAIN.post(() -> result.success(res));
            } catch (Exception e) {
                final String msg = e.getClass().getSimpleName() + ": " + e.getMessage();
                final X509Certificate cert = rejected[0];
                if (cert != null) {
                    // Сертификат не прошёл системную проверку и не принят
                    // пользователем — данные для диалога «Доверять?».
                    final Map<String, Object> info = new HashMap<>();
                    try {
                        info.put("der", cert.getEncoded());
                    } catch (Exception ignored) {
                        info.put("der", new byte[0]);
                    }
                    info.put("subject", cert.getSubjectX500Principal().getName());
                    info.put("issuer", cert.getIssuerX500Principal().getName());
                    info.put("notBefore", cert.getNotBefore().getTime());
                    info.put("notAfter", cert.getNotAfter().getTime());
                    MAIN.post(() -> result.error("CERT", msg, info));
                } else {
                    MAIN.post(() -> result.error("NET", msg, null));
                }
            }
        });
    }

    private static <T> T orDefault(T value, T fallback) {
        return value != null ? value : fallback;
    }

    private static Map<String, Object> send(
            String method, String url, Map<String, String> headers,
            byte[] body, int timeoutMs,
            Set<String> trusted, boolean acceptAny, List<byte[]> extraCas,
            boolean strict, Set<String> strictPins, boolean systemOnly, String clientAlias,
            X509Certificate[] rejected) throws Exception {
        final HttpURLConnection conn = (HttpURLConnection) new URL(url).openConnection();
        if (conn instanceof HttpsURLConnection) {
            ((HttpsURLConnection) conn).setSSLSocketFactory(
                    sslFactory(trusted, acceptAny, extraCas, strict, strictPins, systemOnly, clientAlias, rejected));
        }
        try {
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(20_000);
            conn.setReadTimeout(timeoutMs);
            conn.setRequestMethod(method);
            conn.setUseCaches(false);
            for (Map.Entry<String, String> h : headers.entrySet()) {
                final String k = h.getKey();
                // Сжатие ответа система включает и снимает сама.
                if ("accept-encoding".equalsIgnoreCase(k)) continue;
                if ("content-length".equalsIgnoreCase(k)) continue;
                conn.setRequestProperty(k, h.getValue());
            }
            if (body != null && body.length > 0) {
                conn.setDoOutput(true);
                conn.setFixedLengthStreamingMode(body.length);
                try (OutputStream os = conn.getOutputStream()) {
                    os.write(body);
                }
            }
            final int status = conn.getResponseCode();
            InputStream stream;
            if (status >= 400) {
                stream = conn.getErrorStream();
            } else {
                try {
                    stream = conn.getInputStream();
                } catch (Exception e) {
                    stream = conn.getErrorStream();
                }
            }
            byte[] bytes = new byte[0];
            if (stream != null) {
                try (InputStream in = stream) {
                    bytes = readAll(in);
                }
            }
            final Map<String, String> outHeaders = new HashMap<>();
            for (Map.Entry<String, List<String>> e : conn.getHeaderFields().entrySet()) {
                final String k = e.getKey();
                final List<String> v = e.getValue();
                if (k == null || v == null) continue;
                // Content-Encoding снят системой вместе с распаковкой — не
                // передаём, иначе http-клиент Dart распакует ещё раз.
                if ("content-encoding".equalsIgnoreCase(k)) continue;
                if ("content-length".equalsIgnoreCase(k)) continue;
                outHeaders.put(k.toLowerCase(Locale.ROOT), String.join(", ", v));
            }
            final Map<String, Object> out = new HashMap<>();
            out.put("status", status);
            out.put("reason", conn.getResponseMessage());
            out.put("headers", outHeaders);
            out.put("body", bytes);
            return out;
        } finally {
            conn.disconnect();
        }
    }

    /**
     * Системная проверка сертификата, а при отказе — дополнительные ЦС
     * приложения, затем принятие по отпечатку (SHA-256 листового
     * сертификата, base64), который пользователь уже подтвердил, или любого
     * сертификата доверенного домена. Остальное отклоняется, сертификат
     * сохраняется для диалога.
     */
    private static SSLSocketFactory sslFactory(
            Set<String> trusted, boolean acceptAny, List<byte[]> extraCas,
            boolean strict, Set<String> strictPins, boolean systemOnly, String clientAlias,
            X509Certificate[] rejected) throws Exception {
        final TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        // По умолчанию — как велит network_security_config (системные и
        // установленные пользователем); systemOnly — только системные.
        tmf.init(systemOnly ? systemCaStore() : (KeyStore) null);
        X509TrustManager sys = null;
        for (TrustManager t : tmf.getTrustManagers()) {
            if (t instanceof X509TrustManager) {
                sys = (X509TrustManager) t;
                break;
            }
        }
        if (sys == null) throw new IllegalStateException("Нет системного X509TrustManager");
        final X509TrustManager system = sys;
        final X509TrustManager extra = extraTrustManager(extraCas);

        final X509TrustManager tm = new X509TrustManager() {
            @Override
            public void checkClientTrusted(X509Certificate[] chain, String authType) throws CertificateException {
                system.checkClientTrusted(chain, authType);
            }

            @Override
            public void checkServerTrusted(X509Certificate[] chain, String authType) throws CertificateException {
                verify(chain, authType);
                // Закрепление администратора — и когда сертификат принят
                // системой (ЦС, установленный пользователем или профилем).
                if (strict && chain != null && chain.length > 0) {
                    String fp = null;
                    try {
                        fp = Base64.encodeToString(
                                MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded()), Base64.NO_WRAP);
                    } catch (Exception ignored) {
                        // нет отпечатка — не совпадает
                    }
                    if (fp == null || !strictPins.contains(fp)) {
                        rejected[0] = chain[0];
                        throw new CertificateException("Сертификат не совпадает с закреплённым (правило администратора)");
                    }
                }
            }

            private void verify(X509Certificate[] chain, String authType) throws CertificateException {
                try {
                    system.checkServerTrusted(chain, authType);
                } catch (CertificateException e) {
                    if (extra != null) {
                        try {
                            extra.checkServerTrusted(chain, authType);
                            return;
                        } catch (CertificateException ignored) {
                            // проверяем дальше по отпечатку
                        }
                    }
                    if (chain == null || chain.length == 0) throw e;
                    final X509Certificate leaf = chain[0];
                    final String fp;
                    try {
                        fp = Base64.encodeToString(
                                MessageDigest.getInstance("SHA-256").digest(leaf.getEncoded()), Base64.NO_WRAP);
                    } catch (Exception digestError) {
                        throw e;
                    }
                    if (acceptAny || trusted.contains(fp)) return;
                    rejected[0] = leaf;
                    throw e;
                }
            }

            @Override
            public X509Certificate[] getAcceptedIssuers() {
                return system.getAcceptedIssuers();
            }
        };
        final SSLContext ctx = SSLContext.getInstance("TLS");
        final Context app = appContext;
        final KeyManager[] km = clientAlias != null && app != null
                ? new KeyManager[]{new KeyChainKeyManager(app, clientAlias)}
                : null;
        ctx.init(km, new TrustManager[]{tm}, null);
        return ctx.getSocketFactory();
    }

    /** Проверка цепочки только по дополнительным ЦС приложения. */
    private static X509TrustManager extraTrustManager(List<byte[]> cas) {
        if (cas.isEmpty()) return null;
        try {
            final CertificateFactory cf = CertificateFactory.getInstance("X.509");
            final KeyStore ks = KeyStore.getInstance(KeyStore.getDefaultType());
            ks.load(null, null);
            for (int i = 0; i < cas.size(); i++) {
                ks.setCertificateEntry("extra" + i, cf.generateCertificate(new ByteArrayInputStream(cas.get(i))));
            }
            final TrustManagerFactory f = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            f.init(ks);
            for (TrustManager t : f.getTrustManagers()) {
                if (t instanceof X509TrustManager) return (X509TrustManager) t;
            }
            return null;
        } catch (Exception e) {
            return null;
        }
    }

    /** Только системные ЦС (AndroidCAStore, «system:…»), без установленных пользователем. */
    private static KeyStore systemCaStore() throws Exception {
        final KeyStore android = KeyStore.getInstance("AndroidCAStore");
        android.load(null, null);
        final KeyStore out = KeyStore.getInstance(KeyStore.getDefaultType());
        out.load(null, null);
        final Enumeration<String> aliases = android.aliases();
        while (aliases.hasMoreElements()) {
            final String alias = aliases.nextElement();
            if (!alias.startsWith("system:")) continue;
            final java.security.cert.Certificate c = android.getCertificate(alias);
            if (c != null) out.setCertificateEntry(alias, c);
        }
        return out;
    }

    /** Сертификаты ЦС, установленные пользователем (AndroidCAStore, «user:…»). */
    private static List<byte[]> deviceUserCas() throws Exception {
        final KeyStore ks = KeyStore.getInstance("AndroidCAStore");
        ks.load(null, null);
        final List<byte[]> out = new ArrayList<>();
        final Enumeration<String> aliases = ks.aliases();
        while (aliases.hasMoreElements()) {
            final String alias = aliases.nextElement();
            if (!alias.startsWith("user:")) continue;
            final java.security.cert.Certificate c = ks.getCertificate(alias);
            if (c == null) continue;
            out.add(c.getEncoded());
        }
        return out;
    }

    private static byte[] readAll(InputStream input) throws IOException {
        final ByteArrayOutputStream out = new ByteArrayOutputStream();
        final byte[] buf = new byte[16 * 1024];
        int n;
        while ((n = input.read(buf)) >= 0) {
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }

    /** Прокси для адреса [url]: {type: DIRECT|HTTP, host, port} по порядку. */
    private static List<Map<String, Object>> proxyFor(String url) {
        final List<Map<String, Object>> out = new ArrayList<>();
        try {
            final java.net.ProxySelector selector = java.net.ProxySelector.getDefault();
            if (selector == null) return out;
            for (java.net.Proxy p : selector.select(new java.net.URI(url))) {
                final Map<String, Object> m = new HashMap<>();
                if (p.type() == java.net.Proxy.Type.DIRECT) {
                    m.put("type", "DIRECT");
                    out.add(m);
                } else if (p.type() == java.net.Proxy.Type.HTTP
                        && p.address() instanceof java.net.InetSocketAddress) {
                    final java.net.InetSocketAddress a = (java.net.InetSocketAddress) p.address();
                    m.put("type", "HTTP");
                    m.put("host", a.getHostString());
                    m.put("port", a.getPort());
                    out.add(m);
                }
            }
        } catch (Exception ignored) {
            // Неверный адрес или сбой выбора — «напрямую».
        }
        return out;
    }
}
