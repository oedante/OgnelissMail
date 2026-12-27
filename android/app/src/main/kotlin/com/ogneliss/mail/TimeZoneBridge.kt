package com.ogneliss.mail

import android.content.Context
import android.text.format.DateFormat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

/**
 * Пояс устройства по имени (Asia/Yekaterinburg), 1.6.2. Dart знает только
 * смещение и сокращение («+05»): по одному смещению Exchange выбирал первый
 * пояс из списка — «Ашхабад, Ташкент» вместо «Екатеринбург» (13.10.2026).
 *
 * Здесь же — формат времени телефона, 24 часа или 12 (27.12.2026): Flutter
 * узнаёт о его смене только при новом запуске окна (ClockFormat в Dart).
 */
object TimeZoneBridge {
    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, "ogneliss/time_zone").setMethodCallHandler { call, result ->
            when (call.method) {
                "id" -> result.success(TimeZone.getDefault().id)
                "clock24" -> result.success(DateFormat.is24HourFormat(app))
                else -> result.notImplemented()
            }
        }
    }
}
