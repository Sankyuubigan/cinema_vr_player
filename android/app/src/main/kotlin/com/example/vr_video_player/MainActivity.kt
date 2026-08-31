package com.example.vr_video_player

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ConcurrentHashMap

class MainActivity : FlutterActivity() {
    private val fds = ConcurrentHashMap<Int, ParcelFileDescriptor>()
    private var pickerResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Device decoder enumeration (used by the "Кодеки" screen).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DECODERS_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "list") result.success(listDecoders())
                else result.notImplemented()
            }

        // Native SAF video picker that opens the file directly via a
        // content-URI file descriptor (fd://) — no cache copy (see Part 1).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PICKER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickVideo" -> {
                        pickerResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "video/*"
                        }
                        startActivityForResult(intent, PICK_REQUEST_CODE)
                    }
                    "openFd" -> openFd(call, result)
                    "closeFd" -> closeFd(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_REQUEST_CODE) return
        val result = pickerResult
        pickerResult = null
        if (result == null) return
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
            return
        }
        val uri = data.data
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(
                uri, Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
        } catch (_: Exception) {
            // Session grant from ACTION_OPEN_DOCUMENT is sufficient for playback.
        }
        result.success(mapOf("uri" to uri.toString(), "name" to queryDisplayName(uri)))
    }

    private fun openFd(call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri")
        if (uri == null) {
            result.error("NO_URI", "uri is null", null)
            return
        }
        try {
            val pfd = contentResolver.openFileDescriptor(Uri.parse(uri), "r")
            if (pfd == null) {
                result.error("NO_FD", "openFileDescriptor returned null", null)
                return
            }
            // Keep the descriptor alive for the whole playback session; the Dart
            // side calls closeFd() on exit. mpv reads directly from this fd.
            fds[pfd.fd] = pfd
            result.success("fd://${pfd.fd}")
        } catch (e: Exception) {
            result.error("OPEN_FD", e.message, null)
        }
    }

    private fun closeFd(call: MethodCall, result: MethodChannel.Result) {
        val fd = call.argument<Int>("fd")
        if (fd == null) {
            result.error("NO_FD", "fd is null", null)
            return
        }
        fds.remove(fd)?.close()
        result.success(null)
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

    companion object {
        private const val DECODERS_CHANNEL = "com.vrplayer/decoders"
        private const val PICKER_CHANNEL = "com.vrplayer/videopicker"
        private const val PICK_REQUEST_CODE = 7351
    }
}
