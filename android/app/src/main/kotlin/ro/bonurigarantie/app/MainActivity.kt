package ro.bonurigarantie.app

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

/**
 * Activitatea principală Android a aplicației Bonuri Garanție.
 *
 * IMPORTANT: Trebuie să extindă [FlutterFragmentActivity] (NU `FlutterActivity`),
 * condiție obligatorie pentru ca `local_auth` să poată afișa BiometricPrompt pe Android.
 *
 * Expune două MethodChannel-uri către codul Dart:
 * - `ro.sgr.bonuri/device_security`: verifică `KeyguardManager.isDeviceSecure` (`AuthService`).
 * - `ro.sgr.bonuri/ux_bridge`:
 *   - primește actualizări pentru Home Screen Widget & Quick Settings Tile (`updateHomeWidget`),
 *     salvate în SharedPreferences (`bonuri_home_widget`);
 *   - livrează către Flutter acțiunile de lansare rapidă (Widget / App Shortcuts / QS Tile)
 *     și imaginile partajate din alte aplicații (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`),
 *     atât la cold start (`consumeLaunchAction` / `consumeSharedImages`),
 *     cât și la warm start (`onNewIntent` -> `onLaunchAction` / `onSharedImages`).
 */
class MainActivity : FlutterFragmentActivity() {
    private val securityChannel = "ro.sgr.bonuri/device_security"
    private val uxBridgeChannelName = "ro.sgr.bonuri/ux_bridge"

    private var uxBridgeChannel: MethodChannel? = null
    private var pendingLaunchAction: String? = null
    private var pendingSharedImages: MutableList<String> = mutableListOf()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingLaunchAction = extractLaunchAction(intent)
        val shared = extractSharedImagePaths(intent)
        if (shared.isNotEmpty()) {
            pendingSharedImages.addAll(shared)
        }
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

        val shared = extractSharedImagePaths(intent)
        if (shared.isNotEmpty()) {
            if (uxBridgeChannel != null) {
                uxBridgeChannel?.invokeMethod("onSharedImages", shared)
            } else {
                pendingSharedImages.addAll(shared)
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
                    "consumeSharedImages" -> {
                        val paths = pendingSharedImages.toList()
                        pendingSharedImages.clear()
                        result.success(paths)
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

    private fun extractSharedImagePaths(intent: Intent?): List<String> {
        if (intent == null) return emptyList()
        val type = intent.type ?: return emptyList()
        if (!type.startsWith("image/")) return emptyList()

        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> {
                val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (uri != null) uris.add(uri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                }
                if (list != null) uris.addAll(list)
            }
            else -> return emptyList()
        }

        if (uris.isEmpty()) return emptyList()

        val outDir = File(cacheDir, "shared_incoming").apply {
            if (!exists()) mkdirs()
        }
        val copiedPaths = mutableListOf<String>()
        for (uri in uris) {
            try {
                val ext = when (contentResolver.getType(uri)?.lowercase()) {
                    "image/png" -> ".png"
                    "image/webp" -> ".webp"
                    else -> ".jpg"
                }
                val outFile = File(outDir, "shared_${UUID.randomUUID()}$ext")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                }
                if (outFile.exists() && outFile.length() > 0L) {
                    copiedPaths.add(outFile.absolutePath)
                }
            } catch (_: Exception) {
                // Ignorăm URI-urile inaccesibile fără a opri procesarea celorlalte.
            }
        }
        return copiedPaths
    }
}
