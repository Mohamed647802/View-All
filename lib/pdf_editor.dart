import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'core.dart';
import 'pdf_convert.dart';
import 'pdf_tools.dart';

// ───────────────────────── Annotation Model & Painting ─────────────────────────

enum AnnType { pen, highlight, whiteout, text, rect, oval, line, arrow, sign, stamp }

enum _Tool { select, text, pen, highlight, whiteout, eraser, shape, sign, stamp, pan }

enum _ShapeKind { rect, oval, line, arrow }

const _palette = <Color>[
  Color(0xFF000000),
  Color(0xFFE53935),
  Color(0xFF1E88E5),
  Color(0xFF43A047),
  Color(0xFFFB8C00),
  Color(0xFF8E24AA),
  Color(0xFF00897B),
  Color(0xFFD81B60),
  Color(0xFFFDD835),
  Color(0xFF6D4C41),
  Color(0xFFFFFFFF),
];

const _bgPalette = <Color?>[
  null,
  Color(0xFFFFFFFF),
  Color(0xFFFFF59D),
  Color(0xFFBBDEFB),
  Color(0xFFC8E6C9),
  Color(0xFFF8BBD0),
];

class AnnItem {
  final int id;
  final AnnType type;
  final List<Offset> pts; // normalized 0..1
  Color color;
  Color? bgColor;
  double strokeW; // fraction of page width
  double opacity;
  String? text;
  double fontSize; // fraction of page width
  bool bold;
  bool italic;
  bool underline;
  bool filled;
  TextAlign align;
  Offset pos; // normalized 0..1 (center for sign/stamp, top-left or center for text)
  double scale;
  List<List<Offset>>? sig;

  AnnItem({
    required this.id,
    required this.type,
    List<Offset>? pts,
    required this.color,
    this.bgColor,
    this.strokeW = 0.004,
    this.opacity = 1.0,
    this.text,
    this.fontSize = 0.032,
    this.bold = true,
    this.italic = false,
    this.underline = false,
    this.filled = false,
    this.align = TextAlign.right,
    this.pos = const Offset(0.5, 0.5),
    this.scale = 1.0,
    this.sig,
  }) : pts = pts ?? [];

  AnnItem clone() => AnnItem(
        id: id,
        type: type,
        pts: List<Offset>.from(pts),
        color: color,
        bgColor: bgColor,
        strokeW: strokeW,
        opacity: opacity,
        text: text,
        fontSize: fontSize,
        bold: bold,
        italic: italic,
        underline: underline,
        filled: filled,
        align: align,
        pos: pos,
        scale: scale,
        sig: sig?.map((st) => List<Offset>.from(st)).toList(),
      );
}

int _nextAnnId = 1;
List<List<Offset>>? _lastSig;
Color _lastSigColor = Colors.black;

bool _isRtlText(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

Rect _computeTextRect(AnnItem it, Size s) {
  final txt = it.text ?? '';
  final fs = (it.fontSize * it.scale * s.width).clamp(6.0, s.width * 0.4);
  final tp = TextPainter(
    text: TextSpan(
      text: txt.isEmpty ? ' ' : txt,
      style: TextStyle(
        fontFamily: 'Tajawal',
        fontSize: fs,
        fontWeight: it.bold ? FontWeight.w800 : FontWeight.w500,
        fontStyle: it.italic ? FontStyle.italic : FontStyle.normal,
        decoration: it.underline ? TextDecoration.underline : TextDecoration.none,
        color: it.color,
        height: 1.25,
      ),
    ),
    textAlign: it.align,
    textDirection: _isRtlText(txt) ? TextDirection.rtl : TextDirection.ltr,
  )..layout(maxWidth: s.width * 0.86);
  final pad = it.type == AnnType.stamp ? fs * 0.35 : (it.bgColor != null ? fs * 0.25 : 2.0);
  final w = tp.width + pad * 2;
  final h = tp.height + pad * 2;
  final cx = it.pos.dx * s.width;
  final cy = it.pos.dy * s.height;
  return Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
}

Rect _computeItemBounds(AnnItem it, Size s) {
  switch (it.type) {
    case AnnType.text:
    case AnnType.stamp:
      return _computeTextRect(it, s);
    case AnnType.sign:
      final bw = 0.28 * it.scale * s.width;
      final bh = bw / 2;
      return Rect.fromCenter(
        center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
        width: bw,
        height: bh,
      );
    case AnnType.whiteout:
    case AnnType.rect:
    case AnnType.oval:
    case AnnType.line:
    case AnnType.arrow:
    case AnnType.pen:
    case AnnType.highlight:
      if (it.pts.isEmpty) return Rect.zero;
      var minX = it.pts.first.dx, maxX = minX, minY = it.pts.first.dy, maxY = minY;
      for (final q in it.pts) {
        if (q.dx < minX) minX = q.dx;
        if (q.dx > maxX) maxX = q.dx;
        if (q.dy < minY) minY = q.dy;
        if (q.dy > maxY) maxY = q.dy;
      }
      return Rect.fromLTRB(minX * s.width, minY * s.height, maxX * s.width, maxY * s.height);
  }
}

void _drawArrowHead(Canvas cv, Offset a, Offset b, double strokeW, Paint p) {
  final dir = b - a;
  if (dir.distance < 1) return;
  final angle = math.atan2(dir.dy, dir.dx);
  final len = math.max(strokeW * 4.5, 10.0);
  const spread = 0.52;
  final p1 = Offset(b.dx - len * math.cos(angle - spread), b.dy - len * math.sin(angle - spread));
  final p2 = Offset(b.dx - len * math.cos(angle + spread), b.dy - len * math.sin(angle + spread));
  final path = Path()
    ..moveTo(p1.dx, p1.dy)
    ..lineTo(b.dx, b.dy)
    ..lineTo(p2.dx, p2.dy);
  cv.drawPath(path, p);
}

void _paintAnnotations(Canvas cv, Size s, List<AnnItem> items, {int? selectedId}) {
  for (final it in items) {
    final c = it.color.withValues(alpha: (it.color.a * it.opacity).clamp(0.0, 1.0));
    final sw = math.max(1.0, it.strokeW * s.width);
    switch (it.type) {
      case AnnType.pen:
      case AnnType.highlight:
        if (it.pts.isEmpty) break;
        final paint = Paint()
          ..color = it.type == AnnType.highlight
              ? it.color.withValues(alpha: (0.38 * it.opacity).clamp(0.05, 0.9))
              : c
          ..style = PaintingStyle.stroke
          ..strokeCap = it.type == AnnType.highlight ? StrokeCap.square : StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = sw;
        if (it.pts.length == 1) {
          cv.drawCircle(
            Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
            sw / 2,
            paint..style = PaintingStyle.fill,
          );
        } else {
          final path = Path()..moveTo(it.pts.first.dx * s.width, it.pts.first.dy * s.height);
          for (final q in it.pts.skip(1)) {
            path.lineTo(q.dx * s.width, q.dy * s.height);
          }
          cv.drawPath(path, paint);
        }
      case AnnType.whiteout:
        if (it.pts.length < 2) break;
        final r = Rect.fromPoints(
          Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
          Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height),
        );
        cv.drawRect(r, Paint()..color = it.bgColor ?? Colors.white);
      case AnnType.rect:
        if (it.pts.length < 2) break;
        final r = Rect.fromPoints(
          Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
          Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height),
        );
        if (it.filled) {
          cv.drawRect(r, Paint()..color = c.withValues(alpha: (0.3 * it.opacity).clamp(0.05, 1.0)));
        }
        cv.drawRect(
          r,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw,
        );
      case AnnType.oval:
        if (it.pts.length < 2) break;
        final r = Rect.fromPoints(
          Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
          Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height),
        );
        if (it.filled) {
          cv.drawOval(r, Paint()..color = c.withValues(alpha: (0.3 * it.opacity).clamp(0.05, 1.0)));
        }
        cv.drawOval(
          r,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw,
        );
      case AnnType.line:
      case AnnType.arrow:
        if (it.pts.length < 2) break;
        final a = Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height);
        final b = Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height);
        final paint = Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = sw;
        cv.drawLine(a, b, paint);
        if (it.type == AnnType.arrow) _drawArrowHead(cv, a, b, sw, paint);
      case AnnType.sign:
        final sig = it.sig;
        if (sig == null || sig.isEmpty) break;
        final bw = 0.28 * it.scale * s.width;
        final bh = bw / 2;
        final o = Offset(it.pos.dx * s.width - bw / 2, it.pos.dy * s.height - bh / 2);
        final paint = Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = math.max(1.2, bw * 0.016);
        for (final st in sig) {
          if (st.isEmpty) continue;
          if (st.length == 1) {
            cv.drawCircle(o + Offset(st.first.dx * bw, st.first.dy * bh), paint.strokeWidth / 2, paint);
          } else {
            final path = Path()..moveTo(o.dx + st.first.dx * bw, o.dy + st.first.dy * bh);
            for (final q in st.skip(1)) {
              path.lineTo(o.dx + q.dx * bw, o.dy + q.dy * bh);
            }
            cv.drawPath(path, paint);
          }
        }
      case AnnType.text:
      case AnnType.stamp:
        final txt = it.text ?? '';
        final fs = (it.fontSize * it.scale * s.width).clamp(6.0, s.width * 0.4);
        final tp = TextPainter(
          text: TextSpan(
            text: txt.isEmpty ? ' ' : txt,
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: fs,
              fontWeight: it.bold ? FontWeight.w800 : FontWeight.w500,
              fontStyle: it.italic ? FontStyle.italic : FontStyle.normal,
              decoration: it.underline ? TextDecoration.underline : TextDecoration.none,
              color: c,
              height: 1.25,
            ),
          ),
          textAlign: it.align,
          textDirection: _isRtlText(txt) ? TextDirection.rtl : TextDirection.ltr,
        )..layout(maxWidth: s.width * 0.86);
        final pad = it.type == AnnType.stamp ? fs * 0.35 : (it.bgColor != null ? fs * 0.25 : 2.0);
        final w = tp.width + pad * 2;
        final h = tp.height + pad * 2;
        final rect = Rect.fromCenter(
          center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
          width: w,
          height: h,
        );
        if (it.type == AnnType.stamp) {
          final rr = RRect.fromRectAndRadius(rect, Radius.circular(fs * 0.28));
          cv.drawRRect(rr, Paint()..color = (it.bgColor ?? c).withValues(alpha: 0.14));
          cv.drawRRect(
            rr,
            Paint()
              ..color = c
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.8, fs * 0.1),
          );
        } else if (it.bgColor != null) {
          cv.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(3)),
            Paint()..color = it.bgColor!.withValues(alpha: it.opacity.clamp(0.1, 1.0)),
          );
        }
        tp.paint(cv, Offset(rect.left + pad, rect.top + pad));
    }

    if (selectedId != null && it.id == selectedId) {
      final b = _computeItemBounds(it, s).inflate(6);
      final dash = Paint()
        ..color = Colors.blue
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      cv.drawRect(b, dash);
      for (final corner in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]) {
        cv.drawCircle(corner, 4.5, Paint()..color = Colors.blue);
        cv.drawCircle(corner, 2.2, Paint()..color = Colors.white);
      }
    }
  }
}

double _distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
  if (lenSq == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq).clamp(0.0, 1.0);
  final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
  return (p - proj).distance;
}

AnnItem? _hitTest(List<AnnItem> items, Offset normPos, Size s) {
  final px = Offset(normPos.dx * s.width, normPos.dy * s.height);
  for (final it in items.reversed) {
    switch (it.type) {
      case AnnType.text:
      case AnnType.stamp:
      case AnnType.sign:
      case AnnType.whiteout:
      case AnnType.rect:
      case AnnType.oval:
        if (_computeItemBounds(it, s).inflate(12).contains(px)) return it;
      case AnnType.line:
      case AnnType.arrow:
        if (it.pts.length >= 2) {
          final a = Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height);
          final b = Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height);
          if (_distToSegment(px, a, b) <= math.max(14.0, it.strokeW * s.width)) return it;
        }
      case AnnType.pen:
      case AnnType.highlight:
        final tol = math.max(14.0, it.strokeW * s.width * 0.8);
        if (it.pts.length == 1) {
          final a = Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height);
          if ((px - a).distance <= tol) return it;
        } else {
          for (var i = 0; i < it.pts.length - 1; i++) {
            final a = Offset(it.pts[i].dx * s.width, it.pts[i].dy * s.height);
            final b = Offset(it.pts[i + 1].dx * s.width, it.pts[i + 1].dy * s.height);
            if (_distToSegment(px, a, b) <= tol) return it;
          }
        }
    }
  }
  return null;
}

class _AnnPainter extends CustomPainter {
  final ui.Image? image;
  final List<AnnItem> items;
  final int? selectedId;
  _AnnPainter(this.image, this.items, this.selectedId);

  @override
  void paint(Canvas canvas, Size size) {
    if (image != null) {
      canvas.drawImageRect(
        image!,
        Rect.fromLTWH(0, 0, image!.width.toDouble(), image!.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    _paintAnnotations(canvas, size, items, selectedId: selectedId);
  }

  @override
  bool shouldRepaint(covariant _AnnPainter o) => true;
}

class _SigPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color color;
  _SigPainter(this.strokes, this.color);
  @override
  void paint(Canvas c, Size s) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final st in strokes) {
      if (st.isEmpty) continue;
      if (st.length == 1) {
        c.drawCircle(Offset(st.first.dx * s.width, st.first.dy * s.height), 1.4, paint);
      } else {
        final path = Path()..moveTo(st.first.dx * s.width, st.first.dy * s.height);
        for (final q in st.skip(1)) {
          path.lineTo(q.dx * s.width, q.dy * s.height);
        }
        c.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SigPainter o) => true;
}

Uint8List _encRgbaJpg(List a) {
  final im = img.Image.fromBytes(
    width: a[1] as int,
    height: a[2] as int,
    bytes: (a[0] as Uint8List).buffer,
    order: img.ChannelOrder.rgba,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(im.convert(numChannels: 3), quality: a[3] as int));
}

// ───────────────────────── AnnotateScreen (Rich PDF Editor) ─────────────────────────

class AnnotateScreen extends StatefulWidget {
  final String path;
  final int initialPage; // 0-based
  const AnnotateScreen(this.path, {this.initialPage = 0, super.key});

  @override
  State<AnnotateScreen> createState() => _AnnotateScreenState();
}

class _AnnotateScreenState extends State<AnnotateScreen> {
  PdfDocument? doc;
  final images = <int, ui.Image>{};
  Map<int, List<AnnItem>> pagesItems = {};
  final _undoStack = <Map<int, List<AnnItem>>>[];
  final _redoStack = <Map<int, List<AnnItem>>>[];
  final _xform = TransformationController();

  int cur = 0;
  _Tool tool = _Tool.pen;
  _ShapeKind shapeKind = _ShapeKind.rect;
  bool shapeFilled = false;
  bool highlightStraight = false;
  Color color = const Color(0xFFE53935);
  Color highlightColor = const Color(0xFFFDD835);
  Color whiteoutColor = Colors.white;
  double strokeW = 0.004;
  double highlightW = 0.028;
  double opacity = 1.0;

  int? selectedId;
  AnnItem? active;
  Offset? dragOffset;
  int _pointers = 0;
  bool _pendingUndoPushed = false;
  bool _dirty = false;
  Size _canvasSize = const Size(400, 560);

  @override
  void initState() {
    super.initState();
    cur = widget.initialPage;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final d = await openDoc(context, widget.path);
      if (d == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      cur = widget.initialPage.clamp(0, math.max(0, d.pages.length - 1));
      setState(() => doc = d);
      _load(cur);
    });
  }

  @override
  void dispose() {
    doc?.dispose();
    _xform.dispose();
    for (final im in images.values) {
      im.dispose();
    }
    super.dispose();
  }

  Future<void> _load(int i) async {
    if (images.containsKey(i) || doc == null) return;
    final pg = doc!.pages[i];
    final sc = math.min(2.0, 1600 / pg.width);
    final im = await renderPage(pg, sc);
    if (im == null) return;
    final uiImg = await im.createImage();
    im.dispose();
    if (mounted) setState(() => images[i] = uiImg);
  }

  Map<int, List<AnnItem>> _snapshot() => {
        for (final e in pagesItems.entries) e.key: e.value.map((x) => x.clone()).toList(),
      };

  void _pushUndo() {
    _undoStack.add(_snapshot());
    if (_undoStack.length > 60) _undoStack.removeAt(0);
    _redoStack.clear();
    _dirty = true;
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_snapshot());
    setState(() {
      pagesItems = _undoStack.removeLast();
      _ensureSelectedValid();
      _dirty = _undoStack.isNotEmpty;
    });
    notifyCmd(context, tr('تم التراجع خطوة', 'Undone 1 step'), icon: Icons.undo);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_snapshot());
    setState(() {
      pagesItems = _redoStack.removeLast();
      _ensureSelectedValid();
      _dirty = true;
    });
    notifyCmd(context, tr('تمت الإعادة خطوة', 'Redone 1 step'), icon: Icons.redo);
  }

  void _ensureSelectedValid() {
    if (selectedId == null) return;
    if (!curList.any((x) => x.id == selectedId)) selectedId = null;
  }

  List<AnnItem> get curList => pagesItems.putIfAbsent(cur, () => []);
  AnnItem? get selectedItem {
    if (selectedId == null) return null;
    for (final x in curList) {
      if (x.id == selectedId) return x;
    }
    return null;
  }

  Offset _norm(Offset o, Size s) =>
      Offset((o.dx / s.width).clamp(0.0, 1.0), (o.dy / s.height).clamp(0.0, 1.0));

  void _selectTool(_Tool tl, String msg, IconData ic) {
    setState(() {
      tool = tl;
      if (tl != _Tool.select) selectedId = null;
    });
    notifyCmd(context, msg, icon: ic);
  }

  Future<AnnItem?> _showTextEditorDialog({AnnItem? existing}) async {
    final tc = TextEditingController(text: existing?.text ?? '');
    var fs = existing?.fontSize ?? 0.036;
    var bold = existing?.bold ?? true;
    var italic = existing?.italic ?? false;
    var underline = existing?.underline ?? false;
    var align = existing?.align ?? (isAr ? TextAlign.right : TextAlign.left);
    var txtColor = existing?.color ?? color;
    Color? bg = existing?.bgColor;

    final r = await showDialog<AnnItem>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(existing == null ? tr('إضافة نص', 'Add text') : tr('تعديل النص', 'Edit text')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: tc,
                autofocus: true,
                maxLines: 4,
                minLines: 2,
                textAlign: align,
                style: TextStyle(
                  fontFamily: 'Tajawal',
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                  decoration: underline ? TextDecoration.underline : TextDecoration.none,
                  color: txtColor == Colors.white && bg == null ? Colors.black : txtColor,
                  backgroundColor: bg,
                ),
                decoration: InputDecoration(
                  hintText: tr('اكتب النص هنا...', 'Type text here...'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Text(tr('الحجم', 'Size')),
                Expanded(
                  child: Slider(
                    min: 0.018,
                    max: 0.09,
                    value: fs.clamp(0.018, 0.09),
                    onChanged: (v) => set(() => fs = v),
                  ),
                ),
                Text('${(fs * 600).round()}'),
              ]),
              Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
                FilterChip(
                  label: const Text('B'),
                  selected: bold,
                  onSelected: (v) => set(() => bold = v),
                ),
                FilterChip(
                  label: const Text('I', style: TextStyle(fontStyle: FontStyle.italic)),
                  selected: italic,
                  onSelected: (v) => set(() => italic = v),
                ),
                FilterChip(
                  label: const Text('U', style: TextStyle(decoration: TextDecoration.underline)),
                  selected: underline,
                  onSelected: (v) => set(() => underline = v),
                ),
                ChoiceChip(
                  label: const Icon(Icons.format_align_right, size: 18),
                  selected: align == TextAlign.right,
                  onSelected: (_) => set(() => align = TextAlign.right),
                ),
                ChoiceChip(
                  label: const Icon(Icons.format_align_center, size: 18),
                  selected: align == TextAlign.center,
                  onSelected: (_) => set(() => align = TextAlign.center),
                ),
                ChoiceChip(
                  label: const Icon(Icons.format_align_left, size: 18),
                  selected: align == TextAlign.left,
                  onSelected: (_) => set(() => align = TextAlign.left),
                ),
              ]),
              const SizedBox(height: 8),
              Text(tr('لون النص', 'Text color'), style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final c in _palette)
                  GestureDetector(
                    onTap: () => set(() => txtColor = c),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: txtColor == c ? Colors.blue : Colors.grey,
                          width: txtColor == c ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 8),
              Text(tr('خلفية النص (أبيض للكتابة فوق نص قديم)', 'Background box (white masks old text)'),
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                for (final c in _bgPalette)
                  GestureDetector(
                    onTap: () => set(() => bg = c),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: c ?? Colors.transparent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: bg == c ? Colors.blue : Colors.grey,
                          width: bg == c ? 3 : 1,
                        ),
                      ),
                      child: c == null ? const Icon(Icons.block, size: 16, color: Colors.grey) : null,
                    ),
                  ),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
            FilledButton(
              onPressed: () {
                if (tc.text.trim().isEmpty) return;
                if (existing != null) {
                  Navigator.pop(
                    dc,
                    existing.clone()
                      ..text = tc.text
                      ..fontSize = fs
                      ..bold = bold
                      ..italic = italic
                      ..underline = underline
                      ..align = align
                      ..color = txtColor
                      ..bgColor = bg,
                  );
                } else {
                  Navigator.pop(
                    dc,
                    AnnItem(
                      id: _nextAnnId++,
                      type: AnnType.text,
                      text: tc.text,
                      fontSize: fs,
                      bold: bold,
                      italic: italic,
                      underline: underline,
                      align: align,
                      color: txtColor,
                      bgColor: bg,
                    ),
                  );
                }
              },
              child: Text(t('ok')),
            ),
          ],
        ),
      ),
    );
    tc.dispose();
    return r;
  }

  Future<void> _drawSignature() async {
    final strokes = <List<Offset>>[];
    var sigCol = _lastSigColor;
    final r = await showDialog<List<List<Offset>>>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(tr('ارسم توقيعك', 'Draw signature')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 300,
              height: 150,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: Colors.blueGrey, width: 1.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: LayoutBuilder(
                builder: (_, cs) => GestureDetector(
                  onPanStart: (d) => set(() => strokes.add([
                        Offset(
                          (d.localPosition.dx / cs.maxWidth).clamp(0.0, 1.0),
                          (d.localPosition.dy / cs.maxHeight).clamp(0.0, 1.0),
                        )
                      ])),
                  onPanUpdate: (d) => set(() => strokes.last.add(Offset(
                        (d.localPosition.dx / cs.maxWidth).clamp(0.0, 1.0),
                        (d.localPosition.dy / cs.maxHeight).clamp(0.0, 1.0),
                      ))),
                  child: CustomPaint(painter: _SigPainter(strokes, sigCol), size: Size.infinite),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final c in [Colors.black, const Color(0xFF1E88E5), const Color(0xFFE53935)])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: GestureDetector(
                    onTap: () => set(() => sigCol = c),
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: c,
                      child: sigCol == c ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                    ),
                  ),
                ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => set(strokes.clear), child: Text(tr('مسح', 'Clear'))),
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, strokes), child: Text(t('ok'))),
          ],
        ),
      ),
    );
    if (r != null && r.isNotEmpty) {
      _lastSig = r;
      _lastSigColor = sigCol;
      if (mounted) {
        _selectTool(_Tool.sign, tr('اضغط على الصفحة لوضع التوقيع', 'Tap page to place signature'), Icons.gesture);
      }
    }
  }

  Future<void> _pickStamp() async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final presets = [
      ('معتمد ✓', const Color(0xFF2E7D32)),
      ('مهم !', const Color(0xFFC62828)),
      ('سري', const Color(0xFFAD1457)),
      ('تمت المراجعة', const Color(0xFF1565C0)),
      ('✓', const Color(0xFF2E7D32)),
      ('✗', const Color(0xFFC62828)),
      (today, const Color(0xFF37474F)),
    ];
    final res = await showModalBottomSheet<(String, Color)>(
      context: context,
      builder: (b) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('اختر ختماً', 'Choose a stamp'), style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              for (final st in presets)
                ActionChip(
                  label: Text(st.$1, style: TextStyle(color: st.$2)),
                  side: BorderSide(color: st.$2, width: 2),
                  onPressed: () => Navigator.pop(b, st),
                ),
            ]),
            const SizedBox(height: 10),
            TextButton.icon(
              icon: const Icon(Icons.edit),
              label: Text(tr('ختم نصي مخصص', 'Custom stamp')),
              onPressed: () async {
                final txt = await askText(b, tr('نص الختم', 'Stamp text'));
                if (txt != null && txt.trim().isNotEmpty && b.mounted) {
                  Navigator.pop(b, (txt.trim(), color));
                }
              },
            ),
          ]),
        ),
      ),
    );
    if (res == null || !mounted) return;
    _pushUndo();
    final item = AnnItem(
      id: _nextAnnId++,
      type: AnnType.stamp,
      text: res.$1,
      color: res.$2,
      fontSize: 0.042,
      pos: const Offset(0.5, 0.5),
    );
    setState(() {
      curList.add(item);
      selectedId = item.id;
      tool = _Tool.select;
    });
    notifyCmd(context, tr('تم وضع الختم — اسحبه لتحريكه أو غيّر حجمه', 'Stamp added — drag to move'),
        icon: Icons.verified);
  }

  Future<void> _jumpToPage() async {
    final d = doc;
    if (d == null) return;
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (b) => SizedBox(
        height: MediaQuery.of(b).size.height * 0.6,
        child: GridView.builder(
          padding: const EdgeInsets.all(10),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            childAspectRatio: 0.65,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: d.pages.length,
          itemBuilder: (_, i) {
            final edited = (pagesItems[i]?.isNotEmpty ?? false);
            return InkWell(
              onTap: () => Navigator.pop(b, i),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: i == cur ? Colors.blue : (edited ? Colors.orange : Colors.grey.withValues(alpha: .3)),
                    width: i == cur || edited ? 2.5 : 1,
                  ),
                ),
                child: Column(children: [
                  Expanded(
                    child: Container(
                      color: Colors.white,
                      child: PdfPageView(document: d, pageNumber: i + 1, maximumDpi: 75),
                    ),
                  ),
                  Text('${i + 1}${edited ? ' •' : ''}'),
                ]),
              ),
            );
          },
        ),
      ),
    );
    if (picked != null && picked != cur) {
      setState(() {
        cur = picked;
        selectedId = null;
      });
      _load(cur);
    }
  }

  Future<void> _clearPage() async {
    if (curList.isEmpty) return;
    final ok = await confirmCmd(
      context,
      title: tr('مسح تعديلات هذه الصفحة', 'Clear page edits'),
      desc: tr(
        'سيتم مسح جميع الكتابات والرسومات من الصفحة ${cur + 1} (يمكنك التراجع بزر الرجوع).',
        'All annotations on page ${cur + 1} will be cleared (undoable).',
      ),
      icon: Icons.cleaning_services,
      danger: true,
      confirmLabel: tr('مسح', 'Clear'),
    );
    if (!ok || !mounted) return;
    _pushUndo();
    setState(() {
      curList.clear();
      selectedId = null;
    });
  }

  Future<void> _save() async {
    final d = doc;
    if (d == null) return;
    final edited = pagesItems.entries.where((e) => e.value.isNotEmpty).map((e) => e.key).toList()..sort();
    if (edited.isEmpty) {
      notifyCmd(context, tr('لا توجد تعديلات لحفظها', 'No edits to save'), icon: Icons.info_outline);
      return;
    }
    final dest = await choosePdfSaveDestination(context, widget.path, 'annotated');
    if (dest == null || !mounted) return;

    final savedPath = await busy<String>(context, (st) async {
      final extras = <int, PdfDocument>{};
      try {
        for (var idx = 0; idx < edited.length; idx++) {
          final i = edited[idx];
          st('${idx + 1}/${edited.length} (${t('page')} ${i + 1})');
          final pg = d.pages[i];
          final sc = math.min(2.5, 2000 / pg.width);
          final im = (await renderPage(pg, sc))!;
          final base = await im.createImage();
          final w = im.width, h = im.height;
          im.dispose();
          final rec = ui.PictureRecorder();
          final cv = Canvas(rec);
          cv.drawImage(base, Offset.zero, Paint());
          _paintAnnotations(cv, Size(w.toDouble(), h.toDouble()), pagesItems[i]!);
          final merged = await rec.endRecording().toImage(w, h);
          final bd = (await merged.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final jpg = await compute(_encRgbaJpg, [bd.buffer.asUint8List(), w, h, 88]);
          base.dispose();
          merged.dispose();
          extras[i] = await jpegPage(
            jpg,
            pg.width,
            pg.height,
            'ann_${DateTime.now().microsecondsSinceEpoch}_$i',
          );
        }
        final out = await PdfDocument.createNew(
          sourceName: 'ann_out_${DateTime.now().microsecondsSinceEpoch}.pdf',
        );
        out.pages = [for (var i = 0; i < d.pages.length; i++) extras[i]?.pages.first ?? d.pages[i]];
        final bytes = await out.encodePdf();
        out.dispose();
        return await writePdfToTarget(bytes, dest);
      } finally {
        for (final x in extras.values) {
          x.dispose();
        }
      }
    });

    if (savedPath != null && mounted) {
      _dirty = false;
      savedSnack(context, savedPath);
      Navigator.pop(context, savedPath);
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    return confirmCmd(
      context,
      title: tr('تعديلات غير محفوظة', 'Unsaved changes'),
      desc: tr('لديك تعديلات لم تُحفظ بعد. هل تريد الخروج بدون حفظ؟', 'Leave without saving edits?'),
      icon: Icons.warning_amber_rounded,
      force: true,
      danger: true,
      confirmLabel: tr('خروج', 'Leave'),
    );
  }

  void _onCanvasTap(TapUpDetails details, Size size) async {
    final n = _norm(details.localPosition, size);
    if (tool == _Tool.text) {
      final created = await _showTextEditorDialog();
      if (created != null && mounted) {
        _pushUndo();
        created.pos = n;
        setState(() {
          curList.add(created);
          selectedId = created.id;
          tool = _Tool.select;
        });
        notifyCmd(context, tr('تمت إضافة النص — اسحبه لتحريكه أو غيّر حجمه', 'Text added — drag to move'),
            icon: Icons.text_fields);
      }
    } else if (tool == _Tool.sign) {
      if (_lastSig == null) {
        await _drawSignature();
        return;
      }
      _pushUndo();
      final item = AnnItem(
        id: _nextAnnId++,
        type: AnnType.sign,
        color: _lastSigColor,
        sig: _lastSig!.map((st) => List<Offset>.from(st)).toList(),
        pos: n,
        scale: 1.0,
      );
      setState(() {
        curList.add(item);
        selectedId = item.id;
        tool = _Tool.select;
      });
    } else if (tool == _Tool.select) {
      final hit = _hitTest(curList, n, size);
      setState(() => selectedId = hit?.id);
    } else if (tool == _Tool.eraser) {
      final hit = _hitTest(curList, n, size);
      if (hit != null) {
        _pushUndo();
        setState(() => curList.removeWhere((x) => x.id == hit.id));
      }
    }
  }

  void _onPanStart(DragStartDetails d, Size size) {
    if (_pointers >= 2 || tool == _Tool.pan || tool == _Tool.text || tool == _Tool.sign || tool == _Tool.stamp) {
      return;
    }
    final n = _norm(d.localPosition, size);
    if (tool == _Tool.eraser) {
      final hit = _hitTest(curList, n, size);
      if (hit != null) {
        _pushUndo();
        _pendingUndoPushed = true;
        setState(() => curList.removeWhere((x) => x.id == hit.id));
      }
      return;
    }
    if (tool == _Tool.select) {
      final hit = _hitTest(curList, n, size);
      if (hit != null) {
        _pushUndo();
        _pendingUndoPushed = true;
        setState(() {
          selectedId = hit.id;
          active = hit;
          dragOffset = n;
        });
      } else {
        setState(() => selectedId = null);
      }
      return;
    }

    _pushUndo();
    _pendingUndoPushed = true;
    AnnItem it;
    switch (tool) {
      case _Tool.pen:
        it = AnnItem(id: _nextAnnId++, type: AnnType.pen, pts: [n], color: color, strokeW: strokeW, opacity: opacity);
      case _Tool.highlight:
        it = AnnItem(
          id: _nextAnnId++,
          type: AnnType.highlight,
          pts: highlightStraight ? [n, n] : [n],
          color: highlightColor,
          strokeW: highlightW,
          opacity: opacity,
        );
      case _Tool.whiteout:
        it = AnnItem(
          id: _nextAnnId++,
          type: AnnType.whiteout,
          pts: [n, n],
          color: whiteoutColor,
          bgColor: whiteoutColor,
        );
      case _Tool.shape:
        final annT = switch (shapeKind) {
          _ShapeKind.rect => AnnType.rect,
          _ShapeKind.oval => AnnType.oval,
          _ShapeKind.line => AnnType.line,
          _ShapeKind.arrow => AnnType.arrow,
        };
        it = AnnItem(
          id: _nextAnnId++,
          type: annT,
          pts: [n, n],
          color: color,
          strokeW: strokeW,
          opacity: opacity,
          filled: shapeFilled,
        );
      default:
        return;
    }
    setState(() {
      active = it;
      curList.add(it);
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (_pointers >= 2) return;
    final n = _norm(d.localPosition, size);
    if (tool == _Tool.eraser) {
      final hit = _hitTest(curList, n, size);
      if (hit != null) {
        if (!_pendingUndoPushed) {
          _pushUndo();
          _pendingUndoPushed = true;
        }
        setState(() => curList.removeWhere((x) => x.id == hit.id));
      }
      return;
    }
    final act = active;
    if (act == null) return;
    if (tool == _Tool.select && dragOffset != null) {
      final delta = n - dragOffset!;
      dragOffset = n;
      setState(() {
        if (act.type == AnnType.text || act.type == AnnType.stamp || act.type == AnnType.sign) {
          act.pos = Offset((act.pos.dx + delta.dx).clamp(0.0, 1.0), (act.pos.dy + delta.dy).clamp(0.0, 1.0));
        } else {
          for (var i = 0; i < act.pts.length; i++) {
            act.pts[i] = Offset(
              (act.pts[i].dx + delta.dx).clamp(0.0, 1.0),
              (act.pts[i].dy + delta.dy).clamp(0.0, 1.0),
            );
          }
        }
      });
      return;
    }
    setState(() {
      if (act.type == AnnType.pen || (act.type == AnnType.highlight && !highlightStraight)) {
        act.pts.add(n);
      } else if (act.pts.length >= 2) {
        act.pts[1] = n;
      }
    });
  }

  void _onPanEnd(DragEndDetails _) {
    active = null;
    dragOffset = null;
    _pendingUndoPushed = false;
  }

  void _cancelStrayStroke() {
    final act = active;
    if (act == null || tool == _Tool.select) return;
    if ((act.type == AnnType.pen || act.type == AnnType.highlight) && act.pts.length < 5) {
      setState(() => curList.removeWhere((x) => x.id == act.id));
      if (_pendingUndoPushed && _undoStack.isNotEmpty) _undoStack.removeLast();
      active = null;
      _pendingUndoPushed = false;
    }
  }

  Widget _toolBtn(_Tool tl, IconData icon, String label, String desc, {VoidCallback? onTap}) {
    final activeTool = tool == tl;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap ?? () => _selectTool(tl, desc, icon),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: activeTool ? Colors.blue.withValues(alpha: .18) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: activeTool ? Colors.blue : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20, color: activeTool ? Colors.blue : null),
            Text(label, style: TextStyle(fontSize: 10.5, color: activeTool ? Colors.blue : null)),
          ]),
        ),
      ),
    );
  }

  Widget _buildContextBar() {
    final sel = selectedItem;
    if (tool == _Tool.select && sel != null) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          if (sel.type == AnnType.text || sel.type == AnnType.stamp)
            IconButton(
              tooltip: tr('تعديل النص', 'Edit text'),
              icon: const Icon(Icons.edit),
              onPressed: () async {
                final edited = await _showTextEditorDialog(existing: sel);
                if (edited != null && mounted) {
                  _pushUndo();
                  setState(() {
                    final i = curList.indexWhere((x) => x.id == sel.id);
                    if (i >= 0) curList[i] = edited;
                  });
                }
              },
            ),
          if (sel.type == AnnType.text || sel.type == AnnType.stamp || sel.type == AnnType.sign) ...[
            IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () {
                _pushUndo();
                setState(() => sel.scale = (sel.scale - 0.15).clamp(0.4, 3.0));
              },
            ),
            Text('${(sel.scale * 100).round()}%'),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () {
                _pushUndo();
                setState(() => sel.scale = (sel.scale + 0.15).clamp(0.4, 3.0));
              },
            ),
          ],
          for (final c in _palette.take(7))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () {
                  _pushUndo();
                  setState(() => sel.color = c);
                },
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: sel.color == c ? Colors.blue : Colors.grey, width: sel.color == c ? 2.5 : 1),
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: tr('تكرار', 'Duplicate'),
            icon: const Icon(Icons.copy),
            onPressed: () {
              _pushUndo();
              final dup = AnnItem(
                id: _nextAnnId++,
                type: sel.type,
                pts: sel.pts.map((q) => Offset((q.dx + 0.03).clamp(0, 1), (q.dy + 0.03).clamp(0, 1))).toList(),
                color: sel.color,
                bgColor: sel.bgColor,
                strokeW: sel.strokeW,
                opacity: sel.opacity,
                text: sel.text,
                fontSize: sel.fontSize,
                bold: sel.bold,
                italic: sel.italic,
                underline: sel.underline,
                filled: sel.filled,
                align: sel.align,
                pos: Offset((sel.pos.dx + 0.04).clamp(0, 1), (sel.pos.dy + 0.04).clamp(0, 1)),
                scale: sel.scale,
                sig: sel.sig?.map((st) => List<Offset>.from(st)).toList(),
              );
              setState(() {
                curList.add(dup);
                selectedId = dup.id;
              });
            },
          ),
          IconButton(
            tooltip: tr('حذف', 'Delete'),
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () {
              _pushUndo();
              setState(() {
                curList.removeWhere((x) => x.id == sel.id);
                selectedId = null;
              });
            },
          ),
        ]),
      );
    }

    if (tool == _Tool.highlight) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          for (final c in [const Color(0xFFFDD835), const Color(0xFF66BB6A), const Color(0xFF42A5F5), const Color(0xFFEC407A), const Color(0xFFFFA726)])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => setState(() => highlightColor = c),
                child: CircleAvatar(
                  radius: 12,
                  backgroundColor: c,
                  child: highlightColor == c ? const Icon(Icons.check, size: 14, color: Colors.black) : null,
                ),
              ),
            ),
          const SizedBox(width: 8),
          FilterChip(
            label: Text(tr('خط مستقيم', 'Straight')),
            selected: highlightStraight,
            onSelected: (v) => setState(() => highlightStraight = v),
          ),
          SizedBox(
            width: 110,
            child: Slider(
              min: 0.012,
              max: 0.06,
              value: highlightW,
              onChanged: (v) => setState(() => highlightW = v),
            ),
          ),
        ]),
      );
    }

    if (tool == _Tool.whiteout) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          Text('${tr('لون التغطية', 'Cover color')}: '),
          for (final c in [Colors.white, const Color(0xFFFFF8E1), const Color(0xFFEEEEEE), Colors.black])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: GestureDetector(
                onTap: () => setState(() => whiteoutColor = c),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: whiteoutColor == c ? Colors.blue : Colors.grey,
                      width: whiteoutColor == c ? 3 : 1,
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
    }

    if (tool == _Tool.shape) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          for (final sk in [
            (_ShapeKind.rect, Icons.crop_square, tr('مربع', 'Rect')),
            (_ShapeKind.oval, Icons.circle_outlined, tr('دائرة', 'Oval')),
            (_ShapeKind.line, Icons.horizontal_rule, tr('خط', 'Line')),
            (_ShapeKind.arrow, Icons.arrow_forward, tr('سهم', 'Arrow')),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ChoiceChip(
                avatar: Icon(sk.$2, size: 16),
                label: Text(sk.$3),
                selected: shapeKind == sk.$1,
                onSelected: (_) => setState(() => shapeKind = sk.$1),
              ),
            ),
          if (shapeKind == _ShapeKind.rect || shapeKind == _ShapeKind.oval)
            FilterChip(
              label: Text(tr('معبأ', 'Filled')),
              selected: shapeFilled,
              onSelected: (v) => setState(() => shapeFilled = v),
            ),
          const SizedBox(width: 6),
          for (final c in _palette.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => setState(() => color = c),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: color == c ? Colors.blue : Colors.grey, width: color == c ? 2.5 : 1),
                  ),
                ),
              ),
            ),
        ]),
      );
    }

    if (tool == _Tool.pen) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          for (final c in _palette)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              child: GestureDetector(
                onTap: () => setState(() => color = c),
                child: Container(
                  width: 23,
                  height: 23,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: color == c ? Colors.blue : Colors.grey, width: color == c ? 2.5 : 1),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 6),
          const Icon(Icons.line_weight, size: 16),
          SizedBox(
            width: 90,
            child: Slider(
              min: 0.002,
              max: 0.02,
              value: strokeW,
              onChanged: (v) => setState(() => strokeW = v),
            ),
          ),
          const Icon(Icons.opacity, size: 16),
          SizedBox(
            width: 80,
            child: Slider(
              min: 0.2,
              max: 1.0,
              value: opacity,
              onChanged: (v) => setState(() => opacity = v),
            ),
          ),
        ]),
      );
    }

    return const SizedBox(height: 6);
  }

  @override
  Widget build(BuildContext context) {
    final d = doc;
    final panOnly = tool == _Tool.pan;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeave();
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(d == null ? '' : '${t('page')} ${cur + 1}/${d.pages.length}'),
          actions: [
            IconButton(
              tooltip: tr('تراجع خطوة', 'Undo'),
              icon: const Icon(Icons.undo),
              onPressed: _undoStack.isEmpty ? null : _undo,
            ),
            IconButton(
              tooltip: tr('إعادة خطوة', 'Redo'),
              icon: const Icon(Icons.redo),
              onPressed: _redoStack.isEmpty ? null : _redo,
            ),
            IconButton(
              tooltip: tr('إعادة ضبط التكبير', 'Reset zoom'),
              icon: const Icon(Icons.zoom_out_map),
              onPressed: () => _xform.value = Matrix4.identity(),
            ),
            IconButton(
              tooltip: tr('حفظ', 'Save'),
              icon: const Icon(Icons.save),
              onPressed: d == null ? null : _save,
            ),
          ],
        ),
        body: d == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                Expanded(
                  child: Container(
                    color: Colors.grey.shade900,
                    child: Listener(
                      onPointerDown: (_) {
                        _pointers++;
                        if (_pointers >= 2) _cancelStrayStroke();
                      },
                      onPointerUp: (_) => _pointers = math.max(0, _pointers - 1),
                      onPointerCancel: (_) => _pointers = math.max(0, _pointers - 1),
                      child: InteractiveViewer(
                        transformationController: _xform,
                        panEnabled: panOnly,
                        scaleEnabled: true,
                        minScale: 1.0,
                        maxScale: 5.0,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: AspectRatio(
                              aspectRatio: d.pages[cur].width / d.pages[cur].height,
                              child: LayoutBuilder(
                                builder: (_, cs) {
                                  _canvasSize = Size(cs.maxWidth, cs.maxHeight);
                                  return GestureDetector(
                                    onTapUp: panOnly ? null : (g) => _onCanvasTap(g, _canvasSize),
                                    onPanStart: panOnly ? null : (g) => _onPanStart(g, _canvasSize),
                                    onPanUpdate: panOnly ? null : (g) => _onPanUpdate(g, _canvasSize),
                                    onPanEnd: panOnly ? null : _onPanEnd,
                                    child: Container(
                                      decoration: const BoxDecoration(
                                        color: Colors.white,
                                        boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 8)],
                                      ),
                                      child: CustomPaint(
                                        painter: _AnnPainter(images[cur], curList, selectedId),
                                        size: Size.infinite,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: SafeArea(
                    top: false,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      _buildContextBar(),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Row(children: [
                          _toolBtn(_Tool.select, Icons.touch_app, tr('تحديد', 'Select'),
                              tr('وضع التحديد: اسحب العنصر أو عدّله أو احذفه', 'Select: move, edit or delete')),
                          _toolBtn(_Tool.text, Icons.text_fields, tr('نص', 'Text'),
                              tr('اضغط على الصفحة لإضافة نص عربي أو إنجليزي', 'Tap page to add text')),
                          _toolBtn(_Tool.pen, Icons.edit, tr('قلم', 'Pen'),
                              tr('وضع القلم: ارسم بحرية على الصفحة', 'Pen mode active')),
                          _toolBtn(_Tool.highlight, Icons.highlight, tr('تظليل', 'Highlight'),
                              tr('وضع التظليل: لوّن فوق السطور', 'Highlighter mode active')),
                          _toolBtn(_Tool.whiteout, Icons.cleaning_services_outlined, tr('تغطية', 'Whiteout'),
                              tr('ارسم مربعاً لتغطية النص القديم والكتابة فوقه', 'Drag box to cover old text')),
                          _toolBtn(_Tool.eraser, Icons.auto_fix_normal, tr('ممحاة', 'Eraser'),
                              tr('اضغط أو اسحب فوق أي رسم أو عنصر لمسحه', 'Tap/drag over items to erase')),
                          _toolBtn(_Tool.shape, Icons.category, tr('أشكال', 'Shapes'),
                              tr('اسحب لرسم مربع أو دائرة أو خط أو سهم', 'Drag to draw shapes')),
                          _toolBtn(_Tool.sign, Icons.gesture, tr('توقيع', 'Sign'), '', onTap: () {
                            if (_lastSig == null) {
                              _drawSignature();
                            } else {
                              showModalBottomSheet(
                                context: context,
                                builder: (b) => SafeArea(
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    ListTile(
                                      leading: const Icon(Icons.gesture),
                                      title: Text(tr('استخدام التوقيع المحفوظ', 'Use saved signature')),
                                      onTap: () {
                                        Navigator.pop(b);
                                        _selectTool(_Tool.sign,
                                            tr('اضغط على الصفحة لوضع التوقيع', 'Tap page to place signature'),
                                            Icons.gesture);
                                      },
                                    ),
                                    ListTile(
                                      leading: const Icon(Icons.draw),
                                      title: Text(tr('رسم توقيع جديد', 'Draw new signature')),
                                      onTap: () {
                                        Navigator.pop(b);
                                        _drawSignature();
                                      },
                                    ),
                                  ]),
                                ),
                              );
                            }
                          }),
                          _toolBtn(_Tool.stamp, Icons.verified, tr('ختم', 'Stamp'), '', onTap: _pickStamp),
                          _toolBtn(_Tool.pan, Icons.pan_tool, tr('تحريك', 'Pan'),
                              tr('وضع التحريك والتكبير بإصبع أو إصبعين', 'Pan & zoom mode active')),
                        ]),
                      ),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        IconButton(
                          tooltip: tr('السابقة', 'Previous'),
                          icon: const Icon(Icons.chevron_left),
                          onPressed: cur > 0
                              ? () {
                                  setState(() {
                                    cur--;
                                    selectedId = null;
                                  });
                                  _load(cur);
                                }
                              : null,
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.grid_view, size: 18),
                          label: Text('${t('page')} ${cur + 1} / ${d.pages.length}'),
                          onPressed: _jumpToPage,
                        ),
                        IconButton(
                          tooltip: tr('مسح الصفحة', 'Clear page'),
                          icon: const Icon(Icons.delete_sweep, color: Colors.red),
                          onPressed: curList.isEmpty ? null : _clearPage,
                        ),
                        IconButton(
                          tooltip: tr('التالية', 'Next'),
                          icon: const Icon(Icons.chevron_right),
                          onPressed: cur < d.pages.length - 1
                              ? () {
                                  setState(() {
                                    cur++;
                                    selectedId = null;
                                  });
                                  _load(cur);
                                }
                              : null,
                        ),
                      ]),
                    ]),
                  ),
                ),
              ]),
      ),
    );
  }
}

// ───────────────────────── OrganizeScreen (with Undo/Redo, Blank & Image Pages) ─────────────────────────

class _OrgPage {
  final int? origIndex; // 0-based index in original doc
  final PdfDocument? extDoc; // non-null for inserted blank / image page
  final String label;
  int rot; // quarter turns CW

  _OrgPage({this.origIndex, this.extDoc, required this.label, this.rot = 0});

  _OrgPage clone() => _OrgPage(origIndex: origIndex, extDoc: extDoc, label: label, rot: rot);
}

Uint8List _makeBlankA4Jpg(int _) {
  final blank = img.Image(width: 595, height: 842, numChannels: 3);
  img.fill(blank, color: img.ColorRgb8(255, 255, 255));
  return Uint8List.fromList(img.encodeJpg(blank, quality: 75));
}

(Uint8List, double, double)? _simpleImgToJpg(Uint8List raw) {
  var im = img.decodeImage(raw);
  if (im == null) return null;
  im = img.bakeOrientation(im).convert(numChannels: 3);
  final k = 595.0 / im.width;
  return (Uint8List.fromList(img.encodeJpg(im, quality: 85)), 595.0, im.height * k);
}

class OrganizeScreen extends StatefulWidget {
  final String path;
  const OrganizeScreen(this.path, {super.key});
  @override
  State<OrganizeScreen> createState() => _OrganizeScreenState();
}

class _OrganizeScreenState extends State<OrganizeScreen> {
  PdfDocument? doc;
  final List<PdfDocument> _extraDocs = [];
  List<_OrgPage> items = [];
  final _undo = <List<_OrgPage>>[];
  final _redo = <List<_OrgPage>>[];
  bool _dirty = false;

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
        items = [
          for (var i = 0; i < d.pages.length; i++)
            _OrgPage(origIndex: i, label: '${t('page')} ${i + 1}')
        ];
      });
    });
  }

  @override
  void dispose() {
    for (final xd in _extraDocs) {
      xd.dispose();
    }
    doc?.dispose();
    super.dispose();
  }

  void _pushUndo() {
    _undo.add(items.map((e) => e.clone()).toList());
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
    _dirty = true;
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _redo.add(items.map((e) => e.clone()).toList());
    setState(() {
      items = _undo.removeLast();
      _dirty = _undo.isNotEmpty;
    });
    notifyCmd(context, tr('تم التراجع خطوة', 'Undone 1 step'), icon: Icons.undo);
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _undo.add(items.map((e) => e.clone()).toList());
    setState(() {
      items = _redo.removeLast();
      _dirty = true;
    });
    notifyCmd(context, tr('تمت الإعادة خطوة', 'Redone 1 step'), icon: Icons.redo);
  }

  Future<void> _addBlankPage() async {
    final ok = await confirmCmd(
      context,
      title: tr('إضافة صفحة بيضاء', 'Add blank page'),
      desc: tr('سيتم إدراج صفحة A4 بيضاء جديدة في نهاية الملف (يمكن سحبها لأي مكان).',
          'A blank A4 page will be added at the end (draggable).'),
      icon: Icons.note_add,
    );
    if (!ok || !mounted) return;
    final jpg = await compute(_makeBlankA4Jpg, 0);
    final blankDoc = await jpegPage(jpg, 595.0, 842.0, 'blank_${DateTime.now().microsecondsSinceEpoch}');
    _extraDocs.add(blankDoc);
    _pushUndo();
    setState(() => items.add(_OrgPage(extDoc: blankDoc, label: tr('صفحة بيضاء جديدة', 'Blank A4'))));
    if (mounted) notifyCmd(context, tr('تمت إضافة صفحة بيضاء', 'Blank page added'), icon: Icons.note_add);
  }

  Future<void> _insertImages() async {
    final paths = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => const ImageGridPickerScreen(multi: true)),
    );
    if (paths == null || paths.isEmpty || !mounted) return;
    final added = await busy<List<_OrgPage>>(context, (st) async {
      final list = <_OrgPage>[];
      for (var i = 0; i < paths.length; i++) {
        st('${i + 1}/${paths.length}');
        final raw = await File(paths[i]).readAsBytes();
        final r = await compute(_simpleImgToJpg, raw);
        if (r == null) continue;
        final xd = await jpegPage(r.$1, r.$2, r.$3, 'ins_${DateTime.now().microsecondsSinceEpoch}_$i');
        _extraDocs.add(xd);
        list.add(_OrgPage(extDoc: xd, label: p.basename(paths[i])));
      }
      return list;
    });
    if (added == null || added.isEmpty || !mounted) return;
    _pushUndo();
    setState(() => items.addAll(added));
    notifyCmd(context, tr('تم إدراج ${added.length} صورة كصفحات PDF', 'Inserted ${added.length} image pages'),
        icon: Icons.add_photo_alternate);
  }

  Future<void> _save() async {
    final d = doc;
    if (d == null || items.isEmpty) return;
    final dest = await choosePdfSaveDestination(context, widget.path, 'organized');
    if (dest == null || !mounted) return;

    final savedPath = await busy<String>(context, (st) async {
      st(tr('جاري تجميع الصفحات...', 'Assembling pages...'));
      final out = await PdfDocument.createNew(sourceName: 'org_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [
        for (final it in items)
          () {
            var pg = it.extDoc != null ? it.extDoc!.pages.first : d.pages[it.origIndex!];
            for (var k = 0; k < (it.rot % 4); k++) {
              pg = pg.rotatedCW90();
            }
            return pg;
          }()
      ];
      final bytes = await out.encodePdf();
      out.dispose();
      return await writePdfToTarget(bytes, dest);
    });

    if (savedPath != null && mounted) {
      _dirty = false;
      savedSnack(context, savedPath);
      Navigator.pop(context, savedPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = doc;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await confirmCmd(
          context,
          title: tr('تغييرات غير محفوظة', 'Unsaved changes'),
          desc: tr('هل تريد الخروج بدون حفظ التعديلات على ترتيب الصفحات؟', 'Leave without saving page changes?'),
          icon: Icons.warning_amber_rounded,
          force: true,
          danger: true,
          confirmLabel: tr('خروج', 'Leave'),
        );
        if (ok && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(p.basename(widget.path), overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: tr('تراجع', 'Undo'),
              icon: const Icon(Icons.undo),
              onPressed: _undo.isEmpty ? null : _doUndo,
            ),
            IconButton(
              tooltip: tr('إعادة', 'Redo'),
              icon: const Icon(Icons.redo),
              onPressed: _redo.isEmpty ? null : _doRedo,
            ),
            IconButton(
              tooltip: tr('إضافة صفحة بيضاء', 'Add blank page'),
              icon: const Icon(Icons.note_add),
              onPressed: d == null ? null : _addBlankPage,
            ),
            IconButton(
              tooltip: tr('إدراج صورة كصفحة', 'Insert image page'),
              icon: const Icon(Icons.add_photo_alternate),
              onPressed: d == null ? null : _insertImages,
            ),
            IconButton(
              tooltip: tr('حفظ', 'Save'),
              icon: const Icon(Icons.save),
              onPressed: d == null || items.isEmpty ? null : _save,
            ),
          ],
        ),
        body: d == null
            ? const Center(child: CircularProgressIndicator())
            : ReorderableListView.builder(
                padding: const EdgeInsets.all(6),
                itemCount: items.length,
                onReorder: (a, b) {
                  _pushUndo();
                  setState(() {
                    if (b > a) b--;
                    items.insert(b, items.removeAt(a));
                  });
                },
                itemBuilder: (_, i) {
                  final it = items[i];
                  final srcDoc = it.extDoc ?? d;
                  final srcPn = it.extDoc != null ? 1 : (it.origIndex! + 1);
                  return Card(
                    key: ObjectKey(it),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      leading: GestureDetector(
                        onTap: () => showPdfPagePreview(context, srcDoc, srcPn),
                        child: SizedBox(
                          width: 60,
                          height: 78,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              color: Colors.white,
                              child: RotatedBox(
                                quarterTurns: it.rot,
                                child: PdfPageView(document: srcDoc, pageNumber: srcPn, maximumDpi: 80),
                              ),
                            ),
                          ),
                        ),
                      ),
                      title: Text(it.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('#${i + 1}${it.rot > 0 ? ' • ${it.rot * 90}°' : ''}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: tr('تدوير يسار', 'Rotate left'),
                          icon: const Icon(Icons.rotate_left),
                          onPressed: () {
                            _pushUndo();
                            setState(() => it.rot = (it.rot + 3) % 4);
                          },
                        ),
                        IconButton(
                          tooltip: tr('تدوير يمين', 'Rotate right'),
                          icon: const Icon(Icons.rotate_right),
                          onPressed: () {
                            _pushUndo();
                            setState(() => it.rot = (it.rot + 1) % 4);
                          },
                        ),
                        IconButton(
                          tooltip: tr('تكرار الصفحة', 'Duplicate'),
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            _pushUndo();
                            setState(() => items.insert(i + 1, it.clone()));
                          },
                        ),
                        IconButton(
                          tooltip: tr('حذف الصفحة', 'Delete'),
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: items.length <= 1
                              ? null
                              : () async {
                                  final ok = await confirmCmd(
                                    context,
                                    title: tr('حذف الصفحة', 'Delete page'),
                                    desc: tr('هل تريد حذف "${it.label}"؟ يمكنك التراجع بعد ذلك.',
                                        'Delete "${it.label}"? (undoable)'),
                                    icon: Icons.delete_outline,
                                    danger: true,
                                    confirmLabel: tr('حذف', 'Delete'),
                                  );
                                  if (ok && mounted) {
                                    _pushUndo();
                                    setState(() => items.removeAt(i));
                                  }
                                },
                        ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
