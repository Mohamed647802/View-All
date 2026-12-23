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
import 'pdf_convert.dart';
import 'pdf_editor.dart';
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
  final created = await busy<String>(c, (st) async {
    st(tr('جاري إنشاء نسخة محلية قابلة للتعديل...', 'Creating local editable copy...'));
    Uint8List? bytes;
    if (doc != null) {
      try {
        bytes = await doc.encodePdf(removeSecurity: true);
      } catch (_) {}
    }
    if (bytes == null) {
      try {
        final opened = await PdfDocument.openFile(path);
        try {
          bytes = await opened.encodePdf(removeSecurity: true);
        } finally {
          opened.dispose();
        }
      } catch (_) {}
    }
    bytes ??= await File(path).readAsBytes();
    final saved = await saveBytes(bytes, '${base}_copy.pdf');
    AppState.bumpFileRev(saved);
    return saved;
  });

  if (created != null && c.mounted) {
    notifyCmd(
      c,
      tr('تم إنشاء نسخة محلية قابلة للتعديل: ${p.basename(created)}',
          'Created editable local copy: ${p.basename(created)}'),
      icon: Icons.check_circle,
    );
  }
  return created;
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

Future<String> writePdfToTarget(Uint8List bytes, PdfSaveTarget target, {bool bumpRev = true}) async {
  if (!target.overwrite) {
    final f = File(target.path);
    await f.writeAsBytes(bytes, flush: true);
    if (bumpRev) {
      AppState.bumpFileRev(target.path);
      loadIndex();
    }
    return target.path;
  }

  final tmpPath = '${target.path}.tmp_${DateTime.now().microsecondsSinceEpoch}';
  try {
    final tmp = File(tmpPath);
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
    if (bumpRev) {
      AppState.bumpFileRev(target.path);
      loadIndex();
    }
    return target.path;
  } catch (_) {
    try {
      final tmp = File(tmpPath);
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
    try {
      await File(target.path).writeAsBytes(bytes, flush: true);
      if (bumpRev) {
        AppState.bumpFileRev(target.path);
        loadIndex();
      }
      return target.path;
    } catch (_) {
      final fallback = await saveBytes(bytes, p.basename(target.path));
      if (bumpRev) AppState.bumpFileRev(fallback);
      return fallback;
    }
  }
}

// ───────────────────────── PDF Operations ─────────────────────────

Future<String> mergePdfs(BuildContext c, List<String> paths, void Function(String) st) async {
  final docs = <PdfDocument>[];
  try {
    for (final x in paths) {
      st(p.basename(x));
      final d = await openDoc(c, x);
      if (d == null) throw 'cannot open ${p.basename(x)}';
      docs.add(d);
    }
    final out = await PdfDocument.createNew(sourceName: 'merged_${DateTime.now().microsecondsSinceEpoch}.pdf');
    out.pages = [for (final d in docs) ...d.pages];
    st('...');
    final b = await out.encodePdf();
    out.dispose();
    return await saveBytes(b, 'merged.pdf');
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
    for (final g in groups) {
      st('${res.length + 1}/${groups.length}');
      final out = await PdfDocument.createNew(sourceName: 'split_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [for (final n in g) d.pages[n - 1]];
      final b = await out.encodePdf();
      out.dispose();
      res.add(await saveBytes(b, each ? '${base}_p${g.first}.pdf' : '${base}_extract.pdf'));
    }
    return res;
  } finally {
    d.dispose();
  }
}

Future<String?> unlockPdf(BuildContext c, String path) async {
  final dest = await preparePdfEditSession(c, path, 'unlocked');
  if (dest == null || !c.mounted) return null;
  return busy<String>(c, (st) async {
    final d = await openDoc(c, path);
    if (d == null) throw 'cannot open';
    try {
      final b = await d.encodePdf(removeSecurity: true);
      return await writePdfToTarget(b, dest);
    } finally {
      d.dispose();
    }
  });
}

Future<String?> compressPdf(BuildContext c, String path, int preset, PdfSaveTarget dest) async {
  final scale = [1.0, 1.5, 2.0][preset], q = [45, 65, 80][preset];
  return busy<String>(c, (st) async {
    final d = await openDoc(c, path);
    if (d == null) throw 'cannot open';
    final parts = <PdfDocument>[];
    try {
      for (final pg in d.pages) {
        st('${pg.pageNumber}/${d.pages.length}');
        final im = await renderPage(pg, scale);
        if (im == null) throw 'render failed';
        final jpg = await compute(_encJpg, [im.pixels, im.width, im.height, q, img.ChannelOrder.bgra]);
        im.dispose();
        parts.add(await jpegPage(jpg, pg.width, pg.height, 'c${DateTime.now().microsecondsSinceEpoch}_${pg.pageNumber}'));
      }
      final out = await PdfDocument.createNew(sourceName: 'compressed_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [for (final x in parts) x.pages.first];
      final b = await out.encodePdf();
      out.dispose();
      return await writePdfToTarget(b, dest);
    } finally {
      for (final x in parts) {
        x.dispose();
      }
      d.dispose();
    }
  });
}

Future<String?> _applyOverlayPerPage(
  BuildContext c,
  String path,
  PdfSaveTarget dest,
  void Function(Canvas cv, Size s, int pageNum, int total) drawOverlay,
) async {
  return busy<String>(c, (st) async {
    final d = await openDoc(c, path);
    if (d == null) throw 'cannot open';
    final parts = <PdfDocument>[];
    try {
      final total = d.pages.length;
      for (var i = 0; i < total; i++) {
        st('${i + 1}/$total');
        final pg = d.pages[i];
        final sc = math.min(2.2, 1800 / pg.width);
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
      final b = await out.encodePdf();
      out.dispose();
      return await writePdfToTarget(b, dest);
    } finally {
      for (final x in parts) {
        x.dispose();
      }
      d.dispose();
    }
  });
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
    notifyCmd(c, tr('لا يوجد نص قابل للاستخراج (قد تكون الصفحات مصوّرة)', 'No extractable text found'),
        icon: Icons.text_snippet_outlined);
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
  final bool multi;
  const PickScreen(this.type, {this.multi = false, super.key});
  @override
  State<PickScreen> createState() => _PickScreenState();
}

class _PickScreenState extends State<PickScreen> {
  final sel = <String>[];
  String q = '';

  @override
  Widget build(BuildContext context) {
    if (widget.type == FType.image) {
      return ImageGridPickerScreen(multi: widget.multi);
    }
    final all = (index.value ?? [])
        .where((f) => f.type == widget.type && f.name.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => b.modified.compareTo(a.modified));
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
      body: all.isEmpty
          ? Center(child: Text(t('empty')))
          : ListView.builder(
              itemCount: all.length,
              itemBuilder: (_, i) {
                final f = all[i];
                final n = sel.indexOf(f.path);
                return ListTile(
                  leading: Icon(iconOf(f.type), color: colorOf(f.type)),
                  title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${fmtSize(f.size)} • ${f.modified.toString().substring(0, 10)}'),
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
    );
  }
}

Future<List<String>?> pick(BuildContext c, FType type, {bool multi = false}) =>
    Navigator.push<List<String>>(c, MaterialPageRoute(builder: (_) => PickScreen(type, multi: multi)));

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

// ───────────────────────── Standalone PDF Tools Hub (Pick Tool → Pick File) ─────────────────────────

class PdfToolsScreen extends StatelessWidget {
  const PdfToolsScreen({super.key});

  Map<String, (ThumbKind, String, Future<void> Function(BuildContext))> _buildToolsMap() => {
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
      };

  void _showReorderSheet(BuildContext context, Map<String, (ThumbKind, String, Future<void> Function(BuildContext))> map) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (b) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(b).size.height * 0.72,
          child: ValueListenableBuilder<List<String>>(
            valueListenable: AppState.pdfHubOrder,
            builder: (_, order, _) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(children: [
                  Expanded(child: Text(tr('ترتيب أدوات PDF', 'Reorder PDF tools'), style: const TextStyle(fontSize: 17))),
                  TextButton.icon(
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(tr('استعادة', 'Reset')),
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
                      return Card(
                        key: ValueKey('hub_$id'),
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          leading: ToolThumb(e.$1, size: 40),
                          title: Text(e.$2),
                          trailing: const Icon(Icons.drag_handle),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final map = _buildToolsMap();
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('أدوات PDF الشاملة', 'PDF Tools')),
        actions: [
          IconButton(
            tooltip: tr('ترتيب الأدوات', 'Reorder tools'),
            icon: const Icon(Icons.swap_vert),
            onPressed: () => _showReorderSheet(context, map),
          ),
        ],
      ),
      body: ValueListenableBuilder<List<String>>(
        valueListenable: AppState.pdfHubOrder,
        builder: (_, order, _) => GridView.count(
          crossAxisCount: 2,
          padding: const EdgeInsets.all(12),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.05,
          children: [
            for (final id in order)
              if (map.containsKey(id))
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
                        Text(map[id]!.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5)),
                      ]),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
