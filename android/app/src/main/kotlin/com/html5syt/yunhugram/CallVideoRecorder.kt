package com.html5syt.yunhugram

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.os.Process
import android.os.SystemClock
import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.FileOutputStream
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import java.nio.ByteBuffer
import java.util.ArrayDeque
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

/**
 * Android 原生高帧率（50–60fps）通话视频分轨录制器：
 * - 直接挂载 org.webrtc.VideoTrack.addSink 零阻塞接收 WebRTC 帧，彻底绕开 Dart captureFrame PNG 软编；
 * - 4 帧有界丢旧队列 + THREAD_PRIORITY_BACKGROUND 后台编码线程，确保屏幕共享、摄像头与 RTMP 推流不降帧；
 * - 使用 Android 原生 YuvImage（底层 JNI libjpeg-turbo）编码 JPEG Q88 并经 256KB 缓冲直写 .yhvid。
 */
internal object CallVideoRecorder {
    private const val PLUGIN_CLASS = "com.cloudwebrtc.webrtc.FlutterWebRTCPlugin"
    private const val MAX_PENDING_FRAMES = 4
    private const val FILE_BUFFER_BYTES = 256 * 1024
    private val YHVID_MAGIC = byteArrayOf('Y'.code.toByte(), 'H'.code.toByte(), 'V'.code.toByte(), 'I'.code.toByte(), 'D'.code.toByte(), '0'.code.toByte(), '0'.code.toByte(), '1'.code.toByte())
    private const val CODEC_JPEG: Byte = 1

    private val sessions = ConcurrentHashMap<String, TrackSession>()

    @Volatile private var reflectReady = false
    private var videoTrackCls: Class<*>? = null
    private var videoSinkCls: Class<*>? = null
    private var addSinkMethod: Method? = null
    private var removeSinkMethod: Method? = null
    private var frameRetainMethod: Method? = null
    private var frameReleaseMethod: Method? = null
    private var frameGetBufferMethod: Method? = null
    private var frameGetRotationMethod: Method? = null
    private var bufferToI420Method: Method? = null
    private var i420GetWidthMethod: Method? = null
    private var i420GetHeightMethod: Method? = null
    private var i420GetDataYMethod: Method? = null
    private var i420GetDataUMethod: Method? = null
    private var i420GetDataVMethod: Method? = null
    private var i420GetStrideYMethod: Method? = null
    private var i420GetStrideUMethod: Method? = null
    private var i420GetStrideVMethod: Method? = null
    private var i420ReleaseMethod: Method? = null

    private fun ensureReflection(): Boolean {
        if (reflectReady) return true
        return try {
            val vtCls = Class.forName("org.webrtc.VideoTrack")
            val vsCls = Class.forName("org.webrtc.VideoSink")
            val vfCls = Class.forName("org.webrtc.VideoFrame")
            val bufCls = Class.forName("org.webrtc.VideoFrame\$Buffer")
            val i420Cls = Class.forName("org.webrtc.VideoFrame\$I420Buffer")

            videoTrackCls = vtCls
            videoSinkCls = vsCls
            addSinkMethod = vtCls.getMethod("addSink", vsCls)
            removeSinkMethod = vtCls.getMethod("removeSink", vsCls)
            frameRetainMethod = vfCls.getMethod("retain")
            frameReleaseMethod = vfCls.getMethod("release")
            frameGetBufferMethod = vfCls.getMethod("getBuffer")
            frameGetRotationMethod = vfCls.getMethod("getRotation")
            bufferToI420Method = bufCls.getMethod("toI420")
            i420GetWidthMethod = i420Cls.getMethod("getWidth")
            i420GetHeightMethod = i420Cls.getMethod("getHeight")
            i420GetDataYMethod = i420Cls.getMethod("getDataY")
            i420GetDataUMethod = i420Cls.getMethod("getDataU")
            i420GetDataVMethod = i420Cls.getMethod("getDataV")
            i420GetStrideYMethod = i420Cls.getMethod("getStrideY")
            i420GetStrideUMethod = i420Cls.getMethod("getStrideU")
            i420GetStrideVMethod = i420Cls.getMethod("getStrideV")
            i420ReleaseMethod = i420Cls.getMethod("release")
            reflectReady = true
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun findVideoTrack(mediaTrackId: String): Any? {
        if (!ensureReflection()) return null
        val vtCls = videoTrackCls ?: return null
        return try {
            val plugin = Class.forName(PLUGIN_CLASS).getField("sharedSingleton").get(null) ?: return null
            val handler = findFieldValue(plugin, "methodCallHandler") ?: return null
            val getTrack = handler.javaClass.getMethod("getTrackForId", String::class.java, String::class.java)
            val track = getTrack.invoke(handler, mediaTrackId, null) ?: return null
            if (vtCls.isInstance(track)) track else null
        } catch (_: Throwable) {
            null
        }
    }

    private fun findFieldValue(target: Any, name: String): Any? {
        var cls: Class<*>? = target.javaClass
        while (cls != null) {
            try {
                val f = cls.getDeclaredField(name)
                f.isAccessible = true
                return f.get(target)
            } catch (_: NoSuchFieldException) {
                cls = cls.superclass
            }
        }
        return null
    }

    fun startTrack(
        trackKey: String,
        mediaTrackId: String,
        filePath: String,
        basePtsMs: Long,
        targetFps: Int,
    ): Boolean {
        if (trackKey.isEmpty() || mediaTrackId.isEmpty() || filePath.isEmpty()) return false
        val track = findVideoTrack(mediaTrackId) ?: return false
        val sinkIface = videoSinkCls ?: return false
        val addSink = addSinkMethod ?: return false

        stopTrack(trackKey)

        val clampedFps = targetFps.coerceIn(15, 60)
        val minIntervalMs = ((1000 / clampedFps) - 2).coerceAtLeast(1).toLong()
        val session = TrackSession(
            videoTrack = track,
            filePath = filePath,
            basePtsMs = basePtsMs.coerceAtLeast(0L),
            minIntervalMs = minIntervalMs,
        )

        val sinkProxy = Proxy.newProxyInstance(sinkIface.classLoader, arrayOf(sinkIface)) { _, method, args ->
            if (method.name == "onFrame" && args != null && args.isNotEmpty() && args[0] != null) {
                session.onFrame(args[0])
            }
            null
        }
        session.sinkProxy = sinkProxy
        session.start()

        return try {
            addSink.invoke(track, sinkProxy)
            sessions[trackKey] = session
            true
        } catch (_: Throwable) {
            session.stop()
            false
        }
    }

    fun stopTrack(trackKey: String): Map<String, Any> {
        val session = sessions.remove(trackKey)
            ?: return mapOf("ok" to false, "frameCount" to 0L, "lastMs" to 0L, "width" to 0, "height" to 0)
        session.stop()
        return mapOf(
            "ok" to true,
            "frameCount" to session.frameCount.get(),
            "lastMs" to session.lastMs.get(),
            "width" to session.width.get(),
            "height" to session.height.get(),
        )
    }

    fun stopAll() {
        val keys = sessions.keys.toList()
        for (k in keys) {
            sessions.remove(k)?.stop()
        }
    }

    private data class QueuedFrame(val ptsMs: Long, val frame: Any)

    private class TrackSession(
        private val videoTrack: Any,
        private val filePath: String,
        private val basePtsMs: Long,
        private val minIntervalMs: Long,
    ) {
        var sinkProxy: Any? = null
        val running = AtomicBoolean(false)
        val frameCount = AtomicLong(0L)
        val lastMs = AtomicLong(basePtsMs)
        val width = AtomicInteger(0)
        val height = AtomicInteger(0)

        private val startedAtMs = SystemClock.elapsedRealtime()
        private val queueLock = Object()
        private val queue = ArrayDeque<QueuedFrame>(MAX_PENDING_FRAMES + 1)
        private var hasAccepted = false
        private var lastAcceptedMs = 0L
        private var worker: Thread? = null

        fun start() {
            running.set(true)
            worker = thread(start = true, name = "YunhugramCallVidRec") {
                try {
                    Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
                } catch (_: Throwable) {}
                runWorker()
            }
        }

        fun onFrame(frame: Any) {
            if (!running.get()) return
            val elapsed = (SystemClock.elapsedRealtime() - startedAtMs).coerceAtLeast(0L)
            val ptsMs = basePtsMs + elapsed

            var dropped: Any? = null
            synchronized(queueLock) {
                if (!running.get()) return
                if (hasAccepted && ptsMs < lastAcceptedMs + minIntervalMs) {
                    return
                }
                try {
                    frameRetainMethod?.invoke(frame)
                } catch (_: Throwable) {
                    return
                }
                hasAccepted = true
                lastAcceptedMs = ptsMs
                if (queue.size >= MAX_PENDING_FRAMES) {
                    dropped = queue.pollFirst()?.frame
                }
                queue.addLast(QueuedFrame(ptsMs, frame))
                queueLock.notify()
            }
            if (dropped != null) {
                try { frameReleaseMethod?.invoke(dropped) } catch (_: Throwable) {}
            }
        }

        fun stop() {
            running.set(false)
            val sink = sinkProxy
            if (sink != null) {
                try { removeSinkMethod?.invoke(videoTrack, sink) } catch (_: Throwable) {}
            }
            synchronized(queueLock) {
                queueLock.notifyAll()
            }
            try { worker?.join(3000) } catch (_: Throwable) {}
            worker = null
            synchronized(queueLock) {
                while (queue.isNotEmpty()) {
                    val f = queue.pollFirst()?.frame
                    if (f != null) {
                        try { frameReleaseMethod?.invoke(f) } catch (_: Throwable) {}
                    }
                }
            }
        }

        private fun runWorker() {
            val out = try {
                BufferedOutputStream(FileOutputStream(filePath), FILE_BUFFER_BYTES)
            } catch (_: Throwable) {
                return
            }
            try {
                out.write(YHVID_MAGIC)
                var nv21Buf = ByteArray(0)
                val jpegOut = ByteArrayOutputStream(192 * 1024)
                val hdr = ByteArray(21)

                while (true) {
                    val item: QueuedFrame? = synchronized(queueLock) {
                        while (queue.isEmpty() && running.get()) {
                            try { queueLock.wait() } catch (_: InterruptedException) { break }
                        }
                        if (queue.isEmpty()) null else queue.pollFirst()
                    }
                    if (item == null) {
                        if (!running.get()) break
                        continue
                    }

                    try {
                        val buffer = frameGetBufferMethod?.invoke(item.frame) ?: continue
                        val rotation = (frameGetRotationMethod?.invoke(item.frame) as? Number)?.toInt() ?: 0
                        val i420 = bufferToI420Method?.invoke(buffer) ?: continue
                        try {
                            val srcW = (i420GetWidthMethod?.invoke(i420) as? Number)?.toInt() ?: 0
                            val srcH = (i420GetHeightMethod?.invoke(i420) as? Number)?.toInt() ?: 0
                            if (srcW < 16 || srcH < 16 || srcW > 7680 || srcH > 4320) continue

                            val yBuf = i420GetDataYMethod?.invoke(i420) as? ByteBuffer ?: continue
                            val uBuf = i420GetDataUMethod?.invoke(i420) as? ByteBuffer ?: continue
                            val vBuf = i420GetDataVMethod?.invoke(i420) as? ByteBuffer ?: continue
                            val yStride = (i420GetStrideYMethod?.invoke(i420) as? Number)?.toInt() ?: srcW
                            val uStride = (i420GetStrideUMethod?.invoke(i420) as? Number)?.toInt() ?: (srcW / 2)
                            val vStride = (i420GetStrideVMethod?.invoke(i420) as? Number)?.toInt() ?: (srcW / 2)

                            val normRot = ((rotation % 360) + 360) % 360
                            val dstW = (if (normRot == 90 || normRot == 270) srcH else srcW) and 1.inv()
                            val dstH = (if (normRot == 90 || normRot == 270) srcW else srcH) and 1.inv()
                            if (dstW < 16 || dstH < 16) continue

                            val needed = dstW * dstH * 3 / 2
                            if (nv21Buf.size < needed) {
                                nv21Buf = ByteArray(needed)
                            }
                            packI420ToNv21(
                                yBuf, uBuf, vBuf,
                                yStride, uStride, vStride,
                                srcW, srcH, normRot,
                                nv21Buf, dstW, dstH,
                            )

                            jpegOut.reset()
                            val yuv = YuvImage(nv21Buf, ImageFormat.NV21, dstW, dstH, null)
                            if (!yuv.compressToJpeg(Rect(0, 0, dstW, dstH), 88, jpegOut)) continue
                            val jpegLen = jpegOut.size()
                            if (jpegLen < 16) continue

                            writeU64LE(hdr, 0, item.ptsMs)
                            writeU32LE(hdr, 8, dstW)
                            writeU32LE(hdr, 12, dstH)
                            hdr[16] = CODEC_JPEG
                            writeU32LE(hdr, 17, jpegLen)

                            out.write(hdr)
                            jpegOut.writeTo(out)

                            width.set(dstW)
                            height.set(dstH)
                            var prev = lastMs.get()
                            while (item.ptsMs > prev && !lastMs.compareAndSet(prev, item.ptsMs)) {
                                prev = lastMs.get()
                            }
                            frameCount.incrementAndGet()
                        } finally {
                            try { i420ReleaseMethod?.invoke(i420) } catch (_: Throwable) {}
                        }
                    } catch (_: Throwable) {
                    } finally {
                        try { frameReleaseMethod?.invoke(item.frame) } catch (_: Throwable) {}
                    }
                }
                out.flush()
            } catch (_: Throwable) {
            } finally {
                try { out.close() } catch (_: Throwable) {}
            }
        }
    }

    private fun packI420ToNv21(
        yBuf: ByteBuffer,
        uBuf: ByteBuffer,
        vBuf: ByteBuffer,
        yStride: Int,
        uStride: Int,
        vStride: Int,
        srcW: Int,
        srcH: Int,
        rotation: Int,
        dst: ByteArray,
        dstW: Int,
        dstH: Int,
    ) {
        val yBase = yBuf.position()
        val uBase = uBuf.position()
        val vBase = vBuf.position()
        val uvOffset = dstW * dstH

        if (rotation == 0) {
            // 快速路径：无旋转时逐行块拷贝 Y，交错拷贝 VU（NV21）
            val yDup = yBuf.duplicate()
            for (row in 0 until dstH) {
                yDup.position(yBase + row * yStride)
                yDup.get(dst, row * dstW, dstW)
            }
            val uvH = dstH / 2
            val uvW = dstW / 2
            var outIdx = uvOffset
            for (row in 0 until uvH) {
                val uRow = uBase + row * uStride
                val vRow = vBase + row * vStride
                for (col in 0 until uvW) {
                    dst[outIdx++] = vBuf.get(vRow + col)
                    dst[outIdx++] = uBuf.get(uRow + col)
                }
            }
            return
        }

        // 旋转路径（90 / 180 / 270 度，移动端前后置摄像头常见方向）
        for (dy in 0 until dstH) {
            val rowOff = dy * dstW
            for (dx in 0 until dstW) {
                val sx: Int
                val sy: Int
                when (rotation) {
                    90 -> {
                        sx = dy
                        sy = srcH - 1 - dx
                    }
                    180 -> {
                        sx = srcW - 1 - dx
                        sy = srcH - 1 - dy
                    }
                    else -> { // 270
                        sx = srcW - 1 - dy
                        sy = dx
                    }
                }
                dst[rowOff + dx] = yBuf.get(yBase + sy * yStride + sx)
            }
        }

        val uvH = dstH / 2
        val uvW = dstW / 2
        var outIdx = uvOffset
        for (dy in 0 until uvH) {
            val py = dy * 2
            for (dx in 0 until uvW) {
                val px = dx * 2
                val sx: Int
                val sy: Int
                when (rotation) {
                    90 -> {
                        sx = py
                        sy = srcH - 1 - px
                    }
                    180 -> {
                        sx = srcW - 1 - px
                        sy = srcH - 1 - py
                    }
                    else -> { // 270
                        sx = srcW - 1 - py
                        sy = px
                    }
                }
                val uvx = (sx shr 1).coerceIn(0, (srcW / 2) - 1)
                val uvy = (sy shr 1).coerceIn(0, (srcH / 2) - 1)
                dst[outIdx++] = vBuf.get(vBase + uvy * vStride + uvx)
                dst[outIdx++] = uBuf.get(uBase + uvy * uStride + uvx)
            }
        }
    }

    private fun writeU32LE(dst: ByteArray, offset: Int, v: Int) {
        dst[offset] = (v and 0xff).toByte()
        dst[offset + 1] = ((v ushr 8) and 0xff).toByte()
        dst[offset + 2] = ((v ushr 16) and 0xff).toByte()
        dst[offset + 3] = ((v ushr 24) and 0xff).toByte()
    }

    private fun writeU64LE(dst: ByteArray, offset: Int, v: Long) {
        dst[offset] = (v and 0xffL).toByte()
        dst[offset + 1] = ((v ushr 8) and 0xffL).toByte()
        dst[offset + 2] = ((v ushr 16) and 0xffL).toByte()
        dst[offset + 3] = ((v ushr 24) and 0xffL).toByte()
        dst[offset + 4] = ((v ushr 32) and 0xffL).toByte()
        dst[offset + 5] = ((v ushr 40) and 0xffL).toByte()
        dst[offset + 6] = ((v ushr 48) and 0xffL).toByte()
        dst[offset + 7] = ((v ushr 56) and 0xffL).toByte()
    }
}
