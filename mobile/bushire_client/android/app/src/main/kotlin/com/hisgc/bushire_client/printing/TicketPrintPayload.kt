package com.hisgc.bushire_client.printing

/** One label/value row in a ticket section. */
data class PrintLine(val label: String, val value: String)

/** A titled group of lines on the printed ticket. */
data class PrintSection(val title: String, val lines: List<PrintLine>)

/**
 * Generic ticket/receipt payload sent from Flutter. The same payload feeds
 * bitmap rendering (built-in iPOS) and ESC/POS rendering (Bluetooth).
 */
data class TicketPrintPayload(
    val title: String,
    val subtitle: String,
    val code: String,
    val badge: String,
    val headline: String,
    val subheadline: String,
    val sections: List<PrintSection>,
    val totalLabel: String,
    val totalValue: String,
    val footer: List<String>,
    val qrData: String,
    val qrSize: Int,
    /** Row-major binary matrix strings, each length [qrSize]. */
    val qrRows: List<String>,
) {
    companion object {
        fun fromMap(raw: Map<*, *>): TicketPrintPayload {
            val sections = mutableListOf<PrintSection>()
            val rawSections = raw["sections"] as? List<*>
            rawSections?.forEach { sectionRaw ->
                val sectionMap = sectionRaw as? Map<*, *> ?: return@forEach
                val lines = mutableListOf<PrintLine>()
                (sectionMap["lines"] as? List<*>)?.forEach { lineRaw ->
                    when (lineRaw) {
                        is List<*> -> {
                            val label = lineRaw.getOrNull(0)?.toString() ?: ""
                            val value = lineRaw.getOrNull(1)?.toString() ?: ""
                            if (label.isNotEmpty() || value.isNotEmpty()) {
                                lines.add(PrintLine(label, value))
                            }
                        }
                        is Map<*, *> -> {
                            val label = lineRaw["label"]?.toString() ?: ""
                            val value = lineRaw["value"]?.toString() ?: ""
                            if (label.isNotEmpty() || value.isNotEmpty()) {
                                lines.add(PrintLine(label, value))
                            }
                        }
                    }
                }
                sections.add(
                    PrintSection(
                        title = sectionMap["title"]?.toString() ?: "",
                        lines = lines,
                    )
                )
            }

            val footer = mutableListOf<String>()
            (raw["footer"] as? List<*>)?.forEach { item ->
                val text = item?.toString() ?: ""
                if (text.isNotEmpty()) footer.add(text)
            }

            val qrRows = mutableListOf<String>()
            (raw["qrRows"] as? List<*>)?.forEach { row ->
                qrRows.add(row?.toString() ?: "")
            }
            val qrSize = ((raw["qrSize"] as? Number)?.toInt() ?: 0)
                .coerceAtLeast(0)

            return TicketPrintPayload(
                title = raw["title"]?.toString() ?: "HISGC Tickets",
                subtitle = raw["subtitle"]?.toString() ?: "",
                code = raw["code"]?.toString() ?: "",
                badge = raw["badge"]?.toString() ?: "",
                headline = raw["headline"]?.toString() ?: "",
                subheadline = raw["subheadline"]?.toString() ?: "",
                sections = sections,
                totalLabel = raw["totalLabel"]?.toString() ?: "",
                totalValue = raw["totalValue"]?.toString() ?: "",
                footer = footer,
                qrData = raw["qrData"]?.toString() ?: "",
                qrSize = qrSize,
                qrRows = qrRows,
            )
        }
    }
}
