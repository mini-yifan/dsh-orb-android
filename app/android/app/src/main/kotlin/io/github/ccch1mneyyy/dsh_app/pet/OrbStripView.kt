package io.github.ccch1mneyyy.dsh_app.pet

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import io.github.ccch1mneyyy.dsh_app.R
import io.github.ccch1mneyyy.dsh_app.i18n.AppStrings

/**
 * The compact orb stop button: a 48 dp circular overlay surface containing only the stop key.
 */
internal class OrbStripView(
    context: Context,
    private val onStop: () -> Unit,
) : LinearLayout(context) {
    private val palette = OverlayPalette.of(context)
    private val stop = StopKey(context, palette, onStop)

    init {
        orientation = HORIZONTAL
        gravity = Gravity.CENTER
        setPadding(0, 0, 0, 0)
        background = GradientDrawable().apply {
            cornerRadius = context.dp(OrbStripGeometry.STOP_SIZE_DP / 2f).toFloat()
            setColor(palette.fill)
            setStroke(context.dp(1f).coerceAtLeast(1), palette.stroke)
        }
        addView(stop, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
    }

    fun setSide(side: Side, nearInset: Int) = Unit

    fun setLine(text: String) = Unit

    fun setDot(color: Int) = Unit

    fun setStopVisible(on: Boolean) {
        stop.visibility = if (on) VISIBLE else GONE
    }

    /** A 48 dp touch target with a 36 dp disc, as the phone-control capsule's keys. */
    private class StopKey(
        context: Context,
        private val palette: OverlayPalette,
        onClick: () -> Unit,
    ) : View(context) {
        private val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = palette.tonal }
        private val glyph = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = palette.onTonal }

        init {
            isClickable = true
            contentDescription = AppStrings.get(context, R.string.pet_stop)
            setOnClickListener { onClick() }
        }

        override fun onDraw(canvas: Canvas) {
            val cx = width / 2f
            val cy = height / 2f
            canvas.drawCircle(cx, cy, context.dp(18f).toFloat(), disc)
            val s = context.dp(5f).toFloat()
            canvas.drawRoundRect(cx - s, cy - s, cx + s, cy + s, context.dp(1f).toFloat(), context.dp(1f).toFloat(), glyph)
        }
    }
}