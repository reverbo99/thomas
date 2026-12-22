package com.hisgc.bushire_client.printing

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import kotlin.math.max
import kotlin.math.min

/**
 * Renders a [TicketPrintPayload] into a 384-dot-wide monochrome bitmap for the
 * built-in 58mm iPOS thermal printer.
 */
object TicketBitmapRenderer {
    const val PRINTER_WIDTH_DOTS = 384
    private const val MAX_HEIGHT = 2600
    private const val PAD = 14
    private const val CONTENT_WIDTH = PRINTER_WIDTH_DOTS - PAD * 2
    private const val BLACK_THRESHOLD = 176

    fun render(payload: TicketPrintPayload): Bitmap? {
        val bitmap = Bitmap.createBitmap(PRINTER_WIDTH_DOTS, MAX_HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawColor(Color.WHITE)

        // Anti-aliasing is disabled so glyphs stay crisp after thresholding.
        val titlePaint = textPaint(27f, bold = true)
        val subtitlePaint = textPaint(15f, bold = false)
        val codePaint = textPaint(29f, bold = true, mono = true)
        val badgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 15f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val headlinePaint = textPaint(18f, bold = true)
        val subheadlinePaint = textPaint(15f, bold = false)
        val sectionTitlePaint = textPaint(16f, bold = true)
        val labelPaint = textPaint(15f, bold = false)
        val valuePaint = textPaint(15f, bold = true)
        val totalLabelPaint = textPaint(17f, bold = true)
        val totalValuePaint = textPaint(21f, bold = true)
        val footerPaint = textPaint(13f, bold = false)
        val dividerPaint = Paint().apply {
            color = Color.BLACK
            strokeWidth = 2f
        }

        var y = PAD.toFloat()

        y = drawCentered(canvas, payload.title, titlePaint, y)
        if (payload.subtitle.isNotEmpty()) {
            y += 2f
            y = drawCentered(canvas, payload.subtitle, subtitlePaint, y)
        }

        if (payload.badge.isNotEmpty()) {
            y += 8f
            val textWidth = badgePaint.measureText(payload.badge)
            val boxWidth = min(CONTENT_WIDTH.toFloat(), textWidth + 28f)
            val boxHeight = 26f
            val left = (PRINTER_WIDTH_DOTS - boxWidth) / 2f
            canvas.drawRect(left, y, left + boxWidth, y + boxHeight, dividerPaint)
            val baseline = y + boxHeight / 2f - (badgePaint.ascent() + badgePaint.descent()) / 2f
            canvas.drawText(payload.badge, (PRINTER_WIDTH_DOTS - textWidth) / 2f, baseline, badgePaint)
            y += boxHeight + 8f
        }

        if (payload.code.isNotEmpty()) {
            y = drawCentered(canvas, payload.code, codePaint, y)
            y += 2f
        }
        if (payload.headline.isNotEmpty()) {
            y = drawCentered(canvas, payload.headline, headlinePaint, y, lineSpacing = 3f)
        }
        if (payload.subheadline.isNotEmpty()) {
            y += 2f
            y = drawCentered(canvas, payload.subheadline, subheadlinePaint, y)
        }

        if (payload.sections.isNotEmpty() || payload.totalLabel.isNotEmpty()) {
            y += 8f
            y = drawDivider(canvas, y, dividerPaint)
            y += 8f
        }

        payload.sections.forEachIndexed { index, section ->
            if (section.title.isNotEmpty()) {
                y = drawWrapped(canvas, section.title.uppercase(), sectionTitlePaint, PAD.toFloat(), y, CONTENT_WIDTH.toFloat(), Paint.Align.LEFT)
                y += 3f
            }
            section.lines.forEach { line ->
                y = drawRow(canvas, line.label, line.value, labelPaint, valuePaint, y)
            }
            if (index < payload.sections.lastIndex) {
                y += 6f
            }
        }

        if (payload.totalLabel.isNotEmpty() || payload.totalValue.isNotEmpty()) {
            y += 6f
            y = drawDivider(canvas, y, dividerPaint)
            y += 8f
            y = drawRow(canvas, payload.totalLabel, payload.totalValue, totalLabelPaint, totalValuePaint, y)
        }

        if (payload.footer.isNotEmpty()) {
            y += 8f
            y = drawDivider(canvas, y, dividerPaint)
            y += 8f
            payload.footer.forEach { line ->
                y = drawCentered(canvas, line, footerPaint, y, lineSpacing = 2f)
            }
        }

        if (payload.qrData.isNotEmpty() && payload.qrSize > 0 && payload.qrRows.size >= payload.qrSize) {
            y += 10f
            y = drawQr(canvas, payload, y, dividerPaint)
        }

        val usedHeight = min(MAX_HEIGHT, max(1, (y + 14f).toInt()))
        val source = Bitmap.createBitmap(bitmap, 0, 0, PRINTER_WIDTH_DOTS, usedHeight)
        bitmap.recycle()

        if (y + 4f > MAX_HEIGHT) {
            // Extremely long ticket: keep what fits rather than failing silently.
            source.recycle()
            return null
        }
        return toMonochrome(source)
    }

    private fun textPaint(size: Float, bold: Boolean, mono: Boolean = true): Paint {
        return Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            textSize = size
            typeface = Typeface.create(
                if (mono) Typeface.MONOSPACE else Typeface.DEFAULT,
                if (bold) Typeface.BOLD else Typeface.NORMAL,
            )
            isSubpixelText = false
        }
    }

    private fun wrapText(text: String, paint: Paint, maxWidth: Float): List<String> {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return listOf("")
        val lines = mutableListOf<String>()
        var remaining = trimmed
        while (remaining.isNotEmpty()) {
            val count = paint.breakText(remaining, true, maxWidth, null).coerceAtLeast(1)
            var cut = count
            if (cut < remaining.length) {
                val lastSpace = remaining.substring(0, cut).lastIndexOf(' ')
                if (lastSpace > 0) cut = lastSpace
            }
            lines.add(remaining.substring(0, cut).trim())
            remaining = remaining.substring(cut).trimStart()
        }
        return lines
    }

    private fun drawWrapped(
        canvas: Canvas,
        text: String,
        paint: Paint,
        x: Float,
        y: Float,
        maxWidth: Float,
        align: Paint.Align,
    ): Float {
        val lines = wrapText(text, paint, maxWidth)
        val lineHeight = paint.descent() - paint.ascent() + 2f
        var cursor = y
        for (line in lines) {
            val drawX = when (align) {
                Paint.Align.CENTER -> x + (maxWidth - paint.measureText(line)) / 2f
                Paint.Align.RIGHT -> x + maxWidth - paint.measureText(line)
                else -> x
            }
            canvas.drawText(line, drawX, cursor - paint.ascent(), paint)
            cursor += lineHeight
        }
        return cursor
    }

    private fun drawCentered(
        canvas: Canvas,
        text: String,
        paint: Paint,
        y: Float,
        lineSpacing: Float = 0f,
    ): Float {
        val endY = drawWrapped(
            canvas,
            text,
            paint,
            PAD.toFloat(),
            y,
            CONTENT_WIDTH.toFloat(),
            Paint.Align.CENTER,
        )
        return endY + lineSpacing
    }

    private fun drawRow(
        canvas: Canvas,
        label: String,
        value: String,
        labelPaint: Paint,
        valuePaint: Paint,
        y: Float,
    ): Float {
        val labelWidth = CONTENT_WIDTH * 0.42f
        val valueWidth = CONTENT_WIDTH - labelWidth - 6f
        val labelLines = if (label.isEmpty()) emptyList() else wrapText(label, labelPaint, labelWidth)
        val valueLines = if (value.isEmpty()) emptyList() else wrapText(value, valuePaint, valueWidth)
        val rows = max(1, max(labelLines.size, valueLines.size))
        val labelHeight = labelPaint.descent() - labelPaint.ascent() + 2f
        val valueHeight = valuePaint.descent() - valuePaint.ascent() + 2f
        var cursor = y
        for (i in 0 until rows) {
            if (i < labelLines.size) {
                canvas.drawText(
                    labelLines[i],
                    PAD.toFloat(),
                    cursor - labelPaint.ascent(),
                    labelPaint,
                )
            }
            if (i < valueLines.size) {
                val line = valueLines[i]
                val x = PAD + CONTENT_WIDTH - valuePaint.measureText(line)
                canvas.drawText(line, x, cursor - valuePaint.ascent(), valuePaint)
            }
            cursor += max(labelHeight, valueHeight)
        }
        return cursor + 1f
    }

    private fun drawDivider(canvas: Canvas, y: Float, paint: Paint): Float {
        var x = PAD
        while (x < PRINTER_WIDTH_DOTS - PAD) {
            val end = min(x + 4, PRINTER_WIDTH_DOTS - PAD)
            canvas.drawRect(x.toFloat(), y, end.toFloat(), y + 1.5f, paint)
            x += 8
        }
        return y + 4f
    }

    private fun drawQr(
        canvas: Canvas,
        payload: TicketPrintPayload,
        y: Float,
        paint: Paint,
    ): Float {
        val quiet = 10
        val available = CONTENT_WIDTH - quiet * 2
        val module = max(2, min(8, available / payload.qrSize))
        val side = module * payload.qrSize
        val left = (PRINTER_WIDTH_DOTS - side) / 2
        for (row in 0 until payload.qrSize) {
            val bits = payload.qrRows[row]
            for (col in 0 until payload.qrSize) {
                if (col < bits.length && bits[col] == '1') {
                    val x = left + col * module
                    val top = y + row * module
                    canvas.drawRect(
                        x.toFloat(),
                        top,
                        (x + module).toFloat(),
                        (top + module).toFloat(),
                        paint,
                    )
                }
            }
        }
        return y + side + 8f
    }

    /** Converts to pure black/white pixels; the iPOS service prints any non-white dot. */
    private fun toMonochrome(source: Bitmap): Bitmap {
        val width = source.width
        val height = source.height
        val pixels = IntArray(width * height)
        source.getPixels(pixels, 0, width, 0, 0, width, height)
        source.recycle()
        for (i in pixels.indices) {
            val color = pixels[i]
            val r = (color shr 16) and 0xFF
            val g = (color shr 8) and 0xFF
            val b = color and 0xFF
            val luminance = (r * 299 + g * 587 + b * 114) / 1000
            pixels[i] = if (luminance < BLACK_THRESHOLD) Color.BLACK else Color.WHITE
        }
        val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        out.setPixels(pixels, 0, width, 0, 0, width, height)
        return out
    }
}
