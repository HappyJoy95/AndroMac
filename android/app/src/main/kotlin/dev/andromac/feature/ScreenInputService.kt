// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

package dev.andromac.feature

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.graphics.PointF
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityEvent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** Only injects user gestures into the current approved full-screen share. No node or event access. */
class ScreenInputService : AccessibilityService() {
    companion object {
        var active by mutableStateOf<ScreenInputService?>(null)
            private set
    }
    override fun onServiceConnected() { active = this }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) = Unit
    override fun onInterrupt() = reset()
    override fun onDestroy() {
        active = null
        ScreenShare.request?.takeIf { it.control }?.viewOnly(this)
        super.onDestroy()
    }

    private var last: PointF? = null
    private var stroke: GestureDescription.StrokeDescription? = null
    private var sending = false
    private var pending: PointF? = null
    private var release = false
    private var generation = 0

    fun reset() {
        generation++
        stroke = null
        last = null
        pending = null
        sending = false
        release = false
    }

    fun input(op: String, x: Float, y: Float) {
        val point = PointF(x, y)
        when (op) {
            "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
            "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
            "down" -> {
                reset()
                last = point
                advance(point)
            }
            "move", "up" -> {
                if (last == null) return
                release = op == "up"
                if (sending) pending = point else advance(point)
            }
            "tap", "long", "scrollUp", "scrollDown" -> {
                val scroll = op.startsWith("scroll")
                if (scroll && sending) return
                reset()
                val path = Path().apply { moveTo(x, y) }
                if (scroll) {
                    val height = resources.displayMetrics.heightPixels.toFloat()
                    val delta = if (op == "scrollDown") -0.24f else 0.24f
                    path.lineTo(x, (y + delta * height).coerceIn(1f, height - 1f))
                }
                val duration = when {
                    scroll -> 105L
                    op == "long" -> ViewConfiguration.getLongPressTimeout() + 100L
                    else -> 45L
                }
                dispatch(GestureDescription.StrokeDescription(path, 0, duration))
            }
        }
    }

    // The next segment must start at exactly the previous end. Keep the latest position and the up.
    private fun advance(to: PointF) {
        val from = last ?: return
        val path = Path().apply { moveTo(from.x, from.y); lineTo(to.x, to.y) }
        val next = stroke?.continueStroke(path, 0, 16, !release)
            ?: GestureDescription.StrokeDescription(path, 0, 16, !release)
        stroke = if (release) null else next
        last = if (release) null else to
        dispatch(next)
    }

    private fun dispatch(segment: GestureDescription.StrokeDescription) {
        val current = generation
        sending = true
        val callback = object : GestureResultCallback() {
            override fun onCompleted(gestureDescription: GestureDescription) {
                if (current != generation) return
                sending = false
                val next = pending ?: return
                pending = null
                advance(next)
            }
            override fun onCancelled(gestureDescription: GestureDescription) {
                if (current == generation) reset()
            }
        }
        if (!dispatchGesture(GestureDescription.Builder().addStroke(segment).build(), callback, null)) reset()
    }
}
