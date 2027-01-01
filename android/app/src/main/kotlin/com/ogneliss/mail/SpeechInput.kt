package com.ogneliss.mail

// Диктовка письма (канал 'ogneliss/speech', Dart:
// lib/services/speech/dictation.dart; 27.12.2026, просьба владельца).
//
// Речь распознаёт системный SpeechRecognizer; звук приложение не читает и не
// хранит. Android 13+ говорит, какие языки распознаёт сам телефон, — для них
// берётся распознаватель без сети (createOnDeviceSpeechRecognizer). Иначе
// звук уходит службе распознавания, обычно Google, — согласие спрашивает Dart.
//
//  support(locale)           → available, onDevice, downloadable, service
//  start(id, locale, onDevice), stop(id), download(locale)
//  ← ready(id), partial(id, text), phrase(id, text), end(id),
//    failed(id, reason, code)

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognitionService
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object SpeechInput {
    private const val CHANNEL = "ogneliss/speech"
    private val main = Handler(Looper.getMainLooper())

    /**
     * Микрофон один: новая диктовка (в другом окне письма) закрывает прежнюю.
     * Чья она — канал окна и номер: номера в каждом окне идут с единицы, и
     * «стоп» прежнего окна не должен выключать новое.
     */
    private var session: Session? = null

    /**
     * Языки, которые телефон уже подтвердил для распознавания без сети
     * (01.01.2027: вопрос службе занимал до двух секунд перед каждой записью,
     * а ответ до конца работы приложения не меняется). Отказ по языку —
     * спросить снова.
     */
    private val installed = HashSet<String>()

    fun register(messenger: BinaryMessenger, context: Context) {
        val app = context.applicationContext
        val channel = MethodChannel(messenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            val locale = call.argument<String>("locale") ?: "ru-RU"
            val id = call.argument<Int>("id") ?: 0
            when (call.method) {
                "support" -> support(app, locale) { result.success(it + ("service" to service(app))) }
                "start" -> {
                    // Прежнее окно узнаёт, что запись закончена: полоска там
                    // убирается, сказанное остаётся.
                    session?.end()
                    session = Session(app, channel, id, locale, call.argument<Boolean>("onDevice") == true)
                        .also { it.begin() }
                    result.success(null)
                }
                "stop" -> {
                    session?.takeIf { it.channel === channel && it.id == id }?.close()
                    result.success(null)
                }
                "download" -> {
                    if (Build.VERSION.SDK_INT >= 33) {
                        runCatching {
                            val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(app)
                            r.triggerModelDownload(intent(app, locale))
                            // Служба принимает просьбу не сразу.
                            main.postDelayed({ runCatching { r.destroy() } }, 5000)
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Кому уходит звук: служба, выбранная в телефоне. null — не узнать. */
    private fun service(app: Context): String? = runCatching {
        val pm = app.packageManager
        val all = pm.queryIntentServices(Intent(RecognitionService.SERVICE_INTERFACE), 0).map { it.serviceInfo.packageName }
        val chosen = runCatching {
            Settings.Secure.getString(app.contentResolver, "voice_recognition_service")
                ?.let { ComponentName.unflattenFromString(it)?.packageName }
        }.getOrNull()
        val pkg = chosen ?: all.distinct().singleOrNull() ?: return@runCatching null
        if (pkg.startsWith("com.google.")) "Google" else "${pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0))}"
    }.getOrNull()

    /** [why] — для журнала: что ответил телефон. */
    private fun answer(available: Boolean, onDevice: Boolean = false, downloadable: Boolean = false, why: String = "") =
        mapOf("available" to available, "onDevice" to onDevice, "downloadable" to downloadable, "why" to why)

    private fun support(app: Context, locale: String, done: (Map<String, Any>) -> Unit) {
        val online = SpeechRecognizer.isRecognitionAvailable(app)
        if (Build.VERSION.SDK_INT < 33 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(app)) {
            done(answer(online, why = if (online) "без распознавания на телефоне" else "службы распознавания нет"))
            return
        }
        checkOnDevice(app, locale, online, done)
    }

    @RequiresApi(33)
    private fun checkOnDevice(app: Context, locale: String, online: Boolean, done: (Map<String, Any>) -> Unit) {
        if (locale in installed) {
            done(answer(available = true, onDevice = true))
            return
        }
        var answered = false
        var recognizer: SpeechRecognizer? = null
        fun finish(m: Map<String, Any>) {
            if (answered) return
            answered = true
            runCatching { recognizer?.destroy() }
            done(m)
        }
        // На телефоне служба есть, а о языке не сказала (диагностика
        // владельца 28.12.2026: «не распознаёт речь на этом языке» — ещё до
        // записи). Другой службы нет — пробуем: не сможет, ответит сама.
        fun unknown(why: String) = finish(answer(available = true, onDevice = !online, why = why))
        // Служба может промолчать — ждать ответа бесконечно нельзя.
        main.postDelayed({ unknown("о языке не ответил") }, 2000)
        runCatching {
            recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(app)
            recognizer?.checkRecognitionSupport(
                intent(app, locale),
                { main.post(it) },
                object : RecognitionSupportCallback {
                    override fun onSupportResult(s: RecognitionSupport) {
                        val ready = s.installedOnDeviceLanguages.any { same(it, locale) }
                        val more = s.supportedOnDeviceLanguages.any { same(it, locale) } ||
                            s.pendingOnDeviceLanguages.any { same(it, locale) }
                        if (ready) installed.add(locale)
                        finish(
                            answer(
                                online || ready || more, ready, more && !ready,
                                why = "языков на телефоне ${s.installedOnDeviceLanguages.size}, " +
                                    "можно скачать ${s.supportedOnDeviceLanguages.size}",
                            ),
                        )
                    }

                    override fun onError(error: Int) = unknown("о языке не сказал: $error")
                },
            )
        }.onFailure { unknown("о языке не спросить: ${it.javaClass.simpleName}") }
    }

    private fun same(a: String, b: String) = a.replace('_', '-').equals(b, ignoreCase = true)

    fun intent(app: Context, locale: String): Intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
        putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, app.packageName)
        putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        // Больше одного ответа: вариант со знаками и вариант без них служба
        // отдаёт вместе (EXTRA_ENABLE_FORMATTING).
        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
        if (Build.VERSION.SDK_INT >= 33) {
            // Знаки препинания — от самой службы, где она умеет. Быстро, а не
            // «качественно» (01.01.2027, владелец: «долго ждёшь результата»):
            // недостающие знаки ставит russian_text.dart.
            putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_LATENCY)
            // Одна запись на всю диктовку: фразы приходят частями, без паузы
            // и звука включения после каждой. Служба без этого режима
            // отвечает, как обычно, — onResults.
            putExtra(
                RecognizerIntent.EXTRA_SEGMENTED_SESSION,
                RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
            )
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 10_000)
        }
    }

    private class Session(
        private val app: Context,
        val channel: MethodChannel,
        val id: Int,
        private val locale: String,
        private val onDevice: Boolean,
    ) : RecognitionListener {
        private var recognizer: SpeechRecognizer? = null
        private var active = true
        private var last = ""

        /** Подряд без единого слова: после трёх раз микрофон выключается. */
        private var silent = 0
        private var busy = 0

        fun begin() {
            if (!active) return
            runCatching {
                recognizer?.destroy()
                recognizer = if (onDevice && Build.VERSION.SDK_INT >= 31) {
                    SpeechRecognizer.createOnDeviceSpeechRecognizer(app)
                } else {
                    SpeechRecognizer.createSpeechRecognizer(app)
                }
                recognizer?.setRecognitionListener(this)
                recognizer?.startListening(intent(app, locale))
            }.onFailure { fail("other", -1) }
        }

        fun close() {
            active = false
            val r = recognizer
            recognizer = null
            runCatching { r?.cancel() }
            runCatching { r?.destroy() }
            if (session === this) session = null
        }

        fun end() {
            send("end")
            close()
        }

        private fun send(method: String, vararg extra: Pair<String, Any?>) {
            if (active) channel.invokeMethod(method, mapOf("id" to id, *extra))
        }

        /**
         * Лучший ответ; тот же текст, но со знаками препинания, — вместо него
         * (28.12.2026). Другие слова из запасных ответов не берутся.
         */
        private fun text(b: Bundle?): String {
            val all = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION).orEmpty()
            val best = all.firstOrNull().orEmpty()
            val words = plain(best)
            return all.filter { plain(it) == words }.maxByOrNull { t -> t.count { it in ".,!?;:" } }.orEmpty().trim()
        }

        private fun plain(s: String) = s.filter { it.isLetterOrDigit() }.lowercase()

        private fun phrase(text: String) {
            last = ""
            if (text.isEmpty()) {
                silent++
                return
            }
            silent = 0
            busy = 0
            send("phrase", "text" to text)
        }

        private fun again(delay: Long = 0) {
            if (!active) return
            if (silent >= 3) {
                end()
                return
            }
            main.postDelayed({ begin() }, delay)
        }

        private fun fail(reason: String, code: Int) {
            send("failed", "reason" to reason, "code" to code)
            close()
        }

        override fun onPartialResults(partialResults: Bundle?) {
            val t = text(partialResults)
            if (t.isEmpty()) return
            last = t
            send("partial", "text" to t)
        }

        override fun onResults(results: Bundle?) {
            phrase(text(results).ifEmpty { last })
            again()
        }

        override fun onSegmentResults(segmentResults: Bundle) = phrase(text(segmentResults).ifEmpty { last })

        override fun onEndOfSegmentedSession() {
            // Запись закончилась долгой тишиной.
            if (last.isNotEmpty()) phrase(last)
            end()
        }

        override fun onError(error: Int) {
            if (!active) return
            when (error) {
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> {
                    phrase(last)
                    again()
                }
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY, SpeechRecognizer.ERROR_CLIENT ->
                    if (++busy > 3) fail("busy", error) else again(400)
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> fail("permission", error)
                SpeechRecognizer.ERROR_AUDIO -> fail("audio", error)
                SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
                SpeechRecognizer.ERROR_SERVER, 11 /* ERROR_SERVER_DISCONNECTED */ -> fail("network", error)
                12, 13 /* ERROR_LANGUAGE_NOT_SUPPORTED, ERROR_LANGUAGE_UNAVAILABLE */ -> {
                    installed.remove(locale)
                    fail("language", error)
                }
                10 /* ERROR_TOO_MANY_REQUESTS */ -> fail("busy", error)
                else -> fail("other", error)
            }
        }

        override fun onReadyForSpeech(params: Bundle?) = send("ready")
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    }
}
