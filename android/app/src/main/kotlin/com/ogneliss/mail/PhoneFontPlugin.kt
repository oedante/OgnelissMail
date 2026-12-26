package com.ogneliss.mail

// Шрифт, выбранный в настройках телефона (канал 'ogneliss/phone_font',
// Dart: lib/core/theme/ui_font_loader.dart; 26.12.2026, просьба на форуме).
//
// Flutter знает только шрифты из списка системы: на Samsung, Xiaomi и других
// выбранный в «Экране» шрифт приложению не достаётся — «Системный» выглядел
// как Roboto. Android 12+ говорит, каким шрифтом рисует текст обычного поля
// (TextRunShaper), и отдаёт его файл — Dart загружает его для интерфейса.
// Файл не сохраняется и никуда не передаётся.
//
//  read → список файлов шрифта (обычный, средний, полужирный; у
//         переменного — один файл) или null: Android до 12, шрифт — Roboto,
//         прочитать не удалось.

import android.content.Context
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.text.TextRunShaper
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

object PhoneFontPlugin {
    private const val CHANNEL = "ogneliss/phone_font"

    // Шрифты с иероглифами весят до 20 МБ; больше — не читаем.
    private const val MAX_BYTES = 32 * 1024 * 1024
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger, context: Context) {
        val app = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when {
                call.method != "read" -> result.notImplemented()
                Build.VERSION.SDK_INT < Build.VERSION_CODES.S -> result.success(null)
                else -> {
                    // Поле создаётся на главном потоке: оболочки подменяют
                    // шрифт именно в нём.
                    val paint = runCatching { Paint(TextView(app).paint) }.getOrDefault(Paint())
                    worker.execute {
                        val fonts = runCatching { read(paint) }.getOrNull()
                        main.post { result.success(fonts) }
                    }
                }
            }
        }
    }

    private fun read(base: Paint): List<ByteArray>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        val out = ArrayList<ByteArray>()
        val seen = HashSet<Int>()
        var total = 0
        for (weight in intArrayOf(400, 500, 700)) {
            val paint = Paint(base)
            paint.typeface = Typeface.create(base.typeface ?: Typeface.DEFAULT, weight, false)
            val glyphs = TextRunShaper.shapeTextRun("Aa", 0, 2, 0, 2, 0f, 0f, false, paint)
            if (glyphs.glyphCount() == 0) continue
            val font = glyphs.getFont(0)
            // Roboto системы у Flutter уже есть.
            if (weight == 400 && font.file?.path?.startsWith("/system/fonts/Roboto") == true) return null
            // Файл с несколькими шрифтами: Flutter взял бы первый, а не этот.
            if (font.ttcIndex != 0 || !seen.add(font.sourceIdentifier)) continue
            val buffer = font.buffer.duplicate()
            buffer.rewind()
            total += buffer.remaining()
            if (buffer.remaining() == 0 || total > MAX_BYTES) break
            val bytes = ByteArray(buffer.remaining())
            buffer.get(bytes)
            out.add(bytes)
        }
        return out.ifEmpty { null }
    }
}
