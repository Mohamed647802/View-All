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

/// Runs [job] while showing a progress dialog. Returns null on failure.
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

/// "1-3,5,8-" → sorted unique 1-based page numbers.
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

// ───────────────────────── Save Destination Workflow (In-Place vs New Copy) ─────────────────────────

class PdfSaveTarget {
  final String path;
  final bool overwrite;
  const PdfSaveTarget({required this.path, required this.overwrite});
}

Future<PdfSaveTarget?> choosePdfSaveDestination(
  BuildContext c,
  String sourcePath,
  String suggestedSuffix,
) async {
  final remembered = AppState.getFileSaveMode(sourcePath);
  final effective = remembered ?? AppState.pdfSaveMode.value;
  final base = p.basenameWithoutExtension(sourcePath);
  final srcDir = p.dirname(sourcePath);

  if (effective == PdfSaveMode.same) {
    return PdfSaveTarget(path: sourcePath, overwrite: true);
  }
  if (effective == PdfSaveMode.copy) {
    final targetDir = await Directory(srcDir).exists() ? srcDir : await outDirPath();
    final copyPath = await uniquePath(targetDir, '${base}_$suggestedSuffix.pdf');
    return PdfSaveTarget(path: copyPath, overwrite: false);
  }

  var mode = PdfSaveMode.same;
  var remember = false;
  final nameCtrl = TextEditingController(text: '${base}_$suggestedSuffix');

  if (!c.mounted) return null;
  final chosen = await showDialog<PdfSaveTarget>(
    context: c,
    barrierDismissible: false,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        icon: const Icon(Icons.save_as, size: 34, color: Colors.blue),
        title: Text(tr('مكان حفظ التعديلات', 'Save destination'), textAlign: TextAlign.center),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            RadioGroup<PdfSaveMode>(
              groupValue: mode,
              onChanged: (v) => set(() => mode = v ?? PdfSaveMode.same),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                RadioListTile<PdfSaveMode>(
                  contentPadding: EdgeInsets.zero,
                  value: PdfSaveMode.same,
                  title: Text(tr('في نفس الملف الحالي', 'Overwrite current PDF')),
                  subtitle: Text(p.basename(sourcePath), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                RadioListTile<PdfSaveMode>(
                  contentPadding: EdgeInsets.zero,
                  value: PdfSaveMode.copy,
                  title: Text(tr('إنشاء ملف PDF جديد', 'Save as new PDF')),
                ),
              ]),
            ),
            if (mode == PdfSaveMode.copy)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: tr('اسم الملف الجديد', 'New filename'),
                    border: const OutlineInputBorder(),
                    suffixText: '.pdf',
                  ),
                ),
              ),
            const Divider(),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: remember,
              onChanged: (v) => set(() => remember = v ?? false),
              title: Text(
                tr('حفظ هذا الاختيار لهذا الملف', 'Remember choice for this file'),
                style: const TextStyle(fontSize: 13),
              ),
              subtitle: Text(
                tr('يمكن تعديله في أي وقت من الإعدادات', 'Change anytime in Settings'),
                style: const TextStyle(fontSize: 11),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.save),
            label: Text(tr('حفظ الآن', 'Save')),
            onPressed: () async {
              if (remember) {
                AppState.setFileSaveMode(sourcePath, mode);
              }
              if (mode == PdfSaveMode.same) {
                Navigator.pop(dc, PdfSaveTarget(path: sourcePath, overwrite: true));
              } else {
                var fname = nameCtrl.text.trim();
                if (fname.isEmpty) fname = '${base}_$suggestedSuffix';
                if (!fname.toLowerCase().endsWith('.pdf')) fname = '$fname.pdf';
                final targetDir = await Directory(srcDir).exists() ? srcDir : await outDirPath();
                final copyPath = await uniquePath(targetDir, fname);
                if (dc.mounted) {
                  Navigator.pop(dc, PdfSaveTarget(path: copyPath, overwrite: false));
                }
              }
            },
          ),
        ],
      ),
    ),
  );
  nameCtrl.dispose();
  return chosen;
}

Future<String> writePdfToTarget(Uint8List bytes, PdfSaveTarget target) async {
  if (!target.overwrite) {
    final f = File(target.path);
    await f.writeAsBytes(bytes, flush: true);
    AppState.bumpFileRev(target.path);
    loadIndex();
    return target.path;
  }

  final tmpPath = '${target.path}.tmp_${DateTime.now().microsecondsSinceEpoch}';
  try {
    final tmp = File(tmpPath);
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
    AppState.bumpFileRev(target.path);
    loadIndex();
    return target.path;
  } catch (_) {
    try {
      final tmp = File(tmpPath);
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
    try {
      await File(target.path).writeAsBytes(bytes, flush: true);
      AppState.bumpFileRev(target.path);
      loadIndex();
      return target.path;
    } catch (_) {
      final fallback = await saveBytes(bytes, p.basename(target.path));
      AppState.bumpFileRev(fallback);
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
  final dest = await choosePdfSaveDestination(c, path, 'unlocked');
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

/// quality preset 0 low, 1 medium, 2 high
Future<String?> compressPdf(BuildContext c, String path, int preset) async {
  final dest = await choosePdfSaveDestination(c, path, 'compressed');
  if (dest == null || !c.mounted) return null;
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

Future<String?> watermarkPdfDialog(BuildContext c, String path) async {
  final tc = TextEditingController();
  var pos = 0; // 0 diagonal center, 1 header, 2 footer
  var opacity = 0.25;
  Color col = Colors.red;

  final ok = await showDialog<bool>(
    context: c,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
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
              ChoiceChip(
                label: Text(tr('مائل بالوسط', 'Diagonal')),
                selected: pos == 0,
                onSelected: (_) => set(() => pos = 0),
              ),
              ChoiceChip(
                label: Text(tr('أعلى', 'Header')),
                selected: pos == 1,
                onSelected: (_) => set(() => pos = 1),
              ),
              ChoiceChip(
                label: Text(tr('أسفل', 'Footer')),
                selected: pos == 2,
                onSelected: (_) => set(() => pos = 2),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Text(tr('الشفافية', 'Opacity')),
              Expanded(
                child: Slider(
                  min: 0.1,
                  max: 0.8,
                  value: opacity,
                  onChanged: (v) => set(() => opacity = v),
                ),
              ),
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

  final dest = await choosePdfSaveDestination(c, path, 'watermark');
  if (dest == null || !c.mounted) return null;

  final saved = await _applyOverlayPerPage(c, path, dest, (cv, s, _, _) {
    final isRtl = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
    final fs = pos == 0 ? s.width * 0.10 : s.width * 0.036;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: fs,
          fontWeight: FontWeight.w800,
          color: col.withValues(alpha: opacity),
        ),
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

Future<String?> pageNumbersDialog(BuildContext c, String path) async {
  var withTotal = true; // "1 / N" vs "1"
  var pos = 0; // 0 bottom center, 1 bottom right, 2 bottom left

  final ok = await showDialog<bool>(
    context: c,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(tr('ترقيم الصفحات', 'Add page numbers')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
            ChoiceChip(
              label: const Text('1 / N'),
              selected: withTotal,
              onSelected: (_) => set(() => withTotal = true),
            ),
            ChoiceChip(
              label: const Text('1, 2, 3'),
              selected: !withTotal,
              onSelected: (_) => set(() => withTotal = false),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
            ChoiceChip(
              label: Text(tr('وسط الأسفل', 'Center')),
              selected: pos == 0,
              onSelected: (_) => set(() => pos = 0),
            ),
            ChoiceChip(
              label: Text(tr('يمين الأسفل', 'Right')),
              selected: pos == 1,
              onSelected: (_) => set(() => pos = 1),
            ),
            ChoiceChip(
              label: Text(tr('يسار الأسفل', 'Left')),
              selected: pos == 2,
              onSelected: (_) => set(() => pos = 2),
            ),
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

  final dest = await choosePdfSaveDestination(c, path, 'numbered');
  if (dest == null || !c.mounted) return null;

  final saved = await _applyOverlayPerPage(c, path, dest, (cv, s, pn, total) {
    final label = withTotal ? '$pn / $total' : '$pn';
    final fs = s.width * 0.028;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: fs,
          fontWeight: FontWeight.w800,
          color: Colors.black87,
        ),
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
    cv.drawRRect(
      RRect.fromRectAndRadius(bg, const Radius.circular(6)),
      Paint()..color = Colors.white.withValues(alpha: 0.78),
    );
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
        title: Text(tr('استخراج النص', 'Extract text')),
        content: Text(tr(
          'اختر نطاق استخراج النص من ملف PDF:',
          'Choose which text to extract:',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, null), child: Text(t('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(dc, false),
            child: Text(tr('كل الصفحات', 'All pages')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dc, true),
            child: Text(tr('الصفحة $currentPage فقط', 'Page $currentPage only')),
          ),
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
              Expanded(
                child: Text(
                  tr('النص المستخرج', 'Extracted text'),
                  style: const TextStyle(fontSize: 17),
                ),
              ),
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
                    Uint8List.fromList(text.codeUnits.map((e) => e).toList().isEmpty ? [] : _utf8(text)),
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

Uint8List _utf8(String s) => Uint8List.fromList(Uri.encodeComponent(s).isEmpty ? [] : _toUtf8Bytes(s));
List<int> _toUtf8Bytes(String s) => s.runes.expand((r) {
      if (r <= 0x7F) return [r];
      if (r <= 0x7FF) return [0xC0 | (r >> 6), 0x80 | (r & 0x3F)];
      if (r <= 0xFFFF) return [0xE0 | (r >> 12), 0x80 | ((r >> 6) & 0x3F), 0x80 | (r & 0x3F)];
      return [0xF0 | (r >> 18), 0x80 | ((r >> 12) & 0x3F), 0x80 | ((r >> 6) & 0x3F), 0x80 | (r & 0x3F)];
    }).toList();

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
              final ok = await confirmCmd(
                c,
                title: tr('تأكيد التقسيم', 'Confirm split'),
                desc: tr('سيتم إنشاء ملفات PDF جديدة من الصفحات المحددة داخل مجلد View All.',
                    'New PDF files will be created inside View All folder.'),
                icon: Icons.call_split,
              );
              if (!ok || !c.mounted) return;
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

void compressDialog(BuildContext c, String path) {
  showDialog(
    context: c,
    builder: (dc) => SimpleDialog(
      title: Text(tr('ضغط حجم PDF', 'Compress PDF')),
      children: [
        for (final e in [
          (0, tr('ضغط عالي (أصغر حجم)', 'High compression (smallest)')),
          (1, tr('ضغط متوسط (متوازن)', 'Medium (balanced)')),
          (2, tr('ضغط منخفض (جودة عالية)', 'Low compression (high quality)')),
        ])
          SimpleDialogOption(
            onPressed: () async {
              Navigator.pop(dc);
              final ok = await confirmCmd(
                c,
                title: tr('تنبيه قبل الضغط', 'Compression notice'),
                desc: tr(
                  'سيتم تحويل صفحات PDF إلى صور مضغوطة لتقليل الحجم (يفقد النص القابل للنسخ). سيتم سؤالك عن الحفظ في نفس الملف أو ملف جديد.',
                  'Pages will be re-rendered as compressed images (text selection will be lost). You will choose same file or new copy.',
                ),
                icon: Icons.compress,
              );
              if (!ok || !c.mounted) return;
              final before = File(path).lengthSync();
              final r = await compressPdf(c, path, e.$1);
              if (r != null && c.mounted) {
                ScaffoldMessenger.of(c).showSnackBar(SnackBar(
                  behavior: SnackBarBehavior.floating,
                  content: Text('${fmtSize(before)} → ${fmtSize(File(r).lengthSync())}'),
                  action: SnackBarAction(
                    label: tr('فتح', 'Open'),
                    onPressed: () => openFile(c, infoOf(r)),
                  ),
                ));
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(e.$2),
            ),
          ),
      ],
    ),
  );
}

// ───────────────────────── PDF Tools Hub ─────────────────────────

class PdfToolsScreen extends StatelessWidget {
  const PdfToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tools = <(IconData, String, String, Future<void> Function(BuildContext))>[
      (
        Icons.edit_note,
        tr('كتابة وتعليق وتوقيع', 'Annotate & Write'),
        tr('إضافة نصوص عربية/إنجليزية، رسم، تظليل، تغطية، أشكال، توقيع وأختام مع تراجع/إعادة.',
            'Add text, draw, highlight, whiteout, shapes, signature & stamps with undo/redo.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) {
            Navigator.push(c, MaterialPageRoute(builder: (_) => AnnotateScreen(l.first)));
          }
        },
      ),
      (
        Icons.reorder,
        tr('ترتيب وتدوير وإضافة صفحات', 'Organize Pages'),
        tr('إعادة ترتيب بالسحب، تدوير، تكرار، حذف، إضافة صفحة بيضاء أو إدراج صور مع تراجع/إعادة.',
            'Reorder, rotate, duplicate, delete, insert blank A4 or images with undo/redo.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) {
            Navigator.push(c, MaterialPageRoute(builder: (_) => OrganizeScreen(l.first)));
          }
        },
      ),
      (
        Icons.merge_type,
        tr('دمج PDF', 'Merge PDFs'),
        tr('اختر ملفين أو أكثر لدمجهم بترتيب اختيارك في ملف واحد.',
            'Pick 2 or more PDFs to merge in selected order.'),
        (c) async {
          final l = await pick(c, FType.pdf, multi: true);
          if (l == null || l.length < 2 || !c.mounted) return;
          final r = await busy(c, (st) => mergePdfs(c, l, st));
          if (r != null && c.mounted) savedSnack(c, r);
        },
      ),
      (
        Icons.call_split,
        tr('تقسيم / استخراج', 'Split / Extract'),
        tr('استخراج صفحات محددة أو تقسيم كل صفحة لملف منفصل.',
            'Extract page ranges or split every page into its own PDF.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) splitDialog(c, l.first);
        },
      ),
      (
        Icons.compress,
        tr('ضغط PDF', 'Compress PDF'),
        tr('تقليل حجم ملف PDF مع اختيار درجة الضغط.',
            'Reduce PDF file size with selectable quality preset.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) compressDialog(c, l.first);
        },
      ),
      (
        Icons.image,
        tr('PDF ← صور', 'PDF → Images'),
        tr('عرض مصغّرات كل الصفحات واختيار الصفحات المطلوبة فقط مع المعاينة.',
            'Browse page thumbnails, preview, and convert only selected pages.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) {
            Navigator.push(c, MaterialPageRoute(builder: (_) => PdfToImagesScreen(l.first)));
          }
        },
      ),
      (
        Icons.picture_as_pdf,
        tr('صور ← PDF', 'Images → PDF'),
        tr('اختيار الصور من شبكة مصغّرات مع المعاينة والترتيب والتدوير والتراجع/الإعادة.',
            'Pick images visually with thumbnails, preview, reorder, rotate & undo/redo.'),
        (c) async {
          Navigator.push(c, MaterialPageRoute(builder: (_) => const ImagesToPdfScreen()));
        },
      ),
      (
        Icons.branding_watermark,
        tr('علامة مائية', 'Watermark'),
        tr('إضافة علامة مائية نصية مائلة أو أعلى/أسفل كل الصفحات.',
            'Stamp text watermark across all pages.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) await watermarkPdfDialog(c, l.first);
        },
      ),
      (
        Icons.format_list_numbered,
        tr('ترقيم الصفحات', 'Page Numbers'),
        tr('إضافة رقم الصفحة تلقائياً أسفل كل صفحة.',
            'Add automatic page numbers at the bottom of every page.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) await pageNumbersDialog(c, l.first);
        },
      ),
      (
        Icons.text_snippet,
        tr('استخراج ونسخ النص', 'Extract Text'),
        tr('قراءة واستخراج النص من PDF لنسخه أو حفظه كملف TXT.',
            'Extract selectable text to copy or save as a .txt file.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l != null && c.mounted) await extractTextDialog(c, l.first);
        },
      ),
      (
        Icons.lock_open,
        tr('فك الحماية', 'Unlock PDF'),
        tr('إزالة كلمة المرور بعد إدخالها وحفظ نسخة مفتوحة.',
            'Remove password protection after entering the password.'),
        (c) async {
          final l = await pick(c, FType.pdf);
          if (l == null || !c.mounted) return;
          final r = await unlockPdf(c, l.first);
          if (r != null && c.mounted) savedSnack(c, r);
        },
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(tr('أدوات PDF الشاملة', 'PDF Tools'))),
      body: GridView.count(
        crossAxisCount: 2,
        padding: const EdgeInsets.all(12),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.12,
        children: [
          for (final x in tools)
            Card(
              elevation: 2,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final ok = await confirmCmd(
                    context,
                    title: x.$2,
                    desc: x.$3,
                    icon: x.$1,
                    confirmLabel: tr('فتح الأداة', 'Open tool'),
                  );
                  if (ok && context.mounted) await x.$4(context);
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(x.$1, size: 38, color: Colors.red),
                    const SizedBox(height: 8),
                    Text(x.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
