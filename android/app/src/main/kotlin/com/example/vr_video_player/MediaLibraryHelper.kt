package com.example.vr_video_player

import android.Manifest
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import java.util.Locale

internal object MediaLibraryHelper {
    private val videoExtensions = setOf(
        "mp4",
        "mkv",
        "webm",
        "avi",
        "mov",
        "m4v",
        "ts",
        "flv",
        "wmv",
        "3gp",
        "mpg",
        "mpeg",
    )

    fun hasVideoPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val mediaVideo = context.checkSelfPermission(Manifest.permission.READ_MEDIA_VIDEO) ==
                PackageManager.PERMISSION_GRANTED
            val legacyRead = context.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
            val partial = if (Build.VERSION.SDK_INT >= 34) {
                context.checkSelfPermission("android.permission.READ_MEDIA_VISUAL_USER_SELECTED") ==
                    PackageManager.PERMISSION_GRANTED
            } else {
                false
            }
            return mediaVideo || legacyRead || partial
        }
        return context.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED
    }

    fun listVideoFolders(contentResolver: ContentResolver): List<Map<String, Any>> {
        val collection = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        val projection = mutableListOf(
            MediaStore.Video.Media._ID,
            MediaStore.Video.Media.BUCKET_ID,
            MediaStore.Video.Media.BUCKET_DISPLAY_NAME,
            MediaStore.Video.Media.DATE_MODIFIED,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            projection.add(MediaStore.Video.Media.RELATIVE_PATH)
        } else {
            @Suppress("DEPRECATION")
            projection.add(MediaStore.Video.Media.DATA)
        }

        data class Acc(
            val id: String,
            val name: String,
            var subtitle: String,
            var count: Int,
            var latestModified: Long,
        )

        val buckets = LinkedHashMap<String, Acc>()
        contentResolver.query(
            collection,
            projection.toTypedArray(),
            null,
            null,
            "${MediaStore.Video.Media.DATE_MODIFIED} DESC",
        )?.use { cursor ->
            val bucketIdIdx = cursor.getColumnIndex(MediaStore.Video.Media.BUCKET_ID)
            val bucketNameIdx = cursor.getColumnIndex(MediaStore.Video.Media.BUCKET_DISPLAY_NAME)
            val dateIdx = cursor.getColumnIndex(MediaStore.Video.Media.DATE_MODIFIED)
            val relIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                cursor.getColumnIndex(MediaStore.Video.Media.RELATIVE_PATH)
            } else {
                @Suppress("DEPRECATION")
                cursor.getColumnIndex(MediaStore.Video.Media.DATA)
            }

            while (cursor.moveToNext()) {
                val rawBucketId = if (bucketIdIdx >= 0 && !cursor.isNull(bucketIdIdx)) {
                    cursor.getString(bucketIdIdx)
                } else {
                    null
                }
                val id = rawBucketId ?: "__default__"
                val rawName = if (bucketNameIdx >= 0 && !cursor.isNull(bucketNameIdx)) {
                    cursor.getString(bucketNameIdx)
                } else {
                    null
                }
                val name = rawName?.takeIf { it.isNotBlank() } ?: "Видео устройства"
                val dateMod = if (dateIdx >= 0 && !cursor.isNull(dateIdx)) {
                    cursor.getLong(dateIdx)
                } else {
                    0L
                }
                val rawPath = if (relIdx >= 0 && !cursor.isNull(relIdx)) {
                    cursor.getString(relIdx)
                } else {
                    ""
                }
                val subtitle = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    rawPath.trimEnd('/')
                } else {
                    val slash = rawPath.lastIndexOf('/')
                    if (slash > 0) rawPath.substring(0, slash) else ""
                }

                val existing = buckets[id]
                if (existing == null) {
                    buckets[id] = Acc(id, name, subtitle, 1, dateMod)
                } else {
                    existing.count += 1
                    if (dateMod > existing.latestModified) {
                        existing.latestModified = dateMod
                    }
                    if (existing.subtitle.isEmpty() && subtitle.isNotEmpty()) {
                        existing.subtitle = subtitle
                    }
                }
            }
        }

        return buckets.values.map {
            mapOf(
                "id" to it.id,
                "name" to it.name,
                "subtitle" to it.subtitle,
                "videoCount" to it.count,
                "latestModified" to it.latestModified,
            )
        }
    }

    fun listVideosInFolder(
        contentResolver: ContentResolver,
        folderId: String,
    ): List<Map<String, Any>> {
        val collection = MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        val projection = arrayOf(
            MediaStore.Video.Media._ID,
            MediaStore.Video.Media.DISPLAY_NAME,
            MediaStore.Video.Media.DURATION,
            MediaStore.Video.Media.SIZE,
        )

        val selection: String?
        val selectionArgs: Array<String>?
        when (folderId) {
            "__all__" -> {
                selection = null
                selectionArgs = null
            }
            "__default__" -> {
                selection = "${MediaStore.Video.Media.BUCKET_ID} IS NULL"
                selectionArgs = null
            }
            else -> {
                selection = "${MediaStore.Video.Media.BUCKET_ID} = ?"
                selectionArgs = arrayOf(folderId)
            }
        }

        val items = ArrayList<Map<String, Any>>()
        contentResolver.query(
            collection,
            projection,
            selection,
            selectionArgs,
            "${MediaStore.Video.Media.DISPLAY_NAME} COLLATE NOCASE ASC",
        )?.use { cursor ->
            val idIdx = cursor.getColumnIndex(MediaStore.Video.Media._ID)
            val nameIdx = cursor.getColumnIndex(MediaStore.Video.Media.DISPLAY_NAME)
            val durIdx = cursor.getColumnIndex(MediaStore.Video.Media.DURATION)
            val sizeIdx = cursor.getColumnIndex(MediaStore.Video.Media.SIZE)

            while (cursor.moveToNext()) {
                if (idIdx < 0 || cursor.isNull(idIdx)) continue
                val id = cursor.getLong(idIdx)
                val contentUri = ContentUris.withAppendedId(collection, id).toString()
                val name = if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                    cursor.getString(nameIdx) ?: "video_$id"
                } else {
                    "video_$id"
                }
                val durationMs = if (durIdx >= 0 && !cursor.isNull(durIdx)) {
                    cursor.getLong(durIdx)
                } else {
                    0L
                }
                val sizeBytes = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                    cursor.getLong(sizeIdx)
                } else {
                    0L
                }
                items.add(
                    mapOf(
                        "uri" to contentUri,
                        "name" to name,
                        "durationMs" to durationMs,
                        "sizeBytes" to sizeBytes,
                    )
                )
            }
        }
        return items
    }

    fun listSafChildren(
        contentResolver: ContentResolver,
        treeUriStr: String,
        documentId: String?,
    ): Map<String, List<Map<String, Any>>> {
        val treeUri = Uri.parse(treeUriStr)
        val targetDocId = documentId?.takeIf { it.isNotEmpty() }
            ?: DocumentsContract.getTreeDocumentId(treeUri)
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, targetDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
        )

        val folders = ArrayList<Map<String, Any>>()
        val videos = ArrayList<Map<String, Any>>()

        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val docIdIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)

            while (cursor.moveToNext()) {
                if (docIdIdx < 0 || cursor.isNull(docIdIdx)) continue
                val childDocId = cursor.getString(docIdIdx) ?: continue
                val name = if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                    cursor.getString(nameIdx) ?: childDocId
                } else {
                    childDocId
                }
                val mime = if (mimeIdx >= 0 && !cursor.isNull(mimeIdx)) {
                    cursor.getString(mimeIdx) ?: ""
                } else {
                    ""
                }
                val sizeBytes = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                    cursor.getLong(sizeIdx)
                } else {
                    0L
                }

                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    folders.add(
                        mapOf(
                            "id" to childDocId,
                            "name" to name,
                            "treeUri" to treeUriStr,
                            "documentId" to childDocId,
                        )
                    )
                } else if (mime.startsWith("video/") || hasVideoExtension(name)) {
                    val fileUri = DocumentsContract.buildDocumentUriUsingTree(
                        treeUri,
                        childDocId,
                    ).toString()
                    videos.add(
                        mapOf(
                            "uri" to fileUri,
                            "name" to name,
                            "durationMs" to 0L,
                            "sizeBytes" to sizeBytes,
                        )
                    )
                }
            }
        }

        folders.sortBy { (it["name"] as String).lowercase(Locale.getDefault()) }
        videos.sortBy { (it["name"] as String).lowercase(Locale.getDefault()) }

        return mapOf("folders" to folders, "videos" to videos)
    }

    private fun hasVideoExtension(name: String): Boolean {
        val dot = name.lastIndexOf('.')
        if (dot < 0 || dot >= name.length - 1) return false
        val ext = name.substring(dot + 1).lowercase(Locale.ROOT)
        return ext in videoExtensions
    }
}