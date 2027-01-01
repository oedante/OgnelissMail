package com.ogneliss.mail

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import android.view.WindowManager
import androidx.activity.enableEdgeToEdge
import androidx.annotation.Keep
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.UUID

/**
 * Письмо в отдельном окне на Android (2.7.18, просьба владельца 08.12.2026:
 * «как в почте Samsung — переключиться на список и не потерять окно
 * редактирования»). Настройка «Письма — в отдельном окне», та же, что на
 * компьютере (lib/features/compose/compose_window.dart).
 *
 * Каждое письмо — своя задача в «Недавних» (FLAG_ACTIVITY_NEW_DOCUMENT):
 * между письмом и списком переключаются, как между приложениями, окно
 * можно поставить рядом со списком (разделённый экран, всплывающее окно
 * Samsung, DeX).
 *
 * В окне — свой движок Flutter (точка входа composeWindowMain в
 * lib/main.dart): тот же редактор, та же база — файл и ключ даёт главный
 * движок. Всё, что меняет общее состояние (отправка, очередь «Исходящих»,
 * выгрузка черновика, отметка «правится»), окно просит у главного движка по
 * каналу [CHANNEL]: эта активность передаёт просьбу в его Dart и возвращает
 * ответ. Главный движок живёт без своей активности (MainActivity), поэтому
 * отвечает и когда список закрыт.
 */
class ComposeActivity : FlutterFragmentActivity() {
    companion object {
        const val CHANNEL = "ogneliss/compose_window"
        private const val EXTRA_ARGS = "ogneliss.compose.args"
        private const val EXTRA_WINDOW = "ogneliss.compose.window"
        private const val STATE_WINDOW = "ogneliss.compose.window"
        private const val STATE_DRAFT = "ogneliss.compose.draft"
        private const val STATE_ACCOUNT = "ogneliss.compose.account"

        /** Открытые окна: номер → активность. Только главный поток. */
        private val windows = LinkedHashMap<String, WeakReference<ComposeActivity>>()

        /** Канал главного движка: туда уходят просьбы окон. */
        private var main: MethodChannel? = null

        /** Движки окон — одной группой: второе окно поднимается от первого
         *  быстрее и занимает меньше памяти. */
        private var group: FlutterEngineGroup? = null

        /** Активность списка, если она есть: от неё запускаются окна, её
         *  задача выходит вперёд, когда письмо свернули или закрыли. */
        @Volatile
        var mainActivity: WeakReference<Activity>? = null

        /** Главный движок (MainActivity.ensureEngine): открыть окно, поднять
         *  окно черновика, закрыть все окна. */
        fun registerMain(messenger: BinaryMessenger, context: Context) {
            val app = context.applicationContext
            main = MethodChannel(messenger, CHANNEL).also { ch ->
                ch.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "open" -> result.success(open(app, call.argument<String>("args") ?: ""))
                        "focusDraft" -> result.success(focusDraft(app, call.argument<String>("id") ?: ""))
                        "closeAll" -> {
                            closeAll()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        }

        /** Новое окно письма; ответ — его номер (null — не открылось). */
        private fun open(app: Context, args: String): String? {
            val id = UUID.randomUUID().toString()
            val from: Context = mainActivity?.get()?.takeIf { !it.isFinishing && !it.isDestroyed } ?: app
            val intent = Intent(from, ComposeActivity::class.java)
                .putExtra(EXTRA_ARGS, args)
                .putExtra(EXTRA_WINDOW, id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_DOCUMENT or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
            if (from !is Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            return try {
                from.startActivity(intent)
                id
            } catch (e: Exception) {
                null
            }
        }

        /** Черновик [id] уже открыт в окне — вывести то окно вперёд: второе
         *  окно с тем же черновиком писало бы его поверх первого. */
        private fun focusDraft(app: Context, id: String): Boolean {
            if (id.isEmpty()) return false
            val w = alive().firstOrNull { id in it.drafts } ?: return false
            return toFront(app, w.taskId)
        }

        private fun closeAll() {
            for (w in alive()) w.finishAndRemoveTask()
        }

        /** PIN или запрет снимков включили, когда окна писем уже открыты:
         *  их миниатюры в «Недавних» тоже скрываются (ревизия 2027). */
        fun secureAll() {
            for (w in alive()) w.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }

        private fun alive(): List<ComposeActivity> =
            windows.values.mapNotNull { it.get() }.filter { !it.isFinishing && !it.isDestroyed }

        /** Задача приложения [taskId] — вперёд (свои задачи — без разрешений). */
        private fun toFront(context: Context, taskId: Int): Boolean {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return false
            for (t in am.appTasks) {
                // taskInfo — null, если задача уже закрыта.
                val info = try {
                    t.taskInfo
                } catch (e: Exception) {
                    null
                } ?: continue
                val id = taskIdOf(info)
                if (id == taskId) {
                    return try {
                        t.moveToFront()
                        true
                    } catch (e: Exception) {
                        false
                    }
                }
            }
            return false
        }

        @Suppress("DEPRECATION")
        private fun taskIdOf(info: ActivityManager.RecentTaskInfo): Int =
            if (Build.VERSION.SDK_INT >= 29) info.taskId else info.persistentId
    }

    private lateinit var windowId: String
    private var restored = false

    /** Черновики этого окна: по ним главный движок находит окно. */
    val drafts = LinkedHashSet<String>()
    private var draftId: String? = null
    private var accountId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Окно осталось в «Недавних», а процесс выгружен: главный движок
        // (база, отправка, синхронизация) поднимается сразу — окно попросит
        // у него базу.
        MainActivity.ensureEngine(applicationContext)
        windowId = savedInstanceState?.getString(STATE_WINDOW)
            ?: intent.getStringExtra(EXTRA_WINDOW)
            ?: UUID.randomUUID().toString()
        restored = savedInstanceState != null
        draftId = savedInstanceState?.getString(STATE_DRAFT)
        accountId = savedInstanceState?.getString(STATE_ACCOUNT)
        draftId?.let { drafts.add(it) }
        windows[windowId] = WeakReference(this)
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        if (MainActivity.secureOn) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    /** Движок этого окна: создан здесь — здесь и уничтожается (onDestroy). */
    private var engine: FlutterEngine? = null

    /** Движок уничтожил не onDestroy, а Flutter вместе с окном. */
    private var engineGone = false

    /**
     * Тот же фрагмент, что у FlutterFragmentActivity, но движок он не
     * уничтожает (01.01.2027, диагностика владельца: SIGABRT в потоке binder
     * через секунду после закрытия окна). Обычный фрагмент «с новым движком»
     * создаётся с destroy_engine_with_fragment = true, и Flutter уничтожал
     * движок вместе с окном — отсрочка ENGINE_LINGER_MS с 19.12.2026 не
     * действовала. Движок, который дала активность, от этого не защищён:
     * FlutterFragment.shouldDestroyEngineWithHost смотрит на тот же признак.
     */
    override fun createFlutterFragment(): FlutterFragment {
        val opaque = backgroundMode == BackgroundMode.opaque
        return FlutterFragment.NewEngineFragmentBuilder(ComposeFragment::class.java)
            .renderMode(renderMode)
            .transparencyMode(if (opaque) TransparencyMode.opaque else TransparencyMode.transparent)
            .handleDeeplinking(shouldHandleDeeplinking())
            .shouldAttachEngineToActivity(shouldAttachEngineToActivity())
            .shouldDelayFirstAndroidViewDraw(renderMode == RenderMode.surface)
            .shouldAutomaticallyHandleOnBackPressed(true)
            .build()
    }

    /**
     * Движок окна создаёт сама активность. Свой движок Flutter запускает с
     * точкой входа только из корневой библиотеки сборки
     * (getDartEntrypointLibraryUri при этом не учитывается): в сборке тестов
     * на эмуляторе корень — файл тестов, и окно оставалось без Dart.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        val app = context.applicationContext
        val g = group ?: FlutterEngineGroup(app).also { group = it }
        val entry = DartExecutor.DartEntrypoint(
            FlutterInjector.instance().flutterLoader().findAppBundlePath(),
            "package:ogneliss/main.dart",
            "composeWindowMain",
        )
        return g.createAndRunEngine(FlutterEngineGroup.Options(app).setDartEntrypoint(entry)).also {
            engine = it
            it.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() = Unit
                override fun onEngineWillDestroy() {
                    engineGone = true
                }
            })
        }
    }

    /** Наведение пера — не мышь: до Flutter не доходит (PenHover.kt). */
    override fun dispatchGenericMotionEvent(ev: MotionEvent): Boolean =
        PenHover.isPenHover(ev) || super.dispatchGenericMotionEvent(ev)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Собственные каналы, которые нужны редактору: адреса из контактов
        // телефона, открытие и просмотр вложений, часовой пояс, язык текста.
        // Фоновая работа, push, сеть, MDM, «Поделиться» и mailto — только у
        // главного движка: у них общее состояние на весь процесс.
        runCatching { DeviceContactsPlugin.register(messenger, this) }
        runCatching { FileOpenBridge.register(messenger, this) }
        runCatching { PdfRendererPlugin.register(messenger) }
        runCatching { TimeZoneBridge.register(this, messenger) }
        runCatching { PhoneFontPlugin.register(messenger, this) }
        runCatching { SpeechInput.register(messenger, this) }
        runCatching { TranslationBridge.register(messenger, this) }
        // Запрет снимков экрана и миниатюры в «Недавних» — для этого окна:
        // PIN-код приложения, ответ на письмо под грифом.
        MethodChannel(messenger, "ogneliss/secure_window").setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecure" -> {
                    val on = (call.arguments as? Boolean ?: false) || MainActivity.secureOn
                    runOnUiThread {
                        if (on) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(::onCall)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Что открыть: адрес редактора от главного движка; после выгрузки
            // процесса — черновик, который окно правило.
            "window.args" -> result.success(
                mapOf(
                    "args" to (intent.getStringExtra(EXTRA_ARGS) ?: ""),
                    "windowId" to windowId,
                    "restored" to restored,
                    "draftId" to draftId,
                    "accountId" to accountId,
                )
            )
            "window.title" -> {
                applyTitle(call.argument<String>("title") ?: "")
                result.success(null)
            }
            "window.draft" -> {
                val id = call.argument<String>("id")
                if (!id.isNullOrEmpty()) {
                    drafts.add(id)
                    draftId = id
                    accountId = call.argument<String>("accountId") ?: accountId
                }
                result.success(null)
            }
            // Свернуть: письмо остаётся в «Недавних», вперёд — список.
            "window.hide" -> result.success(showMain())
            // Письмо отправлено, сохранено или удалено — окно закрывается.
            "window.close" -> {
                showMain()
                finishAndRemoveTask()
                result.success(null)
            }
            else -> relay(call, result)
        }
    }

    /** Просьба окна — главному движку; ответ — обратно окну. */
    private fun relay(call: MethodCall, result: MethodChannel.Result) {
        val m = main
        if (m == null) {
            result.error("no_main", "main engine is not running", null)
            return
        }
        val args = HashMap<Any?, Any?>()
        (call.arguments as? Map<*, *>)?.let { args.putAll(it) }
        args["_window"] = windowId
        m.invokeMethod(call.method, args, object : MethodChannel.Result {
            override fun success(r: Any?) = result.success(r)
            override fun error(code: String, message: String?, details: Any?) = result.error(code, message, details)
            override fun notImplemented() = result.notImplemented()
        })
    }

    /** Задача списка — вперёд; списка нет (смахнули) — открыть приложение. */
    private fun showMain(): Boolean {
        val m = mainActivity?.get()
        if (m != null && !m.isFinishing && !m.isDestroyed && toFront(this, m.taskId)) return true
        return try {
            val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return false
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(launch)
            true
        } catch (e: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun applyTitle(title: String) {
        if (title.isEmpty()) return
        setTitle(title)
        try {
            setTaskDescription(
                if (Build.VERSION.SDK_INT >= 33) {
                    ActivityManager.TaskDescription.Builder().setLabel(title).build()
                } else {
                    ActivityManager.TaskDescription(title)
                }
            )
        } catch (e: Exception) {
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(STATE_WINDOW, windowId)
        draftId?.let { outState.putString(STATE_DRAFT, it) }
        accountId?.let { outState.putString(STATE_ACCOUNT, it) }
    }

    override fun onDestroy() {
        val finishing = isFinishing
        super.onDestroy()
        if (windows[windowId]?.get() === this) windows.remove(windowId)
        // Окно закрыто совсем (отправили, закрыли, смахнули из «Недавних»):
        // главный движок снимает отметку «правится» с его черновика и убирает
        // письмо из свёрнутых. Пересоздание окна системой — не закрытие.
        if (finishing) {
            runCatching { main?.invokeMethod("composeClosed", mapOf("_window" to windowId, "engineAlive" to !engineGone)) }
        }
        // Уничтожаем сами (createFlutterFragment) и не сразу
        // (19.12.2026, диагностика владельца: nubia, Android 15, HCPP —
        // «Приложение закрылось при отправке сообщения»): «Отправить» →
        // окно закрылось → через секунду SIGSEGV в потоке binder,
        // libflutter → vkDestroyRenderPass (драйвер Adreno). С HCPP кадры
        // окна уходят системе через SurfaceControl (Impeller,
        // AHBSwapchainImplVK::Present): колбэк «кадр показан» держит
        // последнюю картинку окна и приходит от системы чуть позже, в потоке
        // binder. Движок окна — один в своей группе, с ним уничтожается и
        // устройство Vulkan; картинка (её кэш render pass) освобождалась уже
        // после устройства. Те же 1–2 с после закрытия окна — и падение
        // 14.12 (HANDOFF 4.35). Пока движок жив, устройство на месте.
        engine?.let { e -> Handler(Looper.getMainLooper()).postDelayed({ runCatching { e.destroy() } }, ENGINE_LINGER_MS) }
        engine = null
    }
}

/** Сколько движок закрытого окна письма живёт после окна (onDestroy). */
private const val ENGINE_LINGER_MS = 10_000L

/** Фрагмент окна письма: движок переживает окно ([ComposeActivity.onDestroy]).
 *  Имя нужно системе: по нему она восстанавливает фрагмент. */
@Keep
class ComposeFragment : FlutterFragment() {
    override fun shouldDestroyEngineWithHost(): Boolean = false
}
