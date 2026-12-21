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
 * 当用户静音麦克风时，可选择仅屏蔽麦克风人声而保留屏幕伴音，让远端正常听到画面声音。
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

    private fun handleProcessFrame(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        if (!running || numBands <= 0 || numFrames <= 0) return
        val totalSamples = numBands * numFrames
        val capacity = buffer.capacity()
        if (capacity < totalSamples * 2) return
        val isFloat = capacity >= totalSamples * 4
        val mono = readResampledMono(numFrames, targetSampleRate)
        val muteMic = suppressMic

        buffer.order(ByteOrder.nativeOrder())
        if (isFloat) {
            for (band in 0 until numBands) {
                val bandBase = band * numFrames
                for (i in 0 until numFrames) {
                    val byteOffset = (bandBase + i) * 4
                    val mic = if (muteMic) 0f else buffer.getFloat(byteOffset)
                    val sys = if (band == 0) mono[i].toFloat() else 0f
                    val mixed = (mic + sys).coerceIn(-32768f, 32767f)
                    buffer.putFloat(byteOffset, mixed)
                }
            }
        } else {
            for (band in 0 until numBands) {
                val bandBase = band * numFrames
                for (i in 0 until numFrames) {
                    val byteOffset = (bandBase + i) * 2
                    val mic = if (muteMic) 0 else buffer.getShort(byteOffset).toInt()
                    val sys = if (band == 0) mono[i].toInt() else 0
                    val mixed = (mic + sys).coerceIn(
                        Short.MIN_VALUE.toInt(),
                        Short.MAX_VALUE.toInt(),
                    )
                    buffer.putShort(byteOffset, mixed.toShort())
                }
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
        suppressMic = false
        val processor = registeredProcessor
        registeredProcessor = null
        if (processor != null) {
            try {
                val postAdapter = findCapturePostProcessing()
                if (postAdapter != null) {
                    invokeAdapterMethod(postAdapter, "removeProcessor", processor)
                }
            } catch (_: Exception) {}
        }
        val rec = audioRecord
        audioRecord = null
        try { rec?.stop() } catch (_: Exception) {}
        try { rec?.release() } catch (_: Exception) {}
        val th = captureThread
        captureThread = null
        try { th?.join(200) } catch (_: Exception) {}
        synchronized(lock) {
            readPos = 0
            writePos = 0
            ringCount = 0
        }
    }

    private fun pushSamples(data: ShortArray, count: Int) {
        synchronized(lock) {
            for (i in 0 until count) {
                if (ringCount == RING_CAPACITY) {
                    readPos = (readPos + 1) % RING_CAPACITY
                    ringCount--
                }
                ring[writePos] = data[i]
                writePos = (writePos + 1) % RING_CAPACITY
                ringCount++
            }
        }
    }

    private fun readResampledMono(outFrames: Int, outRate: Int): ShortArray {
        val out = ShortArray(outFrames)
        val safeRate = outRate.coerceIn(8000, 96000)
        val srcNeeded = ((outFrames.toDouble() * CAPTURE_RATE) / safeRate.toDouble())
            .roundToInt()
            .coerceAtLeast(1)
        val src = ShortArray(srcNeeded)
        val available: Int
        synchronized(lock) {
            available = minOf(ringCount, srcNeeded)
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

    private fun findCapturePostProcessing(): Any? {
        return try {
            val plugin = getSharedPlugin() ?: return null
            val getCtrl = plugin.javaClass.getMethod("getAudioProcessingController")
            val ctrl = getCtrl.invoke(plugin) ?: return null
            findFieldValue(ctrl, "capturePostProcessing")
        } catch (_: Exception) {
            null
        }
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
    private fun findActiveMediaProjection(): MediaProjection? {
        for (attempt in 0 until 15) {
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
