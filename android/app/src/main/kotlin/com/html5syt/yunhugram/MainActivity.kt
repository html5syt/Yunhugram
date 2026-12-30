package com.html5syt.yunhugram

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.view.RoundedCorner
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** 负责系统分享、保存附件、系统通知及运行时权限等平台操作。 */
class MainActivity : FlutterFragmentActivity() {
    private val notifications by lazy { NotificationBridge(this) }
    private val incomingCall by lazy { IncomingCallBridge(this) }
    private val cameraBridge by lazy { CameraPreviewBridge(this) }
    private var deepLinkChannel: MethodChannel? = null
    private var pendingDeepLink: String? = null
    private var mediaFullscreen: Boolean = false
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var notifChannelForNetwork: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        KeepAliveService.start(this)
        registerNetworkObserver()
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        // 部分国产 ROM（OriginOS / ColorOS）在首次附着窗口后需重设一次窗口参数，
        // 否则系统仅派发 onBackStarted，不派发 onBackProgressed。
        window.attributes = window.attributes
    }

    override fun onResume() {
        super.onResume()
        if (mediaFullscreen) {
            applySystemBarsVisibility(fullscreen = true)
        }
    }

    override fun onDestroy() {
        unregisterNetworkObserver()
        RtmpMediaBridge.stop()
        cameraBridge.stop()
        super.onDestroy()
    }

    private fun applySystemBarsVisibility(fullscreen: Boolean) {
        mediaFullscreen = fullscreen
        runOnUiThread {
            val controller = WindowCompat.getInsetsController(window, window.decorView)
            if (fullscreen) {
                controller.systemBarsBehavior =
                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                controller.hide(WindowInsetsCompat.Type.systemBars())
            } else {
                controller.show(WindowInsetsCompat.Type.systemBars())
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerGallery(flutterEngine)
        registerDownloads(flutterEngine, this)
        registerVoiceSegments(flutterEngine)
        registerScreenShare(flutterEngine, this)
        RtmpMediaBridge.register(flutterEngine)
        incomingCall.register(flutterEngine)
        incomingCall.handleIntent(intent)
        cameraBridge.register(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yunhugram/system_ui")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setFullscreen" -> {
                        applySystemBarsVisibility(fullscreen = call.argument<Boolean>("enabled") == true)
                        result.success(null)
                    }
                    "applyDisplayModeAuto" -> {
                        runOnUiThread {
                            val attrs = window.attributes
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                attrs.preferredDisplayModeId = 0
                            }
                            window.attributes = attrs
                        }
                        result.success(null)
                    }
                    "getCornerRadius" -> {
                        val density = resources.displayMetrics.density.takeIf { it > 0f } ?: 1f
                        val radiusDp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            window.decorView.rootWindowInsets
                                ?.getRoundedCorner(RoundedCorner.POSITION_TOP_LEFT)
                                ?.radius
                                ?.toDouble()
                                ?.div(density)
                        } else {
                            null
                        }
                        result.success(radiusDp)
                    }
                    else -> result.notImplemented()
                }
            }
        notifications.register(flutterEngine)
        notifChannelForNetwork = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yunhugram/network")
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
        incomingCall.handleIntent(intent)
        handleDeepLinkIntent(intent)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (cameraBridge.onActivityResult(requestCode, resultCode, data)) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (notifications.onRequestPermissionsResult(requestCode, grantResults)) {
            return
        }
        if (cameraBridge.onRequestPermissionsResult(requestCode, grantResults)) {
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

    private fun registerNetworkObserver() {
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    runOnUiThread {
                        try {
                            notifChannelForNetwork?.invokeMethod("onNetworkAvailable", null)
                        } catch (_: Throwable) {}
                    }
                }
            }
            cm.registerDefaultNetworkCallback(cb)
            networkCallback = cb
        } catch (_: Throwable) {}
    }

    private fun unregisterNetworkObserver() {
        val cb = networkCallback ?: return
        networkCallback = null
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.unregisterNetworkCallback(cb)
        } catch (_: Throwable) {}
    }
}
