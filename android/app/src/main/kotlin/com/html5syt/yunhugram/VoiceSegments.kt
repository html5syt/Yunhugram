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
            if (call.method != "join") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val output = call.argument<String>("output")?.let(::File)
            try {
                joinVoice(
                    requireNotNull(call.argument<String>("previous")),
                    requireNotNull(call.argument<String>("segment")),
                    requireNotNull(output).path,
                )
                result.success(null)
            } catch (_: Exception) {
                output?.delete()
                result.error("voice", "无法合并语音", null)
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

/** 顺序复制 AAC 帧，不解码；去掉分段文件各自的起始时间。 */
private fun joinVoice(previous: String, segment: String, output: String) {
    val first = MediaExtractor()
    val next = MediaExtractor()
    try {
        first.setDataSource(previous)
        next.setDataSource(segment)
        val format = first.selectAac()
        val nextFormat = next.selectAac()
        val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        require(rate == nextFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE))
        require(format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) == nextFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT))
        require(format.getByteBuffer("csd-0") == nextFormat.getByteBuffer("csd-0"))
        val audio = ByteBuffer.allocateDirect(64 * 1024)
        val info = MediaCodec.BufferInfo()
        val mux = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            val track = mux.addTrack(format)
            mux.start()
            var end = 0L
            for (input in arrayOf(first, next)) {
                val start = input.sampleTime
                val base = end
                require(start >= 0)
                while (input.sampleTime >= 0) {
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
            }
            mux.stop()
        } finally {
            mux.release()
        }
    } finally {
        next.release()
        first.release()
    }
}
