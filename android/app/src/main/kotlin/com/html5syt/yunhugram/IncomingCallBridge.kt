package com.html5syt.yunhugram

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.PowerManager
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 参照 Telegram Android 来电实现：使用系统通话优先级渠道（USAGE_NOTIFICATION_RINGTONE + CATEGORY_CALL）、
 * Android 12+ Notification.CallStyle.forIncomingCall 与 FullScreenIntent，使语音/视频通话邀请享有与电话同等的提醒优先级。
 */
internal class IncomingCallBridge(private val activity: Activity) {
    companion object {
        const val CHANNEL_INCOMING_CALL = "yunhugram_incoming_call_v1"
        const val NOTIF_ID = 9301
        const val EXTRA_CALL_ACTION = "yunhugram_call_action"
        const val EXTRA_CALL_ROOM_ID = "yunhugram_call_room_id"
        const val EXTRA_CALL_CHAT_ID = "yunhugram_call_chat_id"
        const val EXTRA_CALL_CHAT_TYPE = "yunhugram_call_chat_type"
        const val EXTRA_CALL_TITLE = "yunhugram_call_title"
        const val EXTRA_CALL_CALLER = "yunhugram_call_caller"
        const val EXTRA_CALL_IS_VIDEO = "yunhugram_call_is_video"
    }

    private var channel: MethodChannel? = null
    private var pendingAction: Map<String, Any>? = null

    fun register(engine: FlutterEngine) {
        ensureCallChannel()
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "yunhugram/incoming_call")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "showIncomingCall" -> {
                    showIncomingCallNotification(
                        roomId = call.argument<String>("roomId") ?: "",
                        chatId = call.argument<String>("chatId") ?: "",
                        chatType = call.argument<Int>("chatType") ?: 1,
                        title = call.argument<String>("title") ?: "语音通话",
                        callerName = call.argument<String>("callerName") ?: "云湖用户",
                        isVideo = call.argument<Boolean>("isVideo") == true,
                    )
                    result.success(null)
                }
                "dismissIncomingCall" -> {
                    dismissIncomingCall()
                    result.success(null)
                }
                "consumePendingAction" -> {
                    val data = pendingAction
                    pendingAction = null
                    result.success(data)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun handleIntent(intent: Intent?) {
        val action = intent?.getStringExtra(EXTRA_CALL_ACTION) ?: return
        val roomId = intent.getStringExtra(EXTRA_CALL_ROOM_ID) ?: ""
        if (roomId.isEmpty()) return
        val payload = mapOf(
            "action" to action,
            "roomId" to roomId,
            "chatId" to (intent.getStringExtra(EXTRA_CALL_CHAT_ID) ?: ""),
            "chatType" to intent.getIntExtra(EXTRA_CALL_CHAT_TYPE, 1),
            "title" to (intent.getStringExtra(EXTRA_CALL_TITLE) ?: ""),
            "callerName" to (intent.getStringExtra(EXTRA_CALL_CALLER) ?: ""),
            "isVideo" to intent.getBooleanExtra(EXTRA_CALL_IS_VIDEO, false),
        )
        if (action == "accept" || action == "decline") {
            dismissIncomingCall()
        }
        allowShowOverLockscreen(action == "open")
        val ch = channel
        if (ch != null) {
            ch.invokeMethod("onIncomingCallAction", payload)
        } else {
            pendingAction = payload
        }
    }

    private fun allowShowOverLockscreen(enable: Boolean) {
        activity.runOnUiThread {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                activity.setShowWhenLocked(enable)
                activity.setTurnScreenOn(enable)
            } else {
                @Suppress("DEPRECATION")
                if (enable) {
                    activity.window.addFlags(
                        WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
                    )
                } else {
                    activity.window.clearFlags(
                        WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
                    )
                }
            }
        }
    }

    private fun ensureCallChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_INCOMING_CALL) != null) return
        val ch = NotificationChannel(
            CHANNEL_INCOMING_CALL,
            "语音与视频通话来电",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "实时语音和视频通话来电提醒（电话优先级）"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 700, 500, 700, 500)
            val ringtoneUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            setSound(ringtoneUri, attrs)
        }
        nm.createNotificationChannel(ch)
    }

    private fun buildActionIntent(
        action: String,
        reqCode: Int,
        roomId: String,
        chatId: String,
        chatType: Int,
        title: String,
        callerName: String,
        isVideo: Boolean,
    ): PendingIntent {
        val intent = Intent(activity, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_NEW_TASK
            putExtra(EXTRA_CALL_ACTION, action)
            putExtra(EXTRA_CALL_ROOM_ID, roomId)
            putExtra(EXTRA_CALL_CHAT_ID, chatId)
            putExtra(EXTRA_CALL_CHAT_TYPE, chatType)
            putExtra(EXTRA_CALL_TITLE, title)
            putExtra(EXTRA_CALL_CALLER, callerName)
            putExtra(EXTRA_CALL_IS_VIDEO, isVideo)
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getActivity(activity, reqCode, intent, piFlags)
    }

    private fun showIncomingCallNotification(
        roomId: String,
        chatId: String,
        chatType: Int,
        title: String,
        callerName: String,
        isVideo: Boolean,
    ) {
        ensureCallChannel()
        val openPi = buildActionIntent("open", 9310, roomId, chatId, chatType, title, callerName, isVideo)
        val acceptPi = buildActionIntent("accept", 9311, roomId, chatId, chatType, title, callerName, isVideo)
        val declinePi = buildActionIntent("decline", 9312, roomId, chatId, chatType, title, callerName, isVideo)

        val displayCaller = if (callerName.isNotBlank()) callerName else title
        val subtitle = if (isVideo) "邀请你加入视频通话" else "邀请你加入语音通话"

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(activity, CHANNEL_INCOMING_CALL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(activity)
                .setPriority(Notification.PRIORITY_MAX)
        }

        builder
            .setSmallIcon(activity.applicationInfo.icon)
            .setContentTitle(displayCaller)
            .setContentText(subtitle)
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(openPi)
            .setFullScreenIntent(openPi, true)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val caller = Person.Builder()
                .setName(displayCaller)
                .setImportant(true)
                .build()
            builder.setStyle(Notification.CallStyle.forIncomingCall(caller, declinePi, acceptPi))
        } else {
            @Suppress("DEPRECATION")
            builder
                .addAction(0, "拒绝", declinePi)
                .addAction(0, "接听", acceptPi)
        }

        val notif = builder.build().apply {
            flags = flags or Notification.FLAG_INSISTENT or Notification.FLAG_NO_CLEAR
        }
        try {
            val pm = activity.getSystemService(Context.POWER_SERVICE) as? PowerManager
            @Suppress("DEPRECATION")
            val wl = pm?.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
                "yunhugram:incoming_call",
            )
            wl?.acquire(15_000L)
        } catch (_: Throwable) {}
        try {
            val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, notif)
        } catch (_: SecurityException) {
            // 未授予通知权限时仍由应用内来电全屏界面接管提醒。
        }
    }

    fun dismissIncomingCall() {
        allowShowOverLockscreen(false)
        try {
            val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(NOTIF_ID)
        } catch (_: Exception) {}
    }
}
