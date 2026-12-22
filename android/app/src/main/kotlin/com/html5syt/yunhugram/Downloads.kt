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

/** 在后台把已经下载的临时文件写入系统相册或下载目录。 */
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
                        val resolvedMime = resolver.getType(uri)
                        val requestedMime = call.argument<String>("mime")?.takeIf { it.isNotBlank() }
                        val finalMime = when {
                            resolvedMime != null && resolvedMime != "application/octet-stream" -> resolvedMime
                            requestedMime != null -> requestedMime
                            else -> resolvedMime ?: "*/*"
                        }
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, finalMime)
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
                val gallery = call.argument<Boolean>("gallery") == true
                val types = MimeTypeMap.getSingleton()
                val extension = file.extension.lowercase(Locale.ROOT)
                val fileMime = types.getMimeTypeFromExtension(extension)
                val responseMime = call.argument<String>("mime")
                val mime = if (gallery) {
                    responseMime?.takeIf { it.startsWith("image/") }
                        ?: fileMime?.takeIf { it.startsWith("image/") }
                        ?: "image/jpeg"
                } else {
                    fileMime ?: responseMime ?: "application/octet-stream"
                }
                val name = if (gallery && mime != fileMime) {
                    val imageExtension = types.getExtensionFromMimeType(mime) ?: "jpg"
                    "${file.nameWithoutExtension}.$imageExtension"
                } else file.name
                val collection = if (gallery) MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    else MediaStore.Downloads.EXTERNAL_CONTENT_URI
                val destination = if (gallery) Environment.DIRECTORY_PICTURES
                    else Environment.DIRECTORY_DOWNLOADS
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "$destination/Yunhugram")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = checkNotNull(resolver.insert(collection, values))
                try {
                    checkNotNull(resolver.openOutputStream(uri)).use { output ->
                        file.inputStream().use { input -> input.copyTo(output) }
                    }
                    values.clear()
                    values.put(MediaStore.MediaColumns.IS_PENDING, 0)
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
