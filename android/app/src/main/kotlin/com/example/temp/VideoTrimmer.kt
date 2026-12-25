package com.sheero.ruko

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.Metadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.container.Mp4LocationData
import androidx.media3.container.Mp4TimestampData
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.InAppMp4Muxer
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

/** Trims videos of the media library into a new video next to the original. */
class VideoTrimmer(private val context: Context, messenger: BinaryMessenger) {
    private val resolver = context.contentResolver
    private val main = Handler(Looper.getMainLooper())
    private val background = Executors.newSingleThreadExecutor()

    init {
        MethodChannel(messenger, "video_trimmer").setMethodCallHandler { call, result ->
            when (call.method) {
                "frames" -> inBackground(result) {
                    val frames = frames(call.argument<String>("id")!!, call.argument<Int>("count")!!)
                    main.post { result.success(frames) }
                }

                "trim" -> inBackground(result) {
                    trim(
                        Source(call.argument<String>("id")!!),
                        call.argument<Number>("startMs")!!.toLong(),
                        call.argument<Number>("endMs")!!.toLong(),
                        result,
                    )
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun inBackground(result: MethodChannel.Result, block: () -> Unit) {
        background.execute {
            try {
                block()
            } catch (e: Exception) {
                main.post { result.error("video_trimmer", e.toString(), null) }
            }
        }
    }

    private fun uriOf(id: String): Uri =
        ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id.toLong())

    private fun <T> retrieve(uri: Uri, block: (MediaMetadataRetriever) -> T): T {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, uri)
            return block(retriever)
        } finally {
            retriever.release()
        }
    }

    private fun frames(id: String, count: Int): List<ByteArray> = retrieve(uriOf(id)) { retriever ->
        val durationUs = 1000 * (retriever
            .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0)
        (0 until count).mapNotNull { index ->
            val frame = retriever.getFrameAtTime(
                durationUs * (2 * index + 1) / (2 * count),
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
            ) ?: return@mapNotNull null
            val height = 160
            val width = (frame.width * height / frame.height).coerceAtLeast(1)
            ByteArrayOutputStream().also {
                Bitmap.createScaledBitmap(frame, width, height, true)
                    .compress(Bitmap.CompressFormat.JPEG, 80, it)
            }.toByteArray()
        }
    }

    /** What we need to know about the original to make the copy resemble it. */
    private inner class Source(id: String) {
        val uri: Uri
        val name: String
        val takenMs: Long
        val relativePath: String?
        val path: String?
        val location: Mp4LocationData?

        init {
            val columns = mutableListOf(
                MediaStore.Video.Media.DISPLAY_NAME,
                MediaStore.Video.Media.DATE_TAKEN,
                MediaStore.Video.Media.DATE_ADDED,
                MediaStore.Video.Media.DATA,
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                columns += MediaStore.Video.Media.RELATIVE_PATH
            }
            resolver.query(uriOf(id), columns.toTypedArray(), null, null, null).use { cursor ->
                check(cursor != null && cursor.moveToFirst()) { "Video $id not found" }
                name = cursor.getString(0) ?: "video.mp4"
                takenMs = cursor.getLong(1).takeIf { it > 0 } ?: (cursor.getLong(2) * 1000)
                path = cursor.getString(3)
                relativePath = if (columns.size > 4) cursor.getString(4) else null
            }

            // Without this permission Android strips the location from the file.
            uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                context.checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
            ) MediaStore.setRequireOriginal(uriOf(id)) else uriOf(id)

            // ISO 6709, for example "+52.5200+013.4050/".
            location = retrieve(uri) {
                it.extractMetadata(MediaMetadataRetriever.METADATA_KEY_LOCATION)
            }?.let { Regex("""([+-][\d.]+)([+-][\d.]+)""").find(it) }?.let {
                Mp4LocationData(it.groupValues[1].toFloat(), it.groupValues[2].toFloat())
            }
        }

        val trimmedName get() = "${name.substringBeforeLast('.')}_trimmed"
    }

    @OptIn(UnstableApi::class)
    private fun trim(source: Source, startMs: Long, endMs: Long, result: MethodChannel.Result) {
        val output = File.createTempFile("trim", ".mp4", context.cacheDir)
        val item = MediaItem.Builder()
            .setUri(source.uri)
            .setClippingConfiguration(
                MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs(startMs)
                    .setEndPositionMs(endMs)
                    .build()
            )
            .build()
        val muxer = InAppMp4Muxer.Factory { entries: MutableSet<Metadata.Entry> ->
            // The library reads the date from the file, so it has to be in there.
            entries.removeAll { it is Mp4TimestampData || it is Mp4LocationData }
            val taken = Mp4TimestampData.unixTimeToMp4TimeSeconds(source.takenMs)
            entries.add(Mp4TimestampData(taken, taken))
            source.location?.let(entries::add)
        }
        val listener = object : Transformer.Listener {
            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                inBackground(result) {
                    try {
                        val uri = publish(source, output)
                        main.post { result.success(ContentUris.parseId(uri).toString()) }
                    } finally {
                        output.delete()
                    }
                }
            }

            override fun onError(
                composition: Composition,
                exportResult: ExportResult,
                exportException: ExportException,
            ) {
                output.delete()
                result.error("video_trimmer", exportException.toString(), exportException.errorCodeName)
            }
        }
        // Transformer has to live on a thread with a looper.
        main.post {
            try {
                Transformer.Builder(context)
                    .setMuxerFactory(muxer)
                    // Only re-encodes up to the first keyframe, if possible.
                    .experimentalSetTrimOptimizationEnabled(true)
                    .addListener(listener)
                    .build()
                    .start(EditedMediaItem.Builder(item).build(), output.path)
            } catch (e: Exception) {
                output.delete()
                result.error("video_trimmer", e.toString(), null)
            }
        }
    }

    private fun publish(source: Source, file: File): Uri {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return publishLegacy(source, file)

        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, "${source.trimmedName}.mp4")
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.DATE_TAKEN, source.takenMs)
            put(MediaStore.Video.Media.RELATIVE_PATH, source.relativePath)
            put(MediaStore.Video.Media.IS_PENDING, 1)
        }
        val collection = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        val uri = try {
            resolver.insert(collection, values)
        } catch (_: IllegalArgumentException) {
            // Apps can't add videos to every folder, for example to Download.
            values.put(MediaStore.Video.Media.RELATIVE_PATH, "Movies/")
            resolver.insert(collection, values)
        }
        checkNotNull(uri) { "Could not create the video" }
        try {
            resolver.openOutputStream(uri).use { output ->
                checkNotNull(output) { "Could not write the video" }
                file.inputStream().use { it.copyTo(output) }
            }
            val done = ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }
            check(resolver.update(uri, done, null, null) == 1) { "Could not publish the video" }
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        return uri
    }

    private fun publishLegacy(source: Source, file: File): Uri {
        val folder = File(checkNotNull(source.path) { "Video has no path" }).parentFile
        val target = generateSequence(0) { it + 1 }
            .map { File(folder, source.trimmedName + (if (it == 0) "" else "_$it") + ".mp4") }
            .first { !it.exists() }
        file.copyTo(target)
        val scanned = java.util.concurrent.LinkedBlockingQueue<List<Uri?>>()
        MediaScannerConnection.scanFile(context, arrayOf(target.path), arrayOf("video/mp4")) { _, uri ->
            scanned.add(listOf(uri))
        }
        val uri = scanned.poll(30, java.util.concurrent.TimeUnit.SECONDS)?.first()
        if (uri == null) target.delete()
        return checkNotNull(uri) { "Could not publish the video" }
    }
}
