package com.ogneliss.mail

// Канал управления foreground-сервисом фоновой синхронизации из Dart.
// Интеграция в MainActivity: ForegroundSyncPlugin.register(messenger, this)

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

object ForegroundSyncPlugin {
    private const val CHANNEL = "ogneliss/foreground_sync"

    /** Канал главного движка — через него пульс доходит до Dart. */
    @Volatile
    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())

    /** Медленные замеры (getprop, причины завершения) — вне главного потока. */
    private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()

    /**
     * Передать пульс в Dart. [args] — опоздание будильника (lateMs, exact).
     * [done] вызывается, когда Dart ответил (или ответить не смог) — тогда
     * отпускаем блокировку сна. false — движка нет.
     */
    fun sendHeartbeat(args: Map<String, Any>?, done: () -> Unit): Boolean {
        val ch = channel ?: return false
        main.post {
            try {
                ch.invokeMethod("heartbeat", args, object : MethodChannel.Result {
                    override fun success(result: Any?) = done()
                    override fun error(code: String, message: String?, details: Any?) = done()
                    override fun notImplemented() = done()
                })
            } catch (e: Exception) {
                done()
            }
        }
        return true
    }

    /**
     * Dart движка приложения готов принимать проверки (2.7.16): вызвал
     * «ready», когда поставил обработчик. До этого — ждущие [whenReady].
     */
    @Volatile
    var dartReady = false
        private set
    private val waiting = mutableListOf<() -> Unit>()

    /**
     * Выполнить [action], когда Dart движка будет готов (сразу, если готов).
     * Не готов за [timeoutMs] — [fallback]. Только главный поток.
     */
    fun whenReady(timeoutMs: Long, action: () -> Unit, fallback: () -> Unit) {
        if (dartReady) {
            action()
            return
        }
        var fired = false
        val wrapped = {
            if (!fired) {
                fired = true
                action()
            }
        }
        waiting.add(wrapped)
        main.postDelayed({
            if (!fired) {
                fired = true
                waiting.remove(wrapped)
                fallback()
            }
        }, timeoutMs)
    }

    /**
     * Проверка почты в движке приложения (2.7.16, этап B4 разбора работы в
     * фоне): без задачи WorkManager — с Android 16 задачи рядом со службой
     * подчиняются квотам «корзины ожидания» и могут не стартовать, а служба
     * ждала их до 3,5 минут. [task] — имя задачи Dart (alarm_check,
     * push_wake). [done]: true — Dart проверил (текст — итог для журнала),
     * false — не смог (тогда задача). false сразу — Dart не готов.
     */
    fun requestCheck(task: String, done: (Boolean, String?) -> Unit): Boolean {
        val ch = channel ?: return false
        if (!dartReady) return false
        main.post {
            try {
                ch.invokeMethod("check", mapOf("task" to task), object : MethodChannel.Result {
                    override fun success(result: Any?) = done(result is String, result as? String)
                    override fun error(code: String, message: String?, details: Any?) = done(false, message)
                    override fun notImplemented() = done(false, null)
                })
            } catch (e: Exception) {
                done(false, e.javaClass.simpleName)
            }
        }
        return true
    }

    /**
     * Движок Flutter уничтожен (активность закрыта насовсем): Dart больше нет,
     * держать процесс и будить его незачем.
     */
    fun detach(context: Context) {
        channel = null
        dartReady = false
        try {
            SyncForegroundService.stop(context.applicationContext)
        } catch (e: Exception) {
        }
    }

    fun register(messenger: BinaryMessenger, context: Context) {
        val ch = MethodChannel(messenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "ping" -> result.success(true)
                // Dart поставил обработчик пульса и проверок (2.7.16).
                "ready" -> {
                    dartReady = true
                    val now = waiting.toList()
                    waiting.clear()
                    now.forEach { it() }
                    result.success(true)
                }
                // Задержка удержания из «Спец. возможностей» (1.6.46): карточка
                // письма открывается через 250 мс, но если человек выбрал
                // задержку длиннее — по ней.
                "longPressTimeout" -> result.success(android.view.ViewConfiguration.getLongPressTimeout())
                // «Время на выполнение действия» из специальных возможностей
                // (Android 10+): сколько держать «Вернуть». Не задано — 0.
                "actionTimeout" -> {
                    val am = context.getSystemService(android.content.Context.ACCESSIBILITY_SERVICE)
                        as? android.view.accessibility.AccessibilityManager
                    val ms = if (am != null && android.os.Build.VERSION.SDK_INT >= 29) {
                        am.getRecommendedTimeoutMillis(1, android.view.accessibility.AccessibilityManager.FLAG_CONTENT_CONTROLS)
                    } else {
                        0
                    }
                    result.success(if (ms > 1) ms else 0)
                }
                // Закрыта ли приложению сеть (1.6.43): свёрнутому приложению
                // без службы Android 16 / оболочка закрывают её — таймер
                // главного изолята тогда не стучится к серверу зря.
                "networkBlocked" -> result.success(BackgroundDiagnostics.networkBlocked(context))
                // Работает ли сервис на самом деле: запуск из фона Android 12+
                // может запретить, и сервис тихо останавливается (см. onStartCommand).
                "isRunning" -> result.success(SyncForegroundService.running)
                // Диагностика фоновой работы (BackgroundDiagnostics).
                // 1.6.9: не в главном потоке. С Flutter 3.29 главный поток
                // Android и поток интерфейса Flutter — один, а сбор вызывает
                // getprop (запуск процесса) до 13 раз: экран «Разрешения»
                // замирал при открытии.
                "diagnostics" -> {
                    val full = call.argument<Boolean>("full") ?: true
                    worker.execute {
                        try {
                            val m = BackgroundDiagnostics.collect(context, full)
                            main.post { result.success(m) }
                        } catch (e: Exception) {
                            main.post { result.error("DIAG_FAILED", e.message, null) }
                        }
                    }
                }
                "exitReasons" -> {
                    val since = (call.argument<Number>("since") ?: 0).toLong()
                    worker.execute {
                        val r = try {
                            BackgroundDiagnostics.exitReasons(context, since)
                        } catch (e: Exception) {
                            emptyList<Map<String, Any?>>()
                        }
                        main.post { result.success(r) }
                    }
                }
                // Могла ли ОС снять отложенные уведомления с прошлого
                // запуска (2.7.23, см. ScheduledAlive): если нет — при
                // запуске не перевыставлять все напоминания заново.
                "scheduledLost" -> {
                    worker.execute {
                        val m: Map<String, Any> = try {
                            ScheduledAlive.check(context)
                        } catch (e: Exception) {
                            mapOf("lost" to true, "why" to "ошибка: ${e.javaClass.simpleName}")
                        }
                        main.post { result.success(m) }
                    }
                }
                // Снять показанные уведомления о письмах одним вызовом
                // (2.7.23): плагин уведомлений на каждое снятие читает и
                // переписывает весь список запланированных напоминаний на
                // главном потоке, а писем в этом списке нет.
                "cancelShown" -> {
                    val items = call.arguments as? List<*> ?: emptyList<Any?>()
                    worker.execute {
                        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
                            as android.app.NotificationManager
                        var n = 0
                        for (item in items) {
                            val m = item as? Map<*, *> ?: continue
                            val id = (m["id"] as? Number)?.toInt() ?: continue
                            val tag = m["tag"] as? String
                            try {
                                if (tag == null) nm.cancel(id) else nm.cancel(tag, id)
                                n++
                            } catch (_: Exception) {
                            }
                        }
                        main.post { result.success(n) }
                    }
                }
                "openOemSettings" -> result.success(BackgroundDiagnostics.openOemSettings(context))
                "openAppDetails" -> result.success(BackgroundDiagnostics.openAppDetails(context))
                "start" -> {
                    try {
                        SyncForegroundService.start(context.applicationContext)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("START_FAILED", e.message, null)
                    }
                }
                "stop" -> {
                    try {
                        // Идёт проверка по просьбе службы — служба
                        // остановится сама по её окончании (2.7.16).
                        if (!SyncForegroundService.checkingNow) {
                            SyncForegroundService.stop(context.applicationContext)
                        }
                        // Служба больше не нужна (нет ящиков «Мгновенно») —
                        // будильник переходит в режим «без службы» по
                        // настройке Dart; фоновые проверки выключены —
                        // снимается (2.3.2: раньше снимался всегда).
                        SyncHeartbeat.applyStandby(context.applicationContext)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("STOP_FAILED", e.message, null)
                    }
                }
                // Будильник фоновой проверки (2.3.2): настройка изменилась
                // или приложение свернули — выставить заново по тому, что
                // записал Dart (BackgroundAlarm). При работающей службе её
                // пульс уже выставлен.
                "alarmLog" -> result.success(SyncHeartbeat.log(context.applicationContext))
                "alarm" -> {
                    try {
                        val app = context.applicationContext
                        if (!SyncForegroundService.running) SyncHeartbeat.applyStandby(app)
                        result.success(SyncHeartbeat.state(app))
                    } catch (e: Exception) {
                        result.error("ALARM_FAILED", e.message, null)
                    }
                }
                // Исключение из оптимизации батареи. Прямой запрос
                // (REQUEST_IGNORE_BATTERY_OPTIMIZATIONS) Google Play разрешает
                // лишь узкому кругу приложений — почты в нём нет. Поэтому
                // открываем системный список, где пользователь выбирает сам.
                "batteryUnrestricted" -> {
                    val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                    result.success(pm.isIgnoringBatteryOptimizations(context.packageName))
                }
                "openBatterySettings" -> {
                    try {
                        val i = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        context.startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        // Списка «Оптимизация батареи» нет в части оболочек
                        // (1.12.x, аудит устройств) — кнопка ничего не
                        // открывала. Тогда сведения о приложении: там на
                        // Android 12+ «Батарея → Без ограничений».
                        if (BackgroundDiagnostics.openAppDetails(context)) {
                            result.success(true)
                        } else {
                            result.error("OPEN_FAILED", e.message, null)
                        }
                    }
                }
                // Все уведомления приложения (1.6.44): там включают выключенную
                // категорию «Почта» — без неё о письмах телефон молчит.
                "openAppNotificationSettings" -> {
                    try {
                        val i = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                .setData(android.net.Uri.parse("package:" + context.packageName))
                        }
                        context.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_FAILED", e.message, null)
                    }
                }
                // Настройки канала уведомления фоновой работы: выключив его,
                // пользователь убирает строку из шторки, а сервис работает
                // дальше (Android 13+ показывает его в «Активных приложениях»).
                "openNotificationSettings" -> {
                    try {
                        val i = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                                .putExtra(Settings.EXTRA_CHANNEL_ID, SyncForegroundService.CHANNEL_ID)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                .setData(android.net.Uri.parse("package:" + context.packageName))
                        }
                        context.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
