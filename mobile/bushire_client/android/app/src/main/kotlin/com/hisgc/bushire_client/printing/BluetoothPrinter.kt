package com.hisgc.bushire_client.printing

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.Context
import java.io.IOException
import java.util.UUID

/** Prints to paired Bluetooth SPP thermal printers using ESC/POS bytes. */
object BluetoothPrinter {
    private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

    fun adapter(context: Context): BluetoothAdapter? {
        return try {
            @Suppress("DEPRECATION")
            val manager = context.applicationContext.getSystemService(Context.BLUETOOTH_SERVICE) as? android.bluetooth.BluetoothManager
            manager?.adapter ?: BluetoothAdapter.getDefaultAdapter()
        } catch (_: Exception) {
            null
        }
    }

    fun listBonded(context: Context): List<Map<String, Any>> {
        val adapter = adapter(context) ?: return emptyList()
        val bonded = try {
            adapter.bondedDevices
        } catch (_: SecurityException) {
            return emptyList()
        } ?: return emptyList()
        return bonded
            .map { device ->
                val name = try {
                    device.name
                } catch (_: SecurityException) {
                    null
                }
                mapOf(
                    "name" to (if (name.isNullOrBlank()) "Bluetooth printer" else name),
                    "address" to safeAddress(device),
                )
            }
            .filter { (it["address"] as String).isNotEmpty() }
            .sortedBy { (it["name"] as String).lowercase() }
    }

    private fun safeAddress(device: BluetoothDevice): String {
        return try {
            device.address ?: ""
        } catch (_: SecurityException) {
            ""
        }
    }

    @Throws(IOException::class)
    fun print(context: Context, address: String, bytes: ByteArray) {
        val adapter = adapter(context) ?: throw IOException("Bluetooth is not available on this device")
        if (!adapter.isEnabled) throw IOException("Bluetooth is turned off. Turn it on and try again.")
        val device = try {
            adapter.getRemoteDevice(address)
        } catch (e: IllegalArgumentException) {
            throw IOException("Invalid Bluetooth printer address", e)
        }
        try {
            adapter.cancelDiscovery()
        } catch (_: SecurityException) {
        }

        var socket: android.bluetooth.BluetoothSocket? = null
        try {
            val secure = try {
                device.createRfcommSocketToServiceRecord(SPP_UUID)
            } catch (e: Exception) {
                throw IOException("Could not open Bluetooth printer connection: ${e.message}", e)
            }
            try {
                secure.connect()
                socket = secure
            } catch (secureError: IOException) {
                try {
                    secure.close()
                } catch (_: IOException) {
                }
                // Some third-party thermal printers only accept insecure RFCOMM.
                val insecure = try {
                    device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
                } catch (e: Exception) {
                    throw IOException(
                        "Could not connect to the Bluetooth printer. Make sure it is paired and turned on.",
                        secureError,
                    )
                }
                try {
                    insecure.connect()
                    socket = insecure
                } catch (e: IOException) {
                    try {
                        insecure.close()
                    } catch (_: IOException) {
                    }
                    throw IOException(
                        "Could not connect to the Bluetooth printer. Make sure it is paired, turned on and in range.",
                        e,
                    )
                }
            }

            val active = socket ?: throw IOException("Could not open Bluetooth printer connection")
            val output = active.outputStream
            var offset = 0
            while (offset < bytes.size) {
                val chunk = minOf(512, bytes.size - offset)
                output.write(bytes, offset, chunk)
                output.flush()
                offset += chunk
                try {
                    Thread.sleep(25)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    break
                }
            }
            try {
                Thread.sleep(250)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
            output.close()
        } catch (e: SecurityException) {
            throw IOException("Bluetooth permission is required to print", e)
        } catch (e: IOException) {
            throw e
        } catch (e: Exception) {
            throw IOException("Bluetooth printing failed: ${e.message}", e)
        } finally {
            try {
                socket?.close()
            } catch (_: IOException) {
            }
        }
    }
}
