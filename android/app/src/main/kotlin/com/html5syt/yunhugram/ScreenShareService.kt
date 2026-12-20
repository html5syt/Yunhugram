package com.html5syt.yunhugram

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Android 屏幕共享所需的前台服务（MediaProjection 与系统内录伴音）。 */
class ScreenShareService : Service() {
    companion object {
        private const val CHANNEL_ID = "yunhugram_screen_share"
        private const val NOTIF_ID = 9208
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannel()
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setContentTitle("正在共享屏幕")
            .setContentText("Yunhugram 音视频通话正在共享屏幕画面与声音")
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val hasMic = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
            val svcTypes = if (hasMic) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            }
            startForeground(NOTIF_ID, notif, svcTypes)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIF_ID,
                notif,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
            )
        } else {
            startForeground(NOTIF_ID, notif)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        ScreenAudioMixer.stop()
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(NotificationManager::class.java)
            if (mgr.getNotificationChannel(CHANNEL_ID) == null) {
                mgr.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "屏幕共享",
                        NotificationManager.IMPORTANCE_LOW,
                    ),
                )
            }
        }
    }
}

internal fun registerScreenShare(engine: FlutterEngine, activity: Activity) {
    val mainHandler = Handler(Looper.getMainLooper())
    MethodChannel(engine.dartExecutor.binaryMessenger, "yunhugram/screen_share")
        .setMethodCallHandler { call, result ->
            when (call.method) {
                "startForeground" -> {
                    try {
                        val intent = Intent(activity, ScreenShareService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            activity.startForegroundService(intent)
                        } else {
                            activity.startService(intent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("screen_share", e.message, null)
                    }
                }
                "startSystemAudio" -> {
                    val suppressMic = call.argument<Boolean>("suppressMic") == true
                    thread(start = true, name = "YunhugramScreenAudioInit") {
                        val ok = ScreenAudioMixer.start(activity, initialSuppressMic = suppressMic)
                        mainHandler.post { result.success(ok) }
                    }
                }
                "setSystemAudioSuppressMic" -> {
                    ScreenAudioMixer.setSuppressMic(call.argument<Boolean>("suppress") == true)
                    result.success(null)
                }
                "stopSystemAudio" -> {
                    ScreenAudioMixer.stop()
                    result.success(null)
                }
                "stopForeground" -> {
                    ScreenAudioMixer.stop()
                    try {
                        activity.stopService(Intent(activity, ScreenShareService::class.java))
                    } catch (_: Exception) {}
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
}
