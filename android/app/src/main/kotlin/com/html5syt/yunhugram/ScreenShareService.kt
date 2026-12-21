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
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/** Android 屏幕共享所需的前台服务（MediaProjection 与系统内录伴音），兼容 Android 14+ 严格前台服务校验。 */
class ScreenShareService : Service() {
    companion object {
        private const val CHANNEL_ID = "yunhugram_screen_share"
        private const val NOTIF_ID = 9208
        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile private var pendingStartCallback: ((Boolean, String?) -> Unit)? = null

        internal fun registerStartCallback(cb: (Boolean, String?) -> Unit) {
            pendingStartCallback = cb
        }

        internal fun notifyStartOutcome(ok: Boolean, error: String? = null) {
            val cb = pendingStartCallback
            pendingStartCallback = null
            if (cb != null) {
                mainHandler.post { cb(ok, error) }
            }
        }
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
        val started = startForegroundSafely(notif)
        if (!started.first) {
            notifyStartOutcome(false, started.second)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        notifyStartOutcome(true)
        return START_NOT_STICKY
    }

    private fun startForegroundSafely(notif: Notification): Pair<Boolean, String?> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val hasMic = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
            if (hasMic) {
                try {
                    startForeground(
                        NOTIF_ID,
                        notif,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION or
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                    )
                    return true to null
                } catch (_: SecurityException) {
                    // Android 14+ 部分机型后台不允许叠加麦克风类型，回退仅声明屏幕投影类型。
                } catch (e: Throwable) {
                    return false to (e.message ?: "startForeground failed")
                }
            }
            return try {
                startForeground(
                    NOTIF_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
                )
                true to null
            } catch (e: Throwable) {
                false to (e.message ?: "startForeground mediaProjection failed")
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return try {
                startForeground(
                    NOTIF_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
                )
                true to null
            } catch (e: Throwable) {
                false to (e.message ?: "startForeground mediaProjection failed")
            }
        }
        return try {
            startForeground(NOTIF_ID, notif)
            true to null
        } catch (e: Throwable) {
            false to (e.message ?: "startForeground failed")
        }
    }

    override fun onDestroy() {
        notifyStartOutcome(false, "service_destroyed")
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
    val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "yunhugram/screen_share")
    var watchedProjection: MediaProjection? = null
    var watchedCallback: MediaProjection.Callback? = null
    fun clearWatch() {
        val proj = watchedProjection
        val cb = watchedCallback
        watchedProjection = null
        watchedCallback = null
        if (proj != null && cb != null) {
            try { proj.unregisterCallback(cb) } catch (_: Throwable) {}
        }
    }
    channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startForeground" -> {
                    val finished = AtomicBoolean(false)
                    fun complete(ok: Boolean, err: String?) {
                        if (!finished.compareAndSet(false, true)) return
                        if (ok) {
                            result.success(true)
                        } else {
                            result.error("screen_share", err ?: "无法启动屏幕共享服务", null)
                        }
                    }
                    ScreenShareService.registerStartCallback { ok, err ->
                        complete(ok, err)
                    }
                    mainHandler.postDelayed({
                        complete(false, "screen_share_service_timeout")
                    }, 4000)
                    try {
                        val intent = Intent(activity, ScreenShareService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            activity.startForegroundService(intent)
                        } else {
                            activity.startService(intent)
                        }
                    } catch (e: Throwable) {
                        ScreenShareService.notifyStartOutcome(false, e.message)
                        complete(false, e.message)
                    }
                }
                "startSystemAudio" -> {
                    val suppressMic = call.argument<Boolean>("suppressMic") == true
                    thread(start = true, name = "YunhugramScreenAudioInit") {
                        val ok = try {
                            ScreenAudioMixer.start(activity, initialSuppressMic = suppressMic)
                        } catch (_: Throwable) {
                            false
                        }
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
                "watchProjectionStop" -> {
                    clearWatch()
                    thread(start = true, name = "YunhugramScreenProjectionWatch") {
                        val proj = ScreenAudioMixer.findActiveMediaProjection()
                        if (proj == null) {
                            mainHandler.post { result.success(false) }
                            return@thread
                        }
                        val cb = object : MediaProjection.Callback() {
                            override fun onStop() {
                                clearWatch()
                                ScreenAudioMixer.stop()
                                try {
                                    activity.stopService(Intent(activity, ScreenShareService::class.java))
                                } catch (_: Exception) {}
                                mainHandler.post {
                                    channel.invokeMethod("onSystemScreenShareStopped", null)
                                }
                            }
                        }
                        try {
                            proj.registerCallback(cb, mainHandler)
                            watchedProjection = proj
                            watchedCallback = cb
                            mainHandler.post { result.success(true) }
                        } catch (_: Throwable) {
                            mainHandler.post { result.success(false) }
                        }
                    }
                }
                "stopForeground" -> {
                    clearWatch()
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
