package com.ogneliss.mail

/**
 * Отчёт системы о падении в машинном коде (tombstone): Android 12+ отдаёт
 * его в ApplicationExitInfo.traceInputStream в формате protobuf
 * (system/core/debuggerd/proto/tombstone.proto). Здесь — только то, что
 * нужно приложению: сигнал, упавший поток, его стек и сообщение abort.
 *
 * Зачем (2.7.21, журнал владельца 14.12.2026, nubia, Android 15): раньше
 * в отчёт шли строки из всего файла — имена ВСЕХ потоков процесса и все
 * карты памяти. По ним HCPP выключался из-за потока ReleaseCallbackThread и
 * драйвера gralloc, которые есть в любом процессе с окном, хотя упал другой
 * поток. Теперь признаки ищутся только в упавшем потоке.
 *
 * Разбор — без библиотек: в отчёте только varint и строки/вложенные
 * сообщения. Битый или обрезанный файл — null (тогда как раньше).
 */
internal object Tombstone {
    class Crash(
        val signal: String,
        val code: String,
        /** Имя упавшего потока (пусто — система не записала). */
        val thread: String,
        /** Стек упавшего потока сверху вниз: «функция (библиотека)». */
        val frames: List<String>,
        val abort: String,
        /** Пояснения системы («null pointer dereference» и т. п.). */
        val causes: List<String>,
    ) {
        /** Текст для признаков сбоя (HCPP, Impeller): только упавший поток. */
        val text: String
            get() = (listOf(thread, abort) + causes + frames).joinToString(" | ")

        /** Строка для журнала. */
        fun summary(maxFrames: Int = 8): String {
            val sb = StringBuilder()
            sb.append(listOf(signal, code).filter { it.isNotEmpty() }.joinToString(" "))
            if (thread.isNotEmpty()) sb.append(", поток «").append(thread).append('»')
            if (abort.isNotEmpty()) sb.append(" ; abort: ").append(abort.take(300))
            if (causes.isNotEmpty()) sb.append(" ; причина: ").append(causes.joinToString("; ").take(200))
            if (frames.isNotEmpty()) sb.append(" ; стек: ").append(frames.take(maxFrames).joinToString(" ← "))
            return sb.toString()
        }
    }

    fun parse(data: ByteArray): Crash? = try {
        parseTop(data)
    } catch (e: Exception) {
        null
    }

    private class Reader(val b: ByteArray, var pos: Int, val end: Int) {
        fun more() = pos < end

        fun varint(): Long {
            var shift = 0
            var result = 0L
            while (true) {
                if (pos >= end) throw IllegalStateException("eof")
                val x = b[pos++].toInt() and 0xFF
                result = result or ((x and 0x7F).toLong() shl shift)
                if (x and 0x80 == 0) return result
                shift += 7
                if (shift > 63) throw IllegalStateException("varint")
            }
        }

        /** Вложенное сообщение или строка: границы [start, stop). */
        fun bytes(): Reader {
            val len = varint()
            if (len < 0 || len > end - pos) throw IllegalStateException("len")
            val r = Reader(b, pos, pos + len.toInt())
            pos += len.toInt()
            return r
        }

        fun string(): String = bytes().let { String(b, it.pos, it.end - it.pos, Charsets.UTF_8) }

        fun skip(wire: Int) {
            when (wire) {
                0 -> varint()
                1 -> pos += 8
                2 -> bytes()
                5 -> pos += 4
                else -> throw IllegalStateException("wire $wire")
            }
            if (pos > end) throw IllegalStateException("eof")
        }
    }

    private class Thread(val name: String, val frames: List<String>)

    private fun parseTop(data: ByteArray): Crash? {
        val r = Reader(data, 0, data.size)
        var tid = -1L
        var signal = ""
        var code = ""
        var abort = ""
        val causes = mutableListOf<String>()
        val threads = HashMap<Long, Thread>()
        // Отчёт читается не целиком (до 768 КБ): обрезанный хвост — не
        // ошибка, если упавший поток уже прочитан.
        while (r.more()) try {
            val tag = r.varint()
            val field = (tag ushr 3).toInt()
            val wire = (tag and 7).toInt()
            when {
                field == 6 && wire == 0 -> tid = r.varint()
                field == 10 && wire == 2 -> {
                    val s = r.bytes()
                    while (s.more()) {
                        val t = s.varint()
                        val f = (t ushr 3).toInt()
                        val w = (t and 7).toInt()
                        when {
                            f == 2 && w == 2 -> signal = s.string()
                            f == 4 && w == 2 -> code = s.string()
                            else -> s.skip(w)
                        }
                    }
                }
                field == 14 && wire == 2 -> abort = r.string()
                field == 15 && wire == 2 -> {
                    val c = r.bytes()
                    while (c.more()) {
                        val t = c.varint()
                        if ((t ushr 3).toInt() == 1 && (t and 7).toInt() == 2) causes.add(c.string())
                        else c.skip((t and 7).toInt())
                    }
                }
                field == 16 && wire == 2 -> {
                    // map<uint32, Thread>: запись — ключ (1) и значение (2).
                    val e = r.bytes()
                    var key = -1L
                    var thread: Thread? = null
                    while (e.more()) {
                        val t = e.varint()
                        val f = (t ushr 3).toInt()
                        val w = (t and 7).toInt()
                        when {
                            f == 1 && w == 0 -> key = e.varint()
                            f == 2 && w == 2 -> thread = parseThread(e.bytes())
                            else -> e.skip(w)
                        }
                    }
                    if (key >= 0 && thread != null) threads[key] = thread
                }
                else -> r.skip(wire)
            }
            // Потоки (16) идут после сигнала и сообщения abort, а дальше —
            // карты памяти и журналы, они не нужны: упавший поток найден.
            if (field > 16 && tid >= 0 && threads.containsKey(tid)) break
        } catch (e: IllegalStateException) {
            break
        }
        if (signal.isEmpty() && tid < 0) return null
        val crashed = threads[tid]
        return Crash(signal, code, crashed?.name.orEmpty(), crashed?.frames.orEmpty(), abort, causes)
    }

    private fun parseThread(r: Reader): Thread {
        var name = ""
        val frames = mutableListOf<String>()
        while (r.more()) {
            val t = r.varint()
            val f = (t ushr 3).toInt()
            val w = (t and 7).toInt()
            when {
                f == 2 && w == 2 -> name = r.string()
                f == 4 && w == 2 -> frames.add(parseFrame(r.bytes()))
                else -> r.skip(w)
            }
        }
        return Thread(name, frames)
    }

    private fun parseFrame(r: Reader): String {
        var fn = ""
        var file = ""
        while (r.more()) {
            val t = r.varint()
            val f = (t ushr 3).toInt()
            val w = (t and 7).toInt()
            when {
                f == 4 && w == 2 -> fn = r.string()
                f == 6 && w == 2 -> file = r.string()
                else -> r.skip(w)
            }
        }
        val lib = file.substringAfterLast('/')
        val shortFn = fn.take(160)
        return when {
            shortFn.isEmpty() -> lib.ifEmpty { "?" }
            lib.isEmpty() -> shortFn
            else -> "$shortFn ($lib)"
        }
    }
}
