package com.html5syt.yunhugram

import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** 负责系统分享、保存附件、系统通知及运行时权限等平台操作。 */
class MainActivity : FlutterActivity() {
    private val notifications by lazy { NotificationBridge(this) }
    private var deepLinkChannel: MethodChannel? = null
    private var pendingDeepLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerGallery(flutterEngine)
        registerDownloads(flutterEngine, this)
        registerVoiceSegments(flutterEngine)
        registerScreenShare(flutterEngine, this)
        notifications.register(flutterEngine)
        notifications.handleIntent(intent)
        registerDeepLink(flutterEngine)
        handleDeepLinkIntent(intent)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yunhugram/sharing")
            .setMethodCallHandler { call, result ->
                val target = when (call.argument<String>("target")) {
                    "wechat" -> "com.tencent.mm"
                    "qq" -> "com.tencent.mobileqq"
                    else -> null
                }
                if (target == null) {
                    result.error("target", "未知分享对象", null)
                    return@setMethodCallHandler
                }
                val launch = packageManager.getLaunchIntentForPackage(target)
                if (launch == null) {
                    result.error("missing", "未安装目标应用", null)
                    return@setMethodCallHandler
                }
                try {
                    when (call.method) {
                        "shareText" -> {
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                setPackage(target)
                                putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                            }
                            if (intent.resolveActivity(packageManager) != null) {
                                startActivity(intent)
                                result.success("opened")
                            } else {
                                // 部分版本不支持文本分享，由 Dart 先复制链接再打开目标应用。
                                result.success("copy")
                            }
                        }
                        "openTarget" -> { startActivity(launch); result.success(null) }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("share", "无法打开分享", null)
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        notifications.handleIntent(intent)
        handleDeepLinkIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (notifications.onRequestPermissionsResult(requestCode, grantResults)) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun registerGallery(engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "yunhugram/gallery", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                if (call.method != "savePng" || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val data = call.arguments as ByteArray
                try {
                    val images = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, "Yunhugram-QR.png")
                        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                        put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Yunhugram")
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                    val uri = checkNotNull(contentResolver.insert(images, values))
                    try {
                        checkNotNull(contentResolver.openOutputStream(uri)).use { it.write(data) }
                        values.clear()
                        values.put(MediaStore.Images.Media.IS_PENDING, 0)
                        contentResolver.update(uri, values, null, null)
                    } catch (error: Exception) {
                        contentResolver.delete(uri, null, null)
                        throw error
                    }
                    result.success(null)
                } catch (_: Exception) {
                    result.error("save", "无法保存二维码图片", null)
                }
            }
    }

    private fun registerDeepLink(engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "yunhugram/deep_link")
        deepLinkChannel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method == "getInitialLink") {
                val link = pendingDeepLink
                pendingDeepLink = null
                result.success(link)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun handleDeepLinkIntent(intent: Intent?) {
        val data = intent?.data ?: return
        if (!"yunhu".equals(data.scheme, ignoreCase = true)) return
        val url = data.toString()
        val channel = deepLinkChannel
        if (channel != null) {
            channel.invokeMethod("openDeepLink", url)
        } else {
            pendingDeepLink = url
        }
    }
}
