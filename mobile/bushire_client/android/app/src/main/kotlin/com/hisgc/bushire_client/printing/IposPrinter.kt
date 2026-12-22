package com.hisgc.bushire_client.printing

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.graphics.Bitmap
import android.os.IBinder
import com.iposprinter.iposprinterservice.IPosPrinterCallback
import com.iposprinter.iposprinterservice.IPosPrinterService
import java.io.IOException
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Client for the built-in iPOS 58mm thermal printer service found on Q3I /
 * k80_bsp POS terminals (com.iposprinter.iposprinterservice).
 */
class IposPrinter(context: Context) {
    private val appContext = context.applicationContext
    private var service: IPosPrinterService? = null
    private var connection: ServiceConnection? = null

    @Throws(IOException::class)
    fun connect(timeoutMs: Long = 3500L) {
        if (service != null) return
        val latch = CountDownLatch(1)
        val conn = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                service = IPosPrinterService.Stub.asInterface(binder)
                latch.countDown()
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                service = null
            }
        }
        connection = conn
        val intent = Intent(SERVICE_ACTION).setPackage(SERVICE_PACKAGE)
        val bound = try {
            appContext.bindService(intent, conn, Context.BIND_AUTO_CREATE)
        } catch (e: SecurityException) {
            connection = null
            throw IOException("Cannot bind to the built-in printer service: ${e.message}", e)
        }
        if (!bound) {
            connection = null
            throw IOException("Built-in printer service is not installed on this device")
        }
        try {
            if (!latch.await(timeoutMs, TimeUnit.MILLISECONDS)) {
                disconnect()
                throw IOException("Timed out connecting to the built-in printer")
            }
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
            disconnect()
            throw IOException("Interrupted while connecting to the built-in printer", e)
        }
        if (service == null) {
            disconnect()
            throw IOException("Built-in printer service returned no binder")
        }
    }

    fun disconnect() {
        connection?.let { conn ->
            try {
                appContext.unbindService(conn)
            } catch (_: IllegalArgumentException) {
                // Already unbound.
            }
        }
        connection = null
        service = null
    }

    @Throws(IOException::class)
    fun status(): Int {
        val svc = service ?: throw IOException("Built-in printer is not connected")
        return try {
            svc.printerStatusCompat()
        } catch (e: Exception) {
            throw IOException(e.message ?: "Could not read printer status", e)
        }
    }

    private fun IPosPrinterService.printerStatusCompat(): Int = getPrinterStatus()

    @Throws(IOException::class)
    fun printMonoBitmap(mono: Bitmap) {
        val svc = service ?: throw IOException("Built-in printer is not connected")
        if (mono.height <= 0) return
        if (mono.width != TicketBitmapRenderer.PRINTER_WIDTH_DOTS) {
            throw IOException("Unexpected bitmap width ${mono.width}")
        }
        val chunkRows = 180
        var y = 0
        while (y < mono.height) {
            val rows = minOf(chunkRows, mono.height - y)
            val chunk = Bitmap.createBitmap(mono, 0, y, mono.width, rows)
            try {
                val cb = ResultCallback()
                svc.printBitmap(0, BITMAP_SIZE_UNITS, chunk, cb)
                checkCallback(cb)
            } catch (e: Exception) {
                throw IOException(e.message ?: "Failed to send print data", e)
            } finally {
                chunk.recycle()
            }
            y += chunkRows
        }
    }

    @Throws(IOException::class)
    fun finish(feedRows: Int) {
        val svc = service ?: throw IOException("Built-in printer is not connected")
        try {
            val cb = ResultCallback()
            svc.printerPerformPrint(feedRows, cb)
            checkCallback(cb)
        } catch (e: Exception) {
            throw IOException(e.message ?: "Failed to finish print job", e)
        }
    }

    private fun checkCallback(cb: ResultCallback) {
        val result = cb.result ?: return
        val lower = result.lowercase(Locale.US)
        val check = lower.replace("no error", "")
        if (check.contains("paper") || check.contains("error") || check.contains("null") ||
            check.contains("range") || check.contains("destroy") || check.contains("cover")
        ) {
            throw IOException("Printer error: $result")
        }
    }

    private class ResultCallback : IPosPrinterCallback.Stub() {
        @Volatile
        var result: String? = null

        @Volatile
        var runResult: Boolean = true

        override fun onRunResult(isSuccess: Boolean) {
            runResult = isSuccess
        }

        override fun onReturnString(value: String?) {
            result = value
        }
    }

    companion object {
        const val SERVICE_PACKAGE = "com.iposprinter.iposprinterservice"
        const val SERVICE_ACTION = "com.iposprinter.iposprinterservice.IPosPrintService"
        const val BITMAP_SIZE_UNITS = 16

        fun isServiceAvailable(context: Context): Boolean {
            val intent = Intent(SERVICE_ACTION).setPackage(SERVICE_PACKAGE)
            return try {
                context.packageManager.resolveService(intent, 0) != null
            } catch (_: Exception) {
                true // Package visibility may hide resolveService; let bindService decide.
            }
        }

        fun statusText(status: Int): String = when (status) {
            0 -> "Ready"
            1 -> "Out of paper"
            2 -> "Print head is too hot"
            3 -> "Printer motor is too hot"
            4 -> "Paper cover is open"
            10 -> "Low battery"
            else -> "Printer not ready (status $status)"
        }
    }
}
