package com.dvdsalviato.ukeep

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Widget con la sfera di Marcello: un tocco e ti ascolta. */
class MarcelloWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        val open = PendingIntent.getActivity(
            c, 4,
            Intent(c, MarcelloActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        ids.forEach { id ->
            val v = RemoteViews(c.packageName, R.layout.marcello_widget)
            v.setOnClickPendingIntent(R.id.marcello_orb, open)
            m.updateAppWidget(id, v)
        }
    }

    companion object {
        /** Chiede al telefono di metterlo in Home. false se il launcher non lo permette. */
        fun pin(c: Context): Boolean {
            val m = AppWidgetManager.getInstance(c)
            return m.isRequestPinAppWidgetSupported &&
                m.requestPinAppWidget(ComponentName(c, MarcelloWidget::class.java), null, null)
        }
    }
}
