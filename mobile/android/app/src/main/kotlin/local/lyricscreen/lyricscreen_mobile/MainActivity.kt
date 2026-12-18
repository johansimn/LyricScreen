package local.lyricscreen.lyricscreen_mobile

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.SystemClock
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min

/**
 * Hosts Flutter and answers LyricScreen's platform channels:
 * - lyricscreen/now_playing reads the active media session (Spotify, YouTube Music, Apple Music
 *   for Android...) the way the Mac app reads Spotify and Apple Music. Android only shares other
 *   apps' sessions with an enabled notification listener, so the user allows that once.
 * - lyricscreen/window keeps the screen awake while music plays.
 */
class MainActivity : FlutterActivity() {
    private var lastPackage: String? = null
    private var artKey: String? = null
    private var art: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "lyricscreen/now_playing").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> result.success(read())
                    "artwork" -> result.success(art)
                    "access" -> result.success(if (hasAccess()) "granted" else "needed")
                    "requestAccess" -> {
                        startActivity(
                            Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }
                    "playPause" -> {
                        controller()?.let { c ->
                            if (c.playbackState?.state == PlaybackState.STATE_PLAYING) {
                                c.transportControls.pause()
                            } else {
                                c.transportControls.play()
                            }
                        }
                        result.success(null)
                    }
                    "next" -> {
                        controller()?.transportControls?.skipToNext()
                        result.success(null)
                    }
                    "previous" -> {
                        controller()?.transportControls?.skipToPrevious()
                        result.success(null)
                    }
                    "seek" -> {
                        val seconds = (call.arguments as? Number)?.toDouble() ?: 0.0
                        controller()?.transportControls?.seekTo((seconds * 1000).toLong())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: SecurityException) {
                // Notification access was turned off: report no session until it is allowed again.
                result.success(null)
            }
        }
        MethodChannel(messenger, "lyricscreen/window").setMethodCallHandler { call, result ->
            when (call.method) {
                "keepAwake" -> {
                    if (call.arguments as? Boolean == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun listener() = ComponentName(this, LyricNotificationListener::class.java)

    private fun hasAccess(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val me = listener()
        return enabled.split(":").any { ComponentName.unflattenFromString(it) == me }
    }

    /** The playing session wins, Spotify first; otherwise stay with the one we follow. */
    private fun controller(): MediaController? {
        if (!hasAccess()) return null
        val manager = getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager
        val sessions = manager.getActiveSessions(listener())
        return sessions.maxByOrNull { c ->
            (if (c.playbackState?.state == PlaybackState.STATE_PLAYING) 4 else 0) +
                (if (c.packageName == lastPackage) 2 else 0) +
                (if (c.packageName.contains("spotify")) 1 else 0)
        }
    }

    private fun appName(pkg: String): String = when {
        pkg.contains("spotify") -> "Spotify"
        pkg == "com.apple.android.music" -> "Apple Music"
        pkg.contains("youtube.music") || pkg.contains("youtube.apps.music") -> "YouTube Music"
        pkg.contains("youtube") -> "YouTube"
        pkg.contains("deezer") -> "Deezer"
        pkg.contains("tidal") -> "TIDAL"
        pkg.contains("amazon") && pkg.contains("music") -> "Amazon Music"
        pkg.contains("soundcloud") -> "SoundCloud"
        else -> try {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
        } catch (e: Exception) {
            pkg.substringAfterLast('.').replaceFirstChar { it.uppercase() }
        }
    }

    private fun read(): Map<String, Any?>? {
        val c = controller() ?: return null
        lastPackage = c.packageName
        val meta = c.metadata ?: return null
        val title = meta.getString(MediaMetadata.METADATA_KEY_TITLE)
            ?: meta.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            ?: return null
        val artist = meta.getString(MediaMetadata.METADATA_KEY_ARTIST)
            ?: meta.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
            ?: meta.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
            ?: ""
        val album = meta.getString(MediaMetadata.METADATA_KEY_ALBUM) ?: ""
        val state = c.playbackState
        val playing = state?.state == PlaybackState.STATE_PLAYING
        val duration = max(0.0, meta.getLong(MediaMetadata.METADATA_KEY_DURATION) / 1000.0)
        var position = (state?.position ?: 0L) / 1000.0
        // Sessions update their position on changes only: run it forward from the last update.
        if (playing && state != null && state.lastPositionUpdateTime > 0) {
            val age = (SystemClock.elapsedRealtime() - state.lastPositionUpdateTime) / 1000.0
            val speed = if (state.playbackSpeed > 0f) state.playbackSpeed.toDouble() else 1.0
            if (age > 0) position += age * speed
        }
        if (duration > 0) position = min(position, duration)
        val key = "${c.packageName}|$title|$artist|$album"
        if (key != artKey) {
            artKey = key
            art = encode(
                meta.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
                    ?: meta.getBitmap(MediaMetadata.METADATA_KEY_ART)
                    ?: meta.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
            )
        }
        val artUri = (meta.getString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI)
            ?: meta.getString(MediaMetadata.METADATA_KEY_ART_URI))?.takeIf { it.startsWith("http") }
        return mapOf(
            "app" to appName(c.packageName),
            "title" to title,
            "artist" to artist,
            "album" to album,
            "duration" to duration,
            "position" to max(0.0, position),
            "playing" to playing,
            "artworkUrl" to artUri,
        )
    }

    private fun encode(bitmap: Bitmap?): ByteArray? {
        if (bitmap == null || bitmap.width <= 0 || bitmap.height <= 0) return null
        val scale = min(1.0, 512.0 / max(bitmap.width, bitmap.height))
        val small = if (scale < 1.0) {
            Bitmap.createScaledBitmap(bitmap, (bitmap.width * scale).toInt().coerceAtLeast(1),
                (bitmap.height * scale).toInt().coerceAtLeast(1), true)
        } else {
            bitmap
        }
        val out = ByteArrayOutputStream()
        small.compress(Bitmap.CompressFormat.JPEG, 90, out)
        return out.toByteArray()
    }
}
