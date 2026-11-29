package com.html5syt.yunhugram

import android.content.ContentResolver
import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.util.Locale

/** 在后台把已经下载的临时文件写入系统下载目录。 */
internal fun registerDownloads(engine: FlutterEngine, resolver: ContentResolver, cache: File) {
    val messenger = engine.dartExecutor.binaryMessenger
    MethodChannel(messenger, "yunhugram/downloads", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
        .setMethodCallHandler { call, result ->
            if (call.method != "save" || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val file = File(checkNotNull(call.argument<String>("path"))).canonicalFile
                val directory = checkNotNull(file.parentFile)
                check(directory.parentFile == cache.canonicalFile && directory.name.startsWith(".yunhugram-download-"))
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, file.name)
                    put(MediaStore.Downloads.MIME_TYPE, MimeTypeMap.getSingleton()
                        .getMimeTypeFromExtension(file.extension.lowercase(Locale.ROOT)) ?: "application/octet-stream")
                    put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Yunhugram")
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
                try {
                    checkNotNull(resolver.openOutputStream(uri)).use { output ->
                        file.inputStream().use { input -> input.copyTo(output) }
                    }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    check(resolver.update(uri, values, null, null) == 1)
                } catch (error: Exception) {
                    resolver.delete(uri, null, null)
                    throw error
                }
                result.success(null)
            } catch (_: Exception) {
                result.error("save", "无法保存附件", null)
            }
        }
}
