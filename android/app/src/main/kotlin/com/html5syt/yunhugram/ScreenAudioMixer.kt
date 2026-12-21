package com.html5syt.yunhugram

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Process
import java.lang.reflect.Proxy
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.roundToInt

/**
 * 负责 Android 10+ 屏幕共享时的系统内录音频采集，并将系统伴音实时混入 WebRTC 上行音频处理通道。
 * 当用户静音麦克风时，完全清零麦克风输入而仅输出系统伴音，确保麦克风严格遵守静音开关状态。
 */
internal object ScreenAudioMixer {
    private const val CAPTURE_RATE = 48000
    private const val RING_CAPACITY = 32768
    private const val PLUGIN_CLASS = "com.cloudwebrtc.webrtc.FlutterWebRTCPlugin"
    private const val PROCESSOR_IFACE =
        "com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter\$ExternalAudioFrameProcessing"

    private val lock = Any()
    private val ring = ShortArray(RING_CAPACITY)
    private var readPos = 0
    private var writePos = 0
    private var ringCount = 0

    @Volatile private var running = false
    @Volatile private var suppressMic = false
    @Volatile private var targetSampleRate = CAPTURE_RATE

    private var audioRecord: AudioRecord? = null
    private var captureThread: Thread? = null
    private var registeredProcessor: Any? = null

    /**
     * WebRTC ExternalAudioProcessor::Process 传入的是单声道 10ms 帧数据（audio->channels()[0]），
     * 长度为 numFrames 个 32 位浮点数（例如 48kHz 时 numFrames = 480、capacity = 1920 字节）。
     */
    private fun handleProcessFrame(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        if (!running || numFrames <= 0) return
        val capacity = buffer.capacity()
        if (capacity < numFrames * 2) return
        val isFloat = capacity >= numFrames * 4
        val sampleCount = if (isFloat) {
            minOf(numFrames, capacity / 4)
        } else {
            minOf(numFrames, capacity / 2)
        }
        val frameRate = if (numFrames >= 80) numFrames * 100 else targetSampleRate
        val mono = readResampledMono(sampleCount, frameRate)
        val muteMic = suppressMic

        buffer.order(ByteOrder.nativeOrder())
        if (isFloat) {
            for (i in 0 until sampleCount) {
                val byteOffset = i * 4
                val mic = if (muteMic) 0f else buffer.getFloat(byteOffset)
                val sys = mono[i].toFloat()
                val mixed = (mic + sys).coerceIn(-32768f, 32767f)
                buffer.putFloat(byteOffset, mixed)
            }
        } else {
            for (i in 0 until sampleCount) {
                val byteOffset = i * 2
                val mic = if (muteMic) 0 else buffer.getShort(byteOffset).toInt()
                val sys = mono[i].toInt()
                val mixed = (mic + sys).coerceIn(
                    Short.MIN_VALUE.toInt(),
                    Short.MAX_VALUE.toInt(),
                )
                buffer.putShort(byteOffset, mixed.toShort())
            }
        }
    }

    fun setSuppressMic(suppress: Boolean) {
        suppressMic = suppress
    }

    @SuppressLint("MissingPermission")
    fun start(context: Context, initialSuppressMic: Boolean = false): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        stop()
        suppressMic = initialSuppressMic

        val projection = findActiveMediaProjection() ?: return false
        val postAdapter = findCapturePostProcessing() ?: return false
        val processor = createFrameProcessorProxy() ?: return false

        val minBuf = AudioRecord.getMinBufferSize(
            CAPTURE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuf <= 0) return false

        val config = try {
            AudioPlaybackCaptureConfiguration.Builder(projection)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .build()
        } catch (_: Throwable) {
            return false
        }

        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(CAPTURE_RATE)
            .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
            .build()

        val recorder = try {
            AudioRecord.Builder()
                .setAudioFormat(format)
                .setBufferSizeInBytes(maxOf(minBuf * 2, CAPTURE_RATE / 10 * 2))
                .setAudioPlaybackCaptureConfig(config)
                .build()
        } catch (_: Throwable) {
            return false
        }

        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            try { recorder.release() } catch (_: Exception) {}
            return false
        }

        synchronized(lock) {
            readPos = 0
            writePos = 0
            ringCount = 0
        }

        audioRecord = recorder
        running = true
        setCapturePostBypass(false)
        if (!invokeAdapterMethod(postAdapter, "addProcessor", processor)) {
            stop()
            return false
        }
        registeredProcessor = processor

        try {
            recorder.startRecording()
        } catch (_: Exception) {
            stop()
            return false
        }

        captureThread = thread(start = true, name = "YunhugramScreenAudio") {
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            } catch (_: Exception) {}
            val chunk = ShortArray(960)
            while (running) {
                val read = try {
                    recorder.read(chunk, 0, chunk.size)
                } catch (_: Exception) {
                    break
                }
                if (read > 0) {
                    pushSamples(chunk, read)
                } else if (read < 0) {
                    break
                }
            }
        }
        return true
    }

    fun stop() {
        running = false
        val processor = registeredProcessor
        registeredProcessor = null
        if (processor != null) {
            val postAdapter = findCapturePostProcessing()
            if (postAdapter != null) {
                invokeAdapterMethod(postAdapter, "removeProcessor", processor)
            }
        }
        val recorder = audioRecord
        audioRecord = null
        if (recorder != null) {
            try { recorder.stop() } catch (_: Exception) {}
            try { recorder.release() } catch (_: Exception) {}
        }
        val t = captureThread
        captureThread = null
        if (t != null && t != Thread.currentThread()) {
            try { t.join(250) } catch (_: InterruptedException) {}
        }
        synchronized(lock) {
            readPos = 0
            writePos = 0
            ringCount = 0
        }
    }

    private fun pushSamples(data: ShortArray, count: Int) {
        synchronized(lock) {
            for (i in 0 until count) {
                ring[writePos] = data[i]
                writePos = (writePos + 1) % RING_CAPACITY
                if (ringCount < RING_CAPACITY) {
                    ringCount++
                } else {
                    readPos = (readPos + 1) % RING_CAPACITY
                }
            }
        }
    }

    private fun readResampledMono(outFrames: Int, targetRate: Int): ShortArray {
        val out = ShortArray(outFrames)
        if (outFrames <= 0) return out
        val safeRate = if (targetRate in 8000..96000) targetRate else CAPTURE_RATE
        val srcFrames = ((outFrames.toLong() * CAPTURE_RATE) / safeRate).toInt().coerceAtLeast(1)
        val src = ShortArray(srcFrames)
        var available = 0
        synchronized(lock) {
            available = minOf(srcFrames, ringCount)
            for (i in 0 until available) {
                src[i] = ring[readPos]
                readPos = (readPos + 1) % RING_CAPACITY
            }
            ringCount -= available
        }
        if (available == 0) return out
        if (safeRate == CAPTURE_RATE && available == outFrames) {
            return src
        }
        val ratio = (available - 1).coerceAtLeast(0).toDouble() /
            (outFrames - 1).coerceAtLeast(1).toDouble()
        for (i in 0 until outFrames) {
            val pos = i * ratio
            val idx = pos.toInt().coerceIn(0, available - 1)
            val next = (idx + 1).coerceAtMost(available - 1)
            val frac = pos - idx
            val sample = src[idx] * (1.0 - frac) + src[next] * frac
            out[i] = sample.roundToInt()
                .coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                .toShort()
        }
        return out
    }

    private fun getSharedPlugin(): Any? {
        return try {
            val cls = Class.forName(PLUGIN_CLASS)
            val field = cls.getField("sharedSingleton")
            field.get(null)
        } catch (_: Exception) {
            null
        }
    }

    private fun findAudioProcessingController(): Any? {
        return try {
            val plugin = getSharedPlugin() ?: return null
            val getCtrl = plugin.javaClass.getMethod("getAudioProcessingController")
            getCtrl.invoke(plugin)
        } catch (_: Exception) {
            null
        }
    }

    private fun findCapturePostProcessing(): Any? {
        return try {
            val ctrl = findAudioProcessingController() ?: return null
            findFieldValue(ctrl, "capturePostProcessing")
        } catch (_: Exception) {
            null
        }
    }

    private fun setCapturePostBypass(bypass: Boolean) {
        try {
            val ctrl = findAudioProcessingController() ?: return
            val factory = findFieldValue(ctrl, "externalAudioProcessingFactory") ?: return
            val method = factory.javaClass.getMethod(
                "setBypassFlagForCapturePost",
                Boolean::class.javaPrimitiveType,
            )
            method.invoke(factory, bypass)
        } catch (_: Throwable) {}
    }

    private fun createFrameProcessorProxy(): Any? {
        return try {
            val iface = Class.forName(PROCESSOR_IFACE)
            Proxy.newProxyInstance(iface.classLoader, arrayOf(iface)) { _, method, args ->
                when (method.name) {
                    "initialize" -> {
                        val rate = (args?.getOrNull(0) as? Number)?.toInt() ?: 0
                        if (rate > 0) targetSampleRate = rate
                    }
                    "reset" -> {
                        val rate = (args?.getOrNull(0) as? Number)?.toInt() ?: 0
                        if (rate > 0) targetSampleRate = rate
                    }
                    "process" -> {
                        val bands = (args?.getOrNull(0) as? Number)?.toInt() ?: 0
                        val frames = (args?.getOrNull(1) as? Number)?.toInt() ?: 0
                        val buf = args?.getOrNull(2) as? ByteBuffer
                        if (buf != null) handleProcessFrame(bands, frames, buf)
                    }
                }
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun invokeAdapterMethod(adapter: Any, methodName: String, processor: Any): Boolean {
        return try {
            val iface = Class.forName(PROCESSOR_IFACE)
            val method = adapter.javaClass.getMethod(methodName, iface)
            method.invoke(adapter, processor)
            true
        } catch (_: Exception) {
            false
        }
    }

    /** 从当前活跃的 WebRTC 屏幕采集器中读取已授权的 MediaProjection。 */
    internal fun findActiveMediaProjection(): MediaProjection? {
        for (attempt in 0 until 20) {
            val projection = tryFindMediaProjectionOnce()
            if (projection != null) return projection
            try {
                Thread.sleep(30)
            } catch (_: InterruptedException) {
                return null
            }
        }
        return null
    }

    private fun tryFindMediaProjectionOnce(): MediaProjection? {
        return try {
            val plugin = getSharedPlugin() ?: return null
            val handler = findFieldValue(plugin, "methodCallHandler") ?: return null
            val gum = findFieldValue(handler, "getUserMediaImpl") ?: return null
            val map = findFieldValue(gum, "mVideoCapturers") as? Map<*, *> ?: return null

            for (info in map.values) {
                if (info == null) continue
                val capturer = findFieldValue(info, "capturer") ?: continue
                if (capturer.javaClass.simpleName == "OrientationAwareScreenCapturer") {
                    val projection = findFieldValue(capturer, "mediaProjection") as? MediaProjection
                    if (projection != null) return projection
                }
            }
            null
        } catch (_: Exception) {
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
