import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'core.dart';
import 'main.dart' show index, loadIndex;
import 'viewers.dart';

// ───────────────────────── helpers ─────────────────────────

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
  await File(path).writeAsBytes(b);
  loadIndex();
  return path;
}

Future<String?> askText(BuildContext c, String title, {bool obscure = false, String? hint, String? initial}) {
  final tc = TextEditingController(text: initial);
  return showDialog<String>(
    context: c,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: TextField(controller: tc, obscureText: obscure, autofocus: true, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(t('cancel'))),
        TextButton(onPressed: () => Navigator.pop(c, tc.text), child: Text(t('ok'))),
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
    return askText(c, 'Password', obscure: true);
  };
}

Future<PdfDocument?> openDoc(BuildContext c, String path) async {
  try {
    return await PdfDocument.openFile(path, passwordProvider: pwProvider(c));
  } catch (e) {
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$e')));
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
          Expanded(child: ValueListenableBuilder(valueListenable: msg, builder: (_, v, __) => Text(v))),
        ]),
      ),
    ),
  );
  T? r;
  try {
    r = await job((s) => msg.value = s);
  } catch (e) {
    if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Error: $e')));
  }
  if (c.mounted) Navigator.of(c, rootNavigator: true).pop();
  return r;
}

void savedSnack(BuildContext c, String path) {
  if (!c.mounted) return;
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(
    content: Text('${p.basename(path)}  ✓'),
    action: typeOf(path) == FType.pdf
        ? SnackBarAction(label: 'Open', onPressed: () => openFile(c, infoOfPath(path)))
        : null,
  ));
}

FInfo infoOfPath(String path) {
  final s = File(path).statSync();
  return FInfo(path, s.size, s.modified);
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
      width: a[1] as int, height: a[2] as int, bytes: (a[0] as Uint8List).buffer, order: a[4] as img.ChannelOrder, numChannels: 4);
  return Uint8List.fromList(img.encodeJpg(im.convert(numChannels: 3), quality: a[3] as int));
}

Uint8List _encPng(List a) {
  final im = img.Image.fromBytes(
      width: a[1] as int, height: a[2] as int, bytes: (a[0] as Uint8List).buffer, order: img.ChannelOrder.bgra, numChannels: 4);
  return Uint8List.fromList(img.encodePng(im));
}

/// Decodes any supported image and returns (jpegBytes, width, height).
(Uint8List, int, int)? _imgToJpg(Uint8List bytes) {
  var im = img.decodeImage(bytes);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  return (Uint8List.fromList(img.encodeJpg(im.convert(numChannels: 3), quality: 85)), im.width, im.height);
}

Future<PdfImage?> renderPage(PdfPage page, double scale) {
  final w = (page.width * scale).round(), h = (page.height * scale).round();
  return page.render(width: w, height: h, fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xffffffff);
}

Future<PdfDocument> jpegPage(Uint8List jpg, double w, double h, String name) =>
    PdfDocument.createFromJpegData(jpg, width: w, height: h, sourceName: name);

// ───────────────────────── operations ─────────────────────────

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

Future<List<String>> splitPdf(BuildContext c, String path, String ranges, bool each, void Function(String) st) async {
  final d = await openDoc(c, path);
  if (d == null) throw 'cannot open';
  try {
    final base = p.basenameWithoutExtension(path);
    final nums = ranges.trim().isEmpty ? List.generate(d.pages.length, (i) => i + 1) : parseRanges(ranges, d.pages.length);
    if (nums.isEmpty) throw 'no valid pages';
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

Future<String> unlockPdf(BuildContext c, String path) async {
  final d = await openDoc(c, path);
  if (d == null) throw 'cannot open';
  try {
    final b = await d.encodePdf(removeSecurity: true);
    return await saveBytes(b, '${p.basenameWithoutExtension(path)}_unlocked.pdf');
  } finally {
    d.dispose();
  }
}

/// quality preset 0 low,1 medium,2 high
Future<String> compressPdf(BuildContext c, String path, int preset, void Function(String) st) async {
  final scale = [1.0, 1.5, 2.0][preset], q = [45, 65, 80][preset];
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
    return await saveBytes(b, '${p.basenameWithoutExtension(path)}_compressed.pdf');
  } finally {
    for (final x in parts) {
      x.dispose();
    }
    d.dispose();
  }
}

Future<String> pdfToImages(BuildContext c, String path, void Function(String) st) async {
  final d = await openDoc(c, path);
  if (d == null) throw 'cannot open';
  try {
    final dir = await uniquePath(await outDirPath(), '${p.basenameWithoutExtension(path)}_images');
    await Directory(dir).create(recursive: true);
    for (final pg in d.pages) {
      st('${pg.pageNumber}/${d.pages.length}');
      final im = await renderPage(pg, 2.0);
      if (im == null) continue;
      final png = await compute(_encPng, [im.pixels, im.width, im.height]);
      im.dispose();
      await File(p.join(dir, 'page_${pg.pageNumber.toString().padLeft(3, '0')}.png')).writeAsBytes(png);
    }
    loadIndex();
    return dir;
  } finally {
    d.dispose();
  }
}

Future<String> imagesToPdf(List<String> paths, void Function(String) st) async {
  final parts = <PdfDocument>[];
  try {
    for (var i = 0; i < paths.length; i++) {
      st('${i + 1}/${paths.length}');
      final r = await compute(_imgToJpg, await File(paths[i]).readAsBytes());
      if (r == null) continue;
      final k = 595.0 / r.$2;
      parts.add(await jpegPage(r.$1, 595.0, r.$3 * k, 'i${DateTime.now().microsecondsSinceEpoch}_$i'));
    }
    if (parts.isEmpty) throw 'no images';
    final out = await PdfDocument.createNew(sourceName: 'images_${DateTime.now().microsecondsSinceEpoch}.pdf');
    out.pages = [for (final x in parts) x.pages.first];
    final b = await out.encodePdf();
    out.dispose();
    return await saveBytes(b, 'images.pdf');
  } finally {
    for (final x in parts) {
      x.dispose();
    }
  }
}

// ───────────────────────── file picker (from index) ─────────────────────────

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
    final all = (index.value ?? []).where((f) => f.type == widget.type && f.name.toLowerCase().contains(q)).toList()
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
      body: ListView.builder(
        itemCount: all.length,
        itemBuilder: (_, i) {
          final f = all[i];
          final n = sel.indexOf(f.path);
          return ListTile(
            leading: Icon(iconOf(f.type), color: colorOf(f.type)),
            title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(fmtSize(f.size)),
            trailing: n >= 0 ? CircleAvatar(radius: 14, child: Text('${n + 1}')) : null,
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

// ───────────────────────── tools screen & dialogs ─────────────────────────

class PdfToolsScreen extends StatelessWidget {
  const PdfToolsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final tools = <(IconData, String, Future<void> Function(BuildContext))>[
      (Icons.merge_type, 'دمج PDF / Merge', (c) async {
        final l = await pick(c, FType.pdf, multi: true);
        if (l == null || l.length < 2 || !c.mounted) return;
        final r = await busy(c, (st) => mergePdfs(c, l, st));
        if (r != null) savedSnack(c, r);
      }),
      (Icons.call_split, 'تقسيم / استخراج / Split', (c) async {
        final l = await pick(c, FType.pdf);
        if (l != null && c.mounted) splitDialog(c, l.first);
      }),
      (Icons.reorder, 'ترتيب وتدوير وحذف الصفحات / Organize', (c) async {
        final l = await pick(c, FType.pdf);
        if (l != null && c.mounted) Navigator.push(c, MaterialPageRoute(builder: (_) => OrganizeScreen(l.first)));
      }),
      (Icons.draw, 'تعليق وتوقيع / Annotate', (c) async {
        final l = await pick(c, FType.pdf);
        if (l != null && c.mounted) Navigator.push(c, MaterialPageRoute(builder: (_) => AnnotateScreen(l.first)));
      }),
      (Icons.compress, 'ضغط / Compress', (c) async {
        final l = await pick(c, FType.pdf);
        if (l != null && c.mounted) compressDialog(c, l.first);
      }),
      (Icons.image, 'PDF ← صور / PDF to images', (c) async {
        final l = await pick(c, FType.pdf);
        if (l == null || !c.mounted) return;
        final r = await busy(c, (st) => pdfToImages(c, l.first, st));
        if (r != null && c.mounted) {
          ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(r)));
        }
      }),
      (Icons.picture_as_pdf, 'صور ← PDF / Images to PDF', (c) async {
        final l = await pick(c, FType.image, multi: true);
        if (l == null || !c.mounted) return;
        final r = await busy(c, (st) => imagesToPdf(l, st));
        if (r != null) savedSnack(c, r);
      }),
      (Icons.lock_open, 'فك الحماية / Unlock', (c) async {
        final l = await pick(c, FType.pdf);
        if (l == null || !c.mounted) return;
        final r = await busy(c, (st) => unlockPdf(c, l.first));
        if (r != null) savedSnack(c, r);
      }),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('PDF Tools')),
      body: GridView.count(
        crossAxisCount: 2,
        padding: const EdgeInsets.all(12),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          for (final x in tools)
            Card(
              child: InkWell(
                onTap: () => x.$3(context),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(x.$1, size: 40, color: Colors.red),
                    const SizedBox(height: 8),
                    Text(x.$2, textAlign: TextAlign.center),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

void splitDialog(BuildContext c, String path) {
  final tc = TextEditingController();
  var each = false;
  showDialog(
    context: c,
    builder: (dc) => StatefulBuilder(
      builder: (_, set) => AlertDialog(
        title: Text(t('type') == 'Type' ? 'Split / Extract' : 'تقسيم / استخراج'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: tc, decoration: const InputDecoration(hintText: '1-3, 5, 8-   (empty = all)')),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t('type') == 'Type' ? 'One file per page' : 'ملف لكل صفحة'),
            value: each,
            onChanged: (v) => set(() => each = v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          TextButton(
            onPressed: () async {
              Navigator.pop(dc);
              final r = await busy(c, (st) => splitPdf(c, path, tc.text, each, st));
              if (r != null && r.isNotEmpty) savedSnack(c, r.last);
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
      title: const Text('Compress'),
      children: [
        for (final e in [(0, 'High compression / ضغط عالي'), (1, 'Medium / متوسط'), (2, 'Low / جودة عالية')])
          SimpleDialogOption(
            onPressed: () async {
              Navigator.pop(dc);
              final before = File(path).lengthSync();
              final r = await busy(c, (st) => compressPdf(c, path, e.$1, st));
              if (r != null && c.mounted) {
                ScaffoldMessenger.of(c).showSnackBar(SnackBar(
                  content: Text('${fmtSize(before)} → ${fmtSize(File(r).lengthSync())}  (pages become images)'),
                  action: SnackBarAction(label: 'Open', onPressed: () => openFile(c, infoOfPath(r))),
                ));
              }
            },
            child: Text(e.$2),
          ),
      ],
    ),
  );
}

// ───────────────────────── organize pages ─────────────────────────

class _PageItem {
  final int orig; // 0-based
  int rot = 0; // quarter turns clockwise
  _PageItem(this.orig);
}

class OrganizeScreen extends StatefulWidget {
  final String path;
  const OrganizeScreen(this.path, {super.key});
  @override
  State<OrganizeScreen> createState() => _OrganizeScreenState();
}

class _OrganizeScreenState extends State<OrganizeScreen> {
  PdfDocument? doc;
  List<_PageItem> items = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final d = await openDoc(context, widget.path);
      if (d == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      setState(() {
        doc = d;
        items = [for (var i = 0; i < d.pages.length; i++) _PageItem(i)];
      });
    });
  }

  @override
  void dispose() {
    doc?.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final d = doc!;
    final r = await busy(context, (st) async {
      final out = await PdfDocument.createNew(sourceName: 'org_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [
        for (final it in items)
          () {
            var pg = d.pages[it.orig];
            for (var k = 0; k < it.rot; k++) {
              pg = pg.rotatedCW90();
            }
            return pg;
          }()
      ];
      final b = await out.encodePdf();
      out.dispose();
      return await saveBytes(b, '${p.basenameWithoutExtension(widget.path)}_edited.pdf');
    });
    if (r != null && mounted) {
      savedSnack(context, r);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = doc;
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.path), overflow: TextOverflow.ellipsis),
        actions: [IconButton(icon: const Icon(Icons.save), onPressed: d == null || items.isEmpty ? null : _save)],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : ReorderableListView.builder(
              itemCount: items.length,
              onReorder: (a, b) => setState(() {
                if (b > a) b--;
                items.insert(b, items.removeAt(a));
              }),
              itemBuilder: (_, i) {
                final it = items[i];
                return ListTile(
                  key: ValueKey(it),
                  leading: SizedBox(
                    width: 70,
                    height: 90,
                    child: RotatedBox(
                      quarterTurns: it.rot,
                      child: PdfPageView(document: d, pageNumber: it.orig + 1, maximumDpi: 80),
                    ),
                  ),
                  title: Text('${t('page')} ${it.orig + 1}'),
                  subtitle: Text('#${i + 1}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(icon: const Icon(Icons.rotate_right), onPressed: () => setState(() => it.rot = (it.rot + 1) % 4)),
                    IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => setState(() => items.remove(it))),
                    const SizedBox(width: 24),
                  ]),
                );
              },
            ),
    );
  }
}

// ───────────────────────── annotate (draw / highlight / sign) ─────────────────────────

enum _Tool { pen, highlight, sign }

class _Item {
  final List<Offset> pts; // normalized 0..1 (page space)
  final Color color;
  final double w; // fraction of page width
  List<List<Offset>>? sig; // signature strokes in 0..1 box
  Offset center = Offset.zero;
  _Item(this.pts, this.color, this.w);
}

List<List<Offset>>? _lastSig;

void _paintItems(Canvas cv, Size s, List<_Item> items) {
  for (final it in items) {
    final paint = Paint()
      ..color = it.color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = it.w * s.width;
    if (it.sig != null) {
      final bw = 0.3 * s.width, bh = bw / 2;
      final o = Offset(it.center.dx * s.width - bw / 2, it.center.dy * s.height - bh / 2);
      paint.strokeWidth = bw * 0.012 + 1;
      for (final st in it.sig!) {
        final path = Path()..moveTo(o.dx + st.first.dx * bw, o.dy + st.first.dy * bh);
        for (final q in st.skip(1)) {
          path.lineTo(o.dx + q.dx * bw, o.dy + q.dy * bh);
        }
        if (st.length == 1) cv.drawCircle(o + Offset(st.first.dx * bw, st.first.dy * bh), 1, paint);
        cv.drawPath(path, paint);
      }
      continue;
    }
    if (it.pts.isEmpty) continue;
    final path = Path()..moveTo(it.pts.first.dx * s.width, it.pts.first.dy * s.height);
    for (final q in it.pts.skip(1)) {
      path.lineTo(q.dx * s.width, q.dy * s.height);
    }
    if (it.pts.length == 1) cv.drawCircle(Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height), paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
    cv.drawPath(path, paint);
  }
}

class _PagePainter extends CustomPainter {
  final ui.Image? image;
  final List<_Item> items;
  _PagePainter(this.image, this.items);
  @override
  void paint(Canvas canvas, Size size) {
    if (image != null) {
      canvas.drawImageRect(image!, Rect.fromLTWH(0, 0, image!.width.toDouble(), image!.height.toDouble()), Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    }
    _paintItems(canvas, size, items);
  }

  @override
  bool shouldRepaint(covariant _PagePainter o) => true;
}

class AnnotateScreen extends StatefulWidget {
  final String path;
  const AnnotateScreen(this.path, {super.key});
  @override
  State<AnnotateScreen> createState() => _AnnotateScreenState();
}

class _AnnotateScreenState extends State<AnnotateScreen> {
  PdfDocument? doc;
  final images = <int, ui.Image>{};
  final items = <int, List<_Item>>{};
  int cur = 0;
  _Tool tool = _Tool.pen;
  Color color = Colors.red;
  _Item? active;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final d = await openDoc(context, widget.path);
      if (d == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      setState(() => doc = d);
      _load(0);
    });
  }

  @override
  void dispose() {
    doc?.dispose();
    for (final i in images.values) {
      i.dispose();
    }
    super.dispose();
  }

  Future<void> _load(int i) async {
    if (images.containsKey(i) || doc == null) return;
    final pg = doc!.pages[i];
    final im = await renderPage(pg, math.min(2.0, 1600 / pg.width));
    if (im == null) return;
    final ui_ = await im.createImage();
    im.dispose();
    if (mounted) setState(() => images[i] = ui_);
  }

  List<_Item> get list => items.putIfAbsent(cur, () => []);

  Offset _norm(Offset o, Size s) => Offset((o.dx / s.width).clamp(0, 1), (o.dy / s.height).clamp(0, 1));

  Future<void> _drawSignature() async {
    final strokes = <List<Offset>>[];
    final r = await showDialog<List<List<Offset>>>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (_, set) => AlertDialog(
          title: const Text('Signature'),
          content: Container(
            width: 300,
            height: 150,
            decoration: BoxDecoration(color: Colors.white, border: Border.all()),
            child: LayoutBuilder(
              builder: (_, cs) => GestureDetector(
                onPanStart: (d) => set(() => strokes.add([Offset(d.localPosition.dx / cs.maxWidth, d.localPosition.dy / cs.maxHeight)])),
                onPanUpdate: (d) => set(() => strokes.last.add(Offset(d.localPosition.dx / cs.maxWidth, d.localPosition.dy / cs.maxHeight))),
                child: CustomPaint(painter: _SigPainter(strokes), size: Size.infinite),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => set(strokes.clear), child: const Text('Clear')),
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
            TextButton(onPressed: () => Navigator.pop(dc, strokes), child: Text(t('ok'))),
          ],
        ),
      ),
    );
    if (r != null && r.isNotEmpty) {
      _lastSig = r;
      setState(() => tool = _Tool.sign);
    } else if (_lastSig == null) {
      setState(() => tool = _Tool.pen);
    }
  }

  Future<void> _save() async {
    final d = doc!;
    final edited = items.entries.where((e) => e.value.isNotEmpty).map((e) => e.key).toList()..sort();
    if (edited.isEmpty) return;
    final r = await busy(context, (st) async {
      final extras = <int, PdfDocument>{};
      try {
        for (final i in edited) {
          st('${i + 1}');
          final pg = d.pages[i];
          final sc = math.min(2.5, 2000 / pg.width);
          final im = (await renderPage(pg, sc))!;
          final base = await im.createImage();
          final w = im.width, h = im.height;
          im.dispose();
          final rec = ui.PictureRecorder();
          final cv = Canvas(rec);
          cv.drawImage(base, Offset.zero, Paint());
          _paintItems(cv, Size(w.toDouble(), h.toDouble()), items[i]!);
          final merged = await rec.endRecording().toImage(w, h);
          final bd = (await merged.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final jpg = await compute(_encJpg, [bd.buffer.asUint8List(), w, h, 85, img.ChannelOrder.rgba]);
          base.dispose();
          merged.dispose();
          extras[i] = await jpegPage(jpg, pg.width, pg.height, 'a${DateTime.now().microsecondsSinceEpoch}_$i');
        }
        final out = await PdfDocument.createNew(sourceName: 'ann_${DateTime.now().microsecondsSinceEpoch}.pdf');
        out.pages = [for (var i = 0; i < d.pages.length; i++) extras[i]?.pages.first ?? d.pages[i]];
        final b = await out.encodePdf();
        out.dispose();
        return await saveBytes(b, '${p.basenameWithoutExtension(widget.path)}_annotated.pdf');
      } finally {
        for (final x in extras.values) {
          x.dispose();
        }
      }
    });
    if (r != null && mounted) {
      savedSnack(context, r);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = doc;
    return Scaffold(
      appBar: AppBar(
        title: Text(d == null ? '' : '${t('page')} ${cur + 1} / ${d.pages.length}'),
        actions: [
          IconButton(icon: const Icon(Icons.undo), onPressed: list.isEmpty ? null : () => setState(list.removeLast)),
          IconButton(icon: const Icon(Icons.save), onPressed: d == null ? null : _save),
        ],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: d.pages[cur].width / d.pages[cur].height,
                    child: LayoutBuilder(
                      builder: (_, cs) {
                        final size = Size(cs.maxWidth, cs.maxHeight);
                        return GestureDetector(
                          onPanStart: (g) {
                            final n = _norm(g.localPosition, size);
                            if (tool == _Tool.sign) {
                              if (_lastSig == null) return;
                              active = _Item([], Colors.black, 0)
                                ..sig = _lastSig
                                ..center = n;
                            } else {
                              active = _Item([n], tool == _Tool.highlight ? Colors.yellow.withValues(alpha: .4) : color,
                                  tool == _Tool.highlight ? 0.03 : 0.004);
                            }
                            setState(() => list.add(active!));
                          },
                          onPanUpdate: (g) {
                            if (active == null) return;
                            final n = _norm(g.localPosition, size);
                            setState(() => tool == _Tool.sign ? active!.center = n : active!.pts.add(n));
                          },
                          onPanEnd: (_) => active = null,
                          child: Container(
                            color: Colors.white,
                            child: CustomPaint(painter: _PagePainter(images[cur], list), size: Size.infinite),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  IconButton(icon: const Icon(Icons.chevron_left), onPressed: cur > 0 ? () => setState(() { cur--; _load(cur); }) : null),
                  IconButton(icon: Icon(Icons.edit, color: tool == _Tool.pen ? Colors.blue : null), onPressed: () => setState(() => tool = _Tool.pen)),
                  IconButton(icon: Icon(Icons.highlight, color: tool == _Tool.highlight ? Colors.blue : null), onPressed: () => setState(() => tool = _Tool.highlight)),
                  IconButton(
                    icon: Icon(Icons.gesture, color: tool == _Tool.sign ? Colors.blue : null),
                    onPressed: () => _lastSig == null ? _drawSignature() : showModalBottomSheet(
                      context: context,
                      builder: (b) => Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(title: const Text('Use saved signature'), onTap: () { Navigator.pop(b); setState(() => tool = _Tool.sign); }),
                        ListTile(title: const Text('New signature'), onTap: () { Navigator.pop(b); _drawSignature(); }),
                      ]),
                    ),
                  ),
                  for (final c in [Colors.red, Colors.blue, Colors.black])
                    GestureDetector(
                      onTap: () => setState(() { color = c; tool = _Tool.pen; }),
                      child: CircleAvatar(radius: 11, backgroundColor: c, child: color == c && tool == _Tool.pen ? const Icon(Icons.check, size: 14, color: Colors.white) : null),
                    ),
                  IconButton(icon: const Icon(Icons.chevron_right), onPressed: cur < d.pages.length - 1 ? () => setState(() { cur++; _load(cur); }) : null),
                ]),
              ),
            ]),
    );
  }
}

class _SigPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  _SigPainter(this.strokes);
  @override
  void paint(Canvas c, Size s) {
    final paint = Paint()..color = Colors.black..style = PaintingStyle.stroke..strokeWidth = 2.5..strokeCap = StrokeCap.round;
    for (final st in strokes) {
      final path = Path()..moveTo(st.first.dx * s.width, st.first.dy * s.height);
      for (final q in st.skip(1)) {
        path.lineTo(q.dx * s.width, q.dy * s.height);
      }
      c.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SigPainter o) => true;
}
