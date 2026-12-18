package com.ytdownloader.yt_downloader_mobile

import android.content.ContentValues
import android.content.Intent
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "com.ytdownloader/media"
    private val muxProgressChannelName = "com.ytdownloader/mux_progress"
    private val updaterChannelName = "com.ytdownloader/updater"
    private val executor = Executors.newSingleThreadExecutor()

    @Volatile
    private var muxProgressSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, muxProgressChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    muxProgressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    muxProgressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "muxStreams" -> {
                        val taskId = call.argument<String>("taskId") ?: ""
                        val videoPath = call.argument<String>("videoPath")
                        val audioPath = call.argument<String>("audioPath")
                        val outputPath = call.argument<String>("outputPath")
                        val container = call.argument<String>("container") ?: "mp4"

                        if (videoPath.isNullOrBlank() || audioPath.isNullOrBlank() || outputPath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing videoPath, audioPath, or outputPath", null)
                            return@setMethodCallHandler
                        }

                        executor.execute {
                            try {
                                muxMediaFiles(taskId, videoPath, audioPath, outputPath, container)
                                runOnUiThread { result.success(outputPath) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("MUX_ERROR", e.message ?: "Failed to merge streams", null)
                                }
                            }
                        }
                    }

                    "saveToDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName")
                        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"

                        if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing sourcePath or fileName", null)
                            return@setMethodCallHandler
                        }

                        executor.execute {
                            try {
                                val saved = saveFileToMediaStoreDownloads(sourcePath, fileName, mimeType)
                                runOnUiThread { result.success(saved) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("SAVE_ERROR", e.message ?: "Failed to save file", null)
                                }
                            }
                        }
                    }

                    "openFile" -> {
                        val uriOrPath = call.argument<String>("uriOrPath")
                        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                        if (uriOrPath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing uriOrPath", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = if (uriOrPath.startsWith("content://")) {
                                Uri.parse(uriOrPath)
                            } else {
                                Uri.fromFile(File(uriOrPath))
                            }
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, mimeType)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(Intent.createChooser(intent, "Open with"))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_ERROR", e.message ?: "No app found to open file", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canRequestPackageInstalls" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }

                    "openUnknownSourcesSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val settingsIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(settingsIntent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message ?: "Unable to open install settings", null)
                        }
                    }

                    "installApk" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Missing filePath", null)
                            return@setMethodCallHandler
                        }
                        val apkFile = File(filePath)
                        if (!apkFile.exists() || apkFile.length() <= 0L) {
                            result.error("MISSING_FILE", "Downloaded APK file does not exist.", null)
                            return@setMethodCallHandler
                        }

                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                result.success(mapOf("status" to "permission_required"))
                                return@setMethodCallHandler
                            }

                            val apkUri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                apkFile
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(installIntent)
                            result.success(mapOf("status" to "launched"))
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message ?: "Failed to launch APK installer", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun emitMuxProgress(taskId: String, progress: Int, stage: String) {
        val sink = muxProgressSink ?: return
        runOnUiThread {
            muxProgressSink?.success(
                mapOf(
                    "taskId" to taskId,
                    "progress" to progress.coerceIn(0, 100),
                    "stage" to stage
                )
            )
        }
    }

    private fun muxMediaFiles(
        taskId: String,
        videoPath: String,
        audioPath: String,
        outputPath: String,
        container: String
    ) {
        val outputFormat = if (container.equals("webm", ignoreCase = true)) {
            MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM
        } else {
            MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
        }

        val videoExtractor = MediaExtractor()
        val audioExtractor = MediaExtractor()
        var muxer: MediaMuxer? = null

        try {
            videoExtractor.setDataSource(videoPath)
            audioExtractor.setDataSource(audioPath)

            val videoTrackIdx = findTrackIndex(videoExtractor, "video/")
            val audioTrackIdx = findTrackIndex(audioExtractor, "audio/")

            if (videoTrackIdx < 0) throw IllegalStateException("No video track found")
            if (audioTrackIdx < 0) throw IllegalStateException("No audio track found")

            videoExtractor.selectTrack(videoTrackIdx)
            audioExtractor.selectTrack(audioTrackIdx)

            val videoFormat: MediaFormat = videoExtractor.getTrackFormat(videoTrackIdx)
            val audioFormat: MediaFormat = audioExtractor.getTrackFormat(audioTrackIdx)

            val videoDurationUs = if (videoFormat.containsKey(MediaFormat.KEY_DURATION)) {
                videoFormat.getLong(MediaFormat.KEY_DURATION)
            } else {
                0L
            }
            val audioDurationUs = if (audioFormat.containsKey(MediaFormat.KEY_DURATION)) {
                audioFormat.getLong(MediaFormat.KEY_DURATION)
            } else {
                0L
            }

            muxer = MediaMuxer(outputPath, outputFormat)
            val muxVideoTrack = muxer.addTrack(videoFormat)
            val muxAudioTrack = muxer.addTrack(audioFormat)
            muxer.start()

            emitMuxProgress(taskId, 1, "video")
            copySamples(videoExtractor, muxer, muxVideoTrack, videoDurationUs) { fraction ->
                emitMuxProgress(taskId, (fraction * 70).toInt(), "video")
            }

            emitMuxProgress(taskId, 70, "audio")
            copySamples(audioExtractor, muxer, muxAudioTrack, audioDurationUs) { fraction ->
                emitMuxProgress(taskId, 70 + (fraction * 28).toInt(), "audio")
            }

            emitMuxProgress(taskId, 99, "finalizing")
            muxer.stop()
            emitMuxProgress(taskId, 100, "done")
        } finally {
            try { muxer?.release() } catch (_: Exception) {}
            try { videoExtractor.release() } catch (_: Exception) {}
            try { audioExtractor.release() } catch (_: Exception) {}
        }
    }

    private fun findTrackIndex(extractor: MediaExtractor, mimePrefix: String): Int {
        for (i in 0 until extractor.trackCount) {
            val format = extractor.getTrackFormat(i)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: ""
            if (mime.startsWith(mimePrefix)) return i
        }
        return -1
    }

    private fun copySamples(
        extractor: MediaExtractor,
        muxer: MediaMuxer,
        trackIndex: Int,
        durationUs: Long,
        onFraction: (Double) -> Unit
    ) {
        val bufferSize = 1024 * 1024
        val buffer = ByteBuffer.allocate(bufferSize)
        val bufferInfo = MediaCodec.BufferInfo()
        var lastReportMs = 0L
        var lastPct = -1

        while (true) {
            bufferInfo.offset = 0
            bufferInfo.size = extractor.readSampleData(buffer, 0)
            if (bufferInfo.size < 0) {
                bufferInfo.size = 0
                break
            }
            bufferInfo.presentationTimeUs = extractor.sampleTime
            bufferInfo.flags = extractor.sampleFlags
            muxer.writeSampleData(trackIndex, buffer, bufferInfo)

            if (durationUs > 0L && bufferInfo.presentationTimeUs >= 0L) {
                val fraction = (bufferInfo.presentationTimeUs.toDouble() / durationUs.toDouble())
                    .coerceIn(0.0, 1.0)
                val pct = (fraction * 100).toInt()
                val nowMs = SystemClock.uptimeMillis()
                if (pct != lastPct && (nowMs - lastReportMs >= 100L || pct >= 100)) {
                    lastPct = pct
                    lastReportMs = nowMs
                    onFraction(fraction)
                }
            }

            extractor.advance()
        }
    }

    private fun saveFileToMediaStoreDownloads(
        sourcePath: String,
        fileName: String,
        mimeType: String
    ): Map<String, String> {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists()) {
            throw IllegalStateException("Source file missing: $sourcePath")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOWNLOADS}/YT Downloader"
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }

            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Failed to create MediaStore entry")

            try {
                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(sourceFile).use { input ->
                        input.copyTo(out, 64 * 1024)
                    }
                } ?: throw IllegalStateException("Could not open output stream")

                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)

                return mapOf(
                    "uri" to uri.toString(),
                    "displayPath" to "Downloads/YT Downloader/$fileName"
                )
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
        }

        val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        val appDir = File(downloadsDir, "YT Downloader").apply { mkdirs() }
        val destFile = File(appDir, fileName)
        sourceFile.copyTo(destFile, overwrite = true)
        return mapOf(
            "uri" to Uri.fromFile(destFile).toString(),
            "displayPath" to destFile.absolutePath
        )
    }
}
