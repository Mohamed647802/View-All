import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'core.dart';
import 'doc_to_pdf.dart';
import 'office_studio.dart';
import 'pdf_convert.dart';
import 'pdf_editor.dart';
import 'pdf_ocr_scanner.dart';
import 'pdf_pro_tools.dart';
import 'safe_save.dart';
import 'tool_thumbs.dart';
import 'viewers.dart';

// ───────────────────────── Helpers ─────────────────────────

Future<String> outDirPath() async {
  final d = Directory('$root/View All');
  await d.create(recursive: true);
  return d.path;
}

Future<String> uniquePath(String dir, String name) async {
  var out = p.join(dir, name);
  final base = p.basenameWithoutExtension(name), ext = p.extension(name);
  var i = 1;
  while (await File(out).exists() || await Directory(out).exists()) {
    out = p.join(dir, '$base ($i)$ext');
    i++;
  }
  return out;
}

Future<String> saveBytes(Uint8List b, String name, {String? dir}) async {
  final path = await uniquePath(dir ?? await outDirPath(), name);
  await File(path).writeAsBytes(b, flush: true);
  loadIndex();
  return path;
}

Future<String?> askText(
  BuildContext c,
  String title, {
  bool obscure = false,
  String? hint,
  String? initial,
}) {
  final tc = TextEditingController(text: initial);
  return showDialog<String>(
    context: c,
    barrierDismissible: false,
    builder: (dc) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: tc,
        obscureText: obscure,
        autofocus: true,
        decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(dc, tc.text), child: Text(t('ok'))),
      ],
    ),
  );
}

PdfPasswordProvider pwProvider(BuildContext c, {String? cached}) {
  var first = cached;
  return () async {
    if (first != null) {
      final r = first;
      first = null;
      return r;
    }
    if (!c.mounted) return null;
    return askText(c, tr('كلمة المرور', 'Password'), obscure: true);
  };
}

Future<PdfDocument?> openDoc(BuildContext c, String path) async {
  try {
    return await PdfDocument.openFile(path, passwordProvider: pwProvider(c));
  } catch (e) {
    if (c.mounted) {
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$e')));
    }
    return null;
  }
}

Future<T?> busy<T>(BuildContext c, Future<T> Function(void Function(String) status) job) async {
  final msg = ValueNotifier<String>('...');
  showDialog(
    context: c,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 20),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: msg,
              builder: (_, v, _) => Text(v),
            ),
          ),
        ]),
      ),
    ),
  );
  T? r;
  try {
    r = await job((s) => msg.value = s);
  } catch (e) {
    if (c.mounted) {
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('${tr('خطأ', 'Error')}: $e')));
    }
  }
  if (c.mounted) Navigator.of(c, rootNavigator: true).pop();
  return r;
}

void savedSnack(BuildContext c, String path) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    content: Text('${p.basename(path)}  ✓'),
    action: typeOf(path) == FType.pdf
        ? SnackBarAction(
            label: tr('فتح', 'Open'),
            onPressed: () => openFile(c, infoOf(path)),
          )
        : null,
  ));
}

List<int> parseRanges(String s, int total) {
  final out = <int>{};
  for (final part in s.split(RegExp(r'[,،\s]+'))) {
    if (part.isEmpty) continue;
    final m = RegExp(r'^(\d*)-(\d*)$').firstMatch(part);
    if (m != null) {
      final a = int.tryParse(m[1]!) ?? 1, b = int.tryParse(m[2]!) ?? total;
      for (var i = math.max(1, a); i <= math.min(total, b); i++) {
        out.add(i);
      }
    } else {
      final n = int.tryParse(part);
      if (n != null && n >= 1 && n <= total) out.add(n);
    }
  }
  return out.toList()..sort();
}

Uint8List _encJpg(List a) {
  final im = img.Image.fromBytes(
    width: a[1] as int,
    height: a[2] as int,
    bytes: (a[0] as Uint8List).buffer,
    order: a[4] as img.ChannelOrder,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(im.convert(numChannels: 3), quality: a[3] as int));
}

Future<PdfImage?> renderPage(PdfPage page, double scale) {
  final w = (page.width * scale).round(), h = (page.height * scale).round();
  return page.render(
    width: w,
    height: h,
    fullWidth: w.toDouble(),
    fullHeight: h.toDouble(),
    backgroundColor: 0xffffffff,
  );
}

Future<PdfDocument> jpegPage(Uint8List jpg, double w, double h, String name) =>
    PdfDocument.createFromJpegData(jpg, width: w, height: h, sourceName: name);

// ───────────────────────── View-Only Detection & Upfront Edit Mode ─────────────────────────

class PdfSaveTarget {
  final String path;
  final bool overwrite;
  const PdfSaveTarget({required this.path, required this.overwrite});
}

Future<bool> isPdfViewOnly(String path, {PdfDocument? doc, bool forced = false}) async {
  if (forced || path.contains('/cache/incoming/') || path.contains('/cache/view_only/')) return true;
  final perms = doc?.permissions;
  if (perms != null) {
    if ((perms.permissions & 8) == 0 || !perms.allowsModifyAnnotations) {
      return true;
    }
  }
  try {
    final raf = await File(path).open(mode: FileMode.append);
    await raf.close();
  } on FileSystemException {
    return true;
  } catch (_) {}
  return false;
}

Future<String?> promptViewOnlyCreateCopy(BuildContext c, String path, {PdfDocument? doc}) async {
  final create = await showDialog<bool>(
    context: c,
    builder: (dc) => AlertDialog(
      icon: const ToolThumb(ThumbKind.newCopy, size: 58),
      title: Text(tr('ملف PDF للعرض فقط', 'View-Only PDF'), textAlign: TextAlign.center),
      content: Text(
        tr(
          'هذا الملف للعرض فقط ولا يقبل التعديل المباشر.\nيجب حفظ نسخة محلية أولاً لتتمكن من التعديل بحرية.',
          'This PDF is view-only and cannot be modified directly.\nSave a local editable copy first to edit freely.',
        ),
        textAlign: TextAlign.center,
      ),
      actionsAlignment: MainAxisAlignment.spaceEvenly,
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
        FilledButton.icon(
          icon: const Icon(Icons.file_copy),
          label: Text(tr('إنشاء نسخة', 'Create copy')),
          onPressed: () => Navigator.pop(dc, true),
        ),
      ],
    ),
  );
  if (create != true || !c.mounted) return null;

  final base = p.basenameWithoutExtension(path);
  final created = await busy<SafeSaveResult>(c, (st) async {
    st(tr('جاري إنشاء نسخة محلية قابلة للتعديل...', 'Creating local editable copy...'));
    final dst = await uniquePath(await outDirPath(), '${base}_copy.pdf');
    final target = PdfSaveTarget(path: dst, overwrite: false);
    if (doc != null) {
      try {
        return await streamSavePdfDocument(
          doc: await PdfDocument.openFile(path),
          target: target,
          removeSecurity: true,
          onProgress: (b) => st('${tr('جاري إنشاء النسخة...', 'Creating copy...')} ${fmtSize(b)}'),
        );
      } catch (_) {}
    } else {
      try {
        final opened = await PdfDocument.openFile(path);
        return await streamSavePdfDocument(
          doc: opened,
          target: target,
          removeSecurity: true,
          onProgress: (b) => st('${tr('جاري إنشاء النسخة...', 'Creating copy...')} ${fmtSize(b)}'),
        );
      } catch (_) {}
    }
    await streamCopyFile(
      path,
      dst,
      onProgress: (copied, total) => st('${tr('جاري النسخ...', 'Copying...')} ${fmtSize(copied)} / ${fmtSize(total)}'),
    );
    AppState.bumpFileRev(dst);
    loadIndex(silent: true);
    return SafeSaveResult(path: dst);
  });

  if (created != null && c.mounted) {
    notifyCmd(
      c,
      tr('تم إنشاء نسخة محلية قابلة للتعديل: ${p.basename(created.path)}',
          'Created editable local copy: ${p.basename(created.path)}'),
      icon: Icons.check_circle,
    );
  }
  return created?.path;
}

Widget _editModeCard({
  required bool selected,
  required ThumbKind thumb,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  return InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: selected ? Colors.blue.withValues(alpha: 0.12) : Colors.transparent,
        border: Border.all(
          color: selected ? Colors.blue : Colors.grey.withValues(alpha: 0.4),
          width: selected ? 2.4 : 1.2,
        ),
      ),
      child: Row(children: [
        ToolThumb(thumb, size: 48),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
          ]),
        ),
        Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_off,
          color: selected ? Colors.blue : Colors.grey,
        ),
      ]),
    ),
  );
}

/// Asks AT THE START of editing whether to edit this file or a new copy.
/// Respects the global setting in `AppState.pdfSaveMode`.
Future<PdfSaveMode?> resolveUpfrontEditMode(BuildContext c, String path) async {
  final global = AppState.pdfSaveMode.value;
  if (global != PdfSaveMode.ask) return global;

  var chosen = PdfSaveMode.same;
  var rememberAlways = false;
  return showDialog<PdfSaveMode>(
    context: c,
    barrierDismissible: false,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(tr('كيف تريد التعديل على الملف؟', 'How do you want to edit?'), textAlign: TextAlign.center),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _editModeCard(
              selected: chosen == PdfSaveMode.same,
              thumb: ThumbKind.sameFile,
              title: tr('التعديل في هذا الملف', 'Edit this file'),
              subtitle: tr('تُحفظ كل التعديلات مباشرة داخل نفس الملف', 'Save edits directly into this PDF'),
              onTap: () => set(() => chosen = PdfSaveMode.same),
            ),
            const SizedBox(height: 10),
            _editModeCard(
              selected: chosen == PdfSaveMode.copy,
              thumb: ThumbKind.newCopy,
              title: tr('التعديل في نسخة جديدة', 'Edit in a new copy'),
              subtitle: tr('يبقى الأصلي كما هو وتُنشأ نسخة جديدة للتعديل', 'Keep original untouched, edit a new copy'),
              onTap: () => set(() => chosen = PdfSaveMode.copy),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: rememberAlways,
              onChanged: (v) => set(() => rememberAlways = v ?? false),
              title: Text(
                tr('حفظ هذا الخيار دائماً', 'Remember this choice always'),
                style: const TextStyle(fontSize: 13.5),
              ),
              subtitle: Text(
                tr('يمكن تغييره لاحقاً من الإعدادات بالخارج', 'Change anytime in Settings'),
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ]),
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(tr('متابعة', 'Continue')),
            onPressed: () {
              if (rememberAlways) {
                AppState.setPdfSaveMode(chosen);
              }
              Navigator.pop(dc, chosen);
            },
          ),
        ],
      ),
    ),
  );
}

Future<PdfSaveTarget?> preparePdfEditSession(
  BuildContext c,
  String path,
  String suggestedSuffix, {
  PdfDocument? doc,
  bool forcedViewOnly = false,
}) async {
  final vo = await isPdfViewOnly(path, doc: doc, forced: forcedViewOnly);
  if (vo && c.mounted) {
    final copyPath = await promptViewOnlyCreateCopy(c, path, doc: doc);
    if (copyPath == null) return null;
    return PdfSaveTarget(path: copyPath, overwrite: true);
  }
  if (!c.mounted) return null;
  final mode = await resolveUpfrontEditMode(c, path);
  if (mode == null) return null;
  if (mode == PdfSaveMode.same) {
    return PdfSaveTarget(path: path, overwrite: true);
  }
  final base = p.basenameWithoutExtension(path);
  final srcDir = p.dirname(path);
  final targetDir = await Directory(srcDir).exists() ? srcDir : await outDirPath();
  final copyPath = await uniquePath(targetDir, '${base}_$suggestedSuffix.pdf');
  return PdfSaveTarget(path: copyPath, overwrite: false);
}

// ───────────────────────── PDF Operations ─────────────────────────

Future<String> mergePdfs(BuildContext c, List<String> paths, void Function(String) st) async {
  final docs = <PdfDocument>[];
  try {
    var estBytes = 0;
    for (final x in paths) {
      st(p.basename(x));
      try {
        estBytes += await File(x).length();
      } catch (_) {}
      if (!c.mounted) throw 'cancelled';
      final d = await openDoc(c, x);
      if (d == null) throw 'cannot open ${p.basename(x)}';
      docs.add(d);
    }
    final out = await PdfDocument.createNew(sourceName: 'merged_${DateTime.now().microsecondsSinceEpoch}.pdf');
    out.pages = [for (final d in docs) ...d.pages];
    final target = await uniquePath(await outDirPath(), 'merged.pdf');
    final saved = await streamSavePdfDocument(
      doc: out,
      target: PdfSaveTarget(path: target, overwrite: false),
      estimatedBytes: estBytes,
      onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
    );
    return saved.path;
  } finally {
    for (final d in docs) {
      d.dispose();
    }
  }
}

Future<List<String>> splitPdf(
  BuildContext c,
  String path,
  String ranges,
  bool each,
  void Function(String) st,
) async {
  final d = await openDoc(c, path);
  if (d == null) throw 'cannot open';
  try {
    final base = p.basenameWithoutExtension(path);
    final nums = ranges.trim().isEmpty
        ? List.generate(d.pages.length, (i) => i + 1)
        : parseRanges(ranges, d.pages.length);
    if (nums.isEmpty) throw tr('لا توجد صفحات صالحة', 'No valid pages');
    final groups = each ? [for (final n in nums) [n]] : [nums];
    final res = <String>[];
    final outDir = await outDirPath();
    for (final g in groups) {
      st('${res.length + 1}/${groups.length}');
      final out = await PdfDocument.createNew(sourceName: 'split_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [for (final n in g) d.pages[n - 1]];
      final dst = await uniquePath(outDir, each ? '${base}_p${g.first}.pdf' : '${base}_extract.pdf');
      final saved = await streamSavePdfDocument(
        doc: out,
        target: PdfSaveTarget(path: dst, overwrite: false),
        bumpRev: false,
      );
      res.add(saved.path);
    }
    loadIndex(silent: true);
    return res;
  } finally {
    d.dispose();
  }
}

Future<String?> unlockPdf(BuildContext c, String path) async {
  final dest = await preparePdfEditSession(c, path, 'unlocked');
  if (dest == null || !c.mounted) return null;
  SafeSaveResult? saved;
  saved = await busy<SafeSaveResult>(c, (st) async {
    final d = await openDoc(c, path);
    if (d == null) throw 'cannot open';
    final est = await File(path).length().catchError((_) => 0);
    return streamSavePdfDocument(
      doc: d,
      target: dest,
      removeSecurity: true,
      estimatedBytes: est,
      onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
    );
  });
  if (saved != null && c.mounted) notifySaveResult(c, saved);
  return saved?.path;
}

Future<String?> compressPdf(BuildContext c, String path, int preset, PdfSaveTarget dest) async {
  final scale = [1.0, 1.5, 2.0][preset], q = [45, 65, 80][preset];
  final saved = await busy<SafeSaveResult>(c, (st) async {
    PdfDocument? d = await openDoc(c, path);
    if (d == null) throw 'cannot open';
    final parts = <PdfDocument>[];
    try {
      for (final pg in d.pages) {
        st('${pg.pageNumber}/${d.pages.length}');
        final maxSide = math.max(pg.width, pg.height);
        final safeScale = math.min(scale, 2000.0 / math.max(1.0, maxSide));
        final im = await renderPage(pg, safeScale);
        if (im == null) throw 'render failed';
        final jpg = await compute(_encJpg, [im.pixels, im.width, im.height, q, img.ChannelOrder.bgra]);
        im.dispose();
        parts.add(await jpegPage(jpg, pg.width, pg.height, 'c${DateTime.now().microsecondsSinceEpoch}_${pg.pageNumber}'));
      }
      final out = await PdfDocument.createNew(sourceName: 'compressed_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [for (final x in parts) x.pages.first];
      return await streamSavePdfDocument(
        doc: out,
        target: dest,
        onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
        beforeSwap: () async {
          for (final x in parts) {
            x.dispose();
          }
          parts.clear();
          d?.dispose();
          d = null;
        },
      );
    } finally {
      for (final x in parts) {
        x.dispose();
      }
      d?.dispose();
    }
  });
  if (saved != null && c.mounted) notifySaveResult(c, saved);
  return saved?.path;
}

Future<String?> _applyOverlayPerPage(
  BuildContext c,
  String path,
  PdfSaveTarget dest,
  void Function(Canvas cv, Size s, int pageNum, int total) drawOverlay,
) async {
  final saved = await busy<SafeSaveResult>(c, (st) async {
    PdfDocument? d = await openDoc(c, path);
    if (d == null) throw 'cannot open';
    final parts = <PdfDocument>[];
    try {
      final total = d.pages.length;
      for (var i = 0; i < total; i++) {
        st('${i + 1}/$total');
        final pg = d.pages[i];
        final sc = math.min(2.2, 1800 / math.max(pg.width, pg.height));
        final im = (await renderPage(pg, sc))!;
        final base = await im.createImage();
        final w = im.width, h = im.height;
        im.dispose();
        final rec = ui.PictureRecorder();
        final cv = Canvas(rec);
        cv.drawImage(base, Offset.zero, Paint());
        drawOverlay(cv, Size(w.toDouble(), h.toDouble()), i + 1, total);
        final merged = await rec.endRecording().toImage(w, h);
        final bd = (await merged.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final jpg = await compute(_encJpg, [bd.buffer.asUint8List(), w, h, 86, img.ChannelOrder.rgba]);
        base.dispose();
        merged.dispose();
        parts.add(await jpegPage(jpg, pg.width, pg.height, 'ov_${DateTime.now().microsecondsSinceEpoch}_$i'));
      }
      final out = await PdfDocument.createNew(sourceName: 'ov_out_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [for (final x in parts) x.pages.first];
      return await streamSavePdfDocument(
        doc: out,
        target: dest,
        onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
        beforeSwap: () async {
          for (final x in parts) {
            x.dispose();
          }
          parts.clear();
          d?.dispose();
          d = null;
        },
      );
    } finally {
      for (final x in parts) {
        x.dispose();
      }
      d?.dispose();
    }
  });
  if (saved != null && c.mounted) notifySaveResult(c, saved);
  return saved?.path;
}

Future<String?> watermarkPdfDialog(BuildContext c, String path, {PdfDocument? doc, bool forcedViewOnly = false}) async {
  final dest = await preparePdfEditSession(c, path, 'watermark', doc: doc, forcedViewOnly: forcedViewOnly);
  if (dest == null || !c.mounted) return null;

  final tc = TextEditingController();
  var pos = 0;
  var opacity = 0.25;
  Color col = Colors.red;

  final ok = await showDialog<bool>(
    context: c,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        icon: const ToolThumb(ThumbKind.watermark, size: 46),
        title: Text(tr('إضافة علامة مائية', 'Add watermark')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: tc,
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr('مثال: سري / نسخة خاصة', 'e.g. CONFIDENTIAL'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
              ChoiceChip(label: Text(tr('مائل بالوسط', 'Diagonal')), selected: pos == 0, onSelected: (_) => set(() => pos = 0)),
              ChoiceChip(label: Text(tr('أعلى', 'Header')), selected: pos == 1, onSelected: (_) => set(() => pos = 1)),
              ChoiceChip(label: Text(tr('أسفل', 'Footer')), selected: pos == 2, onSelected: (_) => set(() => pos = 2)),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Text(tr('الشفافية', 'Opacity')),
              Expanded(child: Slider(min: 0.1, max: 0.8, value: opacity, onChanged: (v) => set(() => opacity = v))),
              Text('${(opacity * 100).round()}%'),
            ]),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final cc in [Colors.red, Colors.blue, Colors.black, Colors.grey, Colors.green])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: GestureDetector(
                    onTap: () => set(() => col = cc),
                    child: CircleAvatar(
                      radius: 13,
                      backgroundColor: cc,
                      child: col == cc ? const Icon(Icons.check, size: 15, color: Colors.white) : null,
                    ),
                  ),
                ),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('ok'))),
        ],
      ),
    ),
  );
  final text = tc.text.trim();
  tc.dispose();
  if (ok != true || text.isEmpty || !c.mounted) return null;

  final srcPath = dest.overwrite && dest.path != path ? dest.path : path;
  final saved = await _applyOverlayPerPage(c, srcPath, dest, (cv, s, _, _) {
    final isRtl = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
    final fs = pos == 0 ? s.width * 0.10 : s.width * 0.036;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: 'Tajawal', fontSize: fs, fontWeight: FontWeight.w800, color: col.withValues(alpha: opacity)),
      ),
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
    )..layout(maxWidth: s.width * 0.9);
    if (pos == 0) {
      cv.save();
      cv.translate(s.width / 2, s.height / 2);
      cv.rotate(-0.55);
      tp.paint(cv, Offset(-tp.width / 2, -tp.height / 2));
      cv.restore();
    } else if (pos == 1) {
      tp.paint(cv, Offset((s.width - tp.width) / 2, s.height * 0.025));
    } else {
      tp.paint(cv, Offset((s.width - tp.width) / 2, s.height * 0.94));
    }
  });
  if (saved != null && c.mounted) savedSnack(c, saved);
  return saved;
}

Future<String?> pageNumbersDialog(BuildContext c, String path, {PdfDocument? doc, bool forcedViewOnly = false}) async {
  final dest = await preparePdfEditSession(c, path, 'numbered', doc: doc, forcedViewOnly: forcedViewOnly);
  if (dest == null || !c.mounted) return null;

  var withTotal = true;
  var pos = 0;

  final ok = await showDialog<bool>(
    context: c,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        icon: const ToolThumb(ThumbKind.pageNumbers, size: 46),
        title: Text(tr('ترقيم الصفحات', 'Add page numbers')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
            ChoiceChip(label: const Text('1 / N'), selected: withTotal, onSelected: (_) => set(() => withTotal = true)),
            ChoiceChip(label: const Text('1, 2, 3'), selected: !withTotal, onSelected: (_) => set(() => withTotal = false)),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
            ChoiceChip(label: Text(tr('وسط الأسفل', 'Center')), selected: pos == 0, onSelected: (_) => set(() => pos = 0)),
            ChoiceChip(label: Text(tr('يمين الأسفل', 'Right')), selected: pos == 1, onSelected: (_) => set(() => pos = 1)),
            ChoiceChip(label: Text(tr('يسار الأسفل', 'Left')), selected: pos == 2, onSelected: (_) => set(() => pos = 2)),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('ok'))),
        ],
      ),
    ),
  );
  if (ok != true || !c.mounted) return null;

  final srcPath = dest.overwrite && dest.path != path ? dest.path : path;
  final saved = await _applyOverlayPerPage(c, srcPath, dest, (cv, s, pn, total) {
    final label = withTotal ? '$pn / $total' : '$pn';
    final fs = s.width * 0.028;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(fontFamily: 'Tajawal', fontSize: fs, fontWeight: FontWeight.w800, color: Colors.black87),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final y = s.height * 0.955;
    final x = switch (pos) {
      1 => s.width - tp.width - s.width * 0.05,
      2 => s.width * 0.05,
      _ => (s.width - tp.width) / 2,
    };
    final bg = Rect.fromCenter(
      center: Offset(x + tp.width / 2, y + tp.height / 2),
      width: tp.width + fs * 0.8,
      height: tp.height + fs * 0.35,
    );
    cv.drawRRect(RRect.fromRectAndRadius(bg, const Radius.circular(6)), Paint()..color = Colors.white.withValues(alpha: 0.78));
    tp.paint(cv, Offset(x, y));
  });
  if (saved != null && c.mounted) savedSnack(c, saved);
  return saved;
}

Future<void> extractTextDialog(BuildContext c, String path, {int? currentPage}) async {
  var onlyCurrent = currentPage != null;
  if (currentPage != null) {
    final choice = await showDialog<bool>(
      context: c,
      builder: (dc) => AlertDialog(
        icon: const ToolThumb(ThumbKind.extractText, size: 46),
        title: Text(tr('استخراج النص', 'Extract text')),
        content: Text(tr('اختر نطاق استخراج النص من ملف PDF:', 'Choose which text to extract:')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, null), child: Text(t('cancel'))),
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(tr('كل الصفحات', 'All pages'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(tr('الصفحة $currentPage فقط', 'Page $currentPage only'))),
        ],
      ),
    );
    if (choice == null || !c.mounted) return;
    onlyCurrent = choice;
  }

  final text = await busy<String>(c, (st) async {
    final d = await openDoc(c, path);
    if (d == null) throw 'cannot open';
    try {
      final buf = StringBuffer();
      if (onlyCurrent && currentPage != null) {
        st('${t('page')} $currentPage');
        final raw = await d.pages[(currentPage - 1).clamp(0, d.pages.length - 1)].loadText();
        buf.writeln(raw?.fullText ?? '');
      } else {
        for (var i = 0; i < d.pages.length; i++) {
          st('${i + 1}/${d.pages.length}');
          final raw = await d.pages[i].loadText();
          final txt = raw?.fullText.trim() ?? '';
          if (txt.isNotEmpty) {
            buf.writeln('─── ${t('page')} ${i + 1} ───');
            buf.writeln(txt);
            buf.writeln();
          }
        }
      }
      return buf.toString().trim();
    } finally {
      d.dispose();
    }
  });

  if (text == null || !c.mounted) return;
  if (text.isEmpty) {
    final goOcr = await showDialog<bool>(
      context: c,
      builder: (dc) => AlertDialog(
        icon: const ToolThumb(ThumbKind.ocr, size: 48),
        title: Text(tr('الملف مصوّر (Scanned PDF)', 'Scanned / Image PDF')),
        content: Text(tr(
          'لا توجد طبقة نصية داخل هذه الصفحات. هل تريد تشغيل التعرف الضوئي OCR (عربي + إنجليزي بدون إنترنت) لاستخراج النص أو تحويل الملف لـ PDF قابل للبحث؟',
          'No embedded text found. Run offline Arabic+English OCR to extract text or create a searchable PDF?',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.document_scanner_rounded),
            label: Text(tr('تشغيل OCR', 'Run OCR')),
            onPressed: () => Navigator.pop(dc, true),
          ),
        ],
      ),
    );
    if (goOcr == true && c.mounted) {
      Navigator.push(c, MaterialPageRoute(builder: (_) => PdfOcrScreen(path, initialPage: currentPage ?? 1)));
    }
    return;
  }

  await showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    builder: (b) => SafeArea(
      child: SizedBox(
        height: MediaQuery.of(b).size.height * 0.78,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Expanded(child: Text(tr('النص المستخرج', 'Extracted text'), style: const TextStyle(fontSize: 17))),
              IconButton(
                tooltip: tr('نسخ الكل', 'Copy all'),
                icon: const Icon(Icons.copy),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  notifyCmd(b, tr('تم نسخ النص إلى الحافظة', 'Copied to clipboard'), icon: Icons.copy);
                },
              ),
              IconButton(
                tooltip: tr('حفظ كملف TXT', 'Save as .txt'),
                icon: const Icon(Icons.save_alt),
                onPressed: () async {
                  final saved = await saveBytes(
                    Uint8List.fromList(utf8.encode(text)),
                    '${p.basenameWithoutExtension(path)}.txt',
                  );
                  if (b.mounted) {
                    notifyCmd(b, tr('تم الحفظ: ${p.basename(saved)}', 'Saved: ${p.basename(saved)}'),
                        icon: Icons.check_circle);
                  }
                },
              ),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: SelectableText(text, style: const TextStyle(fontSize: 15, height: 1.55)),
            ),
          ),
        ]),
      ),
    ),
  );
}

// ───────────────────────── File Picker ─────────────────────────

class PickScreen extends StatefulWidget {
  final FType type;
  final Set<FType>? allowedTypes;
  final bool multi;
  const PickScreen(this.type, {this.allowedTypes, this.multi = false, super.key});
  @override
  State<PickScreen> createState() => _PickScreenState();
}

class _PickScreenState extends State<PickScreen> {
  final sel = <String>[];
  String q = '';
  String? volFilter; // null = all

  @override
  Widget build(BuildContext context) {
    if (widget.allowedTypes == null && widget.type == FType.image) {
      return ImageGridPickerScreen(multi: widget.multi);
    }
    final allowed = widget.allowedTypes ?? {widget.type};
    final allOfType = (index.value ?? []).where((f) => allowed.contains(f.type)).toList()
      ..sort((a, b) => b.modified.compareTo(a.modified));
    final volCounts = <String, int>{};
    for (final f in allOfType) {
      final vp = volumeForPath(f.path).path;
      volCounts[vp] = (volCounts[vp] ?? 0) + 1;
    }
    final vols = storageVolumes.value.where((v) => (volCounts[v.path] ?? 0) > 0).toList();
    if (volFilter != null && !volCounts.containsKey(volFilter)) {
      volFilter = null;
    }
    final all = allOfType.where((f) {
      if (volFilter != null && volumeForPath(f.path).path != volFilter) return false;
      if (q.isNotEmpty && !f.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
          onChanged: (v) => setState(() => q = v.toLowerCase()),
        ),
        actions: [
          if (widget.multi)
            TextButton(
              onPressed: sel.isEmpty ? null : () => Navigator.pop(context, sel),
              child: Text('${t('ok')} (${sel.length})'),
            ),
        ],
      ),
      body: Column(children: [
        if (vols.length > 1)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 4, left: 2),
                  child: ChoiceChip(
                    label: Text('${tr('الكل', 'All')} (${allOfType.length})'),
                    selected: volFilter == null,
                    onSelected: (_) => setState(() => volFilter = null),
                  ),
                ),
                for (final v in vols)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      avatar: Icon(volumeIcon(v), size: 16),
                      label: Text('${friendlyVolumeTitle(v)} (${volCounts[v.path]})'),
                      selected: volFilter == v.path,
                      onSelected: (_) => setState(() => volFilter = v.path),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: all.isEmpty
              ? Center(child: Text(t('empty')))
              : ListView.builder(
                  itemCount: all.length,
                  itemBuilder: (_, i) {
                    final f = all[i];
                    final n = sel.indexOf(f.path);
                    final vTitle = friendlyVolumeTitle(volumeForPath(f.path));
                    return ListTile(
                      leading: Icon(iconOf(f.type), color: colorOf(f.type)),
                      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('$vTitle • ${fmtSize(f.size)} • ${f.modified.toString().substring(0, 10)}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (f.type == FType.pdf)
                          IconButton(
                            tooltip: tr('معاينة الملف', 'Preview PDF'),
                            icon: const Icon(Icons.visibility),
                            onPressed: () => openFile(context, f),
                          ),
                        if (n >= 0) CircleAvatar(radius: 14, child: Text('${n + 1}')),
                      ]),
                      onTap: () {
                        if (!widget.multi) return Navigator.pop(context, [f.path]);
                        setState(() => n >= 0 ? sel.remove(f.path) : sel.add(f.path));
                      },
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

Future<List<String>?> pick(BuildContext c, FType type, {Set<FType>? allowedTypes, bool multi = false}) =>
    Navigator.push<List<String>>(
      c,
      MaterialPageRoute(builder: (_) => PickScreen(type, allowedTypes: allowedTypes, multi: multi)),
    );

// ───────────────────────── Dialogs ─────────────────────────

void splitDialog(BuildContext c, String path) {
  final tc = TextEditingController();
  var each = false;
  showDialog(
    context: c,
    builder: (dc) => StatefulBuilder(
      builder: (_, set) => AlertDialog(
        icon: const ToolThumb(ThumbKind.split, size: 46),
        title: Text(tr('تقسيم / استخراج صفحات', 'Split / Extract')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: tc,
            decoration: const InputDecoration(
              hintText: '1-3, 5, 8-  (فارغ = الكل)',
              border: OutlineInputBorder(),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('ملف منفصل لكل صفحة', 'One file per page')),
            value: each,
            onChanged: (v) => set(() => each = v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          FilledButton(
            onPressed: () async {
              Navigator.pop(dc);
              final r = await busy(c, (st) => splitPdf(c, path, tc.text, each, st));
              if (r != null && r.isNotEmpty && c.mounted) savedSnack(c, r.last);
            },
            child: Text(t('ok')),
          ),
        ],
      ),
    ),
  );
}

Future<String?> compressDialog(BuildContext c, String path, {PdfDocument? doc, bool forcedViewOnly = false}) async {
  final dest = await preparePdfEditSession(c, path, 'compressed', doc: doc, forcedViewOnly: forcedViewOnly);
  if (dest == null || !c.mounted) return null;

  final preset = await showDialog<int>(
    context: c,
    builder: (dc) => SimpleDialog(
      title: Row(children: [
        const ToolThumb(ThumbKind.compress, size: 36),
        const SizedBox(width: 10),
        Text(tr('ضغط حجم PDF', 'Compress PDF')),
      ]),
      children: [
        for (final e in [
          (0, tr('ضغط عالي (أصغر حجم)', 'High compression (smallest)')),
          (1, tr('ضغط متوسط (متوازن)', 'Medium (balanced)')),
          (2, tr('ضغط منخفض (جودة عالية)', 'Low compression (high quality)')),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dc, e.$1),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(e.$2)),
          ),
      ],
    ),
  );
  if (preset == null || !c.mounted) return null;

  final srcPath = dest.overwrite && dest.path != path ? dest.path : path;
  final before = File(srcPath).lengthSync();
  final r = await compressPdf(c, srcPath, preset, dest);
  if (r != null && c.mounted) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text('${fmtSize(before)} → ${fmtSize(File(r).lengthSync())}'),
      action: SnackBarAction(label: tr('فتح', 'Open'), onPressed: () => openFile(c, infoOf(r))),
    ));
  }
  return r;
}

// ───────────────────────── Add Page Dialog (Templates & Full Settings) ─────────────────────────

enum _PageTpl { blank, ruled, grid, dotted, fromImage }

Future<(String, int)?> addPageToPdfDialog(
  BuildContext c,
  String path, {
  PdfDocument? doc,
  int currentPage = 1,
  bool forcedViewOnly = false,
  PdfSaveTarget? existingTarget,
}) async {
  var tpl = _PageTpl.blank;
  var sizeKey = doc != null ? 'match' : 'a4';
  var landscape = false;
  var paperColor = Colors.white;
  var count = 1;
  var insertWhere = 'after'; // after | before | start | end

  final ok = await showDialog<bool>(
    context: c,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        icon: const ToolThumb(ThumbKind.addPage, size: 46),
        title: Text(tr('إضافة صفحة جديدة', 'Add new page')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('نوع الصفحة', 'Page template'), style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in [
                (_PageTpl.blank, tr('بيضاء', 'Blank')),
                (_PageTpl.ruled, tr('مسطّرة', 'Lined')),
                (_PageTpl.grid, tr('مربعات', 'Grid')),
                (_PageTpl.dotted, tr('منقّطة', 'Dotted')),
                (_PageTpl.fromImage, tr('من صورة', 'From image')),
              ])
                ChoiceChip(
                  label: Text(e.$2, style: const TextStyle(fontSize: 12)),
                  selected: tpl == e.$1,
                  onSelected: (_) => set(() => tpl = e.$1),
                ),
            ]),
            if (tpl != _PageTpl.fromImage) ...[
              const SizedBox(height: 12),
              Text(tr('مقاس الصفحة', 'Page size'), style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (doc != null)
                  ChoiceChip(label: Text(tr('نفس الحالي', 'Match current'), style: const TextStyle(fontSize: 12)), selected: sizeKey == 'match', onSelected: (_) => set(() => sizeKey = 'match')),
                for (final sk in [('a4', 'A4'), ('letter', 'Letter'), ('a3', 'A3'), ('a5', 'A5')])
                  ChoiceChip(label: Text(sk.$2, style: const TextStyle(fontSize: 12)), selected: sizeKey == sk.$1, onSelected: (_) => set(() => sizeKey = sk.$1)),
              ]),
              const SizedBox(height: 10),
              Text(tr('الاتجاه', 'Orientation'), style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: ChoiceChip(
                    avatar: const Icon(Icons.crop_portrait, size: 17),
                    label: Text(tr('طولي', 'Portrait')),
                    selected: !landscape,
                    onSelected: (_) => set(() => landscape = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    avatar: const Icon(Icons.crop_landscape, size: 17),
                    label: Text(tr('عرضي', 'Landscape')),
                    selected: landscape,
                    onSelected: (_) => set(() => landscape = true),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Text(tr('لون الورقة', 'Paper color'), style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final col in [
                  Colors.white,
                  const Color(0xFFFDF8E4),
                  const Color(0xFFFFF9C4),
                  const Color(0xFFF1F3F4),
                  const Color(0xFF1E242B),
                ])
                  GestureDetector(
                    onTap: () => set(() => paperColor = col),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: col,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: paperColor == col ? Colors.blue : Colors.grey,
                          width: paperColor == col ? 3 : 1.2,
                        ),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Text(tr('عدد الصفحات', 'Page count')),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: count > 1 ? () => set(() => count--) : null,
                ),
                Text('$count', style: const TextStyle(fontSize: 15)),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: count < 20 ? () => set(() => count++) : null,
                ),
              ]),
            ],
            const SizedBox(height: 10),
            Text(tr('مكان الإدراج', 'Insert position'), style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final ip in [
                ('after', tr('بعد الصفحة $currentPage', 'After p.$currentPage')),
                ('before', tr('قبل الصفحة $currentPage', 'Before p.$currentPage')),
                ('start', tr('في البداية', 'At start')),
                ('end', tr('في النهاية', 'At end')),
              ])
                ChoiceChip(
                  label: Text(ip.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: insertWhere == ip.$1,
                  onSelected: (_) => set(() => insertWhere = ip.$1),
                ),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: Text(tr('إضافة', 'Add')),
            onPressed: () => Navigator.pop(dc, true),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !c.mounted) return null;

  List<String>? pickedImgs;
  if (tpl == _PageTpl.fromImage) {
    pickedImgs = await Navigator.push<List<String>>(
      c,
      MaterialPageRoute(builder: (_) => const ImageGridPickerScreen(multi: true)),
    );
    if (pickedImgs == null || pickedImgs.isEmpty || !c.mounted) return null;
  }

  final dest = existingTarget ??
      await preparePdfEditSession(c, path, 'pages', doc: doc, forcedViewOnly: forcedViewOnly);
  if (dest == null || !c.mounted) return null;

  final srcPath = dest.overwrite && File(dest.path).existsSync() ? dest.path : path;
  final result = await busy<(SafeSaveResult, int)>(c, (st) async {
    st(tr('جاري إضافة الصفحات...', 'Adding pages...'));
    final d = await openDoc(c, srcPath);
    if (d == null) throw 'cannot open';
    final extras = <PdfDocument>[];
    try {
      final total = d.pages.length;
      final curIdx = (currentPage - 1).clamp(0, math.max(0, total - 1)).toInt();
      final insertIdx = switch (insertWhere) {
        'start' => 0,
        'end' => total,
        'before' => curIdx,
        _ => (curIdx + 1).clamp(0, total).toInt(),
      };

      if (tpl == _PageTpl.fromImage && pickedImgs != null) {
        for (var i = 0; i < pickedImgs.length; i++) {
          st('${i + 1}/${pickedImgs.length}');
          final raw = await File(pickedImgs[i]).readAsBytes();
          final r = await compute(_encodePickedImgForPage, raw);
          if (r == null) continue;
          extras.add(await jpegPage(r.$1, r.$2, r.$3, 'addimg_${DateTime.now().microsecondsSinceEpoch}_$i'));
        }
      } else {
        double pw, ph;
        if (sizeKey == 'match' && total > 0) {
          final mp = d.pages[curIdx];
          pw = mp.width;
          ph = mp.height;
        } else {
          final base = switch (sizeKey) {
            'letter' => (612.0, 792.0),
            'a3' => (842.0, 1191.0),
            'a5' => (420.0, 595.0),
            _ => (595.0, 842.0),
          };
          pw = base.$1;
          ph = base.$2;
        }
        final isCurrentlyLand = pw > ph;
        if (landscape != isCurrentlyLand) {
          final tmp = pw;
          pw = ph;
          ph = tmp;
        }
        final scale = math.min(2.2, 1600 / math.max(pw, ph));
        final pxW = (pw * scale).round().clamp(300, 2200).toInt();
        final pxH = (ph * scale).round().clamp(300, 2200).toInt();
        final rec = ui.PictureRecorder();
        final cv = Canvas(rec);
        cv.drawRect(Rect.fromLTWH(0, 0, pxW.toDouble(), pxH.toDouble()), Paint()..color = paperColor);
        final isDark = paperColor.computeLuminance() < 0.3;
        final lineCol = isDark ? Colors.white.withValues(alpha: 0.18) : Colors.blueGrey.withValues(alpha: 0.28);
        final lp = Paint()..color = lineCol..strokeWidth = 1.6;
        final step = pxW / 18.0;
        if (tpl == _PageTpl.ruled) {
          for (var y = step * 1.6; y < pxH - step * 0.8; y += step * 0.85) {
            cv.drawLine(Offset(step * 0.7, y), Offset(pxW - step * 0.7, y), lp);
          }
          cv.drawLine(
            Offset(pxW - step * 1.4, step * 0.6),
            Offset(pxW - step * 1.4, pxH - step * 0.6),
            Paint()..color = Colors.red.withValues(alpha: isDark ? 0.32 : 0.24)..strokeWidth = 1.8,
          );
        } else if (tpl == _PageTpl.grid) {
          for (var x = step; x < pxW; x += step) {
            cv.drawLine(Offset(x, 0), Offset(x, pxH.toDouble()), lp);
          }
          for (var y = step; y < pxH; y += step) {
            cv.drawLine(Offset(0, y), Offset(pxW.toDouble(), y), lp);
          }
        } else if (tpl == _PageTpl.dotted) {
          final dp = Paint()..color = lineCol.withValues(alpha: isDark ? 0.42 : 0.55);
          for (var x = step; x < pxW; x += step) {
            for (var y = step; y < pxH; y += step) {
              cv.drawCircle(Offset(x, y), 2.3, dp);
            }
          }
        }
        final im = await rec.endRecording().toImage(pxW, pxH);
        final bd = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final jpg = await compute(_encJpg, [bd.buffer.asUint8List(), pxW, pxH, 86, img.ChannelOrder.rgba]);
        im.dispose();
        for (var i = 0; i < count; i++) {
          extras.add(await jpegPage(jpg, pw, ph, 'addpg_${DateTime.now().microsecondsSinceEpoch}_$i'));
        }
      }

      if (extras.isEmpty) throw 'no pages created';
      final mergedPages = [...d.pages];
      mergedPages.insertAll(insertIdx, extras.map((x) => x.pages.first));
      final out = await PdfDocument.createNew(sourceName: 'addpg_out_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = mergedPages;
      final saved = await streamSavePdfDocument(
        doc: out,
        target: dest,
        onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
        beforeSwap: () async {
          for (final x in extras) {
            x.dispose();
          }
          extras.clear();
          d.dispose();
        },
      );
      return (saved, insertIdx + 1);
    } finally {
      for (final x in extras) {
        x.dispose();
      }
      try {
        d.dispose();
      } catch (_) {}
    }
  });
  if (result != null && c.mounted) {
    notifySaveResult(c, result.$1, okMessage: tr('تمت إضافة الصفحة بنجاح', 'Page(s) added'));
  }
  return result == null ? null : (result.$1.path, result.$2);
}

(Uint8List, double, double)? _encodePickedImgForPage(Uint8List raw) {
  var im = img.decodeImage(raw);
  if (im == null) return null;
  im = img.bakeOrientation(im).convert(numChannels: 3);
  final k = 595.0 / im.width;
  return (Uint8List.fromList(img.encodeJpg(im, quality: 86)), 595.0, im.height * k);
}

// ───────────────────────── Standalone PDF Tools Hub (Pick Tool → Pick File) ─────────────────────────

class PdfToolsScreen extends StatelessWidget {
  const PdfToolsScreen({super.key});

  Map<String, (ThumbKind, String, Future<void> Function(BuildContext))> _buildToolsMap() => {
        'new_pdf': (
          ThumbKind.newPdf,
          tr('إنشاء ملف PDF جديد', 'Create New PDF'),
          (c) async {
            await createBlankPdfDialog(c);
          },
        ),
        'annotate': (
          ThumbKind.annotate,
          tr('كتابة وتعليق وتوقيع', 'Annotate & Write'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              Navigator.push(
                c,
                MaterialPageRoute(builder: (_) => PdfScreen(infoOf(l.first), startInEditMode: true)),
              );
            }
          },
        ),
        'add_img': (
          ThumbKind.addImage,
          tr('إضافة صورة على PDF', 'Add Image to PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              Navigator.push(
                c,
                MaterialPageRoute(
                  builder: (_) => PdfScreen(infoOf(l.first), startInEditMode: true, initialAction: 'add_img'),
                ),
              );
            }
          },
        ),
        'add_page': (
          ThumbKind.addPage,
          tr('إضافة صفحة جديدة لـ PDF', 'Add Page to PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              final res = await addPageToPdfDialog(c, l.first);
              if (res != null && c.mounted) savedSnack(c, res.$1);
            }
          },
        ),
        'organize': (
          ThumbKind.organize,
          tr('ترتيب وتدوير وإضافة صفحات', 'Organize Pages'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              Navigator.push(c, MaterialPageRoute(builder: (_) => OrganizeScreen(l.first)));
            }
          },
        ),
        'merge': (
          ThumbKind.merge,
          tr('دمج ملفات PDF', 'Merge PDFs'),
          (c) async {
            final l = await pick(c, FType.pdf, multi: true);
            if (l == null || l.length < 2 || !c.mounted) return;
            final r = await busy(c, (st) => mergePdfs(c, l, st));
            if (r != null && c.mounted) savedSnack(c, r);
          },
        ),
        'split': (
          ThumbKind.split,
          tr('تقسيم / استخراج صفحات', 'Split / Extract'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) splitDialog(c, l.first);
          },
        ),
        'compress': (
          ThumbKind.compress,
          tr('ضغط حجم PDF', 'Compress PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) await compressDialog(c, l.first);
          },
        ),
        'images': (
          ThumbKind.pdfToImg,
          tr('PDF ← صور', 'PDF → Images'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              Navigator.push(c, MaterialPageRoute(builder: (_) => PdfToImagesScreen(l.first)));
            }
          },
        ),
        'from_img': (
          ThumbKind.imgToPdf,
          tr('صور ← PDF', 'Images → PDF'),
          (c) async {
            Navigator.push(c, MaterialPageRoute(builder: (_) => const ImagesToPdfScreen()));
          },
        ),
        'watermark': (
          ThumbKind.watermark,
          tr('علامة مائية', 'Watermark'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) await watermarkPdfDialog(c, l.first);
          },
        ),
        'numbers': (
          ThumbKind.pageNumbers,
          tr('ترقيم الصفحات', 'Page Numbers'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) await pageNumbersDialog(c, l.first);
          },
        ),
        'extract': (
          ThumbKind.extractText,
          tr('استخراج ونسخ النص', 'Extract Text'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) await extractTextDialog(c, l.first);
          },
        ),
        'unlock': (
          ThumbKind.unlock,
          tr('فك الحماية', 'Unlock PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l == null || !c.mounted) return;
            final r = await unlockPdf(c, l.first);
            if (r != null && c.mounted) savedSnack(c, r);
          },
        ),
        'scanner': (
          ThumbKind.scanner,
          tr('ماسح المستندات بالكاميرا ← PDF', 'Camera Scanner → PDF'),
          (c) async {
            Navigator.push(c, MaterialPageRoute(builder: (_) => const DocumentScannerScreen()));
          },
        ),
        'ocr': (
          ThumbKind.ocr,
          tr('التعرف الضوئي OCR وتحويل لقابل للبحث', 'Offline OCR & Searchable PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              Navigator.push(c, MaterialPageRoute(builder: (_) => PdfOcrScreen(l.first)));
            }
          },
        ),
        'doc_to_pdf': (
          ThumbKind.docToPdf,
          tr('تحويل Office / نص / كود / كتب ← PDF', 'Docs / Code / EPUB → PDF'),
          (c) async {
            final l = await pick(c, FType.office, allowedTypes: const {FType.office, FType.code, FType.book});
            if (l != null && c.mounted) {
              await convertAnyFileToPdfDialog(c, initialPath: l.first);
            }
          },
        ),
        'crop': (
          ThumbKind.cropMargins,
          tr('قص الهوامش البيضاء', 'Crop PDF Margins'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              await showCropMarginsDialog(c, l.first);
            }
          },
        ),
        'forms': (
          ThumbKind.forms,
          tr('تعبئة نماذج واستمارات PDF', 'Fill AcroForms'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              await showAcroFormsSheet(c, l.first);
            }
          },
        ),
        'lock_pdf': (
          ThumbKind.lockPdf,
          tr('قفل وتشفير PDF بكلمة مرور', 'Encrypt & Lock PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              await lockPdfDialog(c, l.first);
            }
          },
        ),
        'redact': (
          ThumbKind.redact,
          tr('طمس أمني نهائي للنصوص الحساسة', 'True Security Redaction'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              Navigator.push(
                c,
                MaterialPageRoute(
                  builder: (_) => PdfScreen(infoOf(l.first), startInEditMode: true, initialAction: 'redact'),
                ),
              );
            }
          },
        ),
        'flatten': (
          ThumbKind.flatten,
          tr('تسطيح التعليقات والنماذج (Flatten)', 'Flatten PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              await flattenPdfDialog(c, l.first);
            }
          },
        ),
        'print': (
          ThumbKind.printPdf,
          tr('طباعة ملف PDF مباشرة', 'Print PDF'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              await printPdfDialog(c, l.first);
            }
          },
        ),
        'metadata': (
          ThumbKind.metadata,
          tr('عرض وتعديل البيانات الوصفية', 'Edit PDF Metadata'),
          (c) async {
            final l = await pick(c, FType.pdf);
            if (l != null && c.mounted) {
              await showPdfMetadataDialog(c, l.first);
            }
          },
        ),
      };

  void _showReorderSheet(BuildContext context, Map<String, (ThumbKind, String, Future<void> Function(BuildContext))> map) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (b) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(b).size.height * 0.76,
          child: ListenableBuilder(
            listenable: Listenable.merge([AppState.pdfHubOrder, AppState.hiddenPdfHubTools]),
            builder: (_, _) {
              final order = AppState.pdfHubOrder.value;
              final hidden = AppState.hiddenPdfHubTools.value;
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        tr('ترتيب وإظهار/إخفاء أدوات PDF', 'Reorder & hide PDF tools'),
                        style: const TextStyle(fontSize: 16.5),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.restore, size: 18),
                      label: Text(tr('إظهار الكل', 'Reset all')),
                      onPressed: AppState.resetPdfHubOrder,
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
                  ]),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ClipRect(
                    child: ReorderableListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                      itemCount: order.length,
                      onReorder: (oldIdx, newIdx) {
                        final next = [...order];
                        if (newIdx > oldIdx) newIdx--;
                        final item = next.removeAt(oldIdx);
                        next.insert(newIdx, item);
                        AppState.setPdfHubOrder(next);
                      },
                      itemBuilder: (_, i) {
                        final id = order[i];
                        final e = map[id]!;
                        final isVis = !hidden.contains(id);
                        return Card(
                          key: ValueKey('hub_$id'),
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            leading: Opacity(
                              opacity: isVis ? 1.0 : 0.35,
                              child: ToolThumb(e.$1, size: 40),
                            ),
                            title: Text(
                              e.$2,
                              style: TextStyle(color: isVis ? null : Colors.grey),
                            ),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              Switch(
                                value: isVis,
                                onChanged: (_) => AppState.toggleHiddenPdfHubTool(id),
                              ),
                              const Icon(Icons.drag_handle),
                            ]),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final map = _buildToolsMap();
    final cols = adaptiveCols(MediaQuery.sizeOf(context).width, tileWidth: 185, min: 2, max: 4);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('أدوات PDF الشاملة', 'PDF Tools')),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.tune),
            label: Text(tr('ترتيب وإخفاء', 'Customize')),
            onPressed: () => _showReorderSheet(context, map),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([AppState.pdfHubOrder, AppState.hiddenPdfHubTools]),
        builder: (_, _) {
          final order = AppState.pdfHubOrder.value;
          final hidden = AppState.hiddenPdfHubTools.value;
          final vis = order.where((id) => map.containsKey(id) && !hidden.contains(id)).toList();
          return GridView.count(
            crossAxisCount: cols,
            padding: const EdgeInsets.all(12),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.05,
            children: [
              for (final id in vis)
                Card(
                  elevation: 2,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => map[id]!.$3(context),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        ToolThumb(map[id]!.$1, size: 58),
                        const SizedBox(height: 10),
                        Flexible(
                          child: Text(
                            map[id]!.$2,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13.5),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
