package com.html5syt.yunhugram

import android.app.Activity
import android.content.Intent
import android.content.ContentValues
import android.net.Uri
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
internal fun registerDownloads(engine: FlutterEngine, activity: Activity) {
    val resolver = activity.contentResolver
    val cache = activity.cacheDir
    val messenger = engine.dartExecutor.binaryMessenger
    MethodChannel(messenger, "yunhugram/downloads", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
        .setMethodCallHandler { call, result ->
            if (call.method == "view") {
                val uri = call.argument<String>("uri")?.let(Uri::parse)
                if (uri == null || uri.scheme != "content" || uri.authority != MediaStore.AUTHORITY ||
                    uri.pathSegments.size != 3 || uri.pathSegments[1] != "downloads" ||
                    uri.lastPathSegment?.toLongOrNull() == null) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                activity.runOnUiThread {
                    try {
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, resolver.getType(uri))
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        activity.startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                return@setMethodCallHandler
            }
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
                result.success(uri.toString())
            } catch (_: Exception) {
                result.error("save", "无法保存附件", null)
            }
        }
}
