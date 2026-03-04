package com.simverifier.sim_verifier_app

import android.content.Context
import android.os.Build
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.simverifier.sim_verifier_app/phone_numbers"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSimPhoneNumbers" -> {
                        try {
                            result.success(getSimPhoneNumbers())
                        } catch (e: SecurityException) {
                            result.error("PERMISSION_DENIED", e.message, null)
                        } catch (e: Exception) {
                            result.error("SIM_ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Returns a list of phone numbers (one per active SIM subscription).
     * May return empty strings for SIMs whose numbers are not provisioned by the carrier.
     * Requires READ_PHONE_STATE + READ_PHONE_NUMBERS permissions.
     */
    private fun getSimPhoneNumbers(): List<String> {
        val subscriptionManager =
            getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE) as SubscriptionManager
        val telephonyManager =
            getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager

        val subs = subscriptionManager.activeSubscriptionInfoList ?: return emptyList()

        return subs.mapNotNull { sub ->
            val subId = sub.subscriptionId
            val number: String? =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    // Android 13+ dedicated API
                    subscriptionManager.getPhoneNumber(subId)
                } else {
                    // Android 10–12
                    @Suppress("MissingPermission")
                    telephonyManager.createForSubscriptionId(subId).line1Number
                }
            number?.takeIf { it.isNotBlank() }
        }
    }
}
