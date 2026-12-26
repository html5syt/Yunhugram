package com.html5syt.yunhugram

import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Build
import android.os.Process
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.EOFException
import java.lang.reflect.Constructor
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.roundToInt

/**
 * Android 端内置 RTMP 硬件解码与 WebRTC 原生自定义轨道直通桥接器：
 * - 不再劫持摄像头轨道，直接通过 PeerConnectionFactory 创建自定义 VideoSource / AudioSource 与 MediaStream；
 * - Type 3/4（Annex-B H.264 / HEVC）经 MediaCodec 硬件解码为 I420 后直接推入 VideoSource.capturerObserver；
 * - Type 2（48kHz PCM）经抗混叠重采样注入 WebRTC 上行音频处理管线，本地静音无回声。
 */
internal object RtmpMediaBridge {
    private const val CHANNEL = "yunhugram/live_native"
    private const val PLUGIN_CLASS = "com.cloudwebrtc.webrtc.FlutterWebRTCPlugin"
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

    private var i420Allocate: Method? = null
    private var i420GetDataY: Method? = null
    private var i420GetDataU: Method? = null
    private var i420GetDataV: Method? = null
    private var i420GetStrideY: Method? = null
    private var i420GetStrideU: Method? = null
    private var i420GetStrideV: Method? = null
    private var videoFrameCtor: Constructor<*>? = null
    private var videoFrameRelease: Method? = null
    private var webrtcReflectReady = false

    @Volatile private var running = false
    @Volatile private var suppressMic = false
    @Volatile private var wantVideo = true
    @Volatile private var targetSampleRate = AUDIO_RATE

    private var audioSocket: Socket? = null
    private var videoSocket: Socket? = null
    private var audioNetThread: Thread? = null
    private var videoNetThread: Thread? = null
    private var decoder: MediaCodec? = null
    private var decoderMime = ""
    private var decoderW = 0
    private var decoderH = 0

    private var activeStreamId = ""
    private var activeVideoTrackId = ""
    private var activeAudioTrackId = ""
    private var activeVideoSource: Any? = null
    private var activeAudioSource: Any? = null
    private var capturerObserver: Any? = null
    private var onFrameCapturedMethod: Method? = null
    private var registeredAudioProc: Any? = null

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRtmpBridge" -> {
                        val port = call.argument<Int>("port") ?: 0
                        val chatId = call.argument<String>("chatId") ?: ""
                        val audioOnlyArg = call.argument<Boolean>("audioOnly") ?: false
                        val wv = call.argument<Boolean>("wantVideo") ?: !audioOnlyArg
                        val wa = call.argument<Boolean>("wantAudio") ?: true
                        val muteMic = call.argument<Boolean>("suppressMic") ?: false
                        result.success(start(port, chatId, wv, wa, muteMic))
                    }
                    "setRtmpSuppressMic" -> {
                        suppressMic = call.argument<Boolean>("suppress") ?: false
                        result.success(null)
                    }
                    "stopRtmpBridge" -> {
                        stop()
                        result.success(null)
                    }
                    "startNativeVideoTrackRecord" -> {
                        val trackKey = call.argument<String>("trackKey") ?: ""
                        val mediaTrackId = call.argument<String>("mediaTrackId") ?: ""
                        val filePath = call.argument<String>("filePath") ?: ""
                        val startMs = (call.argument<Number>("startMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                        val targetFps = call.argument<Int>("targetFps") ?: 60
                        result.success(
                            CallVideoRecorder.startTrack(trackKey, mediaTrackId, filePath, startMs, targetFps)
                        )
                    }
                    "stopNativeVideoTrackRecord" -> {
                        val trackKey = call.argument<String>("trackKey") ?: ""
                        result.success(CallVideoRecorder.stopTrack(trackKey))
                    }
                    "stopAllNativeVideoTrackRecords" -> {
                        CallVideoRecorder.stopAll()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    fun start(
        port: Int,
        chatId: String,
        enableVideo: Boolean,
        enableAudio: Boolean,
        initialSuppressMic: Boolean,
    ): Map<String, String> {
        if (port <= 0 || chatId.isEmpty() || (!enableVideo && !enableAudio)) {
            return emptyMap()
        }
        stop()
        wantVideo = enableVideo
        suppressMic = initialSuppressMic
        running = true

        synchronized(audioLock) {
            readPos = 0
            writePos = 0
            ringCount = 0
            primed = false
            lastSample = 0f
        }

        val info = createDirectWebRtcStream(port, enableVideo, enableAudio)
        if (info.isEmpty()) {
            running = false
            return emptyMap()
        }

        if (enableAudio) {
            attachAudioProcessor()
            audioNetThread = thread(start = true, name = "YunhugramRtmpAudio") {
                try {
                    Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
                } catch (_: Exception) {}
                runAudioTcpLoop(port, chatId)
            }
        }
        if (enableVideo && capturerObserver != null) {
            videoNetThread = thread(start = true, name = "YunhugramRtmpVideo") {
                try {
                    Process.setThreadPriority(Process.THREAD_PRIORITY_DISPLAY)
                } catch (_: Exception) {}
                runVideoTcpLoop(port, chatId)
            }
        }
        return info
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
        detachAudioProcessor()
        releaseDirectWebRtcStream()

        synchronized(audioLock) {
            readPos = 0
            writePos = 0
            ringCount = 0
            primed = false
            lastSample = 0f
        }
    }

    private fun createDirectWebRtcStream(
        port: Int,
        enableVideo: Boolean,
        enableAudio: Boolean,
    ): Map<String, String> {
        return try {
            val plugin = getSharedPlugin() ?: return emptyMap()
            val handler = findFieldValue(plugin, "methodCallHandler") ?: return emptyMap()
            val factory = plugin.javaClass.getMethod("getPeerConnectionFactory").invoke(plugin)
                ?: return emptyMap()
            val suffix = "${System.currentTimeMillis()}_$port"
            val streamId = "rtmp_stream_$suffix"
            val stream = factory.javaClass
                .getMethod("createLocalMediaStream", String::class.java)
                .invoke(factory, streamId) ?: return emptyMap()

            var vTrackId = ""
            var aTrackId = ""

            if (enableVideo) {
                val videoSource = factory.javaClass
                    .getMethod("createVideoSource", Boolean::class.javaPrimitiveType)
                    .invoke(factory, false)
                if (videoSource != null) {
                    val observer = videoSource.javaClass.getMethod("getCapturerObserver").invoke(videoSource)
                    if (observer != null) {
                        val startedMethod = observer.javaClass.getMethod(
                            "onCapturerStarted",
                            Boolean::class.javaPrimitiveType,
                        )
                        startedMethod.invoke(observer, true)
                        val frameCls = Class.forName("org.webrtc.VideoFrame")
                        onFrameCapturedMethod = observer.javaClass.getMethod("onFrameCaptured", frameCls)
                        capturerObserver = observer
                        activeVideoSource = videoSource

                        vTrackId = "rtmp_video_$suffix"
                        val videoSourceCls = Class.forName("org.webrtc.VideoSource")
                        val videoTrack = factory.javaClass
                            .getMethod("createVideoTrack", String::class.java, videoSourceCls)
                            .invoke(factory, vTrackId, videoSource)
                        if (videoTrack != null) {
                            videoTrack.javaClass
                                .getMethod("setEnabled", Boolean::class.javaPrimitiveType)
                                .invoke(videoTrack, true)
                            val videoTrackCls = Class.forName("org.webrtc.VideoTrack")
                            stream.javaClass.getMethod("addTrack", videoTrackCls).invoke(stream, videoTrack)

                            val localVideoTrackCls = Class.forName("com.cloudwebrtc.webrtc.video.LocalVideoTrack")
                            val localVideoTrack = localVideoTrackCls
                                .getConstructor(videoTrackCls)
                                .newInstance(videoTrack)
                            val localTrackCls = Class.forName("com.cloudwebrtc.webrtc.LocalTrack")
                            handler.javaClass
                                .getMethod("putLocalTrack", String::class.java, localTrackCls)
                                .invoke(handler, vTrackId, localVideoTrack)
                        } else {
                            vTrackId = ""
                        }
                    }
                }
            }

            if (enableAudio) {
                val mcCls = Class.forName("org.webrtc.MediaConstraints")
                val mc = mcCls.getDeclaredConstructor().newInstance()
                val audioSource = factory.javaClass
                    .getMethod("createAudioSource", mcCls)
                    .invoke(factory, mc)
                if (audioSource != null) {
                    activeAudioSource = audioSource
                    aTrackId = "rtmp_audio_$suffix"
                    val audioSourceCls = Class.forName("org.webrtc.AudioSource")
                    val audioTrack = factory.javaClass
                        .getMethod("createAudioTrack", String::class.java, audioSourceCls)
                        .invoke(factory, aTrackId, audioSource)
                    if (audioTrack != null) {
                        audioTrack.javaClass
                            .getMethod("setEnabled", Boolean::class.javaPrimitiveType)
                            .invoke(audioTrack, true)
                        val audioTrackCls = Class.forName("org.webrtc.AudioTrack")
                        stream.javaClass.getMethod("addTrack", audioTrackCls).invoke(stream, audioTrack)

                        val localAudioTrackCls = Class.forName("com.cloudwebrtc.webrtc.audio.LocalAudioTrack")
                        val localAudioTrack = localAudioTrackCls
                            .getConstructor(audioTrackCls)
                            .newInstance(audioTrack)
                        val localTrackCls = Class.forName("com.cloudwebrtc.webrtc.LocalTrack")
                        handler.javaClass
                            .getMethod("putLocalTrack", String::class.java, localTrackCls)
                            .invoke(handler, aTrackId, localAudioTrack)
                    } else {
                        aTrackId = ""
                    }
                }
            }

            if (vTrackId.isEmpty() && aTrackId.isEmpty()) {
                return emptyMap()
            }

            val mediaStreamCls = Class.forName("org.webrtc.MediaStream")
            handler.javaClass
                .getMethod("putLocalStream", String::class.java, mediaStreamCls)
                .invoke(handler, streamId, stream)

            activeStreamId = streamId
            activeVideoTrackId = vTrackId
            activeAudioTrackId = aTrackId
            mapOf(
                "streamId" to streamId,
                "videoTrackId" to vTrackId,
                "audioTrackId" to aTrackId,
            )
        } catch (_: Throwable) {
            releaseDirectWebRtcStream()
            emptyMap()
        }
    }

    private fun releaseDirectWebRtcStream() {
        val observer = capturerObserver
        capturerObserver = null
        onFrameCapturedMethod = null
        if (observer != null) {
            try {
                observer.javaClass.getMethod("onCapturerStopped").invoke(observer)
            } catch (_: Throwable) {}
        }

        val streamId = activeStreamId
        val vId = activeVideoTrackId
        val aId = activeAudioTrackId
        activeStreamId = ""
        activeVideoTrackId = ""
        activeAudioTrackId = ""

        try {
            val plugin = getSharedPlugin()
            val handler = if (plugin != null) findFieldValue(plugin, "methodCallHandler") else null
            if (handler != null) {
                val streams = findFieldValue(handler, "localStreams") as? MutableMap<*, *>
                if (streamId.isNotEmpty()) streams?.remove(streamId)
                val tracks = findFieldValue(handler, "localTracks") as? MutableMap<*, *>
                if (tracks != null) {
                    synchronized(tracks) {
                        if (vId.isNotEmpty()) tracks.remove(vId)
                        if (aId.isNotEmpty()) tracks.remove(aId)
                    }
                }
            }
        } catch (_: Throwable) {}

        val vs = activeVideoSource
        activeVideoSource = null
        if (vs != null) {
            try { vs.javaClass.getMethod("dispose").invoke(vs) } catch (_: Throwable) {}
        }
        val aSrc = activeAudioSource
        activeAudioSource = null
        if (aSrc != null) {
            try { aSrc.javaClass.getMethod("dispose").invoke(aSrc) } catch (_: Throwable) {}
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
                if ((kind == 3 || kind == 4) && wantVideo) {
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
        val c = decoder
        decoder = null
        decoderMime = ""
        decoderW = 0
        decoderH = 0
        if (c != null) {
            try { c.stop() } catch (_: Throwable) {}
            try { c.release() } catch (_: Throwable) {}
        }
    }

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
            val inIdx = codec.dequeueInputBuffer(10_000)
            if (inIdx >= 0) {
                val buf = codec.getInputBuffer(inIdx)
                if (buf != null) {
                    buf.clear()
                    val copyLen = minOf(len, buf.remaining())
                    buf.put(data, 0, copyLen)
                    val flags = if (keyframe) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                    codec.queueInputBuffer(inIdx, 0, copyLen, System.nanoTime() / 1000L, flags)
                }
            }
            val info = MediaCodec.BufferInfo()
            while (running) {
                val outIdx = codec.dequeueOutputBuffer(info, 0)
                if (outIdx >= 0) {
                    try {
                        val image = codec.getOutputImage(outIdx)
                        if (image != null) {
                            try {
                                val i420 = imageToJavaI420(image)
                                if (i420 != null) {
                                    pushVideoFrame(i420)
                                }
                            } finally {
                                image.close()
                            }
                        }
                    } finally {
                        codec.releaseOutputBuffer(outIdx, false)
                    }
                } else {
                    break
                }
            }
        } catch (_: Throwable) {
            releaseDecoder()
        }
    }

    private fun pushVideoFrame(i420: Any) {
        val observer = capturerObserver ?: return
        val method = onFrameCapturedMethod ?: return
        val ctor = videoFrameCtor ?: return
        try {
            val frame = ctor.newInstance(i420, 0, System.nanoTime())
            try {
                method.invoke(observer, frame)
            } finally {
                videoFrameRelease?.invoke(frame)
            }
        } catch (_: Throwable) {}
    }

    private fun ensureWebRtcReflect(): Boolean {
        if (webrtcReflectReady) return i420Allocate != null && videoFrameCtor != null
        webrtcReflectReady = true
        return try {
            val i420Cls = Class.forName("org.webrtc.JavaI420Buffer")
            val frameCls = Class.forName("org.webrtc.VideoFrame")
            val bufCls = Class.forName("org.webrtc.VideoFrame\$Buffer")
            i420Allocate = i420Cls.getMethod(
                "allocate",
                Int::class.javaPrimitiveType,
                Int::class.javaPrimitiveType,
            )
            i420GetDataY = i420Cls.getMethod("getDataY")
            i420GetDataU = i420Cls.getMethod("getDataU")
            i420GetDataV = i420Cls.getMethod("getDataV")
            i420GetStrideY = i420Cls.getMethod("getStrideY")
            i420GetStrideU = i420Cls.getMethod("getStrideU")
            i420GetStrideV = i420Cls.getMethod("getStrideV")
            videoFrameCtor = frameCls.getConstructor(
                bufCls,
                Int::class.javaPrimitiveType,
                Long::class.javaPrimitiveType,
            )
            videoFrameRelease = frameCls.getMethod("release")
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun imageToJavaI420(image: Image): Any? {
        if (!ensureWebRtcReflect()) return null
        val planes = image.planes
        if (planes.size < 3) return null
        val w = image.width and 1.inv()
        val h = image.height and 1.inv()
        if (w < 2 || h < 2) return null
        val out = i420Allocate?.invoke(null, w, h) ?: return null
        val dataY = i420GetDataY?.invoke(out) as? ByteBuffer ?: return null
        val dataU = i420GetDataU?.invoke(out) as? ByteBuffer ?: return null
        val dataV = i420GetDataV?.invoke(out) as? ByteBuffer ?: return null
        val strideY = (i420GetStrideY?.invoke(out) as? Number)?.toInt() ?: return null
        val strideU = (i420GetStrideU?.invoke(out) as? Number)?.toInt() ?: return null
        val strideV = (i420GetStrideV?.invoke(out) as? Number)?.toInt() ?: return null
        copyPlane(planes[0], w, h, dataY, strideY)
        val cw = w / 2
        val ch = h / 2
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

    private fun pushAudioPcm(bytes: ByteArray, len: Int, channels: Int) {
        val frames = len / (2 * channels)
        if (frames <= 0) return
        val bb = ByteBuffer.wrap(bytes, 0, len).order(ByteOrder.LITTLE_ENDIAN)
        synchronized(audioLock) {
            for (i in 0 until frames) {
                val sample = if (channels == 1) {
                    bb.short
                } else {
                    val l = bb.short.toInt()
                    val r = bb.short.toInt()
                    ((l + r) shr 1).toShort()
                }
                if (ringCount == RING_CAPACITY) {
                    readPos = (readPos + 1) % RING_CAPACITY
                    ringCount--
                }
                audioRing[writePos] = sample
                writePos = (writePos + 1) % RING_CAPACITY
                ringCount++
            }
            if (ringCount > MAX_BUFFERED_SAMPLES) {
                val drop = ringCount - PREBUFFER_SAMPLES
                readPos = (readPos + drop) % RING_CAPACITY
                ringCount -= drop
            }
            if (!primed && ringCount >= PREBUFFER_SAMPLES) {
                primed = true
            }
        }
    }

    private fun handleAudioProcess(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        if (!running || numBands <= 0 || numFrames <= 0) return
        val totalSamples = numBands * numFrames
        val byteLen = totalSamples * 2
        if (buffer.capacity() < byteLen) return
        val rtmpPcm = popResampledAudio(numFrames, targetSampleRate)
        val view = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        val muteMic = suppressMic
        for (i in 0 until numFrames) {
            val offset = i * 2
            val mic = if (muteMic) 0 else view.getShort(offset).toInt()
            val mixed = (mic + rtmpPcm[i].toInt())
                .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                .toShort()
            view.putShort(offset, mixed)
        }
        if (muteMic && numBands > 1) {
            for (b in 1 until numBands) {
                val base = b * numFrames * 2
                for (i in 0 until numFrames) {
                    view.putShort(base + i * 2, 0)
                }
            }
        }
    }

    private fun popResampledAudio(outFrames: Int, outRate: Int): ShortArray {
        val out = ShortArray(outFrames)
        val safeRate = if (outRate >= 8000) outRate else AUDIO_RATE
        val srcFrames = maxOf(1, ((outFrames.toLong() * AUDIO_RATE) / safeRate).toInt())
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
                out[i] = (sum / factor)
                    .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                    .toShort()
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
