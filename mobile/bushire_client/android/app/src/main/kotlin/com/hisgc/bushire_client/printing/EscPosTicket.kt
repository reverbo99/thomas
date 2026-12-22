package com.hisgc.bushire_client.printing

import java.io.ByteArrayOutputStream

/**
 * Builds an ESC/POS byte stream for 58mm Bluetooth thermal printers
 * (32 characters per line, built-in QR command).
 */
object EscPosTicket {
    private const val WIDTH = 32

    private const val ESC = 0x1B
    private const val GS = 0x1D

    fun build(payload: TicketPrintPayload): ByteArray {
        val out = ByteArrayOutputStream()
        // Initialize printer.
        out.write(byteArrayOf(ESC.toByte(), '@'.code.toByte()))

        line(out, payload.title, align = 1, bold = true, size = 0x11)
        if (payload.subtitle.isNotEmpty()) {
            line(out, payload.subtitle, align = 1)
        }
        divider(out)
        if (payload.badge.isNotEmpty()) {
            line(out, payload.badge, align = 1, bold = true)
        }
        if (payload.code.isNotEmpty()) {
            line(out, payload.code, align = 1, bold = true, size = 0x11)
        }
        if (payload.headline.isNotEmpty()) {
            line(out, payload.headline, align = 1, bold = true)
        }
        if (payload.subheadline.isNotEmpty()) {
            line(out, payload.subheadline, align = 1)
        }

        if (payload.sections.isNotEmpty() || payload.totalLabel.isNotEmpty()) {
            divider(out)
        }

        payload.sections.forEach { section ->
            if (section.title.isNotEmpty()) {
                line(out, section.title.uppercase(), bold = true)
            }
            section.lines.forEach { entry ->
                row(out, entry.label, entry.value)
            }
            out.write('\n'.code)
        }

        if (payload.totalLabel.isNotEmpty() || payload.totalValue.isNotEmpty()) {
            divider(out)
            row(out, payload.totalLabel, payload.totalValue, bold = true)
        }

        if (payload.footer.isNotEmpty()) {
            divider(out)
            payload.footer.forEach { line(out, it, align = 1) }
        }

        if (payload.qrData.isNotEmpty()) {
            out.write('\n'.code)
            writeQr(out, payload.qrData, moduleSize = 6)
        }

        // Feed paper and partial cut where supported.
        feed(out, 5)
        out.write(byteArrayOf(GS.toByte(), 'V'.code.toByte(), 'B'.code.toByte(), 0x00))
        return out.toByteArray()
    }

    private fun line(
        out: ByteArrayOutputStream,
        text: String,
        align: Int = 0,
        bold: Boolean = false,
        size: Int = 0x00,
    ) {
        if (text.isBlank()) return
        val maxChars = if ((size and 0x10) != 0) WIDTH / 2 else WIDTH
        val chunks = wrap(text, maxChars)
        out.write(byteArrayOf(ESC.toByte(), 'a'.code.toByte(), align.toByte()))
        out.write(byteArrayOf(ESC.toByte(), 'E'.code.toByte(), (if (bold) 1 else 0).toByte()))
        out.write(byteArrayOf(GS.toByte(), '!'.code.toByte(), size.toByte()))
        chunks.forEach { chunk ->
            out.write(chunk.toByteArray(Charsets.ISO_8859_1))
            out.write('\n'.code)
        }
        out.write(byteArrayOf(GS.toByte(), '!'.code.toByte(), 0x00))
        out.write(byteArrayOf(ESC.toByte(), 'E'.code.toByte(), 0x00))
    }

    private fun row(out: ByteArrayOutputStream, label: String, value: String, bold: Boolean = false) {
        if (label.isEmpty() && value.isEmpty()) return
        out.write(byteArrayOf(ESC.toByte(), 'a'.code.toByte(), 0x00))
        out.write(byteArrayOf(ESC.toByte(), 'E'.code.toByte(), (if (bold) 1 else 0).toByte()))
        if (label.isEmpty()) {
            wrap(value, WIDTH).forEach { out.write(it.toByteArray(Charsets.ISO_8859_1)); out.write('\n'.code) }
        } else if (value.isEmpty()) {
            wrap(label, WIDTH).forEach { out.write(it.toByteArray(Charsets.ISO_8859_1)); out.write('\n'.code) }
        } else {
            val valueLines = wrap(value, WIDTH - 2)
            val first = valueLines.first()
            if (label.length + 1 + first.length <= WIDTH) {
                val padding = WIDTH - label.length - first.length
                out.write("$label${" ".repeat(padding)}$first\n".toByteArray(Charsets.ISO_8859_1))
                valueLines.drop(1).forEach {
                    out.write("  $it\n".toByteArray(Charsets.ISO_8859_1))
                }
            } else {
                wrap(label, WIDTH).forEach {
                    out.write("$it\n".toByteArray(Charsets.ISO_8859_1))
                }
                valueLines.forEach {
                    out.write("  $it\n".toByteArray(Charsets.ISO_8859_1))
                }
            }
        }
        out.write(byteArrayOf(ESC.toByte(), 'E'.code.toByte(), 0x00))
    }

    private fun divider(out: ByteArrayOutputStream) {
        line(out, "-".repeat(WIDTH))
    }

    private fun wrap(text: String, maxChars: Int): List<String> {
        val normalized = text.replace('\n', ' ').trim()
        if (normalized.isEmpty()) return listOf("")
        val limit = maxChars.coerceAtLeast(1)
        val lines = mutableListOf<String>()
        var remaining = normalized
        while (remaining.length > limit) {
            var cut = limit
            val space = remaining.substring(0, limit).lastIndexOf(' ')
            if (space > 0) cut = space
            lines.add(remaining.substring(0, cut).trimEnd())
            remaining = remaining.substring(cut).trimStart()
        }
        if (remaining.isNotEmpty()) lines.add(remaining)
        return lines
    }

    private fun feed(out: ByteArrayOutputStream, lines: Int) {
        out.write(byteArrayOf(ESC.toByte(), 'd'.code.toByte(), lines.coerceIn(0, 255).toByte()))
    }

    private fun writeQr(out: ByteArrayOutputStream, data: String, moduleSize: Int) {
        val bytes = data.toByteArray(Charsets.ISO_8859_1).let { raw ->
            if (raw.size > 2000) raw.copyOf(2000) else raw
        }
        // Model 2.
        out.write(byteArrayOf(GS.toByte(), '('.code.toByte(), 'k'.code.toByte(), 4, 0, 0x31, 0x41, 0x32, 0))
        // Module size.
        out.write(byteArrayOf(GS.toByte(), '('.code.toByte(), 'k'.code.toByte(), 3, 0, 0x31, 0x43, moduleSize.toByte()))
        // Error correction level M.
        out.write(byteArrayOf(GS.toByte(), '('.code.toByte(), 'k'.code.toByte(), 3, 0, 0x31, 0x45, 0x31))
        // Store data.
        val total = bytes.size + 3
        out.write(
            byteArrayOf(
                GS.toByte(), '('.code.toByte(), 'k'.code.toByte(),
                (total and 0xFF).toByte(), ((total shr 8) and 0xFF).toByte(),
                0x31, 0x50, 0x30,
            )
        )
        out.write(bytes)
        // Print symbol.
        out.write(byteArrayOf(GS.toByte(), '('.code.toByte(), 'k'.code.toByte(), 3, 0, 0x31, 0x51, 0x30))
        out.write('\n'.code)
    }
}
