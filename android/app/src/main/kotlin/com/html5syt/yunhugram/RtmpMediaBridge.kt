package com.html5syt.yunhugram

import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Build
import android.os.Process
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.reflect.Constructor
import java.lang.reflect.Method
import java.io.BufferedInputStream
import java.io.EOFException
import java.lang.reflect.Proxy
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.roundToInt

/**
 * Android 端内置 RTMP 硬件解码与 WebRTC 直通注入桥接器（不依赖任何外部命令行工具）：
 * - 通过本机回环 TCP 连接 Rust RtmpBridgeHub；
 * - Type 3（Annex-B H.264）经 MediaCodec 硬件解码为 YUV420 并通过 ExternalVideoFrameProcessing
 *   直接替换活跃的 LocalVideoTrack 视频帧；
 * - Type 2（48kHz PCM）经抗混叠重采样直接混入 WebRTC 上行音频通道，本地完全静音无回声。
 */
internal object RtmpMediaBridge {
    private const val CHANNEL = "yunhugram/live_native"
    private const val PLUGIN_CLASS = "com.cloudwebrtc.webrtc.FlutterWebRTCPlugin"
    private const val VIDEO_PROC_IFACE =
        "com.cloudwebrtc.webrtc.video.LocalVideoTrack\$ExternalVideoFrameProcessing"
    private const val AUDIO_PROC_IFACE =
        "com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter\$ExternalAudioFrameProcessing"
    private const val AUDIO_RATE = 48000
    private const val RING_CAPACITY = 16384
    private const val PREBUFFER_SAMPLES = 960
    private const val MAX_BUFFERED_SAMPLES = 4800

    private val audioLock = Any()
    private val audioRing = ShortArray(RING_CAPACITY)
    private var readPos = 0
    private var writePos = 0
    private var ringCount = 0
    private var primed = false
    private var lastSample = 0f

    private val videoLock = Any()
    private var latestI420: Any? = null

    private var i420Allocate: Method? = null
    private var i420GetDataY: Method? = null
    private var i420GetDataU: Method? = null
    private var i420GetDataV: Method? = null
    private var i420GetStrideY: Method? = null
    private var i420GetStrideU: Method? = null
    private var i420GetStrideV: Method? = null
    private var i420Retain: Method? = null
    private var i420Release: Method? = null
    private var videoFrameCtor: Constructor<*>? = null
    private var videoFrameGetTs: Method? = null
    private var webrtcReflectReady = false

    @Volatile private var running = false
    @Volatile private var suppressMic = false
    @Volatile private var audioOnly = false
    @Volatile private var targetSampleRate = AUDIO_RATE

    private var audioSocket: Socket? = null
    private var videoSocket: Socket? = null
    private var audioNetThread: Thread? = null
    private var videoNetThread: Thread? = null
    private var decoder: MediaCodec? = null
    private var decoderMime = ""
    private var decoderW = 0
    private var decoderH = 0
    private var registeredVideoTrack: Any? = null
    private var registeredVideoProc: Any? = null
    private var registeredAudioProc: Any? = null

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRtmpBridge" -> {
                        val port = call.argument<Int>("port") ?: 0
                        val chatId = call.argument<String>("chatId") ?: ""
                        val onlyAudio = call.argument<Boolean>("audioOnly") ?: false
                        val trackId = call.argument<String>("videoTrackId") ?: ""
                        val muteMic = call.argument<Boolean>("suppressMic") ?: false
                        val ok = start(port, chatId, onlyAudio, trackId, muteMic)
                        result.success(if (ok) "android-rtmp-bridge" else "")
                    }
                    "setRtmpSuppressMic" -> {
                        suppressMic = call.argument<Boolean>("suppress") ?: false
                        result.success(null)
                    }
                    "stopRtmpBridge" -> {
                        stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    fun start(
        port: Int,
        chatId: String,
        onlyAudio: Boolean,
        videoTrackId: String,
        initialSuppressMic: Boolean,
    ): Boolean {
        if (port <= 0 || chatId.isEmpty()) return false
        stop()
        audioOnly = onlyAudio
        suppressMic = initialSuppressMic
        running = true

        synchronized(audioLock) {
            readPos = 0
            writePos = 0
            ringCount = 0
            primed = false
            lastSample = 0f
        }

        if (!onlyAudio && videoTrackId.isNotEmpty()) {
            attachVideoProcessor(videoTrackId)
        }
        attachAudioProcessor()

        audioNetThread = thread(start = true, name = "YunhugramRtmpAudio") {
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            } catch (_: Exception) {}
            runAudioTcpLoop(port, chatId)
        }
        if (!onlyAudio) {
            videoNetThread = thread(start = true, name = "YunhugramRtmpVideo") {
                try {
                    Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY)
                } catch (_: Exception) {}
                runVideoTcpLoop(port, chatId)
            }
        }
        return true
    }

    fun stop() {
        running = false
        try { audioSocket?.close() } catch (_: Exception) {}
        audioSocket = null
        try { videoSocket?.close() } catch (_: Exception) {}
        videoSocket = null

        for (t in listOf(audioNetThread, videoNetThread)) {
            if (t != null && t != Thread.currentThread()) {
                try { t.join(300) } catch (_: InterruptedException) {}
            }
        }
        audioNetThread = null
        videoNetThread = null

        releaseDecoder()
        detachVideoProcessor()
        detachAudioProcessor()

        synchronized(videoLock) {
            releaseI420(latestI420)
            latestI420 = null
        }
        synchronized(audioLock) {
            readPos = 0
            writePos = 0
            ringCount = 0
            primed = false
            lastSample = 0f
        }
    }

    private fun runAudioTcpLoop(port: Int, chatId: String) {
        try {
            val s = Socket()
            audioSocket = s
            s.tcpNoDelay = true
            s.receiveBufferSize = 1024 * 1024
            s.connect(InetSocketAddress("127.0.0.1", port), 3000)
            s.getOutputStream().apply {
                write("$chatId audio\n".toByteArray(Charsets.UTF_8))
                flush()
            }
            val input = BufferedInputStream(s.getInputStream(), 32768)
            val hdr = ByteArray(14)
            var body = ByteArray(0)
            while (running) {
                readExact(input, hdr, 14)
                if (hdr[0].toInt() != 0x59) break
                val kind = hdr[1].toInt() and 0xff
                val b = readU32LE(hdr, 6)
                val len = readU32LE(hdr, 10)
                if (len <= 0 || len > 8 * 1024 * 1024) break
                if (body.size < len) body = ByteArray(len)
                readExact(input, body, len)
                if (kind == 2) {
                    val channels = if (b == 1) 1 else 2
                    pushAudioPcm(body, len, channels)
                }
            }
        } catch (_: Exception) {}
    }

    private fun runVideoTcpLoop(port: Int, chatId: String) {
        try {
            val s = Socket()
            videoSocket = s
            s.tcpNoDelay = true
            s.receiveBufferSize = 4 * 1024 * 1024
            s.connect(InetSocketAddress("127.0.0.1", port), 3000)
            s.getOutputStream().apply {
                write("$chatId video\n".toByteArray(Charsets.UTF_8))
                flush()
            }
            val input = BufferedInputStream(s.getInputStream(), 65536)
            val hdr = ByteArray(14)
            var body = ByteArray(0)
            while (running) {
                readExact(input, hdr, 14)
                if (hdr[0].toInt() != 0x59) break
                val kind = hdr[1].toInt() and 0xff
                val a = readU32LE(hdr, 2)
                val b = readU32LE(hdr, 6)
                val len = readU32LE(hdr, 10)
                if (len <= 0 || len > 32 * 1024 * 1024) break
                if (body.size < len) body = ByteArray(len)
                readExact(input, body, len)
                if ((kind == 3 || kind == 4) && !audioOnly) {
                    val hintW = a
                    val keyframe = (b and Int.MIN_VALUE) != 0
                    val hintH = b and 0x7fffffff
                    val mime = if (kind == 4) "video/hevc" else "video/avc"
                    decodeVideoFrame(mime, body, len, hintW, hintH, keyframe)
                }
            }
        } catch (_: Exception) {
        } finally {
            releaseDecoder()
        }
    }

    private fun readExact(input: BufferedInputStream, dst: ByteArray, count: Int) {
        var offset = 0
        while (offset < count) {
            val n = input.read(dst, offset, count - offset)
            if (n <= 0) throw EOFException()
            offset += n
        }
    }

    private fun readU32LE(buf: ByteArray, off: Int): Int {
        return (buf[off].toInt() and 0xff) or
            ((buf[off + 1].toInt() and 0xff) shl 8) or
            ((buf[off + 2].toInt() and 0xff) shl 16) or
            ((buf[off + 3].toInt() and 0xff) shl 24)
    }

    private fun ensureDecoder(mime: String, width: Int, height: Int): MediaCodec? {
        val w = if (width >= 16) width else 1280
        val h = if (height >= 16) height else 720
        val cur = decoder
        if (cur != null && decoderMime == mime && decoderW == w && decoderH == h) return cur
        releaseDecoder()
        return try {
            val codec = MediaCodec.createDecoderByType(mime)
            val format = MediaFormat.createVideoFormat(mime, w, h)
            format.setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
            }
            codec.configure(format, null, null, 0)
            codec.start()
            decoder = codec
            decoderMime = mime
            decoderW = w
            decoderH = h
            codec
        } catch (_: Throwable) {
            null
        }
    }

    private fun releaseDecoder() {
        val codec = decoder
        decoder = null
        decoderMime = ""
        decoderW = 0
        decoderH = 0
        if (codec != null) {
            try { codec.stop() } catch (_: Throwable) {}
            try { codec.release() } catch (_: Throwable) {}
        }
    }

    private var ptsUs = 0L

    private fun decodeVideoFrame(
        mime: String,
        data: ByteArray,
        len: Int,
        hintW: Int,
        hintH: Int,
        keyframe: Boolean,
    ) {
        val codec = ensureDecoder(mime, hintW, hintH) ?: return
        try {
            val inIdx = codec.dequeueInputBuffer(8000)
            if (inIdx >= 0) {
                val buf = codec.getInputBuffer(inIdx)
                if (buf != null) {
                    buf.clear()
                    val toPut = minOf(len, buf.remaining())
                    buf.put(data, 0, toPut)
                    val flags = if (keyframe) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                    codec.queueInputBuffer(inIdx, 0, toPut, ptsUs, flags)
                    ptsUs += 16667L
                }
            }
            val info = MediaCodec.BufferInfo()
            for (i in 0 until 4) {
                val outIdx = codec.dequeueOutputBuffer(info, 2000)
                if (outIdx >= 0) {
                    try {
                        val image = codec.getOutputImage(outIdx)
                        if (image != null) {
                            val i420 = imageToJavaI420(image)
                            image.close()
                            if (i420 != null) {
                                synchronized(videoLock) {
                                    releaseI420(latestI420)
                                    latestI420 = i420
                                }
                            }
                        }
                    } finally {
                        codec.releaseOutputBuffer(outIdx, false)
                    }
                } else if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    break
                }
            }
        } catch (_: Throwable) {
            releaseDecoder()
        }
    }

    private fun ensureWebRtcReflect(): Boolean {
        if (webrtcReflectReady) return i420Allocate != null && videoFrameCtor != null
        webrtcReflectReady = true
        return try {
            val i420Cls = Class.forName("org.webrtc.JavaI420Buffer")
            val frameCls = Class.forName("org.webrtc.VideoFrame")
            val bufCls = Class.forName("org.webrtc.VideoFrame\$Buffer")
            i420Allocate = i420Cls.getMethod("allocate", Int::class.javaPrimitiveType, Int::class.javaPrimitiveType)
            i420GetDataY = i420Cls.getMethod("getDataY")
            i420GetDataU = i420Cls.getMethod("getDataU")
            i420GetDataV = i420Cls.getMethod("getDataV")
            i420GetStrideY = i420Cls.getMethod("getStrideY")
            i420GetStrideU = i420Cls.getMethod("getStrideU")
            i420GetStrideV = i420Cls.getMethod("getStrideV")
            i420Retain = i420Cls.getMethod("retain")
            i420Release = i420Cls.getMethod("release")
            videoFrameCtor = frameCls.getConstructor(bufCls, Int::class.javaPrimitiveType, Long::class.javaPrimitiveType)
            videoFrameGetTs = frameCls.getMethod("getTimestampNs")
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun releaseI420(buf: Any?) {
        if (buf == null) return
        try {
            i420Release?.invoke(buf)
        } catch (_: Throwable) {}
    }

    private fun imageToJavaI420(image: Image): Any? {
        if (!ensureWebRtcReflect()) return null
        val planes = image.planes
        if (planes.size < 3) return null
        val w = image.width
        val h = image.height
        if (w <= 0 || h <= 0) return null
        val out = i420Allocate?.invoke(null, w, h) ?: return null
        val dataY = i420GetDataY?.invoke(out) as? ByteBuffer ?: return null
        val dataU = i420GetDataU?.invoke(out) as? ByteBuffer ?: return null
        val dataV = i420GetDataV?.invoke(out) as? ByteBuffer ?: return null
        val strideY = (i420GetStrideY?.invoke(out) as? Number)?.toInt() ?: return null
        val strideU = (i420GetStrideU?.invoke(out) as? Number)?.toInt() ?: return null
        val strideV = (i420GetStrideV?.invoke(out) as? Number)?.toInt() ?: return null
        copyPlane(planes[0], w, h, dataY, strideY)
        val cw = (w + 1) / 2
        val ch = (h + 1) / 2
        copyPlane(planes[1], cw, ch, dataU, strideU)
        copyPlane(planes[2], cw, ch, dataV, strideV)
        return out
    }

    private fun copyPlane(
        plane: Image.Plane,
        width: Int,
        height: Int,
        dst: ByteBuffer,
        dstStride: Int,
    ) {
        val src = plane.buffer
        val rowStride = plane.rowStride
        val pixelStride = plane.pixelStride
        if (pixelStride == 1 && rowStride == dstStride && width == dstStride) {
            src.rewind()
            dst.rewind()
            val total = minOf(src.remaining(), dst.remaining(), rowStride * height)
            val dup = src.duplicate()
            dup.limit(total)
            dst.put(dup)
            return
        }
        val row = ByteArray(width)
        for (y in 0 until height) {
            val rowOffset = y * rowStride
            if (pixelStride == 1) {
                src.position(rowOffset)
                src.get(row, 0, width)
            } else {
                for (x in 0 until width) {
                    row[x] = src.get(rowOffset + x * pixelStride)
                }
            }
            dst.position(y * dstStride)
            dst.put(row, 0, width)
        }
    }

    private fun attachVideoProcessor(trackId: String) {
        try {
            val track = findLocalVideoTrack(trackId) ?: return
            val iface = Class.forName(VIDEO_PROC_IFACE)
            val proxy = Proxy.newProxyInstance(iface.classLoader, arrayOf(iface)) { _, method, args ->
                if (method.name == "onFrame") {
                    val orig = args?.getOrNull(0)
                    val buf = synchronized(videoLock) {
                        latestI420?.also {
                            try { i420Retain?.invoke(it) } catch (_: Throwable) {}
                        }
                    }
                    if (buf != null && orig != null && ensureWebRtcReflect()) {
                        val ts = (videoFrameGetTs?.invoke(orig) as? Number)?.toLong() ?: 0L
                        videoFrameCtor?.newInstance(buf, 0, ts) ?: orig
                    } else {
                        orig
                    }
                } else {
                    null
                }
            }
            val add = track.javaClass.getMethod("addProcessor", iface)
            add.invoke(track, proxy)
            registeredVideoTrack = track
            registeredVideoProc = proxy
        } catch (_: Throwable) {}
    }

    private fun detachVideoProcessor() {
        val track = registeredVideoTrack
        val proc = registeredVideoProc
        registeredVideoTrack = null
        registeredVideoProc = null
        if (track != null && proc != null) {
            try {
                val iface = Class.forName(VIDEO_PROC_IFACE)
                track.javaClass.getMethod("removeProcessor", iface).invoke(track, proc)
            } catch (_: Throwable) {}
        }
    }

    private fun findLocalVideoTrack(trackId: String): Any? {
        val plugin = getSharedPlugin() ?: return null
        val handler = findFieldValue(plugin, "methodCallHandler") ?: return null
        val localTracks = findFieldValue(handler, "localTracks") as? Map<*, *> ?: return null
        val direct = localTracks[trackId]
        if (direct != null && direct.javaClass.simpleName == "LocalVideoTrack") return direct
        for (v in localTracks.values) {
            if (v != null && v.javaClass.simpleName == "LocalVideoTrack") return v
        }
        return null
    }

    private fun pushAudioPcm(raw: ByteArray, len: Int, channels: Int) {
        val samples = len / 2
        val frames = if (channels == 2) samples / 2 else samples
        if (frames <= 0) return
        synchronized(audioLock) {
            for (i in 0 until frames) {
                val mono = if (channels == 2) {
                    val off = i * 4
                    val l = (raw[off].toInt() and 0xff) or (raw[off + 1].toInt() shl 8)
                    val r = (raw[off + 2].toInt() and 0xff) or (raw[off + 3].toInt() shl 8)
                    ((l + r) / 2).toShort()
                } else {
                    val off = i * 2
                    ((raw[off].toInt() and 0xff) or (raw[off + 1].toInt() shl 8)).toShort()
                }
                audioRing[writePos] = mono
                writePos = (writePos + 1) % RING_CAPACITY
                if (ringCount < RING_CAPACITY) {
                    ringCount++
                } else {
                    readPos = (readPos + 1) % RING_CAPACITY
                }
            }
            if (ringCount > MAX_BUFFERED_SAMPLES) {
                val drop = ringCount - PREBUFFER_SAMPLES * 2
                readPos = (readPos + drop) % RING_CAPACITY
                ringCount -= drop
            }
            if (!primed && ringCount >= PREBUFFER_SAMPLES) {
                primed = true
            }
        }
    }

    private fun handleAudioProcess(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        if (!running || numFrames <= 0) return
        val capacity = buffer.capacity()
        if (capacity < numFrames * 2) return
        val bands = numBands.coerceAtLeast(1)
        val isFloat = capacity >= numFrames * 4
        val elemBytes = if (isFloat) 4 else 2
        val totalElems = capacity / elemBytes
        val baseCount = minOf(numFrames, totalElems)
        val frameRate = when (numFrames) {
            80 -> 8000
            160 -> 16000
            320 -> 32000
            480 -> 48000
            else -> if (numFrames >= 80) numFrames * 100 else targetSampleRate
        }
        val rtmpMono = readResampledMono(baseCount, frameRate)
        val muteMic = suppressMic

        buffer.order(ByteOrder.nativeOrder())
        if (isFloat) {
            for (i in 0 until baseCount) {
                val byteOffset = i * 4
                val mic = if (muteMic) 0f else buffer.getFloat(byteOffset)
                val mixed = (mic + rtmpMono[i].toFloat()).coerceIn(-32768f, 32767f)
                buffer.putFloat(byteOffset, mixed)
            }
            if (muteMic && bands > 1) {
                val extraEnd = minOf(bands * numFrames, totalElems)
                for (i in baseCount until extraEnd) buffer.putFloat(i * 4, 0f)
            }
        } else {
            for (i in 0 until baseCount) {
                val byteOffset = i * 2
                val mic = if (muteMic) 0 else buffer.getShort(byteOffset).toInt()
                val mixed = (mic + rtmpMono[i].toInt())
                    .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                buffer.putShort(byteOffset, mixed.toShort())
            }
            if (muteMic && bands > 1) {
                val extraEnd = minOf(bands * numFrames, totalElems)
                for (i in baseCount until extraEnd) buffer.putShort(i * 2, 0)
            }
        }
    }

    private fun readResampledMono(outFrames: Int, targetRate: Int): ShortArray {
        val out = ShortArray(outFrames)
        if (outFrames <= 0) return out
        val safeRate = if (targetRate in 8000..96000) targetRate else AUDIO_RATE
        val srcFrames = ((outFrames.toLong() * AUDIO_RATE) / safeRate).toInt().coerceAtLeast(1)
        val src = ShortArray(srcFrames)
        var available = 0
        synchronized(audioLock) {
            if (!primed) return out
            if (ringCount < srcFrames) {
                available = ringCount
                primed = false
            } else {
                available = srcFrames
            }
            for (i in 0 until available) {
                src[i] = audioRing[readPos]
                readPos = (readPos + 1) % RING_CAPACITY
            }
            ringCount -= available
        }
        if (available == 0) {
            var tail = lastSample
            for (i in 0 until minOf(outFrames, 24)) {
                tail *= 0.85f
                out[i] = tail.roundToInt().toShort()
            }
            lastSample = 0f
            return out
        }
        if (safeRate == AUDIO_RATE) {
            val copy = minOf(available, outFrames)
            System.arraycopy(src, 0, out, 0, copy)
            lastSample = out[outFrames - 1].toFloat()
            return out
        }
        if (AUDIO_RATE % safeRate == 0) {
            val factor = AUDIO_RATE / safeRate
            val validOut = minOf(outFrames, available / factor)
            for (i in 0 until validOut) {
                var sum = 0
                val base = i * factor
                for (k in 0 until factor) sum += src[base + k].toInt()
                out[i] = (sum / factor).coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort()
            }
            lastSample = out[outFrames - 1].toFloat()
            return out
        }
        val step = AUDIO_RATE.toDouble() / safeRate.toDouble()
        for (i in 0 until outFrames) {
            val pos = i * step
            val idx = pos.toInt()
            if (idx >= available) break
            val next = (idx + 1).coerceAtMost(available - 1)
            val frac = pos - idx
            out[i] = (src[idx] * (1.0 - frac) + src[next] * frac).roundToInt()
                .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort()
        }
        lastSample = out[outFrames - 1].toFloat()
        return out
    }

    private fun attachAudioProcessor() {
        try {
            val plugin = getSharedPlugin() ?: return
            val ctrl = plugin.javaClass.getMethod("getAudioProcessingController").invoke(plugin) ?: return
            val factory = findFieldValue(ctrl, "externalAudioProcessingFactory")
            factory?.javaClass?.getMethod(
                "setBypassFlagForCapturePost",
                Boolean::class.javaPrimitiveType,
            )?.invoke(factory, false)
            val postAdapter = findFieldValue(ctrl, "capturePostProcessing") ?: return
            val iface = Class.forName(AUDIO_PROC_IFACE)
            val proxy = Proxy.newProxyInstance(iface.classLoader, arrayOf(iface)) { _, method, args ->
                when (method.name) {
                    "initialize", "reset" -> {
                        val rate = (args?.getOrNull(0) as? Number)?.toInt() ?: 0
                        if (rate > 0) targetSampleRate = rate
                    }
                    "process" -> {
                        val bands = (args?.getOrNull(0) as? Number)?.toInt() ?: 0
                        val frames = (args?.getOrNull(1) as? Number)?.toInt() ?: 0
                        val buf = args?.getOrNull(2) as? ByteBuffer
                        if (buf != null) handleAudioProcess(bands, frames, buf)
                    }
                }
                null
            }
            postAdapter.javaClass.getMethod("addProcessor", iface).invoke(postAdapter, proxy)
            registeredAudioProc = proxy
        } catch (_: Throwable) {}
    }

    private fun detachAudioProcessor() {
        val proc = registeredAudioProc ?: return
        registeredAudioProc = null
        try {
            val plugin = getSharedPlugin() ?: return
            val ctrl = plugin.javaClass.getMethod("getAudioProcessingController").invoke(plugin) ?: return
            val postAdapter = findFieldValue(ctrl, "capturePostProcessing") ?: return
            val iface = Class.forName(AUDIO_PROC_IFACE)
            postAdapter.javaClass.getMethod("removeProcessor", iface).invoke(postAdapter, proc)
        } catch (_: Throwable) {}
    }

    private fun getSharedPlugin(): Any? {
        return try {
            Class.forName(PLUGIN_CLASS).getField("sharedSingleton").get(null)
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
}
