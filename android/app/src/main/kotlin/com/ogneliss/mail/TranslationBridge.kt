package com.ogneliss.mail

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.webkit.WebView
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.languageid.LanguageIdentificationOptions
import com.google.mlkit.nl.languageid.LanguageIdentifier
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Перевод писем на устройстве (1.9.x, просьба владельца 31.10.2026) —
 * Google ML Kit: перевод (com.google.mlkit:translate) и определение языка
 * (com.google.mlkit:language-id). Бесплатно; текст переводится на телефоне,
 * модели языков (~30 МБ) скачиваются один раз. Канал 'ogneliss/translate',
 * Dart — lib/services/translation/translator.dart.
 *
 * Без Google (01.01.2027, просьба владельца) переводит Bergamot (Mozilla,
 * MPL-2.0) в скрытом WebView — Dart, lib/services/translation/bergamot; здесь
 * только проверка телефона (engineInfo) и файлы движка (engineDir).
 *
 * Задачи ML Kit ждём в своём потоке (Tasks.await нельзя в главном): письмо
 * из сотен кусков переводится, а интерфейс не замирает.
 */
object TranslationBridge {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var app: Context? = null
    private var identifier: LanguageIdentifier? = null

    /// Второй проход (1.10.5): порог уверенности ниже — для смешанного текста
    /// (английский ответ с русскими именами и ссылками ML Kit отдавал «und»).
    private var loose: LanguageIdentifier? = null

    /** Переводчики пар языков — несколько последних (создание дорогое). */
    private val translators = LinkedHashMap<String, Translator>()

    /** ML Kit работает на этом телефоне (проверка — один раз за запуск). */
    private var works: Boolean? = null

    fun register(messenger: BinaryMessenger, context: Context) {
        app = context.applicationContext
        MethodChannel(messenger, "ogneliss/translate").setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val r = handle(call.method, call.arguments as? Map<*, *> ?: emptyMap<String, Any>())
                    main.post { if (r === NotImplemented) result.notImplemented() else result.success(r) }
                } catch (e: Throwable) {
                    // И ошибки загрузки библиотеки ML Kit (UnsatisfiedLinkError —
                    // не Exception): без ответа вызов Dart ждал бы вечно.
                    main.post { result.error("translate", e.message ?: e.toString(), null) }
                }
            }
        }
    }

    private object NotImplemented

    private fun handle(method: String, a: Map<*, *>): Any? = when (method) {
        "engineInfo" -> engineInfo()
        "engineDir" -> engineDir()?.path
        "available" -> available()
        "languages" -> TranslateLanguage.getAllLanguages()
        "detect" -> detect(a["text"] as? String ?: "")
        "names" -> {
            val display = Locale.forLanguageTag(a["display"] as? String ?: "en")
            (a["codes"] as? List<*>).orEmpty().filterIsInstance<String>()
                .associateWith { Locale.forLanguageTag(it).getDisplayLanguage(display) }
        }
        "downloaded" -> Tasks.await(
            RemoteModelManager.getInstance().getDownloadedModels(TranslateRemoteModel::class.java)
        ).map { it.language }
        "missing" -> listOf(code(a["from"]), code(a["to"])).distinct().filter {
            !Tasks.await(RemoteModelManager.getInstance().isModelDownloaded(TranslateRemoteModel.Builder(it).build()))
        }
        "download" -> {
            val conditions = DownloadConditions.Builder().apply {
                if (a["wifiOnly"] == true) requireWifi()
            }.build()
            Tasks.await(translator(code(a["from"]), code(a["to"])).downloadModelIfNeeded(conditions))
            null
        }
        "delete" -> {
            val lang = code(a["lang"])
            // Переводчики с этим языком закрываются: модель уходит из памяти.
            translators.keys.filter { it.split('|').contains(lang) }.forEach { translators.remove(it)?.close() }
            Tasks.await(
                RemoteModelManager.getInstance().deleteDownloadedModel(TranslateRemoteModel.Builder(lang).build())
            )
            null
        }
        "translate" -> {
            val t = translator(code(a["from"]), code(a["to"]))
            (a["texts"] as? List<*>).orEmpty().map { s ->
                val text = s as? String ?: ""
                if (text.isBlank()) text else Tasks.await(t.translate(text))
            }
        }
        else -> NotImplemented
    }

    /** Файлы движка Bergamot в сборке: assets/bergamot (app/build.gradle.kts). */
    private const val ENGINE = "bergamot"

    private fun assetFiles(c: Context, dir: String): List<String> =
        c.assets.list(dir).orEmpty().flatMap { name ->
            val path = "$dir/$name"
            if (c.assets.list(path).isNullOrEmpty()) listOf(path) else assetFiles(c, path)
        }

    /** Есть ли движок в сборке и годится ли телефон; решает Dart. */
    private fun engineInfo(): Map<String, Any> {
        val c = app ?: return emptyMap()
        val am = c.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        // Версия WebView («131.0.6778.135» → 131) — с Android 8.
        val webView = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) 0 else runCatching {
            WebView.getCurrentWebViewPackage()?.versionName?.substringBefore('.')?.toInt()
        }.getOrNull() ?: 0
        return mapOf(
            "present" to c.assets.list(ENGINE).orEmpty().contains("translator.js"),
            "webView" to webView,
            "lowRam" to am.isLowRamDevice,
            "googleServices" to (PushWakeFcm.googleServices(c) == "ok"),
        )
    }

    /**
     * Папка с файлами движка — в папке кода: при обновлении приложения
     * Android очищает её сам, и движок распакуется новый. Отметка .ready —
     * последней: прерванная распаковка начнётся заново.
     */
    private fun engineDir(): File? {
        val c = app ?: return null
        val files = assetFiles(c, ENGINE)
        if (files.isEmpty()) return null
        val dir = File(c.codeCacheDir, ENGINE)
        val ready = File(dir, ".ready")
        if (ready.exists() && files.all { File(c.codeCacheDir, it).exists() }) return dir
        dir.deleteRecursively()
        for (f in files) {
            val out = File(c.codeCacheDir, f)
            out.parentFile?.mkdirs()
            c.assets.open(f).use { i -> out.outputStream().use { o -> i.copyTo(o) } }
        }
        ready.createNewFile()
        return dir
    }

    /** Код языка ML Kit; незнакомый — ошибка (Dart покажет «Не удалось перевести»). */
    private fun code(v: Any?): String {
        val s = v as? String ?: throw IllegalArgumentException("no language")
        return TranslateLanguage.fromLanguageTag(s) ?: throw IllegalArgumentException("unsupported language $s")
    }

    /**
     * Перевод работает (1.12.x): определитель языка отвечает. На телефоне,
     * где ML Kit не запускается (нет библиотеки под процессор, урезанная
     * прошивка), раньше «Перевести» было, а каждый перевод падал; теперь
     * Dart скрывает предложение и пишет «Перевод недоступен». Ждём не
     * дольше 10 секунд: зависший ML Kit не должен держать поток канала.
     */
    private fun available(): Boolean = works ?: runCatching {
        val id = identifier ?: LanguageIdentification.getClient().also { identifier = it }
        Tasks.await(id.identifyLanguage("Hello, how are you today?"), 10, TimeUnit.SECONDS)
        true
    }.getOrDefault(false).also { works = it }

    /**
     * Язык текста: {lang: код BCP-47, confident: уверен ли ML Kit} или null
     * («und» — не определён; «ru-Latn» — русский латиницей, такой текст
     * переводчику не назвать). Уверен — язык выше порога 0,5
     * (identifyLanguage); догадка с порогом 0,2 — confident: false: по ней
     * перевод не предлагается (1.12.x, плашка называла чужие языки), но
     * «Перевести» из меню письма ею пользуется.
     */
    private fun detect(text: String): Map<String, Any>? {
        if (text.isBlank()) return null
        val id = identifier ?: LanguageIdentification.getClient().also { identifier = it }
        val tag = Tasks.await(id.identifyLanguage(text))
        if (tag != "und" && !tag.contains("-Latn")) return mapOf("lang" to tag, "confident" to true)
        // Не уверен — самый вероятный язык с порогом 0,2 (письмо с цитатой на
        // другом языке, адреса и подписи; журнал владельца 03.11.2026).
        val l = loose ?: LanguageIdentification.getClient(
            LanguageIdentificationOptions.Builder().setConfidenceThreshold(0.2f).build()
        ).also { loose = it }
        val best = Tasks.await(l.identifyPossibleLanguages(text))
            .filter { it.languageTag != "und" && !it.languageTag.contains("-Latn") }
            .maxByOrNull { it.confidence }
        return best?.let { mapOf("lang" to it.languageTag, "confident" to false) }
    }

    private fun translator(from: String, to: String): Translator {
        val key = "$from|$to"
        translators.remove(key)?.let { translators[key] = it; return it }
        val t = Translation.getClient(
            TranslatorOptions.Builder().setSourceLanguage(from).setTargetLanguage(to).build()
        )
        translators[key] = t
        while (translators.size > 3) {
            val oldest = translators.keys.first()
            translators.remove(oldest)?.close()
        }
        return t
    }
}
