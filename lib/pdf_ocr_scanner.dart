import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:permission_handler/permission_handler.dart';
import 'core.dart';
import 'pdf_convert.dart';
import 'pdf_pro_tools.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'tts_helper.dart';
import 'universal_save.dart';
import 'viewers.dart';

/// Parses Tesseract HOCR word spans into normalized `(x0, y0, x1, y1)` page coordinates.
List<Map<String, dynamic>> _parseHocrWords(String hocr, int imgW, int imgH) {
  if (imgW <= 0 || imgH <= 0 || hocr.trim().isEmpty) return const [];
  final doc = html_parser.parse(hocr);
  final bboxRx = RegExp(r'bbox\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)');
  final out = <Map<String, dynamic>>[];
  for (final el in doc.querySelectorAll('span.ocrx_word')) {
    final text = el.text.trim();
    if (text.isEmpty) continue;
    final title = el.attributes['title'] ?? '';
    final m = bboxRx.firstMatch(title);
    if (m == null) continue;
    final x0 = int.parse(m.group(1)!) / imgW;
    final y0 = int.parse(m.group(2)!) / imgH;
    final x1 = int.parse(m.group(3)!) / imgW;
    final y1 = int.parse(m.group(4)!) / imgH;
    if (x1 <= x0 || y1 <= y0) continue;
    out.add({
      'text': text,
      'x0': x0.clamp(0.0, 1.0),
      'y0': y0.clamp(0.0, 1.0),
      'x1': x1.clamp(0.0, 1.0),
      'y1': y1.clamp(0.0, 1.0),
    });
  }
  return out;
}

// ───────────────────────── Offline Arabic + English OCR Screen ─────────────────────────

class PdfOcrScreen extends StatefulWidget {
  final String pdfPath;
  final int initialPage;
  final String? password;
  const PdfOcrScreen(this.pdfPath, {this.initialPage = 1, this.password, super.key});

  @override
  State<PdfOcrScreen> createState() => _PdfOcrScreenState();
}

class _PdfOcrScreenState extends State<PdfOcrScreen> {
  String _lang = 'ara+eng';
  String _scope = 'current';
  final _rangeCtrl = TextEditingController();
  bool _running = false;
  bool _cancelReq = false;
  String _status = '';
  double _progress = 0;
  String _extracted = '';
  int _totalPages = 1;

  @override
  void initState() {
    super.initState();
    _loadCount();
  }

  Future<void> _loadCount() async {
    try {
      final doc = await PdfDocument.openFile(widget.pdfPath, passwordProvider: () async => widget.password);
      try {
        if (mounted) {
          setState(() {
            _totalPages = doc.pages.length;
            _rangeCtrl.text = '1-${math.min(5, _totalPages)}';
          });
        }
      } finally {
        doc.dispose();
      }
    } catch (_) {}
  }

  List<int> _targetPages() {
    return switch (_scope) {
      'all' => List.generate(_totalPages, (i) => i + 1),
      'range' => parseRanges(_rangeCtrl.text, _totalPages),
      _ => [widget.initialPage.clamp(1, _totalPages)],
    };
  }

  Future<void> _runTextOcr() async {
    final pages = _targetPages();
    if (pages.isEmpty) {
      notifyCmd(context, tr('نطاق الصفحات غير صالح', 'Invalid page range'), icon: Icons.warning_amber);
      return;
    }
    setState(() {
      _running = true;
      _cancelReq = false;
      _progress = 0;
      _extracted = '';
      _status = tr('جاري تجهيز محرك OCR...', 'Starting offline OCR...');
    });
    final cache = await getTemporaryDirectory();
    final tmpDir = Directory(p.join(cache.path, 'ocr_tmp'));
    await tmpDir.create(recursive: true);
    final sb = StringBuffer();
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openFile(widget.pdfPath, passwordProvider: () async => widget.password);
      for (var i = 0; i < pages.length; i++) {
        if (_cancelReq || !mounted) break;
        final pn = pages[i];
        setState(() {
          _progress = i / pages.length;
          _status = '${tr('جاري قراءة الصفحة', 'Recognizing page')} $pn (${i + 1}/${pages.length})...';
        });
        final pg = doc.pages[pn - 1];
        final sc = math.min(2.6, 1850 / math.max(pg.width, pg.height));
        final rendered = await renderPage(pg, sc);
        if (rendered == null) continue;
        final im = await rendered.createImage();
        final bd = await im.toByteData(format: ui.ImageByteFormat.png);
        im.dispose();
        rendered.dispose();
        if (bd == null) continue;
        final pngFile = File(p.join(tmpDir.path, 'p_${DateTime.now().microsecondsSinceEpoch}.png'));
        await pngFile.writeAsBytes(bd.buffer.asUint8List(), flush: true);
        try {
          final txt = await FlutterTesseractOcr.extractText(
            pngFile.path,
            language: _lang,
            args: {'psm': '3', 'preserve_interword_spaces': '1'},
          );
          if (txt.trim().isNotEmpty) {
            if (pages.length > 1) sb.writeln('─── ${t('page')} $pn ───');
            sb.writeln(txt.trim());
            sb.writeln();
          }
        } finally {
          try {
            if (await pngFile.exists()) await pngFile.delete();
          } catch (_) {}
        }
      }
      if (mounted) {
        setState(() {
          _extracted = sb.toString().trim();
          _progress = 1.0;
          _status = _extracted.isEmpty
              ? tr('لم يتم التعرف على نص واضح', 'No clear text detected')
              : tr('اكتمل التعرف الضوئي بنجاح', 'OCR completed');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _status = '${tr('خطأ', 'Error')}: $e');
      }
    } finally {
      doc?.dispose();
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _makeSearchablePdf() async {
    final pages = _targetPages();
    if (pages.isEmpty) {
      notifyCmd(context, tr('نطاق الصفحات غير صالح', 'Invalid page range'), icon: Icons.warning_amber);
      return;
    }
    final target = await resolveSaveTarget(context, widget.pdfPath, suffix: '_searchable');
    if (target == null || !mounted) return;

    setState(() {
      _running = true;
      _cancelReq = false;
      _progress = 0;
      _status = tr('جاري بناء طبقة نص قابلة للبحث...', 'Building searchable OCR layer...');
    });
    final cache = await getTemporaryDirectory();
    final tmpDir = Directory(p.join(cache.path, 'ocr_tmp'));
    await tmpDir.create(recursive: true);
    final pagesWords = <int, List<Map<String, dynamic>>>{};
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openFile(widget.pdfPath, passwordProvider: () async => widget.password);
      for (var i = 0; i < pages.length; i++) {
        if (_cancelReq || !mounted) break;
        final pn = pages[i];
        setState(() {
          _progress = i / (pages.length + 1);
          _status = '${tr('تحليل الصفحة', 'Scanning page')} $pn (${i + 1}/${pages.length})...';
        });
        final pg = doc.pages[pn - 1];
        final sc = math.min(2.6, 1850 / math.max(pg.width, pg.height));
        final rendered = await renderPage(pg, sc);
        if (rendered == null) continue;
        final im = await rendered.createImage();
        final iw = im.width, ih = im.height;
        final bd = await im.toByteData(format: ui.ImageByteFormat.png);
        im.dispose();
        rendered.dispose();
        if (bd == null) continue;
        final pngFile = File(p.join(tmpDir.path, 'h_${DateTime.now().microsecondsSinceEpoch}.png'));
        await pngFile.writeAsBytes(bd.buffer.asUint8List(), flush: true);
        try {
          final hocr = await FlutterTesseractOcr.extractHocr(
            pngFile.path,
            language: _lang,
            args: {'psm': '3', 'preserve_interword_spaces': '1'},
          );
          final words = _parseHocrWords(hocr, iw, ih);
          if (words.isNotEmpty) pagesWords[pn - 1] = words;
        } finally {
          try {
            if (await pngFile.exists()) await pngFile.delete();
          } catch (_) {}
        }
      }
      doc.dispose();
      doc = null;
      if (_cancelReq || pagesWords.isEmpty) {
        if (mounted) {
          setState(() => _status = _cancelReq
              ? tr('تم الإلغاء', 'Cancelled')
              : tr('لم تُكتشف كلمات لإضافتها', 'No words detected'));
        }
        return;
      }
      setState(() {
        _progress = 0.92;
        _status = tr('جاري حفظ PDF القابل للبحث...', 'Saving Searchable PDF...');
      });
      final saved = await PdfProChannel.runStagingSave(
        srcPath: widget.pdfPath,
        target: target,
        action: (tmp) => PdfProChannel.embedOcrSearchableLayer(
          srcPath: widget.pdfPath,
          dstPath: tmp,
          password: widget.password,
          pagesWords: pagesWords,
        ),
      );
      if (mounted) {
        setState(() {
          _progress = 1.0;
          _status = '${tr('تم الحفظ بنجاح', 'Saved')}: ${p.basename(saved.path)}';
        });
        notifySaveResult(context, saved);
        Navigator.pop(context, saved.path);
      }
    } catch (e) {
      if (mounted) setState(() => _status = '${tr('خطأ', 'Error')}: $e');
    } finally {
      doc?.dispose();
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  void dispose() {
    _cancelReq = true;
    _rangeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('الذكاء الضوئي OCR (عربي + إنجليزي)', 'Offline OCR (AR + EN)'))),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(p.basename(widget.pdfPath), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.blueGrey)),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'ara+eng', label: Text(tr('عربي + إنجليزي', 'AR + EN'))),
              ButtonSegment(value: 'ara', label: Text(tr('عربي', 'Arabic'))),
              ButtonSegment(value: 'eng', label: Text(tr('إنجليزي', 'English'))),
            ],
            selected: {_lang},
            onSelectionChanged: _running ? null : (s) => setState(() => _lang = s.first),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'current', label: Text('${tr('الحالية', 'Page')} ${widget.initialPage}')),
              ButtonSegment(value: 'range', label: Text(tr('نطاق', 'Range'))),
              ButtonSegment(value: 'all', label: Text('${tr('الكل', 'All')} ($_totalPages)')),
            ],
            selected: {_scope},
            onSelectionChanged: _running ? null : (s) => setState(() => _scope = s.first),
          ),
          if (_scope == 'range')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(
                controller: _rangeCtrl,
                enabled: !_running,
                decoration: InputDecoration(
                  labelText: tr('مثال: 1-5, 8', 'Example: 1-5, 8'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(Icons.text_snippet_rounded),
                label: Text(tr('استخراج النص', 'Extract Text')),
                onPressed: _running ? null : _runTextOcr,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.find_in_page_rounded),
                label: Text(tr('تحويل لقابل للبحث', 'Searchable PDF')),
                onPressed: _running ? null : _makeSearchablePdf,
              ),
            ),
          ]),
          if (_running) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            Row(children: [
              Expanded(child: Text(_status, style: const TextStyle(fontSize: 12))),
              TextButton(onPressed: () => setState(() => _cancelReq = true), child: Text(t('cancel'))),
            ]),
          ] else if (_status.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_status, style: const TextStyle(fontSize: 12.5, color: Colors.blueGrey)),
          ],
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(12),
              ),
              child: _extracted.isEmpty
                  ? Center(
                      child: Text(
                        tr('يعمل بدون إنترنت بالكامل.\nاختر «استخراج النص» أو «تحويل لقابل للبحث».', 'Runs 100% offline.\nPick Extract Text or Searchable PDF.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.grey),
                      ),
                    )
                  : SingleChildScrollView(child: SelectableText(_extracted, style: const TextStyle(fontSize: 14, height: 1.5))),
            ),
          ),
          if (_extracted.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.copy, size: 17),
                label: Text(tr('نسخ الكل', 'Copy all')),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _extracted));
                  notifyCmd(context, tr('تم نسخ النص', 'Text copied'), icon: Icons.copy);
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.volume_up, size: 17),
                label: Text(tr('قراءة صوتية', 'Read aloud')),
                onPressed: () => TtsController.instance.speak(_extracted),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.save, size: 17),
                label: Text(tr('حفظ TXT', 'Save TXT')),
                onPressed: () async {
                  final out = await uniquePath(await outDirPath(), '${p.basenameWithoutExtension(widget.pdfPath)}_ocr.txt');
                  final res = await atomicWriteString(
                    targetPath: out,
                    content: _extracted,
                    isReadOnly: false,
                    fallbackName: p.basename(out),
                  );
                  if (!context.mounted) return;
                  notifySaveResult(context, res);
                },
              ),
            ]),
          ],
        ]),
      ),
    );
  }
}

// ───────────────────────── Camera Document Scanner → PDF ─────────────────────────

enum _ScanFilter { magic, bw, gray, original }

class _ScanPageItem {
  final String rawPath;
  int quarterTurns = 0;
  _ScanFilter filter = _ScanFilter.magic;
  double left, top, right, bottom;
  Uint8List? previewBytes;

  _ScanPageItem(
    this.rawPath, {
    this.left = 0.0,
    this.top = 0.0,
    this.right = 0.0,
    this.bottom = 0.0,
  });
}

Future<Uint8List> _processScanIsolate(List<dynamic> args) async {
  final rawPath = args[0] as String;
  final turns = args[1] as int;
  final filterIdx = args[2] as int;
  final l = args[3] as double;
  final t = args[4] as double;
  final r = args[5] as double;
  final b = args[6] as double;
  final maxDim = args[7] as int;

  final decoded = img.decodeImage(await File(rawPath).readAsBytes());
  if (decoded == null) return Uint8List(0);
  var im = img.bakeOrientation(decoded);
  if (turns % 4 != 0) {
    im = img.copyRotate(im, angle: (turns % 4) * 90);
  }
  final cx = (l * im.width).round().clamp(0, im.width - 10);
  final cy = (t * im.height).round().clamp(0, im.height - 10);
  final cw = ((1 - l - r) * im.width).round().clamp(10, im.width - cx);
  final ch = ((1 - t - b) * im.height).round().clamp(10, im.height - cy);
  if (cx > 0 || cy > 0 || cw < im.width || ch < im.height) {
    im = img.copyCrop(im, x: cx, y: cy, width: cw, height: ch);
  }
  final longest = math.max(im.width, im.height);
  if (longest > maxDim) {
    final ratio = maxDim / longest;
    im = img.copyResize(im, width: (im.width * ratio).round(), height: (im.height * ratio).round());
  }

  final filter = _ScanFilter.values[filterIdx];
  if (filter == _ScanFilter.magic) {
    im = img.adjustColor(im, contrast: 1.32, brightness: 1.08, saturation: 1.12);
    im = img.convolution(im, filter: [0, -0.4, 0, -0.4, 2.6, -0.4, 0, -0.4, 0], div: 1);
  } else if (filter == _ScanFilter.gray) {
    im = img.grayscale(im);
    im = img.adjustColor(im, contrast: 1.25, brightness: 1.05);
  } else if (filter == _ScanFilter.bw) {
    im = img.grayscale(im);
    im = img.adjustColor(im, contrast: 1.85, brightness: 1.12);
    for (final px in im) {
      final v = px.r > 152 ? 255 : 0;
      px.setRgb(v, v, v);
    }
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: maxDim <= 900 ? 78 : 88));
}

Future<List<double>> _autoDetectDocBoundsIsolate(String rawPath) async {
  final decoded = img.decodeImage(await File(rawPath).readAsBytes());
  if (decoded == null) return [0, 0, 0, 0];
  var im = img.bakeOrientation(decoded);
  if (im.width > 320 || im.height > 320) {
    im = img.copyResize(im, width: im.width > im.height ? 320 : -1, height: im.height >= im.width ? 320 : -1);
  }
  final g = img.grayscale(im);
  var minX = g.width, maxX = 0, minY = g.height, maxY = 0;
  var count = 0;
  for (var y = 6; y < g.height - 6; y += 2) {
    for (var x = 6; x < g.width - 6; x += 2) {
      final lum = g.getPixel(x, y).r;
      if (lum > 185) {
        count++;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (count < 200 || minX >= maxX || minY >= maxY) return [0, 0, 0, 0];
  return [
    (minX / g.width - 0.01).clamp(0.0, 0.3),
    (minY / g.height - 0.01).clamp(0.0, 0.3),
    ((g.width - maxX) / g.width - 0.01).clamp(0.0, 0.3),
    ((g.height - maxY) / g.height - 0.01).clamp(0.0, 0.3),
  ];
}

class DocumentScannerScreen extends StatefulWidget {
  const DocumentScannerScreen({super.key});

  @override
  State<DocumentScannerScreen> createState() => _DocumentScannerScreenState();
}

class _DocumentScannerScreenState extends State<DocumentScannerScreen> {
  final _pages = <_ScanPageItem>[];
  int _selected = 0;
  bool _a4Fit = true;
  bool _runOcr = false;

  Future<void> _captureFromCamera() async {
    final perm = await Permission.camera.request();
    if (!perm.isGranted && mounted) {
      notifyCmd(context, tr('يرجى السماح بصلاحية الكاميرا للمسح الضوئي', 'Camera permission required'), icon: Icons.camera_alt);
      return;
    }
    try {
      final photoPath = await PdfProChannel.captureCameraPhoto();
      if (photoPath == null || !mounted) return;
      final bounds = await compute(_autoDetectDocBoundsIsolate, photoPath);
      final item = _ScanPageItem(
        photoPath,
        left: bounds[0],
        top: bounds[1],
        right: bounds[2],
        bottom: bounds[3],
      );
      await _refreshPreview(item);
      if (mounted) {
        setState(() {
          _pages.add(item);
          _selected = _pages.length - 1;
        });
      }
    } catch (e) {
      if (mounted) notifyCmd(context, '${tr('خطأ في الكاميرا', 'Camera error')}: $e', icon: Icons.error_outline);
    }
  }

  Future<void> _importFromGallery() async {
    final picked = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => const ImageGridPickerScreen()),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    await busy<void>(context, (st) async {
      for (var i = 0; i < picked.length; i++) {
        st('${tr('جاري تجهيز الصورة', 'Preparing')} ${i + 1}/${picked.length}...');
        final item = _ScanPageItem(picked[i]);
        await _refreshPreview(item);
        _pages.add(item);
      }
    });
    if (mounted) setState(() => _selected = (_pages.length - 1).clamp(0, 9999));
  }

  Future<void> _refreshPreview(_ScanPageItem item) async {
    item.previewBytes = await compute(_processScanIsolate, [
      item.rawPath,
      item.quarterTurns,
      item.filter.index,
      item.left,
      item.top,
      item.right,
      item.bottom,
      820,
    ]);
  }

  Future<void> _exportPdf() async {
    if (_pages.isEmpty) return;
    final defaultDir = await outDirPath();
    if (!mounted) return;
    final loc = await pickSaveLocationDialog(
      context,
      initialFileName: 'Scan_${DateTime.now().millisecondsSinceEpoch % 100000}.pdf',
      initialDir: defaultDir,
      allowedExtensions: const ['pdf'],
      title: tr('مكان حفظ ملف PDF الممسوح', 'Where to save scanned PDF'),
    );
    if (loc == null || !mounted) return;
    final tempFiles = <File>[];

    final saved = await busy<SafeSaveResult?>(context, (st) async {
      final cache = await getTemporaryDirectory();
      final doc = await PdfDocument.createNew(sourceName: 'scan_out_${DateTime.now().microsecondsSinceEpoch}.pdf');
      final extras = <PdfDocument>[];
      final ocrWordsByPage = <int, List<Map<String, dynamic>>>{};
      try {
        final pdfPages = <PdfPage>[];
        for (var i = 0; i < _pages.length; i++) {
          st('${tr('معالجة الصفحة', 'Processing page')} ${i + 1}/${_pages.length}...');
          final it = _pages[i];
          final jpg = await compute(_processScanIsolate, [
            it.rawPath,
            it.quarterTurns,
            it.filter.index,
            it.left,
            it.top,
            it.right,
            it.bottom,
            1900,
          ]);
          final decoded = img.decodeJpg(jpg);
          final pwPt = _a4Fit ? 595.0 : (decoded?.width.toDouble() ?? 595.0);
          final phPt = _a4Fit ? 842.0 : (decoded?.height.toDouble() ?? 842.0);
          final ex = await jpegPage(jpg, pwPt, phPt, 'sc_${DateTime.now().microsecondsSinceEpoch}_$i');
          extras.add(ex);
          pdfPages.add(ex.pages.first);

          if (_runOcr && decoded != null) {
            st('${tr('التعرف الضوئي للصفحة', 'Running OCR page')} ${i + 1}/${_pages.length}...');
            final jf = File(p.join(cache.path, 'sc_ocr_${DateTime.now().microsecondsSinceEpoch}_$i.jpg'));
            await jf.writeAsBytes(jpg, flush: true);
            tempFiles.add(jf);
            final hocr = await FlutterTesseractOcr.extractHocr(
              jf.path,
              language: 'ara+eng',
              args: {'psm': '3', 'preserve_interword_spaces': '1'},
            );
            final words = _parseHocrWords(hocr, decoded.width, decoded.height);
            if (words.isNotEmpty) ocrWordsByPage[i] = words;
          }
        }
        doc.pages = pdfPages;
        st(tr('جاري الحفظ الآمن...', 'Saving safely...'));
        final res = await streamSavePdfDocument(
          doc: doc,
          target: PdfSaveTarget(path: loc.path, overwrite: loc.overwrite),
          estimatedBytes: _pages.length * 600 * 1024,
          beforeSwap: () async {
            for (final x in extras) {
              x.dispose();
            }
          },
        );
        if (_runOcr && ocrWordsByPage.isNotEmpty) {
          st(tr('جاري دمج طبقة البحث النصية...', 'Embedding searchable text...'));
          return await PdfProChannel.runStagingSave(
            srcPath: res.path,
            target: PdfSaveTarget(path: res.path, overwrite: true),
            action: (tmp) => PdfProChannel.embedOcrSearchableLayer(
              srcPath: res.path,
              dstPath: tmp,
              pagesWords: ocrWordsByPage,
            ),
          );
        }
        return res;
      } finally {
        for (final x in extras) {
          x.dispose();
        }
        doc.dispose();
      }
    });

    for (final f in tempFiles) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }

    if (saved != null && mounted) {
      notifySaveResult(context, saved);
      openFile(context, infoOf(saved.path));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = _pages.isNotEmpty ? _pages[_selected.clamp(0, _pages.length - 1)] : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('ماسح المستندات بالكاميرا', 'Document Scanner')),
        actions: [
          IconButton(tooltip: tr('استيراد صور', 'Import images'), icon: const Icon(Icons.photo_library_rounded), onPressed: _importFromGallery),
          IconButton(tooltip: tr('تصوير بالكاميرا', 'Camera scan'), icon: const Icon(Icons.camera_alt_rounded), onPressed: _captureFromCamera),
        ],
      ),
      body: _pages.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.document_scanner_rounded, size: 72, color: Colors.teal),
                  const SizedBox(height: 14),
                  Text(tr('امسح مستنداتك بالكاميرا أو استورد صوراً لتحويلها إلى PDF واضح وقابل للبحث', 'Scan with camera or import images into crisp searchable PDF'), textAlign: TextAlign.center),
                  const SizedBox(height: 18),
                  Wrap(spacing: 12, runSpacing: 10, alignment: WrapAlignment.center, children: [
                    FilledButton.icon(icon: const Icon(Icons.camera_alt), label: Text(tr('تصوير مستند', 'Scan with Camera')), onPressed: _captureFromCamera),
                    OutlinedButton.icon(icon: const Icon(Icons.photo_library), label: Text(tr('اختيار صور', 'Pick Images')), onPressed: _importFromGallery),
                  ]),
                ]),
              ),
            )
          : Column(children: [
              Expanded(
                child: Container(
                  color: Colors.black12,
                  padding: const EdgeInsets.all(10),
                  child: cur?.previewBytes == null
                      ? const Center(child: CircularProgressIndicator())
                      : Image.memory(cur!.previewBytes!, fit: BoxFit.contain),
                ),
              ),
              if (cur != null) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(children: [
                    for (final f in [
                      (_ScanFilter.magic, tr('توضيح تلقائي', 'Magic')),
                      (_ScanFilter.bw, tr('أبيض وأسود', 'B&W')),
                      (_ScanFilter.gray, tr('رمادي', 'Gray')),
                      (_ScanFilter.original, tr('أصلية', 'Original')),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceChip(
                          label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                          selected: cur.filter == f.$1,
                          onSelected: (_) async {
                            cur.filter = f.$1;
                            await _refreshPreview(cur);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                    IconButton(
                      tooltip: tr('تدوير', 'Rotate'),
                      icon: const Icon(Icons.rotate_right),
                      onPressed: () async {
                        cur.quarterTurns = (cur.quarterTurns + 1) % 4;
                        await _refreshPreview(cur);
                        if (mounted) setState(() {});
                      },
                    ),
                    IconButton(
                      tooltip: tr('إعادة تعيين القص', 'Reset crop'),
                      icon: const Icon(Icons.crop_free),
                      onPressed: () async {
                        cur.left = 0;
                        cur.top = 0;
                        cur.right = 0;
                        cur.bottom = 0;
                        await _refreshPreview(cur);
                        if (mounted) setState(() {});
                      },
                    ),
                    IconButton(
                      tooltip: tr('حذف الصفحة', 'Delete'),
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () => setState(() {
                        _pages.removeAt(_selected);
                        _selected = (_selected - 1).clamp(0, math.max(0, _pages.length - 1));
                      }),
                    ),
                  ]),
                ),
                SizedBox(
                  height: 76,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemCount: _pages.length + 1,
                    itemBuilder: (_, i) {
                      if (i == _pages.length) {
                        return Padding(
                          padding: const EdgeInsets.all(4),
                          child: InkWell(
                            onTap: _captureFromCamera,
                            child: Container(
                              width: 56,
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.teal),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.add_a_photo, color: Colors.teal),
                            ),
                          ),
                        );
                      }
                      final sel = i == _selected;
                      return GestureDetector(
                        onTap: () => setState(() => _selected = i),
                        child: Container(
                          width: 58,
                          margin: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: sel ? Colors.blue : Colors.grey.shade400, width: sel ? 2.5 : 1),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _pages[i].previewBytes == null
                              ? const Icon(Icons.image)
                              : Image.memory(_pages[i].previewBytes!, fit: BoxFit.cover),
                        ),
                      );
                    },
                  ),
                ),
              ],
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  child: Row(children: [
                    FilterChip(label: const Text('A4'), selected: _a4Fit, onSelected: (v) => setState(() => _a4Fit = v)),
                    const SizedBox(width: 6),
                    FilterChip(label: Text(tr('OCR بحث', 'OCR Layer')), selected: _runOcr, onSelected: (v) => setState(() => _runOcr = v)),
                    const Spacer(),
                    FilledButton.icon(
                      icon: const Icon(Icons.picture_as_pdf),
                      label: Text('${tr('حفظ PDF', 'Save PDF')} (${_pages.length})'),
                      onPressed: _exportPdf,
                    ),
                  ]),
                ),
              ),
            ]),
    );
  }
}
