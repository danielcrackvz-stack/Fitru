package dev.kufi.kufi

import android.nfc.NfcAdapter
import android.nfc.tech.IsoDep
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var lector: NfcAdapter? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.kufi/nfc").setMethodCallHandler { call, result ->
            when (call.method) {
                "empezar" -> {
                    KufiHostApduService.mensajeActual = call.argument<String>("contenido") ?: "Subi"
                    result.success(true)
                }
                "detener" -> {
                    KufiHostApduService.mensajeActual = ""
                    lector?.disableReaderMode(this)
                    result.success(true)
                }
                "leer" -> leerTarjeta(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun leerTarjeta(result: MethodChannel.Result) {
        val adapter = NfcAdapter.getDefaultAdapter(this)
        if (adapter == null) {
            result.error("sin-nfc", "Este teléfono no tiene NFC", null)
            return
        }
        lector = adapter
        var respondio = false
        adapter.enableReaderMode(this, { tag ->
            if (respondio) return@enableReaderMode
            try {
                val iso = IsoDep.get(tag) ?: return@enableReaderMode
                iso.connect()
                val select = byteArrayOf(
                    0x00, 0xA4.toByte(), 0x04, 0x00, 0x07,
                    0xD2.toByte(), 0x76, 0x00, 0x00, 0x85.toByte(), 0x01, 0x01, 0x00,
                )
                val respuesta = iso.transceive(select)
                iso.close()
                val texto = if (respuesta.size >= 2) {
                    String(respuesta.copyOf(respuesta.size - 2), Charsets.UTF_8)
                } else {
                    ""
                }
                respondio = true
                runOnUiThread {
                    adapter.disableReaderMode(this)
                    result.success(texto)
                }
            } catch (_: Exception) {
            }
        }, NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK, null)
    }
}
