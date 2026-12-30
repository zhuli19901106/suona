package app.suona.player

import android.Manifest
import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Size
import android.webkit.MimeTypeMap
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Android platform bridge (channel: suona/android):
 * - getInitialMedia / onIncomingMedia: resolve ACTION_VIEW / ACTION_SEND intents into local playable paths
 *   (content:// streams are copied to cache/incoming/<display-name>; mpv cannot open content URIs directly).
 * - saveImageToGallery: write edited image bytes to Pictures/Suona via MediaStore (API 29+).
 * - hasMediaPermissions / requestMediaPermissions / openAppSettings: READ_MEDIA_* (or legacy storage) flow.
 * - queryMedia: MediaStore listing for audio / video / image (metadata only, still content:// URIs).
 * - resolveMediaUri: copy a content:// item to cache/incoming with a reusable size check for playback.
 */
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private val io = Executors.newSingleThreadExecutor()
    private val thumbIo = Executors.newFixedThreadPool(2)
    @Volatile private var lastThumbPruneMs = 0L
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialMedia" -> io.execute {
                    val path = try {
                        val launched = intent
                        val resolved = if (launched != null) handleIntent(launched) else null
                        if (resolved != null) intent = Intent(Intent.ACTION_MAIN)
                        resolved
                    } catch (_: Exception) {
                        null
                    }
                    runOnUiThread { result.success(path) }
                }
                "saveImageToGallery" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val name = call.argument<String>("name") ?: "suona_edited.png"
                    val mime = call.argument<String>("mime") ?: "image/png"
                    if (bytes == null) {
                        result.error("bad_args", "missing bytes", null)
                    } else {
                        io.execute {
                            try {
                                val saved = saveImage(bytes, name, mime)
                                runOnUiThread {
                                    if (saved == null) result.error("save_failed", "无法写入相册", null)
                                    else result.success(saved)
                                }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("save_failed", e.message ?: "保存失败", null) }
                            }
                        }
                    }
                }
                "hasMediaPermissions" -> result.success(hasMediaPermissions())
                "requestMediaPermissions" -> requestMediaPermissions(result)
                "openAppSettings" -> {
                    try {
                        val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("settings_failed", e.message, null)
                    }
                }
                "queryMedia" -> {
                    val kind = call.argument<String>("type") ?: "audio"
                    val offset = (call.argument<Number>("offset")?.toInt() ?: 0).coerceAtLeast(0)
                    val limit = (call.argument<Number>("limit")?.toInt() ?: 80).coerceIn(1, 1000)
                    val folder = call.argument<String>("folder")
                    val search = call.argument<String>("search")?.trim()?.takeIf { it.isNotEmpty() }
                    val sortField = call.argument<String>("sortField")
                    val sortAsc = call.argument<Boolean>("sortAsc") ?: true
                    io.execute {
                        try {
                            val list = queryMedia(kind, offset, limit, folder, search, sortField, sortAsc)
                            runOnUiThread { result.success(list) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("query_failed", e.message ?: "查询媒体库失败", null) }
                        }
                    }
                }
                "queryMediaFolders" -> {
                    val kind = call.argument<String>("type") ?: "audio"
                    io.execute {
                        try {
                            val list = queryMediaFolders(kind)
                            runOnUiThread { result.success(list) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("query_failed", e.message ?: "查询媒体目录失败", null) }
                        }
                    }
                }
                "getAudioMode" -> {
                    val mode = try {
                        (getSystemService(AudioManager::class.java))?.mode ?: AudioManager.MODE_NORMAL
                    } catch (_: Exception) {
                        AudioManager.MODE_NORMAL
                    }
                    result.success(mode)
                }
                "getThumbnail" -> {
                    val uriText = call.argument<String>("uri")
                    val size = (call.argument<Number>("size")?.toInt() ?: 128).coerceIn(64, 256)
                    if (uriText == null) {
                        result.error("bad_args", "missing uri", null)
                    } else {
                        thumbIo.execute {
                            val path = try {
                                makeThumbnail(Uri.parse(uriText), size)
                            } catch (_: Exception) {
                                null
                            }
                            runOnUiThread { result.success(path) }
                        }
                    }
                }
                "getMediaFolder" -> {
                    val uriText = call.argument<String>("uri")
                    if (uriText == null) {
                        result.success(null)
                    } else {
                        io.execute {
                            val folder = queryFolderOf(Uri.parse(uriText))
                            runOnUiThread { result.success(folder) }
                        }
                    }
                }
                "resolveMediaUri" -> {
                    val uriText = call.argument<String>("uri")
                    val name = call.argument<String>("name")
                    val size = call.argument<Number>("size")?.toLong()
                    if (uriText == null) {
                        result.error("bad_args", "missing uri", null)
                    } else {
                        io.execute {
                            try {
                                val path = resolveToLocal(Uri.parse(uriText), name, size)
                                runOnUiThread {
                                    if (path == null) result.error("resolve_failed", "无法访问该文件", null)
                                    else result.success(path)
                                }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("resolve_failed", e.message ?: "无法访问该文件", null) }
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        io.execute {
            val path = try {
                handleIntent(intent)
            } catch (_: Exception) {
                null
            }
            if (path != null) {
                runOnUiThread { channel?.invokeMethod("onIncomingMedia", path) }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_MEDIA) {
            val pending = permissionResult
            permissionResult = null
            pending?.success(hasMediaPermissions())
        }
    }

    // ------------------------------------------------------------------ intents

    private fun handleIntent(intent: Intent): String? {
        return when (intent.action) {
            Intent.ACTION_VIEW -> intent.data?.let { resolveToLocal(it) }
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                val stream: Uri? = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                stream?.let { resolveToLocal(it) }
            }
            else -> null
        }
    }

    /**
     * Returns a local playable path for [uri].
     * - file:// -> path as-is
     * - content:// -> copied to cache/incoming/<safe display name>; if [expectedSize] is given and the cached
     *   file already has that exact length, the copy is reused (avoids recopying on every play).
     */
    private fun resolveToLocal(uri: Uri, preferredName: String? = null, expectedSize: Long? = null): String? {
        if (uri.scheme == "file") return uri.path
        return try {
            // 优先用 ContentResolver 的真实显示名（含扩展名）；preferredName 仅作兜底
            // （播放列表条目没有保存文件名，MediaItem.fileName 可能只是 content:// 末尾的数字 id）。
            var name = queryDisplayName(uri)?.takeIf { it.isNotBlank() }
                ?: preferredName?.takeIf { it.isNotBlank() }
                ?: ("incoming_" + System.currentTimeMillis())
            if (!name.contains('.')) {
                val ext = contentResolver.getType(uri)?.let { m ->
                    MimeTypeMap.getSingleton().getExtensionFromMimeType(m)
                }
                if (!ext.isNullOrEmpty()) name = "$name.$ext"
            }
            val safeName = name.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            val dir = File(cacheDir, "incoming").apply { mkdirs() }
            val out = File(dir, safeName)
            if (out.exists() && out.length() > 0 && expectedSize != null && out.length() == expectedSize) {
                return out.absolutePath
            }
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(out).use { output -> input.copyTo(output, 64 * 1024) }
            } ?: return null
            out.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun queryFolderOf(uri: Uri): String? {
        if (Build.VERSION.SDK_INT < 29) return null
        return try {
            contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns.RELATIVE_PATH),
                null,
                null,
                null
            )?.use { c ->
                if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        var name: String? = null
        try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) name = c.getString(idx)
                }
            }
        } catch (_: Exception) {
        }
        return name
    }

    // ------------------------------------------------------------------ thumbnails (lazy)

    private fun thumbKey(uri: String): String {
        val digest = MessageDigest.getInstance("SHA-1").digest(uri.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }
    }

    private fun loadThumbBitmap(uri: Uri, size: Int): Bitmap? {
        if (Build.VERSION.SDK_INT >= 29) {
            return contentResolver.loadThumbnail(uri, Size(size, size), null)
        }
        val mime = contentResolver.getType(uri) ?: ""
        if (mime.startsWith("video/")) {
            val mmr = MediaMetadataRetriever()
            return try {
                mmr.setDataSource(this, uri)
                mmr.getFrameAtTime(0)
            } catch (_: Exception) {
                null
            } finally {
                try { mmr.release() } catch (_: Exception) {}
            }
        }
        // 旧系统图片：先读边界再采样解码，避免把大图整张读进内存。
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (bounds.outWidth / sample > size * 2 && bounds.outHeight / sample > size * 2) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        return contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
    }

    private fun centerCropSquare(src: Bitmap, size: Int): Bitmap {
        val w = src.width
        val h = src.height
        if (w <= 0 || h <= 0) return src
        val side = minOf(w, h)
        val x = (w - side) / 2
        val y = (h - side) / 2
        val square = Bitmap.createBitmap(src, x, y, side, side)
        val scaled = Bitmap.createScaledBitmap(square, size, size, true)
        if (square !== src && square !== scaled) square.recycle()
        return scaled
    }

    private fun pruneThumbsIfNeeded(dir: File) {
        val now = System.currentTimeMillis()
        if (now - lastThumbPruneMs < 30_000L) return
        lastThumbPruneMs = now
        val files = dir.listFiles() ?: return
        if (files.size <= 1200) return
        val sorted = files.sortedBy { it.lastModified() }
        val removeCount = files.size - 800
        for (i in 0 until removeCount) {
            try { sorted[i].delete() } catch (_: Exception) {}
        }
    }

    /**
     * 惰性生成缩略图：只对 Dart 侧实际可见的条目调用；先查磁盘缓存，命中直接返回。
     * 文件保存在 cache/thumbs/<sha1>.jpg，容量超过约 1200 张时按最久未用清理到 800 张。
     */
    private fun makeThumbnail(uri: Uri, size: Int): String? {
        val dir = File(cacheDir, "thumbs").apply { mkdirs() }
        val file = File(dir, thumbKey(uri.toString()) + "-$size.jpg")
        if (file.exists() && file.length() > 0) {
            file.setLastModified(System.currentTimeMillis())
            return file.absolutePath
        }
        val source = loadThumbBitmap(uri, size) ?: return null
        val scaled = centerCropSquare(source, size)
        if (scaled !== source) source.recycle()
        return try {
            FileOutputStream(file).use { out ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 82, out)
            }
            pruneThumbsIfNeeded(dir)
            file.absolutePath
        } catch (_: Exception) {
            file.delete()
            null
        } finally {
            if (!scaled.isRecycled) scaled.recycle()
        }
    }

    // ------------------------------------------------------------------ gallery save

    private fun saveImage(bytes: ByteArray, name: String, mime: String): String? {
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, mime)
                put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Suona")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = contentResolver.insert(collection, values) ?: return null
            try {
                val stream = contentResolver.openOutputStream(uri) ?: throw IllegalStateException("openOutputStream failed")
                stream.use { it.write(bytes) }
                val done = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
                contentResolver.update(uri, done, null, null)
            } catch (e: Exception) {
                contentResolver.delete(uri, null, null)
                throw e
            }
            return uri.toString()
        }
        // API < 29: app-specific external pictures directory (no storage permission required).
        val dir = File(getExternalFilesDir(Environment.DIRECTORY_PICTURES), "Suona")
        if (!dir.exists()) dir.mkdirs()
        var out = File(dir, name)
        if (out.exists()) {
            val dot = name.lastIndexOf('.')
            val base = if (dot > 0) name.substring(0, dot) else name
            val ext = if (dot > 0) name.substring(dot) else ""
            var n = 2
            while (out.exists()) {
                out = File(dir, "${base}_$n$ext")
                n++
            }
        }
        FileOutputStream(out).use { it.write(bytes) }
        return out.absolutePath
    }

    // ------------------------------------------------------------------ media library (MediaStore)

    private fun hasMediaPermissions(): Boolean {
        if (Build.VERSION.SDK_INT < 23) return true
        if (Build.VERSION.SDK_INT >= 33) {
            val audio = checkSelfPermission(Manifest.permission.READ_MEDIA_AUDIO) == PackageManager.PERMISSION_GRANTED
            val visualSelected = Build.VERSION.SDK_INT >= 34 &&
                checkSelfPermission(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED) == PackageManager.PERMISSION_GRANTED
            val images = checkSelfPermission(Manifest.permission.READ_MEDIA_IMAGES) == PackageManager.PERMISSION_GRANTED || visualSelected
            val video = checkSelfPermission(Manifest.permission.READ_MEDIA_VIDEO) == PackageManager.PERMISSION_GRANTED || visualSelected
            return audio && images && video
        }
        return checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestMediaPermissions(result: MethodChannel.Result) {
        if (hasMediaPermissions()) {
            result.success(true)
            return
        }
        permissionResult?.success(false)
        permissionResult = result
        val perms = if (Build.VERSION.SDK_INT >= 33) arrayOf(
            Manifest.permission.READ_MEDIA_AUDIO,
            Manifest.permission.READ_MEDIA_VIDEO,
            Manifest.permission.READ_MEDIA_IMAGES
        ) else arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        requestPermissions(perms, REQ_MEDIA)
    }

    private fun mediaCollection(kind: String): Uri = when (kind) {
        "video" -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        "image" -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        else -> MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
    }

    private fun audioExcludeSelection(): String =
        "${MediaStore.Audio.AudioColumns.IS_RINGTONE} = 0 AND " +
            "${MediaStore.Audio.AudioColumns.IS_NOTIFICATION} = 0 AND " +
            "${MediaStore.Audio.AudioColumns.IS_ALARM} = 0"

    private fun combineSelection(a: String?, b: String): String =
        if (a.isNullOrEmpty()) b else "($a) AND $b"

    // 与 Dart 侧 media_classifier.dart 的支持扩展名列表保持一致；
    // 直接在 MediaStore 查询里过滤 KGM/NCM 等不支持或受加密保护的格式，
    // 保证分页、目录计数和列表都不包含它们。
    private fun supportedExtensions(kind: String): List<String> = when (kind) {
        "video" -> listOf(
            "mp4", "m4v", "mkv", "webm", "avi", "mov", "wmv", "flv", "f4v",
            "ts", "m2ts", "mpg", "mpeg", "mpe", "3gp", "3g2", "ogv", "rmvb",
            "rm", "vob", "asf"
        )
        "image" -> listOf(
            "jpg", "jpeg", "jpe", "png", "webp", "gif", "bmp", "dib", "ico",
            "tif", "tiff", "avif", "heic", "heif"
        )
        else -> listOf(
            "mp3", "flac", "aac", "m4a", "m4b", "alac", "wav", "ogg", "oga",
            "opus", "wma", "ape", "aiff", "aif", "aifc", "amr", "dsf", "dff"
        )
    }

    private fun extensionSelection(kind: String): String {
        val name = "LOWER(COALESCE(${MediaStore.MediaColumns.DISPLAY_NAME}, ''))"
        return "(" + supportedExtensions(kind).joinToString(" OR ") { "($name LIKE '%.$it')" } + ")"
    }

    private fun folderColumn(): String =
        if (Build.VERSION.SDK_INT >= 29) MediaStore.MediaColumns.RELATIVE_PATH
        else MediaStore.MediaColumns.DATA

    private fun folderDisplayName(path: String): String {
        val trimmed = path.trimEnd('/')
        if (trimmed.isEmpty()) return "根目录"
        val idx = trimmed.lastIndexOf('/')
        val name = if (idx >= 0) trimmed.substring(idx + 1) else trimmed
        return name.ifEmpty { "根目录" }
    }

    private fun folderKeyFromData(raw: String): String {
        if (raw.isEmpty()) return ""
        val root = Environment.getExternalStorageDirectory().absolutePath.trimEnd('/')
        val parent = File(raw).parent ?: ""
        val rel = if (parent.startsWith(root)) parent.substring(root.length).trimStart('/') else parent.trimStart('/')
        return if (rel.isEmpty()) "" else "$rel/"
    }

    private fun queryCursor(
        collection: Uri,
        projection: Array<String>,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String,
        limit: Int,
        offset: Int
    ): Cursor? {
        if (Build.VERSION.SDK_INT >= 30) {
            val args = Bundle().apply {
                if (selection != null) putString(ContentResolver.QUERY_ARG_SQL_SELECTION, selection)
                if (selectionArgs != null) putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, selectionArgs)
                putString(ContentResolver.QUERY_ARG_SQL_SORT_ORDER, sortOrder)
                putInt(ContentResolver.QUERY_ARG_LIMIT, limit)
                putInt(ContentResolver.QUERY_ARG_OFFSET, offset)
            }
            return contentResolver.query(collection, projection, args, null)
        }
        val order = "$sortOrder LIMIT $limit OFFSET $offset"
        return contentResolver.query(collection, projection, selection, selectionArgs, order)
    }

    private fun likePattern(raw: String): String {
        val escaped = raw.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
        return "%$escaped%"
    }

    private fun querySortOrder(
        kind: String,
        sortField: String?,
        sortAsc: Boolean
    ): String {
        val defaultOrder = if (kind == "audio") {
            "${MediaStore.MediaColumns.TITLE} COLLATE NOCASE ASC, ${MediaStore.MediaColumns._ID} ASC"
        } else {
            "${MediaStore.MediaColumns.DATE_ADDED} DESC, ${MediaStore.MediaColumns._ID} DESC"
        }
        if (sortField == null) return defaultOrder
        val dir = if (sortAsc) "ASC" else "DESC"
        val tieBreak = if (kind == "audio") {
            "${MediaStore.MediaColumns._ID} ASC"
        } else {
            "${MediaStore.MediaColumns._ID} DESC"
        }
        return when (sortField) {
            "name" -> "${MediaStore.MediaColumns.TITLE} COLLATE NOCASE $dir, $tieBreak"
            "addedAt" -> "${MediaStore.MediaColumns.DATE_ADDED} $dir, $tieBreak"
            "duration" -> "${MediaStore.Audio.AudioColumns.DURATION} $dir, $tieBreak"
            "size" -> "${MediaStore.MediaColumns.SIZE} $dir, $tieBreak"
            else -> defaultOrder
        }
    }

    private fun queryMedia(
        kind: String,
        offset: Int,
        limit: Int,
        folder: String?,
        search: String?,
        sortField: String? = null,
        sortAsc: Boolean = true
    ): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val hasBucket = Build.VERSION.SDK_INT >= 29
        val collection = mediaCollection(kind)
        val cols = ArrayList<String>()
        cols.add(MediaStore.MediaColumns._ID)
        cols.add(MediaStore.MediaColumns.DISPLAY_NAME)
        cols.add(MediaStore.MediaColumns.TITLE)
        cols.add(MediaStore.MediaColumns.SIZE)
        cols.add(MediaStore.MediaColumns.DATE_ADDED)
        cols.add(MediaStore.MediaColumns.DATE_MODIFIED)
        cols.add(MediaStore.MediaColumns.MIME_TYPE)
        when (kind) {
            "video" -> {
                cols.add(MediaStore.Video.VideoColumns.DURATION)
                cols.add(MediaStore.MediaColumns.WIDTH)
                cols.add(MediaStore.MediaColumns.HEIGHT)
                if (hasBucket) cols.add(MediaStore.Video.VideoColumns.BUCKET_DISPLAY_NAME)
            }
            "image" -> {
                cols.add(MediaStore.MediaColumns.WIDTH)
                cols.add(MediaStore.MediaColumns.HEIGHT)
                if (hasBucket) cols.add(MediaStore.Images.ImageColumns.BUCKET_DISPLAY_NAME)
            }
            else -> {
                cols.add(MediaStore.Audio.AudioColumns.ARTIST)
                cols.add(MediaStore.Audio.AudioColumns.ALBUM)
                cols.add(MediaStore.Audio.AudioColumns.DURATION)
            }
        }
        if (hasBucket) {
            cols.add(MediaStore.MediaColumns.RELATIVE_PATH)
        }
        val projection = cols.toTypedArray()
        var selection: String? = combineSelection(
            if (kind == "audio") audioExcludeSelection() else null,
            extensionSelection(kind)
        )
        val args = ArrayList<String>()
        if (folder != null) {
            if (hasBucket) {
                val cond = "COALESCE(${MediaStore.MediaColumns.RELATIVE_PATH}, '') = ?"
                selection = if (selection.isNullOrEmpty()) cond else "($selection) AND $cond"
                args.add(folder)
            } else {
                val root = Environment.getExternalStorageDirectory().absolutePath.trimEnd('/')
                val prefix = if (folder.isEmpty()) "$root/%" else "$root/$folder%"
                val cond = "${MediaStore.MediaColumns.DATA} LIKE ?"
                selection = if (selection.isNullOrEmpty()) cond else "($selection) AND $cond"
                args.add(prefix)
            }
        }
        if (search != null) {
            val pattern = likePattern(search)
            val cond = if (kind == "audio") {
                "(${MediaStore.MediaColumns.TITLE} LIKE ? ESCAPE '\\' OR " +
                    "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ? ESCAPE '\\' OR " +
                    "${MediaStore.Audio.AudioColumns.ARTIST} LIKE ? ESCAPE '\\' OR " +
                    "${MediaStore.Audio.AudioColumns.ALBUM} LIKE ? ESCAPE '\\')"
            } else {
                "(${MediaStore.MediaColumns.TITLE} LIKE ? ESCAPE '\\' OR " +
                    "${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ? ESCAPE '\\')"
            }
            selection = if (selection.isNullOrEmpty()) cond else "($selection) AND $cond"
            if (kind == "audio") {
                args.add(pattern)
                args.add(pattern)
                args.add(pattern)
                args.add(pattern)
            } else {
                args.add(pattern)
                args.add(pattern)
            }
        }
        val sortOrder = querySortOrder(kind, sortField, sortAsc)
        val selectionArgs = if (args.isEmpty()) null else args.toTypedArray()
        queryCursor(collection, projection, selection, selectionArgs, sortOrder, limit, offset)?.use { c ->
            while (c.moveToNext()) {
                val id = colLong(c, MediaStore.MediaColumns._ID) ?: continue
                val m = HashMap<String, Any?>()
                m["uri"] = ContentUris.withAppendedId(collection, id).toString()
                m["name"] = colString(c, MediaStore.MediaColumns.DISPLAY_NAME)
                m["title"] = colString(c, MediaStore.MediaColumns.TITLE)
                m["mime"] = colString(c, MediaStore.MediaColumns.MIME_TYPE)
                m["sizeBytes"] = colLong(c, MediaStore.MediaColumns.SIZE)
                m["dateAddedMs"] = (colLong(c, MediaStore.MediaColumns.DATE_ADDED) ?: 0L) * 1000L
                m["dateModifiedMs"] = (colLong(c, MediaStore.MediaColumns.DATE_MODIFIED) ?: 0L) * 1000L
                when (kind) {
                    "video" -> {
                        m["durationMs"] = colLong(c, MediaStore.Video.VideoColumns.DURATION)
                        m["width"] = colLong(c, MediaStore.MediaColumns.WIDTH)?.toInt()
                        m["height"] = colLong(c, MediaStore.MediaColumns.HEIGHT)?.toInt()
                        if (hasBucket) m["bucketName"] = colString(c, MediaStore.Video.VideoColumns.BUCKET_DISPLAY_NAME)
                    }
                    "image" -> {
                        m["width"] = colLong(c, MediaStore.MediaColumns.WIDTH)?.toInt()
                        m["height"] = colLong(c, MediaStore.MediaColumns.HEIGHT)?.toInt()
                        if (hasBucket) m["bucketName"] = colString(c, MediaStore.Images.ImageColumns.BUCKET_DISPLAY_NAME)
                    }
                    else -> {
                        m["artist"] = colString(c, MediaStore.Audio.AudioColumns.ARTIST)
                        m["album"] = colString(c, MediaStore.Audio.AudioColumns.ALBUM)
                        m["durationMs"] = colLong(c, MediaStore.Audio.AudioColumns.DURATION)
                    }
                }
                if (hasBucket) m["folder"] = colString(c, MediaStore.MediaColumns.RELATIVE_PATH) ?: ""
                out.add(m)
            }
        }
        return out
    }

    /**
     * 按目录聚合：只读单列目录路径并计数，不加载每条媒体的完整元数据，
     * 用于移动端“目录”视图的文件夹列表。
     */
    private fun queryMediaFolders(kind: String): List<Map<String, Any?>> {
        val collection = mediaCollection(kind)
        val folderCol = folderColumn()
        val selection = combineSelection(
            if (kind == "audio") audioExcludeSelection() else null,
            extensionSelection(kind)
        )
        val counts = HashMap<String, Int>()
        contentResolver.query(collection, arrayOf(folderCol), selection, null, null)?.use { c ->
            while (c.moveToNext()) {
                val raw = if (c.isNull(0)) "" else (c.getString(0) ?: "")
                val key = if (Build.VERSION.SDK_INT >= 29) raw else folderKeyFromData(raw)
                counts[key] = (counts[key] ?: 0) + 1
            }
        }
        return counts.entries
            .map { (path, count) ->
                val m = HashMap<String, Any?>()
                m["path"] = path
                m["name"] = folderDisplayName(path)
                m["count"] = count
                m
            }
            .sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it["name"] as String })
    }

    private fun colString(c: Cursor, name: String): String? {
        val idx = c.getColumnIndex(name)
        if (idx < 0 || c.isNull(idx)) return null
        return try {
            c.getString(idx)
        } catch (_: Exception) {
            null
        }
    }

    private fun colLong(c: Cursor, name: String): Long? {
        val idx = c.getColumnIndex(name)
        if (idx < 0 || c.isNull(idx)) return null
        return try {
            c.getLong(idx)
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        const val CHANNEL = "suona/android"
        private const val REQ_MEDIA = 47821
    }
}
