package com.html5syt.yunhugram

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.MediaStore
import androidx.core.content.FileProvider
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Size
import android.view.Surface
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.FileOutputStream
import kotlin.math.abs

/** 负责 Android 附件面板实时相机预览与拍照，复用统一相机通道并自动申请相机权限。 */
class CameraPreviewBridge(private val activity: Activity) {
    companion object {
        private const val REQ_CAMERA = 9108
        private const val REQ_SYS_PHOTO = 9109
        private const val REQ_SYS_VIDEO = 9110
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var textureRegistry: TextureRegistry? = null
    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null

    private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var previewSurface: Surface? = null
    private var imageReader: ImageReader? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null

    private var sensorOrientation: Int = 90
    private var isFrontFacing: Boolean = false
    private var sessionToken: Int = 0

    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingPermDeviceIndex: Int = 0
    private var pendingCaptureResult: MethodChannel.Result? = null
    private var pendingSystemCameraResult: MethodChannel.Result? = null
    private var pendingSystemCameraFile: File? = null
    private var pendingSystemCameraVideo: Boolean = false

    fun register(engine: FlutterEngine) {
        textureRegistry = engine.renderer
        MethodChannel(engine.dartExecutor.binaryMessenger, "yunhugram/camera")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val deviceIndex = call.argument<Int>("deviceIndex") ?: 0
                        startWithPermission(deviceIndex, result)
                    }
                    "capturePhoto" -> capturePhoto(result)
                    "openSystemCamera" -> {
                        val mode = call.argument<String>("mode") ?: "photo"
                        openSystemCamera(mode == "video", result)
                    }
                    "stop" -> {
                        stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQ_CAMERA) return false
        val pending = pendingPermResult ?: return true
        val index = pendingPermDeviceIndex
        pendingPermResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            pending.success(mapOf("ok" to false, "denied" to true))
            return true
        }
        openCamera(index, pending)
        return true
    }

    private fun hasCameraPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return activity.checkSelfPermission(Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun startWithPermission(deviceIndex: Int, result: MethodChannel.Result) {
        if (hasCameraPermission() || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            openCamera(deviceIndex, result)
            return
        }
        pendingPermResult?.success(mapOf("ok" to false, "denied" to true))
        pendingPermResult = result
        pendingPermDeviceIndex = deviceIndex
        activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), REQ_CAMERA)
    }

    private fun ensureThread(): Handler {
        val existing = cameraHandler
        if (existing != null && cameraThread?.isAlive == true) return existing
        val thread = HandlerThread("YunhugramCamera").apply { start() }
        cameraThread = thread
        return Handler(thread.looper).also { cameraHandler = it }
    }

    @SuppressLint("MissingPermission")
    private fun openCamera(deviceIndex: Int, result: MethodChannel.Result) {
        stop()
        val registry = textureRegistry
        if (registry == null) {
            result.success(mapOf("ok" to false))
            return
        }
        val manager = activity.getSystemService(Context.CAMERA_SERVICE) as? CameraManager
        if (manager == null) {
            result.success(mapOf("ok" to false))
            return
        }
        val ids = try {
            manager.cameraIdList
        } catch (_: Exception) {
            emptyArray()
        }
        if (ids.isEmpty()) {
            result.success(mapOf("ok" to false))
            return
        }

        val preferFacing = if (deviceIndex == 1) {
            CameraCharacteristics.LENS_FACING_FRONT
        } else {
            CameraCharacteristics.LENS_FACING_BACK
        }
        val chosenId = ids.firstOrNull { id ->
            try {
                manager.getCameraCharacteristics(id)
                    .get(CameraCharacteristics.LENS_FACING) == preferFacing
            } catch (_: Exception) {
                false
            }
        } ?: ids.first()

        val chars = try {
            manager.getCameraCharacteristics(chosenId)
        } catch (_: Exception) {
            result.success(mapOf("ok" to false))
            return
        }
        val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        if (map == null) {
            result.success(mapOf("ok" to false))
            return
        }

        sensorOrientation = chars.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        isFrontFacing = chars.get(CameraCharacteristics.LENS_FACING) ==
            CameraCharacteristics.LENS_FACING_FRONT

        val previewSizes = map.getOutputSizes(SurfaceTexture::class.java) ?: emptyArray()
        val previewSize = pickSize(previewSizes, targetLong = 960, maxLong = 1280)
        val jpegSizes = map.getOutputSizes(ImageFormat.JPEG) ?: previewSizes
        val captureSize = pickSize(jpegSizes, targetLong = 1600, maxLong = 2048)

        val token = ++sessionToken
        val entry = registry.createSurfaceTexture()
        entry.surfaceTexture().setDefaultBufferSize(previewSize.width, previewSize.height)
        val surface = Surface(entry.surfaceTexture())
        val reader = ImageReader.newInstance(
            captureSize.width,
            captureSize.height,
            ImageFormat.JPEG,
            2,
        )
        textureEntry = entry
        previewSurface = surface
        imageReader = reader

        val handler = ensureThread()
        reader.setOnImageAvailableListener({ r ->
            val pending = pendingCaptureResult
            pendingCaptureResult = null
            val image = try {
                r.acquireLatestImage()
            } catch (_: Exception) {
                null
            }
            if (image == null) {
                mainHandler.post { pending?.success(null) }
                return@setOnImageAvailableListener
            }
            val savedPath = try {
                val buf = image.planes[0].buffer
                val bytes = ByteArray(buf.remaining())
                buf.get(bytes)
                val out = File(
                    activity.cacheDir,
                    "yunhugram_cam_${System.currentTimeMillis()}.jpg",
                )
                FileOutputStream(out).use { it.write(bytes) }
                out.absolutePath
            } catch (_: Exception) {
                null
            } finally {
                image.close()
            }
            mainHandler.post { pending?.success(savedPath) }
        }, handler)

        var replied = false
        fun reply(payload: Map<String, Any>) {
            if (replied) return
            replied = true
            mainHandler.post { result.success(payload) }
        }

        val swapped = sensorOrientation == 90 || sensorOrientation == 270
        val outWidth = if (swapped) previewSize.height else previewSize.width
        val outHeight = if (swapped) previewSize.width else previewSize.height

        try {
            manager.openCamera(chosenId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (token != sessionToken) {
                        try { camera.close() } catch (_: Exception) {}
                        reply(mapOf("ok" to false))
                        return
                    }
                    cameraDevice = camera
                    try {
                        @Suppress("DEPRECATION")
                        camera.createCaptureSession(
                            listOf(surface, reader.surface),
                            object : CameraCaptureSession.StateCallback() {
                                override fun onConfigured(session: CameraCaptureSession) {
                                    if (token != sessionToken || cameraDevice == null) {
                                        try { session.close() } catch (_: Exception) {}
                                        reply(mapOf("ok" to false))
                                        return
                                    }
                                    captureSession = session
                                    try {
                                        val req = camera.createCaptureRequest(
                                            CameraDevice.TEMPLATE_PREVIEW,
                                        ).apply {
                                            addTarget(surface)
                                            set(
                                                CaptureRequest.CONTROL_AF_MODE,
                                                CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                                            )
                                            set(
                                                CaptureRequest.CONTROL_AE_MODE,
                                                CaptureRequest.CONTROL_AE_MODE_ON,
                                            )
                                        }
                                        session.setRepeatingRequest(req.build(), null, handler)
                                        reply(
                                            mapOf(
                                                "ok" to true,
                                                "textureId" to entry.id(),
                                                "width" to outWidth,
                                                "height" to outHeight,
                                                "deviceCount" to ids.size,
                                            ),
                                        )
                                    } catch (_: Exception) {
                                        stop()
                                        reply(mapOf("ok" to false))
                                    }
                                }

                                override fun onConfigureFailed(session: CameraCaptureSession) {
                                    stop()
                                    reply(mapOf("ok" to false))
                                }
                            },
                            handler,
                        )
                    } catch (_: Exception) {
                        stop()
                        reply(mapOf("ok" to false))
                    }
                }

                override fun onDisconnected(camera: CameraDevice) {
                    try { camera.close() } catch (_: Exception) {}
                    if (cameraDevice == camera) cameraDevice = null
                    reply(mapOf("ok" to false))
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    try { camera.close() } catch (_: Exception) {}
                    if (cameraDevice == camera) cameraDevice = null
                    reply(mapOf("ok" to false))
                }
            }, handler)
        } catch (_: Exception) {
            stop()
            reply(mapOf("ok" to false))
        }
    }

    private fun capturePhoto(result: MethodChannel.Result) {
        val camera = cameraDevice
        val session = captureSession
        val reader = imageReader
        val handler = cameraHandler
        if (camera == null || session == null || reader == null || handler == null) {
            result.success(null)
            return
        }
        pendingCaptureResult?.success(null)
        pendingCaptureResult = result
        try {
            val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                addTarget(reader.surface)
                set(
                    CaptureRequest.CONTROL_AF_MODE,
                    CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                )
                set(
                    CaptureRequest.CONTROL_AE_MODE,
                    CaptureRequest.CONTROL_AE_MODE_ON,
                )
                set(CaptureRequest.JPEG_ORIENTATION, computeJpegOrientation())
            }
            session.capture(req.build(), null, handler)
        } catch (_: Exception) {
            pendingCaptureResult = null
            result.success(null)
        }
    }

    private fun computeJpegOrientation(): Int {
        val rotation = try {
            @Suppress("DEPRECATION")
            activity.windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
        } catch (_: Exception) {
            Surface.ROTATION_0
        }
        val deviceDegrees = when (rotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
        return if (isFrontFacing) {
            (sensorOrientation + deviceDegrees) % 360
        } else {
            (sensorOrientation - deviceDegrees + 360) % 360
        }
    }

    private fun pickSize(sizes: Array<Size>, targetLong: Int, maxLong: Int): Size {
        if (sizes.isEmpty()) return Size(640, 480)
        val filtered = sizes.filter { maxOf(it.width, it.height) <= maxLong }
        val pool = if (filtered.isNotEmpty()) filtered else sizes.toList()
        return pool.minByOrNull { s ->
            val longSide = maxOf(s.width, s.height)
            val shortSide = minOf(s.width, s.height)
            val ratio = longSide.toDouble() / shortSide.coerceAtLeast(1).toDouble()
            abs(longSide - targetLong) + abs(ratio - 4.0 / 3.0) * 200.0
        } ?: Size(640, 480)
    }

    private fun openSystemCamera(isVideo: Boolean, result: MethodChannel.Result) {
        stop()
        pendingSystemCameraResult?.let { prev ->
            pendingSystemCameraResult = null
            prev.success(null)
        }
        try {
            val dir = File(activity.cacheDir, "camera_captures")
            if (!dir.exists()) dir.mkdirs()
            val ext = if (isVideo) "mp4" else "jpg"
            val outFile = File(dir, "sys_${System.currentTimeMillis()}.$ext")
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                outFile,
            )
            val action = if (isVideo) {
                MediaStore.ACTION_VIDEO_CAPTURE
            } else {
                MediaStore.ACTION_IMAGE_CAPTURE
            }
            val intent = Intent(action).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            pendingSystemCameraResult = result
            pendingSystemCameraFile = outFile
            pendingSystemCameraVideo = isVideo
            activity.startActivityForResult(intent, if (isVideo) REQ_SYS_VIDEO else REQ_SYS_PHOTO)
        } catch (_: Throwable) {
            pendingSystemCameraResult = null
            pendingSystemCameraFile = null
            result.success(null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_SYS_PHOTO && requestCode != REQ_SYS_VIDEO) return false
        val pending = pendingSystemCameraResult
        val target = pendingSystemCameraFile
        val isVideo = pendingSystemCameraVideo || requestCode == REQ_SYS_VIDEO
        pendingSystemCameraResult = null
        pendingSystemCameraFile = null
        pendingSystemCameraVideo = false
        if (pending == null) return true
        if (resultCode != Activity.RESULT_OK) {
            try { target?.delete() } catch (_: Throwable) {}
            pending.success(null)
            return true
        }
        var finalPath: String? = null
        if (target != null && target.exists() && target.length() > 0L) {
            finalPath = target.absolutePath
        } else {
            val uri: Uri? = data?.data
            if (uri != null && target != null) {
                try {
                    activity.contentResolver.openInputStream(uri)?.use { inp ->
                        FileOutputStream(target).use { out -> inp.copyTo(out) }
                    }
                    if (target.exists() && target.length() > 0L) {
                        finalPath = target.absolutePath
                    }
                } catch (_: Throwable) {}
            }
        }
        if (finalPath != null) {
            pending.success(mapOf("path" to finalPath, "isVideo" to isVideo))
        } else {
            pending.success(null)
        }
        return true
    }

    fun stop() {
        sessionToken++
        pendingCaptureResult?.let { pending ->
            pendingCaptureResult = null
            mainHandler.post { pending.success(null) }
        }
        try { captureSession?.close() } catch (_: Exception) {}
        captureSession = null
        try { cameraDevice?.close() } catch (_: Exception) {}
        cameraDevice = null
        try { imageReader?.close() } catch (_: Exception) {}
        imageReader = null
        try { previewSurface?.release() } catch (_: Exception) {}
        previewSurface = null
        try { textureEntry?.release() } catch (_: Exception) {}
        textureEntry = null
        cameraThread?.quitSafely()
        cameraThread = null
        cameraHandler = null
    }
}
