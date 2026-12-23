package com.viewall.view_all

import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.PlaybackParams
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.Locale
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
    private var initialIntentData: Map<String, Any>? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var speakSeq = 0L

    private var mediaPlayer: MediaPlayer? = null
    private var surfaceProducer: TextureRegistry.SurfaceProducer? = null
    private var currentIsVideo = false

    private val knownExtensions = setOf(
        "pdf", "jpg", "jpeg", "png", "gif", "webp", "bmp", "tif", "tiff", "ico", "tga",
        "mp4", "mkv", "avi", "mov", "webm", "3gp",
        "mp3", "wav", "aac", "m4a", "ogg", "flac",
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "rtf",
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
                    val ms = call.argument<Int>("ms") ?: 0
                    try {
                        mediaPlayer?.seekTo(ms.coerceAtLeast(0))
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
            "application/rtf", "text/rtf" -> "rtf"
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
                    } else if (currentExt.isEmpty() || !knownExtensions.contains(currentExt)) {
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
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {}
        try {
            mediaPlayer?.reset()
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null
        try {
            surfaceProducer?.setCallback(null)
            surfaceProducer?.release()
        } catch (_: Exception) {}
        surfaceProducer = null
        currentIsVideo = false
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
        try {
            val mp = MediaPlayer()
            mediaPlayer = mp
            currentIsVideo = isVideo
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(if (isVideo) AudioAttributes.CONTENT_TYPE_MOVIE else AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            if (isVideo) {
                val prod = flutterEngine.renderer.createSurfaceProducer()
                surfaceProducer = prod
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
                mp.setSurface(prod.surface)
                mp.setOnVideoSizeChangedListener { _, w, h ->
                    if (w > 0 && h > 0) {
                        try {
                            surfaceProducer?.setSize(w, h)
                        } catch (_: Exception) {}
                        mainHandler.post {
                            mediaChannel?.invokeMethod("onSize", mapOf("width" to w, "height" to h))
                        }
                    }
                }
            }
            mp.setOnPreparedListener { player ->
                val w = if (isVideo) player.videoWidth else 0
                val h = if (isVideo) player.videoHeight else 0
                if (isVideo && w > 0 && h > 0) {
                    try {
                        surfaceProducer?.setSize(w, h)
                    } catch (_: Exception) {}
                }
                try {
                    player.start()
                } catch (_: Exception) {}
                if (replied.compareAndSet(false, true)) {
                    mainHandler.post {
                        result.success(
                            mapOf(
                                "textureId" to (surfaceProducer?.id() ?: -1L),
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
            releaseMedia()
            if (replied.compareAndSet(false, true)) {
                result.error("OPEN_ERR", e.message, null)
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
        releaseMedia()
        speakSeq++
        pendingSpeak = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        ttsReady = false
        super.onDestroy()
    }
}
