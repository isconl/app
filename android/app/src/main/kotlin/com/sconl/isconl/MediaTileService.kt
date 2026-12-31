package com.sconl.isconl

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.view.KeyEvent

/**
 * BI26112929: the "iSconl media" quick-settings tile, the square beside brightness and volume. A tap plays or pauses
 * the Console player through its media session (the same path a headset button takes), so it works with the screen
 * locked and the app in the background. With nothing loaded (the app not running), a tap opens the app instead.
 * The label and state come from what the app last reported ([MediaTileState]).
 */
class MediaTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        refresh()
    }

    override fun onClick() {
        super.onClick()
        val ctx = applicationContext
        if (!MediaTileState.loaded(ctx)) {
            openApp(ctx)
            return
        }
        val now = SystemClock.uptimeMillis()
        for (action in intArrayOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            val intent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                component = ComponentName(ctx, "com.ryanheise.audioservice.MediaButtonReceiver")
                putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(now, now, action, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, 0))
            }
            ctx.sendBroadcast(intent)
        }
        // Show the change at once; the app's own report confirms it a moment later.
        MediaTileState.save(ctx, !MediaTileState.playing(ctx), MediaTileState.title(ctx), true)
        refresh()
    }

    private fun refresh() {
        val tile = qsTile ?: return
        val playing = MediaTileState.playing(this)
        tile.label = if (playing) "Pause" else "Play"
        tile.state = if (!MediaTileState.loaded(this)) Tile.STATE_INACTIVE else if (playing) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        if (Build.VERSION.SDK_INT >= 29) tile.subtitle = MediaTileState.title(this).ifEmpty { "iSconl media" }
        tile.updateTile()
    }

    @Suppress("DEPRECATION")
    private fun openApp(ctx: Context) {
        val intent = Intent(ctx, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(
                PendingIntent.getActivity(ctx, 12, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
            )
        } else {
            startActivityAndCollapse(intent)
        }
    }
}

/** What the player last reported: playing or not, the track title, and whether anything is loaded. */
object MediaTileState {
    private const val FILE = "isconl_media_tile"

    fun save(ctx: Context, playing: Boolean, title: String, loaded: Boolean) {
        ctx.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putBoolean("playing", playing).putString("title", title).putBoolean("loaded", loaded).apply()
        try {
            TileService.requestListeningState(ctx, ComponentName(ctx, MediaTileService::class.java))
        } catch (e: Exception) {
            // The tile is not on the panel.
        }
    }

    fun playing(ctx: Context) = ctx.getSharedPreferences(FILE, Context.MODE_PRIVATE).getBoolean("playing", false)
    fun loaded(ctx: Context) = ctx.getSharedPreferences(FILE, Context.MODE_PRIVATE).getBoolean("loaded", false)
    fun title(ctx: Context) = ctx.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString("title", "") ?: ""
}
