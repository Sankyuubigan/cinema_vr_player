package com.example.vr_video_player

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import androidx.annotation.RequiresApi
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

internal object VideoCutterHelper {
    data class KeepSegment(
        val startUs: Long,
        val endUs: Long,
        val isToEnd: Boolean,
    )

    private class CutterSession(
        val id: Int,
        val pfd: ParcelFileDescriptor,
        val retriever: MediaMetadataRetriever,
        val durationUs: Long,
    ) {
        val lock = Any()

        fun release() {
            synchronized(lock) {
                try {
                    retriever.release()
                } catch (_: Exception) {
                }
                try {
                    pfd.close()
                } catch (_: Exception) {
                }
            }
        }
    }

    private val nextSessionId = AtomicInteger(1)
    private val sessions = ConcurrentHashMap<Int, CutterSession>()

    fun openSession(context: Context, uriStr: String): Map<String, Any?> {
        val pfd = openReadPfd(context, uriStr)
        val extractor = MediaExtractor()
        val retriever = MediaMetadataRetriever()
        var transferOwnership = false
        try {
            extractor.setDataSource(pfd.fileDescriptor)
            retriever.setDataSource(pfd.fileDescriptor)

            var videoTrack = -1
            var videoFormat: MediaFormat? = null
            var videoMime = ""
            var audioTrack = -1
            var audioMime: String? = null

            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (videoTrack < 0 && mime.startsWith("video/")) {
                    videoTrack = i
                    videoFormat = fmt
                    videoMime = mime
                } else if (audioTrack < 0 && mime.startsWith("audio/")) {
                    audioTrack = i
                    audioMime = mime
                }
            }

            if (videoTrack < 0 || videoFormat == null) {
                throw IllegalStateException(
                    "Видеодорожка не найдена или контейнер не поддерживается системным MediaExtractor на Android ${Build.VERSION.RELEASE}.",
                )
            }

            val formatDurationUs = if (videoFormat.containsKey(MediaFormat.KEY_DURATION)) {
                videoFormat.getLong(MediaFormat.KEY_DURATION)
            } else {
                0L
            }
            val retrieverDurationUs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
                ?.times(1000L)
                ?: 0L

            var durationUs = maxOf(formatDurationUs, retrieverDurationUs)

            val width = if (videoFormat.containsKey(MediaFormat.KEY_WIDTH)) {
                videoFormat.getInteger(MediaFormat.KEY_WIDTH)
            } else {
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                    ?.toIntOrNull() ?: 0
            }
            val height = if (videoFormat.containsKey(MediaFormat.KEY_HEIGHT)) {
                videoFormat.getInteger(MediaFormat.KEY_HEIGHT)
            } else {
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                    ?.toIntOrNull() ?: 0
            }

            val rawRot = if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                videoFormat.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                    ?.toIntOrNull() ?: 0
            }
            val rotation = normalizeRotation(rawRot)

            val keyframesUs = extractKeyframes(extractor, videoTrack, durationUs)
            if (keyframesUs.isNotEmpty() && durationUs <= keyframesUs.last()) {
                durationUs = keyframesUs.last() + 33_333L
            }
            if (durationUs <= 0L) {
                durationUs = 1_000_000L
            }

            val muxPlan = checkMuxerCompatibility(videoMime, audioMime)

            val sessionId = nextSessionId.getAndIncrement()
            sessions[sessionId] = CutterSession(
                id = sessionId,
                pfd = pfd,
                retriever = retriever,
                durationUs = durationUs,
            )
            transferOwnership = true

            return mapOf(
                "sessionId" to sessionId,
                "durationUs" to durationUs,
                "width" to width,
                "height" to height,
                "rotationDegrees" to rotation,
                "videoMime" to videoMime,
                "audioMime" to audioMime,
                "outputExtension" to muxPlan.outputExtension,
                "outputMimeType" to muxPlan.outputMimeType,
                "canLosslessCut" to muxPlan.videoSupported,
                "unsupportedReason" to muxPlan.videoReason,
                "audioSupported" to muxPlan.audioSupported,
                "audioUnsupportedReason" to muxPlan.audioReason,
                "keyframesUs" to keyframesUs,
            )
        } finally {
            try {
                extractor.release()
            } catch (_: Exception) {
            }
            if (!transferOwnership) {
                try {
                    retriever.release()
                } catch (_: Exception) {
                }
                try {
                    pfd.close()
                } catch (_: Exception) {
                }
            }
        }
    }

    fun getThumbnail(
        sessionId: Int,
        timeUs: Long,
        maxWidth: Int,
        maxHeight: Int,
    ): ByteArray? {
        val session = sessions[sessionId] ?: return null
        val targetW = maxWidth.coerceIn(64, 720)
        val targetH = maxHeight.coerceIn(64, 720)
        val safeUs = timeUs.coerceIn(0L, maxOf(0L, session.durationUs - 40_000L))

        synchronized(session.lock) {
            if (!sessions.containsKey(sessionId)) return null
            var bitmap: Bitmap? = null
            try {
                bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                    getScaledFrameApi27(session.retriever, safeUs, targetW, targetH)
                } else {
                    null
                }
                if (bitmap == null) {
                    val raw = session.retriever.getFrameAtTime(
                        safeUs,
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    )
                    if (raw != null) {
                        bitmap = scaleDownBitmap(raw, targetW, targetH)
                        if (bitmap !== raw) {
                            raw.recycle()
                        }
                    }
                }
                val bmp = bitmap ?: return null
                val out = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, 82, out)
                return out.toByteArray()
            } catch (_: Exception) {
                return null
            } finally {
                try {
                    bitmap?.recycle()
                } catch (_: Exception) {
                }
            }
        }
    }

    fun closeSession(sessionId: Int) {
        sessions.remove(sessionId)?.release()
    }

    fun closeAllSessions() {
        val copy = ArrayList(sessions.values)
        sessions.clear()
        for (s in copy) {
            s.release()
        }
    }

    fun exportCutVideo(
        context: Context,
        sourceUriStr: String,
        outputUriStr: String,
        keepSegments: List<KeepSegment>,
        includeAudio: Boolean,
        isCancelled: AtomicBoolean,
        onProgress: (Double, String) -> Unit,
    ): Long {
        if (keepSegments.isEmpty()) {
            throw IllegalArgumentException("Список сохраняемых фрагментов пуст.")
        }

        val srcPfd = openReadPfd(context, sourceUriStr)
        val videoExtractor = MediaExtractor()
        val audioExtractor = MediaExtractor()
        val retriever = MediaMetadataRetriever()

        var outPfd: ParcelFileDescriptor? = null
        var tempOutFile: File? = null
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        var succeeded = false

        try {
            onProgress(0.01, "Подготовка потоков без перекодирования…")
            videoExtractor.setDataSource(srcPfd.fileDescriptor)
            retriever.setDataSource(srcPfd.fileDescriptor)

            var videoTrack = -1
            var videoFormat: MediaFormat? = null
            var videoMime = ""
            var audioTrack = -1
            var audioFormat: MediaFormat? = null
            var audioMime: String? = null

            for (i in 0 until videoExtractor.trackCount) {
                val fmt = videoExtractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (videoTrack < 0 && mime.startsWith("video/")) {
                    videoTrack = i
                    videoFormat = fmt
                    videoMime = mime
                } else if (audioTrack < 0 && mime.startsWith("audio/")) {
                    audioTrack = i
                    audioFormat = fmt
                    audioMime = mime
                }
            }

            if (videoTrack < 0 || videoFormat == null) {
                throw IllegalStateException("Видеодорожка не найдена.")
            }

            val muxPlan = checkMuxerCompatibility(videoMime, audioMime)
            if (!muxPlan.videoSupported) {
                throw IllegalStateException(
                    muxPlan.videoReason ?: "Видеокодек $videoMime не поддерживается.",
                )
            }

            val useAudio = includeAudio && audioTrack >= 0 && audioFormat != null && muxPlan.audioSupported
            videoExtractor.selectTrack(videoTrack)
            if (useAudio) {
                audioExtractor.setDataSource(srcPfd.fileDescriptor)
                audioExtractor.selectTrack(audioTrack)
            }

            val rawRot = if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                videoFormat.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                    ?.toIntOrNull() ?: 0
            }
            val rotation = normalizeRotation(rawRot)

            val totalDurationUs = maxOf(
                if (videoFormat.containsKey(MediaFormat.KEY_DURATION)) {
                    videoFormat.getLong(MediaFormat.KEY_DURATION)
                } else 0L,
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                    ?.toLongOrNull()?.times(1000L) ?: 0L,
            )

            val isContentOut = outputUriStr.startsWith("content://")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isContentOut) {
                try {
                    val outUri = Uri.parse(outputUriStr)
                    outPfd = context.contentResolver.openFileDescriptor(outUri, "rw")
                        ?: throw IllegalStateException("openFileDescriptor returned null")
                    muxer = createMuxerFromFdApi26(outPfd.fileDescriptor, muxPlan.outputFormat)
                } catch (_: Exception) {
                    try {
                        outPfd?.close()
                    } catch (_: Exception) {
                    }
                    outPfd = null
                    val ext = muxPlan.outputExtension
                    tempOutFile = File.createTempFile("vr_cut_", ".$ext", context.cacheDir)
                    muxer = MediaMuxer(tempOutFile.absolutePath, muxPlan.outputFormat)
                }
            } else if (!isContentOut) {
                val outPath = if (outputUriStr.startsWith("file://")) {
                    Uri.parse(outputUriStr).path ?: throw IllegalArgumentException("Пустой путь вывода")
                } else {
                    outputUriStr
                }
                muxer = MediaMuxer(outPath, muxPlan.outputFormat)
            } else {
                val ext = muxPlan.outputExtension
                tempOutFile = File.createTempFile("vr_cut_", ".$ext", context.cacheDir)
                muxer = MediaMuxer(tempOutFile.absolutePath, muxPlan.outputFormat)
            }

            val muxVideoTrack = muxer.addTrack(videoFormat)
            val muxAudioTrack = if (useAudio && audioFormat != null) {
                try {
                    muxer.addTrack(audioFormat)
                } catch (e: Exception) {
                    throw IllegalStateException(
                        "Аудиодорожка несовместима с контейнером без перекодирования (${e.message}). Отключите звук кнопкой «Звук» и попробуйте снова.",
                    )
                }
            } else {
                -1
            }

            if (muxPlan.outputFormat == MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4 &&
                rotation in listOf(0, 90, 180, 270)
            ) {
                muxer.setOrientationHint(rotation)
            }

            muxer.start()
            muxerStarted = true

            val vMax = if (videoFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                videoFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
            } else 0
            val aMax = if (useAudio && audioFormat != null && audioFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                audioFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
            } else 0
            val initBufSize = maxOf(vMax, aMax, 4 * 1024 * 1024)
            val bufferRef = arrayOf(ByteBuffer.allocateDirect(initBufSize))
            val bufferInfo = MediaCodec.BufferInfo()

            val totalKeptUs = keepSegments.sumOf { seg ->
                val end = if (seg.isToEnd && totalDurationUs > 0L) totalDurationUs else seg.endUs
                maxOf(0L, end - seg.startUs)
            }.coerceAtLeast(1L)

            var processedBaseUs = 0L
            var outputBaseUs = 0L
            var maxWrittenVideoPtsUs = -1L
            var lastWrittenAudioPtsUs = -1L
            var wroteVideoCount = 0L
            var lastEmitMs = 0L

            for ((segIndex, seg) in keepSegments.withIndex()) {
                if (isCancelled.get()) throw CancellationException("Сохранение отменено.")

                val segNum = segIndex + 1
                val segTotal = keepSegments.size
                onProgress(
                    (processedBaseUs.toDouble() / totalKeptUs).clamp01() * 0.96,
                    "Фрагмент $segNum из $segTotal…",
                )

                if (seg.startUs <= 0L) {
                    videoExtractor.seekTo(0L, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                } else {
                    videoExtractor.seekTo(seg.startUs + 500L, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                    var guard = 0
                    while (guard++ < 1200) {
                        val t = videoExtractor.sampleTime
                        val isSync = (videoExtractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0
                        if (t < 0L || (isSync && t >= seg.startUs - 5_000L)) {
                            break
                        }
                        if (!videoExtractor.advance()) break
                    }
                }

                var videoTimeUs = videoExtractor.sampleTime
                var hasVideo = videoTimeUs >= 0L && (seg.isToEnd || videoTimeUs < seg.endUs)
                if (!hasVideo) continue

                val anchorUs = if (seg.startUs <= 0L && videoTimeUs in 0L..500_000L) {
                    0L
                } else {
                    videoTimeUs
                }

                var hasAudio = false
                var audioTimeUs = -1L
                if (useAudio && muxAudioTrack >= 0) {
                    audioExtractor.seekTo(
                        maxOf(0L, anchorUs - 50_000L),
                        MediaExtractor.SEEK_TO_PREVIOUS_SYNC,
                    )
                    var aGuard = 0
                    while (aGuard++ < 400) {
                        val at = audioExtractor.sampleTime
                        if (at < 0L || at >= anchorUs) break
                        if (!audioExtractor.advance()) break
                    }
                    audioTimeUs = audioExtractor.sampleTime
                    hasAudio = audioTimeUs >= 0L && (seg.isToEnd || audioTimeUs < seg.endUs)
                }

                var segMaxVideoInputUs = anchorUs
                var segVideoCount = 0L
                var actualVideoStopUs = seg.endUs
                var iterCount = 0

                while (hasVideo || hasAudio) {
                    if ((++iterCount and 63) == 0 && isCancelled.get()) {
                        throw CancellationException("Сохранение отменено.")
                    }

                    val writeVideo = when {
                        hasVideo && hasAudio -> videoTimeUs <= audioTimeUs
                        hasVideo -> true
                        else -> false
                    }

                    if (writeVideo) {
                        val flags = videoExtractor.sampleFlags
                        val isSync = (flags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0
                        if (!seg.isToEnd) {
                            if (segVideoCount > 0L && isSync && videoTimeUs >= seg.endUs - 1_000L) {
                                actualVideoStopUs = videoTimeUs
                                hasVideo = false
                                continue
                            }
                            if (videoTimeUs >= seg.endUs) {
                                actualVideoStopUs = videoTimeUs
                                hasVideo = false
                                continue
                            }
                        }

                        val size = readSampleWithDynamicBuffer(videoExtractor, bufferRef)
                        if (size < 0) {
                            hasVideo = false
                            continue
                        }

                        val isConfig = (flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                        if (!isConfig && videoTimeUs >= anchorUs) {
                            val outPts = outputBaseUs + (videoTimeUs - anchorUs)
                            val muxFlags = if (isSync) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                            val buf = bufferRef[0]
                            buf.position(0)
                            buf.limit(size)
                            bufferInfo.set(0, size, maxOf(0L, outPts), muxFlags)
                            muxer.writeSampleData(muxVideoTrack, buf, bufferInfo)
                            wroteVideoCount++
                            segVideoCount++
                            if (videoTimeUs > segMaxVideoInputUs) {
                                segMaxVideoInputUs = videoTimeUs
                            }
                            if (outPts > maxWrittenVideoPtsUs) {
                                maxWrittenVideoPtsUs = outPts
                            }

                            val now = System.currentTimeMillis()
                            if (now - lastEmitMs >= 120L) {
                                lastEmitMs = now
                                val curInSeg = maxOf(0L, videoTimeUs - anchorUs)
                                val frac = ((processedBaseUs + curInSeg).toDouble() / totalKeptUs)
                                    .clamp01() * 0.96
                                onProgress(frac, "Фрагмент $segNum из $segTotal…")
                            }
                        }

                        hasVideo = videoExtractor.advance()
                        videoTimeUs = if (hasVideo) videoExtractor.sampleTime else -1L
                        if (videoTimeUs < 0L) hasVideo = false
                    } else {
                        val flags = audioExtractor.sampleFlags
                        val audioEndLimit = if (seg.isToEnd) {
                            Long.MAX_VALUE
                        } else {
                            maxOf(seg.endUs, actualVideoStopUs)
                        }
                        if (!seg.isToEnd && audioTimeUs >= audioEndLimit) {
                            hasAudio = false
                            continue
                        }

                        val size = readSampleWithDynamicBuffer(audioExtractor, bufferRef)
                        if (size < 0) {
                            hasAudio = false
                            continue
                        }

                        val isConfig = (flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                        if (!isConfig && audioTimeUs >= anchorUs) {
                            val outAudioPts = outputBaseUs + (audioTimeUs - anchorUs)
                            if (outAudioPts > lastWrittenAudioPtsUs && outAudioPts >= 0L) {
                                val muxFlags = if ((flags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                                    MediaCodec.BUFFER_FLAG_KEY_FRAME
                                } else {
                                    0
                                }
                                val buf = bufferRef[0]
                                buf.position(0)
                                buf.limit(size)
                                bufferInfo.set(0, size, outAudioPts, muxFlags)
                                muxer.writeSampleData(muxAudioTrack, buf, bufferInfo)
                                lastWrittenAudioPtsUs = outAudioPts
                            }
                        }

                        hasAudio = audioExtractor.advance()
                        audioTimeUs = if (hasAudio) audioExtractor.sampleTime else -1L
                        if (audioTimeUs < 0L) hasAudio = false
                    }
                }

                val segDurUs = if (!seg.isToEnd) {
                    maxOf(
                        actualVideoStopUs - anchorUs,
                        (segMaxVideoInputUs - anchorUs) + 33_333L,
                    )
                } else {
                    (segMaxVideoInputUs - anchorUs) + 33_333L
                }
                processedBaseUs += segDurUs
                outputBaseUs = maxOf(
                    outputBaseUs + segDurUs,
                    maxWrittenVideoPtsUs + 1_000L,
                    lastWrittenAudioPtsUs + 1_000L,
                )
            }

            if (wroteVideoCount <= 0L) {
                throw IllegalStateException("Не удалось записать ни одного видеокадра.")
            }

            onProgress(0.97, "Финализация файла…")
            muxer.stop()
            muxerStarted = false

            if (tempOutFile != null && isContentOut) {
                val outUri = Uri.parse(outputUriStr)
                context.contentResolver.openOutputStream(outUri, "w")?.use { os ->
                    FileInputStream(tempOutFile).use { fis ->
                        fis.copyTo(os, 256 * 1024)
                    }
                } ?: throw IllegalStateException("Не удалось записать файл в выбранную папку.")
            }

            val finalBytes = when {
                outPfd != null -> outPfd.statSize
                tempOutFile != null -> tempOutFile.length()
                !isContentOut -> File(
                    if (outputUriStr.startsWith("file://")) {
                        Uri.parse(outputUriStr).path ?: ""
                    } else {
                        outputUriStr
                    },
                ).length()
                else -> -1L
            }

            succeeded = true
            onProgress(1.0, "Готово!")
            return finalBytes
        } finally {
            try {
                if (muxerStarted) {
                    muxer?.stop()
                }
            } catch (_: Exception) {
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                videoExtractor.release()
            } catch (_: Exception) {
            }
            try {
                audioExtractor.release()
            } catch (_: Exception) {
            }
            try {
                retriever.release()
            } catch (_: Exception) {
            }
            try {
                srcPfd.close()
            } catch (_: Exception) {
            }
            try {
                outPfd?.close()
            } catch (_: Exception) {
            }
            try {
                tempOutFile?.delete()
            } catch (_: Exception) {
            }
            if (!succeeded && outputUriStr.startsWith("content://")) {
                try {
                    DocumentsContract.deleteDocument(
                        context.contentResolver,
                        Uri.parse(outputUriStr),
                    )
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun extractKeyframes(
        extractor: MediaExtractor,
        videoTrack: Int,
        durationUs: Long,
    ): List<Long> {
        extractor.selectTrack(videoTrack)
        extractor.seekTo(0L, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        val result = ArrayList<Long>()
        var prevSync = -1L
        var iter = 0
        val maxIter = 200_000

        while (iter++ < maxIter) {
            val t = extractor.sampleTime
            if (t < 0L) break
            val isSync = (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0
            if (isSync && t > prevSync) {
                result.add(t)
                prevSync = t
            }

            val probeUs = (if (prevSync >= 0L) maxOf(t, prevSync) else t) + 500L
            extractor.seekTo(probeUs, MediaExtractor.SEEK_TO_NEXT_SYNC)
            val nextT = extractor.sampleTime
            if (nextT < 0L) break
            if (nextT <= t) {
                var foundAhead = false
                var steps = 0
                while (steps++ < 2500 && extractor.advance()) {
                    val candT = extractor.sampleTime
                    val candSync = (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0
                    if (candSync && candT > t) {
                        foundAhead = true
                        break
                    }
                }
                if (!foundAhead) {
                    val farProbe = t + 250_000L
                    if (durationUs > 0L && farProbe < durationUs) {
                        extractor.seekTo(farProbe, MediaExtractor.SEEK_TO_NEXT_SYNC)
                        if (extractor.sampleTime <= t) break
                    } else {
                        break
                    }
                }
            }
        }

        if (result.isEmpty()) {
            result.add(0L)
        }
        return result
    }

    private data class MuxPlan(
        val outputFormat: Int,
        val outputExtension: String,
        val outputMimeType: String,
        val videoSupported: Boolean,
        val videoReason: String?,
        val audioSupported: Boolean,
        val audioReason: String?,
    )

    private fun checkMuxerCompatibility(
        videoMime: String,
        audioMime: String?,
    ): MuxPlan {
        val sdk = Build.VERSION.SDK_INT
        val isWebmVideo = videoMime == "video/x-vnd.on2.vp8" ||
            (videoMime == "video/x-vnd.on2.vp9" && sdk >= Build.VERSION_CODES.N)

        if (isWebmVideo) {
            val audioOk = when (audioMime) {
                null -> true
                "audio/vorbis" -> true
                "audio/opus" -> sdk >= Build.VERSION_CODES.Q
                else -> false
            }
            val audioReason = if (audioOk || audioMime == null) {
                null
            } else {
                "На Android ${Build.VERSION.RELEASE} WebM-муксер без перекодирования не поддерживает аудио «$audioMime» — можно сохранить только видео."
            }
            return MuxPlan(
                outputFormat = MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM,
                outputExtension = "webm",
                outputMimeType = "video/webm",
                videoSupported = true,
                videoReason = null,
                audioSupported = audioOk,
                audioReason = audioReason,
            )
        }

        val mp4VideoOk = when (videoMime) {
            "video/avc", "video/mp4v-es", "video/3gpp" -> true
            "video/hevc" -> sdk >= Build.VERSION_CODES.N
            "video/dolby-vision" -> sdk >= 33
            "video/av01" -> sdk >= 34
            else -> false
        }

        if (!mp4VideoOk) {
            return MuxPlan(
                outputFormat = MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4,
                outputExtension = "mp4",
                outputMimeType = "video/mp4",
                videoSupported = false,
                videoReason = "На Android ${Build.VERSION.RELEASE} системный муксер не поддерживает сохранение кодека «$videoMime» без перекодирования (поддерживаются H.264, H.265/HEVC и VP8/VP9).",
                audioSupported = false,
                audioReason = null,
            )
        }

        val mp4AudioOk = when (audioMime) {
            null -> true
            "audio/mp4a-latm", "audio/3gpp", "audio/amr-wb" -> true
            "audio/opus" -> sdk >= Build.VERSION_CODES.Q
            else -> false
        }
        val audioReason = if (mp4AudioOk || audioMime == null) {
            null
        } else {
            "Аудиокодек «$audioMime» не поддерживается MP4-муксером на Android ${Build.VERSION.RELEASE} без перекодирования — можно сохранить только видеодорожку."
        }

        return MuxPlan(
            outputFormat = MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4,
            outputExtension = "mp4",
            outputMimeType = "video/mp4",
            videoSupported = true,
            videoReason = null,
            audioSupported = mp4AudioOk,
            audioReason = audioReason,
        )
    }

    private fun openReadPfd(context: Context, uriStr: String): ParcelFileDescriptor {
        if (uriStr.startsWith("/") || uriStr.startsWith("file://")) {
            val path = if (uriStr.startsWith("file://")) Uri.parse(uriStr).path else uriStr
            if (path.isNullOrBlank()) throw IllegalArgumentException("Пустой путь к файлу")
            val file = File(path)
            if (!file.exists()) throw IllegalArgumentException("Файл не найден: $path")
            return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        }
        return context.contentResolver.openFileDescriptor(Uri.parse(uriStr), "r")
            ?: throw IllegalStateException("Не удалось открыть доступ к файлу.")
    }

    private fun readSampleWithDynamicBuffer(
        extractor: MediaExtractor,
        bufferRef: Array<ByteBuffer>,
    ): Int {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val sampleSize = getSampleSizeApi28(extractor)
            if (sampleSize > bufferRef[0].capacity()) {
                val newCap = maxOf(sampleSize.toInt() + 64 * 1024, bufferRef[0].capacity() * 2)
                bufferRef[0] = ByteBuffer.allocateDirect(newCap)
            }
            bufferRef[0].clear()
            return extractor.readSampleData(bufferRef[0], 0)
        }
        while (true) {
            try {
                bufferRef[0].clear()
                return extractor.readSampleData(bufferRef[0], 0)
            } catch (e: IllegalArgumentException) {
                val nextCap = bufferRef[0].capacity() * 2
                if (nextCap > 32 * 1024 * 1024) throw e
                bufferRef[0] = ByteBuffer.allocateDirect(nextCap)
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun getSampleSizeApi28(extractor: MediaExtractor): Long = extractor.sampleSize

    @RequiresApi(Build.VERSION_CODES.O)
    private fun createMuxerFromFdApi26(
        fd: java.io.FileDescriptor,
        outputFormat: Int,
    ): MediaMuxer = MediaMuxer(fd, outputFormat)

    @RequiresApi(Build.VERSION_CODES.O_MR1)
    private fun getScaledFrameApi27(
        retriever: MediaMetadataRetriever,
        timeUs: Long,
        maxWidth: Int,
        maxHeight: Int,
    ): Bitmap? = retriever.getScaledFrameAtTime(
        timeUs,
        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
        maxWidth,
        maxHeight,
    )

    private fun scaleDownBitmap(src: Bitmap, maxW: Int, maxH: Int): Bitmap {
        val w = src.width
        val h = src.height
        if (w <= 0 || h <= 0 || (w <= maxW && h <= maxH)) return src
        val ratio = minOf(maxW.toFloat() / w, maxH.toFloat() / h)
        val dstW = maxOf(1, (w * ratio).toInt())
        val dstH = maxOf(1, (h * ratio).toInt())
        return Bitmap.createScaledBitmap(src, dstW, dstH, true)
    }

    private fun normalizeRotation(deg: Int): Int {
        val mod = ((deg % 360) + 360) % 360
        return when (mod) {
            90, 180, 270 -> mod
            else -> 0
        }
    }

    private fun Double.clamp01(): Double = coerceIn(0.0, 1.0)
}