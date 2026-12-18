package com.example.vr_video_player

import android.Manifest
import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.util.DisplayMetrics
import android.view.WindowManager
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.provider.Settings
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import androidx.core.content.FileProvider
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    private val fds = ConcurrentHashMap<Int, ParcelFileDescriptor>()
    private val ioExecutor = Executors.newCachedThreadPool()
    private val cutterThumbExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pickerResult: MethodChannel.Result? = null
    private var treePickerResult: MethodChannel.Result? = null
    private var permissionResult: MethodChannel.Result? = null
    private var deleteResult: MethodChannel.Result? = null
    private var pendingDeleteRetryUri: Uri? = null
    private var pendingDeleteRawForPerm: String? = null
    private var deletePermResult: MethodChannel.Result? = null
    private var savePickerResult: MethodChannel.Result? = null
    private var cutterProgressSink: EventChannel.EventSink? = null
    private val exportInProgress = AtomicBoolean(false)
    private val exportCancelled = AtomicBoolean(false)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Device decoder enumeration (used by the "Кодеки" screen).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DECODERS_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "list") {
                    ioExecutor.execute {
                        val decoders = listDecoders()
                        mainHandler.post { result.success(decoders) }
                    }
                } else {
                    result.notImplemented()
                }
            }

        // Native SAF video picker that opens the file directly via a
        // content-URI file descriptor (fd://) — no cache copy (see Part 1).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PICKER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickVideo" -> {
                        pickerResult?.success(null)
                        pickerResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "video/*"
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                            )
                        }
                        try {
                            startActivityForResult(intent, PICK_REQUEST_CODE)
                        } catch (e: Exception) {
                            pickerResult = null
                            result.error("NO_PICKER", e.message, null)
                        }
                    }
                    "openFd" -> openFd(call, result)
                    "closeFd" -> closeFd(call, result)
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Physical display metrics for millimeter-accurate VR optics calibration.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DISPLAY_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getScreenMetrics") {
                    result.success(getScreenMetrics())
                } else {
                    result.notImplemented()
                }
            }

        // System installer for downloaded update APKs (see ApkInstaller in Dart):
        // FileProvider content:// URI + ACTION_VIEW package-archive.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INSTALLER_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("NO_PATH", "path is null", null)
                    } else {
                        installApk(path, result)
                    }
                } else {
                    result.notImplemented()
                }
            }

        // Media library channel: MediaStore video folders + SAF directory trees.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LIBRARY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> {
                        result.success(MediaLibraryHelper.hasVideoPermission(this))
                    }
                    "requestPermission" -> {
                        requestVideoPermission(result)
                    }
                    "listVideoFolders" -> {
                        ioExecutor.execute {
                            try {
                                val list = MediaLibraryHelper.listVideoFolders(contentResolver)
                                mainHandler.post { result.success(list) }
                            } catch (e: Exception) {
                                mainHandler.post { result.error("LIST_FOLDERS", e.message, null) }
                            }
                        }
                    }
                    "listVideosInFolder" -> {
                        val folderId = call.argument<String>("folderId")
                        if (folderId == null) {
                            result.error("NO_FOLDER_ID", "folderId is null", null)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            try {
                                val list = MediaLibraryHelper.listVideosInFolder(
                                    contentResolver,
                                    folderId,
                                )
                                mainHandler.post { result.success(list) }
                            } catch (e: Exception) {
                                mainHandler.post { result.error("LIST_VIDEOS", e.message, null) }
                            }
                        }
                    }
                    "pickTreeFolder" -> {
                        treePickerResult?.success(null)
                        treePickerResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                            )
                        }
                        try {
                            startActivityForResult(intent, TREE_PICK_REQUEST_CODE)
                        } catch (e: Exception) {
                            treePickerResult = null
                            result.error("NO_TREE_PICKER", e.message, null)
                        }
                    }
                    "listSafChildren" -> {
                        val treeUri = call.argument<String>("treeUri")
                        val documentId = call.argument<String>("documentId")
                        if (treeUri == null) {
                            result.error("NO_TREE_URI", "treeUri is null", null)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            try {
                                val data = MediaLibraryHelper.listSafChildren(
                                    contentResolver,
                                    treeUri,
                                    documentId,
                                )
                                mainHandler.post { result.success(data) }
                            } catch (e: Exception) {
                                mainHandler.post { result.error("LIST_SAF", e.message, null) }
                            }
                        }
                    }
                    "releaseSafFolder" -> {
                        val treeUri = call.argument<String>("treeUri")
                        if (treeUri != null) {
                            try {
                                contentResolver.releasePersistableUriPermission(
                                    Uri.parse(treeUri),
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                                )
                            } catch (_: Exception) {
                            }
                        }
                        result.success(null)
                    }
                    "deleteVideo" -> {
                        val uriStr = call.argument<String>("uri")
                        if (uriStr.isNullOrBlank()) {
                            result.error("NO_URI", "uri is null", null)
                            return@setMethodCallHandler
                        }
                        deleteVideo(uriStr, result, allowPermissionPrompt = true)
                    }
                    else -> result.notImplemented()
                }
            }

        // Lossless video cutter channels (session metadata, keyframe thumbs, remux export).
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, CUTTER_PROGRESS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    cutterProgressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    cutterProgressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CUTTER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openSession" -> {
                        val uri = call.argument<String>("uri")
                        if (uri.isNullOrBlank()) {
                            result.error("NO_URI", "uri is null", null)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            try {
                                val data = VideoCutterHelper.openSession(this, uri)
                                mainHandler.post { result.success(data) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("CUTTER_OPEN", e.message ?: "Не удалось открыть видео", null)
                                }
                            }
                        }
                    }
                    "getThumbnail" -> {
                        val sessionId = call.argument<Int>("sessionId")
                        val timeUs = call.argument<Number>("timeUs")?.toLong()
                        val maxWidth = call.argument<Int>("maxWidth") ?: 360
                        val maxHeight = call.argument<Int>("maxHeight") ?: 202
                        if (sessionId == null || timeUs == null) {
                            result.error("BAD_ARGS", "sessionId or timeUs missing", null)
                            return@setMethodCallHandler
                        }
                        cutterThumbExecutor.execute {
                            val bytes = VideoCutterHelper.getThumbnail(
                                sessionId,
                                timeUs,
                                maxWidth,
                                maxHeight,
                            )
                            mainHandler.post { result.success(bytes) }
                        }
                    }
                    "closeSession" -> {
                        val sessionId = call.argument<Int>("sessionId")
                        if (sessionId != null) {
                            cutterThumbExecutor.execute {
                                VideoCutterHelper.closeSession(sessionId)
                            }
                        }
                        result.success(null)
                    }
                    "pickSaveUri" -> {
                        val suggestedName = call.argument<String>("suggestedName") ?: "video_cut.mp4"
                        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                        savePickerResult?.success(null)
                        savePickerResult = result
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mimeType
                            putExtra(Intent.EXTRA_TITLE, suggestedName)
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                            )
                        }
                        try {
                            startActivityForResult(intent, CREATE_REQUEST_CODE)
                        } catch (e: Exception) {
                            savePickerResult = null
                            result.error("NO_SAVE_PICKER", e.message, null)
                        }
                    }
                    "exportCutVideo" -> {
                        val uri = call.argument<String>("uri")
                        val outputUri = call.argument<String>("outputUri")
                        val rawSegs = call.argument<List<Map<String, Any>>>("keepSegments")
                        val includeAudio = call.argument<Boolean>("includeAudio") ?: true
                        if (uri.isNullOrBlank() || outputUri.isNullOrBlank() || rawSegs == null) {
                            result.error("BAD_ARGS", "Отсутствуют параметры экспорта", null)
                            return@setMethodCallHandler
                        }
                        if (!exportInProgress.compareAndSet(false, true)) {
                            result.error("EXPORT_BUSY", "Экспорт уже выполняется", null)
                            return@setMethodCallHandler
                        }
                        exportCancelled.set(false)
                        val segments = rawSegs.mapNotNull { m ->
                            val start = (m["startUs"] as? Number)?.toLong() ?: return@mapNotNull null
                            val end = (m["endUs"] as? Number)?.toLong() ?: return@mapNotNull null
                            val toEnd = (m["isToEnd"] as? Boolean) ?: false
                            VideoCutterHelper.KeepSegment(start, end, toEnd)
                        }
                        ioExecutor.execute {
                            try {
                                val bytes = VideoCutterHelper.exportCutVideo(
                                    context = this,
                                    sourceUriStr = uri,
                                    outputUriStr = outputUri,
                                    keepSegments = segments,
                                    includeAudio = includeAudio,
                                    isCancelled = exportCancelled,
                                    onProgress = { progress, stage ->
                                        mainHandler.post {
                                            cutterProgressSink?.success(
                                                mapOf("progress" to progress, "stage" to stage),
                                            )
                                        }
                                    },
                                )
                                mainHandler.post { result.success(bytes) }
                            } catch (e: Exception) {
                                val code = if (exportCancelled.get()) "EXPORT_CANCELLED" else "EXPORT_FAILED"
                                mainHandler.post {
                                    result.error(code, e.message ?: "Ошибка сохранения видео", null)
                                }
                            } finally {
                                exportInProgress.set(false)
                            }
                        }
                    }
                    "cancelExport" -> {
                        exportCancelled.set(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestVideoPermission(result: MethodChannel.Result) {
        if (MediaLibraryHelper.hasVideoPermission(this)) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            result.success(true)
            return
        }
        permissionResult?.success(false)
        permissionResult = result
        val perms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(Manifest.permission.READ_MEDIA_VIDEO)
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
        requestPermissions(perms, PERMISSION_REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PERMISSION_REQUEST_CODE) {
            val callback = permissionResult
            permissionResult = null
            callback?.success(MediaLibraryHelper.hasVideoPermission(this))
            return
        }
        if (requestCode == DELETE_PERMISSION_REQUEST_CODE) {
            val callback = deletePermResult
            val rawUri = pendingDeleteRawForPerm
            deletePermResult = null
            pendingDeleteRawForPerm = null
            if (callback == null || rawUri == null) return
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                deleteVideo(rawUri, callback, allowPermissionPrompt = false)
            } else {
                callback.error(
                    "DELETE_PERMISSION",
                    "Нет разрешения на изменение и удаление файлов.",
                    null,
                )
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_REQUEST_CODE) {
            val callback = pickerResult
            pickerResult = null
            if (callback == null) return
            if (resultCode != Activity.RESULT_OK || data == null) {
                callback.success(null)
                return
            }
            val uri = data.data
            if (uri == null) {
                callback.success(null)
                return
            }
            ioExecutor.execute {
                try {
                    contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                    )
                } catch (_: Exception) {
                    try {
                        contentResolver.takePersistableUriPermission(
                            uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    } catch (_: Exception) {
                        // Session grant from ACTION_OPEN_DOCUMENT is sufficient for playback.
                    }
                }
                val name = queryDisplayName(uri)
                mainHandler.post {
                    callback.success(mapOf("uri" to uri.toString(), "name" to name))
                }
            }
            return
        }

        if (requestCode == TREE_PICK_REQUEST_CODE) {
            val callback = treePickerResult
            treePickerResult = null
            if (callback == null) return
            if (resultCode != Activity.RESULT_OK || data == null) {
                callback.success(null)
                return
            }
            val uri = data.data
            if (uri == null) {
                callback.success(null)
                return
            }
            ioExecutor.execute {
                try {
                    contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                    )
                } catch (_: Exception) {
                    try {
                        contentResolver.takePersistableUriPermission(
                            uri,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    } catch (_: Exception) {
                    }
                }
                val docId = DocumentsContract.getTreeDocumentId(uri)
                val docUri = DocumentsContract.buildDocumentUriUsingTree(uri, docId)
                val queriedName = queryDisplayName(docUri)
                val fallbackName = docId
                    .substringAfterLast(':')
                    .substringAfterLast('/')
                    .ifEmpty { "Папка" }
                val name = if (queriedName == "video" || queriedName.isBlank()) {
                    fallbackName
                } else {
                    queriedName
                }
                mainHandler.post {
                    callback.success(
                        mapOf(
                            "treeUri" to uri.toString(),
                            "documentId" to docId,
                            "name" to name,
                        )
                    )
                }
            }
            return
        }

        if (requestCode == DELETE_REQUEST_CODE) {
            val callback = deleteResult
            val retryUri = pendingDeleteRetryUri
            deleteResult = null
            pendingDeleteRetryUri = null
            if (callback == null) return
            if (resultCode != Activity.RESULT_OK) {
                callback.success(false)
                return
            }
            if (retryUri != null) {
                ioExecutor.execute {
                    try {
                        val rows = contentResolver.delete(retryUri, null, null)
                        mainHandler.post { callback.success(rows > 0) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            callback.error(
                                "DELETE_FAILED",
                                e.message ?: "Не удалось удалить файл",
                                null,
                            )
                        }
                    }
                }
            } else {
                callback.success(true)
            }
            return
        }

        if (requestCode == CREATE_REQUEST_CODE) {
            val callback = savePickerResult
            savePickerResult = null
            if (callback == null) return
            if (resultCode != Activity.RESULT_OK || data == null) {
                callback.success(null)
                return
            }
            val uri = data.data
            if (uri == null) {
                callback.success(null)
                return
            }
            ioExecutor.execute {
                try {
                    contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                    )
                } catch (_: Exception) {
                }
                val name = queryDisplayName(uri)
                mainHandler.post {
                    callback.success(mapOf("uri" to uri.toString(), "name" to name))
                }
            }
        }
    }

    private fun deleteVideo(
        uriStr: String,
        result: MethodChannel.Result,
        allowPermissionPrompt: Boolean,
    ) {
        ioExecutor.execute {
            try {
                if (uriStr.startsWith("/") || uriStr.startsWith("file://")) {
                    val filePath = if (uriStr.startsWith("file://")) {
                        Uri.parse(uriStr).path
                    } else {
                        uriStr
                    }
                    if (filePath.isNullOrBlank()) {
                        mainHandler.post { result.error("NO_PATH", "Пустой путь файла", null) }
                        return@execute
                    }
                    deleteLocalFile(File(filePath), uriStr, result, allowPermissionPrompt)
                    return@execute
                }

                val uri = Uri.parse(uriStr)
                if (DocumentsContract.isDocumentUri(this, uri)) {
                    try {
                        if (DocumentsContract.deleteDocument(contentResolver, uri)) {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                try {
                                    getMediaStoreUriQ(uri)?.let { mediaUri ->
                                        contentResolver.delete(mediaUri, null, null)
                                    }
                                } catch (_: Exception) {
                                }
                            }
                            mainHandler.post { result.success(true) }
                            return@execute
                        }
                    } catch (_: Exception) {
                        // Fall through to MediaStore / legacy File deletion below.
                    }

                    val resolvedMedia = resolveDocumentToMediaUri(uri)
                    if (resolvedMedia != null) {
                        deleteMediaStoreUri(resolvedMedia, uriStr, result, allowPermissionPrompt)
                        return@execute
                    }

                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                        uri.authority == "com.android.externalstorage.documents"
                    ) {
                        val docId = DocumentsContract.getDocumentId(uri)
                        if (docId.startsWith("primary:")) {
                            @Suppress("DEPRECATION")
                            val base = Environment.getExternalStorageDirectory()
                            val file = File(base, docId.substringAfter("primary:"))
                            deleteLocalFile(file, uriStr, result, allowPermissionPrompt)
                            return@execute
                        }
                    }

                    mainHandler.post {
                        result.error(
                            "DELETE_DENIED",
                            "Нет прав на удаление файла в этой папке. Переподключите папку через «+ Папка».",
                            null,
                        )
                    }
                    return@execute
                }

                deleteMediaStoreUri(uri, uriStr, result, allowPermissionPrompt)
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("DELETE_FAILED", e.message ?: "Ошибка удаления файла", null)
                }
            }
        }
    }

    private fun deleteLocalFile(
        file: File,
        rawUri: String,
        result: MethodChannel.Result,
        allowPermissionPrompt: Boolean,
    ) {
        if (!file.exists()) {
            mainHandler.post { result.error("NOT_FOUND", "Файл не найден на устройстве", null) }
            return
        }
        if (Build.VERSION.SDK_INT in Build.VERSION_CODES.M..Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            if (allowPermissionPrompt) {
                requestWritePermissionForDelete(rawUri, result)
            } else {
                mainHandler.post {
                    result.error("DELETE_PERMISSION", "Нет разрешения на удаление файла", null)
                }
            }
            return
        }
        val deleted = file.delete()
        if (deleted) {
            try {
                @Suppress("DEPRECATION")
                contentResolver.delete(
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                    "${MediaStore.Video.Media.DATA} = ?",
                    arrayOf(file.absolutePath),
                )
            } catch (_: Exception) {
            }
            mainHandler.post { result.success(true) }
        } else {
            mainHandler.post { result.error("DELETE_FAILED", "Не удалось удалить файл", null) }
        }
    }

    private fun resolveDocumentToMediaUri(uri: Uri): Uri? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val mediaUri = getMediaStoreUriQ(uri)
                if (mediaUri != null) return mediaUri
            } catch (_: Exception) {
            }
        }
        if (uri.authority == "com.android.providers.media.documents") {
            try {
                val docId = DocumentsContract.getDocumentId(uri)
                if (docId.startsWith("video:")) {
                    val id = docId.substringAfter("video:").toLongOrNull()
                    if (id != null) {
                        return ContentUris.withAppendedId(
                            MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                            id,
                        )
                    }
                }
            } catch (_: Exception) {
            }
        }
        return null
    }

    private fun deleteMediaStoreUri(
        targetUri: Uri,
        rawUri: String,
        result: MethodChannel.Result,
        allowPermissionPrompt: Boolean,
    ) {
        if (Build.VERSION.SDK_INT in Build.VERSION_CODES.M..Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            if (allowPermissionPrompt) {
                requestWritePermissionForDelete(rawUri, result)
                return
            }
        }

        try {
            val rows = contentResolver.delete(targetUri, null, null)
            if (rows > 0) {
                mainHandler.post { result.success(true) }
                return
            }
        } catch (sec: SecurityException) {
            if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q &&
                launchRecoverableDeleteQ(sec, targetUri, result)
            ) {
                return
            }
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                mainHandler.post {
                    result.error(
                        "DELETE_SECURITY",
                        sec.message ?: "Нет прав на удаление файла",
                        null,
                    )
                }
                return
            }
        } catch (e: Exception) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                mainHandler.post {
                    result.error("DELETE_FAILED", e.message ?: "Ошибка удаления файла", null)
                }
                return
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            launchSystemDeleteRequestR(targetUri, result)
        } else {
            mainHandler.post {
                result.error("DELETE_FAILED", "Не удалось удалить файл", null)
            }
        }
    }

    private fun requestWritePermissionForDelete(
        rawUri: String,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            mainHandler.post { result.error("DELETE_PERMISSION", "Нет прав записи", null) }
            return
        }
        mainHandler.post {
            deletePermResult?.error("CANCELLED", "Новый запрос разрешения", null)
            deletePermResult = result
            pendingDeleteRawForPerm = rawUri
            requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                DELETE_PERMISSION_REQUEST_CODE,
            )
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun getMediaStoreUriQ(docUri: Uri): Uri? =
        MediaStore.getMediaUri(this, docUri)

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun launchRecoverableDeleteQ(
        sec: SecurityException,
        targetUri: Uri,
        result: MethodChannel.Result,
    ): Boolean {
        if (sec !is RecoverableSecurityException) return false
        mainHandler.post {
            try {
                deleteResult?.error("CANCELLED", "Новый запрос удаления", null)
                deleteResult = result
                pendingDeleteRetryUri = targetUri
                startIntentSenderForResult(
                    sec.userAction.actionIntent.intentSender,
                    DELETE_REQUEST_CODE,
                    null,
                    0,
                    0,
                    0,
                )
            } catch (e: Exception) {
                deleteResult = null
                pendingDeleteRetryUri = null
                result.error("DELETE_INTENT_FAILED", e.message, null)
            }
        }
        return true
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun launchSystemDeleteRequestR(
        targetUri: Uri,
        result: MethodChannel.Result,
    ) {
        mainHandler.post {
            try {
                val pendingIntent = MediaStore.createDeleteRequest(
                    contentResolver,
                    listOf(targetUri),
                )
                deleteResult?.error("CANCELLED", "Новый запрос удаления", null)
                deleteResult = result
                pendingDeleteRetryUri = null
                startIntentSenderForResult(
                    pendingIntent.intentSender,
                    DELETE_REQUEST_CODE,
                    null,
                    0,
                    0,
                    0,
                )
            } catch (e: Exception) {
                deleteResult = null
                pendingDeleteRetryUri = null
                result.error(
                    "DELETE_REQUEST_FAILED",
                    e.message ?: "Не удалось запросить удаление файла",
                    null,
                )
            }
        }
    }

    private fun openFd(call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri")
        if (uri == null) {
            result.error("NO_URI", "uri is null", null)
            return
        }
        ioExecutor.execute {
            try {
                val pfd = contentResolver.openFileDescriptor(Uri.parse(uri), "r")
                if (pfd == null) {
                    mainHandler.post {
                        result.error("NO_FD", "openFileDescriptor returned null", null)
                    }
                    return@execute
                }
                // Keep the descriptor alive for the whole playback session; the Dart
                // side calls closeFd() on exit. mpv reads directly from this fd.
                fds[pfd.fd] = pfd
                mainHandler.post { result.success("fd://${pfd.fd}") }
            } catch (e: Exception) {
                mainHandler.post { result.error("OPEN_FD", e.message, null) }
            }
        }
    }

    private fun closeFd(call: MethodCall, result: MethodChannel.Result) {
        val fd = call.argument<Int>("fd")
        if (fd == null) {
            result.error("NO_FD", "fd is null", null)
            return
        }
        ioExecutor.execute {
            try {
                fds.remove(fd)?.close()
            } catch (_: Exception) {
            }
            mainHandler.post { result.success(null) }
        }
    }

    override fun onDestroy() {
        exportCancelled.set(true)
        VideoCutterHelper.closeAllSessions()
        for (pfd in fds.values) {
            try {
                pfd.close()
            } catch (_: Exception) {
            }
        }
        fds.clear()
        cutterThumbExecutor.shutdownNow()
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun queryDisplayName(uri: Uri): String {
        var name = "video"
        try {
            val cursor: Cursor? = contentResolver.query(uri, null, null, null, null)
            cursor?.use {
                val idx = it.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                if (idx >= 0 && it.moveToFirst()) {
                    name = it.getString(idx) ?: name
                }
            }
        } catch (_: Exception) {
            // best-effort; fall back to default name
        }
        return name
    }

    /// Enumerate every decoder available on this device, flagging whether it is
    /// backed by hardware (MediaCodec silicon) or pure software (e.g. dav1d).
    /// This is exactly what pro players (VLC, MX Player) query to tell the user
    /// which formats will play smoothly.
    private fun listDecoders(): List<Map<String, Any>> {
        val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        return list.codecInfos
            .filter { !it.isEncoder }
            .map { info ->
                val isHardware = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    info.isHardwareAccelerated
                } else {
                    // Below API 29 there is no isHardwareAccelerated(); use the
                    // well-known naming convention (OMX.google.* / c2.android.*
                    // are the software decoders shipped with Android).
                    !(info.name.startsWith("OMX.google.") || info.name.startsWith("c2.android."))
                }
                mapOf(
                    "name" to info.name,
                    "mimeTypes" to info.supportedTypes.toList(),
                    "isHardware" to isHardware,
                )
            }
    }

    /// Hand a downloaded APK to the system installer. On API 26+ package
    /// installs need the per-app grant; if it is missing, open the grant
    /// settings screen and fail honestly (the caller shows the error).
    private fun installApk(path: String, result: MethodChannel.Result) {
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("NO_FILE", "APK not found: $path", null)
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                )
                startActivity(settingsIntent)
                result.error(
                    "INSTALL_PERMISSION",
                    "Разрешите установку из неизвестных источников "
                        + "для этого приложения",
                    null,
                )
                return
            }
            val uri = FileProvider.getUriForFile(
                this, "$packageName.fileprovider", file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(
                    uri, "application/vnd.android.package-archive"
                )
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            result.success(null)
        } catch (e: Exception) {
            result.error("INSTALL_FAILED", e.message, null)
        }
    }

    private fun getScreenMetrics(): Map<String, Any> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windowManager.currentWindowMetrics.bounds
            val resDm = resources.displayMetrics
            return mapOf(
                "widthPx" to bounds.width(),
                "heightPx" to bounds.height(),
                "xdpi" to resDm.xdpi.toDouble(),
                "ydpi" to resDm.ydpi.toDouble(),
                "density" to resDm.density.toDouble(),
            )
        }
        val dm = DisplayMetrics()
        @Suppress("DEPRECATION")
        windowManager.defaultDisplay.getRealMetrics(dm)
        return mapOf(
            "widthPx" to dm.widthPixels,
            "heightPx" to dm.heightPixels,
            "xdpi" to dm.xdpi.toDouble(),
            "ydpi" to dm.ydpi.toDouble(),
            "density" to dm.density.toDouble(),
        )
    }

    companion object {
        private const val DECODERS_CHANNEL = "com.vrplayer/decoders"
        private const val PICKER_CHANNEL = "com.vrplayer/videopicker"
        private const val DISPLAY_CHANNEL = "com.vrplayer/display"
        private const val INSTALLER_CHANNEL = "com.vrplayer/installer"
        private const val LIBRARY_CHANNEL = "com.vrplayer/library"
        private const val CUTTER_CHANNEL = "com.vrplayer/cutter"
        private const val CUTTER_PROGRESS_CHANNEL = "com.vrplayer/cutter_progress"
        private const val PICK_REQUEST_CODE = 7351
        private const val TREE_PICK_REQUEST_CODE = 7352
        private const val PERMISSION_REQUEST_CODE = 7353
        private const val DELETE_REQUEST_CODE = 7354
        private const val DELETE_PERMISSION_REQUEST_CODE = 7355
        private const val CREATE_REQUEST_CODE = 7356
    }
}
