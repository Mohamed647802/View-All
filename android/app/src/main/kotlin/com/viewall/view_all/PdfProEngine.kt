package com.viewall.view_all

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.cos.COSString
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDDocumentNameDictionary
import com.tom_roush.pdfbox.pdmodel.PDEmbeddedFilesNameTreeNode
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.common.filespecification.PDComplexFileSpecification
import com.tom_roush.pdfbox.pdmodel.common.filespecification.PDEmbeddedFile
import com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission
import com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy
import com.tom_roush.pdfbox.pdmodel.font.PDType0Font
import com.tom_roush.pdfbox.pdmodel.graphics.color.PDColor
import com.tom_roush.pdfbox.pdmodel.graphics.color.PDDeviceRGB
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.state.RenderingMode
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationLink
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationRubberStamp
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationText
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotationTextMarkup
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAppearanceDictionary
import com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAppearanceStream
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDCheckBox
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDChoice
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDComboBox
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDField
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDListBox
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDRadioButton
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDTerminalField
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDTextField
import com.tom_roush.pdfbox.util.Matrix
import io.flutter.FlutterInjector
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Native PDF Pro engine backed by PDFBox-Android with disk-backed temp memory
 * (`MemoryUsageSetting.setupTempFileOnly()`) so very large PDFs do not OOM.
 */
class PdfProEngine(private val activity: Activity) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newFixedThreadPool(2)

    companion object {
        const val LAYER_EMBED_KEY = "__viewall_layer_v2.json"
        const val VA_ANNOT_PREFIX = "VA_"

        @Volatile
        private var initialized = false
    }

    private fun ensureInit() {
        if (!initialized) {
            synchronized(PdfProEngine::class.java) {
                if (!initialized) {
                    PDFBoxResourceLoader.init(activity.applicationContext)
                    initialized = true
                }
            }
        }
    }

    private fun postOk(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postErr(result: MethodChannel.Result, code: String, e: Throwable) {
        mainHandler.post { result.error(code, e.message ?: code, null) }
    }

    private fun openDoc(path: String, password: String?): PDDocument {
        ensureInit()
        return PDDocument.load(
            File(path),
            password ?: "",
            MemoryUsageSetting.setupTempFileOnly()
        )
    }

    private fun colorToPd(argb: Int): PDColor {
        val r = ((argb shr 16) and 0xFF) / 255f
        val g = ((argb shr 8) and 0xFF) / 255f
        val b = (argb and 0xFF) / 255f
        return PDColor(floatArrayOf(r, g, b), PDDeviceRGB.INSTANCE)
    }

    private fun readEmbeddedFilesMap(node: com.tom_roush.pdfbox.pdmodel.common.PDNameTreeNode<PDComplexFileSpecification>?): MutableMap<String, PDComplexFileSpecification> {
        val out = linkedMapOf<String, PDComplexFileSpecification>()
        if (node == null) return out
        try {
            node.names?.let { out.putAll(it) }
        } catch (_: Exception) {}
        try {
            node.kids?.forEach { kid -> out.putAll(readEmbeddedFilesMap(kid)) }
        } catch (_: Exception) {}
        return out
    }

    private fun findLayerJson(doc: PDDocument): String? {
        return try {
            val efNode = doc.documentCatalog.names?.embeddedFiles ?: return null
            val map = readEmbeddedFilesMap(efNode)
            val spec = map[LAYER_EMBED_KEY] ?: return null
            val ef = spec.embeddedFile ?: spec.embeddedFileUnicode ?: return null
            ef.createInputStream().use { it.readBytes().toString(Charsets.UTF_8) }
        } catch (_: Exception) {
            null
        }
    }

    private fun writeLayerJson(doc: PDDocument, layerJson: String?) {
        val catalog = doc.documentCatalog
        val namesDict = catalog.names ?: PDDocumentNameDictionary(catalog)
        val existing = readEmbeddedFilesMap(namesDict.embeddedFiles)
        existing.remove(LAYER_EMBED_KEY)

        if (!layerJson.isNullOrBlank()) {
            val bytes = layerJson.toByteArray(Charsets.UTF_8)
            val ef = PDEmbeddedFile(doc, ByteArrayInputStream(bytes))
            ef.subtype = "application/json"
            ef.size = bytes.size
            ef.creationDate = Calendar.getInstance()
            ef.modDate = Calendar.getInstance()

            val fs = PDComplexFileSpecification()
            fs.file = LAYER_EMBED_KEY
            fs.setFileUnicode(LAYER_EMBED_KEY)
            fs.embeddedFile = ef
            fs.embeddedFileUnicode = ef
            existing[LAYER_EMBED_KEY] = fs
        }

        if (existing.isEmpty()) {
            namesDict.embeddedFiles = null
        } else {
            val efTree = PDEmbeddedFilesNameTreeNode()
            efTree.names = existing
            namesDict.embeddedFiles = efTree
        }
        catalog.names = namesDict
    }

    private fun removeVaAnnotations(doc: PDDocument) {
        for (page in doc.pages) {
            try {
                val annots = page.annotations ?: continue
                annots.removeAll { it.annotationName?.startsWith(VA_ANNOT_PREFIX) == true }
            } catch (_: Exception) {}
        }
    }

    private fun formatCal(cal: Calendar?): String? {
        if (cal == null) return null
        return try {
            SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US).format(cal.time)
        } catch (_: Exception) {
            null
        }
    }

    private fun saveDocUnencrypted(doc: PDDocument, dstPath: String, hadPassword: Boolean) {
        if (hadPassword || doc.isEncrypted) {
            doc.isAllSecurityToBeRemoved = true
        }
        val outFile = File(dstPath)
        outFile.parentFile?.mkdirs()
        doc.save(outFile)
    }

    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "loadEmbeddedLayer" -> loadEmbeddedLayer(call, result)
            "saveVectorAnnotations" -> saveVectorAnnotations(call, result)
            "flattenPdf" -> flattenPdf(call, result)
            "encryptPdf" -> encryptPdf(call, result)
            "getMetadata" -> getMetadata(call, result)
            "setMetadata" -> setMetadata(call, result)
            "getFormFields" -> getFormFields(call, result)
            "fillFormFields" -> fillFormFields(call, result)
            "cropPages" -> cropPages(call, result)
            "resetCrop" -> resetCrop(call, result)
            "embedOcrSearchableLayer" -> embedOcrSearchableLayer(call, result)
            "applyTrueRedaction" -> applyTrueRedaction(call, result)
            "printPdf" -> printPdf(call, result)
            "openExternalUri" -> openExternalUri(call, result)
            else -> return false
        }
        return true
    }

    private fun loadEmbeddedLayer(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        val password = call.argument<String>("password")
        executor.execute {
            try {
                openDoc(path, password).use { doc ->
                    val layerJson = findLayerJson(doc)
                    var hasVa = false
                    for (page in doc.pages) {
                        if (page.annotations.any { it.annotationName?.startsWith(VA_ANNOT_PREFIX) == true }) {
                            hasVa = true
                            break
                        }
                    }
                    postOk(result, mapOf("layerJson" to layerJson, "hasVaAnnotations" to hasVa))
                }
            } catch (e: Exception) {
                postErr(result, "LOAD_LAYER_ERR", e)
            }
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun saveVectorAnnotations(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        val layerJson = call.argument<String>("layerJson") ?: ""
        val overlayPngPaths = call.argument<Map<Any, String>>("overlayPngPaths") ?: emptyMap()
        val textMarkups = call.argument<List<Map<String, Any?>>>("textMarkups") ?: emptyList()
        val stickyNotes = call.argument<List<Map<String, Any?>>>("stickyNotes") ?: emptyList()

        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    removeVaAnnotations(doc)

                    // 1. Native PDF Text Markups (Highlight / Underline / StrikeOut)
                    textMarkups.forEachIndexed { idx, tm ->
                        val pageIndex = (tm["pageIndex"] as? Number)?.toInt() ?: return@forEachIndexed
                        if (pageIndex !in 0 until doc.numberOfPages) return@forEachIndexed
                        val page = doc.getPage(pageIndex)
                        val box = page.cropBox ?: page.mediaBox
                        val subtypeStr = (tm["subtype"] as? String) ?: "Highlight"
                        val subtype = when (subtypeStr) {
                            "Underline" -> PDAnnotationTextMarkup.SUB_TYPE_UNDERLINE
                            "StrikeOut" -> PDAnnotationTextMarkup.SUB_TYPE_STRIKEOUT
                            else -> PDAnnotationTextMarkup.SUB_TYPE_HIGHLIGHT
                        }
                        val colorInt = (tm["color"] as? Number)?.toInt() ?: 0xFFFDD835.toInt()
                        val opacity = ((tm["opacity"] as? Number)?.toDouble() ?: 0.35).toFloat().coerceIn(0.05f, 1f)
                        val rawQuads = tm["quads"] as? List<List<Number>> ?: emptyList()
                        if (rawQuads.isEmpty()) return@forEachIndexed

                        val quadFloats = FloatArray(rawQuads.size * 8)
                        var minX = Float.MAX_VALUE
                        var minY = Float.MAX_VALUE
                        var maxX = -Float.MAX_VALUE
                        var maxY = -Float.MAX_VALUE

                        rawQuads.forEachIndexed { qIdx, q ->
                            if (q.size < 4) return@forEachIndexed
                            val l = q[0].toFloat().coerceIn(0f, 1f)
                            val t = q[1].toFloat().coerceIn(0f, 1f)
                            val r = q[2].toFloat().coerceIn(0f, 1f)
                            val b = q[3].toFloat().coerceIn(0f, 1f)
                            val x1 = box.lowerLeftX + l * box.width
                            val x2 = box.lowerLeftX + r * box.width
                            val yTop = box.lowerLeftY + (1f - t) * box.height
                            val yBot = box.lowerLeftY + (1f - b) * box.height
                            val off = qIdx * 8
                            quadFloats[off] = x1
                            quadFloats[off + 1] = yTop
                            quadFloats[off + 2] = x2
                            quadFloats[off + 3] = yTop
                            quadFloats[off + 4] = x1
                            quadFloats[off + 5] = yBot
                            quadFloats[off + 6] = x2
                            quadFloats[off + 7] = yBot
                            if (x1 < minX) minX = x1
                            if (x2 > maxX) maxX = x2
                            if (yBot < minY) minY = yBot
                            if (yTop > maxY) maxY = yTop
                        }

                        if (minX <= maxX && minY <= maxY) {
                            val annot = PDAnnotationTextMarkup(subtype)
                            annot.annotationName = "${VA_ANNOT_PREFIX}TM_$idx"
                            annot.quadPoints = quadFloats
                            annot.rectangle = PDRectangle(minX, minY, (maxX - minX).coerceAtLeast(1f), (maxY - minY).coerceAtLeast(1f))
                            annot.color = colorToPd(colorInt)
                            annot.constantOpacity = opacity
                            annot.isPrinted = true
                            try { annot.constructAppearances(doc) } catch (_: Exception) {}
                            page.annotations.add(annot)
                        }
                    }

                    // 2. Native Sticky Note Metadata Annotations
                    stickyNotes.forEachIndexed { idx, sn ->
                        val pageIndex = (sn["pageIndex"] as? Number)?.toInt() ?: return@forEachIndexed
                        if (pageIndex !in 0 until doc.numberOfPages) return@forEachIndexed
                        val page = doc.getPage(pageIndex)
                        val box = page.cropBox ?: page.mediaBox
                        val nx = ((sn["x"] as? Number)?.toFloat() ?: 0.5f).coerceIn(0f, 1f)
                        val ny = ((sn["y"] as? Number)?.toFloat() ?: 0.5f).coerceIn(0f, 1f)
                        val px = box.lowerLeftX + nx * box.width
                        val py = box.lowerLeftY + (1f - ny) * box.height
                        val title = sn["title"] as? String ?: "Note"
                        val text = sn["text"] as? String ?: ""
                        val colorInt = (sn["color"] as? Number)?.toInt() ?: 0xFFFFF59D.toInt()

                        val note = PDAnnotationText()
                        note.annotationName = "${VA_ANNOT_PREFIX}NOTE_$idx"
                        note.titlePopup = title
                        note.contents = text
                        note.color = colorToPd(colorInt)
                        note.rectangle = PDRectangle(px - 10f, py - 10f, 20f, 20f)
                        note.isPrinted = false
                        page.annotations.add(note)
                    }

                    // 3. Transparent Vector-Overlay Stamp Annotations (preserves underlying PDF text!)
                    for ((k, pngPath) in overlayPngPaths) {
                        val pageIndex = when (k) {
                            is Number -> k.toInt()
                            is String -> k.toIntOrNull() ?: continue
                            else -> continue
                        }
                        if (pageIndex !in 0 until doc.numberOfPages) continue
                        val imgFile = File(pngPath)
                        if (!imgFile.exists() || imgFile.length() == 0L) continue
                        val bmp = BitmapFactory.decodeFile(pngPath) ?: continue
                        val pdImage = try {
                            LosslessFactory.createFromImage(doc, bmp)
                        } finally {
                            bmp.recycle()
                        }

                        val page = doc.getPage(pageIndex)
                        val box = page.cropBox ?: page.mediaBox
                        val appStream = PDAppearanceStream(doc)
                        appStream.bBox = PDRectangle(0f, 0f, box.width, box.height)
                        appStream.resources = PDResources()
                        PDPageContentStream(doc, appStream).use { cs ->
                            cs.drawImage(pdImage, 0f, 0f, box.width, box.height)
                        }
                        val apDict = PDAppearanceDictionary()
                        apDict.setNormalAppearance(appStream)

                        val stamp = PDAnnotationRubberStamp()
                        stamp.annotationName = "${VA_ANNOT_PREFIX}OVERLAY_$pageIndex"
                        stamp.rectangle = box
                        stamp.appearance = apDict
                        stamp.isPrinted = true
                        stamp.isReadOnly = true
                        page.annotations.add(stamp)
                    }

                    // 4. Embed lossless re-editable View All JSON layer
                    writeLayerJson(doc, layerJson)

                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "SAVE_VECTOR_ERR", e)
            }
        }
    }

    private fun flattenPdf(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    try {
                        doc.documentCatalog.acroForm?.flatten()
                    } catch (_: Exception) {}

                    for (page in doc.pages) {
                        val annots = page.annotations ?: continue
                        val toKeep = mutableListOf<com.tom_roush.pdfbox.pdmodel.interactive.annotation.PDAnnotation>()
                        for (annot in annots) {
                            if (annot is PDAnnotationLink) {
                                toKeep.add(annot)
                                continue
                            }
                            val ap = try { annot.normalAppearanceStream } catch (_: Exception) { null }
                            val rect = try { annot.rectangle } catch (_: Exception) { null }
                            if (ap != null && rect != null && rect.width > 0f && rect.height > 0f) {
                                try {
                                    PDPageContentStream(
                                        doc,
                                        page,
                                        PDPageContentStream.AppendMode.APPEND,
                                        true,
                                        true
                                    ).use { cs ->
                                        cs.saveGraphicsState()
                                        val bbox = ap.bBox ?: PDRectangle(0f, 0f, rect.width, rect.height)
                                        val sx = if (bbox.width > 0f) rect.width / bbox.width else 1f
                                        val sy = if (bbox.height > 0f) rect.height / bbox.height else 1f
                                        val tx = rect.lowerLeftX - bbox.lowerLeftX * sx
                                        val ty = rect.lowerLeftY - bbox.lowerLeftY * sy
                                        cs.transform(Matrix(sx, 0f, 0f, sy, tx, ty))
                                        cs.drawForm(ap)
                                        cs.restoreGraphicsState()
                                    }
                                } catch (_: Exception) {}
                            }
                        }
                        page.annotations = toKeep
                    }

                    writeLayerJson(doc, null)
                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "FLATTEN_ERR", e)
            }
        }
    }

    private fun encryptPdf(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        val userPw = call.argument<String>("userPassword") ?: ""
        val ownerPw = call.argument<String>("ownerPassword") ?: ""
        val allowPrint = call.argument<Boolean>("allowPrint") ?: true
        val allowCopy = call.argument<Boolean>("allowCopy") ?: true
        val allowModify = call.argument<Boolean>("allowModify") ?: false

        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    doc.isAllSecurityToBeRemoved = false
                    val ap = AccessPermission().apply {
                        setCanPrint(allowPrint)
                        setCanPrintDegraded(allowPrint)
                        setCanExtractContent(allowCopy)
                        setCanExtractForAccessibility(allowCopy)
                        setCanModify(allowModify)
                        setCanModifyAnnotations(allowModify)
                        setCanFillInForm(allowModify)
                        setCanAssembleDocument(allowModify)
                    }
                    val effOwner = ownerPw.ifEmpty { userPw }
                    val spp = StandardProtectionPolicy(effOwner, userPw, ap)
                    val outFile = File(dstPath)
                    outFile.parentFile?.mkdirs()
                    try {
                        spp.encryptionKeyLength = 256
                        doc.protect(spp)
                        doc.save(outFile)
                    } catch (_: Exception) {
                        spp.encryptionKeyLength = 128
                        doc.protect(spp)
                        doc.save(outFile)
                    }
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "ENCRYPT_ERR", e)
            }
        }
    }

    private fun getMetadata(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        val password = call.argument<String>("password")
        executor.execute {
            try {
                openDoc(path, password).use { doc ->
                    val info = doc.documentInformation
                    val hasLayer = !findLayerJson(doc).isNullOrBlank()
                    val map = mapOf<String, Any?>(
                        "title" to (info?.title ?: ""),
                        "author" to (info?.author ?: ""),
                        "subject" to (info?.subject ?: ""),
                        "keywords" to (info?.keywords ?: ""),
                        "creator" to (info?.creator ?: ""),
                        "producer" to (info?.producer ?: ""),
                        "creationDate" to formatCal(info?.creationDate),
                        "modDate" to formatCal(info?.modificationDate),
                        "pageCount" to doc.numberOfPages,
                        "version" to String.format(Locale.US, "%.1f", doc.version),
                        "isEncrypted" to doc.isEncrypted,
                        "hasVectorLayer" to hasLayer
                    )
                    postOk(result, map)
                }
            } catch (e: Exception) {
                postErr(result, "META_GET_ERR", e)
            }
        }
    }

    private fun setMetadata(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        val meta = call.argument<Map<String, String?>>("meta") ?: emptyMap()
        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    val info = doc.documentInformation
                    if (meta.containsKey("title")) info.title = meta["title"] ?: ""
                    if (meta.containsKey("author")) info.author = meta["author"] ?: ""
                    if (meta.containsKey("subject")) info.subject = meta["subject"] ?: ""
                    if (meta.containsKey("keywords")) info.keywords = meta["keywords"] ?: ""
                    if (meta.containsKey("creator")) info.creator = meta["creator"] ?: ""
                    if (meta.containsKey("producer")) info.producer = meta["producer"] ?: ""
                    info.modificationDate = Calendar.getInstance()
                    doc.documentInformation = info
                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "META_SET_ERR", e)
            }
        }
    }

    private fun getFormFields(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        val password = call.argument<String>("password")
        executor.execute {
            try {
                openDoc(path, password).use { doc ->
                    val acro = doc.documentCatalog.acroForm
                    if (acro == null) {
                        postOk(result, emptyList<Map<String, Any?>>())
                        return@use
                    }
                    val pageIdxMap = HashMap<com.tom_roush.pdfbox.cos.COSDictionary, Int>()
                    for (i in 0 until doc.numberOfPages) {
                        pageIdxMap[doc.getPage(i).cosObject] = i
                    }

                    val out = mutableListOf<Map<String, Any?>>()
                    for (field in acro.fieldTree) {
                        if (field !is PDTerminalField) continue
                        val fieldType = when (field) {
                            is PDTextField -> "text"
                            is PDCheckBox -> "checkbox"
                            is PDRadioButton -> "radio"
                            is PDComboBox -> "combo"
                            is PDListBox -> "listbox"
                            else -> continue
                        }
                        val options = when (field) {
                            is PDChoice -> try { field.options ?: emptyList() } catch (_: Exception) { emptyList() }
                            is PDRadioButton -> try { field.exportValues ?: emptyList() } catch (_: Exception) { emptyList() }
                            else -> emptyList()
                        }
                        val widgetsList = mutableListOf<Map<String, Any?>>()
                        for (w in field.widgets) {
                            val pObj = try { w.page } catch (_: Exception) { null }
                            val pIdx = pObj?.let { pageIdxMap[it.cosObject] } ?: 0
                            if (pIdx !in 0 until doc.numberOfPages) continue
                            val page = doc.getPage(pIdx)
                            val box = page.cropBox ?: page.mediaBox
                            val r = w.rectangle ?: continue
                            if (box.width <= 0f || box.height <= 0f) continue
                            val left = ((r.lowerLeftX - box.lowerLeftX) / box.width).coerceIn(0f, 1f)
                            val top = (1f - (r.upperRightY - box.lowerLeftY) / box.height).coerceIn(0f, 1f)
                            val width = (r.width / box.width).coerceIn(0.01f, 1f - left)
                            val height = (r.height / box.height).coerceIn(0.01f, 1f - top)
                            widgetsList.add(
                                mapOf(
                                    "pageIndex" to pIdx,
                                    "left" to left.toDouble(),
                                    "top" to top.toDouble(),
                                    "width" to width.toDouble(),
                                    "height" to height.toDouble()
                                )
                            )
                        }
                        val checked = (field as? PDCheckBox)?.let {
                            try { it.isChecked } catch (_: Exception) { false }
                        } ?: false
                        val valueStr = try { field.valueAsString ?: "" } catch (_: Exception) { "" }
                        out.add(
                            mapOf(
                                "name" to (field.fullyQualifiedName ?: ""),
                                "label" to (field.alternateFieldName?.takeIf { it.isNotBlank() }
                                    ?: field.partialName?.takeIf { it.isNotBlank() }
                                    ?: field.fullyQualifiedName ?: ""),
                                "type" to fieldType,
                                "value" to valueStr,
                                "checked" to checked,
                                "readOnly" to field.isReadOnly,
                                "multiline" to ((field as? PDTextField)?.isMultiline == true),
                                "options" to options,
                                "widgets" to widgetsList
                            )
                        )
                    }
                    postOk(result, out)
                }
            } catch (e: Exception) {
                postErr(result, "FORM_GET_ERR", e)
            }
        }
    }

    private fun fillFormFields(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        val values = call.argument<Map<String, Any?>>("values") ?: emptyMap()

        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    val acro = doc.documentCatalog.acroForm
                    if (acro == null) {
                        saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                        postOk(result, true)
                        return@use
                    }
                    acro.setNeedAppearances(true)
                    for ((name, rawVal) in values) {
                        val field: PDField = acro.getField(name) ?: continue
                        if (field.isReadOnly) continue
                        try {
                            when (field) {
                                is PDCheckBox -> {
                                    val on = rawVal == true || rawVal?.toString()?.equals("true", ignoreCase = true) == true
                                    if (on) field.check() else field.unCheck()
                                }
                                is PDChoice -> {
                                    field.setValue(rawVal?.toString() ?: "")
                                }
                                else -> {
                                    field.setValue(rawVal?.toString() ?: "")
                                }
                            }
                        } catch (_: Exception) {
                            // Fallback for Arabic/Unicode text when the form's default font lacks glyphs.
                            field.cosObject.setItem(COSName.V, COSString(rawVal?.toString() ?: ""))
                            acro.setNeedAppearances(true)
                        }
                    }
                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "FORM_FILL_ERR", e)
            }
        }
    }

    private fun cropPages(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        val leftPct = (call.argument<Double>("leftPct") ?: 0.0).toFloat().coerceIn(0f, 0.45f)
        val topPct = (call.argument<Double>("topPct") ?: 0.0).toFloat().coerceIn(0f, 0.45f)
        val rightPct = (call.argument<Double>("rightPct") ?: 0.0).toFloat().coerceIn(0f, 0.45f)
        val bottomPct = (call.argument<Double>("bottomPct") ?: 0.0).toFloat().coerceIn(0f, 0.45f)
        val scope = call.argument<String>("scope") ?: "all"
        val currentPage = call.argument<Int>("currentPage") ?: 1

        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    for (i in 0 until doc.numberOfPages) {
                        val pageNum = i + 1
                        val apply = when (scope) {
                            "current" -> pageNum == currentPage
                            "odd" -> pageNum % 2 == 1
                            "even" -> pageNum % 2 == 0
                            else -> true
                        }
                        if (!apply) continue
                        val page = doc.getPage(i)
                        val base = page.mediaBox
                        val llx = base.lowerLeftX + leftPct * base.width
                        val lly = base.lowerLeftY + bottomPct * base.height
                        val w = (1f - leftPct - rightPct).coerceAtLeast(0.15f) * base.width
                        val h = (1f - topPct - bottomPct).coerceAtLeast(0.15f) * base.height
                        page.cropBox = PDRectangle(llx, lly, w, h)
                    }
                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "CROP_ERR", e)
            }
        }
    }

    private fun resetCrop(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    for (page in doc.pages) {
                        page.cropBox = page.mediaBox
                    }
                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "RESET_CROP_ERR", e)
            }
        }
    }

    private fun loadBundledArabicFont(doc: PDDocument): PDType0Font? {
        return try {
            val loader = FlutterInjector.instance().flutterLoader()
            val assetKey = loader.getLookupKeyForAsset("assets/fonts/Amiri-Regular.ttf")
            activity.assets.open(assetKey).use { stream ->
                PDType0Font.load(doc, stream, false)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun sanitizeForFont(font: PDType0Font, raw: String): String {
        val sb = StringBuilder()
        for (ch in raw) {
            if (ch == '\n' || ch == '\r' || ch == '\t') continue
            try {
                font.encode(ch.toString())
                sb.append(ch)
            } catch (_: Exception) {
            }
        }
        return sb.toString()
    }

    private fun writeInvisibleWords(
        doc: PDDocument,
        page: PDPage,
        font: PDType0Font,
        words: List<Map<String, Any?>>
    ) {
        if (words.isEmpty()) return
        val box = page.cropBox ?: page.mediaBox
        PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
            cs.setRenderingMode(RenderingMode.NEITHER)
            for (w in words) {
                val rawText = (w["text"] as? String)?.trim() ?: continue
                val safe = sanitizeForFont(font, rawText)
                if (safe.isEmpty()) continue
                val x0 = ((w["x0"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f)
                val y0 = ((w["y0"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f)
                val y1 = ((w["y1"] as? Number)?.toFloat() ?: (y0 + 0.02f)).coerceIn(y0, 1f)
                val px = box.lowerLeftX + x0 * box.width
                val py = box.lowerLeftY + (1f - y1) * box.height
                val fs = ((y1 - y0) * box.height * 0.82f).coerceIn(4f, 72f)
                try {
                    cs.beginText()
                    cs.setFont(font, fs)
                    cs.newLineAtOffset(px, py)
                    cs.showText(safe)
                    cs.endText()
                } catch (_: Exception) {
                }
            }
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun embedOcrSearchableLayer(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        val pagesWords = call.argument<Map<Any, List<Map<String, Any?>>>>("pagesWords") ?: emptyMap()

        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    val font = loadBundledArabicFont(doc)
                        ?: throw IllegalStateException("Bundled OCR font missing")
                    for ((k, words) in pagesWords) {
                        val pageIdx = when (k) {
                            is Number -> k.toInt()
                            is String -> k.toIntOrNull() ?: continue
                            else -> continue
                        }
                        if (pageIdx !in 0 until doc.numberOfPages) continue
                        writeInvisibleWords(doc, doc.getPage(pageIdx), font, words)
                    }
                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "OCR_EMBED_ERR", e)
            }
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun applyTrueRedaction(call: MethodCall, result: MethodChannel.Result) {
        val srcPath = call.argument<String>("srcPath") ?: ""
        val dstPath = call.argument<String>("dstPath") ?: ""
        val password = call.argument<String>("password")
        val redactedPages = call.argument<Map<Any, Map<String, Any?>>>("redactedPages") ?: emptyMap()
        val updatedLayerJson = call.argument<String>("updatedLayerJson")

        executor.execute {
            try {
                openDoc(srcPath, password).use { doc ->
                    val hasAnyWords = redactedPages.values.any {
                        !(it["safeWords"] as? List<*>).isNullOrEmpty()
                    }
                    val font = if (hasAnyWords) loadBundledArabicFont(doc) else null

                    val targetPages = linkedMapOf<Int, Map<String, Any?>>()
                    for ((k, spec) in redactedPages) {
                        val idx = when (k) {
                            is Number -> k.toInt()
                            is String -> k.toIntOrNull() ?: continue
                            else -> continue
                        }
                        if (idx in 0 until doc.numberOfPages) targetPages[idx] = spec
                    }

                    // Build replacement page tree with zero original objects/text/links on redacted pages.
                    for ((idx, spec) in targetPages) {
                        val jpegPath = spec["jpegPath"] as? String ?: continue
                        val oldPage = doc.getPage(idx)
                        val oldBox = oldPage.cropBox ?: oldPage.mediaBox
                        val wPt = (spec["widthPt"] as? Number)?.toFloat() ?: oldBox.width
                        val hPt = (spec["heightPt"] as? Number)?.toFloat() ?: oldBox.height
                        val newPage = PDPage(PDRectangle(wPt, hPt))

                        FileInputStream(File(jpegPath)).use { fis ->
                            val pdImg = JPEGFactory.createFromStream(doc, fis)
                            PDPageContentStream(doc, newPage).use { cs ->
                                cs.drawImage(pdImg, 0f, 0f, wPt, hPt)
                            }
                        }

                        val safeWords = spec["safeWords"] as? List<Map<String, Any?>> ?: emptyList()
                        if (font != null && safeWords.isNotEmpty()) {
                            writeInvisibleWords(doc, newPage, font, safeWords)
                        }

                        doc.pages.insertAfter(newPage, oldPage)
                        doc.pages.remove(oldPage)
                    }

                    writeLayerJson(doc, updatedLayerJson)
                    saveDocUnencrypted(doc, dstPath, !password.isNullOrEmpty())
                    postOk(result, true)
                }
            } catch (e: Exception) {
                postErr(result, "REDACT_ERR", e)
            }
        }
    }

    private fun printPdf(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: ""
        val jobName = call.argument<String>("jobName") ?: "View All PDF"
        mainHandler.post {
            try {
                val file = File(path)
                if (!file.exists()) {
                    result.error("PRINT_ERR", "File not found", null)
                    return@post
                }
                val pm = activity.getSystemService(Context.PRINT_SERVICE) as PrintManager
                val adapter = object : PrintDocumentAdapter() {
                    override fun onLayout(
                        oldAttributes: PrintAttributes?,
                        newAttributes: PrintAttributes?,
                        cancellationSignal: CancellationSignal?,
                        callback: LayoutResultCallback?,
                        extras: Bundle?
                    ) {
                        if (cancellationSignal?.isCanceled == true) {
                            callback?.onLayoutCancelled()
                            return
                        }
                        val info = PrintDocumentInfo.Builder(jobName)
                            .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                            .setPageCount(PrintDocumentInfo.PAGE_COUNT_UNKNOWN)
                            .build()
                        callback?.onLayoutFinished(info, true)
                    }

                    override fun onWrite(
                        pages: Array<out PageRange>?,
                        destination: ParcelFileDescriptor?,
                        cancellationSignal: CancellationSignal?,
                        callback: WriteResultCallback?
                    ) {
                        if (destination == null) {
                            callback?.onWriteFailed("Missing destination")
                            return
                        }
                        try {
                            FileInputStream(file).use { input ->
                                FileOutputStream(destination.fileDescriptor).use { output ->
                                    val buf = ByteArray(64 * 1024)
                                    while (true) {
                                        if (cancellationSignal?.isCanceled == true) {
                                            callback?.onWriteCancelled()
                                            return
                                        }
                                        val n = input.read(buf)
                                        if (n <= 0) break
                                        output.write(buf, 0, n)
                                    }
                                    output.flush()
                                }
                            }
                            callback?.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                        } catch (e: Exception) {
                            callback?.onWriteFailed(e.message)
                        }
                    }
                }
                pm.print(jobName, adapter, PrintAttributes.Builder().build())
                result.success(true)
            } catch (e: Exception) {
                result.error("PRINT_ERR", e.message, null)
            }
        }
    }

    private fun openExternalUri(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url") ?: ""
        mainHandler.post {
            try {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(intent)
                result.success(true)
            } catch (e: Exception) {
                result.error("URI_ERR", e.message, null)
            }
        }
    }

    fun shutdown() {
        executor.shutdownNow()
    }
}
