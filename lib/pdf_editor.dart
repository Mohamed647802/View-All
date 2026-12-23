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
import 'tool_thumbs.dart';

// ───────────────────────── Annotation Model & Painting ─────────────────────────

enum AnnType { pen, highlight, whiteout, text, rect, oval, line, arrow, sign, stamp }

enum EditTool { pan, select, text, pen, highlight, whiteout, eraser, shape, sign, stamp }

enum ShapeKind { rect, oval, line, arrow }

const editPalette = <Color>[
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
  Offset pos; // normalized 0..1 center for text/stamp/sign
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

int _annCounter = 1;
int nextAnnId() => _annCounter++;
List<List<Offset>>? lastSig;
Color lastSigColor = Colors.black;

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
  return Rect.fromCenter(
    center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
    width: tp.width + pad * 2,
    height: tp.height + pad * 2,
  );
}

Rect _computeItemBounds(AnnItem it, Size s) {
  switch (it.type) {
    case AnnType.text:
    case AnnType.stamp:
      return _computeTextRect(it, s);
    case AnnType.sign:
      final bw = 0.28 * it.scale * s.width;
      return Rect.fromCenter(
        center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
        width: bw,
        height: bw / 2,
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
  cv.drawPath(Path()..moveTo(p1.dx, p1.dy)..lineTo(b.dx, b.dy)..lineTo(p2.dx, p2.dy), p);
}

void paintAnnotations(Canvas cv, Size s, List<AnnItem> items, {int? selectedId}) {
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
        cv.drawRect(
          Rect.fromPoints(
            Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
            Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height),
          ),
          Paint()..color = it.bgColor ?? Colors.white,
        );
      case AnnType.rect:
        if (it.pts.length < 2) break;
        final r = Rect.fromPoints(
          Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
          Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height),
        );
        if (it.filled) cv.drawRect(r, Paint()..color = c.withValues(alpha: (0.3 * it.opacity).clamp(0.05, 1.0)));
        cv.drawRect(r, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = sw);
      case AnnType.oval:
        if (it.pts.length < 2) break;
        final r = Rect.fromPoints(
          Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
          Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height),
        );
        if (it.filled) cv.drawOval(r, Paint()..color = c.withValues(alpha: (0.3 * it.opacity).clamp(0.05, 1.0)));
        cv.drawOval(r, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = sw);
      case AnnType.line:
      case AnnType.arrow:
        if (it.pts.length < 2) break;
        final a = Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height);
        final b = Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height);
        final paint = Paint()..color = c..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeWidth = sw;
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
        final rect = Rect.fromCenter(
          center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
          width: tp.width + pad * 2,
          height: tp.height + pad * 2,
        );
        if (it.type == AnnType.stamp) {
          final rr = RRect.fromRectAndRadius(rect, Radius.circular(fs * 0.28));
          cv.drawRRect(rr, Paint()..color = (it.bgColor ?? c).withValues(alpha: 0.14));
          cv.drawRRect(rr, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = math.max(1.8, fs * 0.1));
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
      cv.drawRect(b, Paint()..color = Colors.blue..style = PaintingStyle.stroke..strokeWidth = 2);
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
  return (p - Offset(a.dx + ab.dx * t, a.dy + ab.dy * t)).distance;
}

AnnItem? hitTestAnnotation(List<AnnItem> items, Offset normPos, Size s) {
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

// ───────────────────────── Reusable Dialogs & Save Baker ─────────────────────────

Future<AnnItem?> showTextAnnotationDialog(
  BuildContext c, {
  AnnItem? existing,
  Color defaultColor = const Color(0xFFE53935),
}) async {
  final tc = TextEditingController(text: existing?.text ?? '');
  var fs = existing?.fontSize ?? 0.036;
  var bold = existing?.bold ?? true;
  var italic = existing?.italic ?? false;
  var underline = existing?.underline ?? false;
  var align = existing?.align ?? (isAr ? TextAlign.right : TextAlign.left);
  var txtColor = existing?.color ?? defaultColor;
  Color? bg = existing?.bgColor;

  final r = await showDialog<AnnItem>(
    context: c,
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
              Expanded(child: Slider(min: 0.018, max: 0.09, value: fs.clamp(0.018, 0.09), onChanged: (v) => set(() => fs = v))),
              Text('${(fs * 600).round()}'),
            ]),
            Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
              FilterChip(label: const Text('B'), selected: bold, onSelected: (v) => set(() => bold = v)),
              FilterChip(label: const Text('I', style: TextStyle(fontStyle: FontStyle.italic)), selected: italic, onSelected: (v) => set(() => italic = v)),
              FilterChip(label: const Text('U', style: TextStyle(decoration: TextDecoration.underline)), selected: underline, onSelected: (v) => set(() => underline = v)),
              ChoiceChip(label: const Icon(Icons.format_align_right, size: 18), selected: align == TextAlign.right, onSelected: (_) => set(() => align = TextAlign.right)),
              ChoiceChip(label: const Icon(Icons.format_align_center, size: 18), selected: align == TextAlign.center, onSelected: (_) => set(() => align = TextAlign.center)),
              ChoiceChip(label: const Icon(Icons.format_align_left, size: 18), selected: align == TextAlign.left, onSelected: (_) => set(() => align = TextAlign.left)),
            ]),
            const SizedBox(height: 8),
            Text(tr('لون النص', 'Text color'), style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final col in editPalette)
                GestureDetector(
                  onTap: () => set(() => txtColor = col),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: col,
                      shape: BoxShape.circle,
                      border: Border.all(color: txtColor == col ? Colors.blue : Colors.grey, width: txtColor == col ? 3 : 1),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Text(tr('خلفية النص (أبيض لتغطية نص قديم)', 'Background (white masks old text)'), style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final col in _bgPalette)
                GestureDetector(
                  onTap: () => set(() => bg = col),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: col ?? Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(color: bg == col ? Colors.blue : Colors.grey, width: bg == col ? 3 : 1),
                    ),
                    child: col == null ? const Icon(Icons.block, size: 16, color: Colors.grey) : null,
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
                    id: nextAnnId(),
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

Future<bool> showSignatureDialog(BuildContext c) async {
  final strokes = <List<Offset>>[];
  var sigCol = lastSigColor;
  final r = await showDialog<List<List<Offset>>>(
    context: c,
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
                      Offset((d.localPosition.dx / cs.maxWidth).clamp(0.0, 1.0), (d.localPosition.dy / cs.maxHeight).clamp(0.0, 1.0))
                    ])),
                onPanUpdate: (d) => set(() => strokes.last.add(
                      Offset((d.localPosition.dx / cs.maxWidth).clamp(0.0, 1.0), (d.localPosition.dy / cs.maxHeight).clamp(0.0, 1.0)),
                    )),
                child: CustomPaint(painter: _SigPainter(strokes, sigCol), size: Size.infinite),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final col in [Colors.black, const Color(0xFF1E88E5), const Color(0xFFE53935)])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: GestureDetector(
                  onTap: () => set(() => sigCol = col),
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: col,
                    child: sigCol == col ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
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
    lastSig = r;
    lastSigColor = sigCol;
    return true;
  }
  return false;
}

Future<(String, Color)?> showStampPickerSheet(BuildContext c, {Color defaultColor = const Color(0xFFE53935)}) {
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
  return showModalBottomSheet<(String, Color)>(
    context: c,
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
                Navigator.pop(b, (txt.trim(), defaultColor));
              }
            },
          ),
        ]),
      ),
    ),
  );
}

Future<String?> bakeAnnotationsToPdf({
  required BuildContext context,
  required PdfDocument doc,
  required Map<int, List<AnnItem>> pagesItems,
  required PdfSaveTarget target,
}) async {
  final edited = pagesItems.entries.where((e) => e.value.isNotEmpty).map((e) => e.key).toList()..sort();
  if (edited.isEmpty) return null;

  return busy<String>(context, (st) async {
    final extras = <int, PdfDocument>{};
    try {
      for (var idx = 0; idx < edited.length; idx++) {
        final i = edited[idx];
        st('${idx + 1}/${edited.length} (${t('page')} ${i + 1})');
        final pg = doc.pages[i];
        final sc = math.min(2.5, 2000 / pg.width);
        final im = (await renderPage(pg, sc))!;
        final base = await im.createImage();
        final w = im.width, h = im.height;
        im.dispose();
        final rec = ui.PictureRecorder();
        final cv = Canvas(rec);
        cv.drawImage(base, Offset.zero, Paint());
        paintAnnotations(cv, Size(w.toDouble(), h.toDouble()), pagesItems[i]!);
        final merged = await rec.endRecording().toImage(w, h);
        final bd = (await merged.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final jpg = await compute(_encRgbaJpg, [bd.buffer.asUint8List(), w, h, 88]);
        base.dispose();
        merged.dispose();
        extras[i] = await jpegPage(jpg, pg.width, pg.height, 'ann_${DateTime.now().microsecondsSinceEpoch}_$i');
      }
      final out = await PdfDocument.createNew(sourceName: 'ann_out_${DateTime.now().microsecondsSinceEpoch}.pdf');
      out.pages = [for (var i = 0; i < doc.pages.length; i++) extras[i]?.pages.first ?? doc.pages[i]];
      final bytes = await out.encodePdf();
      out.dispose();
      return await writePdfToTarget(bytes, target);
    } finally {
      for (final x in extras.values) {
        x.dispose();
      }
    }
  });
}

// ───────────────────────── Inline Edit Bottom Panel (Tactile Buttons) ─────────────────────────

class InlineEditBottomPanel extends StatelessWidget {
  final EditTool tool;
  final ShapeKind shapeKind;
  final bool shapeFilled;
  final bool highlightStraight;
  final Color color;
  final Color highlightColor;
  final Color whiteoutColor;
  final double strokeW;
  final double highlightW;
  final double opacity;
  final AnnItem? selectedItem;
  final bool curPageHasEdits;
  final ValueChanged<EditTool> onSelectTool;
  final ValueChanged<ShapeKind> onShapeKind;
  final ValueChanged<bool> onShapeFilled;
  final ValueChanged<bool> onHighlightStraight;
  final ValueChanged<Color> onColor;
  final ValueChanged<Color> onHighlightColor;
  final ValueChanged<Color> onWhiteoutColor;
  final ValueChanged<double> onStrokeW;
  final ValueChanged<double> onHighlightW;
  final ValueChanged<double> onOpacity;
  final VoidCallback onSignTap;
  final VoidCallback onStampTap;
  final VoidCallback onClearPage;
  final VoidCallback onEditSelectedText;
  final ValueChanged<double> onScaleSelected;
  final ValueChanged<Color> onColorSelected;
  final VoidCallback onDuplicateSelected;
  final VoidCallback onDeleteSelected;

  const InlineEditBottomPanel({
    super.key,
    required this.tool,
    required this.shapeKind,
    required this.shapeFilled,
    required this.highlightStraight,
    required this.color,
    required this.highlightColor,
    required this.whiteoutColor,
    required this.strokeW,
    required this.highlightW,
    required this.opacity,
    required this.selectedItem,
    required this.curPageHasEdits,
    required this.onSelectTool,
    required this.onShapeKind,
    required this.onShapeFilled,
    required this.onHighlightStraight,
    required this.onColor,
    required this.onHighlightColor,
    required this.onWhiteoutColor,
    required this.onStrokeW,
    required this.onHighlightW,
    required this.onOpacity,
    required this.onSignTap,
    required this.onStampTap,
    required this.onClearPage,
    required this.onEditSelectedText,
    required this.onScaleSelected,
    required this.onColorSelected,
    required this.onDuplicateSelected,
    required this.onDeleteSelected,
  });

  Widget _tactileToolBtn(BuildContext context, EditTool tl, IconData icon, String label, {VoidCallback? onTap, Color? dangerColor}) {
    final active = tool == tl && dangerColor == null;
    final cs = Theme.of(context).colorScheme;
    final fg = dangerColor ?? (active ? Colors.white : cs.onSurface);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: active ? Colors.blue : cs.surface,
        elevation: active ? 2 : 0.5,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap ?? () => onSelectTool(tl),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: dangerColor ?? (active ? Colors.blue.shade700 : cs.outlineVariant),
                width: active ? 1.8 : 1.1,
              ),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 19, color: fg),
              const SizedBox(height: 1),
              Text(label, style: TextStyle(fontSize: 10.5, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildContextBar(BuildContext context) {
    final sel = selectedItem;
    if (tool == EditTool.select && sel != null) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          if (sel.type == AnnType.text || sel.type == AnnType.stamp)
            FilledButton.tonalIcon(
              icon: const Icon(Icons.edit, size: 16),
              label: Text(tr('تعديل', 'Edit')),
              onPressed: onEditSelectedText,
            ),
          if (sel.type == AnnType.text || sel.type == AnnType.stamp || sel.type == AnnType.sign) ...[
            IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => onScaleSelected(-0.15)),
            Text('${(sel.scale * 100).round()}%'),
            IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => onScaleSelected(0.15)),
          ],
          for (final c in editPalette.take(7))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => onColorSelected(c),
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
          IconButton(tooltip: tr('تكرار', 'Duplicate'), icon: const Icon(Icons.copy), onPressed: onDuplicateSelected),
          IconButton(tooltip: tr('حذف', 'Delete'), icon: const Icon(Icons.delete, color: Colors.red), onPressed: onDeleteSelected),
        ]),
      );
    }
    if (tool == EditTool.highlight) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          for (final c in [const Color(0xFFFDD835), const Color(0xFF66BB6A), const Color(0xFF42A5F5), const Color(0xFFEC407A), const Color(0xFFFFA726)])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => onHighlightColor(c),
                child: CircleAvatar(radius: 12, backgroundColor: c, child: highlightColor == c ? const Icon(Icons.check, size: 14, color: Colors.black) : null),
              ),
            ),
          const SizedBox(width: 8),
          FilterChip(label: Text(tr('خط مستقيم', 'Straight')), selected: highlightStraight, onSelected: onHighlightStraight),
          SizedBox(width: 100, child: Slider(min: 0.012, max: 0.06, value: highlightW, onChanged: onHighlightW)),
        ]),
      );
    }
    if (tool == EditTool.whiteout) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          Text('${tr('لون التغطية', 'Cover color')}: '),
          for (final c in [Colors.white, const Color(0xFFFFF8E1), const Color(0xFFEEEEEE), Colors.black])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: GestureDetector(
                onTap: () => onWhiteoutColor(c),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: whiteoutColor == c ? Colors.blue : Colors.grey, width: whiteoutColor == c ? 3 : 1),
                  ),
                ),
              ),
            ),
        ]),
      );
    }
    if (tool == EditTool.shape) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          for (final sk in [
            (ShapeKind.rect, Icons.crop_square, tr('مربع', 'Rect')),
            (ShapeKind.oval, Icons.circle_outlined, tr('دائرة', 'Oval')),
            (ShapeKind.line, Icons.horizontal_rule, tr('خط', 'Line')),
            (ShapeKind.arrow, Icons.arrow_forward, tr('سهم', 'Arrow')),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ChoiceChip(avatar: Icon(sk.$2, size: 16), label: Text(sk.$3), selected: shapeKind == sk.$1, onSelected: (_) => onShapeKind(sk.$1)),
            ),
          if (shapeKind == ShapeKind.rect || shapeKind == ShapeKind.oval)
            FilterChip(label: Text(tr('معبأ', 'Filled')), selected: shapeFilled, onSelected: onShapeFilled),
          const SizedBox(width: 6),
          for (final c in editPalette.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => onColor(c),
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
    if (tool == EditTool.pen) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          for (final c in editPalette)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              child: GestureDetector(
                onTap: () => onColor(c),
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
          SizedBox(width: 85, child: Slider(min: 0.002, max: 0.02, value: strokeW, onChanged: onStrokeW)),
          const Icon(Icons.opacity, size: 16),
          SizedBox(width: 75, child: Slider(min: 0.2, max: 1.0, value: opacity, onChanged: onOpacity)),
        ]),
      );
    }
    return const SizedBox(height: 4);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _buildContextBar(context),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
            child: Row(children: [
              _tactileToolBtn(context, EditTool.pan, Icons.pan_tool, tr('تصفح', 'Scroll')),
              _tactileToolBtn(context, EditTool.select, Icons.touch_app, tr('تحديد', 'Select')),
              _tactileToolBtn(context, EditTool.text, Icons.text_fields, tr('نص', 'Text')),
              _tactileToolBtn(context, EditTool.pen, Icons.edit, tr('قلم', 'Pen')),
              _tactileToolBtn(context, EditTool.highlight, Icons.highlight, tr('تظليل', 'Highlight')),
              _tactileToolBtn(context, EditTool.whiteout, Icons.cleaning_services_outlined, tr('تغطية', 'Cover')),
              _tactileToolBtn(context, EditTool.eraser, Icons.auto_fix_normal, tr('ممحاة', 'Eraser')),
              _tactileToolBtn(context, EditTool.shape, Icons.category, tr('أشكال', 'Shapes')),
              _tactileToolBtn(context, EditTool.sign, Icons.gesture, tr('توقيع', 'Sign'), onTap: onSignTap),
              _tactileToolBtn(context, EditTool.stamp, Icons.verified, tr('ختم', 'Stamp'), onTap: onStampTap),
              if (curPageHasEdits)
                _tactileToolBtn(
                  context,
                  EditTool.eraser,
                  Icons.delete_sweep,
                  tr('مسح الصفحة', 'Clear'),
                  onTap: onClearPage,
                  dangerColor: Colors.red,
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ───────────────────────── OrganizeScreen (Upfront Target + Real Buttons + Undo/Redo) ─────────────────────────

class _OrgPage {
  final int? origIndex;
  final PdfDocument? extDoc;
  final String label;
  int rot;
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
  final bool forcedViewOnly;
  const OrganizeScreen(this.path, {this.forcedViewOnly = false, super.key});
  @override
  State<OrganizeScreen> createState() => _OrganizeScreenState();
}

class _OrganizeScreenState extends State<OrganizeScreen> {
  PdfDocument? doc;
  PdfSaveTarget? _target;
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
      if (!mounted) {
        d.dispose();
        return;
      }
      final dest = await preparePdfEditSession(
        context,
        widget.path,
        'organized',
        doc: d,
        forcedViewOnly: widget.forcedViewOnly,
      );
      if (dest == null) {
        d.dispose();
        if (mounted) Navigator.pop(context);
        return;
      }
      setState(() {
        doc = d;
        _target = dest;
        items = [for (var i = 0; i < d.pages.length; i++) _OrgPage(origIndex: i, label: '${t('page')} ${i + 1}')];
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
    final dest = _target;
    if (d == null || dest == null || items.isEmpty) return;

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
          title: Row(children: [
            const ToolThumb(ThumbKind.organize, size: 32),
            const SizedBox(width: 8),
            Expanded(child: Text(p.basename(widget.path), overflow: TextOverflow.ellipsis)),
          ]),
        ),
        body: d == null
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(children: [
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.undo, size: 18),
                      label: Text(tr('تراجع', 'Undo')),
                      onPressed: _undo.isEmpty ? null : _doUndo,
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.redo, size: 18),
                      label: Text(tr('إعادة', 'Redo')),
                      onPressed: _redo.isEmpty ? null : _doRedo,
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.note_add, size: 18),
                      label: Text(tr('+ بيضاء', '+ Blank')),
                      onPressed: _addBlankPage,
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.add_photo_alternate, size: 18),
                      label: Text(tr('+ صورة', '+ Image')),
                      onPressed: _insertImages,
                    ),
                    const SizedBox(width: 6),
                    FilledButton.icon(
                      icon: const Icon(Icons.save, size: 18),
                      label: Text(tr('حفظ', 'Save')),
                      onPressed: items.isEmpty ? null : _save,
                    ),
                  ]),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ReorderableListView.builder(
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
                              width: 58,
                              height: 76,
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
                            IconButton(tooltip: tr('تدوير يسار', 'Rotate left'), icon: const Icon(Icons.rotate_left), onPressed: () { _pushUndo(); setState(() => it.rot = (it.rot + 3) % 4); }),
                            IconButton(tooltip: tr('تدوير يمين', 'Rotate right'), icon: const Icon(Icons.rotate_right), onPressed: () { _pushUndo(); setState(() => it.rot = (it.rot + 1) % 4); }),
                            IconButton(tooltip: tr('تكرار', 'Duplicate'), icon: const Icon(Icons.copy), onPressed: () { _pushUndo(); setState(() => items.insert(i + 1, it.clone())); }),
                            IconButton(
                              tooltip: tr('حذف', 'Delete'),
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: items.length <= 1
                                  ? null
                                  : () async {
                                      final ok = await confirmCmd(
                                        context,
                                        title: tr('حذف الصفحة', 'Delete page'),
                                        desc: tr('هل تريد حذف "${it.label}"؟ يمكنك التراجع بعد ذلك.', 'Delete "${it.label}"? (undoable)'),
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
              ]),
      ),
    );
  }
}
