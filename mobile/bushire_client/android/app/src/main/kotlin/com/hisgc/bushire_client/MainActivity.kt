package com.hisgc.bushire_client

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.hisgc.bushire_client.printing.BluetoothPrinter
import com.hisgc.bushire_client.printing.EscPosTicket
import com.hisgc.bushire_client.printing.IposPrinter
import com.hisgc.bushire_client.printing.SystemPrintPdf
import com.hisgc.bushire_client.printing.TicketBitmapRenderer
import com.hisgc.bushire_client.printing.TicketPrintPayload
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingBluetoothAction: (() -> Unit)? = null
    private var pendingBluetoothResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PRINT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPrinters" -> handleGetPrinters(result)
                    "requestBluetoothPermission" -> withBluetoothPermission(result) {
                        mainHandler.post { result.success(true) }
                    }
                    "printBuiltIn" -> handlePrintBuiltIn(call.arguments as? Map<*, *>, result)
                    "printBluetooth" -> handlePrintBluetooth(call, result)
                    "printSystemPdf" -> handlePrintSystemPdf(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun handleGetPrinters(result: MethodChannel.Result) {
        Thread {
            try {
                val available = IposPrinter.isServiceAvailable(this)
                var status: Int? = null
                var statusText = if (available) "Ready" else "Not available on this device"
                if (available) {
                    val client = IposPrinter(this)
                    try {
                        client.connect(1500L)
                        val s = client.status()
                        status = s
                        statusText = IposPrinter.statusText(s)
                    } catch (e: Exception) {
                        statusText = e.message ?: "Printer not ready"
                    } finally {
                        client.disconnect()
                    }
                }

                val adapter = BluetoothPrinter.adapter(this)
                val bluetoothSupported = adapter != null
                val permissionGranted = hasBluetoothPermission()
                var bluetoothEnabled = false
                var devices: List<Map<String, Any>> = emptyList()
                if (bluetoothSupported && permissionGranted) {
                    bluetoothEnabled = try {
                        adapter?.isEnabled == true
                    } catch (_: SecurityException) {
                        false
                    }
                    if (bluetoothEnabled) {
                        devices = try {
                            BluetoothPrinter.listBonded(this)
                        } catch (_: Exception) {
                            emptyList()
                        }
                    }
                }

                val response = mapOf(
                    "builtIn" to mapOf(
                        "available" to available,
                        "status" to status,
                        "statusText" to statusText,
                        "name" to "Built-in 58mm POS printer",
                    ),
                    "bluetooth" to devices,
                    "bluetoothAvailable" to bluetoothSupported,
                    "bluetoothEnabled" to bluetoothEnabled,
                    "bluetoothPermissionGranted" to permissionGranted,
                    "systemPrint" to true,
                )
                mainHandler.post { result.success(response) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("printer_scan_failed", e.message ?: "Could not list printers", null)
                }
            }
        }.start()
    }

    private fun handlePrintBuiltIn(rawPayload: Map<*, *>?, result: MethodChannel.Result) {
        if (rawPayload == null) {
            result.error("invalid_request", "Missing ticket data", null)
            return
        }
        Thread {
            try {
                val payload = TicketPrintPayload.fromMap(rawPayload)
                val client = IposPrinter(this)
                try {
                    client.connect()
                    val status = client.status()
                    if (status != 0) {
                        throw IOException(IposPrinter.statusText(status))
                    }
                    val mono = TicketBitmapRenderer.render(payload)
                        ?: throw IOException("Ticket is too long to print")
                    try {
                        client.printMonoBitmap(mono)
                        client.finish(60)
                    } finally {
                        mono.recycle()
                    }
                } finally {
                    client.disconnect()
                }
                mainHandler.post { result.success(true) }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error("print_failed", e.message ?: "Could not print to the built-in printer", null)
                }
            }
        }.start()
    }

    private fun handlePrintBluetooth(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val address = call.argument<String>("address")
        val rawPayload = call.argument<Map<*, *>>("payload")
        if (address.isNullOrBlank() || rawPayload == null) {
            result.error("invalid_request", "Missing printer address or ticket data", null)
            return
        }
        withBluetoothPermission(result) {
            Thread {
                try {
                    val payload = TicketPrintPayload.fromMap(rawPayload)
                    val bytes = EscPosTicket.build(payload)
                    BluetoothPrinter.print(this, address, bytes)
                    mainHandler.post { result.success(true) }
                } catch (e: Throwable) {
                    mainHandler.post {
                        result.error("print_failed", e.message ?: "Could not print to the Bluetooth printer", null)
                    }
                }
            }.start()
        }
    }

    private fun handlePrintSystemPdf(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val jobName = call.argument<String>("jobName") ?: "HISGC ticket"
        if (bytes == null) {
            result.error("invalid_request", "Missing PDF data", null)
            return
        }
        try {
            val started = SystemPrintPdf.print(this, jobName, bytes)
            result.success(started)
        } catch (e: Exception) {
            result.error("print_failed", e.message ?: "Could not open the print dialog", null)
        }
    }

    private fun hasBluetoothPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
    }

    private fun withBluetoothPermission(result: MethodChannel.Result, action: () -> Unit) {
        if (hasBluetoothPermission()) {
            action()
            return
        }
        pendingBluetoothAction = action
        pendingBluetoothResult = result
        requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), REQUEST_BLUETOOTH)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_BLUETOOTH) return
        val action = pendingBluetoothAction
        val result = pendingBluetoothResult
        pendingBluetoothAction = null
        pendingBluetoothResult = null
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            action?.invoke()
        } else {
            result?.error(
                "permission_denied",
                "Bluetooth permission is required to use Bluetooth printers",
                null,
            )
        }
    }

    companion object {
        private const val PRINT_CHANNEL = "com.hisgc.client/printing"
        private const val REQUEST_BLUETOOTH = 6021
    }
}
