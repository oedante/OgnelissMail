package com.ogneliss.mail

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.format.DateFormat
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.GregorianCalendar
import java.util.Locale

/*
 * Виджеты на рабочем столе: «Мой день», «Почта», «Непрочитанные» (1×1),
 * «Календарь», «Заметки», «Задачи».
 *
 * Данные готовит приложение (lib/services/home_widget_service.dart) и пишет
 * JSON в SharedPreferences Flutter (ключи flutter.widget_*): переведённые
 * подписи, встречи, задачи, письма, заметки. Виджет сам прячет прошедшее и
 * считает даты — между обновлениями (система будит раз в 30 минут) он не
 * устаревает.
 *
 * Сетка (переработка 10.10.2026, замечание «элементы очень близко, нет
 * сеток, всё в кучу»): поля 14 dp, шапка 40 dp, отступ 10 dp, карточка
 * 16 dp со строками не ниже 44 dp и разделителями, колонка времени 52 dp.
 * Строки добавляются кодом (RemoteViews.addView) ровно столько, сколько
 * помещается по высоте виджета, остальное — «ещё N». Размеры — в стилях
 * Widget* (values/styles.xml), здесь — только расчёт высоты.
 */

/** Общее для виджетов: данные, размеры, строки. */
internal object WidgetUi {
    private const val FLUTTER = "FlutterSharedPreferences"
    private const val STATE = "ogneliss_widgets"

    // Высоты сетки, dp (совпадают со стилями Widget*).
    const val PAD = 14 * 2
    const val HEADER = 40
    const val GAP = 10
    const val CARD_PAD = 8
    const val FOOTER = 24
    const val MORE = 32

    fun json(context: Context, key: String): JSONObject? =
        context.getSharedPreferences(FLUTTER, Context.MODE_PRIVATE).getString(key, null)
            ?.let { runCatching { JSONObject(it) }.getOrNull() }

    fun state(context: Context) = context.getSharedPreferences(STATE, Context.MODE_PRIVATE)

    /**
     * Убрать отмеченную задачу из данных виджета: из «items» и из разделов
     * «cols» (2.7.23: «Мой день» рисуется разделами, и задача оставалась
     * в «Предстоит» до перерисовки из приложения). true — что-то убрано.
     */
    fun dropTask(json: JSONObject, taskId: String, acc: String): Boolean {
        fun strip(items: JSONArray?): JSONArray? {
            if (items == null) return null
            val left = JSONArray()
            var removed = false
            for (i in 0 until items.length()) {
                val it = items.optJSONObject(i) ?: continue
                if (it.optString("k") == "t" && it.optString("id") == taskId && it.optString("acc") == acc) removed = true
                else left.put(it)
            }
            return if (removed) left else null
        }
        var removed = false
        strip(json.optJSONArray("items"))?.let { json.put("items", it); removed = true }
        val cols = json.optJSONArray("cols")
        for (c in 0 until (cols?.length() ?: 0)) {
            val col = cols?.optJSONObject(c) ?: continue
            strip(col.optJSONArray("items"))?.let { col.put("items", it); removed = true }
        }
        return removed
    }

    /**
     * Фон виджетов (1.6.49, настройка приложения «Фон виджетов»): 0 — обычный,
     * 1 — полупрозрачный (видны обои), 2 — без фона (текст прямо на обоях:
     * для однотонных обоев; цвет текста — по теме телефона). [cards] —
     * карточки со строками внутри виджета.
     */
    fun background(context: Context, v: RemoteViews, root: Int, vararg cards: Int) {
        val mode = runCatching {
            context.getSharedPreferences(FLUTTER, Context.MODE_PRIVATE).getLong("flutter.widget_bg", 0L).toInt()
        }.getOrDefault(0)
        when (mode) {
            1 -> {
                v.setInt(root, "setBackgroundResource", WidgetUi.drawable(context, R.drawable.widget_bg_soft))
                for (c in cards) v.setInt(c, "setBackgroundResource", WidgetUi.drawable(context, R.drawable.widget_card_bg_soft))
            }
            2 -> {
                v.setInt(root, "setBackgroundResource", 0)
                for (c in cards) v.setInt(c, "setBackgroundResource", 0)
            }
        }
    }

    fun locale(json: JSONObject?): Locale {
        val lang = json?.optString("lang").orEmpty()
        return if (lang.isNotEmpty()) Locale.forLanguageTag(lang) else Locale.getDefault()
    }

    /**
     * Высота виджета в dp для ориентации [land] рабочего стола: в портрете —
     * наибольшая, в альбоме — наименьшая (так их сообщает лаунчер).
     *
     * Раньше ориентация бралась у приложения в момент обновления, а виджет
     * получал один вид на обе: обновился, пока телефон лежал боком, — и в
     * портрете оставался низкий «альбомный» вид без «+ Встреча»/«+ Задача» и
     * карточки на сегодня (жалоба 30.11.2026). Теперь виджет получает оба
     * вида сразу ([OgnelissWidget.draw]), лаунчер берёт свой.
     */
    fun heightDp(manager: AppWidgetManager, id: Int, fallback: Int, land: Boolean): Int {
        val o: Bundle = manager.getAppWidgetOptions(id) ?: return fallback
        val h = o.getInt(
            if (land) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
        )
        return if (h > 0) h else fallback
    }

    /** Ширина виджета в dp: в портрете — наименьшая, в альбоме — наибольшая. */
    fun widthDp(manager: AppWidgetManager, id: Int, fallback: Int, land: Boolean): Int {
        val o: Bundle = manager.getAppWidgetOptions(id) ?: return fallback
        val w = o.getInt(
            if (land) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH
        )
        return if (w > 0) w else fallback
    }

    /** Сколько строк высотой [rowDp] помещается в [availableDp] (не меньше одной). */
    fun fit(availableDp: Int, rowDp: Int, max: Int = 20): Int = (availableDp / rowDp).coerceIn(1, max)

    fun timeFormat(context: Context, locale: Locale) =
        SimpleDateFormat(if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm a", locale)

    fun cap(s: String, locale: Locale) = s.replaceFirstChar { if (it.isLowerCase()) it.titlecase(locale) else it.toString() }

    /** Текст или скрыть, если пусто. */
    fun text(v: RemoteViews, id: Int, s: CharSequence?) {
        if (s.isNullOrEmpty()) {
            v.setViewVisibility(id, View.GONE)
        } else {
            v.setTextViewText(id, s)
            v.setViewVisibility(id, View.VISIBLE)
        }
    }

    /**
     * Дата и погода строкой под названием. [weather] — «🌫 −16° Город  ·
     * 🌤 6° Город» (HomeWidgetService.weatherLine): вместо эмодзи — свой
     * значок (27.12.2026: «туман» на Android — картинка с белым фоном).
     */
    fun weather(context: Context, v: RemoteViews, sub: Int, date: String, weather: String) {
        text(v, sub, date)
        val parts = weather.split("  ·  ").map { it.trim() }.filter { it.isNotEmpty() }
        val slots = listOf(R.id.wx_icon1 to R.id.wx_text1, R.id.wx_icon2 to R.id.wx_text2)
        slots.forEachIndexed { i, (icon, label) ->
            val part = parts.getOrNull(i).orEmpty()
            val sign = part.substringBefore(' ')
            val res = weatherIcons[sign]
            text(v, label, if (res == null) part else part.substringAfter(' '))
            if (res == null) {
                v.setViewVisibility(icon, View.GONE)
            } else {
                v.setImageViewResource(icon, drawable(context, res))
                // TalkBack читает название эмодзи: «туман».
                v.setContentDescription(icon, sign)
                v.setViewVisibility(icon, View.VISIBLE)
            }
        }
        v.setViewVisibility(R.id.wx_row, if (date.isEmpty() && parts.isEmpty()) View.GONE else View.VISIBLE)
    }

    /** Карточки городов над календарём: 64 dp и отступ. */
    const val WEATHER = 72
    private const val WEATHER_CARD = 64

    /**
     * Города с погодой ([cards] — «wx» из HomeWidgetService.weatherCards): время
     * города идёт само (TextClock с его поясом); пояс неизвестен — без времени.
     * Фоном — пейзаж по погоде, как у полосы «Моего дня» (02.01.2027).
     * [widthDp] — ширина всего ряда карточек.
     */
    fun weatherCards(context: Context, v: RemoteViews, id: Int, cards: JSONArray?, widthDp: Int) {
        v.setViewVisibility(R.id.cal_wx, if (cards == null) View.GONE else View.VISIBLE)
        if (cards == null) return
        val card = intArrayOf(R.id.wx_card1, R.id.wx_card2)
        val sky = intArrayOf(R.id.wx_sky1, R.id.wx_sky2)
        val city = intArrayOf(R.id.wx_city1, R.id.wx_city2)
        val clock = intArrayOf(R.id.wx_clock1, R.id.wx_clock2)
        val temp = intArrayOf(R.id.wx_temp1, R.id.wx_temp2)
        val cardDp = if (cards.length() > 1) (widthDp - 8) / 2 else widthDp
        for (i in card.indices) {
            val c = cards.optJSONObject(i)
            v.setViewVisibility(card[i], if (c == null) View.GONE else View.VISIBLE)
            if (c == null) continue
            text(v, city[i], c.optString("n"))
            v.setTextViewText(temp[i], c.optString("t"))
            val zone = c.optString("z")
            v.setViewVisibility(clock[i], if (zone.isEmpty()) View.GONE else View.VISIBLE)
            if (zone.isNotEmpty()) v.setString(clock[i], "setTimeZone", zone)
            val clockText = if (zone.isEmpty()) "" else if (DateFormat.is24HourFormat(context)) "00:00" else "00:00 AM"
            val picture = runCatching {
                skyCard(context, skies[c.optString("sky")], cardDp, c.optString("n"), clockText, c.optString("t"))
            }.getOrNull()
            if (picture != null) v.setImageViewBitmap(sky[i], picture)
            v.setViewVisibility(sky[i], if (picture == null) View.INVISIBLE else View.VISIBLE)
            // На пейзаже текст белый; картинки нет — цвета обычной карточки.
            // Задаются каждый раз: лаунчер обновляет прежний вид, а не новый.
            for ((view, usual) in listOf(
                city[i] to R.color.widget_sub, clock[i] to R.color.widget_text, temp[i] to R.color.widget_text)) {
                if (picture != null) v.setTextColor(view, Color.WHITE) else textColor(context, v, view, usual)
            }
            // TalkBack читает название эмодзи: «туман».
            v.setContentDescription(sky[i], c.optString("e"))
            v.setOnClickPendingIntent(card[i], WidgetBridge.open(context, "myday", req(id, 30, i)))
        }
    }

    /**
     * Пейзаж [res] карточкой шириной [widthDp]: правая часть картинки,
     * скруглённые углы и затемнение под текстом до его конца — то же, что у
     * полосы «Моего дня» (WeatherShade в weather_look.dart). Скругление —
     * в самой картинке: обрезать по форме виджеты умеют только с Android 12.
     * Погода неизвестна — ровный фон.
     */
    private fun skyCard(context: Context, res: Int?, widthDp: Int, city: String, clock: String, temp: String): Bitmap {
        val metrics = context.resources.displayMetrics
        // Не крупнее самой картинки: лишние точки — только память лаунчера.
        val scale = minOf(metrics.density, 540f / widthDp.coerceAtLeast(1), 3f)
        val w = (widthDp * scale).toInt().coerceAtLeast(1)
        val h = (WEATHER_CARD * scale).toInt().coerceAtLeast(1)
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val rtl = context.resources.configuration.layoutDirection == View.LAYOUT_DIRECTION_RTL
        if (rtl) canvas.scale(-1f, 1f, w / 2f, 0f)
        val card = RectF(0f, 0f, w.toFloat(), h.toFloat())
        val radius = 16 * scale
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val photo = res?.let {
            BitmapFactory.decodeResource(context.resources, it, BitmapFactory.Options().apply { inScaled = false })
        }
        if (photo == null) {
            paint.color = 0xFF18584F.toInt()
            canvas.drawRoundRect(card, radius, radius, paint)
            return out
        }
        // Во всю карточку; лишнее уходит слева, по высоте — поровну.
        val k = maxOf(card.width() / photo.width, card.height() / photo.height)
        paint.shader = BitmapShader(photo, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
            setLocalMatrix(Matrix().apply {
                setScale(k, k)
                postTranslate(card.width() - photo.width * k, (card.height() - photo.height * k) / 2)
            })
        }
        canvas.drawRoundRect(card, radius, radius, paint)

        fun wide(text: String, sp: Float, bold: Boolean = false): Float {
            paint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, metrics)
            paint.typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
            return paint.measureText(text) / metrics.density
        }
        val line = (if (clock.isEmpty()) 0f else wide(clock, 18f, true) + 8) + wide(temp, 15f)
        val end = ((12 + maxOf(wide(city, 12f), line) + 6) / widthDp).coerceIn(0.45f, 1f)
        val clear = minOf(1f, end + 0.26f)
        // Текст почти во всю ширину — до прозрачного не доходит.
        val rest = if (clear < end + 0.26f) 0.68f * (1 - (clear - end) / 0.26f) else 0.06f
        fun tone(alpha: Float) = Color.argb((alpha * 255).toInt(), 6, 34, 46)
        paint.shader = LinearGradient(
            0f, 0f, card.width(), 0f,
            intArrayOf(tone(0.86f), tone(0.78f), tone(0.68f), tone(rest), tone(if (rest == 0.06f) 0f else rest)),
            floatArrayOf(0f, end * 0.6f, end, clear, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRoundRect(card, radius, radius, paint)
        return out
    }

    private val skies = mapOf(
        "clear_day" to R.drawable.widget_sky_clear_day,
        "clear_night" to R.drawable.widget_sky_clear_night,
        "clear_cold_day" to R.drawable.widget_sky_clear_cold_day,
        "clear_cold_night" to R.drawable.widget_sky_clear_cold_night,
        "fair_day" to R.drawable.widget_sky_fair_day,
        "fair_night" to R.drawable.widget_sky_fair_night,
        "fair_cold_day" to R.drawable.widget_sky_fair_cold_day,
        "fair_cold_night" to R.drawable.widget_sky_fair_cold_night,
        "partly_cloudy_day" to R.drawable.widget_sky_partly_cloudy_day,
        "partly_cloudy_night" to R.drawable.widget_sky_partly_cloudy_night,
        "partly_cloudy_cold_day" to R.drawable.widget_sky_partly_cloudy_cold_day,
        "partly_cloudy_cold_night" to R.drawable.widget_sky_partly_cloudy_cold_night,
        "cloudy_day" to R.drawable.widget_sky_cloudy_day,
        "cloudy_night" to R.drawable.widget_sky_cloudy_night,
        "cloudy_cold_day" to R.drawable.widget_sky_cloudy_cold_day,
        "cloudy_cold_night" to R.drawable.widget_sky_cloudy_cold_night,
        "fog_day" to R.drawable.widget_sky_fog_day,
        "fog_night" to R.drawable.widget_sky_fog_night,
        "light_rain_day" to R.drawable.widget_sky_light_rain_day,
        "light_rain_night" to R.drawable.widget_sky_light_rain_night,
        "rain_day" to R.drawable.widget_sky_rain_day,
        "rain_night" to R.drawable.widget_sky_rain_night,
        "heavy_rain_day" to R.drawable.widget_sky_heavy_rain_day,
        "heavy_rain_night" to R.drawable.widget_sky_heavy_rain_night,
        "thunder_day" to R.drawable.widget_sky_thunder_day,
        "thunder_night" to R.drawable.widget_sky_thunder_night,
        "sleet_day" to R.drawable.widget_sky_sleet_day,
        "sleet_night" to R.drawable.widget_sky_sleet_night,
        "snow_day" to R.drawable.widget_sky_snow_day,
        "snow_night" to R.drawable.widget_sky_snow_night,
    )

    private val weatherIcons = mapOf(
        "☀" to R.drawable.widget_wx_sun,
        "🌙" to R.drawable.widget_wx_moon,
        "🌤" to R.drawable.widget_wx_partly,
        "⛅" to R.drawable.widget_wx_partly,
        "☁" to R.drawable.widget_wx_cloud,
        "🌫" to R.drawable.widget_wx_fog,
        "🌦" to R.drawable.widget_wx_shower,
        "🌧" to R.drawable.widget_wx_rain,
        "🌨" to R.drawable.widget_wx_sleet,
        "❄" to R.drawable.widget_wx_snow,
        "⛈" to R.drawable.widget_wx_thunder,
    )

    /** Цвет текста из ресурса: на Android 12+ цвет берётся при показе (тема меняется — меняется и он). */
    fun textColor(context: Context, v: RemoteViews, id: Int, res0: Int) {
        val res = color(context, res0)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            v.setColor(id, "setTextColor", res)
        } else {
            v.setTextColor(id, context.getColor(res))
        }
    }

    /**
     * Тема виджетов (1.7.0, настройка «Тема виджетов»): 0 — как у телефона,
     * 1 — светлая, 2 — тёмная. Лаунчер берёт цвета ресурсов по теме
     * ТЕЛЕФОНА, поэтому для светлой и тёмной у каждой разметки, фона и цвета
     * есть свой вариант (_lt / _dk, tool/dev/widget_themes.py) — здесь
     * выбирается нужный.
     */
    fun theme(context: Context): Int = runCatching {
        context.getSharedPreferences(FLUTTER, Context.MODE_PRIVATE).getLong("flutter.widget_theme", 0L).toInt()
    }.getOrDefault(0)

    private fun pick(context: Context, table: Map<Int, Pair<Int, Int>>, res: Int): Int =
        when (theme(context)) {
            1 -> table[res]?.first ?: res
            2 -> table[res]?.second ?: res
            else -> res
        }

    fun layout(context: Context, res: Int): Int = pick(context, WidgetThemeRes.layouts, res)
    fun color(context: Context, res: Int): Int = pick(context, WidgetThemeRes.colors, res)
    fun drawable(context: Context, res: Int): Int = pick(context, WidgetThemeRes.drawables, res)

    fun divider(context: Context) = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_divider))

    fun note(context: Context, text: CharSequence): RemoteViews =
        RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_row_more)).apply { setTextViewText(R.id.row_text, text) }

    /**
     * Строка встречи/задачи (widget_row_event). [color] — цвет ящика; [bar] —
     * готовая метка. [allDay] — встреча на весь день: в колонке времени
     * значок, а подпись («Весь день») — для TalkBack (1.10.2: надпись в
     * 52 dp обрезалась до «Весь де…»).
     */
    fun eventRow(
        context: Context, time: String, end: String?, title: String, sub: String?,
        color: Int? = null, bar: Int = 0, faded: Boolean = false, allDay: String? = null,
    ): RemoteViews {
        val v = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_row_event))
        if (allDay != null) {
            v.setViewVisibility(R.id.ev_time, View.GONE)
            v.setViewVisibility(R.id.ev_allday, View.VISIBLE)
            v.setImageViewResource(R.id.ev_allday, drawable(context, R.drawable.widget_ic_allday))
            v.setContentDescription(R.id.ev_allday, allDay)
        } else {
            v.setTextViewText(R.id.ev_time, time)
            // «10:30 AM» шире «10:30»: в колонку 52dp входит только помельче.
            if (time.length > 6) v.setTextViewTextSize(R.id.ev_time, android.util.TypedValue.COMPLEX_UNIT_DIP, 11f)
        }
        text(v, R.id.ev_end, end)
        v.setTextViewText(R.id.ev_title, title)
        text(v, R.id.ev_sub, sub)
        when {
            color != null -> v.setInt(R.id.ev_bar, "setColorFilter", color)
            bar != 0 -> v.setImageViewResource(R.id.ev_bar, drawable(context, bar))
            else -> v.setViewVisibility(R.id.ev_bar, View.INVISIBLE)
        }
        // Закончившееся — приглушённым цветом (прозрачность в виджетах
        // поддерживают не все версии Android).
        if (faded) {
            textColor(context, v, R.id.ev_title, R.color.widget_muted)
            textColor(context, v, R.id.ev_time, R.color.widget_muted)
        }
        return v
    }

    fun startOfDay(ms: Long): Long {
        val c = Calendar.getInstance()
        c.timeInMillis = ms
        c.set(Calendar.HOUR_OF_DAY, 0)
        c.set(Calendar.MINUTE, 0)
        c.set(Calendar.SECOND, 0)
        c.set(Calendar.MILLISECOND, 0)
        return c.timeInMillis
    }

    fun addDays(dayStart: Long, n: Int): Long {
        val c = Calendar.getInstance()
        c.timeInMillis = dayStart
        c.add(Calendar.DAY_OF_YEAR, n)
        return c.timeInMillis
    }

    /**
     * «Мой день» разделами сверху вниз (21.11.2026, просьба владельца:
     * «вертикальными полосами плохо смотрится, лучше горизонтально, как в
     * почте»): «ПРЕДСТОИТ · 2», под ним дела строками (время · метка ·
     * название и подпись), затем «В РАБОТЕ» и «ГОТОВО». Пустые разделы не
     * показываются; что не поместилось — «ещё N». [done] — галочка
     * «Выполнено» у задачи (виджет «Мой день»).
     */
    fun fillSections(
        context: Context, v: RemoteViews, list0: Int, json: JSONObject, availableDp: Int,
        list2: Int = 0, availableDp2: Int = 0,
        done: ((JSONObject) -> PendingIntent)? = null,
    ): Boolean {
        // [list2] — вторая колонка широкого виджета (30.11.2026): разделы, не
        // поместившиеся в первую, идут в неё. true — во второй что-то есть.
        var list = list0
        var second = false
        v.removeAllViews(list)
        val now = System.currentTimeMillis()
        val cols = json.optJSONArray("cols")
        val sections = mutableListOf<Pair<String, List<JSONObject>>>()
        for (c in 0 until (cols?.length() ?: 0)) {
            val col = cols?.optJSONObject(c) ?: continue
            val items = mutableListOf<JSONObject>()
            col.optJSONArray("items")?.let { arr ->
                for (i in 0 until arr.length()) {
                    val item = arr.optJSONObject(i) ?: continue
                    // «Предстоит»: закончившееся по времени не показываем.
                    val end = item.optLong("end", 0)
                    if (c == 0 && end in 1..now) continue
                    items.add(item)
                }
            }
            sections.add(col.optString("title") to items)
        }
        if (sections.all { it.second.isEmpty() }) {
            v.addView(list, note(context, json.optString("empty").ifEmpty { context.getString(R.string.widget_open_app) }))
            return false
        }
        var left = availableDp
        for ((index, section) in sections.withIndex()) {
            val (title, items) = section
            if (items.isEmpty()) continue
            if (left < 26 + 44) {
                if (list2 == 0 || second) break
                list = list2
                second = true
                left = availableDp2
                if (left < 26 + 44) break
            }
            val head = RemoteViews(context.packageName, layout(context, R.layout.widget_row_day))
            head.setTextViewText(R.id.row_text, "$title · ${items.size}")
            v.addView(list, head)
            left -= 26
            val fit = (left / 46).coerceAtLeast(1)
            val shown = if (items.size > fit) (fit - 1).coerceAtLeast(1) else items.size
            for (i in 0 until shown) {
                val item = items[i]
                val kind = item.optString("k")
                val time = item.optString("t")
                val row = eventRow(
                    context, time, null, item.optString("s"), item.optString("sub").ifEmpty { null },
                    bar = if (kind == "t") R.drawable.widget_bar_task else R.drawable.widget_bar_accent,
                    faded = index == 2,
                    allDay = if (item.optInt("a") == 1) time else null,
                )
                if (time.isEmpty()) row.setViewVisibility(R.id.ev_time, View.GONE)
                if (done != null && index == 0 && kind == "t" && item.optString("id").isNotEmpty() &&
                    item.optString("acc").isNotEmpty()) {
                    row.setViewVisibility(R.id.ev_done, View.VISIBLE)
                    row.setImageViewResource(R.id.ev_done, drawable(context, R.drawable.widget_ic_done))
                    row.setContentDescription(R.id.ev_done, json.optString("done"))
                    row.setOnClickPendingIntent(R.id.ev_done, done(item))
                }
                v.addView(list, row)
                left -= 46
            }
            if (items.size > shown) {
                v.addView(list, note(context, json.optString("more").ifEmpty { "+{n}" }
                    .replace("{n}", (items.size - shown).toString())))
                left -= 30
            }
        }
        return second
    }

    /** Код запроса PendingIntent, уникальный для экземпляра виджета и элемента. */
    fun req(widgetId: Int, base: Int, k: Int) = 100_000 + (widgetId % 1000) * 200 + base + k
}

/** Общий каркас: перерисовка по расписанию системы, при смене размера и из приложения. */
abstract class OgnelissWidget : AppWidgetProvider() {
    /** Вид для ориентации рабочего стола [land] (размеры — WidgetUi.heightDp/widthDp). */
    abstract fun render(context: Context, manager: AppWidgetManager, id: Int, land: Boolean): RemoteViews

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
        WidgetMidnight.schedule(context)
    }

    /** Размер изменили — пересчитать, сколько строк помещается. */
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: Bundle) {
        draw(context, manager, id)
    }

    /**
     * Портрет и альбом — два вида сразу (30.11.2026): лаунчер сам берёт вид
     * своей ориентации, и поворот телефона не оставляет виджет с видом
     * другой ориентации до следующего обновления.
     */
    fun draw(context: Context, manager: AppWidgetManager, id: Int) {
        runCatching {
            val portrait = render(context, manager, id, land = false)
            val landscape = render(context, manager, id, land = true)
            manager.updateAppWidget(id, RemoteViews(landscape, portrait))
        }
    }

    fun drawAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (id in manager.getAppWidgetIds(ComponentName(context, this::class.java))) draw(context, manager, id)
    }
}

/**
 * Перерисовка виджетов после полуночи (30.11.2026, жалоба: «при смене даты
 * пропали задачи в плашке, пришлось виджет ставить заново»). Виджет сам
 * считает «сегодня», но только когда его рисуют, а рисуют его по обновлению
 * данных и раз в 30 минут — до этого после полуночи он показывал вчерашний
 * день. Будильник без пробуждения: телефон спит — сработает, когда экран
 * включат, то есть когда на виджет посмотрят.
 */
object WidgetMidnight {
    private const val ACTION = "com.ogneliss.mail.WIDGET_MIDNIGHT"

    fun schedule(context: Context) {
        runCatching {
            val app = context.applicationContext
            val c = Calendar.getInstance()
            c.add(Calendar.DAY_OF_YEAR, 1)
            c.set(Calendar.HOUR_OF_DAY, 0)
            c.set(Calendar.MINUTE, 0)
            c.set(Calendar.SECOND, 30)
            c.set(Calendar.MILLISECOND, 0)
            val am = app.getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager
            // Тот же PendingIntent — прежний будильник заменяется, а не копится.
            am.set(android.app.AlarmManager.RTC, c.timeInMillis, intent(app))
        }
    }

    private fun intent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(context, 0, Intent(context, WidgetMidnightReceiver::class.java).setAction(ACTION),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    fun redrawAll(context: Context) {
        val app = context.applicationContext
        runCatching { MyDayWidget.refreshAll(app) }
        runCatching { MailWidget.refreshAll(app) }
        runCatching { MailCountWidget.refreshAll(app) }
        runCatching { TasksWidget.refreshAll(app) }
        runCatching { CalendarWidget.refreshAll(app) }
        runCatching { NotesWidget.refreshAll(app) }
        schedule(app)
    }
}

/** Приёмник будильника [WidgetMidnight] (AndroidManifest.xml, не экспортируется). */
class WidgetMidnightReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        WidgetMidnight.redrawAll(context)
    }
}

// ════════════════════════════════════════════════════════════════════════
// «Мой день»
// ════════════════════════════════════════════════════════════════════════

/**
 * «Мой день»: встречи и задачи на сегодня карточкой (время · метка ·
 * название), внизу — непрочитанные и письма в работе. Если в приложении
 * включена доска — три колонки Предстоит · В работе · Готово.
 * Нажатие — «Мой день», карандаш — новое письмо.
 */
class MyDayWidget : OgnelissWidget() {
    companion object {
        private const val KEY = "flutter.widget_myday"
        /** Та же очередь, что у «Прочитано»/«В архив» (WidgetMailActions в Dart). */
        private const val QUEUE = "flutter.widget_mail_queue"
        private const val PREFS = "FlutterSharedPreferences"
        private const val ACTION_TASK = "com.ogneliss.mail.TASK_DONE"
        fun refreshAll(context: Context) = MyDayWidget().drawAll(context)
    }

    /**
     * Галочка «Выполнено» у задачи (08.11.2026, план п. 8.2): задача сразу
     * уходит из виджета, отметка — в очередь; Dart отмечает её тем же путём,
     * что в приложении (TaskActionsService.setDone, с синхронизацией).
     */
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_TASK) {
            super.onReceive(context, intent)
            return
        }
        val taskId = intent.getStringExtra("id") ?: return
        val acc = intent.getStringExtra("acc") ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val queue = prefs.getString(QUEUE, null)?.let { runCatching { JSONArray(it) }.getOrNull() } ?: JSONArray()
        queue.put(JSONObject().put("op", "task").put("id", taskId).put("acc", acc).put("at", System.currentTimeMillis()))
        val edit = prefs.edit().putString(QUEUE, queue.toString())
        WidgetUi.json(context, KEY)?.let { json ->
            if (WidgetUi.dropTask(json, taskId, acc)) edit.putString(KEY, json.toString())
        }
        edit.commit()
        runCatching { refreshAll(context.applicationContext) }
        // Приложение в процессе — разбирает оно, иначе фоновая задача
        // (WidgetQueue.kt; раньше здесь запускался весь движок приложения).
        WidgetQueue.kick(context.applicationContext, "mailAction")
    }

    private fun doneIntent(context: Context, item: JSONObject): PendingIntent {
        val intent = Intent(context, MyDayWidget::class.java).apply {
            action = ACTION_TASK
            data = android.net.Uri.parse("ogneliss-task://done/${item.optString("acc")}/${item.optString("id")}")
            putExtra("id", item.optString("id"))
            putExtra("acc", item.optString("acc"))
        }
        return PendingIntent.getBroadcast(context, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    override fun render(context: Context, manager: AppWidgetManager, id: Int, land: Boolean): RemoteViews {
        val json = WidgetUi.json(context, KEY)
        val board = json?.optBoolean("board") == true
        // Разделы строками (21.11.2026) — в той же разметке, что и список.
        val v = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_my_day))
        WidgetUi.background(context, v, R.id.wd_root, R.id.wd_list)
        val locale = WidgetUi.locale(json)
        json?.optString("title")?.takeIf { it.isNotEmpty() }?.let { v.setTextViewText(R.id.wd_title, it) }
        // Дата и погода (21.11.2026) — «Суббота, 21 ноября · ☁ −9°».
        val date = WidgetUi.cap(SimpleDateFormat("EEEE, d MMMM", locale).format(Date()), locale)
        val weather = json?.optString("weather").orEmpty()
        WidgetUi.weather(context, v, R.id.wd_sub, date, weather)
        val footer = listOf(json?.optString("unread").orEmpty(), json?.optString("work").orEmpty())
            .filter { it.isNotEmpty() }.joinToString("  ·  ")
        WidgetUi.text(v, R.id.wd_footer, footer)
        v.setContentDescription(R.id.wd_action, json?.optString("compose").orEmpty())
        v.setOnClickPendingIntent(R.id.wd_root, WidgetBridge.open(context, "myday", WidgetUi.req(id, 0, 1)))
        v.setOnClickPendingIntent(R.id.wd_action, WidgetBridge.open(context, "compose", WidgetUi.req(id, 0, 2)))

        val height = WidgetUi.heightDp(manager, id, 180, land)
        val footerDp = if (footer.isNotEmpty()) WidgetUi.FOOTER else 0
        if (board) {
            WidgetUi.fillSections(context, v, R.id.wd_list, json!!,
                height - WidgetUi.PAD - WidgetUi.HEADER - WidgetUi.GAP - WidgetUi.CARD_PAD - footerDp) { doneIntent(context, it) }
            return v
        }

        v.removeAllViews(R.id.wd_list)
        val now = System.currentTimeMillis()
        val items = mutableListOf<JSONObject>()
        json?.optJSONArray("items")?.let { arr ->
            for (i in 0 until arr.length()) arr.optJSONObject(i)?.takeIf { it.optLong("end") > now }?.let(items::add)
        }
        if (items.isEmpty()) {
            v.addView(R.id.wd_list, WidgetUi.note(context,
                json?.optString("empty")?.takeIf { it.isNotEmpty() } ?: context.getString(R.string.widget_open_app)))
            return v
        }
        val cap = WidgetUi.fit(height - WidgetUi.PAD - WidgetUi.HEADER - WidgetUi.GAP - WidgetUi.CARD_PAD - footerDp, 45)
        val shown = if (items.size > cap) (cap - 1).coerceAtLeast(1) else items.size
        for (i in 0 until shown) {
            val item = items[i]
            if (i > 0) v.addView(R.id.wd_list, WidgetUi.divider(context))
            val row = WidgetUi.eventRow(context, item.optString("t"), null, item.optString("s"), null,
                bar = if (item.optString("k") == "t") R.drawable.widget_bar_task else R.drawable.widget_bar_accent,
                allDay = if (item.optInt("a") == 1) item.optString("t") else null)
            if (item.optString("k") == "t" && item.optString("id").isNotEmpty() && item.optString("acc").isNotEmpty()) {
                row.setViewVisibility(R.id.ev_done, View.VISIBLE)
                row.setImageViewResource(R.id.ev_done, WidgetUi.drawable(context, R.drawable.widget_ic_done))
                row.setContentDescription(R.id.ev_done, json?.optString("done").orEmpty())
                row.setOnClickPendingIntent(R.id.ev_done, doneIntent(context, item))
            }
            v.addView(R.id.wd_list, row)
        }
        if (items.size > shown) {
            v.addView(R.id.wd_list, WidgetUi.divider(context))
            v.addView(R.id.wd_list, WidgetUi.note(context,
                json?.optString("more").orEmpty().ifEmpty { "+{n}" }.replace("{n}", (items.size - shown).toString())))
        }
        return v
    }
}

// ════════════════════════════════════════════════════════════════════════
// «Почта»
// ════════════════════════════════════════════════════════════════════════

/**
 * «Почта»: число непрочитанных в шапке, последние непрочитанные письма
 * карточкой (метка цвета ящика · отправитель и время · тема), внизу —
 * непрочитанные по ящикам. Нажатие на письмо — письмо, на виджет — почта,
 * карандаш — новое письмо. С PIN-кодом приложение не передаёт темы и
 * отправителей.
 */
class MailWidget : OgnelissWidget() {
    companion object {
        private const val KEY = "flutter.widget_mail"
        /** Данные по фильтру (HomeWidgetService.mailKeyFor в Dart). */
        private const val VARIANT = "flutter.widget_mail_f_"
        const val FILTER_PREFIX = "mail_filter_"

        /** Ключ данных этого виджета, если у него свой фильтр. */
        fun instanceKey(context: Context, id: Int): String? =
            WidgetUi.state(context).getString(FILTER_PREFIX + id, null)?.let { VARIANT + it.replace(':', '_') }
        private const val PREFS = "FlutterSharedPreferences"
        /** Очередь «Прочитано»/«В архив» для Dart (lib/services/widget_mail_actions.dart). */
        private const val QUEUE = "flutter.widget_mail_queue"
        private const val ACTION_MAIL = "com.ogneliss.mail.MAIL_ACT"
        fun refreshAll(context: Context) = MailWidget().drawAll(context)
    }

    /**
     * «Прочитано» или «В архив» у письма (08.11.2026, план п. 8.2): строка
     * сразу уходит из виджета, счётчик уменьшается, действие — в очередь;
     * Dart выполняет его тем же путём, что в приложении: движок работает —
     * сразу (вызов «mailAction»), иначе он запускается (как окно «Создать»).
     */
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_MAIL) {
            super.onReceive(context, intent)
            return
        }
        val op = intent.getStringExtra("op") ?: return
        val mailId = intent.getStringExtra("id") ?: return
        val acc = intent.getStringExtra("acc") ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val queue = prefs.getString(QUEUE, null)?.let { runCatching { JSONArray(it) }.getOrNull() } ?: JSONArray()
        queue.put(JSONObject().put("op", op).put("id", mailId).put("acc", acc).put("at", System.currentTimeMillis()))
        val edit = prefs.edit().putString(QUEUE, queue.toString())
        // Строка — сразу из виджета (до ответа сервера), во всех вариантах
        // данных: у виджетов может быть свой фильтр.
        val keys = listOf(KEY) + prefs.all.keys.filter { it.startsWith(VARIANT) }
        for (key in keys) {
            WidgetUi.json(context, key)?.let { json ->
                val items = json.optJSONArray("items")
                if (items != null) {
                    val left = JSONArray()
                    var removed = false
                    for (i in 0 until items.length()) {
                        val it = items.optJSONObject(i) ?: continue
                        if (it.optString("id") == mailId && it.optString("acc") == acc) removed = true else left.put(it)
                    }
                    if (removed) {
                        json.put("items", left)
                        val n = json.optString("count").toIntOrNull()
                        if (n != null) json.put("count", if (n > 1) (n - 1).toString() else "")
                        edit.putString(key, json.toString())
                    }
                }
            }
        }
        edit.commit()
        runCatching { refreshAll(context.applicationContext) }
        runCatching { MailCountWidget.refreshAll(context.applicationContext) }
        // Приложение в процессе — разбирает оно, иначе фоновая задача
        // (WidgetQueue.kt; раньше здесь запускался весь движок приложения).
        WidgetQueue.kick(context.applicationContext, "mailAction")
    }

    private fun act(context: Context, widgetId: Int, op: String, item: JSONObject, k: Int): PendingIntent {
        val intent = Intent(context, MailWidget::class.java).apply {
            action = ACTION_MAIL
            // Своё data на каждое письмо и действие: иначе система склеит PendingIntent.
            data = android.net.Uri.parse("ogneliss-mail://$op/${item.optString("acc")}/${item.optString("id")}")
            putExtra("op", op)
            putExtra("id", item.optString("id"))
            putExtra("acc", item.optString("acc"))
        }
        return PendingIntent.getBroadcast(context, WidgetUi.req(widgetId, if (op == "read") 40 else 70, k), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /**
     * Под заголовком — когда почта обновлялась (1.6.48): «Обновлено в 15:40»,
     * не сегодня — с датой. Дольше положенного (staleAt, считает приложение
     * по интервалам ящиков) — «Не обновлялось с 15:40» цветом предупреждения:
     * по рабочему столу видно, что приложение «уснуло». «Сейчас» не пишем:
     * виджет перерисовывается редко, и «сейчас» устаревало бы на часы.
     */
    private fun updated(context: Context, v: RemoteViews, json: JSONObject?) {
        val upd = json?.optLong("upd", 0L) ?: 0L
        if (json == null || upd <= 0L) {
            v.setViewVisibility(R.id.mail_sub, View.GONE)
            return
        }
        val now = System.currentTimeMillis()
        val locale = WidgetUi.locale(json)
        val time = WidgetUi.timeFormat(context, locale).format(Date(upd))
        val today = WidgetUi.startOfDay(upd) == WidgetUi.startOfDay(now)
        val stamp = if (today) time else SimpleDateFormat("d MMM", locale).format(Date(upd)) + ", " + time
        val staleAt = json.optLong("staleAt", 0L)
        val stale = staleAt in 1L until now
        val text = when {
            stale -> json.optString("updStale").replace("{time}", stamp)
            today -> json.optString("updAt").replace("{time}", stamp)
            else -> json.optString("updOn").replace("{date}", stamp)
        }
        WidgetUi.text(v, R.id.mail_sub, text)
        WidgetUi.textColor(context, v, R.id.mail_sub, if (stale) R.color.widget_warn else R.color.widget_sub)
    }

    /** Виджет убрали — его фильтр больше не нужен. */
    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val e = WidgetUi.state(context).edit()
        for (id in appWidgetIds) e.remove(FILTER_PREFIX + id)
        e.apply()
    }

    override fun render(context: Context, manager: AppWidgetManager, id: Int, land: Boolean): RemoteViews {
        val v = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_mail))
        WidgetUi.background(context, v, R.id.mail_root, R.id.mail_list)
        // Свой фильтр у этого виджета (MailWidgetConfigActivity) — его
        // данные; нет — как в настройках приложения (08.11.2026).
        val json = instanceKey(context, id)?.let { WidgetUi.json(context, it) } ?: WidgetUi.json(context, KEY)
        json?.optString("title")?.takeIf { it.isNotEmpty() }?.let { v.setTextViewText(R.id.mail_title, it) }
        WidgetUi.text(v, R.id.mail_badge, json?.optString("count"))
        val footer = json?.optString("accounts").orEmpty()
        WidgetUi.text(v, R.id.mail_footer, footer)
        updated(context, v, json)
        v.setContentDescription(R.id.mail_action, json?.optString("compose").orEmpty())
        v.setOnClickPendingIntent(R.id.mail_root, WidgetBridge.open(context, "mail", WidgetUi.req(id, 0, 1)))
        v.setOnClickPendingIntent(R.id.mail_action, WidgetBridge.open(context, "compose", WidgetUi.req(id, 0, 2)))

        v.removeAllViews(R.id.mail_list)
        val items = json?.optJSONArray("items")
        if (items == null || items.length() == 0) {
            v.addView(R.id.mail_list, WidgetUi.note(context,
                json?.optString("empty")?.takeIf { it.isNotEmpty() } ?: context.getString(R.string.widget_open_app)))
            return v
        }
        val height = WidgetUi.heightDp(manager, id, 180, land)
        // Со строкой текста письма строка выше (08.11.2026).
        val withPreview = (0 until items.length()).any { items.optJSONObject(it)?.optString("p").orEmpty().isNotEmpty() }
        val cap = WidgetUi.fit(height - WidgetUi.PAD - WidgetUi.HEADER - WidgetUi.GAP - WidgetUi.CARD_PAD -
            (if (footer.isNotEmpty()) WidgetUi.FOOTER else 0), if (withPreview) 70 else 53, 10)
        for (i in 0 until minOf(items.length(), cap)) {
            val item = items.optJSONObject(i) ?: continue
            if (i > 0) v.addView(R.id.mail_list, WidgetUi.divider(context))
            val row = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_row_mail))
            row.setTextViewText(R.id.ml_from, item.optString("f"))
            row.setTextViewText(R.id.ml_time, item.optString("t"))
            WidgetUi.text(row, R.id.ml_subj, item.optString("s"))
            if (item.has("c")) {
                row.setInt(R.id.ml_bar, "setColorFilter", item.optLong("c").toInt())
            } else {
                row.setImageViewResource(R.id.ml_bar, WidgetUi.drawable(context, R.drawable.widget_bar_accent))
            }
            val open = item.optString("open")
            if (open.isNotEmpty()) {
                row.setOnClickPendingIntent(R.id.ml_row, WidgetBridge.open(context, open, WidgetUi.req(id, 10, i)))
            }
            // Строка текста и значки вложения и флажка (08.11.2026).
            val marks = (if (item.optInt("fl") == 1) "⚑ " else "") + (if (item.optInt("att") == 1) "📎 " else "")
            WidgetUi.text(row, R.id.ml_prev, (marks + item.optString("p")).trim())
            // «Прочитано» и «В архив» — у писем с id (данные 1.15.1 и новее).
            if (item.optString("id").isNotEmpty() && item.optString("acc").isNotEmpty()) {
                row.setOnClickPendingIntent(R.id.ml_read, act(context, id, "read", item, i))
                row.setOnClickPendingIntent(R.id.ml_archive, act(context, id, "archive", item, i))
                row.setTextViewText(R.id.ml_read_label, json?.optString("actRead").orEmpty())
                row.setTextViewText(R.id.ml_archive_label, json?.optString("actArchive").orEmpty())
                row.setContentDescription(R.id.ml_read, json?.optString("actRead").orEmpty())
                row.setContentDescription(R.id.ml_archive, json?.optString("actArchive").orEmpty())
            } else {
                row.setViewVisibility(R.id.ml_read, View.GONE)
                row.setViewVisibility(R.id.ml_archive, View.GONE)
            }
            v.addView(R.id.mail_list, row)
        }
        return v
    }
}

// ════════════════════════════════════════════════════════════════════════
// «Календарь»: День · Неделя · Месяц
// ════════════════════════════════════════════════════════════════════════

/**
 * «Календарь» (10.10.2026 — три вида по просьбе владельца):
 *  · День — встречи дня карточкой: время начала и конца, цвет ящика,
 *    название и место; закончившиеся — бледнее;
 *  · Неделя — полоса из семи дней (число «сегодня» в круге, цветные точки
 *    встреч) и встречи недели по дням;
 *  · Месяц — сетка 7 × 5–6 с числами и точками встреч.
 * Стрелки листают день/неделю/месяц, нажатие на период — сегодня, на день
 * недели или месяца — этот день. Вид и период — у каждого экземпляра
 * виджета свои (SharedPreferences ogneliss_widgets); пролистанный период
 * сбрасывается на сегодня через 6 часов, чтобы утром виджет не показывал
 * позавчера. Встречи — всех ящиков, включённых в календаре приложения.
 * «+» — окно «Создать» (QuickCreateActivity): встреча или задача без входа
 * в приложение. С 2.7.7 в виджете повыше — две кнопки внизу, «+ Встреча» и
 * «+ Задача», а «+» в шапке — только в низком.
 */
class CalendarWidget : OgnelissWidget() {
    companion object {
        private const val KEY = "flutter.widget_calendar"
        private const val ACTION_NAV = "com.ogneliss.mail.CAL_NAV"
        private const val DAY_MS = 24L * 3600 * 1000
        private const val STALE_MS = 6L * 3600 * 1000
        /** Строка «+ Встреча · + Задача»: 40 dp и отступ 8 dp. */
        private const val ADD_BAR = 48
        /** Ширина, с которой виджет делится на две колонки (и вдвое шире высоты на треть). */
        private const val WIDE_MIN_DP = 440
        /**
         * Место периода в шапке, с которого «Сегодня» — подписью: рядом
         * остаются ~110 dp на «Декабрь 2026» или «16 дек. – 22 дек.». Уже —
         * значком календаря.
         */
        private const val TODAY_CHIP_FREE_DP = 190
        fun refreshAll(context: Context) = CalendarWidget().drawAll(context)
    }

    private data class Ev(
        val st: Long, val en: Long, val allDay: Boolean, val title: String, val loc: String,
        val color: Int, val open: String, val join: String,
    )

    // ── Переходы (стрелки, вкладки, дни) ──

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_NAV) {
            val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            if (id != AppWidgetManager.INVALID_APPWIDGET_ID) {
                navigate(context, id, intent.getStringExtra("op").orEmpty(), intent.getLongExtra("v", 0))
                draw(context, AppWidgetManager.getInstance(context), id)
            }
            return
        }
        super.onReceive(context, intent)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        val e = WidgetUi.state(context).edit()
        for (id in appWidgetIds) e.remove("cal_mode_$id").remove("cal_anchor_$id").remove("cal_at_$id").remove("cal_sel_$id")
        e.apply()
    }

    private fun anchorOf(context: Context, id: Int, today: Long): Long {
        val st = WidgetUi.state(context)
        val at = st.getLong("cal_at_$id", 0)
        val anchor = st.getLong("cal_anchor_$id", 0)
        return if (anchor > 0 && System.currentTimeMillis() - at < STALE_MS) anchor else today
    }

    private fun navigate(context: Context, id: Int, op: String, value: Long) {
        val st = WidgetUi.state(context)
        val today = WidgetUi.startOfDay(System.currentTimeMillis())
        val mode = st.getInt("cal_mode_$id", 0)
        val anchor = anchorOf(context, id, today)
        val e = st.edit().putLong("cal_at_$id", System.currentTimeMillis())
        when (op) {
            // Вкладка — всегда с сегодняшнего дня, недели, месяца (замечание
            // владельца 19.12.2026: после выбора дня в неделе «День» открывался
            // на завтра — «плашка День должна быть на текущий день»). Другой
            // день — стрелками или нажатием на день в неделе и месяце.
            "mode" -> e.putInt("cal_mode_$id", value.toInt().coerceIn(0, 3))
                .remove("cal_anchor_$id").remove("cal_sel_$id")
            "today" -> e.remove("cal_anchor_$id").remove("cal_sel_$id")
            // Месяц со встречами дня (1.6.49): нажатие на день — выбрать его.
            // День прошлого или следующего месяца по краю сетки (замечание
            // владельца 29.11.2026: «нельзя нажать на предыдущий месяц или
            // следующий») — виджет переходит к его месяцу: раньше выбор
            // сбрасывался, потому что день был не из показанного месяца.
            "sel" -> {
                e.putLong("cal_sel_$id", value)
                val a = Calendar.getInstance().apply { timeInMillis = anchor }
                val d = Calendar.getInstance().apply { timeInMillis = value }
                if (a.get(Calendar.YEAR) != d.get(Calendar.YEAR) || a.get(Calendar.MONTH) != d.get(Calendar.MONTH)) {
                    e.putLong("cal_anchor_$id", value)
                }
            }
            "prev", "next" -> {
                e.remove("cal_sel_$id")
                val d = if (op == "next") 1 else -1
                val c = Calendar.getInstance().apply { timeInMillis = anchor }
                when (mode) {
                    0 -> c.add(Calendar.DAY_OF_YEAR, d)
                    1 -> c.add(Calendar.DAY_OF_YEAR, 7 * d)
                    else -> { c.set(Calendar.DAY_OF_MONTH, 1); c.add(Calendar.MONTH, d) }
                }
                e.putLong("cal_anchor_$id", WidgetUi.startOfDay(c.timeInMillis))
            }
            "day" -> e.putInt("cal_mode_$id", 0).putLong("cal_anchor_$id", value).remove("cal_sel_$id")
        }
        e.apply()
    }

    /** Окно «Создать» на день [day]: встреча или сразу задача (кнопки внизу, 2.7.7). */
    private fun createIntent(context: Context, id: Int, day: Long, task: Boolean): PendingIntent =
        PendingIntent.getActivity(context, WidgetUi.req(id, 0, if (task) 7 else 6),
            QuickCreateActivity.intent(context, day).apply {
                if (task) putExtra(QuickCreateActivity.EXTRA_TASK, true)
                // Своё data у каждой кнопки и экземпляра: иначе система склеит PendingIntent.
                data = Uri.parse("ogneliss-widget://create/$id/$day/${if (task) "task" else "event"}")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun nav(context: Context, id: Int, op: String, value: Long, k: Int): PendingIntent {
        val intent = Intent(context, CalendarWidget::class.java).apply {
            action = ACTION_NAV
            // Своё data на каждое нажатие: иначе система склеит PendingIntent.
            data = Uri.parse("ogneliss-widget://calendar/$id/$op/$value")
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            putExtra("op", op)
            putExtra("v", value)
        }
        return PendingIntent.getBroadcast(context, WidgetUi.req(id, 100, k), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    // ── Данные ──

    private fun events(json: JSONObject?): List<Ev> {
        val out = mutableListOf<Ev>()
        val arr = json?.optJSONArray("events") ?: return out
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            out.add(Ev(
                st = o.optLong("st"), en = o.optLong("en"), allDay = o.optInt("a") == 1,
                title = o.optString("s"), loc = o.optString("l"),
                color = o.optLong("c", 0xFF5C7CFA).toInt(), open = o.optString("o"), join = o.optString("j"),
            ))
        }
        return out.sortedWith(compareBy<Ev>({ !it.allDay }, { it.st }))
    }

    /** Встречи, задевающие день [dayStart, следующий день). */
    private fun on(evs: List<Ev>, dayStart: Long): List<Ev> {
        val next = WidgetUi.addDays(dayStart, 1)
        return evs.filter { it.st < next && it.en > dayStart }
    }

    /**
     * Выходные (18.11.2026, просьба владельца: «выделить выходные дни»):
     * дни недели Calendar.DAY_OF_WEEK. Приложение передаёт «weekend» —
     * 1 пн … 7 вс; нет — суббота и воскресенье.
     */
    private fun weekendDays(json: JSONObject?): Set<Int> {
        val arr = json?.optJSONArray("weekend") ?: return setOf(Calendar.SATURDAY, Calendar.SUNDAY)
        return (0 until arr.length()).map { arr.optInt(it) % 7 + 1 }.toSet()
    }

    private fun isWeekend(day: Long, weekend: Set<Int>): Boolean =
        Calendar.getInstance().apply { timeInMillis = day }.get(Calendar.DAY_OF_WEEK) in weekend

    private fun dots(evs: List<Ev>): CharSequence {
        val sb = SpannableStringBuilder()
        for (e in evs.distinctBy { it.color }.take(3)) {
            val s = sb.length
            sb.append("●")
            sb.setSpan(ForegroundColorSpan(e.color), s, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        return sb
    }

    // ── Отрисовка ──

    override fun render(context: Context, manager: AppWidgetManager, id: Int, land: Boolean): RemoteViews {
        val v = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_calendar))
        WidgetUi.background(context, v, R.id.cal_root, R.id.cal_list, R.id.cal_list2, R.id.board_c1, R.id.board_c2, R.id.board_c3)
        val json = WidgetUi.json(context, KEY)
        val locale = WidgetUi.locale(json)
        val now = System.currentTimeMillis()
        val today = WidgetUi.startOfDay(now)
        // 3 — «Мой день» (18.11.2026, просьба владельца: «в виджет календаря
        // ещё один режим „Мой день“, чтобы отдельный виджет не показывать»).
        val mode = WidgetUi.state(context).getInt("cal_mode_$id", 0).coerceIn(0, 3)
        // Данные «Моего дня»: на его вкладке — разделы, на остальных — погода
        // под датой (22.11.2026).
        val myDay = WidgetUi.json(context, "flutter.widget_myday")
        val anchor = anchorOf(context, id, today)
        val evs = events(json)
        // Месяц: выбранный день — сохранённый, иначе сегодня (если месяц
        // текущий), иначе первое число.
        val sel = run {
            val st = WidgetUi.state(context)
            val saved = st.getLong("cal_sel_$id", 0)
            val fresh = System.currentTimeMillis() - st.getLong("cal_at_$id", 0) < STALE_MS
            val c = Calendar.getInstance().apply { timeInMillis = anchor }
            val sameMonth = { d: Long ->
                val x = Calendar.getInstance().apply { timeInMillis = d }
                x.get(Calendar.YEAR) == c.get(Calendar.YEAR) && x.get(Calendar.MONTH) == c.get(Calendar.MONTH)
            }
            when {
                saved > 0 && fresh && sameMonth(saved) -> saved
                sameMonth(today) -> today
                else -> { c.set(Calendar.DAY_OF_MONTH, 1); WidgetUi.startOfDay(c.timeInMillis) }
            }
        }

        // Вкладки.
        val tabIds = intArrayOf(R.id.cal_tab0, R.id.cal_tab1, R.id.cal_tab2, R.id.cal_tab3)
        val tabDefaults = intArrayOf(R.string.widget_cal_day, R.string.widget_cal_week, R.string.widget_cal_month,
            R.string.widget_myday_label)
        val tabs = json?.optJSONArray("tabs")
        for (i in 0..3) {
            val label = tabs?.optString(i)?.takeIf { it.isNotEmpty() } ?: context.getString(tabDefaults[i])
            if (i == mode) {
                val sb = SpannableStringBuilder(label)
                sb.setSpan(StyleSpan(Typeface.BOLD), 0, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                v.setTextViewText(tabIds[i], sb)
                v.setInt(tabIds[i], "setBackgroundResource", WidgetUi.drawable(context, R.drawable.widget_tab_sel_bg))
            } else {
                v.setTextViewText(tabIds[i], label)
                v.setInt(tabIds[i], "setBackgroundResource", 0)
                WidgetUi.textColor(context, v, tabIds[i], R.color.widget_sub)
            }
            v.setOnClickPendingIntent(tabIds[i], nav(context, id, "mode", i.toLong(), i))
        }
        v.setOnClickPendingIntent(R.id.cal_prev, nav(context, id, "prev", 0, 3))
        v.setOnClickPendingIntent(R.id.cal_next, nav(context, id, "next", 0, 4))
        v.setOnClickPendingIntent(R.id.cal_head, nav(context, id, "today", 0, 5))
        // «Мой день» — только сегодня: стрелок нет, нажатие — экран «Мой день».
        val arrows = if (mode == 3) View.GONE else View.VISIBLE
        v.setViewVisibility(R.id.cal_prev, arrows)
        v.setViewVisibility(R.id.cal_next, arrows)
        v.setOnClickPendingIntent(R.id.cal_root,
            WidgetBridge.open(context, if (mode == 3) "myday" else "calendar", WidgetUi.req(id, 0, 1)))
        // «+» — окно «Создать» (встреча или задача) прямо на рабочем столе, на
        // день, открытый в виджете.
        val createDay = when (mode) { 0 -> anchor; 2 -> sel; else -> today }
        v.setOnClickPendingIntent(R.id.cal_action, PendingIntent.getActivity(context, WidgetUi.req(id, 0, 2),
            QuickCreateActivity.intent(context, createDay).apply {
                // Своё data у каждого экземпляра: иначе система склеит PendingIntent.
                data = Uri.parse("ogneliss-widget://create/$id/$createDay")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        v.setContentDescription(R.id.cal_action, json?.optString("add").orEmpty())

        // Неделя — с первого дня недели по настройкам телефона.
        val weekStart = run {
            val c = Calendar.getInstance()
            c.timeInMillis = anchor
            val fdw = c.firstDayOfWeek
            while (c.get(Calendar.DAY_OF_WEEK) != fdw) c.add(Calendar.DAY_OF_YEAR, -1)
            WidgetUi.startOfDay(c.timeInMillis)
        }

        // Шапка: период, под ним — погода (просьба пользователей 22.11.2026:
        // подпись «Календарь» убрать, погоду показывать, как в виджете «Мой
        // день»). Погоды нет — строки нет.
        val period = when (mode) {
            0 -> {
                val rel = when (anchor) {
                    today -> json?.optString("today").orEmpty()
                    WidgetUi.addDays(today, 1) -> json?.optString("tomorrow").orEmpty()
                    else -> ""
                }
                val date = SimpleDateFormat(if (rel.isEmpty()) "EEE, d MMMM" else "d MMMM", locale).format(Date(anchor))
                WidgetUi.cap(if (rel.isEmpty()) date else "$rel, $date", locale)
            }
            1 -> {
                val end = WidgetUi.addDays(weekStart, 6)
                val f = SimpleDateFormat("d MMM", locale)
                "${f.format(Date(weekStart))} – ${f.format(Date(end))}"
            }
            2 -> WidgetUi.cap(SimpleDateFormat("LLLL yyyy", locale).format(Date(anchor)), locale)
            else -> WidgetUi.cap(SimpleDateFormat("EEEE, d MMMM", locale).format(Date(now)), locale)
        }
        v.setTextViewText(R.id.cal_title, period)
        // Под датой — погода с городом (и вторым городом, 2.7.2). «Мой
        // день»: непрочитанные и «в работе» — строкой под переключателем вида
        // (просьба пользователей 23.11.2026: место под погоду было занято).
        val weather = myDay?.optString("weather").orEmpty()
        val myDayLine = if (mode == 3) {
            listOf(myDay?.optString("unread").orEmpty(), myDay?.optString("work").orEmpty())
                .filter { it.isNotEmpty() }.joinToString("  ·  ")
        } else ""
        WidgetUi.text(v, R.id.cal_line, myDayLine)

        // Высота: поля, шапка, вкладки (8 + 32), строка «Мой день», отступ до
        // содержимого.
        val height = WidgetUi.heightDp(manager, id, 300, land)
        var avail = height - WidgetUi.PAD - WidgetUi.HEADER - 40 - WidgetUi.GAP - (if (myDayLine.isEmpty()) 0 else 22)
        // Широкий виджет — две колонки (30.11.2026, замечание владельца по
        // снимкам в альбомной ориентации: «виджеты не оптимизированы» — в
        // альбоме было видно две встречи и «ещё 20», а половина ширины пустовала).
        val width = WidgetUi.widthDp(manager, id, 300, land)
        val wide = width >= WIDE_MIN_DP && width * 2 >= height * 3

        // Города с погодой — карточками над календарём, если под ними остаётся
        // место для содержимого (у месяца — сетка и встречи дня); иначе — строкой
        // под периодом, как раньше (27.12.2026, просьба владельца).
        val need = if (mode == 2 && !wide) {
            10 + 18 + monthRows(anchor) * 40 + WidgetUi.GAP + WidgetUi.CARD_PAD + 26 + 45 + ADD_BAR
        } else {
            220
        }
        val cards = myDay?.optJSONArray("wx")
        val cardsShown = cards != null && cards.length() > 0 && avail - WidgetUi.WEATHER >= need
        WidgetUi.weatherCards(context, v, id, if (cardsShown) cards else null, width - WidgetUi.PAD)
        WidgetUi.weather(context, v, R.id.cal_sub, "", if (cardsShown) "" else weather)
        if (cardsShown) avail -= WidgetUi.WEATHER

        // «+ Встреча» и «+ Задача» внизу (2.7.7, просьба владельца 29.11.2026:
        // «кнопку добавить перенесём вниз или сделаем кнопки для задачи и
        // встречи») — когда под ними остаётся место для содержимого (у месяца —
        // для всей сетки); в низком виджете — «+» в шапке, как раньше. В
        // широком — внизу правой колонки.
        val addBar = if (wide) {
            avail - ADD_BAR >= 26 + 45
        } else {
            avail - ADD_BAR >= (if (mode == 2) 10 + 18 + monthRows(anchor) * 40 else 150)
        }
        v.setViewVisibility(R.id.cal_action, if (addBar) View.GONE else View.VISIBLE)
        v.setViewVisibility(R.id.cal_add_bar, if (addBar && !wide) View.VISIBLE else View.GONE)
        v.setViewVisibility(R.id.cal_add_bar2, if (addBar && wide) View.VISIBLE else View.GONE)
        if (addBar) {
            if (!wide) avail -= ADD_BAR
            val qc = json?.optJSONObject("qc")
            val eventLabel = qc?.optString("event")?.takeIf { it.isNotEmpty() } ?: context.getString(R.string.widget_cal_add)
            val taskLabel = qc?.optString("task")?.takeIf { it.isNotEmpty() } ?: context.getString(R.string.widget_task_new)
            val ev = if (wide) R.id.cal_add_event2 else R.id.cal_add_event
            val task = if (wide) R.id.cal_add_task2 else R.id.cal_add_task
            v.setTextViewText(ev, "+  $eventLabel")
            v.setTextViewText(task, "+  $taskLabel")
            v.setOnClickPendingIntent(ev, createIntent(context, id, createDay, task = false))
            v.setOnClickPendingIntent(task, createIntent(context, id, createDay, task = true))
        }

        // «Подключиться» — когда на экране сегодняшний день.
        val showsToday = mode == 0 && anchor == today || mode == 1 && today >= weekStart && today < WidgetUi.addDays(weekStart, 7) ||
            mode == 3

        // «Сегодня» рядом со стрелками (21.12.2026, просьба владельца:
        // пользователи не всегда понимают, куда перелистнули): показан не
        // сегодняшний день, неделя или месяц — кнопка возвращает к сегодня.
        // Нажатие на период в шапке делает то же, но о нём мало кто знает.
        // Узкий виджет — значком: подписи не хватило бы места рядом с периодом.
        val away = when (mode) {
            0, 1 -> !showsToday
            2 -> {
                val a = Calendar.getInstance().apply { timeInMillis = anchor }
                val t = Calendar.getInstance().apply { timeInMillis = today }
                a.get(Calendar.YEAR) != t.get(Calendar.YEAR) || a.get(Calendar.MONTH) != t.get(Calendar.MONTH)
            }
            else -> false
        }
        val todayLabel = json?.optString("today").orEmpty()
        // Место периода: ширина без полей, стрелок и «+» в шапке.
        val headFree = width - WidgetUi.PAD - 64 - (if (addBar) 0 else 44)
        val todayChip = away && todayLabel.isNotEmpty() && headFree >= TODAY_CHIP_FREE_DP
        v.setViewVisibility(R.id.cal_today, if (todayChip) View.VISIBLE else View.GONE)
        v.setViewVisibility(R.id.cal_today_icon, if (away && !todayChip) View.VISIBLE else View.GONE)
        if (away) {
            v.setTextViewText(R.id.cal_today, todayLabel)
            v.setContentDescription(R.id.cal_today, todayLabel)
            v.setContentDescription(R.id.cal_today_icon, todayLabel)
            v.setOnClickPendingIntent(if (todayChip) R.id.cal_today else R.id.cal_today_icon,
                nav(context, id, "today", 0, 8))
        }
        val join = if (showsToday && json?.optBoolean("private") != true) {
            evs.firstOrNull { it.join.isNotEmpty() && it.en > now && it.st - now <= 15L * 60 * 1000 }
        } else null
        if (join != null) {
            val t = WidgetUi.timeFormat(context, locale).format(Date(join.st))
            v.setTextViewText(R.id.cal_join, "▶  ${json?.optString("joinLabel").orEmpty()} · $t ${join.title}")
            v.setViewVisibility(R.id.cal_join, View.VISIBLE)
            val view = Intent(Intent.ACTION_VIEW, Uri.parse(join.join)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            v.setOnClickPendingIntent(R.id.cal_join, PendingIntent.getActivity(context, WidgetUi.req(id, 0, 3), view,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            avail -= 40
        } else {
            v.setViewVisibility(R.id.cal_join, View.GONE)
        }

        // Неделя: полоса из семи дней — над колонками, во всю ширину.
        if (mode == 1) avail -= 66
        // Высота правой колонки широкого виджета (под ней — «+ Встреча»).
        val avail2 = avail - if (addBar && wide) ADD_BAR else 0

        // Месяц со встречами выбранного дня (1.6.49, как в привычных
        // календарях): сетка постоянной высоты, под ней — встречи дня, если
        // помещается хотя бы заголовок дня и одна встреча. Иначе — сетка на
        // весь виджет, как раньше. Широкий: сетка слева на всю высоту, встречи
        // дня — справа.
        val gridDp = 10 + 18 + monthRows(anchor) * 40
        val listAvail = avail - gridDp - WidgetUi.GAP - WidgetUi.CARD_PAD - 26
        val monthList = mode == 2 && !wide && listAvail >= 45
        val monthWide = mode == 2 && wide
        // Доска «Мой день» — когда приложение уже передало её (иначе — подсказка
        // открыть приложение карточкой).
        val board = mode == 3 && myDay?.optJSONArray("cols") != null
        v.setViewVisibility(R.id.cal_strip, if (mode == 1) View.VISIBLE else View.GONE)
        v.setViewVisibility(R.id.cal_month, if (mode == 2 && !monthList) View.VISIBLE else View.GONE)
        v.setViewVisibility(R.id.cal_month_fixed, if (monthList) View.VISIBLE else View.GONE)
        // Доска колонками больше не показывается: «Мой день» — разделами в
        // списке (21.11.2026).
        v.setViewVisibility(R.id.cal_board, View.GONE)
        v.setViewVisibility(R.id.cal_list, if (mode == 2 && !monthList) View.GONE else View.VISIBLE)
        v.setViewVisibility(R.id.cal_col2, if (wide) View.VISIBLE else View.GONE)
        // Кнопки — у нижнего края: пустое место над ними, если сетка месяца
        // не растянута на всю высоту сама.
        v.setViewVisibility(R.id.cal_spacer, if (addBar && !wide && !(mode == 2 && !monthList)) View.VISIBLE else View.GONE)
        v.removeAllViews(R.id.cal_list)
        v.removeAllViews(R.id.cal_list2)
        v.removeAllViews(R.id.cal_strip)
        v.removeAllViews(R.id.cal_month)
        v.removeAllViews(R.id.cal_month_fixed)

        // Куда класть строки: левая колонка, в широком — затем правая.
        val cols = if (wide) {
            Cols(v, intArrayOf(R.id.cal_list, R.id.cal_list2), intArrayOf(avail - WidgetUi.CARD_PAD, avail2 - WidgetUi.CARD_PAD))
        } else {
            Cols(v, intArrayOf(R.id.cal_list), intArrayOf(avail - WidgetUi.CARD_PAD))
        }
        var secondUsed = false
        when (mode) {
            0 -> { renderDay(context, id, json, locale, evs, anchor, now, cols); secondUsed = cols.used(1) }
            1 -> { renderWeek(context, v, id, json, locale, evs, weekStart, today, cols); secondUsed = cols.used(1) }
            3 -> if (board) {
                secondUsed = WidgetUi.fillSections(context, v, R.id.cal_list, myDay!!, avail - WidgetUi.CARD_PAD,
                    list2 = if (wide) R.id.cal_list2 else 0, availableDp2 = avail2 - WidgetUi.CARD_PAD)
            } else {
                v.addView(R.id.cal_list, WidgetUi.note(context, context.getString(R.string.widget_open_app)))
            }
            else -> if (monthWide) {
                renderMonth(context, v, id, locale, evs, anchor, today, R.id.cal_month, sel, weekendDays(json),
                    json?.optBoolean("weekNums") == true, stretch = true)
                v.addView(R.id.cal_list2, selHead(context, json, locale, id, sel, today))
                renderDay(context, id, json, locale, evs, sel, now,
                    Cols(v, intArrayOf(R.id.cal_list2), intArrayOf(avail2 - WidgetUi.CARD_PAD - 26)))
                secondUsed = true
            } else if (monthList) {
                renderMonth(context, v, id, locale, evs, anchor, today, R.id.cal_month_fixed, sel, weekendDays(json),
                    json?.optBoolean("weekNums") == true)
                // Заголовок выбранного дня (нажатие — вид «День») и его встречи.
                v.addView(R.id.cal_list, selHead(context, json, locale, id, sel, today))
                renderDay(context, id, json, locale, evs, sel, now, Cols(v, intArrayOf(R.id.cal_list), intArrayOf(listAvail)))
            } else {
                renderMonth(context, v, id, locale, evs, anchor, today, R.id.cal_month, null, weekendDays(json),
                    json?.optBoolean("weekNums") == true)
            }
        }
        // Пустая карточка справа не нужна: всё поместилось слева. Справа
        // совсем пусто (и нет кнопок) — левая колонка во всю ширину.
        v.setViewVisibility(R.id.cal_list2, if (secondUsed) View.VISIBLE else View.GONE)
        if (wide && !secondUsed && !addBar) v.setViewVisibility(R.id.cal_col2, View.GONE)
        return v
    }

    /**
     * Номер недели по ISO 8601 для строки, которая начинается с [rowStart]:
     * считается по дню в середине строки, чтобы при неделе с воскресенья
     * (или с субботы) номер был у большинства её дней, а не у первого.
     */
    private fun isoWeek(rowStart: Long): Int {
        val c = GregorianCalendar()
        c.firstDayOfWeek = Calendar.MONDAY
        c.minimalDaysInFirstWeek = 4
        c.timeInMillis = WidgetUi.addDays(rowStart, 3)
        return c.get(Calendar.WEEK_OF_YEAR)
    }

    /** «Н47» на языке приложения (шаблон calWeekShort, {n} — номер). */
    private fun weekLabel(json: JSONObject?, rowStart: Long): String {
        val tpl = json?.optString("weekShort").orEmpty().ifEmpty { "{n}" }
        return tpl.replace("{n}", isoWeek(rowStart).toString())
    }

    /** Сколько недель занимает месяц [anchor] в сетке (5 или 6, как в renderMonth). */
    private fun monthRows(anchor: Long): Int {
        val c = Calendar.getInstance()
        c.timeInMillis = anchor
        c.set(Calendar.DAY_OF_MONTH, 1)
        val month = c.get(Calendar.MONTH)
        val first = WidgetUi.startOfDay(c.timeInMillis)
        val fdw = c.firstDayOfWeek
        while (c.get(Calendar.DAY_OF_WEEK) != fdw) c.add(Calendar.DAY_OF_YEAR, -1)
        var day = WidgetUi.startOfDay(c.timeInMillis)
        val cal = Calendar.getInstance()
        var rows = 0
        for (w in 0 until 6) {
            cal.timeInMillis = day
            if (w >= 4 && cal.get(Calendar.MONTH) != month && day > first) break
            rows++
            day = WidgetUi.addDays(day, 7)
        }
        return rows
    }

    private fun eventRow(context: Context, json: JSONObject?, locale: Locale, e: Ev, dayStart: Long, now: Long): RemoteViews {
        val fmt = WidgetUi.timeFormat(context, locale)
        val next = WidgetUi.addDays(dayStart, 1)
        val allDayLabel = json?.optString("allDay")?.takeIf { it.isNotEmpty() } ?: "—"
        val whole = e.allDay || (e.st <= dayStart && e.en >= next)
        val time = when {
            whole -> allDayLabel
            e.st < dayStart -> "…"
            else -> fmt.format(Date(e.st))
        }
        val end = if (whole) null else if (e.en > next) "…" else fmt.format(Date(e.en))
        return WidgetUi.eventRow(context, time, end, e.title, e.loc.ifEmpty { null }, color = e.color,
            faded = e.en <= now, allDay = if (whole) allDayLabel else null)
    }

    private fun clickable(context: Context, row: RemoteViews, id: Int, e: Ev, k: Int) {
        if (e.open.isNotEmpty()) {
            row.setOnClickPendingIntent(R.id.ev_row, WidgetBridge.open(context, e.open, WidgetUi.req(id, 20, k)))
        }
    }

    private fun more(context: Context, json: JSONObject?, n: Int) =
        WidgetUi.note(context, json?.optString("more").orEmpty().ifEmpty { "+{n}" }.replace("{n}", n.toString()))

    /**
     * Куда класть строки (30.11.2026): колонки по порядку, у каждой — свой
     * запас высоты в dp. Не поместилось — в следующую; в узком виджете
     * колонка одна.
     */
    private class Cols(val v: RemoteViews, private val ids: IntArray, private val budgets: IntArray) {
        private var col = 0
        private val filled = BooleanArray(ids.size)
        var left = budgets[0]
            private set
        val last get() = col == ids.size - 1
        /** В текущей колонке ещё пусто — разделитель перед строкой не нужен. */
        val empty get() = !filled[col]
        fun used(i: Int) = i < filled.size && filled[i]
        fun next(): Boolean {
            if (last) return false
            col++
            left = budgets[col]
            return true
        }
        fun add(view: RemoteViews, dp: Int) {
            v.addView(ids[col], view)
            filled[col] = true
            left -= dp
        }
    }

    /** Заголовок выбранного дня месяца (нажатие — вид «День»). */
    private fun selHead(context: Context, json: JSONObject?, locale: Locale, id: Int, sel: Long, today: Long): RemoteViews {
        val head = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_row_day))
        val label = when (sel) {
            today -> "${json?.optString("today").orEmpty()}, ${SimpleDateFormat("d MMM", locale).format(Date(sel))}"
            else -> WidgetUi.cap(SimpleDateFormat("EEE, d MMM", locale).format(Date(sel)), locale)
        }
        head.setTextViewText(R.id.row_text, label)
        head.setOnClickPendingIntent(R.id.row_text, nav(context, id, "day", sel, 90))
        return head
    }

    private fun renderDay(
        context: Context, id: Int, json: JSONObject?, locale: Locale,
        evs: List<Ev>, day: Long, now: Long, cols: Cols,
    ) {
        val list = on(evs, day)
        if (list.isEmpty()) {
            cols.add(WidgetUi.note(context, json?.optString("free")?.takeIf { it.isNotEmpty() }
                ?: context.getString(R.string.widget_open_app)), WidgetUi.MORE)
            return
        }
        var i = 0
        while (i < list.size && i < 24) {
            // В последней колонке — место под «ещё N», если всё не войдёт.
            val rest = list.size - i
            val reserve = if (cols.last && rest > 1 && cols.left < rest * 46) WidgetUi.MORE else 0
            if (cols.left < 45 + reserve) {
                if (cols.next()) continue
                break
            }
            if (!cols.empty) cols.add(WidgetUi.divider(context), 1)
            val row = eventRow(context, json, locale, list[i], day, now)
            clickable(context, row, id, list[i], i)
            cols.add(row, 45)
            i++
        }
        if (list.size > i) {
            if (!cols.empty) cols.add(WidgetUi.divider(context), 1)
            cols.add(more(context, json, list.size - i), WidgetUi.MORE)
        }
    }

    private fun renderWeek(
        context: Context, v: RemoteViews, id: Int, json: JSONObject?, locale: Locale,
        evs: List<Ev>, weekStart: Long, today: Long, cols: Cols,
    ) {
        // Полоса из семи дней.
        val strip = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_week_row))
        val cells = intArrayOf(R.id.wk_cell0, R.id.wk_cell1, R.id.wk_cell2, R.id.wk_cell3, R.id.wk_cell4, R.id.wk_cell5, R.id.wk_cell6)
        val names = intArrayOf(R.id.wk_day0, R.id.wk_day1, R.id.wk_day2, R.id.wk_day3, R.id.wk_day4, R.id.wk_day5, R.id.wk_day6)
        val nums = intArrayOf(R.id.wk_num0, R.id.wk_num1, R.id.wk_num2, R.id.wk_num3, R.id.wk_num4, R.id.wk_num5, R.id.wk_num6)
        val dotIds = intArrayOf(R.id.wk_dots0, R.id.wk_dots1, R.id.wk_dots2, R.id.wk_dots3, R.id.wk_dots4, R.id.wk_dots5, R.id.wk_dots6)
        val wd = SimpleDateFormat("EE", locale)
        val dn = SimpleDateFormat("d", locale)
        // Номер недели слева, как в виде «Неделя» приложения («Н47»).
        strip.setTextViewText(R.id.wk_wn, weekLabel(json, weekStart))
        strip.setViewVisibility(R.id.wk_wn, View.VISIBLE)
        for (i in 0..6) {
            val d = WidgetUi.addDays(weekStart, i)
            strip.setTextViewText(names[i], WidgetUi.cap(wd.format(Date(d)), locale).trimEnd('.'))
            strip.setTextViewText(nums[i], dn.format(Date(d)))
            val weekendDay = isWeekend(d, weekendDays(json))
            if (weekendDay) WidgetUi.textColor(context, strip, names[i], R.color.widget_weekend)
            if (d == today) {
                strip.setInt(nums[i], "setBackgroundResource", WidgetUi.drawable(context, R.drawable.widget_today_circle))
                WidgetUi.textColor(context, strip, nums[i], R.color.widget_on_accent)
            } else if (weekendDay) {
                WidgetUi.textColor(context, strip, nums[i], R.color.widget_weekend)
            }
            strip.setTextViewText(dotIds[i], dots(on(evs, d)))
            strip.setOnClickPendingIntent(cells[i], nav(context, id, "day", d, 10 + i))
        }
        v.addView(R.id.cal_strip, strip)

        // Встречи недели по дням — с сегодняшнего, если неделя текущая. Не
        // поместилось в колонку — день продолжается в следующей (заголовок
        // дня повторяется), в последней — «ещё N».
        val weekEnd = WidgetUi.addDays(weekStart, 7)
        val from = if (today in weekStart until weekEnd) today else weekStart
        var added = 0
        var hidden = 0
        var k = 0
        var d = from
        while (d < weekEnd) {
            val list = on(evs, d)
            val lastDay = list.isNotEmpty() && isLastWithEvents(evs, d, weekEnd)
            var headed = false
            var j = 0
            while (j < list.size) {
                if (hidden > 0) { hidden += list.size - j; break }
                val lastRow = j == list.size - 1 && lastDay
                val reserve = if (cols.last && !lastRow) WidgetUi.MORE else 0
                val head = if (headed) 0 else 26
                if (cols.left < head + 45 + reserve) {
                    if (cols.next()) { headed = false; continue }
                    hidden += list.size - j
                    break
                }
                if (!headed) {
                    val h = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_row_day))
                    val label = when (d) {
                        today -> "${json?.optString("today").orEmpty()}, ${SimpleDateFormat("d MMM", locale).format(Date(d))}"
                        else -> SimpleDateFormat("EEE, d MMM", locale).format(Date(d))
                    }
                    h.setTextViewText(R.id.row_text, label)
                    h.setOnClickPendingIntent(R.id.row_text, nav(context, id, "day", d, 20 + k))
                    cols.add(h, 26)
                    headed = true
                } else {
                    cols.add(WidgetUi.divider(context), 1)
                }
                val row = eventRow(context, json, locale, list[j], d, System.currentTimeMillis())
                clickable(context, row, id, list[j], k++)
                cols.add(row, 45)
                added++
                j++
            }
            d = WidgetUi.addDays(d, 1)
        }
        if (added == 0 && hidden == 0) {
            cols.add(WidgetUi.note(context, json?.optString("freeWeek")?.takeIf { it.isNotEmpty() }
                ?: json?.optString("free").orEmpty().ifEmpty { context.getString(R.string.widget_open_app) }), WidgetUi.MORE)
        } else if (hidden > 0) {
            cols.add(more(context, json, hidden), WidgetUi.MORE)
        }
    }

    private fun isLastWithEvents(evs: List<Ev>, day: Long, weekEnd: Long): Boolean {
        var d = WidgetUi.addDays(day, 1)
        while (d < weekEnd) {
            if (on(evs, d).isNotEmpty()) return false
            d = WidgetUi.addDays(d, 1)
        }
        return true
    }

    /**
     * [container] — куда строить; [sel] — выбранный день (месяц со встречами
     * дня, 1.6.49): строки постоянной высоты ([stretch] — на всю высоту:
     * сетка слева в широком виджете, 30.11.2026), сегодня — заливкой акцента,
     * выбранный — светлой; нажатие на день — выбрать, на выбранный — вид
     * «День». null — сетка на весь виджет, нажатие — вид «День», как раньше.
     */
    private fun renderMonth(
        context: Context, v: RemoteViews, id: Int, locale: Locale,
        evs: List<Ev>, anchor: Long, today: Long, container: Int, sel: Long?,
        weekend: Set<Int> = setOf(Calendar.SATURDAY, Calendar.SUNDAY),
        weekNums: Boolean = false,
        stretch: Boolean = false,
    ) {
        val c = Calendar.getInstance()
        c.timeInMillis = anchor
        c.set(Calendar.DAY_OF_MONTH, 1)
        val month = c.get(Calendar.MONTH)
        val first = WidgetUi.startOfDay(c.timeInMillis)
        val fdw = c.firstDayOfWeek
        while (c.get(Calendar.DAY_OF_WEEK) != fdw) c.add(Calendar.DAY_OF_YEAR, -1)
        val gridStart = WidgetUi.startOfDay(c.timeInMillis)

        // Дни недели.
        val head = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_month_head))
        val headIds = intArrayOf(R.id.mh0, R.id.mh1, R.id.mh2, R.id.mh3, R.id.mh4, R.id.mh5, R.id.mh6)
        val wd = SimpleDateFormat("EE", locale)
        for (i in 0..6) {
            val d = WidgetUi.addDays(gridStart, i)
            head.setTextViewText(headIds[i], WidgetUi.cap(wd.format(Date(d)), locale).trimEnd('.'))
            if (isWeekend(d, weekend)) WidgetUi.textColor(context, head, headIds[i], R.color.widget_weekend)
        }
        if (weekNums) head.setViewVisibility(R.id.mhw, View.VISIBLE)
        v.addView(container, head)

        // Строки недель: столько, сколько занимает месяц (5 или 6).
        val cellIds = intArrayOf(R.id.mc0, R.id.mc1, R.id.mc2, R.id.mc3, R.id.mc4, R.id.mc5, R.id.mc6)
        val cal = Calendar.getInstance()
        var day = gridStart
        var k = 0
        for (w in 0 until 6) {
            cal.timeInMillis = day
            if (w >= 4 && cal.get(Calendar.MONTH) != month && day > first) break
            val row = RemoteViews(context.packageName, WidgetUi.layout(context,
                if (sel == null || stretch) R.layout.widget_month_row else R.layout.widget_month_row_fixed))
            // Номер недели — столбцом слева, как в сетке месяца приложения;
            // второй строкой — пусто, чтобы число стояло вровень с датами.
            if (weekNums) {
                val wn = SpannableStringBuilder(isoWeek(day).toString())
                wn.setSpan(RelativeSizeSpan(0.75f), 0, wn.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                wn.append("\n ")
                row.setTextViewText(R.id.mcw, wn)
                row.setViewVisibility(R.id.mcw, View.VISIBLE)
            }
            for (i in 0..6) {
                cal.timeInMillis = day
                val inMonth = cal.get(Calendar.MONTH) == month
                val sb = SpannableStringBuilder(cal.get(Calendar.DAY_OF_MONTH).toString())
                if (day == today || day == sel) sb.setSpan(StyleSpan(Typeface.BOLD), 0, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                sb.append("\n")
                val d = dots(on(evs, day))
                val s = sb.length
                sb.append(if (d.isEmpty()) " " else d)
                // Точки крупнее (18.11.2026: «добавить отображение цветом»).
                sb.setSpan(RelativeSizeSpan(0.8f), s, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                row.setTextViewText(cellIds[i], sb)
                if (sel == null) {
                    if (day == today) row.setInt(cellIds[i], "setBackgroundResource", WidgetUi.drawable(context, R.drawable.widget_today_cell))
                    if (!inMonth) WidgetUi.textColor(context, row, cellIds[i], R.color.widget_muted)
                    else if (isWeekend(day, weekend)) WidgetUi.textColor(context, row, cellIds[i], R.color.widget_weekend)
                    row.setOnClickPendingIntent(cellIds[i], nav(context, id, "day", day, 30 + k++))
                } else {
                    when {
                        day == today -> {
                            row.setInt(cellIds[i], "setBackgroundResource", WidgetUi.drawable(context, R.drawable.widget_day_today))
                            WidgetUi.textColor(context, row, cellIds[i], R.color.widget_on_accent)
                        }
                        day == sel -> {
                            row.setInt(cellIds[i], "setBackgroundResource", WidgetUi.drawable(context, R.drawable.widget_day_sel))
                            if (isWeekend(day, weekend)) WidgetUi.textColor(context, row, cellIds[i], R.color.widget_weekend)
                        }
                        !inMonth -> WidgetUi.textColor(context, row, cellIds[i], R.color.widget_muted)
                        isWeekend(day, weekend) -> WidgetUi.textColor(context, row, cellIds[i], R.color.widget_weekend)
                    }
                    // Выбранный день — ещё раз: его вид «День».
                    row.setOnClickPendingIntent(cellIds[i], nav(context, id, if (day == sel) "day" else "sel", day, 30 + k++))
                }
                day = WidgetUi.addDays(day, 1)
            }
            v.addView(container, row)
        }
    }
}

// ════════════════════════════════════════════════════════════════════════
// «Заметки»
// ════════════════════════════════════════════════════════════════════════

/**
 * «Заметки»: последние заметки карточкой (заголовок и первая строка),
 * нажатие — заметка, «+» — новая, виджет — список заметок. С PIN-кодом
 * приложение передаёт только число заметок.
 */
class NotesWidget : OgnelissWidget() {
    companion object {
        private const val KEY = "flutter.widget_notes"
        fun refreshAll(context: Context) = NotesWidget().drawAll(context)
    }

    override fun render(context: Context, manager: AppWidgetManager, id: Int, land: Boolean): RemoteViews {
        val v = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_notes))
        WidgetUi.background(context, v, R.id.note_root, R.id.note_list)
        val json = WidgetUi.json(context, KEY)
        json?.optString("title")?.takeIf { it.isNotEmpty() }?.let { v.setTextViewText(R.id.note_title, it) }
        WidgetUi.text(v, R.id.note_badge, json?.optString("count"))
        v.setContentDescription(R.id.note_action, json?.optString("add").orEmpty())
        v.setOnClickPendingIntent(R.id.note_root, WidgetBridge.open(context, "notes", WidgetUi.req(id, 0, 1)))
        v.setOnClickPendingIntent(R.id.note_action, WidgetBridge.open(context, "newnote", WidgetUi.req(id, 0, 2)))

        v.removeAllViews(R.id.note_list)
        val items = json?.optJSONArray("items")
        if (items == null || items.length() == 0) {
            v.addView(R.id.note_list, WidgetUi.note(context,
                json?.optString("empty")?.takeIf { it.isNotEmpty() } ?: context.getString(R.string.widget_open_app)))
            return v
        }
        val height = WidgetUi.heightDp(manager, id, 180, land)
        val cap = WidgetUi.fit(height - WidgetUi.PAD - WidgetUi.HEADER - WidgetUi.GAP - WidgetUi.CARD_PAD, 49, 10)
        for (i in 0 until minOf(items.length(), cap)) {
            val item = items.optJSONObject(i) ?: continue
            if (i > 0) v.addView(R.id.note_list, WidgetUi.divider(context))
            val row = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_row_note))
            row.setTextViewText(R.id.nt_title, item.optString("s"))
            WidgetUi.text(row, R.id.nt_prev, item.optString("p"))
            val open = item.optString("open")
            if (open.isNotEmpty()) {
                row.setOnClickPendingIntent(R.id.nt_row, WidgetBridge.open(context, open, WidgetUi.req(id, 10, i)))
            }
            v.addView(R.id.note_list, row)
        }
        return v
    }
}

// ════════════════════════════════════════════════════════════════════════
// «Задачи»
// ════════════════════════════════════════════════════════════════════════

/**
 * «Задачи» (08.11.2026, план п. 8.4): открытые задачи всех ящиков —
 * просроченные и с ближайшим сроком сверху. Галочка — «Выполнено» (та же
 * очередь, что у «Моего дня»: Dart отмечает задачу TaskActionsService.setDone),
 * строка — задача в приложении, «+» — окно «Создать» в режиме задачи.
 */
class TasksWidget : OgnelissWidget() {
    companion object {
        private const val KEY = "flutter.widget_tasks"
        private const val MYDAY = "flutter.widget_myday"
        private const val QUEUE = "flutter.widget_mail_queue"
        private const val PREFS = "FlutterSharedPreferences"
        private const val ACTION_TASK = "com.ogneliss.mail.TASKS_DONE"
        fun refreshAll(context: Context) = TasksWidget().drawAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_TASK) {
            super.onReceive(context, intent)
            return
        }
        val taskId = intent.getStringExtra("id") ?: return
        val acc = intent.getStringExtra("acc") ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val queue = prefs.getString(QUEUE, null)?.let { runCatching { JSONArray(it) }.getOrNull() } ?: JSONArray()
        queue.put(JSONObject().put("op", "task").put("id", taskId).put("acc", acc).put("at", System.currentTimeMillis()))
        val edit = prefs.edit().putString(QUEUE, queue.toString())
        // Задача — сразу из обоих виджетов («Задачи» и «Мой день»).
        for (key in listOf(KEY, MYDAY)) {
            WidgetUi.json(context, key)?.let { json ->
                if (WidgetUi.dropTask(json, taskId, acc)) {
                    if (key == KEY) {
                        val n = json.optString("count").toIntOrNull()
                        if (n != null) json.put("count", if (n > 1) (n - 1).toString() else "")
                    }
                    edit.putString(key, json.toString())
                }
            }
        }
        edit.commit()
        runCatching { refreshAll(context.applicationContext) }
        runCatching { MyDayWidget.refreshAll(context.applicationContext) }
        // Приложение в процессе — разбирает оно, иначе фоновая задача
        // (WidgetQueue.kt; раньше здесь запускался весь движок приложения).
        WidgetQueue.kick(context.applicationContext, "mailAction")
    }

    private fun doneIntent(context: Context, item: JSONObject): PendingIntent {
        val intent = Intent(context, TasksWidget::class.java).apply {
            action = ACTION_TASK
            data = android.net.Uri.parse("ogneliss-tasks://done/${item.optString("acc")}/${item.optString("id")}")
            putExtra("id", item.optString("id"))
            putExtra("acc", item.optString("acc"))
        }
        return PendingIntent.getBroadcast(context, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    override fun render(context: Context, manager: AppWidgetManager, id: Int, land: Boolean): RemoteViews {
        val v = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_tasks))
        WidgetUi.background(context, v, R.id.tk_root, R.id.tk_list)
        val json = WidgetUi.json(context, KEY)
        json?.optString("title")?.takeIf { it.isNotEmpty() }?.let { v.setTextViewText(R.id.tk_title, it) }
        WidgetUi.text(v, R.id.tk_badge, json?.optString("count"))
        v.setContentDescription(R.id.tk_action, json?.optString("add").orEmpty())
        v.setOnClickPendingIntent(R.id.tk_root, WidgetBridge.open(context, "tasks", WidgetUi.req(id, 0, 1)))
        v.setOnClickPendingIntent(R.id.tk_action, PendingIntent.getActivity(context, WidgetUi.req(id, 0, 2),
            QuickCreateActivity.intent(context, System.currentTimeMillis()).apply {
                putExtra(QuickCreateActivity.EXTRA_TASK, true)
                data = android.net.Uri.parse("ogneliss-widget://newtask/$id")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))

        v.removeAllViews(R.id.tk_list)
        val items = json?.optJSONArray("items")
        if (items == null || items.length() == 0) {
            v.addView(R.id.tk_list, WidgetUi.note(context,
                json?.optString("empty")?.takeIf { it.isNotEmpty() } ?: context.getString(R.string.widget_open_app)))
            return v
        }
        val height = WidgetUi.heightDp(manager, id, 180, land)
        val cap = WidgetUi.fit(height - WidgetUi.PAD - WidgetUi.HEADER - WidgetUi.GAP - WidgetUi.CARD_PAD, 47, 12)
        val done = json.optString("done")
        for (i in 0 until minOf(items.length(), cap)) {
            val item = items.optJSONObject(i) ?: continue
            if (i > 0) v.addView(R.id.tk_list, WidgetUi.divider(context))
            val row = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_row_task))
            row.setTextViewText(R.id.tk_text, item.optString("s"))
            WidgetUi.text(row, R.id.tk_due, item.optString("d"))
            if (item.optBoolean("od")) WidgetUi.textColor(context, row, R.id.tk_due, R.color.widget_warn)
            row.setImageViewResource(R.id.tk_done, WidgetUi.drawable(context, R.drawable.widget_ic_done))
            row.setContentDescription(R.id.tk_done, done)
            if (item.optString("id").isNotEmpty() && item.optString("acc").isNotEmpty()) {
                row.setOnClickPendingIntent(R.id.tk_done, doneIntent(context, item))
            }
            val open = item.optString("open")
            if (open.isNotEmpty()) {
                row.setOnClickPendingIntent(R.id.tk_row, WidgetBridge.open(context, open, WidgetUi.req(id, 10, i)))
            }
            v.addView(R.id.tk_list, row)
        }
        return v
    }
}

// ════════════════════════════════════════════════════════════════════════
// «Непрочитанные» 1×1
// ════════════════════════════════════════════════════════════════════════

/**
 * Мини-виджет 1×1 (план 08.11.2026, п. 8.5): значок почты и число
 * непрочитанных — то же, что в шапке виджета «Почта» (тот же JSON
 * flutter.widget_mail и тот же фильтр). Нажатие — «Входящие». Обновляется
 * вместе с «Почтой» (refresh канала ogneliss/widget и действия в виджете).
 */
class MailCountWidget : OgnelissWidget() {
    companion object {
        private const val KEY = "flutter.widget_mail"
        fun refreshAll(context: Context) = MailCountWidget().drawAll(context)
    }

    override fun render(context: Context, manager: AppWidgetManager, id: Int, land: Boolean): RemoteViews {
        val v = RemoteViews(context.packageName, WidgetUi.layout(context, R.layout.widget_mail_count))
        WidgetUi.background(context, v, R.id.mc_root)
        val json = WidgetUi.json(context, KEY)
        val count = json?.optString("count").orEmpty()
        WidgetUi.text(v, R.id.mc_count, count)
        val label = context.getString(R.string.widget_count_label)
        v.setContentDescription(R.id.mc_root, if (count.isEmpty()) label else "$label: $count")
        v.setOnClickPendingIntent(R.id.mc_root, WidgetBridge.open(context, "mail", WidgetUi.req(id, 0, 1)))
        return v
    }
}

/**
 * Канал ogneliss/widget: «refresh» — перерисовать виджеты; «take» — какой
 * экран открыть по нажатию на виджет (холодный запуск). Если приложение уже
 * открыто, Dart получает «open» и забирает значение тем же «take».
 */
object WidgetBridge {
    const val EXTRA = "ogneliss_widget"

    @Volatile
    private var pending: String? = null
    private var channel: MethodChannel? = null

    fun register(messenger: BinaryMessenger, context: Context) {
        val app = context.applicationContext
        channel = MethodChannel(messenger, "ogneliss/widget").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "refresh" -> {
                        runCatching { MyDayWidget.refreshAll(app) }
                        runCatching { MailWidget.refreshAll(app) }
                        runCatching { MailCountWidget.refreshAll(app) }
                        runCatching { TasksWidget.refreshAll(app) }
                        runCatching { CalendarWidget.refreshAll(app) }
                        runCatching { NotesWidget.refreshAll(app) }
                        result.success(null)
                    }
                    "take" -> {
                        val t = pending
                        pending = null
                        result.success(t)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** Нажатие на виджет: открыть приложение и передать, какой экран показать. */
    fun open(context: Context, type: String, request: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            // Своё действие на каждое нажатие: иначе система склеит PendingIntent
            // и все строки откроют одно и то же письмо.
            action = "com.ogneliss.mail.WIDGET_$request"
            putExtra(EXTRA, type)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(context, request, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    /**
     * Нажатие на виджет или ярлык значка (extra [EXTRA]) и Google Ассистент
     * (App Actions, 1.9.x, res/xml/shortcuts.xml). Экран ждёт в [pending],
     * пока Dart не заберёт его «take», — и при холодном запуске.
     */
    fun handle(intent: Intent?) {
        if (intent == null) return
        val type = intent.getStringExtra(EXTRA) ?: assistantType(intent) ?: return
        intent.removeExtra(EXTRA)
        pending = type
        runCatching { channel?.invokeMethod("open", null) }
    }

    /** Действие Ассистента → экран для Dart (lib/core/platform/assistant_actions.dart):
     *  GET_THING — «search?q=…», OPEN_APP_FEATURE — «feature?f=…» (id ярлыка
     *  или слова человека). */
    private fun assistantType(intent: Intent): String? {
        if (intent.action != ASSISTANT) return null
        val q = intent.getStringExtra("q")
        val f = intent.getStringExtra("feature")
        intent.removeExtra("q")
        intent.removeExtra("feature")
        return when {
            q != null -> Uri.Builder().path("search").appendQueryParameter("q", q).build().toString()
            f != null -> Uri.Builder().path("feature").appendQueryParameter("f", f).build().toString()
            else -> null
        }
    }

    private const val ASSISTANT = "com.ogneliss.mail.ASSISTANT"
}
