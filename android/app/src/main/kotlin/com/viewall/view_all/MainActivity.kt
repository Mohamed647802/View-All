package com.viewall.view_all

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.Locale

class MainActivity : FlutterFragmentActivity(), TextToSpeech.OnInitListener {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ttsInitializing = false
    private var pendingSpeak: (() -> Unit)? = null
    private var channel: MethodChannel? = null
    private var intentChannel: MethodChannel? = null
    private var initialIntentData: Map<String, Any>? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var speakSeq = 0L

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
            initialIntentData = handleViewIntent(intent)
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
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val data = handleViewIntent(intent) ?: return
        val ich = intentChannel
        if (ich != null) {
            mainHandler.post { ich.invokeMethod("onOpenFile", data) }
        } else {
            initialIntentData = data
        }
    }

    private fun handleViewIntent(intent: Intent?): Map<String, Any>? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val uri: Uri = intent.data ?: return null
        return try {
            when (uri.scheme) {
                "file" -> {
                    val path = uri.path ?: return null
                    val f = File(path)
                    mapOf("path" to path, "viewOnly" to (!f.canWrite()))
                }
                "content" -> {
                    var displayName = ""
                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                        if (c.moveToFirst()) {
                            val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (idx >= 0) displayName = c.getString(idx) ?: ""
                        }
                    }
                    val mime = contentResolver.getType(uri) ?: ""
                    if (displayName.isBlank()) {
                        val ext = when {
                            mime.contains("pdf") -> ".pdf"
                            mime.contains("png") -> ".png"
                            mime.contains("webp") -> ".webp"
                            mime.contains("gif") -> ".gif"
                            mime.contains("image") -> ".jpg"
                            else -> ".pdf"
                        }
                        displayName = "document_${System.currentTimeMillis()}$ext"
                    }
                    val safeName = displayName.replace(Regex("[/\\\\:*?\"<>|]"), "_")
                    val dir = File(cacheDir, "view_only").apply { mkdirs() }
                    val outFile = File(dir, safeName)
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(outFile).use { output ->
                            input.copyTo(output)
                        }
                    } ?: return null
                    mapOf("path" to outFile.absolutePath, "viewOnly" to true)
                }
                else -> null
            }
        } catch (_: Exception) {
            null
        }
    }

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
        speakSeq++
        pendingSpeak = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        ttsReady = false
        super.onDestroy()
    }
}
