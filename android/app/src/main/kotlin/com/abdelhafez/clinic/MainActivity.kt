package com.abdelhafez.clinic

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WHATSAPP_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "send") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val phone = call.argument<String>("phone").orEmpty()
                val text = call.argument<String>("text").orEmpty()
                result.success(sendOnWhatsAppBusiness(phone, text))
            }
    }

    /**
     * Hands the message to WhatsApp Business by package name, which is the only
     * way to choose that app over plain WhatsApp when both are on the phone.
     * Returns false when Business is not installed, so the caller can fall back
     * to the usual wa.me link.
     */
    private fun sendOnWhatsAppBusiness(phone: String, text: String): Boolean {
        val digits = phone.filter { it.isDigit() }
        val uri = Uri.parse("whatsapp://send?phone=" + digits + "&text=" + Uri.encode(text))
        val intent = Intent(Intent.ACTION_VIEW, uri).setPackage(WHATSAPP_BUSINESS)
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    companion object {
        private const val WHATSAPP_CHANNEL = "com.abdelhafez.clinic/whatsapp"
        private const val WHATSAPP_BUSINESS = "com.whatsapp.w4b"
    }
}
