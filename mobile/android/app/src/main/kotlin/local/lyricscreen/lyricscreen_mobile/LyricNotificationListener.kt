package local.lyricscreen.lyricscreen_mobile

import android.service.notification.NotificationListenerService

/**
 * Android shares other apps' media sessions only with an enabled notification listener. This one
 * reads no notifications: it exists so the user can allow LyricScreen to follow the song playing.
 */
class LyricNotificationListener : NotificationListenerService()
