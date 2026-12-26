package com.sheero.ruko

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import androidx.exifinterface.media.ExifInterface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/** Copies photos and videos of other apps into the folder of the camera. */
class CameraCopier(private val context: Context, messenger: BinaryMessenger) {
    private val resolver = context.contentResolver
    private val main = Handler(Looper.getMainLooper())
    private val background = Executors.newSingleThreadExecutor()

    init {
        MethodChannel(messenger, "camera_copier").setMethodCallHandler { call, result ->
            if (call.method != "copy" || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                return@setMethodCallHandler result.notImplemented()
            }
            val id = call.argument<String>("id")!!.toLong()
            val isVideo = call.argument<Boolean>("isVideo")!!
            val withLocation = call.argument<Boolean>("withLocation")!!
            background.execute {
                try {
                    val copy = copy(id, isVideo, withLocation)
                    main.post { result.success(ContentUris.parseId(copy).toString()) }
                } catch (e: Exception) {
                    main.post { result.error("camera_copier", e.toString(), null) }
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun copy(id: Long, isVideo: Boolean, withLocation: Boolean): Uri {
        val collection =
            if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val source = ContentUris.withAppendedId(collection, id)
        val values = ContentValues()
        var takenMs = 0L
        resolver.query(
            source,
            arrayOf(
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.MIME_TYPE,
                MediaStore.MediaColumns.DATE_TAKEN,
                MediaStore.MediaColumns.DATE_ADDED,
            ),
            null, null, null,
        ).use { cursor ->
            check(cursor != null && cursor.moveToFirst()) { "$source not found" }
            takenMs = cursor.getLong(2).takeIf { it > 0 } ?: (cursor.getLong(3) * 1000)
            values.put(MediaStore.MediaColumns.DISPLAY_NAME, cursor.getString(0))
            values.put(MediaStore.MediaColumns.MIME_TYPE, cursor.getString(1))
            values.put(MediaStore.MediaColumns.DATE_TAKEN, takenMs)
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, "DCIM/Camera/")
            values.put(MediaStore.MediaColumns.IS_PENDING, 1)
        }

        val file = File.createTempFile("copy", null, context.cacheDir)
        try {
            // Android leaves out the location unless asked for the original.
            val allowed = context.checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
            val original =
                if (withLocation && allowed) MediaStore.setRequireOriginal(source) else source
            resolver.openInputStream(original).use { input ->
                checkNotNull(input) { "Could not read $source" }
                file.outputStream().use { input.copyTo(it) }
            }
            check(file.length() > 0) { "$source is empty" }
            if (!isVideo) addDate(file, takenMs)

            val uri = checkNotNull(resolver.insert(collection, values)) { "Could not create the copy" }
            try {
                resolver.openOutputStream(uri).use { output ->
                    checkNotNull(output) { "Could not write the copy" }
                    file.inputStream().use { it.copyTo(output) }
                }
                val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                check(resolver.update(uri, done, null, null) == 1) { "Could not publish the copy" }
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return uri
        } finally {
            file.delete()
        }
    }

    /**
     * Messengers strip the date from photos. Without it, the copy would count
     * as taken today, on the phone as well as in a backup.
     */
    private fun addDate(file: File, takenMs: Long) {
        val original = file.readBytes()
        try {
            val exif = ExifInterface(file)
            if (exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) != null) return
            val date = Date(takenMs)
            exif.setAttribute(
                ExifInterface.TAG_DATETIME_ORIGINAL,
                SimpleDateFormat("yyyy:MM:dd HH:mm:ss", Locale.US).format(date),
            )
            exif.setAttribute(
                ExifInterface.TAG_OFFSET_TIME_ORIGINAL,
                SimpleDateFormat("XXX", Locale.US).format(date).replace("Z", "+00:00"),
            )
            exif.saveAttributes()
        } catch (_: Exception) {
            // Not every format can hold it. The photo matters more.
            file.writeBytes(original)
        }
    }
}
