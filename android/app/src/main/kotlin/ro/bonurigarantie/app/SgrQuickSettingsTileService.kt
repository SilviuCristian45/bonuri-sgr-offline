package ro.bonurigarantie.app

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.annotation.RequiresApi

/**
 * Quick Settings Tile Android („Bonuri SGR”) pentru acces instant din bara de sus:
 * - afișează suma activă ca subtitlu (Android 10+);
 * - deschide direct Modul La Casă (dacă există bonuri active) sau Scanarea.
 */
@RequiresApi(Build.VERSION_CODES.N)
class SgrQuickSettingsTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        val tile = qsTile ?: return
        val prefs = getSharedPreferences(
            BonuriWidgetProvider.PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        val totalActive = prefs.getString(BonuriWidgetProvider.KEY_TOTAL_ACTIVE, "0,00 RON")
            ?: "0,00 RON"
        val activeCount = prefs.getInt(BonuriWidgetProvider.KEY_ACTIVE_COUNT, 0)

        tile.label = "Bonuri SGR"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (activeCount > 0) totalActive else "Scanează"
        }
        tile.state = if (activeCount > 0) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.updateTile()
    }

    override fun onClick() {
        super.onClick()
        val prefs = getSharedPreferences(
            BonuriWidgetProvider.PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        val activeCount = prefs.getInt(BonuriWidgetProvider.KEY_ACTIVE_COUNT, 0)
        val targetAction = if (activeCount > 0) {
            BonuriWidgetProvider.ACTION_CHECKOUT
        } else {
            BonuriWidgetProvider.ACTION_SCAN
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            action = targetAction
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val pendingIntent = PendingIntent.getActivity(
                this,
                404,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            startActivityAndCollapse(pendingIntent)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(launchIntent)
        }
    }
}
