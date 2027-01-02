package com.viewall.view_all

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.github.junrar.Archive
import com.github.junrar.exception.RarException
import com.github.junrar.exception.UnsupportedRarV5Exception
import com.github.junrar.rarfile.FileHeader
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import net.lingala.zip4j.ZipFile
import net.lingala.zip4j.exception.ZipException
import net.lingala.zip4j.model.ZipParameters
import net.lingala.zip4j.model.enums.AesKeyStrength
import net.lingala.zip4j.model.enums.CompressionLevel
import net.lingala.zip4j.model.enums.CompressionMethod
import net.lingala.zip4j.model.enums.EncryptionMethod
import org.apache.commons.compress.PasswordRequiredException
import org.apache.commons.compress.archivers.sevenz.SevenZArchiveEntry
import org.apache.commons.compress.archivers.sevenz.SevenZFile
import org.apache.commons.compress.archivers.sevenz.SevenZOutputFile
import org.apache.commons.compress.archivers.tar.TarArchiveEntry
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.archivers.tar.TarArchiveOutputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream
import org.apache.commons.compress.compressors.gzip.GzipCompressorInputStream
import org.apache.commons.compress.compressors.gzip.GzipCompressorOutputStream
import org.apache.commons.compress.compressors.xz.XZCompressorInputStream
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class ArchiveEngine(
    private val context: Context,
    private val channel: MethodChannel
) {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val cancelFlag = AtomicBoolean(false)
    private var lastProgressMs = 0L

    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        return when (call.method) {
            "inspectArchive" -> {
                val path = call.argument<String>("path") ?: ""
                val password = call.argument<String>("password")
                executor.execute { inspectArchive(path, password, result) }
                true
            }
            "extractArchive" -> {
                val path = call.argument<String>("path") ?: ""
                val destDir = call.argument<String>("destDir") ?: ""
                val password = call.argument<String>("password")
                val selectedEntries = call.argument<List<String>>("selectedEntries")
                val conflictPolicy = call.argument<String>("conflictPolicy") ?: "rename"
                val avoidDoubleFolder = call.argument<Boolean>("avoidDoubleFolder") ?: true
                cancelFlag.set(false)
                executor.execute {
                    extractArchive(
                        path = path,
                        destDir = destDir,
                        password = password,
                        selectedSet = selectedEntries?.map(::normEntry)?.toSet(),
                        conflictPolicy = conflictPolicy,
                        avoidDoubleFolder = avoidDoubleFolder,
                        result = result
                    )
                }
                true
            }
            "extractSingleToTemp" -> {
                val path = call.argument<String>("path") ?: ""
                val entryPath = call.argument<String>("entryPath") ?: ""
                val password = call.argument<String>("password")
                cancelFlag.set(false)
                executor.execute { extractSingleToTemp(path, entryPath, password, result) }
                true
            }
            "testArchive" -> {
                val path = call.argument<String>("path") ?: ""
                val password = call.argument<String>("password")
                cancelFlag.set(false)
                executor.execute { testArchive(path, password, result) }
                true
            }
            "createArchive" -> {
                val sourcePaths = call.argument<List<String>>("sourcePaths") ?: emptyList()
                val outPath = call.argument<String>("outPath") ?: ""
                val format = (call.argument<String>("format") ?: "zip").lowercase(Locale.ROOT)
                val password = call.argument<String>("password")
                val compressionLevel = call.argument<Int>("compressionLevel") ?: 1 // 0=fast, 1=normal, 2=max
                cancelFlag.set(false)
                executor.execute {
                    createArchive(sourcePaths, outPath, format, password, compressionLevel, result)
                }
                true
            }
            "cancelArchiveJob" -> {
                cancelFlag.set(true)
                result.success(true)
                true
            }
            else -> false
        }
    }

    fun shutdown() {
        cancelFlag.set(true)
        executor.shutdownNow()
    }

    private fun postOk(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postErr(result: MethodChannel.Result, code: String, msg: String?) {
        mainHandler.post { result.error(code, msg ?: code, null) }
    }

    private fun emitProgress(done: Int, total: Int, currentEntry: String, bytesDone: Long, force: Boolean = false) {
        val now = System.currentTimeMillis()
        if (!force && now - lastProgressMs < 65L) return
        lastProgressMs = now
        mainHandler.post {
            channel.invokeMethod(
                "onProgress",
                mapOf(
                    "done" to done,
                    "total" to total,
                    "currentEntry" to currentEntry,
                    "bytesDone" to bytesDone
                )
            )
        }
    }

    private fun normEntry(raw: String): String {
        return raw.replace('\\', '/').trimStart('/').trimEnd('/')
    }

    private fun detectFormat(file: File): String {
        val lower = file.name.lowercase(Locale.ROOT)
        return when {
            lower.endsWith(".tar.gz") || lower.endsWith(".tgz") -> "tar.gz"
            lower.endsWith(".tar.bz2") || lower.endsWith(".tbz2") -> "tar.bz2"
            lower.endsWith(".tar.xz") || lower.endsWith(".txz") -> "tar.xz"
            lower.endsWith(".tar") -> "tar"
            lower.endsWith(".gz") -> "gz"
            lower.endsWith(".bz2") -> "bz2"
            lower.endsWith(".xz") -> "xz"
            lower.endsWith(".7z") -> "7z"
            lower.endsWith(".rar") || lower.endsWith(".cbr") -> "rar"
            lower.endsWith(".zip") || lower.endsWith(".cbz") || lower.endsWith(".apk") ||
                lower.endsWith(".epub") || lower.endsWith(".jar") || lower.endsWith(".docx") ||
                lower.endsWith(".xlsx") || lower.endsWith(".pptx") -> "zip"
            else -> detectFormatByMagic(file)
        }
    }

    private fun detectFormatByMagic(file: File): String {
        return try {
            FileInputStream(file).use { fis ->
                val h = ByteArray(8)
                val n = fis.read(h)
                if (n >= 4 && h[0] == 0x50.toByte() && h[1] == 0x4B.toByte()) "zip"
                else if (n >= 6 && h[0] == 0x37.toByte() && h[1] == 0x7A.toByte() && h[2] == 0xBC.toByte() && h[3] == 0xAF.toByte()) "7z"
                else if (n >= 7 && h[0] == 0x52.toByte() && h[1] == 0x61.toByte() && h[2] == 0x72.toByte() && h[3] == 0x21.toByte()) "rar"
                else if (n >= 2 && h[0] == 0x1F.toByte() && h[1] == 0x8B.toByte()) "gz"
                else if (n >= 3 && h[0] == 0x42.toByte() && h[1] == 0x5A.toByte() && h[2] == 0x68.toByte()) "bz2"
                else if (n >= 6 && h[0] == 0xFD.toByte() && h[1] == 0x37.toByte() && h[2] == 0x7A.toByte() && h[3] == 0x58.toByte()) "xz"
                else "zip"
            }
        } catch (_: Exception) {
            "zip"
        }
    }

    private fun isRar5(file: File): Boolean {
        return try {
            FileInputStream(file).use { fis ->
                val h = ByteArray(8)
                val n = fis.read(h)
                n >= 8 &&
                    h[0] == 0x52.toByte() && h[1] == 0x61.toByte() && h[2] == 0x72.toByte() &&
                    h[3] == 0x21.toByte() && h[4] == 0x1A.toByte() && h[5] == 0x07.toByte() &&
                    h[6] == 0x01.toByte() && h[7] == 0x00.toByte()
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun safeTargetFile(destRoot: File, relPath: String): File {
        val clean = relPath.replace('\\', '/').trimStart('/')
        val out = File(destRoot, clean)
        val rootCanon = destRoot.canonicalPath
        val outCanon = out.canonicalPath
        if (outCanon != rootCanon && !outCanon.startsWith(rootCanon + File.separator)) {
            throw SecurityException("Blocked unsafe archive path: $relPath")
        }
        return out
    }

    private fun uniqueConflictFile(target: File): File {
        if (!target.exists()) return target
        val parent = target.parentFile ?: return target
        val name = target.name
        val dot = name.lastIndexOf('.')
        val stem = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        var i = 1
        while (i < 10000) {
            val cand = File(parent, "$stem ($i)$ext")
            if (!cand.exists()) return cand
            i++
        }
        return File(parent, "${stem}_${System.currentTimeMillis()}$ext")
    }

    private fun resolveConflict(target: File, policy: String): File? {
        if (!target.exists()) return target
        return when (policy) {
            "skip" -> null
            "overwrite" -> target
            else -> uniqueConflictFile(target)
        }
    }

    private fun computeSingleRootPrefix(entryPaths: List<String>): String? {
        if (entryPaths.isEmpty()) return null
        var firstRoot: String? = null
        for (raw in entryPaths) {
            val norm = normEntry(raw)
            if (norm.isEmpty()) continue
            val slash = norm.indexOf('/')
            if (slash <= 0) return null // Root-level file exists
            val top = norm.substring(0, slash)
            if (firstRoot == null) {
                firstRoot = top
            } else if (firstRoot != top) {
                return null
            }
        }
        return firstRoot
    }

    private fun applyStripPrefix(entryPath: String, stripPrefix: String?): String {
        val norm = normEntry(entryPath)
        if (stripPrefix == null) return norm
        val pfx = "$stripPrefix/"
        return when {
            norm == stripPrefix -> ""
            norm.startsWith(pfx) -> norm.substring(pfx.length)
            else -> norm
        }
    }

    private fun copyStream(inp: InputStream, out: FileOutputStream, onBytes: ((Long) -> Unit)? = null): Long {
        val buf = ByteArray(64 * 1024)
        var total = 0L
        while (true) {
            if (cancelFlag.get()) throw InterruptedException("CANCELLED")
            val r = inp.read(buf)
            if (r <= 0) break
            out.write(buf, 0, r)
            total += r
            onBytes?.invoke(total)
        }
        out.flush()
        return total
    }

    private fun openSingleCompressedStream(file: File, format: String): InputStream {
        val base = BufferedInputStream(FileInputStream(file), 64 * 1024)
        return when (format) {
            "tar.gz", "gz" -> GzipCompressorInputStream(base)
            "tar.bz2", "bz2" -> BZip2CompressorInputStream(base)
            "tar.xz", "xz" -> XZCompressorInputStream(base)
            else -> base
        }
    }

    private fun singleUnpackedName(file: File, format: String): String {
        val n = file.name
        return when (format) {
            "gz" -> if (n.lowercase(Locale.ROOT).endsWith(".gz")) n.substring(0, n.length - 3) else "$n.out"
            "bz2" -> if (n.lowercase(Locale.ROOT).endsWith(".bz2")) n.substring(0, n.length - 4) else "$n.out"
            "xz" -> if (n.lowercase(Locale.ROOT).endsWith(".xz")) n.substring(0, n.length - 3) else "$n.out"
            else -> "$n.out"
        }
    }

    private fun inspectArchive(path: String, password: String?, result: MethodChannel.Result) {
        val file = File(path)
        if (path.isBlank() || !file.exists()) {
            postErr(result, "NOT_FOUND", "Archive not found")
            return
        }
        val fmt = detectFormat(file)
        try {
            val entries = ArrayList<Map<String, Any>>()
            var totalFiles = 0
            var totalUnpacked = 0L
            var encrypted = false

            when (fmt) {
                "zip" -> {
                    val zf = ZipFile(file)
                    if (!password.isNullOrEmpty()) zf.setPassword(password.toCharArray())
                    encrypted = zf.isEncrypted
                    val headers = zf.fileHeaders
                    for (fh in headers) {
                        val norm = normEntry(fh.fileName)
                        if (norm.isEmpty()) continue
                        val isDir = fh.isDirectory
                        val sz = fh.uncompressedSize.coerceAtLeast(0L)
                        if (!isDir) {
                            totalFiles++
                            totalUnpacked += sz
                        }
                        entries.add(
                            mapOf(
                                "path" to norm,
                                "name" to File(norm).name.ifBlank { norm },
                                "isDir" to isDir,
                                "size" to sz,
                                "compressedSize" to fh.compressedSize.coerceAtLeast(0L),
                                "modifiedMs" to fh.lastModifiedTimeEpoch.coerceAtLeast(0L),
                                "encrypted" to fh.isEncrypted
                            )
                        )
                    }
                }
                "7z" -> {
                    val builder = SevenZFile.builder().setFile(file)
                    if (!password.isNullOrEmpty()) builder.setPassword(password.toCharArray())
                    try {
                        builder.get().use { szf ->
                            var entry: SevenZArchiveEntry? = szf.nextEntry
                            while (entry != null) {
                                val norm = normEntry(entry.name)
                                if (norm.isNotEmpty()) {
                                    val isDir = entry.isDirectory
                                    val sz = entry.size.coerceAtLeast(0L)
                                    if (!isDir) {
                                        totalFiles++
                                        totalUnpacked += sz
                                    }
                                    val modMs = try {
                                        if (entry.hasLastModifiedDate) entry.lastModifiedDate.time else 0L
                                    } catch (_: Exception) {
                                        0L
                                    }
                                    entries.add(
                                        mapOf(
                                            "path" to norm,
                                            "name" to File(norm).name.ifBlank { norm },
                                            "isDir" to isDir,
                                            "size" to sz,
                                            "compressedSize" to 0L,
                                            "modifiedMs" to modMs,
                                            "encrypted" to !password.isNullOrEmpty()
                                        )
                                    )
                                }
                                entry = szf.nextEntry
                            }
                        }
                    } catch (e: PasswordRequiredException) {
                        postOk(
                            result,
                            mapOf(
                                "encrypted" to true,
                                "needsPassword" to true,
                                "format" to fmt,
                                "totalEntries" to 0,
                                "totalFiles" to 0,
                                "totalUnpackedBytes" to 0L,
                                "compressedBytes" to file.length(),
                                "entries" to emptyList<Map<String, Any>>()
                            )
                        )
                        return
                    }
                }
                "rar" -> {
                    if (isRar5(file)) {
                        postErr(result, "RAR5_OR_ENCRYPTED", "RAR5 format is not natively supported by Junrar")
                        return
                    }
                    try {
                        Archive(file).use { arc ->
                            if (arc.isEncrypted && password.isNullOrEmpty()) {
                                postOk(
                                    result,
                                    mapOf(
                                        "encrypted" to true,
                                        "needsPassword" to true,
                                        "format" to fmt,
                                        "totalEntries" to 0,
                                        "totalFiles" to 0,
                                        "totalUnpackedBytes" to 0L,
                                        "compressedBytes" to file.length(),
                                        "entries" to emptyList<Map<String, Any>>()
                                    )
                                )
                                return
                            }
                            for (fh: FileHeader in arc.fileHeaders) {
                                val norm = normEntry(fh.fileName)
                                if (norm.isEmpty()) continue
                                val isDir = fh.isDirectory
                                val sz = fh.fullUnpackSize.coerceAtLeast(0L)
                                if (!isDir) {
                                    totalFiles++
                                    totalUnpacked += sz
                                }
                                if (fh.isEncrypted) encrypted = true
                                entries.add(
                                    mapOf(
                                        "path" to norm,
                                        "name" to File(norm).name.ifBlank { norm },
                                        "isDir" to isDir,
                                        "size" to sz,
                                        "compressedSize" to fh.fullPackSize.coerceAtLeast(0L),
                                        "modifiedMs" to (fh.mTime?.time ?: 0L),
                                        "encrypted" to fh.isEncrypted
                                    )
                                )
                            }
                        }
                    } catch (e: UnsupportedRarV5Exception) {
                        postErr(result, "RAR5_OR_ENCRYPTED", "RAR5 format is not natively supported")
                        return
                    } catch (e: RarException) {
                        if (e.message?.contains("encrypt", ignoreCase = true) == true ||
                            e.message?.contains("password", ignoreCase = true) == true
                        ) {
                            postErr(result, "RAR5_OR_ENCRYPTED", e.message)
                        } else {
                            postErr(result, "ARCHIVE_ERR", e.message)
                        }
                        return
                    }
                }
                "tar", "tar.gz", "tar.bz2", "tar.xz" -> {
                    openSingleCompressedStream(file, fmt).use { cis ->
                        TarArchiveInputStream(cis).use { tais ->
                            var te: TarArchiveEntry? = tais.nextEntry
                            while (te != null) {
                                val norm = normEntry(te.name)
                                if (norm.isNotEmpty()) {
                                    val isDir = te.isDirectory
                                    val sz = te.size.coerceAtLeast(0L)
                                    if (!isDir) {
                                        totalFiles++
                                        totalUnpacked += sz
                                    }
                                    entries.add(
                                        mapOf(
                                            "path" to norm,
                                            "name" to File(norm).name.ifBlank { norm },
                                            "isDir" to isDir,
                                            "size" to sz,
                                            "compressedSize" to 0L,
                                            "modifiedMs" to (te.modTime?.time ?: 0L),
                                            "encrypted" to false
                                        )
                                    )
                                }
                                te = tais.nextEntry
                            }
                        }
                    }
                }
                "gz", "bz2", "xz" -> {
                    val outName = singleUnpackedName(file, fmt)
                    totalFiles = 1
                    entries.add(
                        mapOf(
                            "path" to outName,
                            "name" to outName,
                            "isDir" to false,
                            "size" to file.length(),
                            "compressedSize" to file.length(),
                            "modifiedMs" to file.lastModified(),
                            "encrypted" to false
                        )
                    )
                    totalUnpacked = file.length()
                }
            }

            postOk(
                result,
                mapOf(
                    "encrypted" to encrypted,
                    "needsPassword" to (encrypted && password.isNullOrEmpty()),
                    "format" to fmt,
                    "totalEntries" to entries.size,
                    "totalFiles" to totalFiles,
                    "totalUnpackedBytes" to totalUnpacked,
                    "compressedBytes" to file.length(),
                    "entries" to entries
                )
            )
        } catch (e: Exception) {
            if (isPasswordException(e)) {
                postOk(
                    result,
                    mapOf(
                        "encrypted" to true,
                        "needsPassword" to true,
                        "format" to fmt,
                        "totalEntries" to 0,
                        "totalFiles" to 0,
                        "totalUnpackedBytes" to 0L,
                        "compressedBytes" to file.length(),
                        "entries" to emptyList<Map<String, Any>>()
                    )
                )
            } else {
                postErr(result, "INSPECT_ERR", e.message)
            }
        }
    }

    private fun isPasswordException(e: Exception): Boolean {
        val m = (e.message ?: "").lowercase(Locale.ROOT)
        return e is PasswordRequiredException ||
            (e is ZipException && (e.type == ZipException.Type.WRONG_PASSWORD || m.contains("password"))) ||
            m.contains("wrong password") ||
            m.contains("password required") ||
            m.contains("empty password")
    }

    private fun matchesSelected(normPath: String, selectedSet: Set<String>?): Boolean {
        if (selectedSet == null || selectedSet.isEmpty()) return true
        if (selectedSet.contains(normPath)) return true
        for (sel in selectedSet) {
            if (normPath.startsWith("$sel/")) return true
        }
        return false
    }

    private fun extractArchive(
        path: String,
        destDir: String,
        password: String?,
        selectedSet: Set<String>?,
        conflictPolicy: String,
        avoidDoubleFolder: Boolean,
        result: MethodChannel.Result
    ) {
        val file = File(path)
        if (path.isBlank() || !file.exists()) {
            postErr(result, "NOT_FOUND", "Archive not found")
            return
        }
        val destRoot = File(destDir).apply { mkdirs() }
        val fmt = detectFormat(file)
        var extractedCount = 0
        var skippedCount = 0
        var bytesDone = 0L
        var firstExtracted: String? = null

        try {
            when (fmt) {
                "zip" -> {
                    val zf = ZipFile(file)
                    if (!password.isNullOrEmpty()) zf.setPassword(password.toCharArray())
                    val headers = zf.fileHeaders
                    val strip = if (avoidDoubleFolder && selectedSet.isNullOrEmpty()) {
                        computeSingleRootPrefix(headers.filter { !it.isDirectory }.map { it.fileName })
                    } else null
                    val total = headers.size.coerceAtLeast(1)
                    headers.forEachIndexed { idx, fh ->
                        if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                        val norm = normEntry(fh.fileName)
                        if (norm.isEmpty() || !matchesSelected(norm, selectedSet)) return@forEachIndexed
                        val rel = applyStripPrefix(norm, strip)
                        if (rel.isEmpty()) return@forEachIndexed
                        val rawOut = safeTargetFile(destRoot, rel)
                        if (fh.isDirectory) {
                            rawOut.mkdirs()
                            return@forEachIndexed
                        }
                        val out = resolveConflict(rawOut, conflictPolicy)
                        if (out == null) {
                            skippedCount++
                            return@forEachIndexed
                        }
                        out.parentFile?.mkdirs()
                        zf.getInputStream(fh).use { inp ->
                            FileOutputStream(out).use { fos ->
                                bytesDone += copyStream(inp, fos)
                            }
                        }
                        if (firstExtracted == null) firstExtracted = out.absolutePath
                        extractedCount++
                        emitProgress(idx + 1, total, out.name, bytesDone)
                    }
                }
                "7z" -> {
                    val builder = SevenZFile.builder().setFile(file)
                    if (!password.isNullOrEmpty()) builder.setPassword(password.toCharArray())
                    // Optional single-root inspection pass when avoiding double folder
                    val strip: String? = if (avoidDoubleFolder && selectedSet.isNullOrEmpty()) {
                        val b2 = SevenZFile.builder().setFile(file)
                        if (!password.isNullOrEmpty()) b2.setPassword(password.toCharArray())
                        b2.get().use { scan ->
                            val names = ArrayList<String>()
                            var e = scan.nextEntry
                            while (e != null) {
                                if (!e.isDirectory) names.add(e.name)
                                e = scan.nextEntry
                            }
                            computeSingleRootPrefix(names)
                        }
                    } else null

                    builder.get().use { szf ->
                        var entry = szf.nextEntry
                        var idx = 0
                        val buf = ByteArray(64 * 1024)
                        while (entry != null) {
                            if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                            idx++
                            val norm = normEntry(entry.name)
                            if (norm.isNotEmpty() && matchesSelected(norm, selectedSet)) {
                                val rel = applyStripPrefix(norm, strip)
                                if (rel.isNotEmpty()) {
                                    val rawOut = safeTargetFile(destRoot, rel)
                                    if (entry.isDirectory) {
                                        rawOut.mkdirs()
                                    } else {
                                        val out = resolveConflict(rawOut, conflictPolicy)
                                        if (out == null) {
                                            skippedCount++
                                        } else {
                                            out.parentFile?.mkdirs()
                                            FileOutputStream(out).use { fos ->
                                                while (true) {
                                                    if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                                                    val r = szf.read(buf)
                                                    if (r <= 0) break
                                                    fos.write(buf, 0, r)
                                                    bytesDone += r
                                                }
                                                fos.flush()
                                            }
                                            if (firstExtracted == null) firstExtracted = out.absolutePath
                                            extractedCount++
                                            emitProgress(idx, idx + 1, out.name, bytesDone)
                                        }
                                    }
                                }
                            }
                            entry = szf.nextEntry
                        }
                    }
                }
                "rar" -> {
                    if (isRar5(file)) {
                        postErr(result, "RAR5_OR_ENCRYPTED", "RAR5 format is not natively supported")
                        return
                    }
                    Archive(file).use { arc ->
                        if (arc.isEncrypted) {
                            postErr(result, "RAR5_OR_ENCRYPTED", "Encrypted RAR archives require an external app")
                            return
                        }
                        val headers = arc.fileHeaders
                        val strip = if (avoidDoubleFolder && selectedSet.isNullOrEmpty()) {
                            computeSingleRootPrefix(headers.filter { !it.isDirectory }.map { it.fileName })
                        } else null
                        val total = headers.size.coerceAtLeast(1)
                        headers.forEachIndexed { idx, fh ->
                            if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                            val norm = normEntry(fh.fileName)
                            if (norm.isEmpty() || !matchesSelected(norm, selectedSet)) return@forEachIndexed
                            val rel = applyStripPrefix(norm, strip)
                            if (rel.isEmpty()) return@forEachIndexed
                            val rawOut = safeTargetFile(destRoot, rel)
                            if (fh.isDirectory) {
                                rawOut.mkdirs()
                                return@forEachIndexed
                            }
                            val out = resolveConflict(rawOut, conflictPolicy)
                            if (out == null) {
                                skippedCount++
                                return@forEachIndexed
                            }
                            out.parentFile?.mkdirs()
                            FileOutputStream(out).use { fos ->
                                arc.extractFile(fh, fos)
                                fos.flush()
                            }
                            bytesDone += out.length()
                            if (firstExtracted == null) firstExtracted = out.absolutePath
                            extractedCount++
                            emitProgress(idx + 1, total, out.name, bytesDone)
                        }
                    }
                }
                "tar", "tar.gz", "tar.bz2", "tar.xz" -> {
                    val strip: String? = if (avoidDoubleFolder && selectedSet.isNullOrEmpty()) {
                        openSingleCompressedStream(file, fmt).use { cis ->
                            TarArchiveInputStream(cis).use { scan ->
                                val names = ArrayList<String>()
                                var e = scan.nextEntry
                                while (e != null) {
                                    if (!e.isDirectory) names.add(e.name)
                                    e = scan.nextEntry
                                }
                                computeSingleRootPrefix(names)
                            }
                        }
                    } else null

                    openSingleCompressedStream(file, fmt).use { cis ->
                        TarArchiveInputStream(cis).use { tais ->
                            var te: TarArchiveEntry? = tais.nextEntry
                            var idx = 0
                            while (te != null) {
                                if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                                idx++
                                val norm = normEntry(te.name)
                                if (norm.isNotEmpty() && matchesSelected(norm, selectedSet)) {
                                    val rel = applyStripPrefix(norm, strip)
                                    if (rel.isNotEmpty()) {
                                        val rawOut = safeTargetFile(destRoot, rel)
                                        if (te.isDirectory) {
                                            rawOut.mkdirs()
                                        } else {
                                            val out = resolveConflict(rawOut, conflictPolicy)
                                            if (out == null) {
                                                skippedCount++
                                            } else {
                                                out.parentFile?.mkdirs()
                                                FileOutputStream(out).use { fos ->
                                                    bytesDone += copyStream(tais, fos)
                                                }
                                                if (firstExtracted == null) firstExtracted = out.absolutePath
                                                extractedCount++
                                                emitProgress(idx, idx + 1, out.name, bytesDone)
                                            }
                                        }
                                    }
                                }
                                te = tais.nextEntry
                            }
                        }
                    }
                }
                "gz", "bz2", "xz" -> {
                    val outName = singleUnpackedName(file, fmt)
                    val out = resolveConflict(safeTargetFile(destRoot, outName), conflictPolicy)
                    if (out == null) {
                        skippedCount++
                    } else {
                        out.parentFile?.mkdirs()
                        openSingleCompressedStream(file, fmt).use { inp ->
                            FileOutputStream(out).use { fos ->
                                bytesDone += copyStream(inp, fos)
                            }
                        }
                        firstExtracted = out.absolutePath
                        extractedCount++
                        emitProgress(1, 1, out.name, bytesDone, force = true)
                    }
                }
            }

            emitProgress(extractedCount, extractedCount.coerceAtLeast(1), "", bytesDone, force = true)
            postOk(
                result,
                mapOf(
                    "destDir" to destRoot.absolutePath,
                    "extractedCount" to extractedCount,
                    "skippedCount" to skippedCount,
                    "firstExtractedPath" to (firstExtracted ?: "")
                )
            )
        } catch (e: InterruptedException) {
            postErr(result, "CANCELLED", "Extraction cancelled")
        } catch (e: UnsupportedRarV5Exception) {
            postErr(result, "RAR5_OR_ENCRYPTED", "RAR5 format is not natively supported")
        } catch (e: Exception) {
            if (isPasswordException(e)) {
                postErr(result, "WRONG_PASSWORD", "Incorrect or missing password")
            } else {
                postErr(result, "EXTRACT_ERR", e.message)
            }
        }
    }

    private fun hashKey(s: String): String {
        val md = MessageDigest.getInstance("SHA-1").digest(s.toByteArray())
        return md.joinToString("") { "%02x".format(it) }.take(16)
    }

    private fun extractSingleToTemp(
        path: String,
        entryPath: String,
        password: String?,
        result: MethodChannel.Result
    ) {
        val file = File(path)
        if (!file.exists()) {
            postErr(result, "NOT_FOUND", "Archive not found")
            return
        }
        val targetNorm = normEntry(entryPath)
        val tmpDir = File(context.cacheDir, "arc_preview/${hashKey("${file.absolutePath}_${file.lastModified()}_$targetNorm")}").apply { mkdirs() }
        val outFile = File(tmpDir, File(targetNorm).name.ifBlank { "entry" })
        if (outFile.exists() && outFile.length() > 0L) {
            postOk(result, outFile.absolutePath)
            return
        }
        val fmt = detectFormat(file)
        try {
            when (fmt) {
                "zip" -> {
                    val zf = ZipFile(file)
                    if (!password.isNullOrEmpty()) zf.setPassword(password.toCharArray())
                    val fh = zf.fileHeaders.firstOrNull { normEntry(it.fileName) == targetNorm }
                        ?: throw IllegalStateException("Entry not found")
                    zf.getInputStream(fh).use { inp ->
                        FileOutputStream(outFile).use { fos -> copyStream(inp, fos) }
                    }
                }
                "7z" -> {
                    val builder = SevenZFile.builder().setFile(file)
                    if (!password.isNullOrEmpty()) builder.setPassword(password.toCharArray())
                    var found = false
                    builder.get().use { szf ->
                        var e = szf.nextEntry
                        while (e != null) {
                            if (!e.isDirectory && normEntry(e.name) == targetNorm) {
                                val buf = ByteArray(64 * 1024)
                                FileOutputStream(outFile).use { fos ->
                                    while (true) {
                                        val r = szf.read(buf)
                                        if (r <= 0) break
                                        fos.write(buf, 0, r)
                                    }
                                }
                                found = true
                                break
                            }
                            e = szf.nextEntry
                        }
                    }
                    if (!found) throw IllegalStateException("Entry not found")
                }
                "rar" -> {
                    if (isRar5(file)) {
                        postErr(result, "RAR5_OR_ENCRYPTED", "RAR5 format is not natively supported")
                        return
                    }
                    Archive(file).use { arc ->
                        if (arc.isEncrypted) {
                            postErr(result, "RAR5_OR_ENCRYPTED", "Encrypted RAR")
                            return
                        }
                        val fh = arc.fileHeaders.firstOrNull { normEntry(it.fileName) == targetNorm }
                            ?: throw IllegalStateException("Entry not found")
                        FileOutputStream(outFile).use { fos -> arc.extractFile(fh, fos) }
                    }
                }
                "tar", "tar.gz", "tar.bz2", "tar.xz" -> {
                    var found = false
                    openSingleCompressedStream(file, fmt).use { cis ->
                        TarArchiveInputStream(cis).use { tais ->
                            var te = tais.nextEntry
                            while (te != null) {
                                if (!te.isDirectory && normEntry(te.name) == targetNorm) {
                                    FileOutputStream(outFile).use { fos -> copyStream(tais, fos) }
                                    found = true
                                    break
                                }
                                te = tais.nextEntry
                            }
                        }
                    }
                    if (!found) throw IllegalStateException("Entry not found")
                }
                "gz", "bz2", "xz" -> {
                    openSingleCompressedStream(file, fmt).use { inp ->
                        FileOutputStream(outFile).use { fos -> copyStream(inp, fos) }
                    }
                }
            }
            postOk(result, outFile.absolutePath)
        } catch (e: Exception) {
            if (isPasswordException(e)) {
                postErr(result, "WRONG_PASSWORD", "Incorrect or missing password")
            } else {
                postErr(result, "EXTRACT_ONE_ERR", e.message)
            }
        }
    }

    private fun testArchive(path: String, password: String?, result: MethodChannel.Result) {
        val file = File(path)
        if (!file.exists()) {
            postErr(result, "NOT_FOUND", "Archive not found")
            return
        }
        val fmt = detectFormat(file)
        var tested = 0
        var lastEntry = ""
        val sink = ByteArray(64 * 1024)
        try {
            when (fmt) {
                "zip" -> {
                    val zf = ZipFile(file)
                    if (!password.isNullOrEmpty()) zf.setPassword(password.toCharArray())
                    val headers = zf.fileHeaders.filter { !it.isDirectory }
                    for (fh in headers) {
                        if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                        lastEntry = fh.fileName
                        zf.getInputStream(fh).use { inp ->
                            while (inp.read(sink) > 0) {
                                if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                            }
                        }
                        tested++
                        emitProgress(tested, headers.size.coerceAtLeast(1), lastEntry, 0L)
                    }
                }
                "7z" -> {
                    val builder = SevenZFile.builder().setFile(file)
                    if (!password.isNullOrEmpty()) builder.setPassword(password.toCharArray())
                    builder.get().use { szf ->
                        var e = szf.nextEntry
                        while (e != null) {
                            if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                            if (!e.isDirectory) {
                                lastEntry = e.name
                                while (szf.read(sink) > 0) {
                                    if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                                }
                                tested++
                            }
                            e = szf.nextEntry
                        }
                    }
                }
                "rar" -> {
                    if (isRar5(file)) {
                        postErr(result, "RAR5_OR_ENCRYPTED", "RAR5 format is not natively supported")
                        return
                    }
                    Archive(file).use { arc ->
                        if (arc.isEncrypted) {
                            postErr(result, "RAR5_OR_ENCRYPTED", "Encrypted RAR")
                            return
                        }
                        val headers = arc.fileHeaders.filter { !it.isDirectory }
                        for (fh in headers) {
                            if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                            lastEntry = fh.fileName
                            val devNull = object : java.io.OutputStream() {
                                override fun write(b: Int) {}
                                override fun write(b: ByteArray, off: Int, len: Int) {}
                            }
                            arc.extractFile(fh, devNull)
                            tested++
                        }
                    }
                }
                "tar", "tar.gz", "tar.bz2", "tar.xz" -> {
                    openSingleCompressedStream(file, fmt).use { cis ->
                        TarArchiveInputStream(cis).use { tais ->
                            var te = tais.nextEntry
                            while (te != null) {
                                if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                                if (!te.isDirectory) {
                                    lastEntry = te.name
                                    while (tais.read(sink) > 0) {}
                                    tested++
                                }
                                te = tais.nextEntry
                            }
                        }
                    }
                }
                "gz", "bz2", "xz" -> {
                    lastEntry = singleUnpackedName(file, fmt)
                    openSingleCompressedStream(file, fmt).use { inp ->
                        while (inp.read(sink) > 0) {}
                    }
                    tested = 1
                }
            }
            postOk(result, mapOf("ok" to true, "testedCount" to tested, "failedEntry" to "", "error" to ""))
        } catch (e: Exception) {
            if (isPasswordException(e)) {
                postErr(result, "WRONG_PASSWORD", "Incorrect or missing password")
            } else {
                postOk(
                    result,
                    mapOf("ok" to false, "testedCount" to tested, "failedEntry" to lastEntry, "error" to (e.message ?: "Corrupted"))
                )
            }
        }
    }

    private fun collectSources(sourcePaths: List<String>): List<Pair<File, String>> {
        val out = ArrayList<Pair<File, String>>()
        fun walk(f: File, rel: String) {
            if (f.isDirectory) {
                val children = f.listFiles() ?: return
                for (c in children) {
                    walk(c, "$rel/${c.name}")
                }
            } else if (f.exists()) {
                out.add(f to rel)
            }
        }
        for (raw in sourcePaths) {
            val f = File(raw)
            if (f.exists()) walk(f, f.name)
        }
        return out
    }

    private fun createArchive(
        sourcePaths: List<String>,
        outPath: String,
        format: String,
        password: String?,
        compressionLevel: Int,
        result: MethodChannel.Result
    ) {
        val outFile = File(outPath)
        outFile.parentFile?.mkdirs()
        val items = collectSources(sourcePaths)
        if (items.isEmpty()) {
            postErr(result, "EMPTY", "No valid files selected")
            return
        }
        try {
            if (outFile.exists()) outFile.delete()
            when (format) {
                "zip" -> {
                    val zf = if (!password.isNullOrEmpty()) ZipFile(outFile, password.toCharArray()) else ZipFile(outFile)
                    val level = when (compressionLevel) {
                        0 -> CompressionLevel.FASTEST
                        2 -> CompressionLevel.ULTRA
                        else -> CompressionLevel.NORMAL
                    }
                    items.forEachIndexed { idx, (f, rel) ->
                        if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                        val params = ZipParameters().apply {
                            compressionMethod = CompressionMethod.DEFLATE
                            this.compressionLevel = level
                            fileNameInZip = rel
                            if (!password.isNullOrEmpty()) {
                                isEncryptFiles = true
                                encryptionMethod = EncryptionMethod.AES
                                aesKeyStrength = AesKeyStrength.KEY_STRENGTH_256
                            }
                        }
                        zf.addFile(f, params)
                        emitProgress(idx + 1, items.size, f.name, outFile.length())
                    }
                }
                "7z" -> {
                    SevenZOutputFile(outFile).use { szOut ->
                        val buf = ByteArray(64 * 1024)
                        items.forEachIndexed { idx, (f, rel) ->
                            if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                            val entry = szOut.createArchiveEntry(f, rel)
                            szOut.putArchiveEntry(entry)
                            FileInputStream(f).use { fis ->
                                while (true) {
                                    if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                                    val r = fis.read(buf)
                                    if (r <= 0) break
                                    szOut.write(buf, 0, r)
                                }
                            }
                            szOut.closeArchiveEntry()
                            emitProgress(idx + 1, items.size, f.name, outFile.length())
                        }
                        szOut.finish()
                    }
                }
                "tar.gz", "tgz" -> {
                    FileOutputStream(outFile).use { fos ->
                        BufferedOutputStream(fos, 64 * 1024).use { bos ->
                            GzipCompressorOutputStream(bos).use { gzos ->
                                TarArchiveOutputStream(gzos).use { taos ->
                                    taos.setLongFileMode(TarArchiveOutputStream.LONGFILE_POSIX)
                                    val buf = ByteArray(64 * 1024)
                                    items.forEachIndexed { idx, (f, rel) ->
                                        if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                                        val entry = TarArchiveEntry(f, rel)
                                        taos.putArchiveEntry(entry)
                                        FileInputStream(f).use { fis ->
                                            while (true) {
                                                if (cancelFlag.get()) throw InterruptedException("CANCELLED")
                                                val r = fis.read(buf)
                                                if (r <= 0) break
                                                taos.write(buf, 0, r)
                                            }
                                        }
                                        taos.closeArchiveEntry()
                                        emitProgress(idx + 1, items.size, f.name, outFile.length())
                                    }
                                    taos.finish()
                                }
                            }
                        }
                    }
                }
                else -> throw IllegalArgumentException("Unsupported archive format: $format")
            }
            emitProgress(items.size, items.size, outFile.name, outFile.length(), force = true)
            postOk(result, outFile.absolutePath)
        } catch (e: Exception) {
            try { outFile.delete() } catch (_: Exception) {}
            postErr(result, if (e is InterruptedException) "CANCELLED" else "CREATE_ERR", e.message)
        }
    }
}
