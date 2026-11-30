package com.ogneliss.mail

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import dev.fluttercommunity.workmanager.BackgroundWorker
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

/**
 * Очереди виджетов Android — окно «Создать» (встреча, задача), «Прочитано»
 * и «В архив» в «Почте», «Выполнено» у задач (30.11.2026).
 *
 * Виджет кладёт запрос в SharedPreferences и зовёт [kick]:
 *  · приложение в процессе (движок ENGINE_ID) — вызов канала ogneliss/widget,
 *    но уже после текущего сообщения главного потока: окно виджета успевает
 *    закрыться, приложение разбирает очередь (quick_create_service.dart,
 *    widget_mail_actions.dart);
 *  · приложения нет — разовая задача WorkManager «widget_queue» плагина
 *    workmanager: её выполняет тот же callbackDispatcher
 *    (background_service.dart), что и плановые проверки, но только разбор
 *    очередей, без проверки почты.
 *
 * Раньше без приложения виджет запускал весь его движок
 * (MainActivity.ensureEngine) прямо из окна «Создать» или приёмника нажатия.
 * С Flutter 3.29 Dart всех движков работает в главном потоке Android, и
 * невидимый запуск всего приложения (база, ящики, служба синхронизации,
 * push) занимал этот поток: жалоба 30.11.2026 — «при добавлении задачи или
 * встречи с виджета приложение виснет начисто, войти можно только через пару
 * минут» (журнал: процесс держали только фоновые проверки, движок приложения
 * после «Создать» не записал ни строки, человек остановил приложение в
 * настройках). Фоновая задача WorkManager — короткий проверенный путь,
 * которым каждые 15 минут работают плановые проверки.
 */
object WidgetQueue {
    /** Имя задачи для callbackDispatcher (_TaskNames.widgetQueue в Dart). */
    private const val TASK = "widget_queue"

    /** Уникальное имя работы: нажатия подряд — один разбор. */
    private const val WORK = "ogneliss_widget_queue"

    private val main = Handler(Looper.getMainLooper())

    /** [method] — «create» (окно «Создать») или «mailAction» (действия в строках). */
    fun kick(context: Context, method: String) {
        val engine = FlutterEngineCache.getInstance().get(MainActivity.ENGINE_ID)
        if (engine != null) {
            main.post {
                runCatching {
                    MethodChannel(engine.dartExecutor.binaryMessenger, "ogneliss/widget").invokeMethod(method, null)
                }
            }
            return
        }
        runCatching { enqueue(context.applicationContext) }
    }

    private fun enqueue(context: Context) {
        val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
            .setInputData(Data.Builder().putString(BackgroundWorker.DART_TASK_KEY, TASK).build())
            // Встреча и задача создаются на сервере ящика; без сети запрос
            // ждёт в очереди (встреча уже видна в виджете предварительно).
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
        // Срочная (Android 12+): сразу, а не по «корзине» приложения; квота
        // кончилась — как обычная. До Android 12 срочная задача идёт через
        // службу переднего плана, а фоновый обработчик плагина её не
        // поддерживает (как у сигнала сервера, PushWakeFcm.wake).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            request.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
        }
        // KEEP: разбор уже ждёт или идёт — он заберёт и это нажатие (Dart
        // повторяет разбор, пока в очереди появляется новое).
        WorkManager.getInstance(context).enqueueUniqueWork(WORK, ExistingWorkPolicy.KEEP, request.build())
    }
}
