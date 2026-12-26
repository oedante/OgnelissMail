package com.ogneliss.mail

import android.view.MotionEvent

/**
 * Перо над экраном (S Pen и другие) — не мышь (26.12.2026, Galaxy S25
 * Ultra: «появляются значки, как при работе с мышью, и остаются, даже если
 * стилус отключён»).
 *
 * Android сообщает о пере у экрана наведением; Flutter принимает его за
 * указатель, а «перо убрали» (ACTION_HOVER_EXIT) не передаёт вовсе — строка
 * под последним местом пера оставалась «под указателем» навсегда. Поэтому
 * наведение пера до Flutter не доходит. Касания и письмо пером — другие
 * события (dispatchTouchEvent), они работают как прежде; наведение пальцем
 * (TalkBack) и мышью — тоже.
 */
object PenHover {
    fun isPenHover(e: MotionEvent): Boolean {
        val hover = when (e.actionMasked) {
            MotionEvent.ACTION_HOVER_ENTER, MotionEvent.ACTION_HOVER_MOVE, MotionEvent.ACTION_HOVER_EXIT -> true
            else -> false
        }
        if (!hover || e.pointerCount == 0) return false
        val tool = e.getToolType(0)
        return tool == MotionEvent.TOOL_TYPE_STYLUS || tool == MotionEvent.TOOL_TYPE_ERASER
    }
}
