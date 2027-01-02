package com.viewall.view_all

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.graphics.pdf.PdfRenderer
import android.hardware.usb.UsbManager
import android.media.AudioAttributes
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.PlaybackParams
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.StatFs
import android.os.storage.StorageManager
import android.app.Activity
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterFragmentActivity(), TextToSpeech.OnInitListener {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ttsInitializing = false
    private var pendingSpeak: (() -> Unit)? = null
    private var channel: MethodChannel? = null
    private var intentChannel: MethodChannel? = null
    private var mediaChannel: MethodChannel? = null
    private var apkChannel: MethodChannel? = null
    private var filesChannel: MethodChannel? = null
    private var pdfProChannel: MethodChannel? = null
    private var pdfProEngine: PdfProEngine? = null
    private var archiveChannel: MethodChannel? = null
    private var archiveEngine: ArchiveEngine? = null
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingCameraPath: String? = null
    private val reqCameraScan = 9042
    private var pendingSafResult: MethodChannel.Result? = null
    private var pendingSafSrcPath: String? = null
    private val reqSystemSave = 9043
    private var pendingPickImageResult: MethodChannel.Result? = null
    private val reqPickImage = 9044
    private var pendingSafTreeResult: MethodChannel.Result? = null
    private val reqPickSafTree = 9045
    private var pendingSafTreeGrantResult: MethodChannel.Result? = null
    private val reqGrantSafTree = 9046
    private var initialIntentData: Map<String, Any>? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val thumbExecutor = Executors.newFixedThreadPool(3)
    private val scanExecutor = Executors.newSingleThreadExecutor()
    private val ioExecutor = Executors.newFixedThreadPool(2)
    private val mediaExecutor = Executors.newSingleThreadExecutor()
    private val pdfThumbLock = Any()
    private var speakSeq = 0L

    @Volatile private var mediaPlayer: MediaPlayer? = null
    @Volatile private var surfaceProducer: TextureRegistry.SurfaceProducer? = null
    private var currentIsVideo = false
    private var mediaReceiver: BroadcastReceiver? = null
    private var usbReceiver: BroadcastReceiver? = null
    private var receiversRegistered = false
    private val notifyVolumesRunnable = Runnable {
        filesChannel?.invokeMethod("onVolumesChanged", null)
    }

    private val knownExtensions = setOf(
        "pdf", "jpg", "jpeg", "png", "gif", "webp", "bmp", "tif", "tiff", "ico", "tga", "heic", "heif",
        "mp4", "mkv", "avi", "mov", "webm", "3gp",
        "mp3", "wav", "aac", "m4a", "ogg", "flac",
        "doc", "docx", "dotx", "xls", "xlsx", "xltx", "ppt", "pptx", "potx", "odt", "ods", "odp", "rtf", "tsv",
        "txt", "json", "xml", "md", "html", "htm", "css", "js", "dart", "csv", "log",
        "zip", "rar", "7z", "tar", "gz", "epub", "apk"
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viewall/tts")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    val lang = call.argument<String>("lang") ?: "en"
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                    speakText(text, lang, rate)
                    result.success(null)
                }
                "stop" -> {
                    speakSeq++
                    pendingSpeak = null
                    tts?.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        val ich = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viewall/intent")
        intentChannel = ich
        if (initialIntentData == null) {
            initialIntentData = handleIncomingIntent(intent)
        }
        ich.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeInitialIntent" -> {
                    val data = initialIntentData
                    initialIntentData = null
                    result.success(data)
                }
                else -> result.notImplemented()
            }
        }

        val mch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viewall/media")
        mediaChannel = mch
        mch.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    val path = call.argument<String>("path") ?: ""
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    openMedia(flutterEngine, path, isVideo, result)
                }
                "play" -> {
                    try {
                        mediaPlayer?.start()
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("PLAY_ERR", e.message, null)
                    }
                }
                "pause" -> {
                    try {
                        mediaPlayer?.pause()
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("PAUSE_ERR", e.message, null)
                    }
                }
                "seek" -> {
                    val ms = (call.argument<Int>("ms") ?: 0).coerceAtLeast(0).toLong()
                    val fast = call.argument<Boolean>("fast") ?: false
                    try {
                        val mp = mediaPlayer
                        if (mp != null) {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                mp.seekTo(
                                    ms,
                                    if (fast) MediaPlayer.SEEK_CLOSEST_SYNC else MediaPlayer.SEEK_CLOSEST
                                )
                            } else {
                                mp.seekTo(ms.toInt())
                            }
                        }
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("SEEK_ERR", e.message, null)
                    }
                }
                "speed" -> {
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat().coerceIn(0.25f, 3.0f)
                    try {
                        val mp = mediaPlayer
                        if (mp != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val wasPlaying = mp.isPlaying
                            val params = mp.playbackParams ?: PlaybackParams()
                            params.speed = rate
                            mp.playbackParams = params
                            if (!wasPlaying) mp.pause()
                        }
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("SPEED_ERR", e.message, null)
                    }
                }
                "loop" -> {
                    val loop = call.argument<Boolean>("loop") ?: false
                    try {
                        mediaPlayer?.isLooping = loop
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("LOOP_ERR", e.message, null)
                    }
                }
                "position" -> {
                    val mp = mediaPlayer
                    if (mp == null) {
                        result.success(mapOf("positionMs" to 0, "durationMs" to 0, "playing" to false))
                    } else {
                        try {
                            result.success(
                                mapOf(
                                    "positionMs" to mp.currentPosition,
                                    "durationMs" to mp.duration,
                                    "playing" to mp.isPlaying
                                )
                            )
                        } catch (_: Exception) {
                            result.success(mapOf("positionMs" to 0, "durationMs" to 0, "playing" to false))
                        }
                    }
                }
                "dispose" -> {
                    releaseMedia()
                    result.success(null)
                }
                "volume" -> {
                    val vol = (call.argument<Double>("volume") ?: 1.0).toFloat().coerceIn(0f, 1f)
                    try {
                        mediaPlayer?.setVolume(vol, vol)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("VOL_ERR", e.message, null)
                    }
                }
                "captureFrame" -> {
                    val path = call.argument<String>("path") ?: ""
                    val ms = call.argument<Int>("ms") ?: 0
                    captureVideoFrame(path, ms, result)
                }
                else -> result.notImplemented()
            }
        }

        val ach = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viewall/apk")
        apkChannel = ach
        ach.setMethodCallHandler { call, result ->
            when (call.method) {
                "inspect" -> {
                    val path = call.argument<String>("path") ?: ""
                    inspectApk(path, result)
                }
                "install" -> {
                    val path = call.argument<String>("path") ?: ""
                    installApk(path, result)
                }
                else -> result.notImplemented()
            }
        }

        val fch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viewall/files")
        filesChannel = fch
        fch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getThumbnail" -> {
                    val path = call.argument<String>("path") ?: ""
                    val kind = call.argument<String>("kind") ?: ""
                    val cacheKey = call.argument<String>("cacheKey") ?: ""
                    generateThumbnail(path, kind, cacheKey, result)
                }
                "openWith" -> {
                    val path = call.argument<String>("path") ?: ""
                    val title = call.argument<String>("title")
                    openWithExternal(path, title, result)
                }
                "mediaInfo" -> {
                    val path = call.argument<String>("path") ?: ""
                    readMediaInfo(path, result)
                }
                "storageInfo" -> {
                    val path = call.argument<String>("path")
                    readStorageInfo(path, result)
                }
                "listVolumes" -> {
                    result.success(listStorageVolumes())
                }
                "saveViaSystemPicker" -> {
                    val srcPath = call.argument<String>("srcPath") ?: ""
                    val suggestedName = call.argument<String>("suggestedName") ?: File(srcPath).name
                    val mimeType = call.argument<String>("mimeType")
                    launchSystemSavePicker(srcPath, suggestedName, mimeType, result)
                }
                "listMediaStoreFiles" -> {
                    val modifiedAfterSec = (call.argument<Number>("modifiedAfterSec"))?.toLong()
                    listMediaStoreFiles(modifiedAfterSec, result)
                }
                "pickVisualImage" -> {
                    launchPickVisualImage(result)
                }
                "pickSafFolderCopy" -> {
                    launchPickSafTree(result)
                }
                "decodeHeicToJpg" -> {
                    val path = call.argument<String>("path") ?: ""
                    val maxDim = call.argument<Int>("maxDim") ?: 2560
                    decodeHeicToJpg(path, maxDim, result)
                }
                // Full Folder Access / Android/data & SAF virtual FS bridge
                "getFullAccessStatus" -> {
                    ioExecutor.execute { getFullAccessStatus(result) }
                }
                "listAndroidDataTargets" -> {
                    val kind = call.argument<String>("kind") ?: "data"
                    ioExecutor.execute { listAndroidDataTargets(kind, result) }
                }
                "requestSafTreeForPath" -> {
                    val targetRelPath = call.argument<String>("targetRelPath") ?: ""
                    launchRequestSafTreeForPath(targetRelPath, result)
                }
                "openSystemDocumentsUi" -> {
                    val targetRelPath = call.argument<String>("targetRelPath") ?: "Android/data"
                    openSystemDocumentsUi(targetRelPath, result)
                }
                "listPersistedSafTrees" -> {
                    result.success(listPersistedSafTrees())
                }
                "releaseSafTree" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    releaseSafTree(treeUri, result)
                }
                "listSafChildren" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    val parentDocId = call.argument<String>("parentDocId")
                    ioExecutor.execute { listSafChildren(treeUri, parentDocId, result) }
                }
                "materializeSafDocument" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    val docId = call.argument<String>("docId") ?: ""
                    val displayName = call.argument<String>("displayName") ?: "file"
                    ioExecutor.execute { materializeSafDocument(treeUri, docId, displayName, result) }
                }
                "safCreateFolder" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    val parentDocId = call.argument<String>("parentDocId")
                    val name = call.argument<String>("name") ?: ""
                    ioExecutor.execute { safCreateFolder(treeUri, parentDocId, name, result) }
                }
                "safDeleteDocument" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    val docId = call.argument<String>("docId") ?: ""
                    ioExecutor.execute { safDeleteDocument(treeUri, docId, result) }
                }
                "safRenameDocument" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    val docId = call.argument<String>("docId") ?: ""
                    val newName = call.argument<String>("newName") ?: ""
                    ioExecutor.execute { safRenameDocument(treeUri, docId, newName, result) }
                }
                "safCopyToLocal" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    val docId = call.argument<String>("docId") ?: ""
                    val destPath = call.argument<String>("destPath") ?: ""
                    ioExecutor.execute { safCopyToLocal(treeUri, docId, destPath, result) }
                }
                "safUploadFromLocal" -> {
                    val treeUri = call.argument<String>("treeUri") ?: ""
                    val parentDocId = call.argument<String>("parentDocId")
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val mime = call.argument<String>("mime")
                    ioExecutor.execute { safUploadFromLocal(treeUri, parentDocId, sourcePath, mime, result) }
                }
                else -> result.notImplemented()
            }
        }

        val engine = PdfProEngine(this)
        pdfProEngine = engine
        val pch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viewall/pdf_pro")
        pdfProChannel = pch
        pch.setMethodCallHandler { call, result ->
            if (call.method == "captureCameraPhoto") {
                launchCameraCapture(result)
            } else if (!engine.handle(call, result)) {
                result.notImplemented()
            }
        }

        val arcCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.viewall/archive")
        archiveChannel = arcCh
        val arcEng = ArchiveEngine(this, arcCh)
        archiveEngine = arcEng
        arcCh.setMethodCallHandler { call, result ->
            if (!arcEng.handle(call, result)) {
                result.notImplemented()
            }
        }

        registerVolumeReceivers()
    }

    private fun launchCameraCapture(result: MethodChannel.Result) {
        if (pendingCameraResult != null) {
            result.error("BUSY", "Camera capture already active", null)
            return
        }
        try {
            val scanDir = File(cacheDir, "scans").apply { mkdirs() }
            val photoFile = File(scanDir, "scan_${System.currentTimeMillis()}.jpg")
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", photoFile)
            val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, uri)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            pendingCameraResult = result
            pendingCameraPath = photoFile.absolutePath
            @Suppress("DEPRECATION")
            startActivityForResult(intent, reqCameraScan)
        } catch (e: Exception) {
            pendingCameraResult = null
            pendingCameraPath = null
            result.error("CAMERA_ERR", e.message, null)
        }
    }

    private fun launchSystemSavePicker(
        srcPath: String,
        suggestedName: String,
        mimeType: String?,
        result: MethodChannel.Result
    ) {
        val srcFile = File(srcPath)
        if (srcPath.isBlank() || !srcFile.exists()) {
            result.error("NOT_FOUND", "Source file not found: $srcPath", null)
            return
        }
        if (pendingSafResult != null) {
            result.error("BUSY", "System save picker already active", null)
            return
        }
        try {
            val resolvedMime = mimeType?.takeIf { it.isNotBlank() }
                ?: mimeForExtension(srcFile.extension).takeIf { it.isNotBlank() }
                ?: "*/*"
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = resolvedMime
                putExtra(Intent.EXTRA_TITLE, suggestedName.ifBlank { srcFile.name })
            }
            pendingSafResult = result
            pendingSafSrcPath = srcFile.absolutePath
            @Suppress("DEPRECATION")
            startActivityForResult(intent, reqSystemSave)
        } catch (e: Exception) {
            pendingSafResult = null
            pendingSafSrcPath = null
            result.error("SAF_ERR", e.message, null)
        }
    }

    private fun listMediaStoreFiles(modifiedAfterSec: Long?, result: MethodChannel.Result) {
        scanExecutor.execute {
            val out = ArrayList<Map<String, Any>>()
            try {
                val uri = MediaStore.Files.getContentUri("external")
                val projection = arrayOf(
                    MediaStore.Files.FileColumns.DATA,
                    MediaStore.Files.FileColumns.SIZE,
                    MediaStore.Files.FileColumns.DATE_MODIFIED
                )
                val selection = if (modifiedAfterSec != null && modifiedAfterSec > 0L) {
                    "${MediaStore.Files.FileColumns.DATA} IS NOT NULL AND ${MediaStore.Files.FileColumns.SIZE} > 0 AND ${MediaStore.Files.FileColumns.DATE_MODIFIED} >= ?"
                } else {
                    "${MediaStore.Files.FileColumns.DATA} IS NOT NULL AND ${MediaStore.Files.FileColumns.SIZE} > 0"
                }
                val selArgs = if (modifiedAfterSec != null && modifiedAfterSec > 0L) {
                    arrayOf(modifiedAfterSec.toString())
                } else null
                contentResolver.query(uri, projection, selection, selArgs, null)?.use { cursor ->
                    val dataIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATA)
                    val sizeIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.SIZE)
                    val modIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATE_MODIFIED)
                    val seen = HashSet<String>(4096)
                    while (cursor.moveToNext() && out.size < 25000) {
                        if (dataIdx < 0) break
                        val path = cursor.getString(dataIdx) ?: continue
                        if (path.isBlank()) continue
                        val lower = path.lowercase(Locale.ROOT)
                        if (lower.contains("/android/data/") || lower.contains("/android/obb/")) continue
                        if (lower.contains("/.thumbnails/") || lower.contains("/.thumbs/") || lower.contains("/.shared/") ||
                            lower.contains("/.recentlydeleted/") || lower.contains("/.viewalltrash/")) continue
                        if (!seen.add(path)) continue
                        val f = File(path)
                        if (!f.exists()) continue
                        val sz = if (sizeIdx >= 0) cursor.getLong(sizeIdx) else 0L
                        val modSec = if (modIdx >= 0) cursor.getLong(modIdx) else 0L
                        out.add(
                            mapOf(
                                "path" to path,
                                "size" to if (sz > 0L) sz else f.length(),
                                "modifiedMs" to if (modSec > 0L) (modSec * 1000L) else f.lastModified()
                            )
                        )
                    }
                }
            } catch (_: Exception) {
            }
            mainHandler.post { result.success(out) }
        }
    }

    private fun launchPickVisualImage(result: MethodChannel.Result) {
        if (pendingPickImageResult != null) {
            result.error("BUSY", "Image picker already active", null)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
            pendingPickImageResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, reqPickImage)
        } catch (e: Exception) {
            pendingPickImageResult = null
            result.error("PICK_IMG_ERR", e.message, null)
        }
    }

    private fun launchPickSafTree(result: MethodChannel.Result) {
        if (pendingSafTreeResult != null) {
            result.error("BUSY", "Folder picker already active", null)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                )
            }
            pendingSafTreeResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, reqPickSafTree)
        } catch (e: Exception) {
            pendingSafTreeResult = null
            result.error("SAF_TREE_ERR", e.message, null)
        }
    }

    private fun resolveTreeDirPath(treeUri: Uri): String? {
        try {
            val docId = DocumentsContract.getTreeDocumentId(treeUri)
            val parts = docId.split(":", limit = 2)
            val volId = parts.getOrNull(0) ?: return null
            val rel = parts.getOrNull(1)?.trimStart('/') ?: ""
            val base = if (volId.equals("primary", ignoreCase = true)) {
                Environment.getExternalStorageDirectory().absolutePath
            } else {
                "/storage/$volId"
            }
            val candidate = if (rel.isEmpty()) base else "$base/$rel"
            return if (File(candidate).exists()) candidate else null
        } catch (_: Exception) {
            return null
        }
    }

    // ───────────────────────── Full Access / Android/data & SAF Virtual FS ─────────────────────────

    private fun canReadDirDirectly(path: String): Boolean {
        return try {
            val d = File(path)
            if (!d.exists() || !d.isDirectory) return false
            val list = d.list()
            list != null
        } catch (_: Exception) {
            false
        }
    }

    private fun getFullAccessStatus(result: MethodChannel.Result) {
        val allFiles = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            true
        }
        val base = Environment.getExternalStorageDirectory().absolutePath
        val dataReadable = canReadDirDirectly("$base/Android/data")
        val obbReadable = canReadDirDirectly("$base/Android/obb")
        val treesCount = try { contentResolver.persistedUriPermissions.size } catch (_: Exception) { 0 }
        mainHandler.post {
            result.success(
                mapOf(
                    "sdkInt" to Build.VERSION.SDK_INT,
                    "allFilesGranted" to allFiles,
                    "directAndroidDataReadable" to dataReadable,
                    "directAndroidObbReadable" to obbReadable,
                    "persistedTreesCount" to treesCount
                )
            )
        }
    }

    private fun listPersistedSafTrees(): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        try {
            for (perm in contentResolver.persistedUriPermissions) {
                val uriStr = perm.uri.toString()
                val docId = try { DocumentsContract.getTreeDocumentId(perm.uri) } catch (_: Exception) { "" }
                out.add(
                    mapOf(
                        "treeUri" to uriStr,
                        "docId" to docId,
                        "canRead" to perm.isReadPermission,
                        "canWrite" to perm.isWritePermission
                    )
                )
            }
        } catch (_: Exception) {}
        return out
    }

    private fun releaseSafTree(treeUriStr: String, result: MethodChannel.Result) {
        try {
            val uri = Uri.parse(treeUriStr)
            contentResolver.releasePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun drawableToBitmap(d: Drawable, size: Int = 64): Bitmap {
        if (d is BitmapDrawable && d.bitmap != null) {
            return Bitmap.createScaledBitmap(d.bitmap, size, size, true)
        }
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        d.setBounds(0, 0, size, size)
        d.draw(c)
        return bmp
    }

    private fun listAndroidDataTargets(kindRaw: String, result: MethodChannel.Result) {
        val kind = if (kindRaw == "obb") "obb" else "data"
        val base = Environment.getExternalStorageDirectory().absolutePath
        val iconCacheDir = File(cacheDir, "app_icons").apply { mkdirs() }
        val persistedMap = HashMap<String, String>()
        var rootTreeUri: String? = null
        val rootDocIdTarget = "primary:Android/$kind"
        try {
            for (perm in contentResolver.persistedUriPermissions) {
                if (!perm.isReadPermission) continue
                val docId = try { DocumentsContract.getTreeDocumentId(perm.uri) } catch (_: Exception) { continue }
                val normId = docId.trimEnd('/')
                persistedMap[normId] = perm.uri.toString()
                if (normId.equals(rootDocIdTarget, ignoreCase = true) || normId.equals("primary:Android", ignoreCase = true) || normId == "primary:") {
                    rootTreeUri = perm.uri.toString()
                }
            }
        } catch (_: Exception) {}

        val apps = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getInstalledApplications(PackageManager.ApplicationInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getInstalledApplications(0)
            }
        } catch (_: Exception) {
            emptyList()
        }

        val out = ArrayList<Map<String, Any>>()
        val directRootReadable = canReadDirDirectly("$base/Android/$kind")

        for (ai in apps) {
            val pkg = ai.packageName
            val relPath = "Android/$kind/$pkg"
            val absPath = "$base/$relPath"
            val isSys = (ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0 &&
                (ai.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) == 0
            val folderExists = File(absPath).exists()
            val mediaExists = File("$base/Android/media/$pkg").exists()
            val directReadable = folderExists && canReadDirDirectly(absPath)
            val specificTree = persistedMap["primary:$relPath"] ?: rootTreeUri
            val isGranted = directReadable || !specificTree.isNullOrBlank()

            // Show user apps, granted apps, apps with media/data dirs, or well-known messaging/file apps
            if (isSys && !folderExists && !mediaExists && specificTree.isNullOrBlank() &&
                !pkg.contains("whatsapp") && !pkg.contains("telegram") && !pkg.contains("facebook") &&
                !pkg.contains("instagram") && !pkg.contains("chrome") && !pkg.contains("sec.android")
            ) {
                continue
            }

            val label = try {
                packageManager.getApplicationLabel(ai).toString().ifBlank { pkg }
            } catch (_: Exception) {
                pkg
            }

            val iconFile = File(iconCacheDir, "${pkg.replace(Regex("[^a-zA-Z0-9._-]"), "_")}.png")
            val iconPath = if (iconFile.exists() && iconFile.length() > 0L) {
                iconFile.absolutePath
            } else {
                try {
                    val bmp = drawableToBitmap(packageManager.getApplicationIcon(ai), 64)
                    FileOutputStream(iconFile).use { fos ->
                        bmp.compress(Bitmap.CompressFormat.PNG, 88, fos)
                    }
                    bmp.recycle()
                    iconFile.absolutePath
                } catch (_: Exception) {
                    ""
                }
            }

            out.add(
                mapOf(
                    "packageName" to pkg,
                    "label" to label,
                    "iconPath" to iconPath,
                    "targetRelPath" to relPath,
                    "absPath" to absPath,
                    "folderExists" to folderExists,
                    "directReadable" to directReadable,
                    "safTreeUri" to (specificTree ?: ""),
                    "isGranted" to isGranted,
                    "isSystemApp" to isSys,
                    "rootTreeReadable" to (directRootReadable || !rootTreeUri.isNullOrBlank())
                )
            )
        }

        out.sortWith(
            compareByDescending<Map<String, Any>> { it["isGranted"] == true }
                .thenByDescending { it["isSystemApp"] == false }
                .thenBy { ((it["label"] as? String) ?: "").lowercase(Locale.ROOT) }
        )

        mainHandler.post { result.success(out) }
    }

    private fun launchRequestSafTreeForPath(targetRelPath: String, result: MethodChannel.Result) {
        if (pendingSafTreeGrantResult != null) {
            result.error("BUSY", "SAF permission picker already open", null)
            return
        }
        try {
            val clean = targetRelPath.trim('/').replace('\\', '/')
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && clean.isNotEmpty()) {
                    val initUri = DocumentsContract.buildDocumentUri(
                        "com.android.externalstorage.documents",
                        "primary:$clean"
                    )
                    putExtra(DocumentsContract.EXTRA_INITIAL_URI, initUri)
                }
            }
            pendingSafTreeGrantResult = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, reqGrantSafTree)
        } catch (e: Exception) {
            pendingSafTreeGrantResult = null
            result.error("SAF_GRANT_ERR", e.message, null)
        }
    }

    private fun openSystemDocumentsUi(targetRelPath: String, result: MethodChannel.Result) {
        val clean = targetRelPath.trim('/').ifEmpty { "Android/data" }
        val docUri = DocumentsContract.buildDocumentUri(
            "com.android.externalstorage.documents",
            "primary:$clean"
        )
        for (pkg in listOf("com.google.android.documentsui", "com.android.documentsui")) {
            try {
                val i = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(docUri, "vnd.android.document/directory")
                    setPackage(pkg)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(i)
                result.success(true)
                return
            } catch (_: Exception) {}
        }
        try {
            val i = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    putExtra(DocumentsContract.EXTRA_INITIAL_URI, docUri)
                }
            }
            startActivity(i)
            result.success(true)
        } catch (e: Exception) {
            result.error("DOCS_UI_ERR", e.message, null)
        }
    }

    private fun listSafChildren(treeUriStr: String, parentDocIdRaw: String?, result: MethodChannel.Result) {
        try {
            val treeUri = Uri.parse(treeUriStr)
            val parentDocId = if (!parentDocIdRaw.isNullOrBlank()) parentDocIdRaw else DocumentsContract.getTreeDocumentId(treeUri)
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
            val proj = arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
                DocumentsContract.Document.COLUMN_SIZE,
                DocumentsContract.Document.COLUMN_LAST_MODIFIED
            )
            val out = ArrayList<Map<String, Any>>()
            contentResolver.query(childrenUri, proj, null, null, null)?.use { c ->
                val idIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                val sizeIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                val modIdx = c.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                while (c.moveToNext()) {
                    val docId = if (idIdx >= 0) c.getString(idIdx) ?: continue else continue
                    val name = if (nameIdx >= 0) c.getString(nameIdx) ?: docId else docId
                    val mime = if (mimeIdx >= 0) c.getString(mimeIdx) ?: "" else ""
                    val sz = if (sizeIdx >= 0 && !c.isNull(sizeIdx)) c.getLong(sizeIdx) else 0L
                    val mod = if (modIdx >= 0 && !c.isNull(modIdx)) c.getLong(modIdx) else 0L
                    out.add(
                        mapOf(
                            "docId" to docId,
                            "name" to name,
                            "mime" to mime,
                            "isDir" to (mime == DocumentsContract.Document.MIME_TYPE_DIR),
                            "size" to sz,
                            "modifiedMs" to mod
                        )
                    )
                }
            }
            mainHandler.post { result.success(out) }
        } catch (e: Exception) {
            mainHandler.post { result.error("SAF_LIST_ERR", e.message, null) }
        }
    }

    private fun sha1Short(s: String): String {
        return MessageDigest.getInstance("SHA-1").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }.take(14)
    }

    private fun materializeSafDocument(
        treeUriStr: String,
        docId: String,
        displayName: String,
        result: MethodChannel.Result
    ) {
        try {
            val treeUri = Uri.parse(treeUriStr)
            val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
            val safeName = displayName.replace(Regex("[/\\\\:*?\"<>|]"), "_").ifBlank { "file" }
            val dir = File(cacheDir, "saf_live/${sha1Short("$treeUriStr|$docId")}").apply { mkdirs() }
            val outFile = File(dir, safeName)

            var remoteMod = 0L
            var remoteSize = -1L
            try {
                contentResolver.query(
                    docUri,
                    arrayOf(DocumentsContract.Document.COLUMN_SIZE, DocumentsContract.Document.COLUMN_LAST_MODIFIED),
                    null,
                    null,
                    null
                )?.use { c ->
                    if (c.moveToFirst()) {
                        if (!c.isNull(0)) remoteSize = c.getLong(0)
                        if (!c.isNull(1)) remoteMod = c.getLong(1)
                    }
                }
            } catch (_: Exception) {}

            if (outFile.exists() && outFile.length() > 0L &&
                (remoteSize < 0L || outFile.length() == remoteSize) &&
                (remoteMod <= 0L || outFile.lastModified() >= remoteMod)
            ) {
                mainHandler.post { result.success(outFile.absolutePath) }
                return
            }

            contentResolver.openInputStream(docUri)?.use { inp ->
                FileOutputStream(outFile).use { fos ->
                    val buf = ByteArray(128 * 1024)
                    while (true) {
                        val r = inp.read(buf)
                        if (r <= 0) break
                        fos.write(buf, 0, r)
                    }
                    fos.flush()
                }
            } ?: throw IllegalStateException("Cannot open SAF input stream")
            mainHandler.post { result.success(outFile.absolutePath) }
        } catch (e: Exception) {
            mainHandler.post { result.error("SAF_MAT_ERR", e.message, null) }
        }
    }

    private fun safCreateFolder(treeUriStr: String, parentDocIdRaw: String?, name: String, result: MethodChannel.Result) {
        try {
            val treeUri = Uri.parse(treeUriStr)
            val parentDocId = if (!parentDocIdRaw.isNullOrBlank()) parentDocIdRaw else DocumentsContract.getTreeDocumentId(treeUri)
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)
            val created = DocumentsContract.createDocument(contentResolver, parentUri, DocumentsContract.Document.MIME_TYPE_DIR, name)
            mainHandler.post { result.success(created != null) }
        } catch (e: Exception) {
            mainHandler.post { result.error("SAF_MKDIR_ERR", e.message, null) }
        }
    }

    private fun safDeleteDocument(treeUriStr: String, docId: String, result: MethodChannel.Result) {
        try {
            val docUri = DocumentsContract.buildDocumentUriUsingTree(Uri.parse(treeUriStr), docId)
            val ok = DocumentsContract.deleteDocument(contentResolver, docUri)
            mainHandler.post { result.success(ok) }
        } catch (e: Exception) {
            mainHandler.post { result.error("SAF_DEL_ERR", e.message, null) }
        }
    }

    private fun safRenameDocument(treeUriStr: String, docId: String, newName: String, result: MethodChannel.Result) {
        try {
            val docUri = DocumentsContract.buildDocumentUriUsingTree(Uri.parse(treeUriStr), docId)
            val renamed = DocumentsContract.renameDocument(contentResolver, docUri, newName)
            mainHandler.post { result.success(renamed != null) }
        } catch (e: Exception) {
            mainHandler.post { result.error("SAF_REN_ERR", e.message, null) }
        }
    }

    private fun safCopyToLocal(treeUriStr: String, docId: String, destPath: String, result: MethodChannel.Result) {
        try {
            val docUri = DocumentsContract.buildDocumentUriUsingTree(Uri.parse(treeUriStr), docId)
            val dest = File(destPath)
            dest.parentFile?.mkdirs()
            contentResolver.openInputStream(docUri)?.use { inp ->
                FileOutputStream(dest).use { fos ->
                    val buf = ByteArray(128 * 1024)
                    while (true) {
                        val r = inp.read(buf)
                        if (r <= 0) break
                        fos.write(buf, 0, r)
                    }
                    fos.flush()
                }
            } ?: throw IllegalStateException("Cannot read SAF source")
            mainHandler.post { result.success(dest.absolutePath) }
        } catch (e: Exception) {
            mainHandler.post { result.error("SAF_COPY_LOCAL_ERR", e.message, null) }
        }
    }

    private fun safUploadFromLocal(
        treeUriStr: String,
        parentDocIdRaw: String?,
        sourcePath: String,
        mimeRaw: String?,
        result: MethodChannel.Result
    ) {
        try {
            val src = File(sourcePath)
            if (!src.exists()) throw IllegalStateException("Local file missing")
            val treeUri = Uri.parse(treeUriStr)
            val parentDocId = if (!parentDocIdRaw.isNullOrBlank()) parentDocIdRaw else DocumentsContract.getTreeDocumentId(treeUri)
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, parentDocId)
            val mime = mimeRaw?.takeIf { it.isNotBlank() } ?: mimeForExtension(src.extension).ifBlank { "application/octet-stream" }
            val created = DocumentsContract.createDocument(contentResolver, parentUri, mime, src.name)
                ?: throw IllegalStateException("Could not create document in SAF folder")
            contentResolver.openOutputStream(created)?.use { out ->
                src.inputStream().use { inp ->
                    val buf = ByteArray(128 * 1024)
                    while (true) {
                        val r = inp.read(buf)
                        if (r <= 0) break
                        out.write(buf, 0, r)
                    }
                    out.flush()
                }
            } ?: throw IllegalStateException("Cannot write to SAF document")
            mainHandler.post { result.success(true) }
        } catch (e: Exception) {
            mainHandler.post { result.error("SAF_UPLOAD_ERR", e.message, null) }
        }
    }

    private fun captureVideoFrame(path: String, ms: Int, result: MethodChannel.Result) {
        if (path.isBlank() || !File(path).exists()) {
            result.error("NOT_FOUND", "Video file not found", null)
            return
        }
        thumbExecutor.execute {
            val mmr = MediaMetadataRetriever()
            try {
                mmr.setDataSource(path)
                val bmp = mmr.getFrameAtTime(ms.coerceAtLeast(0).toLong() * 1000L, MediaMetadataRetriever.OPTION_CLOSEST)
                    ?: throw IllegalStateException("Could not decode frame")
                val framesDir = File(cacheDir, "frames").apply { mkdirs() }
                val outFile = File(framesDir, "frame_${System.currentTimeMillis()}.jpg")
                FileOutputStream(outFile).use { fos ->
                    bmp.compress(Bitmap.CompressFormat.JPEG, 92, fos)
                    fos.flush()
                }
                bmp.recycle()
                mainHandler.post { result.success(outFile.absolutePath) }
            } catch (e: Exception) {
                mainHandler.post { result.error("FRAME_ERR", e.message, null) }
            } finally {
                try { mmr.release() } catch (_: Exception) {}
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == reqCameraScan) {
            val res = pendingCameraResult
            val pth = pendingCameraPath
            pendingCameraResult = null
            pendingCameraPath = null
            if (res != null) {
                val f = pth?.let { File(it) }
                if (resultCode == Activity.RESULT_OK && f != null && f.exists() && f.length() > 0L) {
                    res.success(f.absolutePath)
                } else {
                    try { f?.delete() } catch (_: Exception) {}
                    res.success(null)
                }
            }
        } else if (requestCode == reqSystemSave) {
            val res = pendingSafResult
            val srcPath = pendingSafSrcPath
            pendingSafResult = null
            pendingSafSrcPath = null
            val uri = data?.data
            if (res != null) {
                if (resultCode == Activity.RESULT_OK && uri != null && !srcPath.isNullOrBlank()) {
                    thumbExecutor.execute {
                        try {
                            val srcFile = File(srcPath)
                            contentResolver.openOutputStream(uri)?.use { output ->
                                srcFile.inputStream().use { input ->
                                    val buf = ByteArray(256 * 1024)
                                    while (true) {
                                        val read = input.read(buf)
                                        if (read <= 0) break
                                        output.write(buf, 0, read)
                                    }
                                    output.flush()
                                }
                            } ?: throw IllegalStateException("Cannot open destination stream")
                            mainHandler.post { res.success(uri.toString()) }
                        } catch (e: Exception) {
                            mainHandler.post { res.error("SAF_COPY_ERR", e.message, null) }
                        }
                    }
                } else {
                    res.success(null)
                }
            }
        } else if (requestCode == reqPickImage) {
            val res = pendingPickImageResult
            pendingPickImageResult = null
            val uri = data?.data
            if (res != null) {
                if (resultCode == Activity.RESULT_OK && uri != null) {
                    thumbExecutor.execute {
                        try {
                            val dir = File(cacheDir, "picked_images").apply { mkdirs() }
                            val ext = extensionForMime(contentResolver.getType(uri) ?: "image/jpeg").ifBlank { "jpg" }
                            val outFile = File(dir, "img_${System.currentTimeMillis()}.$ext")
                            contentResolver.openInputStream(uri)?.use { input ->
                                FileOutputStream(outFile).use { output ->
                                    val buf = ByteArray(128 * 1024)
                                    while (true) {
                                        val read = input.read(buf)
                                        if (read <= 0) break
                                        output.write(buf, 0, read)
                                    }
                                    output.flush()
                                }
                            } ?: throw IllegalStateException("Cannot read image")
                            mainHandler.post { res.success(outFile.absolutePath) }
                        } catch (e: Exception) {
                            mainHandler.post { res.error("PICK_IMG_COPY_ERR", e.message, null) }
                        }
                    }
                } else {
                    res.success(null)
                }
            }
        } else if (requestCode == reqPickSafTree) {
            val res = pendingSafTreeResult
            pendingSafTreeResult = null
            val uri = data?.data
            if (res != null) {
                if (resultCode == Activity.RESULT_OK && uri != null) {
                    try {
                        val takeFlags = (data.flags) and (
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                            )
                        contentResolver.takePersistableUriPermission(
                            uri,
                            if (takeFlags != 0) takeFlags else Intent.FLAG_GRANT_READ_URI_PERMISSION
                        )
                    } catch (_: Exception) {}
                    res.success(resolveTreeDirPath(uri))
                } else {
                    res.success(null)
                }
            }
        } else if (requestCode == reqGrantSafTree) {
            val res = pendingSafTreeGrantResult
            pendingSafTreeGrantResult = null
            val uri = data?.data
            if (res != null) {
                if (resultCode == Activity.RESULT_OK && uri != null) {
                    try {
                        val takeFlags = (data.flags) and (
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                            )
                        contentResolver.takePersistableUriPermission(
                            uri,
                            if (takeFlags != 0) takeFlags else Intent.FLAG_GRANT_READ_URI_PERMISSION
                        )
                    } catch (_: Exception) {}
                    val docId = try { DocumentsContract.getTreeDocumentId(uri) } catch (_: Exception) { "" }
                    res.success(mapOf("treeUri" to uri.toString(), "docId" to docId))
                } else {
                    res.success(null)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val data = handleIncomingIntent(intent) ?: return
        val ich = intentChannel
        if (ich != null) {
            mainHandler.post { ich.invokeMethod("onOpenFile", data) }
        } else {
            initialIntentData = data
        }
    }

    private fun extractUriFromIntent(intent: Intent): Uri? {
        return when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                val streamUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                streamUri ?: intent.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.uri
            }
            else -> null
        }
    }

    private fun extensionForMime(mime: String): String {
        val m = mime.lowercase(Locale.ROOT).substringBefore(';').trim()
        val mapped = when (m) {
            "application/pdf" -> "pdf"
            "application/msword" -> "doc"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
            "application/vnd.ms-excel" -> "xls"
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" -> "xlsx"
            "application/vnd.ms-powerpoint" -> "ppt"
            "application/vnd.openxmlformats-officedocument.presentationml.presentation" -> "pptx"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.template" -> "dotx"
            "application/vnd.openxmlformats-officedocument.spreadsheetml.template" -> "xltx"
            "application/vnd.openxmlformats-officedocument.presentationml.template" -> "potx"
            "application/vnd.oasis.opendocument.text" -> "odt"
            "application/vnd.oasis.opendocument.spreadsheet" -> "ods"
            "application/vnd.oasis.opendocument.presentation" -> "odp"
            "application/rtf", "text/rtf" -> "rtf"
            "text/tab-separated-values" -> "tsv"
            "application/json" -> "json"
            "application/xml", "text/xml" -> "xml"
            "application/javascript", "application/x-javascript", "text/javascript" -> "js"
            "text/css" -> "css"
            "text/html" -> "html"
            "text/csv", "application/csv" -> "csv"
            "text/markdown" -> "md"
            "text/plain" -> "txt"
            "application/zip", "application/x-zip-compressed" -> "zip"
            "application/x-rar-compressed", "application/vnd.rar" -> "rar"
            "application/x-7z-compressed" -> "7z"
            "application/x-tar" -> "tar"
            "application/gzip", "application/x-gzip" -> "gz"
            "application/epub+zip" -> "epub"
            "application/vnd.android.package-archive" -> "apk"
            "image/png" -> "png"
            "image/jpeg", "image/jpg" -> "jpg"
            "image/webp" -> "webp"
            "image/gif" -> "gif"
            "image/bmp" -> "bmp"
            "image/tiff" -> "tiff"
            "image/heic", "image/heic-sequence" -> "heic"
            "image/heif", "image/heif-sequence" -> "heif"
            "image/x-icon", "image/vnd.microsoft.icon" -> "ico"
            "video/x-matroska" -> "mkv"
            "video/webm" -> "webm"
            "video/3gpp" -> "3gp"
            "video/x-msvideo" -> "avi"
            "video/quicktime" -> "mov"
            "audio/mpeg" -> "mp3"
            "audio/wav", "audio/x-wav" -> "wav"
            "audio/ogg" -> "ogg"
            "audio/flac" -> "flac"
            "audio/mp4", "audio/x-m4a" -> "m4a"
            "audio/aac" -> "aac"
            else -> ""
        }
        if (mapped.isNotEmpty()) return mapped
        val fromSystem = MimeTypeMap.getSingleton().getExtensionFromMimeType(m)
        if (!fromSystem.isNullOrBlank()) return fromSystem.lowercase(Locale.ROOT)
        return when {
            m.startsWith("image/") -> "jpg"
            m.startsWith("video/") -> "mp4"
            m.startsWith("audio/") -> "mp3"
            m.startsWith("text/") -> "txt"
            else -> ""
        }
    }

    private fun handleIncomingIntent(intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        val uri = extractUriFromIntent(intent) ?: return null
        val mime = (intent.type?.takeIf { it.isNotBlank() && it != "*/*" }
            ?: try { contentResolver.getType(uri) } catch (_: Exception) { null }
            ?: "").lowercase(Locale.ROOT)

        return try {
            when (uri.scheme?.lowercase(Locale.ROOT)) {
                "file" -> {
                    val path = uri.path ?: return null
                    val f = File(path)
                    mapOf("path" to path, "viewOnly" to (!f.canWrite()), "mime" to mime)
                }
                "content" -> {
                    var displayName = ""
                    try {
                        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                            if (c.moveToFirst()) {
                                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                if (idx >= 0) displayName = c.getString(idx) ?: ""
                            }
                        }
                    } catch (_: Exception) {}

                    if (displayName.isBlank()) {
                        val lastSeg = uri.lastPathSegment?.substringAfterLast('/') ?: ""
                        if (lastSeg.contains('.')) displayName = lastSeg
                    }

                    var safeName = displayName.replace(Regex("[/\\\\:*?\"<>|]"), "_").trim()
                    val currentExt = safeName.substringAfterLast('.', "").lowercase(Locale.ROOT)
                    if (safeName.isBlank()) {
                        val ext = extensionForMime(mime)
                        val suffix = if (ext.isNotEmpty()) ".$ext" else ""
                        safeName = "file_${System.currentTimeMillis()}$suffix"
                    } else if (currentExt.isEmpty()) {
                        val ext = extensionForMime(mime)
                        if (ext.isNotEmpty()) safeName = "$safeName.$ext"
                    }

                    val dir = File(cacheDir, "incoming").apply { mkdirs() }
                    val outFile = File(dir, safeName)
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(outFile).use { output ->
                            input.copyTo(output)
                        }
                    } ?: return null

                    mapOf("path" to outFile.absolutePath, "viewOnly" to true, "mime" to mime)
                }
                else -> null
            }
        } catch (_: Exception) {
            null
        }
    }

    // ───────────────────────── Native Video/Audio MediaPlayer ─────────────────────────

    private fun releaseMedia() {
        val oldMp = mediaPlayer
        mediaPlayer = null
        val oldProd = surfaceProducer
        surfaceProducer = null
        currentIsVideo = false
        if (oldProd != null) {
            try {
                oldProd.setCallback(null)
                oldProd.release()
            } catch (_: Exception) {}
        }
        if (oldMp != null) {
            mediaExecutor.execute {
                try { oldMp.stop() } catch (_: Exception) {}
                try { oldMp.reset() } catch (_: Exception) {}
                try { oldMp.release() } catch (_: Exception) {}
            }
        }
    }

    private fun openMedia(
        flutterEngine: FlutterEngine,
        path: String,
        isVideo: Boolean,
        result: MethodChannel.Result
    ) {
        releaseMedia()
        if (path.isBlank() || !File(path).exists()) {
            result.error("NOT_FOUND", "File not found: $path", null)
            return
        }
        val replied = AtomicBoolean(false)
        val prod: TextureRegistry.SurfaceProducer? = if (isVideo) {
            try {
                flutterEngine.renderer.createSurfaceProducer()
            } catch (e: Exception) {
                result.error("SURFACE_ERR", e.message, null)
                return
            }
        } else null
        surfaceProducer = prod
        currentIsVideo = isVideo
        val surface = prod?.surface
        if (prod != null) {
            prod.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                override fun onSurfaceAvailable() {
                    try {
                        mediaPlayer?.setSurface(prod.surface)
                    } catch (_: Exception) {}
                }

                override fun onSurfaceCleanup() {
                    try {
                        mediaPlayer?.setSurface(null)
                    } catch (_: Exception) {}
                }
            })
        }

        mediaExecutor.execute {
            try {
                val mp = MediaPlayer()
                mediaPlayer = mp
                mp.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(if (isVideo) AudioAttributes.CONTENT_TYPE_MOVIE else AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                if (isVideo && surface != null) {
                    mp.setSurface(surface)
                    mp.setOnVideoSizeChangedListener { _, w, h ->
                        if (w > 0 && h > 0) {
                            mainHandler.post {
                                try {
                                    if (surfaceProducer === prod) prod?.setSize(w, h)
                                } catch (_: Exception) {}
                                mediaChannel?.invokeMethod("onSize", mapOf("width" to w, "height" to h))
                            }
                        }
                    }
                }
                mp.setOnPreparedListener { player ->
                    if (mediaPlayer !== player) return@setOnPreparedListener
                    val w = if (isVideo) player.videoWidth else 0
                    val h = if (isVideo) player.videoHeight else 0
                    try { player.start() } catch (_: Exception) {}
                    if (replied.compareAndSet(false, true)) {
                        mainHandler.post {
                            if (isVideo && w > 0 && h > 0 && surfaceProducer === prod) {
                                try { prod?.setSize(w, h) } catch (_: Exception) {}
                            }
                            result.success(
                                mapOf(
                                    "textureId" to (prod?.id() ?: -1L),
                                    "durationMs" to player.duration,
                                    "width" to w,
                                    "height" to h
                                )
                            )
                        }
                    }
                }
                mp.setOnCompletionListener {
                    mainHandler.post { mediaChannel?.invokeMethod("onComplete", null) }
                }
                mp.setOnErrorListener { _, what, extra ->
                    if (replied.compareAndSet(false, true)) {
                        mainHandler.post {
                            result.error("MEDIA_ERR", "MediaPlayer error ($what, $extra)", null)
                        }
                    } else {
                        mainHandler.post {
                            mediaChannel?.invokeMethod("onError", "MediaPlayer error ($what, $extra)")
                        }
                    }
                    true
                }
                mp.setDataSource(path)
                mp.prepareAsync()
            } catch (e: Exception) {
                mainHandler.post {
                    releaseMedia()
                    if (replied.compareAndSet(false, true)) {
                        result.error("OPEN_ERR", e.message, null)
                    }
                }
            }
        }
    }

    // ───────────────────────── APK Inspector & Installer ─────────────────────────

    private fun inspectApk(path: String, result: MethodChannel.Result) {
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("NOT_FOUND", "APK file not found", null)
                return
            }
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageArchiveInfo(
                    path,
                    PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageArchiveInfo(path, PackageManager.GET_PERMISSIONS)
            }
            if (pkgInfo == null) {
                result.error("INVALID_APK", "Cannot parse APK archive", null)
                return
            }
            val appInfo = pkgInfo.applicationInfo
            var label = pkgInfo.packageName ?: file.name
            var iconBytes: ByteArray? = null
            var minSdk = 0
            var targetSdk = 0
            if (appInfo != null) {
                appInfo.sourceDir = path
                appInfo.publicSourceDir = path
                label = try {
                    packageManager.getApplicationLabel(appInfo).toString()
                } catch (_: Exception) {
                    pkgInfo.packageName ?: file.name
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    minSdk = appInfo.minSdkVersion
                }
                targetSdk = appInfo.targetSdkVersion
                try {
                    val drawable = packageManager.getApplicationIcon(appInfo)
                    val bmp = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(bmp)
                    drawable.setBounds(0, 0, canvas.width, canvas.height)
                    drawable.draw(canvas)
                    val baos = ByteArrayOutputStream()
                    bmp.compress(Bitmap.CompressFormat.PNG, 95, baos)
                    iconBytes = baos.toByteArray()
                    bmp.recycle()
                } catch (_: Exception) {}
            }
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode.toLong()
            }
            val perms = pkgInfo.requestedPermissions?.toList() ?: emptyList()
            val out = mutableMapOf<String, Any>(
                "label" to label,
                "packageName" to (pkgInfo.packageName ?: ""),
                "versionName" to (pkgInfo.versionName ?: ""),
                "versionCode" to versionCode,
                "minSdk" to minSdk,
                "targetSdk" to targetSdk,
                "sizeBytes" to file.length(),
                "permissions" to perms
            )
            if (iconBytes != null) out["iconBytes"] = iconBytes
            result.success(out)
        } catch (e: Exception) {
            result.error("INSPECT_ERR", e.message, null)
        }
    }

    private fun installApk(path: String, result: MethodChannel.Result) {
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("NOT_FOUND", "APK file not found", null)
                return
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("INSTALL_ERR", e.message, null)
        }
    }

    // ───────────────────────── Files Manager, Thumbnails, Open-With ─────────────────────────

    private fun mimeForExtension(extRaw: String): String {
        val ext = extRaw.lowercase(Locale.ROOT).removePrefix(".")
        val mapped = when (ext) {
            "pdf" -> "application/pdf"
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "bmp" -> "image/bmp"
            "tif", "tiff" -> "image/tiff"
            "heic" -> "image/heic"
            "heif" -> "image/heif"
            "ico" -> "image/x-icon"
            "mp4" -> "video/mp4"
            "mkv" -> "video/x-matroska"
            "avi" -> "video/x-msvideo"
            "mov" -> "video/quicktime"
            "webm" -> "video/webm"
            "3gp" -> "video/3gpp"
            "mp3" -> "audio/mpeg"
            "wav" -> "audio/wav"
            "aac" -> "audio/aac"
            "m4a" -> "audio/mp4"
            "ogg" -> "audio/ogg"
            "flac" -> "audio/flac"
            "doc" -> "application/msword"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "dotx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.template"
            "xls" -> "application/vnd.ms-excel"
            "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "xltx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.template"
            "ppt" -> "application/vnd.ms-powerpoint"
            "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "potx" -> "application/vnd.openxmlformats-officedocument.presentationml.template"
            "odt" -> "application/vnd.oasis.opendocument.text"
            "ods" -> "application/vnd.oasis.opendocument.spreadsheet"
            "odp" -> "application/vnd.oasis.opendocument.presentation"
            "rtf" -> "application/rtf"
            "tsv" -> "text/tab-separated-values"
            "zip" -> "application/zip"
            "rar" -> "application/vnd.rar"
            "7z" -> "application/x-7z-compressed"
            "tar" -> "application/x-tar"
            "gz", "tgz" -> "application/gzip"
            "epub" -> "application/epub+zip"
            "apk" -> "application/vnd.android.package-archive"
            "json" -> "application/json"
            "xml" -> "application/xml"
            "csv" -> "text/csv"
            "html", "htm" -> "text/html"
            "css" -> "text/css"
            "js" -> "application/javascript"
            "md" -> "text/markdown"
            "txt", "log", "dart" -> "text/plain"
            else -> ""
        }
        if (mapped.isNotEmpty()) return mapped
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
    }

    private fun decodeImageNative(file: File, maxDim: Int): Bitmap? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val src = ImageDecoder.createSource(file)
                ImageDecoder.decodeBitmap(src) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    if (maxDim > 0) {
                        val w = info.size.width
                        val h = info.size.height
                        val big = maxOf(w, h)
                        if (big > maxDim && big > 0) {
                            val ratio = maxDim.toFloat() / big.toFloat()
                            decoder.setTargetSize(
                                (w * ratio).toInt().coerceAtLeast(1),
                                (h * ratio).toInt().coerceAtLeast(1)
                            )
                        }
                    }
                }
            } else {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.absolutePath, bounds)
                var sample = 1
                if (maxDim > 0 && bounds.outWidth > 0 && bounds.outHeight > 0) {
                    while (bounds.outWidth / sample > maxDim * 2 || bounds.outHeight / sample > maxDim * 2) {
                        sample *= 2
                    }
                }
                val decoded = BitmapFactory.decodeFile(
                    file.absolutePath,
                    BitmapFactory.Options().apply { inSampleSize = sample }
                ) ?: return null
                if (maxDim > 0) scaleBitmapMax(decoded, maxDim) else decoded
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun decodeHeicToJpg(path: String, maxDim: Int, result: MethodChannel.Result) {
        thumbExecutor.execute {
            try {
                val file = File(path)
                if (path.isBlank() || !file.exists()) {
                    mainHandler.post { result.success(null) }
                    return@execute
                }
                val cacheFolder = File(cacheDir, "heic_decoded").apply { mkdirs() }
                val sig = "${path.hashCode()}_${file.length()}_${file.lastModified()}_$maxDim"
                val outFile = File(cacheFolder, "$sig.jpg")
                if (outFile.exists() && outFile.length() > 0L) {
                    mainHandler.post { result.success(outFile.absolutePath) }
                    return@execute
                }
                val bmp = decodeImageNative(file, maxDim)
                if (bmp == null) {
                    mainHandler.post { result.success(null) }
                    return@execute
                }
                try {
                    val tmp = File(cacheFolder, "$sig.tmp")
                    FileOutputStream(tmp).use { fos ->
                        bmp.compress(Bitmap.CompressFormat.JPEG, if (maxDim == 0) 94 else 90, fos)
                        fos.flush()
                    }
                    tmp.renameTo(outFile)
                    mainHandler.post { result.success(outFile.absolutePath) }
                } finally {
                    bmp.recycle()
                }
            } catch (_: Exception) {
                mainHandler.post { result.success(null) }
            }
        }
    }

    private fun scaleBitmapMax(src: Bitmap, maxDim: Int): Bitmap {
        val w = src.width
        val h = src.height
        if (w <= maxDim && h <= maxDim) return src
        val ratio = maxDim.toFloat() / maxOf(w, h).coerceAtLeast(1)
        val nw = (w * ratio).toInt().coerceAtLeast(1)
        val nh = (h * ratio).toInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(src, nw, nh, true)
    }

    private fun generateThumbnail(
        path: String,
        kind: String,
        cacheKey: String,
        result: MethodChannel.Result
    ) {
        thumbExecutor.execute {
            try {
                if (path.isBlank() || cacheKey.isBlank()) {
                    mainHandler.post { result.success(null) }
                    return@execute
                }
                val file = File(path)
                if (!file.exists()) {
                    mainHandler.post { result.success(null) }
                    return@execute
                }
                val thumbDir = File(cacheDir, "thumbs").apply { mkdirs() }
                val safeKey = cacheKey.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                val ext = if (kind == "apk") "png" else "jpg"
                val outFile = File(thumbDir, "$safeKey.$ext")
                if (outFile.exists() && outFile.length() > 0L) {
                    mainHandler.post { result.success(outFile.absolutePath) }
                    return@execute
                }

                when (kind) {
                    "pdf" -> {
                        var pfd: ParcelFileDescriptor? = null
                        var renderer: PdfRenderer? = null
                        var page: PdfRenderer.Page? = null
                        var bmp: Bitmap? = null
                        try {
                            synchronized(pdfThumbLock) {
                                pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
                                renderer = PdfRenderer(pfd!!)
                                if (renderer!!.pageCount > 0) {
                                    page = renderer!!.openPage(0)
                                    val w = 240
                                    val h = (240f * page!!.height / page!!.width.coerceAtLeast(1)).toInt().coerceIn(140, 380)
                                    bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                                    bmp!!.eraseColor(Color.WHITE)
                                    page!!.render(bmp!!, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                    FileOutputStream(outFile).use { fos ->
                                        bmp!!.compress(Bitmap.CompressFormat.JPEG, 82, fos)
                                    }
                                    mainHandler.post { result.success(outFile.absolutePath) }
                                } else {
                                    mainHandler.post { result.success(null) }
                                }
                            }
                        } catch (_: SecurityException) {
                            mainHandler.post { result.success("LOCKED") }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        } finally {
                            try { bmp?.recycle() } catch (_: Exception) {}
                            try { page?.close() } catch (_: Exception) {}
                            try { renderer?.close() } catch (_: Exception) {}
                            try { pfd?.close() } catch (_: Exception) {}
                        }
                    }
                    "video" -> {
                        val mmr = MediaMetadataRetriever()
                        var frame: Bitmap? = null
                        var scaled: Bitmap? = null
                        try {
                            mmr.setDataSource(path)
                            frame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                                mmr.getScaledFrameAtTime(-1L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 240, 240)
                            } else {
                                mmr.getFrameAtTime(-1L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                            }
                            if (frame == null) {
                                frame = mmr.getFrameAtTime(-1L)
                            }
                            if (frame != null) {
                                scaled = scaleBitmapMax(frame, 240)
                                FileOutputStream(outFile).use { fos ->
                                    scaled!!.compress(Bitmap.CompressFormat.JPEG, 82, fos)
                                }
                                mainHandler.post { result.success(outFile.absolutePath) }
                            } else {
                                mainHandler.post { result.success(null) }
                            }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        } finally {
                            try {
                                if (scaled != null && scaled !== frame) scaled.recycle()
                                frame?.recycle()
                            } catch (_: Exception) {}
                            try { mmr.release() } catch (_: Exception) {}
                        }
                    }
                    "audio" -> {
                        val mmr = MediaMetadataRetriever()
                        var bmp: Bitmap? = null
                        var scaled: Bitmap? = null
                        try {
                            mmr.setDataSource(path)
                            val art = mmr.embeddedPicture
                            if (art != null && art.isNotEmpty()) {
                                val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                BitmapFactory.decodeByteArray(art, 0, art.size, opts)
                                var sample = 1
                                while (opts.outWidth / sample > 512 || opts.outHeight / sample > 512) sample *= 2
                                val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
                                bmp = BitmapFactory.decodeByteArray(art, 0, art.size, decodeOpts)
                                if (bmp != null) {
                                    scaled = scaleBitmapMax(bmp, 256)
                                    FileOutputStream(outFile).use { fos ->
                                        scaled!!.compress(Bitmap.CompressFormat.JPEG, 84, fos)
                                    }
                                    mainHandler.post { result.success(outFile.absolutePath) }
                                    return@execute
                                }
                            }
                            mainHandler.post { result.success(null) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        } finally {
                            try {
                                if (scaled != null && scaled !== bmp) scaled.recycle()
                                bmp?.recycle()
                            } catch (_: Exception) {}
                            try { mmr.release() } catch (_: Exception) {}
                        }
                    }
                    "apk" -> {
                        var bmp: Bitmap? = null
                        try {
                            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageArchiveInfo(path, PackageManager.PackageInfoFlags.of(0L))
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageArchiveInfo(path, 0)
                            }
                            val appInfo = pkgInfo?.applicationInfo
                            if (appInfo != null) {
                                appInfo.sourceDir = path
                                appInfo.publicSourceDir = path
                                val drawable = packageManager.getApplicationIcon(appInfo)
                                bmp = Bitmap.createBitmap(160, 160, Bitmap.Config.ARGB_8888)
                                val canvas = Canvas(bmp!!)
                                drawable.setBounds(0, 0, canvas.width, canvas.height)
                                drawable.draw(canvas)
                                FileOutputStream(outFile).use { fos ->
                                    bmp!!.compress(Bitmap.CompressFormat.PNG, 92, fos)
                                }
                                mainHandler.post { result.success(outFile.absolutePath) }
                            } else {
                                mainHandler.post { result.success(null) }
                            }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        } finally {
                            try { bmp?.recycle() } catch (_: Exception) {}
                        }
                    }
                    "heic" -> {
                        var bmp: Bitmap? = null
                        try {
                            bmp = decodeImageNative(file, 256)
                            if (bmp != null) {
                                FileOutputStream(outFile).use { fos ->
                                    bmp.compress(Bitmap.CompressFormat.JPEG, 84, fos)
                                }
                                mainHandler.post { result.success(outFile.absolutePath) }
                            } else {
                                mainHandler.post { result.success(null) }
                            }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        } finally {
                            try { bmp?.recycle() } catch (_: Exception) {}
                        }
                    }
                    else -> mainHandler.post { result.success(null) }
                }
            } catch (_: Exception) {
                mainHandler.post { result.success(null) }
            }
        }
    }

    private fun openWithExternal(path: String, title: String?, result: MethodChannel.Result) {
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("NOT_FOUND", "File not found", null)
                return
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val mime = mimeForExtension(file.extension)
            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(viewIntent, title ?: file.name).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            result.success(true)
        } catch (e: Exception) {
            result.error("OPEN_WITH_ERR", e.message, null)
        }
    }

    private fun readMediaInfo(path: String, result: MethodChannel.Result) {
        thumbExecutor.execute {
            val mmr = MediaMetadataRetriever()
            try {
                mmr.setDataSource(path)
                val dur = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                val w = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
                val h = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
                val artist = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST) ?: ""
                val album = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM) ?: ""
                val bitrate = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toLongOrNull() ?: 0L
                mainHandler.post {
                    result.success(
                        mapOf(
                            "durationMs" to dur,
                            "width" to w,
                            "height" to h,
                            "artist" to artist,
                            "album" to album,
                            "bitrate" to bitrate
                        )
                    )
                }
            } catch (_: Exception) {
                mainHandler.post { result.success(emptyMap<String, Any>()) }
            } finally {
                try { mmr.release() } catch (_: Exception) {}
            }
        }
    }

    private fun readStorageInfo(path: String?, result: MethodChannel.Result) {
        try {
            val target = if (!path.isNullOrBlank()) path else "/storage/emulated/0"
            val stat = StatFs(target)
            result.success(mapOf("totalBytes" to stat.totalBytes, "freeBytes" to stat.availableBytes))
        } catch (e: Exception) {
            result.error("STAT_ERR", e.message, null)
        }
    }

    private fun scheduleVolumesChanged() {
        mainHandler.removeCallbacks(notifyVolumesRunnable)
        mainHandler.postDelayed(notifyVolumesRunnable, 600L)
        mainHandler.postDelayed({ filesChannel?.invokeMethod("onVolumesChanged", null) }, 2200L)
    }

    private fun registerVolumeReceivers() {
        if (receiversRegistered) return
        receiversRegistered = true
        try {
            val mr = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    scheduleVolumesChanged()
                }
            }
            mediaReceiver = mr
            val mFilter = IntentFilter().apply {
                addAction(Intent.ACTION_MEDIA_MOUNTED)
                addAction(Intent.ACTION_MEDIA_UNMOUNTED)
                addAction(Intent.ACTION_MEDIA_REMOVED)
                addAction(Intent.ACTION_MEDIA_EJECT)
                addAction(Intent.ACTION_MEDIA_BAD_REMOVAL)
                addDataScheme("file")
            }
            ContextCompat.registerReceiver(this, mr, mFilter, ContextCompat.RECEIVER_EXPORTED)
        } catch (_: Exception) {}

        try {
            val ur = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    scheduleVolumesChanged()
                }
            }
            usbReceiver = ur
            val uFilter = IntentFilter().apply {
                addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
                addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
            }
            ContextCompat.registerReceiver(this, ur, uFilter, ContextCompat.RECEIVER_EXPORTED)
        } catch (_: Exception) {}
    }

    private fun unregisterVolumeReceivers() {
        if (!receiversRegistered) return
        receiversRegistered = false
        mainHandler.removeCallbacks(notifyVolumesRunnable)
        try {
            mediaReceiver?.let { unregisterReceiver(it) }
        } catch (_: Exception) {}
        mediaReceiver = null
        try {
            usbReceiver?.let { unregisterReceiver(it) }
        } catch (_: Exception) {}
        usbReceiver = null
    }

    private fun listStorageVolumes(): List<Map<String, Any>> {
        val seen = LinkedHashMap<String, Map<String, Any>>()

        fun addCandidate(dir: File?, labelHint: String?, kindHint: String?, isPrimary: Boolean, isRemovable: Boolean) {
            if (dir == null) return
            val rawPath = dir.absolutePath.trimEnd('/')
            if (rawPath.isBlank()) return
            val canon = try { dir.canonicalPath.trimEnd('/') } catch (_: Exception) { rawPath }
            if (seen.containsKey(canon) || seen.containsKey(rawPath)) return
            if (!dir.exists() || !dir.isDirectory || !dir.canRead()) return

            var total = 0L
            var free = 0L
            try {
                val stat = StatFs(rawPath)
                total = stat.totalBytes
                free = stat.availableBytes
            } catch (_: Exception) {}
            if (total <= 0L && !isPrimary) return

            val lowerLabel = (labelHint ?: "").lowercase(Locale.ROOT)
            val lowerPath = rawPath.lowercase(Locale.ROOT)
            val kind = when {
                !kindHint.isNullOrBlank() -> kindHint
                !isRemovable && isPrimary -> "internal"
                lowerLabel.contains("usb") || lowerLabel.contains("otg") || lowerLabel.contains("flash") ||
                    lowerPath.contains("usb") || lowerPath.contains("otg") -> "usb"
                isRemovable -> "sd"
                else -> "internal"
            }
            val label = labelHint?.takeIf { it.isNotBlank() } ?: dir.name.ifBlank { rawPath }
            val map = mapOf<String, Any>(
                "path" to rawPath,
                "label" to label,
                "kind" to kind,
                "isPrimary" to isPrimary,
                "isRemovable" to isRemovable,
                "readOnly" to (!dir.canWrite()),
                "totalBytes" to total,
                "freeBytes" to free
            )
            seen[canon] = map
        }

        // 1. StorageManager.storageVolumes (API 24+)
        try {
            val sm = getSystemService(Context.STORAGE_SERVICE) as StorageManager
            for (vol in sm.storageVolumes) {
                val state = try { vol.state } catch (_: Exception) { "" }
                if (state != Environment.MEDIA_MOUNTED && state != Environment.MEDIA_MOUNTED_READ_ONLY) continue
                val dir: File? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    try { vol.directory } catch (_: Exception) { null }
                } else {
                    try {
                        val pth = vol.javaClass.getMethod("getPath").invoke(vol) as? String
                        if (!pth.isNullOrBlank()) File(pth) else null
                    } catch (_: Exception) { null }
                }
                val desc = try { vol.getDescription(this) } catch (_: Exception) { null }
                val volId = try {
                    (vol.javaClass.getMethod("getId").invoke(vol) as? String) ?: ""
                } catch (_: Exception) { "" }
                val kindHint = when {
                    volId.startsWith("public:8,") -> "usb"
                    !vol.isRemovable && vol.isPrimary -> "internal"
                    (desc ?: "").lowercase(Locale.ROOT).let { it.contains("usb") || it.contains("otg") || it.contains("flash") } -> "usb"
                    vol.isRemovable -> "sd"
                    else -> "internal"
                }
                addCandidate(dir, desc, kindHint, vol.isPrimary, vol.isRemovable)
            }
        } catch (_: Exception) {}

        // 2. Fallback via getExternalFilesDirs(null)
        try {
            val extDirs = getExternalFilesDirs(null)
            for (d in extDirs) {
                val pth = d?.absolutePath ?: continue
                val idx = pth.indexOf("/Android/")
                if (idx > 0) {
                    val rootPath = pth.substring(0, idx)
                    val isPrim = rootPath == "/storage/emulated/0"
                    addCandidate(File(rootPath), null, if (isPrim) "internal" else null, isPrim, !isPrim)
                }
            }
        } catch (_: Exception) {}

        // 3. Fallback direct mount directory scan
        val skipNames = setOf("emulated", "self", "enc_emulated", "knox-emulated", "asec", "obb", "secure")
        for (parentPath in listOf("/storage", "/mnt/media_rw")) {
            try {
                val parent = File(parentPath)
                if (!parent.exists() || !parent.isDirectory) continue
                val children = parent.listFiles() ?: continue
                for (child in children) {
                    val name = child.name
                    if (skipNames.contains(name.lowercase(Locale.ROOT))) continue
                    val isUsbGuess = name.lowercase(Locale.ROOT).let { it.contains("usb") || it.contains("otg") }
                    addCandidate(child, name, if (isUsbGuess) "usb" else "sd", false, true)
                }
            } catch (_: Exception) {}
        }

        // Always keep primary internal storage first if readable
        val internalDefault = File("/storage/emulated/0")
        if (seen.values.none { it["isPrimary"] == true }) {
            addCandidate(internalDefault, "Internal Storage", "internal", true, false)
        }

        return seen.values.sortedWith(
            compareByDescending<Map<String, Any>> { it["isPrimary"] == true }
                .thenBy { if (it["kind"] == "sd") 0 else if (it["kind"] == "usb") 1 else 2 }
                .thenBy { (it["path"] as? String) ?: "" }
        )
    }

    // ───────────────────────── Text-To-Speech ─────────────────────────

    private fun ensureTts(action: () -> Unit) {
        if (ttsReady && tts != null) {
            action()
            return
        }
        pendingSpeak = action
        if (!ttsInitializing) {
            ttsInitializing = true
            tts = TextToSpeech(this, this)
        }
    }

    override fun onInit(status: Int) {
        ttsInitializing = false
        if (status == TextToSpeech.SUCCESS) {
            ttsReady = true
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}
                override fun onDone(utteranceId: String?) {
                    if (utteranceId == "done_$speakSeq") {
                        mainHandler.post { channel?.invokeMethod("onDone", null) }
                    }
                }
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    if (utteranceId == "done_$speakSeq") {
                        mainHandler.post { channel?.invokeMethod("onDone", null) }
                    }
                }
                override fun onError(utteranceId: String?, errorCode: Int) {
                    if (utteranceId == "done_$speakSeq") {
                        mainHandler.post { channel?.invokeMethod("onDone", null) }
                    }
                }
            })
            val pending = pendingSpeak
            pendingSpeak = null
            pending?.invoke()
        } else {
            pendingSpeak = null
            mainHandler.post { channel?.invokeMethod("onDone", null) }
        }
    }

    private fun splitChunks(text: String, maxLen: Int = 3000): List<String> {
        val clean = text.trim()
        if (clean.isEmpty()) return emptyList()
        val out = mutableListOf<String>()
        var start = 0
        while (start < clean.length) {
            var end = (start + maxLen).coerceAtMost(clean.length)
            if (end < clean.length) {
                val brk = clean.lastIndexOfAny(charArrayOf('\n', '.', '،', ' '), end)
                if (brk > start + maxLen / 2) end = brk + 1
            }
            val part = clean.substring(start, end).trim()
            if (part.isNotEmpty()) out.add(part)
            start = end
        }
        return out
    }

    private fun speakText(text: String, lang: String, rate: Float) {
        val chunks = splitChunks(text)
        if (chunks.isEmpty()) {
            mainHandler.post { channel?.invokeMethod("onDone", null) }
            return
        }
        val seq = ++speakSeq
        ensureTts {
            if (seq != speakSeq) return@ensureTts
            val engine = tts ?: return@ensureTts
            val locale = if (lang.startsWith("ar")) Locale("ar") else Locale.US
            val res = engine.setLanguage(locale)
            if (res == TextToSpeech.LANG_MISSING_DATA || res == TextToSpeech.LANG_NOT_SUPPORTED) {
                engine.setLanguage(Locale.getDefault())
            }
            engine.setSpeechRate(rate.coerceIn(0.5f, 2.5f))
            chunks.forEachIndexed { idx, chunk ->
                val mode = if (idx == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
                val id = if (idx == chunks.lastIndex) "done_$seq" else "chunk_${seq}_$idx"
                engine.speak(chunk, mode, null, id)
            }
        }
    }

    override fun onDestroy() {
        unregisterVolumeReceivers()
        releaseMedia()
        thumbExecutor.shutdownNow()
        scanExecutor.shutdownNow()
        ioExecutor.shutdownNow()
        mediaExecutor.shutdownNow()
        pdfProEngine?.shutdown()
        pdfProEngine = null
        archiveEngine?.shutdown()
        archiveEngine = null
        speakSeq++
        pendingSpeak = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        ttsReady = false
        super.onDestroy()
    }
}
