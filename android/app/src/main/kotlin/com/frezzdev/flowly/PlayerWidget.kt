package com.frezzdev.flowly

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import android.widget.RemoteViews
import com.ryanheise.audioservice.MediaButtonReceiver

class PlayerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val data = context.getSharedPreferences("playerWidget", Context.MODE_PRIVATE)
        val title = data.getString("title", "").orEmpty()
        val views = RemoteViews(context.packageName, R.layout.player_widget)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), flags)
        views.setOnClickPendingIntent(R.id.widget_open, open)
        views.setTextViewText(R.id.widget_title, title.ifBlank { "FlowLy" })
        views.setTextViewText(R.id.widget_artist, data.getString("artist", ""))
        views.setImageViewResource(R.id.widget_play,
            if (data.getBoolean("playing", false)) R.drawable.ic_flowly_pause else R.drawable.ic_flowly_play)
        fun button(view: Int, key: Int) {
            val command = Intent(context, MediaButtonReceiver::class.java)
                .setAction(Intent.ACTION_MEDIA_BUTTON)
                .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, key))
            views.setOnClickPendingIntent(view,
                if (title.isEmpty()) open else PendingIntent.getBroadcast(context, key, command, flags))
        }
        button(R.id.widget_prev, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
        button(R.id.widget_play, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
        button(R.id.widget_next, KeyEvent.KEYCODE_MEDIA_NEXT)
        manager.updateAppWidget(ids, views)
    }

    companion object {
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PlayerWidget::class.java))
            if (ids.isNotEmpty()) PlayerWidget().onUpdate(context, manager, ids)
        }
    }
}
