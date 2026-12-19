package com.ogneliss.mail

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build

/**
 * Могла ли ОС снять отложенные уведомления приложения с прошлого запуска
 * (2.7.23, журнал владельца 17.12.2026).
 *
 * При каждом запуске приложение перевыставляло все напоминания о встречах
 * (их бывает 40+): после «Остановить» в настройках телефона система снимает
 * будильники приложения. Но обычный выход — смахивание из недавних —
 * будильники не трогает, а каждая постановка у плагина уведомлений — работа
 * на главном потоке (на Android он же поток интерфейса): первые секунды
 * после запуска шли с рывками.
 *
 * Смотрим, как завершился прошлый процесс приложения:
 * - смахивание из недавних («remove task»), нехватка памяти, сбой, ANR,
 *   заморозка — будильники на месте;
 * - «Остановить», остановка из диспетчера задач, обновление, разрешения,
 *   «оптимизатор» производителя (other/signaled — может быть та же
 *   остановка), записи нет — считаем, что сняты.
 * На Android 15+ ещё и прямой признак системы: процесс запущен после
 * остановки (ApplicationStartInfo.wasForceStopped).
 * Перезагрузку приложение узнаёт отдельно (по времени работы системы).
 */
object ScheduledAlive {
    /** «lost» — могли снять; «why» — для журнала. */
    fun check(context: Context): Map<String, Any> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return mapOf("lost" to true, "why" to "Android до 11")
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            try {
                val start = am.getHistoricalProcessStartReasons(1).firstOrNull()
                if (start != null && start.wasForceStopped()) return mapOf("lost" to true, "why" to "запуск после остановки")
            } catch (e: Exception) {
            }
        }
        val exit = am.getHistoricalProcessExitReasons(context.packageName, 0, 8)
            .firstOrNull { it.processName == context.packageName }
            ?: return mapOf("lost" to true, "why" to "нет записи о завершении")
        val desc = exit.description ?: ""
        val kept = when (exit.reason) {
            ApplicationExitInfo.REASON_USER_REQUESTED -> desc.contains("remove task", ignoreCase = true)
            ApplicationExitInfo.REASON_LOW_MEMORY,
            ApplicationExitInfo.REASON_CRASH,
            ApplicationExitInfo.REASON_CRASH_NATIVE,
            ApplicationExitInfo.REASON_ANR,
            ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE,
            ApplicationExitInfo.REASON_EXIT_SELF,
            14 -> true // REASON_FREEZER (Android 14)
            else -> false
        }
        return mapOf("lost" to !kept, "why" to "завершение: ${exit.reason}${if (desc.isNotEmpty()) " ($desc)" else ""}")
    }
}
