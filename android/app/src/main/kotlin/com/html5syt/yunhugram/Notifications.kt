package com.html5syt.yunhugram

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** 负责 Android 系统通知通道、Android 13+ 通知与媒体运行时权限申请以及点击通知跳转会话。 */
class NotificationBridge(private val activity: Activity) {
    companion object {
        const val CHANNEL_PRIVATE = "yunhugram_private"
        const val CHANNEL_GROUPS = "yunhugram_groups"
        const val CHANNEL_BOTS = "yunhugram_bots"
        const val CHANNEL_SILENT = "yunhugram_silent"
        const val EXTRA_CHAT_ID = "yunhugram_chat_id"
        const val EXTRA_CHAT_TYPE = "yunhugram_chat_type"
        private const val REQ_NOTIFICATIONS = 9101
        private const val REQ_RUNTIME = 9102
    }

    private var channel: MethodChannel? = null
    private var pendingNotifResult: MethodChannel.Result? = null
    private var pendingRuntimeResult: MethodChannel.Result? = null
    private var pendingChatId: String? = null
    private var pendingChatType: Int = 1

    fun register(engine: FlutterEngine) {
        ensureChannels()
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "yunhugram/notifications")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(hasNotificationPermission())
                "requestPermission" -> requestNotificationPermission(result)
                "hasRuntimePermission" -> {
                    val kind = call.argument<String>("kind") ?: ""
                    result.success(hasRuntimePermission(kind))
                }
                "requestRuntimePermission" -> {
                    val kind = call.argument<String>("kind") ?: ""
                    requestRuntimePermission(kind, result)
                }
                "openNotificationSettings" -> {
                    openSystemNotificationSettings()
                    result.success(null)
                }
                "openAppSettings" -> {
                    openSystemAppSettings()
                    result.success(null)
                }
                "appDirectories" -> {
                    result.success(
                        mapOf(
                            "support" to activity.filesDir.absolutePath,
                            "cache" to activity.cacheDir.absolutePath,
                            "documents" to activity.getDir("flutter", Context.MODE_PRIVATE).absolutePath,
                        ),
                    )
                }
                "showNotification" -> {
                    showSystemNotification(
                        chatId = call.argument<String>("chatId") ?: "",
                        chatType = call.argument<Int>("chatType") ?: 1,
                        title = call.argument<String>("title") ?: "Yunhugram",
                        body = call.argument<String>("body") ?: "",
                        sound = call.argument<Boolean>("sound") ?: true,
                        vibrate = call.argument<Boolean>("vibrate") ?: true,
                        avatarPath = call.argument<String>("avatarPath") ?: "",
                    )
                    result.success(null)
                }
                "consumeInitialChat" -> {
                    val id = pendingChatId
                    val type = pendingChatType
                    pendingChatId = null
                    if (id.isNullOrEmpty()) {
                        result.success(null)
                    } else {
                        result.success(mapOf("chatId" to id, "chatType" to type))
                    }
                }
                "cancelChat" -> {
                    val chatId = call.argument<String>("chatId") ?: ""
                    if (chatId.isNotEmpty()) {
                        val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        nm.cancel(chatId.hashCode())
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun handleIntent(intent: Intent?) {
        val chatId = intent?.getStringExtra(EXTRA_CHAT_ID) ?: return
        if (chatId.isEmpty()) return
        val chatType = intent.getIntExtra(EXTRA_CHAT_TYPE, 1)
        pendingChatId = chatId
        pendingChatType = chatType
        channel?.invokeMethod("openChat", mapOf("chatId" to chatId, "chatType" to chatType))
    }

    private var pendingRuntimeKind: String = ""

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode == REQ_NOTIFICATIONS) {
            val granted = hasNotificationPermission() ||
                (grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
            pendingNotifResult?.success(granted)
            pendingNotifResult = null
            return true
        }
        if (requestCode == REQ_RUNTIME) {
            val kind = pendingRuntimeKind
            pendingRuntimeKind = ""
            val granted = if (kind.isNotEmpty()) {
                hasRuntimePermission(kind)
            } else {
                grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            }
            pendingRuntimeResult?.success(granted)
            pendingRuntimeResult = null
            return true
        }
        return false
    }

    private fun hasNotificationPermission(): Boolean {
        val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            return granted && nm.areNotificationsEnabled()
        }
        return nm.areNotificationsEnabled()
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(hasNotificationPermission())
            return
        }
        if (hasNotificationPermission()) {
            result.success(true)
            return
        }
        pendingNotifResult?.success(false)
        pendingNotifResult = result
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFICATIONS)
    }

    private fun permissionsForKind(kind: String): Array<String> = when (kind) {
        "microphone" -> arrayOf(Manifest.permission.RECORD_AUDIO)
        "camera" -> arrayOf(Manifest.permission.CAMERA)
        "bluetooth" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            emptyArray()
        }
        "call" -> buildList {
            add(Manifest.permission.RECORD_AUDIO)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                add(Manifest.permission.BLUETOOTH_CONNECT)
            }
        }.toTypedArray()
        "callVideo" -> buildList {
            add(Manifest.permission.RECORD_AUDIO)
            add(Manifest.permission.CAMERA)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                add(Manifest.permission.BLUETOOTH_CONNECT)
            }
        }.toTypedArray()
        "media" -> when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> arrayOf(
                Manifest.permission.READ_MEDIA_IMAGES,
                Manifest.permission.READ_MEDIA_VIDEO,
                Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED,
            )
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> arrayOf(
                Manifest.permission.READ_MEDIA_IMAGES,
                Manifest.permission.READ_MEDIA_VIDEO,
            )
            else -> arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
        "notifications" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            emptyArray()
        }
        else -> emptyArray()
    }

    private fun hasRuntimePermission(kind: String): Boolean {
        if (kind == "notifications") return hasNotificationPermission()
        if (kind == "media") {
            return when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE ->
                    activity.checkSelfPermission(Manifest.permission.READ_MEDIA_IMAGES) == PackageManager.PERMISSION_GRANTED ||
                        activity.checkSelfPermission(Manifest.permission.READ_MEDIA_VIDEO) == PackageManager.PERMISSION_GRANTED ||
                        activity.checkSelfPermission(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED) == PackageManager.PERMISSION_GRANTED
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                    activity.checkSelfPermission(Manifest.permission.READ_MEDIA_IMAGES) == PackageManager.PERMISSION_GRANTED ||
                        activity.checkSelfPermission(Manifest.permission.READ_MEDIA_VIDEO) == PackageManager.PERMISSION_GRANTED
                else ->
                    activity.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
            }
        }
        if (kind == "call") {
            return activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        }
        if (kind == "callVideo") {
            return activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED &&
                activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        }
        val perms = permissionsForKind(kind)
        return perms.all { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    }

    private fun requestRuntimePermission(kind: String, result: MethodChannel.Result) {
        if (kind == "notifications") {
            requestNotificationPermission(result)
            return
        }
        val perms = permissionsForKind(kind)
        if (perms.isEmpty() || hasRuntimePermission(kind)) {
            result.success(true)
            return
        }
        val missing = perms.filter {
            activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            result.success(true)
            return
        }
        pendingRuntimeResult?.success(false)
        pendingRuntimeKind = kind
        pendingRuntimeResult = result
        activity.runOnUiThread {
            try {
                activity.requestPermissions(missing.toTypedArray(), REQ_RUNTIME)
            } catch (_: Throwable) {
                pendingRuntimeKind = ""
                pendingRuntimeResult?.success(false)
                pendingRuntimeResult = null
            }
        }
    }

    private fun openSystemAppSettings() {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = android.net.Uri.parse("package:${activity.packageName}")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            activity.startActivity(intent)
        } catch (_: Exception) {
        }
    }

    private fun openSystemNotificationSettings() {
        val intent = Intent().apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                action = Settings.ACTION_APP_NOTIFICATION_SETTINGS
                putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            } else {
                action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                data = android.net.Uri.parse("package:${activity.packageName}")
            }
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            activity.startActivity(intent)
        } catch (_: Exception) {
        }
    }

    private fun ensureChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val specs = listOf(
            NotificationChannel(CHANNEL_PRIVATE, "私聊消息", NotificationManager.IMPORTANCE_HIGH),
            NotificationChannel(CHANNEL_GROUPS, "群聊消息", NotificationManager.IMPORTANCE_HIGH),
            NotificationChannel(CHANNEL_BOTS, "机器人消息", NotificationManager.IMPORTANCE_DEFAULT),
            NotificationChannel(CHANNEL_SILENT, "静音消息", NotificationManager.IMPORTANCE_LOW).apply {
                setSound(null, null)
                enableVibration(false)
            },
        )
        for (c in specs) {
            nm.createNotificationChannel(c)
        }
    }

    private fun showSystemNotification(
        chatId: String,
        chatType: Int,
        title: String,
        body: String,
        sound: Boolean,
        vibrate: Boolean,
        avatarPath: String = "",
    ) {
        if (!hasNotificationPermission()) return
        ensureChannels()
        val channelId = if (!sound && !vibrate) {
            CHANNEL_SILENT
        } else {
            when (chatType) {
                2 -> CHANNEL_GROUPS
                3 -> CHANNEL_BOTS
                else -> CHANNEL_PRIVATE
            }
        }
        val tapIntent = Intent(activity, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_CHAT_ID, chatId)
            putExtra(EXTRA_CHAT_TYPE, chatType)
        }
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pendingIntent = PendingIntent.getActivity(activity, chatId.hashCode(), tapIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(activity, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(activity)
        }
        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)
        loadCircularAvatar(avatarPath)?.let { builder.setLargeIcon(it) }

        val nm = activity.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(chatId.hashCode(), builder.build())
    }

    private fun loadCircularAvatar(path: String): Bitmap? {
        if (path.isEmpty()) return null
        return try {
            val raw = BitmapFactory.decodeFile(path) ?: return null
            val side = minOf(raw.width, raw.height).coerceAtMost(192)
            val scaled = Bitmap.createScaledBitmap(raw, side, side, true)
            val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            val r = side / 2f
            canvas.drawCircle(r, r, r, paint)
            paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
            canvas.drawBitmap(scaled, Rect(0, 0, side, side), Rect(0, 0, side, side), paint)
            if (scaled != raw) scaled.recycle()
            raw.recycle()
            out
        } catch (_: Exception) {
            null
        }
    }
}
