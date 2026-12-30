import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'core.dart';
import 'doc_to_pdf.dart';
import 'pdf_editor.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'universal_save.dart';
import 'viewers.dart';

Future<PdfSaveTarget?> resolveSaveTarget(
  BuildContext c,
  String path, {
  required String suffix,
}) =>
    preparePdfEditSession(c, path, suffix.replaceFirst(RegExp(r'^_'), ''));

/// Dart bridge to the native `PdfProEngine.kt` (`com.viewall/pdf_pro`).
class PdfProChannel {
  static const _ch = MethodChannel('com.viewall/pdf_pro');

  static Future<({String? layerJson, bool hasVaAnnotations})> loadEmbeddedLayer(
    String path, {
    String? password,
  }) async {
    try {
      final res = await _ch.invokeMapMethod<String, dynamic>('loadEmbeddedLayer', {
        'path': path,
        'password': password,
      });
      return (
        layerJson: res?['layerJson'] as String?,
        hasVaAnnotations: res?['hasVaAnnotations'] == true,
      );
    } catch (_) {
      return (layerJson: null, hasVaAnnotations: false);
    }
  }

  static Future<bool> saveVectorAnnotations({
    required String srcPath,
    required String dstPath,
    String? password,
    required String layerJson,
    required Map<int, String> overlayPngPaths,
    required List<Map<String, dynamic>> textMarkups,
    required List<Map<String, dynamic>> stickyNotes,
  }) async {
    final res = await _ch.invokeMethod<bool>('saveVectorAnnotations', {
      'srcPath': srcPath,
      'dstPath': dstPath,
      'password': password,
      'layerJson': layerJson,
      'overlayPngPaths': overlayPngPaths.map((k, v) => MapEntry(k.toString(), v)),
      'textMarkups': textMarkups,
      'stickyNotes': stickyNotes,
    });
    return res == true;
  }

  static Future<bool> flattenPdf({
    required String srcPath,
    required String dstPath,
    String? password,
  }) async =>
      await _ch.invokeMethod<bool>('flattenPdf', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
      }) ==
      true;

  static Future<bool> encryptPdf({
    required String srcPath,
    required String dstPath,
    String? password,
    required String userPassword,
    required String ownerPassword,
    required bool allowPrint,
    required bool allowCopy,
    required bool allowModify,
  }) async =>
      await _ch.invokeMethod<bool>('encryptPdf', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
        'userPassword': userPassword,
        'ownerPassword': ownerPassword,
        'allowPrint': allowPrint,
        'allowCopy': allowCopy,
        'allowModify': allowModify,
      }) ==
      true;

  static Future<Map<String, dynamic>> getMetadata(String path, {String? password}) async {
    final res = await _ch.invokeMapMethod<String, dynamic>('getMetadata', {
      'path': path,
      'password': password,
    });
    return res ?? <String, dynamic>{};
  }

  static Future<bool> setMetadata({
    required String srcPath,
    required String dstPath,
    String? password,
    required Map<String, String> meta,
  }) async =>
      await _ch.invokeMethod<bool>('setMetadata', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
        'meta': meta,
      }) ==
      true;

  static Future<List<PdfFormFieldItem>> getFormFields(String path, {String? password}) async {
    try {
      final raw = await _ch.invokeListMethod<dynamic>('getFormFields', {
        'path': path,
        'password': password,
      });
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => PdfFormFieldItem.fromMap(Map<String, dynamic>.from(m)))
          .where((f) => f.name.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> fillFormFields({
    required String srcPath,
    required String dstPath,
    String? password,
    required Map<String, dynamic> values,
  }) async =>
      await _ch.invokeMethod<bool>('fillFormFields', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
        'values': values,
      }) ==
      true;

  static Future<bool> cropPages({
    required String srcPath,
    required String dstPath,
    String? password,
    required double leftPct,
    required double topPct,
    required double rightPct,
    required double bottomPct,
    required String scope,
    required int currentPage,
  }) async =>
      await _ch.invokeMethod<bool>('cropPages', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
        'leftPct': leftPct,
        'topPct': topPct,
        'rightPct': rightPct,
        'bottomPct': bottomPct,
        'scope': scope,
        'currentPage': currentPage,
      }) ==
      true;

  static Future<bool> resetCrop({
    required String srcPath,
    required String dstPath,
    String? password,
  }) async =>
      await _ch.invokeMethod<bool>('resetCrop', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
      }) ==
      true;

  static Future<bool> embedOcrSearchableLayer({
    required String srcPath,
    required String dstPath,
    String? password,
    required Map<int, List<Map<String, dynamic>>> pagesWords,
  }) async =>
      await _ch.invokeMethod<bool>('embedOcrSearchableLayer', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
        'pagesWords': pagesWords.map((k, v) => MapEntry(k.toString(), v)),
      }) ==
      true;

  static Future<bool> applyTrueRedaction({
    required String srcPath,
    required String dstPath,
    String? password,
    required Map<int, Map<String, dynamic>> redactedPages,
    String? updatedLayerJson,
  }) async =>
      await _ch.invokeMethod<bool>('applyTrueRedaction', {
        'srcPath': srcPath,
        'dstPath': dstPath,
        'password': password,
        'redactedPages': redactedPages.map((k, v) => MapEntry(k.toString(), v)),
        'updatedLayerJson': updatedLayerJson,
      }) ==
      true;

  static Future<void> printPdf(String path, {String? jobName}) async {
    await _ch.invokeMethod('printPdf', {
      'path': path,
      'jobName': jobName ?? p.basename(path),
    });
  }

  static Future<void> openExternalUri(String url) async {
    await _ch.invokeMethod('openExternalUri', {'url': url});
  }

  static Future<String?> captureCameraPhoto() async {
    return _ch.invokeMethod<String>('captureCameraPhoto');
  }

  /// Stages output in cacheDir, verifies `%PDF-` header, releases live viewer, and swaps atomically.
  static Future<SafeSaveResult> runStagingSave({
    required String srcPath,
    required PdfSaveTarget target,
    required Future<bool> Function(String stagedTmpPath) action,
    Future<void> Function()? releaseLiveViewerBeforeSwap,
  }) async {
    final estBytes = await File(srcPath).length().catchError((_) => 0);
    final cache = await getTemporaryDirectory();
    final tmpPath = p.join(cache.path, 'va_pro_${DateTime.now().microsecondsSinceEpoch}.tmp');
    await checkEnoughDiskSpace(cache.path, estBytes);
    try {
      final ok = await action(tmpPath);
      final tmpFile = File(tmpPath);
      if (!ok || !await tmpFile.exists() || await tmpFile.length() < 16) {
        throw Exception(tr('فشلت معالجة ملف PDF', 'PDF processing failed'));
      }
      final raf = await tmpFile.open(mode: FileMode.read);
      final hdr = await raf.read(5);
      await raf.close();
      if (String.fromCharCodes(hdr) != '%PDF-') {
        throw Exception(tr('الملف الناتج غير صالح كـ PDF', 'Generated PDF header invalid'));
      }
      await releaseLiveViewerBeforeSwap?.call();
      return await atomicReplaceFile(
        stagedTmpPath: tmpPath,
        targetPath: target.path,
        overwrite: target.overwrite,
      );
    } catch (e) {
      try {
        final tf = File(tmpPath);
        if (await tf.exists()) await tf.delete();
      } catch (_) {}
      rethrow;
    }
  }
}

// ───────────────────────── Reading Themes & Layouts ─────────────────────────

ColorFilter? colorFilterForReadingTheme(PdfReadingTheme theme) => switch (theme) {
      PdfReadingTheme.normal => null,
      PdfReadingTheme.night => const ColorFilter.matrix([
          -1, 0, 0, 0, 255,
          0, -1, 0, 0, 255,
          0, 0, -1, 0, 255,
          0, 0, 0, 1, 0,
        ]),
      PdfReadingTheme.sepia => const ColorFilter.matrix([
          0.95, 0.05, 0.0, 0, 0,
          0.02, 0.90, 0.0, 0, -2,
          0.0, 0.04, 0.78, 0, -10,
          0, 0, 0, 1, 0,
        ]),
      PdfReadingTheme.highContrast => const ColorFilter.matrix([
          1.35, 0, 0, 0, -40,
          0, 1.35, 0, 0, -40,
          0, 0, 1.35, 0, -40,
          0, 0, 0, 1, 0,
        ]),
      PdfReadingTheme.eyeGreen => const ColorFilter.matrix([
          0.86, 0.02, 0.0, 0, 4,
          0.0, 0.94, 0.02, 0, 6,
          0.0, 0.02, 0.85, 0, 0,
          0, 0, 0, 1, 0,
        ]),
    };

Future<void> showReadingModeSheet(BuildContext context) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (b) => SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          AppState.pdfViewLayout,
          AppState.pdfReadingTheme,
          AppState.pdfLockHorizontal,
          AppState.pdfTwoPageCover,
          AppState.vectorPdfSave,
        ]),
        builder: (_, _) {
          final layout = AppState.pdfViewLayout.value;
          final rTheme = AppState.pdfReadingTheme.value;
          final lockH = AppState.pdfLockHorizontal.value;
          final cover = AppState.pdfTwoPageCover.value;
          final vec = AppState.vectorPdfSave.value;

          final themeTiles = <(PdfReadingTheme, String, Color, Color)>[
            (PdfReadingTheme.normal, tr('عادي', 'Normal'), Colors.white, Colors.black87),
            (PdfReadingTheme.sepia, tr('ورق دافئ', 'Sepia'), const Color(0xFFF4EAD5), const Color(0xFF4E342E)),
            (PdfReadingTheme.eyeGreen, tr('مريح للعين', 'Eye Green'), const Color(0xFFE4F2E7), const Color(0xFF1B5E20)),
            (PdfReadingTheme.night, tr('ليلي', 'Night'), const Color(0xFF1E1E24), Colors.white),
            (PdfReadingTheme.highContrast, tr('تباين عالٍ', 'High Contrast'), Colors.grey.shade200, Colors.black),
          ];

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.chrome_reader_mode_rounded, color: Colors.blue),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('أوضاع العرض والقراءة المتقدمة', 'Display & Reading Modes'), style: const TextStyle(fontSize: 16.5))),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
              ]),
              const SizedBox(height: 8),
              Text(tr('تخطيط الصفحات', 'Page layout'), style: const TextStyle(fontSize: 13, color: Colors.blueGrey)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(
                  avatar: const Icon(Icons.swap_vert, size: 17),
                  label: Text(tr('عمودي مستمر', 'Vertical')),
                  selected: layout == PdfViewLayout.verticalContinuous,
                  onSelected: (_) => AppState.setPdfViewLayout(PdfViewLayout.verticalContinuous),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.menu_book, size: 17),
                  label: Text(tr('تقليب صفحات كتاب', 'Book Flip')),
                  selected: layout == PdfViewLayout.horizontalBook,
                  onSelected: (_) => AppState.setPdfViewLayout(PdfViewLayout.horizontalBook),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.swap_horiz, size: 17),
                  label: Text(tr('أفقي مستمر', 'Horizontal')),
                  selected: layout == PdfViewLayout.horizontalContinuous,
                  onSelected: (_) => AppState.setPdfViewLayout(PdfViewLayout.horizontalContinuous),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.auto_stories, size: 17),
                  label: Text(tr('صفحتان متجاورتان (تابلت)', 'Two-Page Spread')),
                  selected: layout == PdfViewLayout.twoPageSpread,
                  onSelected: (_) => AppState.setPdfViewLayout(PdfViewLayout.twoPageSpread),
                ),
              ]),
              if (layout == PdfViewLayout.twoPageSpread)
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('عرض الصفحة الأولى كغلاف منفرد', 'Single cover page')),
                  value: cover,
                  onChanged: AppState.setPdfTwoPageCover,
                ),
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.lock_outline),
                title: Text(tr('قفل التمرير الأفقي عند التكبير', 'Lock horizontal pan')),
                subtitle: Text(tr('للتمرير لأعلى وأسفل فقط بدون انزلاق جانبي', 'Scroll vertically only when zoomed')),
                value: lockH,
                onChanged: AppState.setPdfLockHorizontal,
              ),
              const Divider(),
              Text(tr('فلتر ألوان الورق والقراءة', 'Paper reading theme'), style: const TextStyle(fontSize: 13, color: Colors.blueGrey)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final th in themeTiles)
                  ChoiceChip(
                    selected: rTheme == th.$1,
                    onSelected: (_) => AppState.setPdfReadingTheme(th.$1),
                    label: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: th.$3,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.grey),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(th.$2),
                    ]),
                  ),
              ]),
              const Divider(),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.layers_rounded, color: Colors.blue),
                title: Text(tr('الحفظ المتجهي القابل لإعادة التعديل', 'Re-editable vector layer save')),
                subtitle: Text(tr(
                  'يحافظ على النص الأصلي للبحث والتحديد وتعديل التعليقات بعد الإغلاق',
                  'Keeps original text searchable and annotations editable on reopen',
                )),
                value: vec,
                onChanged: AppState.setVectorPdfSave,
              ),
            ]),
          );
        },
      ),
    ),
  );
}

// ───────────────────────── Crop PDF Margins ─────────────────────────

List<double> _detectWhiteMarginsIsolate(List<dynamic> args) {
  final rgba = args[0] as Uint8List;
  final w = args[1] as int;
  final h = args[2] as int;
  var minX = w, maxX = 0, minY = h, maxY = 0;
  for (var y = 0; y < h; y += 2) {
    final rowOff = y * w * 4;
    for (var x = 0; x < w; x += 2) {
      final i = rowOff + x * 4;
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      if (r < 243 || g < 243 || b < 243) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (minX >= maxX || minY >= maxY) return [0.0, 0.0, 0.0, 0.0];
  final l = (minX / w - 0.015).clamp(0.0, 0.40);
  final t = (minY / h - 0.015).clamp(0.0, 0.40);
  final r = ((w - maxX) / w - 0.015).clamp(0.0, 0.40);
  final b = ((h - maxY) / h - 0.015).clamp(0.0, 0.40);
  return [l, t, r, b];
}

Future<String?> showCropMarginsDialog(
  BuildContext context,
  String path, {
  int currentPage = 1,
  String? password,
  Future<void> Function()? releaseLiveViewerBeforeSwap,
}) async {
  Uint8List? previewPng;
  Uint8List? rawRgba;
  int imgW = 0, imgH = 0;

  try {
    final doc = await PdfDocument.openFile(path, passwordProvider: () async => password);
    try {
      final pi = (currentPage - 1).clamp(0, doc.pages.length - 1);
      final pg = doc.pages[pi];
      final sc = math.min(1.6, 900 / math.max(pg.width, pg.height));
      final rendered = await renderPage(pg, sc);
      if (rendered != null) {
        final uiImg = await rendered.createImage();
        imgW = uiImg.width;
        imgH = uiImg.height;
        final pngBd = await uiImg.toByteData(format: ui.ImageByteFormat.png);
        final rgbaBd = await uiImg.toByteData(format: ui.ImageByteFormat.rawRgba);
        previewPng = pngBd?.buffer.asUint8List();
        rawRgba = rgbaBd?.buffer.asUint8List();
        uiImg.dispose();
        rendered.dispose();
      }
    } finally {
      doc.dispose();
    }
  } catch (e) {
    if (context.mounted) notifyCmd(context, '${tr('خطأ', 'Error')}: $e', icon: Icons.error_outline);
    return null;
  }

  if (!context.mounted) return null;
  var left = 0.0, top = 0.0, right = 0.0, bottom = 0.0;
  var scope = 'all';

  final action = await showDialog<String>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (_, setSt) => AlertDialog(
        title: Text(tr('قص الهوامش البيضاء', 'Crop PDF Margins')),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (previewPng != null)
                SizedBox(
                  height: 220,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: imgW > 0 && imgH > 0 ? imgW / imgH : 0.72,
                      child: Stack(fit: StackFit.expand, children: [
                        Image.memory(previewPng, fit: BoxFit.fill),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _CropBoxOverlayPainter(left, top, right, bottom),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.auto_awesome, size: 17),
                  label: Text(tr('اكتشاف تلقائي', 'Auto-Detect')),
                  onPressed: rawRgba == null
                      ? null
                      : () async {
                          final m = await compute(_detectWhiteMarginsIsolate, [rawRgba!, imgW, imgH]);
                          setSt(() {
                            left = m[0];
                            top = m[1];
                            right = m[2];
                            bottom = m[3];
                          });
                        },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.settings_backup_restore, size: 17),
                  label: Text(tr('استعادة الأصل', 'Reset')),
                  onPressed: () => Navigator.pop(dc, 'reset'),
                ),
              ]),
              const SizedBox(height: 6),
              _marginSlider(tr('يمين/أيسر (Left)', 'Left'), left, (v) => setSt(() => left = v)),
              _marginSlider(tr('أعلى (Top)', 'Top'), top, (v) => setSt(() => top = v)),
              _marginSlider(tr('يمين (Right)', 'Right'), right, (v) => setSt(() => right = v)),
              _marginSlider(tr('أسفل (Bottom)', 'Bottom'), bottom, (v) => setSt(() => bottom = v)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'all', label: Text(tr('الكل', 'All'), style: const TextStyle(fontSize: 11))),
                  ButtonSegment(value: 'current', label: Text(tr('الحالية', 'Current'), style: const TextStyle(fontSize: 11))),
                  ButtonSegment(value: 'odd', label: Text(tr('فردي', 'Odd'), style: const TextStyle(fontSize: 11))),
                  ButtonSegment(value: 'even', label: Text(tr('زوجي', 'Even'), style: const TextStyle(fontSize: 11))),
                ],
                selected: {scope},
                onSelectionChanged: (s) => setSt(() => scope = s.first),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dc, 'apply'), child: Text(tr('تطبيق القص', 'Apply Crop'))),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return null;

  final target = await resolveSaveTarget(context, path, suffix: '_cropped');
  if (target == null || !context.mounted) return null;

  final saved = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري قص الهوامش...', 'Cropping margins...'));
    return PdfProChannel.runStagingSave(
      srcPath: path,
      target: target,
      releaseLiveViewerBeforeSwap: target.overwrite ? releaseLiveViewerBeforeSwap : null,
      action: (tmp) => action == 'reset'
          ? PdfProChannel.resetCrop(srcPath: path, dstPath: tmp, password: password)
          : PdfProChannel.cropPages(
              srcPath: path,
              dstPath: tmp,
              password: password,
              leftPct: left,
              topPct: top,
              rightPct: right,
              bottomPct: bottom,
              scope: scope,
              currentPage: currentPage,
            ),
    );
  });
  if (saved != null && context.mounted) {
    notifySaveResult(context, saved);
    return saved.path;
  }
  return null;
}

Widget _marginSlider(String label, double val, ValueChanged<double> onChanged) => Row(children: [
      SizedBox(width: 96, child: Text('$label ${(val * 100).round()}%', style: const TextStyle(fontSize: 11.5))),
      Expanded(child: Slider(min: 0, max: 0.42, value: val, onChanged: onChanged)),
    ]);

class _CropBoxOverlayPainter extends CustomPainter {
  final double l, t, r, b;
  _CropBoxOverlayPainter(this.l, this.t, this.r, this.b);

  @override
  void paint(Canvas canvas, Size size) {
    final keep = Rect.fromLTRB(
      l * size.width,
      t * size.height,
      (1 - r) * size.width,
      (1 - b) * size.height,
    );
    final mask = Path()
      ..addRect(Offset.zero & size)
      ..addRect(keep)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(mask, Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawRect(
      keep,
      Paint()
        ..color = Colors.greenAccent.shade700
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(covariant _CropBoxOverlayPainter o) =>
      o.l != l || o.t != t || o.r != r || o.b != b;
}

// ───────────────────────── Interactive AcroForms ─────────────────────────

class PdfFormWidgetRect {
  final int pageIndex;
  final Rect normRect; // 0..1 top-left
  const PdfFormWidgetRect(this.pageIndex, this.normRect);
}

class PdfFormFieldItem {
  final String name;
  final String label;
  final String type; // text | checkbox | radio | combo | listbox
  final bool readOnly;
  final bool multiline;
  final List<String> options;
  final List<PdfFormWidgetRect> widgets;
  String value;
  bool checked;

  PdfFormFieldItem({
    required this.name,
    required this.label,
    required this.type,
    required this.readOnly,
    required this.multiline,
    required this.options,
    required this.widgets,
    required this.value,
    required this.checked,
  });

  factory PdfFormFieldItem.fromMap(Map<String, dynamic> m) {
    final rawWidgets = m['widgets'] as List? ?? const [];
    final ws = <PdfFormWidgetRect>[];
    for (final rw in rawWidgets) {
      if (rw is Map) {
        final pi = (rw['pageIndex'] as num?)?.toInt() ?? 0;
        final l = (rw['left'] as num?)?.toDouble() ?? 0;
        final t = (rw['top'] as num?)?.toDouble() ?? 0;
        final w = (rw['width'] as num?)?.toDouble() ?? 0.1;
        final h = (rw['height'] as num?)?.toDouble() ?? 0.04;
        ws.add(PdfFormWidgetRect(pi, Rect.fromLTWH(l, t, w, h)));
      }
    }
    return PdfFormFieldItem(
      name: m['name'] as String? ?? '',
      label: m['label'] as String? ?? '',
      type: m['type'] as String? ?? 'text',
      readOnly: m['readOnly'] == true,
      multiline: m['multiline'] == true,
      options: (m['options'] as List? ?? const []).map((e) => e.toString()).toList(),
      widgets: ws,
      value: m['value'] as String? ?? '',
      checked: m['checked'] == true,
    );
  }
}

List<Widget> buildPageFormOverlays({
  required BuildContext context,
  required int pageIndex,
  required Size pageSize,
  required List<PdfFormFieldItem> fields,
  required void Function(PdfFormFieldItem f) onTapField,
}) {
  final out = <Widget>[];
  for (final f in fields) {
    if (f.readOnly) continue;
    for (final w in f.widgets) {
      if (w.pageIndex != pageIndex) continue;
      final r = Rect.fromLTWH(
        w.normRect.left * pageSize.width,
        w.normRect.top * pageSize.height,
        math.max(18.0, w.normRect.width * pageSize.width),
        math.max(16.0, w.normRect.height * pageSize.height),
      );
      out.add(
        Positioned.fromRect(
          rect: r,
          child: GestureDetector(
            onTap: () => onTapField(f),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.blue.withValues(alpha: 0.12),
                border: Border.all(color: Colors.blue.withValues(alpha: 0.65), width: 1.0),
                borderRadius: BorderRadius.circular(3),
              ),
              alignment: f.type == 'checkbox' ? Alignment.center : Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: f.type == 'checkbox'
                  ? (f.checked ? const Icon(Icons.check, size: 14, color: Colors.blue) : null)
                  : Text(
                      f.value,
                      maxLines: f.multiline ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: (r.height * 0.55).clamp(8.0, 15.0),
                        color: Colors.black87,
                      ),
                    ),
            ),
          ),
        ),
      );
    }
  }
  return out;
}

Future<bool> editSingleFormFieldDialog(BuildContext context, PdfFormFieldItem f) async {
  if (f.type == 'checkbox') {
    f.checked = !f.checked;
    f.value = f.checked ? 'Yes' : 'Off';
    return true;
  }
  if ((f.type == 'combo' || f.type == 'listbox' || f.type == 'radio') && f.options.isNotEmpty) {
    final chosen = await showDialog<String>(
      context: context,
      builder: (dc) => SimpleDialog(
        title: Text(f.label),
        children: [
          for (final opt in f.options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dc, opt),
              child: Row(children: [
                if (opt == f.value) const Icon(Icons.check, color: Colors.blue, size: 18),
                if (opt == f.value) const SizedBox(width: 6),
                Expanded(child: Text(opt)),
              ]),
            ),
        ],
      ),
    );
    if (chosen != null) {
      f.value = chosen;
      return true;
    }
    return false;
  }
  final tc = TextEditingController(text: f.value);
  final res = await showDialog<String>(
    context: context,
    builder: (dc) => AlertDialog(
      title: Text(f.label),
      content: TextField(
        controller: tc,
        autofocus: true,
        maxLines: f.multiline ? 4 : 1,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(dc, tc.text), child: Text(t('ok'))),
      ],
    ),
  );
  tc.dispose();
  if (res != null) {
    f.value = res;
    return true;
  }
  return false;
}

Future<String?> showAcroFormsSheet(
  BuildContext context,
  String path, {
  String? password,
  List<PdfFormFieldItem>? initialFields,
  Future<void> Function()? releaseLiveViewerBeforeSwap,
}) async {
  final fields = initialFields ?? await PdfProChannel.getFormFields(path, password: password);
  if (!context.mounted) return null;
  if (fields.isEmpty) {
    notifyCmd(
      context,
      tr('هذا الملف لا يحتوي على حقول نماذج تفاعلية (AcroForms)', 'No interactive AcroForm fields found'),
      icon: Icons.info_outline,
    );
    return null;
  }
  final controllers = <String, TextEditingController>{
    for (final f in fields.where((x) => x.type == 'text')) f.name: TextEditingController(text: f.value),
  };

  final save = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (b) => StatefulBuilder(
      builder: (_, setSt) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(b).size.height * 0.80,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(children: [
                const Icon(Icons.dynamic_form_rounded, color: Colors.blue),
                const SizedBox(width: 8),
                Expanded(child: Text('${tr('تعبئة نموذج PDF', 'Fill PDF Form')} (${fields.length})', style: const TextStyle(fontSize: 16))),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b, false)),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(14),
                itemCount: fields.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final f = fields[i];
                  if (f.type == 'checkbox') {
                    return CheckboxListTile(
                      value: f.checked,
                      title: Text(f.label),
                      onChanged: f.readOnly
                          ? null
                          : (v) => setSt(() {
                                f.checked = v == true;
                                f.value = f.checked ? 'Yes' : 'Off';
                              }),
                    );
                  }
                  if ((f.type == 'combo' || f.type == 'listbox' || f.type == 'radio') && f.options.isNotEmpty) {
                    return DropdownButtonFormField<String>(
                      initialValue: f.options.contains(f.value) ? f.value : null,
                      decoration: InputDecoration(labelText: f.label, border: const OutlineInputBorder()),
                      items: [for (final o in f.options) DropdownMenuItem(value: o, child: Text(o))],
                      onChanged: f.readOnly ? null : (v) => setSt(() => f.value = v ?? ''),
                    );
                  }
                  return TextField(
                    controller: controllers[f.name],
                    enabled: !f.readOnly,
                    maxLines: f.multiline ? 3 : 1,
                    decoration: InputDecoration(labelText: f.label, border: const OutlineInputBorder()),
                    onChanged: (v) => f.value = v,
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.save_rounded),
                  label: Text(tr('حفظ بيانات النموذج في PDF', 'Save form values to PDF')),
                  onPressed: () => Navigator.pop(b, true),
                ),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
  for (final c in controllers.values) {
    c.dispose();
  }
  if (save != true || !context.mounted) return null;

  final target = await resolveSaveTarget(context, path, suffix: '_filled');
  if (target == null || !context.mounted) return null;

  final vals = <String, dynamic>{
    for (final f in fields) f.name: f.type == 'checkbox' ? f.checked : f.value,
  };
  final res = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري حفظ النموذج...', 'Saving form...'));
    return PdfProChannel.runStagingSave(
      srcPath: path,
      target: target,
      releaseLiveViewerBeforeSwap: target.overwrite ? releaseLiveViewerBeforeSwap : null,
      action: (tmp) => PdfProChannel.fillFormFields(
        srcPath: path,
        dstPath: tmp,
        password: password,
        values: vals,
      ),
    );
  });
  if (res != null && context.mounted) {
    notifySaveResult(context, res);
    return res.path;
  }
  return null;
}

// ───────────────────────── Encrypt / Lock PDF ─────────────────────────

Future<String?> lockPdfDialog(BuildContext context, String path, {String? password}) async {
  final pw1 = TextEditingController();
  final pw2 = TextEditingController();
  final owner = TextEditingController();
  var allowPrint = true;
  var allowCopy = true;
  var allowModify = false;

  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (_, setSt) => AlertDialog(
        title: Text(tr('قفل وتشفير PDF بكلمة مرور', 'Encrypt & Lock PDF')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: pw1,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('كلمة المرور للفتح', 'Open password'), border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: pw2,
              obscureText: true,
              decoration: InputDecoration(labelText: tr('تأكيد كلمة المرور', 'Confirm password'), border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: owner,
              obscureText: true,
              decoration: InputDecoration(
                labelText: tr('كلمة مرور المالك (اختياري)', 'Owner password (optional)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(tr('السماح بالطباعة', 'Allow printing')), value: allowPrint, onChanged: (v) => setSt(() => allowPrint = v)),
            SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(tr('السماح بنسخ النص', 'Allow copying')), value: allowCopy, onChanged: (v) => setSt(() => allowCopy = v)),
            SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(tr('السماح بالتعديل', 'Allow modifying')), value: allowModify, onChanged: (v) => setSt(() => allowModify = v)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.lock),
            label: Text(tr('تشفير وحفظ', 'Encrypt & Save')),
            onPressed: () {
              if (pw1.text.isEmpty || pw1.text != pw2.text) {
                notifyCmd(dc, tr('كلمات المرور غير متطابقة أو فارغة', 'Passwords mismatch or empty'), icon: Icons.warning_amber);
                return;
              }
              Navigator.pop(dc, true);
            },
          ),
        ],
      ),
    ),
  );
  final uPw = pw1.text;
  final oPw = owner.text;
  pw1.dispose();
  pw2.dispose();
  owner.dispose();
  if (ok != true || !context.mounted) return null;

  String dst;
  bool overwrite = false;
  if (AppState.alwaysAskSaveDir.value) {
    final loc = await pickSaveLocationDialog(
      context,
      initialFileName: '${p.basenameWithoutExtension(path)}_locked.pdf',
      initialDir: p.dirname(path),
      allowedExtensions: const ['pdf'],
      title: tr('مكان حفظ PDF المشفّر', 'Save encrypted PDF'),
    );
    if (loc == null || !context.mounted) return null;
    dst = loc.path;
    overwrite = loc.overwrite;
  } else {
    dst = await uniquePath(p.dirname(path), '${p.basenameWithoutExtension(path)}_locked.pdf');
    if (!context.mounted) return null;
  }
  final res = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري التشفير بـ AES-256...', 'Encrypting with AES-256...'));
    return PdfProChannel.runStagingSave(
      srcPath: path,
      target: PdfSaveTarget(path: dst, overwrite: overwrite),
      action: (tmp) => PdfProChannel.encryptPdf(
        srcPath: path,
        dstPath: tmp,
        password: password,
        userPassword: uPw,
        ownerPassword: oPw,
        allowPrint: allowPrint,
        allowCopy: allowCopy,
        allowModify: allowModify,
      ),
    );
  });
  if (res != null && context.mounted) {
    notifySaveResult(context, res, okMessage: tr('تم تشفير وحفظ: ${p.basename(res.path)}', 'Encrypted: ${p.basename(res.path)}'));
    return res.path;
  }
  return null;
}

// ───────────────────────── Direct Print ─────────────────────────

Future<void> printPdfDialog(BuildContext context, String path, {String? password}) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (dc) => AlertDialog(
      title: Text(tr('طباعة PDF', 'Print PDF')),
      content: Text(p.basename(path)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
        OutlinedButton(onPressed: () => Navigator.pop(dc, 'range'), child: Text(tr('صفحات محددة', 'Page range'))),
        FilledButton.icon(
          icon: const Icon(Icons.print),
          label: Text(tr('كل الصفحات', 'All pages')),
          onPressed: () => Navigator.pop(dc, 'all'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'all') {
    await PdfProChannel.printPdf(path, jobName: p.basename(path));
    return;
  }
  final rng = await askText(context, tr('نطاق الصفحات (مثال: 1-3, 5)', 'Page range (e.g. 1-3, 5)'));
  if (rng == null || rng.trim().isEmpty || !context.mounted) return;
  final tmpOut = await busy<String?>(context, (st) async {
    st(tr('جاري تجهيز الصفحات للطباعة...', 'Preparing pages for print...'));
    final doc = await PdfDocument.openFile(path, passwordProvider: () async => password);
    try {
      final total = doc.pages.length;
      final selected = parseRanges(rng, total);
      if (selected.isEmpty) throw Exception(tr('نطاق صفحات غير صالح', 'Invalid page range'));
      final outDoc = await PdfDocument.createNew(sourceName: 'print_${DateTime.now().microsecondsSinceEpoch}.pdf');
      try {
        outDoc.pages = [for (final pn in selected) doc.pages[pn - 1]];
        final cache = await getTemporaryDirectory();
        final pOut = p.join(cache.path, 'va_print_${DateTime.now().microsecondsSinceEpoch}.pdf');
        final res = await streamSavePdfDocument(
          doc: outDoc,
          target: PdfSaveTarget(path: pOut, overwrite: false),
          estimatedBytes: 1024 * 1024,
        );
        return res.path;
      } finally {
        outDoc.dispose();
      }
    } finally {
      doc.dispose();
    }
  });
  if (tmpOut != null && context.mounted) {
    await PdfProChannel.printPdf(tmpOut, jobName: p.basename(path));
  }
}

// ───────────────────────── Flatten PDF ─────────────────────────

Future<String?> flattenPdfDialog(
  BuildContext context,
  String path, {
  String? password,
  Future<void> Function()? releaseLiveViewerBeforeSwap,
}) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (dc) => AlertDialog(
      title: Text(tr('تسطيح ملف PDF (Flatten)', 'Flatten PDF')),
      content: Text(tr(
        'سيتم دمج جميع التعليقات وحقول النماذج نهائياً داخل صفحات الملف بحيث لا يمكن تحريكها أو تعديلها لاحقاً (الروابط التفاعلية ستظل تعمل).',
        'Permanently merges all annotations and form fields into page content while keeping hyperlinks.',
      )),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
        OutlinedButton.icon(
          icon: const Icon(Icons.share),
          label: Text(tr('نسخة ومشاركة', 'Copy & share')),
          onPressed: () => Navigator.pop(dc, 'share'),
        ),
        FilledButton(onPressed: () => Navigator.pop(dc, 'save'), child: Text(tr('تسطيح وحفظ', 'Flatten & save'))),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;

  PdfSaveTarget? target;
  if (choice == 'share') {
    final shareOut = await uniquePath(await outDirPath(), '${p.basenameWithoutExtension(path)}_flat.pdf');
    if (!context.mounted) return null;
    target = PdfSaveTarget(path: shareOut, overwrite: false);
  } else if (AppState.alwaysAskSaveDir.value) {
    final loc = await pickSaveLocationDialog(
      context,
      initialFileName: '${p.basenameWithoutExtension(path)}_flat.pdf',
      initialDir: p.dirname(path),
      allowedExtensions: const ['pdf'],
      title: tr('مكان حفظ PDF المسطّح', 'Save flattened PDF'),
    );
    if (loc != null) target = PdfSaveTarget(path: loc.path, overwrite: loc.overwrite);
  } else {
    target = await resolveSaveTarget(context, path, suffix: '_flat');
  }
  if (target == null || !context.mounted) return null;

  final res = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري تسطيح الملف...', 'Flattening PDF...'));
    return PdfProChannel.runStagingSave(
      srcPath: path,
      target: target!,
      releaseLiveViewerBeforeSwap: target.overwrite ? releaseLiveViewerBeforeSwap : null,
      action: (tmp) => PdfProChannel.flattenPdf(srcPath: path, dstPath: tmp, password: password),
    );
  });
  if (res != null && context.mounted) {
    notifySaveResult(context, res);
    if (choice == 'share') shareFile(res.path);
    return res.path;
  }
  return null;
}

// ───────────────────────── PDF Metadata Editor ─────────────────────────

Future<String?> showPdfMetadataDialog(
  BuildContext context,
  String path, {
  String? password,
  Future<void> Function()? releaseLiveViewerBeforeSwap,
}) async {
  final info = await PdfProChannel.getMetadata(path, password: password);
  if (!context.mounted) return null;
  final title = TextEditingController(text: info['title'] as String? ?? '');
  final author = TextEditingController(text: info['author'] as String? ?? '');
  final subject = TextEditingController(text: info['subject'] as String? ?? '');
  final keywords = TextEditingController(text: info['keywords'] as String? ?? '');
  final creator = TextEditingController(text: info['creator'] as String? ?? '');
  final producer = TextEditingController(text: info['producer'] as String? ?? '');
  final sizeBytes = await File(path).length().catchError((_) => 0);

  if (!context.mounted) return null;
  final save = await showDialog<bool>(
    context: context,
    builder: (dc) => AlertDialog(
      title: Text(tr('بيانات وخصائص PDF', 'PDF Metadata')),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              Chip(label: Text('PDF ${info['version'] ?? '?'}')),
              Chip(label: Text('${info['pageCount'] ?? '?'} ${tr('صفحة', 'pages')}')),
              Chip(label: Text(fmtSize(sizeBytes))),
              if (info['isEncrypted'] == true) Chip(label: Text(tr('مشفّر', 'Encrypted')), avatar: const Icon(Icons.lock, size: 15)),
              if (info['hasVectorLayer'] == true) Chip(label: Text(tr('طبقة قابلة للتعديل', 'Vector Layer')), avatar: const Icon(Icons.layers, size: 15)),
            ]),
            if (info['creationDate'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${tr('تاريخ الإنشاء', 'Created')}: ${info['creationDate']}', style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
              ),
            const SizedBox(height: 10),
            TextField(controller: title, decoration: InputDecoration(labelText: tr('العنوان', 'Title'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: author, decoration: InputDecoration(labelText: tr('المؤلف', 'Author'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: subject, decoration: InputDecoration(labelText: tr('الموضوع', 'Subject'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: keywords, decoration: InputDecoration(labelText: tr('كلمات مفتاحية', 'Keywords'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: creator, decoration: InputDecoration(labelText: tr('البرنامج المنشئ', 'Creator'), border: const OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: producer, decoration: InputDecoration(labelText: tr('المنتج', 'Producer'), border: const OutlineInputBorder())),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(tr('حفظ البيانات', 'Save Metadata'))),
      ],
    ),
  );
  final map = {
    'title': title.text.trim(),
    'author': author.text.trim(),
    'subject': subject.text.trim(),
    'keywords': keywords.text.trim(),
    'creator': creator.text.trim(),
    'producer': producer.text.trim(),
  };
  title.dispose();
  author.dispose();
  subject.dispose();
  keywords.dispose();
  creator.dispose();
  producer.dispose();
  if (save != true || !context.mounted) return null;

  final target = await resolveSaveTarget(context, path, suffix: '_meta');
  if (target == null || !context.mounted) return null;

  final res = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري تحديث بيانات PDF...', 'Updating metadata...'));
    return PdfProChannel.runStagingSave(
      srcPath: path,
      target: target,
      releaseLiveViewerBeforeSwap: target.overwrite ? releaseLiveViewerBeforeSwap : null,
      action: (tmp) => PdfProChannel.setMetadata(
        srcPath: path,
        dstPath: tmp,
        password: password,
        meta: map,
      ),
    );
  });
  if (res != null && context.mounted) {
    notifySaveResult(context, res);
    return res.path;
  }
  return null;
}

// ───────────────────────── True Security Redaction ─────────────────────────

List<Uint8List> _encodeRedactJpgIsolate(List<dynamic> args) {
  final rgba = args[0] as Uint8List;
  final w = args[1] as int;
  final h = args[2] as int;
  final im = img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4);
  return [Uint8List.fromList(img.encodeJpg(im, quality: 90))];
}

Future<SafeSaveResult?> executeTrueRedaction({
  required BuildContext context,
  required String sourcePdfPath,
  required Map<int, List<AnnItem>> pagesItems,
  String? password,
  Future<void> Function()? releaseLiveViewerBeforeSwap,
}) async {
  final redactPages = pagesItems.entries
      .where((e) => e.value.any((it) => it.type == AnnType.redact))
      .toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  if (redactPages.isEmpty) {
    notifyCmd(context, tr('ارسم أو حدد مناطق الطمس الأمني أولاً', 'Draw or mark redaction areas first'), icon: Icons.security);
    return null;
  }

  final ok = await confirmCmd(
    context,
    title: tr('تحذير: طمس أمني نهائي', 'Permanent True Redaction'),
    desc: tr(
      'سيتم حذف النصوص والصور تحت المناطق المظلَّلة بالأسود نهائياً من ${redactPages.length} صفحة بحيث لا يمكن استرجاعها أو نسخها أبداً. لا يمكن التراجع بعد الحفظ.',
      'Text and content under redaction boxes on ${redactPages.length} page(s) will be permanently erased from the PDF binary. This cannot be undone.',
    ),
    icon: Icons.security_rounded,
    danger: true,
    force: true,
    confirmLabel: tr('تطبيق الطمس النهائي', 'Apply Redaction'),
  );
  if (!ok || !context.mounted) return null;

  final target = await resolveSaveTarget(context, sourcePdfPath, suffix: '_redacted');
  if (target == null || !context.mounted) return null;

  final tempFiles = <File>[];
  try {
    final res = await busy<SafeSaveResult>(context, (st) async {
      final cache = await getTemporaryDirectory();
      final payloadPages = <int, Map<String, dynamic>>{};
      final doc = await PdfDocument.openFile(sourcePdfPath, passwordProvider: () async => password);
      try {
        for (var idx = 0; idx < redactPages.length; idx++) {
          final pi = redactPages[idx].key;
          if (pi < 0 || pi >= doc.pages.length) continue;
          final items = redactPages[pi].value;
          final redBoxes = <Rect>[];
          for (final it in items.where((x) => x.type == AnnType.redact)) {
            if (it.quads != null && it.quads!.isNotEmpty) {
              redBoxes.addAll(it.quads!.map((q) => q.inflate(0.004)));
            } else if (it.pts.length >= 2) {
              redBoxes.add(Rect.fromPoints(it.pts.first, it.pts.last).inflate(0.004));
            }
          }
          if (redBoxes.isEmpty) continue;
          st('${tr('جاري الطمس الأمني للصفحة', 'Redacting page')} ${pi + 1}...');
          final pg = doc.pages[pi];

          // Collect only safe text outside all redaction rectangles.
          final safeWords = <Map<String, dynamic>>[];
          try {
            final stxt = await pg.loadStructuredText();
            for (final frag in stxt.fragments) {
              final fRect = frag.bounds;
              final norm = Rect.fromLTRB(
                (fRect.left / pg.width).clamp(0.0, 1.0),
                (1.0 - fRect.top / pg.height).clamp(0.0, 1.0),
                (fRect.right / pg.width).clamp(0.0, 1.0),
                (1.0 - fRect.bottom / pg.height).clamp(0.0, 1.0),
              );
              final overlaps = redBoxes.any((rb) => rb.overlaps(norm));
              if (!overlaps && frag.text.trim().isNotEmpty) {
                safeWords.add({
                  'text': frag.text.trim(),
                  'x0': norm.left,
                  'y0': norm.top,
                  'x1': norm.right,
                  'y1': norm.bottom,
                });
              }
            }
          } catch (_) {}

          final sc = math.min(2.2, 1800 / math.max(pg.width, pg.height));
          final rendered = await renderPage(pg, sc);
          if (rendered == null) continue;
          final base = await rendered.createImage();
          final w = rendered.width, h = rendered.height;
          rendered.dispose();

          final rec = ui.PictureRecorder();
          final cv = Canvas(rec);
          cv.drawImage(base, Offset.zero, Paint());
          final nonRedact = items.where((x) => x.type != AnnType.redact).toList();
          if (nonRedact.isNotEmpty) {
            await AnnImageCache.preloadForItems(nonRedact);
            paintAnnotations(cv, Size(w.toDouble(), h.toDouble()), nonRedact);
          }
          // Burn 100% opaque redaction rectangles over the raster pixels.
          for (final it in items.where((x) => x.type == AnnType.redact)) {
            final pFill = Paint()..color = it.color.withValues(alpha: 1.0);
            final boxes = (it.quads != null && it.quads!.isNotEmpty)
                ? it.quads!
                : (it.pts.length >= 2 ? [Rect.fromPoints(it.pts.first, it.pts.last)] : const <Rect>[]);
            for (final nb in boxes) {
              cv.drawRect(Rect.fromLTRB(nb.left * w, nb.top * h, nb.right * w, nb.bottom * h), pFill);
            }
          }
          final merged = await rec.endRecording().toImage(w, h);
          final bd = (await merged.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          base.dispose();
          merged.dispose();
          final jpgList = await compute(_encodeRedactJpgIsolate, [bd.buffer.asUint8List(), w, h]);
          final jf = File(p.join(cache.path, 'va_red_${DateTime.now().microsecondsSinceEpoch}_$pi.jpg'));
          await jf.writeAsBytes(jpgList.first, flush: true);
          tempFiles.add(jf);

          payloadPages[pi] = {
            'jpegPath': jf.path,
            'widthPt': pg.width,
            'heightPt': pg.height,
            'safeWords': safeWords,
          };
        }
      } finally {
        doc.dispose();
      }

      // Strip redacted pages from the remaining embedded vector layer.
      final keptMap = <int, List<AnnItem>>{};
      for (final e in pagesItems.entries) {
        if (!payloadPages.containsKey(e.key) && e.value.isNotEmpty) {
          keptMap[e.key] = e.value;
        }
      }
      final updatedJson = keptMap.isEmpty ? '' : PdfEditJournal.encodePagesJson(sourcePdfPath, keptMap);

      return PdfProChannel.runStagingSave(
        srcPath: sourcePdfPath,
        target: target,
        releaseLiveViewerBeforeSwap: target.overwrite ? releaseLiveViewerBeforeSwap : null,
        action: (tmp) => PdfProChannel.applyTrueRedaction(
          srcPath: sourcePdfPath,
          dstPath: tmp,
          password: password,
          redactedPages: payloadPages,
          updatedLayerJson: updatedJson,
        ),
      );
    });
    if (res != null && context.mounted) {
      notifySaveResult(context, res, okMessage: tr('تم تطبيق الطمس الأمني النهائي بأمان', 'True redaction applied permanently'));
    }
    return res;
  } finally {
    for (final f in tempFiles) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}

// ───────────────────────── Annotations Summary Panel ─────────────────────────

class AnnotationsSummaryTab extends StatelessWidget {
  final String pdfName;
  final List<int> bookmarks;
  final Map<int, List<AnnItem>> pagesItems;
  final ValueChanged<int> onJumpToPage;

  const AnnotationsSummaryTab({
    super.key,
    required this.pdfName,
    required this.bookmarks,
    required this.pagesItems,
    required this.onJumpToPage,
  });

  static String _labelForType(AnnType t) => switch (t) {
        AnnType.highlight => tr('تظليل', 'Highlight'),
        AnnType.underline => tr('تسطير', 'Underline'),
        AnnType.strikeout => tr('شطب', 'Strikeout'),
        AnnType.redact => tr('طمس أمني', 'Redaction'),
        AnnType.note => tr('ملاحظة', 'Note'),
        AnnType.text => tr('نص', 'Text'),
        AnnType.pen => tr('كتابة بالقلم', 'Pen ink'),
        AnnType.stamp => tr('ختم', 'Stamp'),
        AnnType.sign => tr('توقيع', 'Signature'),
        AnnType.image => tr('صورة', 'Image'),
        AnnType.whiteout => tr('تغطية', 'Whiteout'),
        _ => tr('شكل', 'Shape'),
      };

  static IconData _iconForType(AnnType t) => switch (t) {
        AnnType.highlight => Icons.highlight,
        AnnType.underline => Icons.format_underlined,
        AnnType.strikeout => Icons.strikethrough_s,
        AnnType.redact => Icons.security,
        AnnType.note => Icons.sticky_note_2_rounded,
        AnnType.text => Icons.text_fields,
        AnnType.pen => Icons.draw_rounded,
        AnnType.stamp => Icons.verified,
        AnnType.sign => Icons.gesture,
        AnnType.image => Icons.image_rounded,
        _ => Icons.edit_note,
      };

  @override
  Widget build(BuildContext context) {
    final entries = <({int page, String kindLabel, String text, Color color, AnnType type})>[];
    final sortedKeys = pagesItems.keys.toList()..sort();
    for (final pi in sortedKeys) {
      for (final it in pagesItems[pi] ?? const <AnnItem>[]) {
        final txt = it.type == AnnType.note
            ? [if (it.note?.title.isNotEmpty == true) it.note!.title, if (it.note?.text.isNotEmpty == true) it.note!.text].join(': ')
            : (it.text ?? '');
        entries.add((
          page: pi + 1,
          kindLabel: _labelForType(it.type),
          text: txt,
          color: it.type == AnnType.note ? (it.note?.cardColor ?? it.color) : it.color,
          type: it.type,
        ));
      }
    }

    if (entries.isEmpty && bookmarks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr('لا توجد تعليقات أو ملاحظات أو علامات مرجعية بعد', 'No annotations or bookmarks yet'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.grey),
          ),
        ),
      );
    }

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Row(children: [
          Expanded(
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.picture_as_pdf, size: 17),
              label: Text(tr('تصدير الملخص PDF', 'Export PDF'), style: const TextStyle(fontSize: 12)),
              onPressed: () async {
                final saved = await exportAnnotationsSummaryPdf(
                  context: context,
                  sourcePdfName: pdfName,
                  bookmarks: bookmarks,
                  entries: [
                    for (final e in entries) (page: e.page, kindLabel: e.kindLabel, text: e.text, color: e.color),
                  ],
                );
                if (saved != null && context.mounted) savedSnack(context, saved);
              },
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: Text(tr('نسخ', 'Copy'), style: const TextStyle(fontSize: 12)),
            onPressed: () {
              final buf = StringBuffer();
              if (bookmarks.isNotEmpty) buf.writeln('${tr('العلامات المرجعية', 'Bookmarks')}: ${bookmarks.join(', ')}');
              for (final e in entries) {
                buf.writeln('[${t('page')} ${e.page}] ${e.kindLabel}${e.text.isNotEmpty ? ': ${e.text}' : ''}');
              }
              Clipboard.setData(ClipboardData(text: buf.toString()));
              notifyCmd(context, tr('تم نسخ الملخص', 'Summary copied'), icon: Icons.copy);
            },
          ),
        ]),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          children: [
            if (bookmarks.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(tr('العلامات المرجعية', 'Bookmarks'), style: const TextStyle(fontSize: 12.5, color: Colors.orange)),
              ),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final bm in bookmarks)
                  ActionChip(
                    avatar: const Icon(Icons.bookmark, size: 15, color: Colors.orange),
                    label: Text('${t('page')} $bm'),
                    onPressed: () {
                      Navigator.pop(context);
                      onJumpToPage(bm);
                    },
                  ),
              ]),
              const Divider(),
            ],
            for (final e in entries)
              ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: e.color.withValues(alpha: 0.2),
                  child: Icon(_iconForType(e.type), size: 17, color: e.color == Colors.white ? Colors.black54 : e.color),
                ),
                title: Text('${e.kindLabel} — ${t('page')} ${e.page}', style: const TextStyle(fontSize: 13)),
                subtitle: e.text.trim().isNotEmpty ? Text(e.text, maxLines: 2, overflow: TextOverflow.ellipsis) : null,
                onTap: () {
                  Navigator.pop(context);
                  onJumpToPage(e.page);
                },
              ),
          ],
        ),
      ),
    ]);
  }
}
