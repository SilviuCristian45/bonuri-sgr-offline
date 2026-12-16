package ro.bonurigarantie.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import androidx.core.content.ContextCompat

/**
 * Provider-ul nativ Android pentru widget-ul de pe Home Screen („Bonuri Garanție”, 4×2).
 *
 * Citește sumarul calculat în Flutter din `SharedPreferences` ([PREFS_NAME]) — aceleași chei
 * fiind citite și de [SgrQuickSettingsTileService] — și configurează 3 PendingIntent-uri:
 * - tap pe card: deschide aplicația;
 * - „+ Scanează”: trimite [ACTION_SCAN] către [MainActivity];
 * - „La casă”: trimite [ACTION_CHECKOUT] către [MainActivity].
 */
class BonuriWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateSingleWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        const val PREFS_NAME = "bonuri_home_widget"
        const val KEY_TOTAL_ACTIVE = "total_active"
        const val KEY_ACTIVE_COUNT = "active_count"
        const val KEY_URGENT_TEXT = "urgent_text"
        const val KEY_HAS_URGENT = "has_urgent"

        const val ACTION_SCAN = "ro.bonurigarantie.app.ACTION_SCAN"
        const val ACTION_CHECKOUT = "ro.bonurigarantie.app.ACTION_CHECKOUT"
        const val ACTION_MANUAL = "ro.bonurigarantie.app.ACTION_MANUAL"

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, BonuriWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isNotEmpty()) {
                for (id in ids) {
                    updateSingleWidget(context, manager, id)
                }
            }
        }

        private fun updateSingleWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val totalActive = prefs.getString(KEY_TOTAL_ACTIVE, "0,00 RON") ?: "0,00 RON"
            val activeCount = prefs.getInt(KEY_ACTIVE_COUNT, 0)
            val urgentText = prefs.getString(KEY_URGENT_TEXT, "Niciun bon activ momentan")
                ?: "Niciun bon activ momentan"
            val hasUrgent = prefs.getBoolean(KEY_HAS_URGENT, false)

            val views = RemoteViews(context.packageName, R.layout.bonuri_widget)
            views.setTextViewText(R.id.widget_total, totalActive)
            views.setTextViewText(
                R.id.widget_count,
                if (activeCount == 1) "1 activ" else "$activeCount active",
            )
            views.setTextViewText(R.id.widget_urgent, urgentText)

            val urgentColor = ContextCompat.getColor(
                context,
                if (hasUrgent) R.color.widget_warning else R.color.widget_text_secondary,
            )
            views.setTextColor(R.id.widget_urgent, urgentColor)

            // Deschide aplicația la atingerea cardului widget
            val openAppIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openAppPending = PendingIntent.getActivity(
                context,
                1001,
                openAppIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, openAppPending)

            // Buton "+ Scanează"
            val scanIntent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_SCAN
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val scanPending = PendingIntent.getActivity(
                context,
                1002,
                scanIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_btn_scan, scanPending)

            // Buton "La casă"
            val checkoutIntent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_CHECKOUT
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val checkoutPending = PendingIntent.getActivity(
                context,
                1003,
                checkoutIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_btn_checkout, checkoutPending)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
