package com.sheero.ruko

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Size
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Loads photos and videos that photo_manager can't show, without the library
 * it uses. Fails with what is known about the file.
 */
class PhotoPreview(private val context: Context, messenger: BinaryMessenger) {
    private val resolver = context.contentResolver
    private val main = Handler(Looper.getMainLooper())
    private val background = Executors.newFixedThreadPool(2)

    init {
        MethodChannel(messenger, "photo_preview").setMethodCallHandler { call, result ->
            if (call.method != "load") return@setMethodCallHandler result.notImplemented()
            val isVideo = call.argument<Boolean>("isVideo")!!
            val uri = ContentUris.withAppendedId(
                if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                call.argument<String>("id")!!.toLong(),
            )
            background.execute {
                try {
                    val bytes = load(uri, isVideo)
                    main.post { result.success(bytes) }
                } catch (e: Throwable) {
                    // Also when out of memory.
                    val file = describe(uri)
                    main.post { result.error("photo_preview", reasonOf(e), file) }
                }
            }
        }
    }

    private fun load(uri: Uri, isVideo: Boolean): ByteArray {
        val bitmap = try {
            check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) { "Needs Android 10" }
            resolver.loadThumbnail(uri, Size(MAX_SIDE, MAX_SIDE), null)
        } catch (e: Exception) {
            if (isVideo) throw e
            decode(uri)
        }
        return ByteArrayOutputStream().also {
            check(bitmap.compress(Bitmap.CompressFormat.JPEG, 90, it)) { "Could not convert it" }
        }.toByteArray()
    }

    private fun decode(uri: Uri): Bitmap {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            return ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.setTargetSampleSize(sampleSize(info.size.width, info.size.height))
            }
        }
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, options) }
        options.inSampleSize = sampleSize(options.outWidth, options.outHeight)
        options.inJustDecodeBounds = false
        val bitmap = resolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, options) }
        return checkNotNull(bitmap) { "Not a photo" }
    }

    private fun sampleSize(width: Int, height: Int) =
        (maxOf(width, height) / MAX_SIDE).coerceAtLeast(1)

    private fun reasonOf(e: Throwable) =
        "${e.javaClass.simpleName}: ${e.message}".take(200)

    private fun describe(uri: Uri): Map<String, Any?> {
        val file = mutableMapOf<String, Any?>("free" to context.cacheDir.usableSpace)
        try {
            resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null).use {
                if (it != null && it.moveToFirst()) file["name"] = it.getString(0)
            }
            // The real size, as the library can be outdated.
            resolver.openFileDescriptor(uri, "r").use { file["size"] = it?.statSize }
        } catch (_: Exception) {
            // Then it's unknown.
        }
        return file
    }

    private companion object {
        const val MAX_SIDE = 1440
    }
}
