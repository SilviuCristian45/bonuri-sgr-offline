package ro.bonurigarantie.app

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val securityChannel = "ro.sgr.bonuri/device_security"
    private val uxBridgeChannelName = "ro.sgr.bonuri/ux_bridge"

    private var uxBridgeChannel: MethodChannel? = null
    private var pendingLaunchAction: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingLaunchAction = extractLaunchAction(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = extractLaunchAction(intent)
        if (action != null) {
            if (uxBridgeChannel != null) {
                uxBridgeChannel?.invokeMethod("onLaunchAction", action)
            } else {
                pendingLaunchAction = action
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "isDeviceSecure") {
                    val keyguardManager =
                        getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                    result.success(keyguardManager?.isDeviceSecure ?: false)
                } else {
                    result.notImplemented()
                }
            }

        uxBridgeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            uxBridgeChannelName,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeLaunchAction" -> {
                        val action = pendingLaunchAction
                        pendingLaunchAction = null
                        result.success(action)
                    }
                    "updateHomeWidget" -> {
                        val args = call.arguments as? Map<*, *>
                        val totalActive = args?.get("totalActive") as? String ?: "0,00 RON"
                        val activeCount = (args?.get("activeCount") as? Number)?.toInt() ?: 0
                        val urgentText = args?.get("urgentText") as? String
                            ?: "Niciun bon activ momentan"
                        val hasUrgent = args?.get("hasUrgent") as? Boolean ?: false

                        getSharedPreferences(
                            BonuriWidgetProvider.PREFS_NAME,
                            Context.MODE_PRIVATE,
                        ).edit()
                            .putString(BonuriWidgetProvider.KEY_TOTAL_ACTIVE, totalActive)
                            .putInt(BonuriWidgetProvider.KEY_ACTIVE_COUNT, activeCount)
                            .putString(BonuriWidgetProvider.KEY_URGENT_TEXT, urgentText)
                            .putBoolean(BonuriWidgetProvider.KEY_HAS_URGENT, hasUrgent)
                            .apply()

                        BonuriWidgetProvider.updateAllWidgets(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun extractLaunchAction(intent: Intent?): String? {
        return when (intent?.action) {
            BonuriWidgetProvider.ACTION_SCAN -> "scan_camera"
            BonuriWidgetProvider.ACTION_CHECKOUT -> "open_checkout"
            BonuriWidgetProvider.ACTION_MANUAL -> "add_manual"
            else -> null
        }
    }
}
