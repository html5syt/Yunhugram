package com.html5syt.yunhugram

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.nio.ByteBuffer

internal fun registerVoiceSegments(engine: FlutterEngine) {
    val messenger = engine.dartExecutor.binaryMessenger
    MethodChannel(messenger, "yunhugram/voice", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
        .setMethodCallHandler { call, result ->
            if (call.method != "join" && call.method != "trim") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val output = call.argument<String>("output")?.let(::File)
            try {
                val previous = requireNotNull(call.argument<String>("previous"))
                val path = requireNotNull(output).path
                if (call.method == "join") {
                    copyVoice(listOf(previous, requireNotNull(call.argument<String>("segment"))), path)
                } else {
                    val left = requireNotNull(call.argument<Double>("left"))
                    val right = requireNotNull(call.argument<Double>("right"))
                    require(left >= 0 && right <= 1 && left < right)
                    copyVoice(listOf(previous), path, left, right)
                }
                result.success(null)
            } catch (_: Exception) {
                output?.delete()
                result.error("voice", "无法处理语音文件", null)
            }
        }
}

private fun MediaExtractor.selectAac(): MediaFormat {
    for (i in 0 until trackCount) {
        val format = getTrackFormat(i)
        if (format.getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_AUDIO_AAC) {
            selectTrack(i)
            return format
        }
    }
    error("找不到语音音轨")
}

/** 逐帧复制 AAC，不解码。每段输出从零起算，裁剪精度为一个 AAC 帧。 */
private fun copyVoice(paths: List<String>, output: String, left: Double = 0.0, right: Double = 1.0) {
    val mux = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    try {
        var firstFormat: MediaFormat? = null
        var track = 0
        var end = 0L
        val audio = ByteBuffer.allocateDirect(64 * 1024)
        val info = MediaCodec.BufferInfo()
        for (path in paths) {
            val input = MediaExtractor()
            try {
                input.setDataSource(path)
                val format = input.selectAac()
                val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                val first = firstFormat
                if (first == null) {
                    firstFormat = format
                    track = mux.addTrack(format)
                    mux.start()
                } else {
                    require(rate == first.getInteger(MediaFormat.KEY_SAMPLE_RATE))
                    require(format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) == first.getInteger(MediaFormat.KEY_CHANNEL_COUNT))
                    require(format.getByteBuffer("csd-0") == first.getByteBuffer("csd-0"))
                }
                val origin = input.sampleTime
                require(origin >= 0)
                val duration = if (left > 0 || right < 1) format.getLong(MediaFormat.KEY_DURATION) else 0L
                val from = origin + (left * duration).toLong()
                val until = if (right < 1) origin + (right * duration).toLong() else Long.MAX_VALUE
                if (left > 0) input.seekTo(from, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                while (input.sampleTime in 0 until from) input.advance()
                val start = input.sampleTime
                val base = end
                while (input.sampleTime in 0 until until) {
                    audio.clear()
                    val size = input.readSampleData(audio, 0)
                    if (size <= 0) break
                    val time = base + input.sampleTime - start
                    info.set(0, size, time, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                    mux.writeSampleData(track, audio, info)
                    end = time + (1_024_000_000L + rate - 1) / rate
                    input.advance()
                }
                require(end > base)
            } finally {
                input.release()
            }
        }
        mux.stop()
    } finally {
        mux.release()
    }
}
