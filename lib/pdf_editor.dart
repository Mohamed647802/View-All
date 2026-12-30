import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'core.dart';
import 'pdf_convert.dart';
import 'pdf_pro_tools.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'tool_thumbs.dart';

// ───────────────────────── Annotation Model & Painting ─────────────────────────

enum AnnType { pen, highlight, underline, strikeout, redact, whiteout, text, rect, oval, line, arrow, sign, stamp, image, note }

enum EditTool { pan, select, text, pen, highlight, underline, strikeout, redact, note, addImg, addPage, whiteout, eraser, shape, sign, stamp }

enum ShapeKind { rect, oval, line, arrow }

class NoteStroke {
  final List<Offset> pts; // normalized 0..1 inside note drawing canvas
  final List<double>? pressures;
  final Color color;
  final double width; // fraction of canvas width
  NoteStroke({required this.pts, this.pressures, required this.color, required this.width});
  NoteStroke clone() => NoteStroke(
        pts: List<Offset>.from(pts),
        pressures: pressures == null ? null : List<double>.from(pressures!),
        color: color,
        width: width,
      );
}

class PdfNoteData {
  String title;
  String text;
  Color cardColor;
  List<String> imagePaths;
  List<NoteStroke> strokes;
  bool expandedOnPage;

  PdfNoteData({
    this.title = '',
    this.text = '',
    this.cardColor = const Color(0xFFFFF59D),
    List<String>? imagePaths,
    List<NoteStroke>? strokes,
    this.expandedOnPage = true,
  })  : imagePaths = imagePaths ?? [],
        strokes = strokes ?? [];

  PdfNoteData clone() => PdfNoteData(
        title: title,
        text: text,
        cardColor: cardColor,
        imagePaths: List<String>.from(imagePaths),
        strokes: strokes.map((s) => s.clone()).toList(),
        expandedOnPage: expandedOnPage,
      );
}

/// Decoded ui.Image cache for PDF image annotations and note embedded images.
class AnnImageCache {
  static final _cache = <String, ui.Image>{};
  static final _loading = <String, Future<ui.Image?>>{};

  static ui.Image? getSync(String path) => _cache[path];

  static Future<ui.Image?> load(String path, {VoidCallback? onLoaded}) {
    if (_cache.containsKey(path)) return Future.value(_cache[path]);
    final pending = _loading[path];
    if (pending != null) {
      if (onLoaded != null) pending.then((im) { if (im != null) onLoaded(); });
      return pending;
    }
    final fut = () async {
      try {
        final f = File(path);
        if (!await f.exists()) return null;
        final raw = await f.readAsBytes();
        final codec = await ui.instantiateImageCodec(raw, targetWidth: 1200);
        final frame = await codec.getNextFrame();
        codec.dispose();
        _cache[path] = frame.image;
        onLoaded?.call();
        return frame.image;
      } catch (_) {
        return null;
      } finally {
        _loading.remove(path);
      }
    }();
    _loading[path] = fut;
    return fut;
  }

  static Future<void> preloadForItems(Iterable<AnnItem> items) async {
    final paths = <String>{};
    for (final it in items) {
      if (it.imagePath != null && it.imagePath!.isNotEmpty) paths.add(it.imagePath!);
      if (it.note != null) {
        for (final np in it.note!.imagePaths) {
          if (np.isNotEmpty) paths.add(np);
        }
      }
    }
    for (final pth in paths) {
      await load(pth);
    }
  }
}

const kPdfFonts = <(String, String)>[
  ('Tajawal', 'تجوال'),
  ('Cairo', 'القاهرة'),
  ('Amiri', 'الأميري'),
  ('Almarai', 'المراعي'),
  ('Changa', 'شانجا'),
  ('ReemKufi', 'ريم كوفي'),
  ('ArefRuqaa', 'عارف رقعة'),
  ('IBMPlexSansArabic', 'IBM بلكس'),
  ('serif', 'Serif'),
  ('monospace', 'Mono'),
];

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
  final List<double>? pressures;
  final List<Rect>? quads; // normalized 0..1 top-left text-line rects
  Color color;
  Color? bgColor;
  double strokeW; // fraction of page width
  double opacity;
  String? text;
  String fontFamily;
  double fontSize; // fraction of page width
  bool bold;
  bool italic;
  bool underline;
  bool filled;
  TextAlign align;
  Offset pos; // normalized 0..1 center for text/stamp/sign/image/note
  double scale;
  List<List<Offset>>? sig;
  String? imagePath;
  double imgAspect; // width / height
  int quarterTurns;
  double borderRadius; // fraction of box width
  bool hasBorder;
  PdfNoteData? note;

  AnnItem({
    required this.id,
    required this.type,
    List<Offset>? pts,
    this.pressures,
    this.quads,
    required this.color,
    this.bgColor,
    this.strokeW = 0.004,
    this.opacity = 1.0,
    this.text,
    this.fontFamily = 'Tajawal',
    this.fontSize = 0.032,
    this.bold = true,
    this.italic = false,
    this.underline = false,
    this.filled = false,
    this.align = TextAlign.right,
    this.pos = const Offset(0.5, 0.5),
    this.scale = 1.0,
    this.sig,
    this.imagePath,
    this.imgAspect = 1.0,
    this.quarterTurns = 0,
    this.borderRadius = 0.0,
    this.hasBorder = false,
    this.note,
  }) : pts = pts ?? [];

  AnnItem clone() => AnnItem(
        id: id,
        type: type,
        pts: List<Offset>.from(pts),
        pressures: pressures == null ? null : List<double>.from(pressures!),
        quads: quads == null ? null : List<Rect>.from(quads!),
        color: color,
        bgColor: bgColor,
        strokeW: strokeW,
        opacity: opacity,
        text: text,
        fontFamily: fontFamily,
        fontSize: fontSize,
        bold: bold,
        italic: italic,
        underline: underline,
        filled: filled,
        align: align,
        pos: pos,
        scale: scale,
        sig: sig?.map((st) => List<Offset>.from(st)).toList(),
        imagePath: imagePath,
        imgAspect: imgAspect,
        quarterTurns: quarterTurns,
        borderRadius: borderRadius,
        hasBorder: hasBorder,
        note: note?.clone(),
      );
}

int _annCounter = 1;
int nextAnnId() => _annCounter++;
void ensureNextAnnIdAbove(int id) {
  if (id >= _annCounter) _annCounter = id + 1;
}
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
        fontFamily: it.fontFamily,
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

Rect _computeImageRect(AnnItem it, Size s) {
  final rawAspect = it.imgAspect <= 0 ? 1.0 : it.imgAspect;
  final effAspect = it.quarterTurns.isOdd ? (1.0 / rawAspect) : rawAspect;
  final bw = (0.34 * it.scale * s.width).clamp(24.0, s.width * 0.96);
  final bh = (bw / effAspect).clamp(24.0, s.height * 0.96);
  return Rect.fromCenter(
    center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
    width: bw,
    height: bh,
  );
}

Rect _computeNoteRect(AnnItem it, Size s) {
  final note = it.note;
  if (note == null || !note.expandedOnPage) {
    final sz = (0.095 * it.scale * s.width).clamp(32.0, 96.0);
    return Rect.fromCenter(
      center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
      width: sz,
      height: sz,
    );
  }
  final bw = (0.44 * it.scale * s.width).clamp(110.0, s.width * 0.88);
  double bh = bw * 0.20; // header
  if (note.text.trim().isNotEmpty) {
    final tp = TextPainter(
      text: TextSpan(
        text: note.text,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: (bw * 0.068).clamp(8.5, 22.0),
          fontWeight: FontWeight.w700,
          height: 1.25,
        ),
      ),
      textDirection: _isRtlText(note.text) ? TextDirection.rtl : TextDirection.ltr,
      maxLines: 5,
      ellipsis: '…',
    )..layout(maxWidth: bw - 16);
    bh += tp.height + 10;
  }
  if (note.imagePaths.isNotEmpty) bh += bw * 0.30;
  if (note.strokes.isNotEmpty) bh += bw * 0.34;
  bh = bh.clamp(bw * 0.38, s.height * 0.72);
  return Rect.fromCenter(
    center: Offset(it.pos.dx * s.width, it.pos.dy * s.height),
    width: bw,
    height: bh,
  );
}

Rect _computeItemBounds(AnnItem it, Size s) {
  switch (it.type) {
    case AnnType.text:
    case AnnType.stamp:
      return _computeTextRect(it, s);
    case AnnType.image:
      return _computeImageRect(it, s);
    case AnnType.note:
      return _computeNoteRect(it, s);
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
    case AnnType.underline:
    case AnnType.strikeout:
    case AnnType.redact:
      if (it.quads != null && it.quads!.isNotEmpty) {
        var r = Rect.fromLTRB(
          it.quads!.first.left * s.width,
          it.quads!.first.top * s.height,
          it.quads!.first.right * s.width,
          it.quads!.first.bottom * s.height,
        );
        for (final q in it.quads!.skip(1)) {
          r = r.expandToInclude(Rect.fromLTRB(q.left * s.width, q.top * s.height, q.right * s.width, q.bottom * s.height));
        }
        return r;
      }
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

void _paintImageIntoRect(Canvas cv, ui.Image im, Rect dst) {
  final src = Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble());
  cv.drawImageRect(im, src, dst, Paint()..filterQuality = FilterQuality.medium);
}

void paintAnnotations(
  Canvas cv,
  Size s,
  List<AnnItem> items, {
  int? selectedId,
  VoidCallback? onAsyncAssetLoaded,
  bool skipNativeTextMarkups = false,
}) {
  for (final it in items) {
    final hasQuads = it.quads != null && it.quads!.isNotEmpty;
    if (skipNativeTextMarkups &&
        hasQuads &&
        (it.type == AnnType.highlight || it.type == AnnType.underline || it.type == AnnType.strikeout)) {
      continue;
    }
    final c = it.color.withValues(alpha: (it.color.a * it.opacity).clamp(0.0, 1.0));
    final sw = math.max(1.0, it.strokeW * s.width);
    switch (it.type) {
      case AnnType.pen:
      case AnnType.highlight:
        if (it.type == AnnType.highlight && hasQuads) {
          final pFill = Paint()..color = it.color.withValues(alpha: (0.36 * it.opacity).clamp(0.08, 0.75));
          for (final q in it.quads!) {
            cv.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTRB(q.left * s.width, q.top * s.height, q.right * s.width, q.bottom * s.height),
                const Radius.circular(2),
              ),
              pFill,
            );
          }
          break;
        }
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
          final pr = (it.type == AnnType.pen && it.pressures != null && it.pressures!.isNotEmpty)
              ? it.pressures!.first.clamp(0.4, 2.2)
              : 1.0;
          cv.drawCircle(
            Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height),
            (sw * pr) / 2,
            paint..style = PaintingStyle.fill,
          );
        } else if (it.type == AnnType.pen &&
            it.pressures != null &&
            it.pressures!.length == it.pts.length) {
          for (var i = 1; i < it.pts.length; i++) {
            final p0 = Offset(it.pts[i - 1].dx * s.width, it.pts[i - 1].dy * s.height);
            final p1 = Offset(it.pts[i].dx * s.width, it.pts[i].dy * s.height);
            final pr = ((it.pressures![i - 1] + it.pressures![i]) * 0.5).clamp(0.4, 2.2);
            cv.drawLine(
              p0,
              p1,
              Paint()
                ..color = c
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeJoin = StrokeJoin.round
                ..strokeWidth = (sw * pr).clamp(1.0, sw * 2.4),
            );
          }
        } else {
          final path = Path()..moveTo(it.pts.first.dx * s.width, it.pts.first.dy * s.height);
          for (final q in it.pts.skip(1)) {
            path.lineTo(q.dx * s.width, q.dy * s.height);
          }
          cv.drawPath(path, paint);
        }
      case AnnType.underline:
      case AnnType.strikeout:
        final linePaint = Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.8, sw * 0.9);
        final rects = hasQuads
            ? it.quads!.map((q) => Rect.fromLTRB(q.left * s.width, q.top * s.height, q.right * s.width, q.bottom * s.height))
            : (it.pts.length >= 2
                ? [Rect.fromPoints(Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height), Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height))]
                : const <Rect>[]);
        for (final r in rects) {
          final y = it.type == AnnType.underline ? r.bottom : (r.top + r.bottom) * 0.5;
          cv.drawLine(Offset(r.left, y), Offset(r.right, y), linePaint);
        }
      case AnnType.redact:
        final rects = hasQuads
            ? it.quads!.map((q) => Rect.fromLTRB(q.left * s.width, q.top * s.height, q.right * s.width, q.bottom * s.height))
            : (it.pts.length >= 2
                ? [Rect.fromPoints(Offset(it.pts.first.dx * s.width, it.pts.first.dy * s.height), Offset(it.pts.last.dx * s.width, it.pts.last.dy * s.height))]
                : const <Rect>[]);
        for (final r in rects) {
          cv.drawRect(r, Paint()..color = Colors.black.withValues(alpha: 0.78));
          cv.drawRect(r, Paint()..color = Colors.redAccent..style = PaintingStyle.stroke..strokeWidth = 1.8);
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
              fontFamily: it.fontFamily,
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
      case AnnType.image:
        final pth = it.imagePath;
        if (pth == null || pth.isEmpty) break;
        final rect = _computeImageRect(it, s);
        final rad = Radius.circular((rect.width * it.borderRadius).clamp(0.0, rect.shortestSide / 2));
        final rr = RRect.fromRectAndRadius(rect, rad);
        final im = AnnImageCache.getSync(pth);
        cv.save();
        if (it.opacity < 0.999) {
          cv.saveLayer(rect.inflate(4), Paint()..color = Color.fromRGBO(255, 255, 255, it.opacity.clamp(0.05, 1.0)));
        }
        cv.clipRRect(rr);
        if (im != null) {
          cv.translate(rect.center.dx, rect.center.dy);
          cv.rotate(it.quarterTurns * (math.pi / 2));
          final dw = it.quarterTurns.isOdd ? rect.height : rect.width;
          final dh = it.quarterTurns.isOdd ? rect.width : rect.height;
          _paintImageIntoRect(cv, im, Rect.fromCenter(center: Offset.zero, width: dw, height: dh));
        } else {
          cv.drawRect(rect, Paint()..color = Colors.grey.withValues(alpha: 0.25));
          AnnImageCache.load(pth, onLoaded: onAsyncAssetLoaded);
        }
        if (it.opacity < 0.999) cv.restore();
        cv.restore();
        if (it.hasBorder) {
          cv.drawRRect(
            rr,
            Paint()
              ..color = c
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.5, it.strokeW * s.width),
          );
        }
      case AnnType.note:
        final note = it.note;
        if (note == null) break;
        final rect = _computeNoteRect(it, s);
        final isDarkCard = note.cardColor.computeLuminance() < 0.35;
        final fg = isDarkCard ? Colors.white : const Color(0xFF212121);
        final headerColor = Color.lerp(note.cardColor, isDarkCard ? Colors.black : Colors.orange.shade700, 0.22)!;
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide.clamp(24, 180) * 0.08));
        cv.drawRRect(rr.shift(const Offset(2, 3)), Paint()..color = Colors.black.withValues(alpha: 0.22));
        cv.drawRRect(rr, Paint()..color = note.cardColor.withValues(alpha: it.opacity.clamp(0.2, 1.0)));
        cv.drawRRect(
          rr,
          Paint()
            ..color = headerColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        if (!note.expandedOnPage) {
          // Compact sticky-note pin badge
          final tp = TextPainter(
            text: TextSpan(
              text: '📝',
              style: TextStyle(fontSize: rect.height * 0.44),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(cv, Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2 - rect.height * 0.06));
          final badgeParts = <String>[
            if (note.imagePaths.isNotEmpty) '🖼${note.imagePaths.length}',
            if (note.strokes.isNotEmpty) '✎',
          ];
          if (badgeParts.isNotEmpty) {
            final btp = TextPainter(
              text: TextSpan(
                text: badgeParts.join(' '),
                style: TextStyle(
                  fontFamily: 'Tajawal',
                  fontSize: (rect.height * 0.20).clamp(7.0, 13.0),
                  color: fg,
                  fontWeight: FontWeight.w800,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            btp.paint(cv, Offset(rect.center.dx - btp.width / 2, rect.bottom - btp.height - 2));
          }
          break;
        }
        // Expanded card mode
        final hdrH = (rect.width * 0.16).clamp(18.0, 42.0);
        cv.save();
        cv.clipRRect(rr);
        cv.drawRect(Rect.fromLTWH(rect.left, rect.top, rect.width, hdrH), Paint()..color = headerColor);
        final titleTxt = note.title.trim().isEmpty ? tr('ملاحظة', 'Note') : note.title.trim();
        final htp = TextPainter(
          text: TextSpan(
            text: titleTxt,
            style: TextStyle(
              fontFamily: 'Tajawal',
              fontSize: (hdrH * 0.48).clamp(8.5, 18.0),
              fontWeight: FontWeight.w900,
              color: fg,
            ),
          ),
          textDirection: _isRtlText(titleTxt) ? TextDirection.rtl : TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: rect.width - 14);
        htp.paint(cv, Offset(rect.right - htp.width - 7, rect.top + (hdrH - htp.height) / 2));

        var y = rect.top + hdrH + 5;
        if (note.text.trim().isNotEmpty) {
          final btp = TextPainter(
            text: TextSpan(
              text: note.text,
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: (rect.width * 0.068).clamp(8.5, 22.0),
                fontWeight: FontWeight.w700,
                color: fg,
                height: 1.25,
              ),
            ),
            textDirection: _isRtlText(note.text) ? TextDirection.rtl : TextDirection.ltr,
            maxLines: 5,
            ellipsis: '…',
          )..layout(maxWidth: rect.width - 16);
          btp.paint(cv, Offset(rect.left + 8, y));
          y += btp.height + 6;
        }
        if (note.imagePaths.isNotEmpty) {
          final imgH = (rect.width * 0.25).clamp(24.0, 90.0);
          final shown = note.imagePaths.take(3).toList();
          final gap = 4.0;
          final slotW = (rect.width - 16 - gap * (shown.length - 1)) / shown.length;
          for (var i = 0; i < shown.length; i++) {
            final slot = Rect.fromLTWH(rect.left + 8 + i * (slotW + gap), y, slotW, imgH);
            final im = AnnImageCache.getSync(shown[i]);
            final srr = RRect.fromRectAndRadius(slot, const Radius.circular(4));
            cv.save();
            cv.clipRRect(srr);
            if (im != null) {
              _paintImageIntoRect(cv, im, slot);
            } else {
              cv.drawRect(slot, Paint()..color = Colors.black.withValues(alpha: 0.1));
              AnnImageCache.load(shown[i], onLoaded: onAsyncAssetLoaded);
            }
            cv.restore();
          }
          y += imgH + 6;
        }
        if (note.strokes.isNotEmpty) {
          final drawH = (rect.bottom - y - 6).clamp(24.0, rect.width * 0.45);
          final drawRect = Rect.fromLTWH(rect.left + 8, y, rect.width - 16, drawH);
          cv.drawRRect(
            RRect.fromRectAndRadius(drawRect, const Radius.circular(4)),
            Paint()..color = (isDarkCard ? Colors.black : Colors.white).withValues(alpha: 0.55),
          );
          for (final st in note.strokes) {
            if (st.pts.isEmpty) continue;
            final sp = Paint()
              ..color = st.color
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = math.max(1.2, st.width * drawRect.width);
            if (st.pts.length == 1) {
              cv.drawCircle(
                Offset(drawRect.left + st.pts.first.dx * drawRect.width, drawRect.top + st.pts.first.dy * drawRect.height),
                sp.strokeWidth / 2,
                sp..style = PaintingStyle.fill,
              );
            } else {
              final path = Path()
                ..moveTo(drawRect.left + st.pts.first.dx * drawRect.width, drawRect.top + st.pts.first.dy * drawRect.height);
              for (final q in st.pts.skip(1)) {
                path.lineTo(drawRect.left + q.dx * drawRect.width, drawRect.top + q.dy * drawRect.height);
              }
              cv.drawPath(path, sp);
            }
          }
        }
        cv.restore();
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
      case AnnType.image:
      case AnnType.note:
      case AnnType.whiteout:
      case AnnType.rect:
      case AnnType.oval:
      case AnnType.redact:
        if (_computeItemBounds(it, s).inflate(12).contains(px)) return it;
      case AnnType.underline:
      case AnnType.strikeout:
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
        if (it.quads != null && it.quads!.isNotEmpty) {
          if (_computeItemBounds(it, s).inflate(10).contains(px)) return it;
          break;
        }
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
  var fontFam = existing?.fontFamily ?? 'Tajawal';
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
                fontFamily: fontFam,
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
            Text(tr('نوع الخط', 'Font family'), style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final f in kPdfFonts)
                  Padding(
                    padding: const EdgeInsets.only(right: 6, left: 2),
                    child: ChoiceChip(
                      label: Text(f.$2, style: TextStyle(fontFamily: f.$1, fontWeight: FontWeight.w700, fontSize: 13)),
                      selected: fontFam == f.$1,
                      onSelected: (_) => set(() => fontFam = f.$1),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Text(tr('حجم الخط', 'Font size')),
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
                    ..fontFamily = fontFam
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
                    fontFamily: fontFam,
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

/// Streams PDF annotations into [target] using `PdfDocumentSaving.saveTo` (64 KB chunks).
/// Disposes source/extra documents and awaits [releaseLiveViewerBeforeSwap] BEFORE
/// replacing `target.path` so live PDFium xref handles are never corrupted.
Future<SafeSaveResult?> commitPdfAnnotationsToFile({
  required String sourcePdfPath,
  String? password,
  required Map<int, List<AnnItem>> pagesItems,
  required PdfSaveTarget target,
  void Function(String status)? onStatus,
  Future<void> Function()? releaseLiveViewerBeforeSwap,
  bool clearExistingVectorLayer = false,
}) async {
  final edited = pagesItems.entries.where((e) => e.value.isNotEmpty).map((e) => e.key).toList()..sort();
  if (edited.isEmpty && !clearExistingVectorLayer) return null;

  if (AppState.vectorPdfSave.value || clearExistingVectorLayer) {
    final tempPngs = <File>[];
    try {
      final cache = await getTemporaryDirectory();
      final overlayPngPaths = <int, String>{};
      final textMarkups = <Map<String, dynamic>>[];
      final stickyNotes = <Map<String, dynamic>>[];

      final srcDoc = await PdfDocument.openFile(
        sourcePdfPath,
        passwordProvider: () async => password,
      );
      try {
        for (var idx = 0; idx < edited.length; idx++) {
          final i = edited[idx];
          if (i < 0 || i >= srcDoc.pages.length) continue;
          final items = pagesItems[i]!;
          onStatus?.call('${tr('حفظ متجهي', 'Vector save')} ${idx + 1}/${edited.length}');

          var needsOverlay = false;
          for (final it in items) {
            final hasQuads = it.quads != null && it.quads!.isNotEmpty;
            if (hasQuads &&
                (it.type == AnnType.highlight || it.type == AnnType.underline || it.type == AnnType.strikeout)) {
              textMarkups.add({
                'pageIndex': i,
                'subtype': switch (it.type) {
                  AnnType.underline => 'Underline',
                  AnnType.strikeout => 'StrikeOut',
                  _ => 'Highlight',
                },
                'color': it.color.toARGB32(),
                'opacity': it.type == AnnType.highlight ? (0.36 * it.opacity).clamp(0.1, 0.85) : it.opacity,
                'quads': it.quads!.map((q) => [q.left, q.top, q.right, q.bottom]).toList(),
              });
            } else if (it.type == AnnType.note && it.note != null) {
              stickyNotes.add({
                'pageIndex': i,
                'x': it.pos.dx,
                'y': it.pos.dy,
                'title': it.note!.title,
                'text': it.note!.text,
                'color': it.note!.cardColor.toARGB32(),
              });
              needsOverlay = true;
            } else {
              needsOverlay = true;
            }
          }

          if (needsOverlay) {
            await AnnImageCache.preloadForItems(items);
            final pg = srcDoc.pages[i];
            final sc = math.min(2.0, 1600 / math.max(pg.width, pg.height));
            final w = math.max(100, (pg.width * sc).round());
            final h = math.max(100, (pg.height * sc).round());
            final rec = ui.PictureRecorder();
            final cv = Canvas(rec);
            paintAnnotations(
              cv,
              Size(w.toDouble(), h.toDouble()),
              items,
              skipNativeTextMarkups: true,
            );
            final overlayImg = await rec.endRecording().toImage(w, h);
            final bd = await overlayImg.toByteData(format: ui.ImageByteFormat.png);
            overlayImg.dispose();
            if (bd != null) {
              final pf = File(p.join(cache.path, 'va_ov_${DateTime.now().microsecondsSinceEpoch}_$i.png'));
              await pf.writeAsBytes(bd.buffer.asUint8List(), flush: true);
              tempPngs.add(pf);
              overlayPngPaths[i] = pf.path;
            }
          }
        }
      } finally {
        srcDoc.dispose();
      }

      final layerJson = edited.isEmpty ? '' : PdfEditJournal.encodePagesJson(target.path, pagesItems);
      onStatus?.call(tr('جاري دمج الطبقة القابلة لإعادة التعديل...', 'Embedding editable vector layer...'));
      return await PdfProChannel.runStagingSave(
        srcPath: sourcePdfPath,
        target: target,
        releaseLiveViewerBeforeSwap: releaseLiveViewerBeforeSwap,
        action: (tmp) => PdfProChannel.saveVectorAnnotations(
          srcPath: sourcePdfPath,
          dstPath: tmp,
          password: password,
          layerJson: layerJson,
          overlayPngPaths: overlayPngPaths,
          textMarkups: textMarkups,
          stickyNotes: stickyNotes,
        ),
      );
    } catch (_) {
      // Fall through cleanly to streaming raster commit if native PDFBox encounters a malformed legacy PDF.
    } finally {
      for (final f in tempPngs) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
  }

  PdfDocument? srcDoc;
  final extras = <int, PdfDocument>{};
  try {
    srcDoc = await PdfDocument.openFile(
      sourcePdfPath,
      passwordProvider: () async => password,
    );
    for (var idx = 0; idx < edited.length; idx++) {
      final i = edited[idx];
      if (i < 0 || i >= srcDoc.pages.length) continue;
      onStatus?.call('${idx + 1}/${edited.length} (${t('page')} ${i + 1})');
      await AnnImageCache.preloadForItems(pagesItems[i]!);
      final pg = srcDoc.pages[i];
      final sc = math.min(2.2, 1800 / math.max(pg.width, pg.height));
      final im = await renderPage(pg, sc);
      if (im == null) continue;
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
    out.pages = [for (var i = 0; i < srcDoc.pages.length; i++) extras[i]?.pages.first ?? srcDoc.pages[i]];
    final est = await File(sourcePdfPath).length().catchError((_) => 0);
    return await streamSavePdfDocument(
      doc: out,
      target: target,
      estimatedBytes: est,
      onProgress: (b) => onStatus?.call('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
      beforeSwap: () async {
        for (final x in extras.values) {
          x.dispose();
        }
        extras.clear();
        srcDoc?.dispose();
        srcDoc = null;
        await releaseLiveViewerBeforeSwap?.call();
      },
    );
  } finally {
    for (final x in extras.values) {
      x.dispose();
    }
    srcDoc?.dispose();
  }
}

// ───────────────────────── Rich Note Editor Sheet (Text + Images + Pen) ─────────────────────────

class _NoteCanvasPainter extends CustomPainter {
  final List<NoteStroke> strokes;
  _NoteCanvasPainter(this.strokes);

  @override
  void paint(Canvas c, Size s) {
    for (final st in strokes) {
      if (st.pts.isEmpty) continue;
      final p = Paint()
        ..color = st.color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = math.max(1.5, st.width * s.width);
      if (st.pts.length == 1) {
        c.drawCircle(
          Offset(st.pts.first.dx * s.width, st.pts.first.dy * s.height),
          p.strokeWidth / 2,
          p..style = PaintingStyle.fill,
        );
      } else {
        final path = Path()..moveTo(st.pts.first.dx * s.width, st.pts.first.dy * s.height);
        for (final q in st.pts.skip(1)) {
          path.lineTo(q.dx * s.width, q.dy * s.height);
        }
        c.drawPath(path, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _NoteCanvasPainter o) => true;
}

const _noteCardColors = <Color>[
  Color(0xFFFFF59D),
  Color(0xFFC8E6C9),
  Color(0xFFBBDEFB),
  Color(0xFFF8BBD0),
  Color(0xFFFFFFFF),
  Color(0xFF263238),
];

Future<PdfNoteData?> showNoteEditorSheet(
  BuildContext context, {
  PdfNoteData? existing,
}) async {
  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final textCtrl = TextEditingController(text: existing?.text ?? '');
  var cardColor = existing?.cardColor ?? const Color(0xFFFFF59D);
  final images = List<String>.from(existing?.imagePaths ?? const []);
  final strokes = (existing?.strokes ?? const []).map((s) => s.clone()).toList();
  var expanded = existing?.expandedOnPage ?? true;
  var penColor = const Color(0xFFE53935);
  var penWidth = 0.010;
  var bigCanvas = false;

  final res = await showModalBottomSheet<PdfNoteData>(
    context: context,
    isScrollControlled: true,
    builder: (b) => StatefulBuilder(
      builder: (ctx, set) {
        final isDarkCard = cardColor.computeLuminance() < 0.35;
        final fg = isDarkCard ? Colors.white : Colors.black87;
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.88,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
                  child: Row(children: [
                    const ToolThumb(ThumbKind.note, size: 36),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        existing == null ? tr('ملاحظة جديدة', 'New note') : tr('تعديل الملاحظة', 'Edit note'),
                        style: const TextStyle(fontSize: 16.5),
                      ),
                    ),
                    TextButton(onPressed: () => Navigator.pop(b), child: Text(t('cancel'))),
                    FilledButton.icon(
                      icon: const Icon(Icons.check, size: 18),
                      label: Text(tr('حفظ', 'Save')),
                      onPressed: () {
                        if (titleCtrl.text.trim().isEmpty &&
                            textCtrl.text.trim().isEmpty &&
                            images.isEmpty &&
                            strokes.isEmpty) {
                          notifyCmd(ctx, tr('أضف نصاً أو صورة أو رسماً داخل الملاحظة', 'Add text, image, or drawing'),
                              icon: Icons.info_outline);
                          return;
                        }
                        Navigator.pop(
                          b,
                          PdfNoteData(
                            title: titleCtrl.text.trim(),
                            text: textCtrl.text,
                            cardColor: cardColor,
                            imagePaths: images,
                            strokes: strokes,
                            expandedOnPage: expanded,
                          ),
                        );
                      },
                    ),
                  ]),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      // Title + card colors + expanded mode
                      TextField(
                        controller: titleCtrl,
                        decoration: InputDecoration(
                          labelText: tr('عنوان الملاحظة (اختياري)', 'Note title (optional)'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          Text('${tr('لون البطاقة', 'Card')}: ', style: const TextStyle(fontSize: 12)),
                          for (final col in _noteCardColors)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: GestureDetector(
                                onTap: () => set(() => cardColor = col),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: col,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: cardColor == col ? Colors.blue : Colors.grey,
                                      width: cardColor == col ? 3 : 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          FilterChip(
                            label: Text(expanded ? tr('بطاقة كاملة', 'Card view') : tr('أيقونة دبوس', 'Pin icon'),
                                style: const TextStyle(fontSize: 11.5)),
                            selected: expanded,
                            onSelected: (v) => set(() => expanded = v),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 8),
                      // Text box
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.withValues(alpha: 0.45)),
                        ),
                        child: TextField(
                          controller: textCtrl,
                          minLines: 3,
                          maxLines: 7,
                          style: TextStyle(color: fg, fontSize: 14.5, fontWeight: FontWeight.w700),
                          decoration: InputDecoration(
                            hintText: tr('اكتب نص الملاحظة هنا...', 'Write your note here...'),
                            hintStyle: TextStyle(color: fg.withValues(alpha: 0.55)),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Embedded images section
                      Row(children: [
                        const Icon(Icons.image_outlined, size: 19, color: Colors.green),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text('${tr('صور داخل الملاحظة', 'Images in note')} (${images.length})',
                              style: const TextStyle(fontSize: 13.5)),
                        ),
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.add_photo_alternate, size: 17),
                          label: Text(tr('إضافة صور', 'Add images')),
                          onPressed: () async {
                            final picked = await Navigator.push<List<String>>(
                              ctx,
                              MaterialPageRoute(builder: (_) => const ImageGridPickerScreen(multi: true)),
                            );
                            if (picked != null && picked.isNotEmpty) {
                              for (final pth in picked) {
                                AnnImageCache.load(pth);
                                if (!images.contains(pth)) images.add(pth);
                              }
                              set(() {});
                            }
                          },
                        ),
                      ]),
                      if (images.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 92,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: images.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final pth = images[i];
                              return Stack(children: [
                                GestureDetector(
                                  onTap: () => showImagePreview(ctx, pth),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.file(
                                      File(pth),
                                      width: 92,
                                      height: 92,
                                      fit: BoxFit.cover,
                                      cacheWidth: 240,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 2,
                                  right: 2,
                                  child: InkWell(
                                    onTap: () => set(() => images.removeAt(i)),
                                    child: const CircleAvatar(
                                      radius: 11,
                                      backgroundColor: Colors.black87,
                                      child: Icon(Icons.close, size: 14, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ]);
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      // Pen drawing canvas inside note
                      Row(children: [
                        const Icon(Icons.draw_rounded, size: 19, color: Colors.red),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(tr('الكتابة بقلم داخل الملاحظة', 'Handwriting / drawing'),
                              style: const TextStyle(fontSize: 13.5)),
                        ),
                        IconButton(
                          tooltip: tr('تكبير اللوحة', 'Expand canvas'),
                          icon: Icon(bigCanvas ? Icons.unfold_less : Icons.unfold_more, size: 20),
                          onPressed: () => set(() => bigCanvas = !bigCanvas),
                        ),
                        IconButton(
                          tooltip: tr('تراجع عن آخر خط', 'Undo stroke'),
                          icon: const Icon(Icons.undo, size: 20),
                          onPressed: strokes.isEmpty ? null : () => set(strokes.removeLast),
                        ),
                        IconButton(
                          tooltip: tr('مسح الرسم', 'Clear drawing'),
                          icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                          onPressed: strokes.isEmpty ? null : () => set(strokes.clear),
                        ),
                      ]),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          for (final col in editPalette.take(8))
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: GestureDetector(
                                onTap: () => set(() => penColor = col),
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: col,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: penColor == col ? Colors.blue : Colors.grey,
                                      width: penColor == col ? 3 : 1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                          for (final pr in [
                            (tr('رفيع', 'S'), 0.006),
                            (tr('متوسط', 'M'), 0.012),
                            (tr('عريض', 'L'), 0.022),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(pr.$1, style: const TextStyle(fontSize: 11)),
                                selected: (penWidth - pr.$2).abs() < 0.003,
                                onSelected: (_) => set(() => penWidth = pr.$2),
                              ),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: bigCanvas ? 360 : 210,
                        decoration: BoxDecoration(
                          color: isDarkCard ? const Color(0xFF1A2226) : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.blueGrey.withValues(alpha: 0.6), width: 1.5),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: LayoutBuilder(
                            builder: (_, cs) => GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanStart: (d) => set(() => strokes.add(NoteStroke(
                                    pts: [
                                      Offset(
                                        (d.localPosition.dx / cs.maxWidth).clamp(0.0, 1.0),
                                        (d.localPosition.dy / cs.maxHeight).clamp(0.0, 1.0),
                                      ),
                                    ],
                                    color: penColor,
                                    width: penWidth,
                                  ))),
                              onPanUpdate: (d) => set(() {
                                if (strokes.isEmpty) return;
                                strokes.last.pts.add(Offset(
                                  (d.localPosition.dx / cs.maxWidth).clamp(0.0, 1.0),
                                  (d.localPosition.dy / cs.maxHeight).clamp(0.0, 1.0),
                                ));
                              }),
                              child: CustomPaint(
                                painter: _NoteCanvasPainter(strokes),
                                size: Size.infinite,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    ),
  );
  titleCtrl.dispose();
  textCtrl.dispose();
  return res;
}

// ───────────────────────── Add Image Settings Dialog ─────────────────────────

Future<AnnItem?> showAddImageSettingsDialog(
  BuildContext context, {
  AnnItem? existing,
  String? prePickedPath,
}) async {
  String? imgPath = existing?.imagePath ?? prePickedPath;
  if (imgPath == null || imgPath.isEmpty) {
    final picked = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => const ImageGridPickerScreen(multi: false)),
    );
    if (picked == null || picked.isEmpty || !context.mounted) return null;
    imgPath = picked.first;
  }

  final decoded = await AnnImageCache.load(imgPath);
  final aspect = (decoded != null && decoded.height > 0)
      ? (decoded.width / decoded.height)
      : (existing?.imgAspect ?? 1.0);
  if (!context.mounted) return null;

  var sizeScale = existing != null ? (existing.scale * 0.34).clamp(0.15, 0.95) : 0.45;
  var turns = existing?.quarterTurns ?? 0;
  var opacity = existing?.opacity ?? 1.0;
  var borderRadius = existing?.borderRadius ?? 0.0;
  var hasBorder = existing?.hasBorder ?? false;
  var borderColor = existing?.color ?? Colors.black;
  var placement = 'center'; // center | tr | tl | br | bl

  return showDialog<AnnItem>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Row(children: [
          const ToolThumb(ThumbKind.addImage, size: 36),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              existing == null ? tr('إعدادات إضافة الصورة', 'Add image settings') : tr('تعديل إعدادات الصورة', 'Edit image'),
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ]),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Live preview
            Center(
              child: Container(
                width: 190,
                height: 150,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.withValues(alpha: 0.35)),
                ),
                child: Center(
                  child: Opacity(
                    opacity: opacity.clamp(0.15, 1.0),
                    child: RotatedBox(
                      quarterTurns: turns,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(borderRadius * 80),
                          border: hasBorder ? Border.all(color: borderColor, width: 2.5) : null,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular((borderRadius * 80 - 2).clamp(0.0, 40.0)),
                          child: Image.file(
                            File(imgPath!),
                            fit: BoxFit.contain,
                            cacheWidth: 420,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Text(tr('الحجم بالصفحة', 'Size')),
              Expanded(
                child: Slider(min: 0.15, max: 0.95, value: sizeScale, onChanged: (v) => set(() => sizeScale = v)),
              ),
              Text('${(sizeScale * 100).round()}%'),
            ]),
            Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
              for (final pr in [
                (tr('صغير', 'S'), 0.25),
                (tr('متوسط', 'M'), 0.45),
                (tr('كبير', 'L'), 0.68),
                (tr('كامل', 'Full'), 0.90),
              ])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(pr.$1, style: const TextStyle(fontSize: 11.5)),
                  selected: (sizeScale - pr.$2).abs() < 0.04,
                  onSelected: (_) => set(() => sizeScale = pr.$2),
                ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Text(tr('التدوير', 'Rotate')),
              const Spacer(),
              OutlinedButton.icon(
                icon: const Icon(Icons.rotate_right, size: 18),
                label: Text('${turns * 90}°'),
                onPressed: () => set(() => turns = (turns + 1) % 4),
              ),
            ]),
            Row(children: [
              Text(tr('الشفافية', 'Opacity')),
              Expanded(
                child: Slider(min: 0.2, max: 1.0, value: opacity, onChanged: (v) => set(() => opacity = v)),
              ),
              Text('${(opacity * 100).round()}%'),
            ]),
            Text(tr('الحواف الدائرية', 'Corners'), style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final r in [
                (tr('حادة', 'Sharp'), 0.0),
                (tr('خفيفة', 'Soft'), 0.08),
                (tr('كبيرة', 'Round'), 0.18),
              ])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(r.$1, style: const TextStyle(fontSize: 11.5)),
                  selected: (borderRadius - r.$2).abs() < 0.02,
                  onSelected: (_) => set(() => borderRadius = r.$2),
                ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('إطار حول الصورة', 'Border frame'), style: const TextStyle(fontSize: 13.5)),
              value: hasBorder,
              onChanged: (v) => set(() => hasBorder = v),
            ),
            if (hasBorder)
              Wrap(spacing: 6, children: [
                for (final col in editPalette.take(7))
                  GestureDetector(
                    onTap: () => set(() => borderColor = col),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: col,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: borderColor == col ? Colors.blue : Colors.grey,
                          width: borderColor == col ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
              ]),
            if (existing == null) ...[
              const SizedBox(height: 10),
              Text(tr('مكان الإدراج بالصفحة', 'Placement'), style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final pl in [
                  ('center', tr('الوسط', 'Center')),
                  ('tr', tr('أعلى يمين', 'Top-Right')),
                  ('tl', tr('أعلى يسار', 'Top-Left')),
                  ('br', tr('أسفل يمين', 'Bottom-Right')),
                  ('bl', tr('أسفل يسار', 'Bottom-Left')),
                ])
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(pl.$2, style: const TextStyle(fontSize: 11)),
                    selected: placement == pl.$1,
                    onSelected: (_) => set(() => placement = pl.$1),
                  ),
              ]),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(existing == null ? tr('إدراج الصورة', 'Insert') : tr('تطبيق', 'Apply')),
            onPressed: () {
              final pos = existing?.pos ??
                  switch (placement) {
                    'tr' => const Offset(0.75, 0.22),
                    'tl' => const Offset(0.25, 0.22),
                    'br' => const Offset(0.75, 0.78),
                    'bl' => const Offset(0.25, 0.78),
                    _ => const Offset(0.5, 0.5),
                  };
              final next = existing != null ? existing.clone() : AnnItem(id: nextAnnId(), type: AnnType.image, color: borderColor);
              next
                ..imagePath = imgPath
                ..imgAspect = aspect
                ..scale = (sizeScale / 0.34).clamp(0.4, 3.0)
                ..quarterTurns = turns
                ..opacity = opacity
                ..borderRadius = borderRadius
                ..hasBorder = hasBorder
                ..color = borderColor
                ..strokeW = 0.006
                ..pos = pos;
              Navigator.pop(dc, next);
            },
          ),
        ],
      ),
    ),
  );
}

// ───────────────────────── Inline Edit Bottom Panel (Tactile + Reorderable) ─────────────────────────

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
  final BarDock dock;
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
  final VoidCallback onNewSignature;
  final ValueChanged<Color> onSigColor;
  final VoidCallback onStampTap;
  final void Function(String text, Color color) onStampPreset;
  final VoidCallback onCustomStamp;
  final VoidCallback onAddImageTap;
  final VoidCallback onAddPageTap;
  final VoidCallback onPlaceNoteCenter;
  final VoidCallback onEditSelectedNoteOrImage;
  final VoidCallback onRotateSelectedImage;
  final VoidCallback onChangeDock;
  final VoidCallback onClearPage;
  final VoidCallback onEditSelectedText;
  final ValueChanged<String> onFontSelected;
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
    this.dock = BarDock.bottom,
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
    required this.onNewSignature,
    required this.onSigColor,
    required this.onStampTap,
    required this.onStampPreset,
    required this.onCustomStamp,
    required this.onAddImageTap,
    required this.onAddPageTap,
    required this.onPlaceNoteCenter,
    required this.onEditSelectedNoteOrImage,
    required this.onRotateSelectedImage,
    required this.onChangeDock,
    required this.onClearPage,
    required this.onEditSelectedText,
    required this.onFontSelected,
    required this.onScaleSelected,
    required this.onColorSelected,
    required this.onDuplicateSelected,
    required this.onDeleteSelected,
  });

  static EditTool _toolFromId(String id) => switch (id) {
        'select' => EditTool.select,
        'text' => EditTool.text,
        'pen' => EditTool.pen,
        'highlight' => EditTool.highlight,
        'underline' => EditTool.underline,
        'strikeout' => EditTool.strikeout,
        'redact' => EditTool.redact,
        'note' => EditTool.note,
        'add_img' => EditTool.addImg,
        'add_page' => EditTool.addPage,
        'whiteout' => EditTool.whiteout,
        'eraser' => EditTool.eraser,
        'shape' => EditTool.shape,
        'sign' => EditTool.sign,
        'stamp' => EditTool.stamp,
        _ => EditTool.pan,
      };

  static (IconData, String) _toolMeta(String id) => switch (id) {
        'pan' => (Icons.pan_tool, tr('تصفح', 'Scroll')),
        'select' => (Icons.touch_app, tr('تحديد', 'Select')),
        'text' => (Icons.text_fields, tr('نص', 'Text')),
        'pen' => (Icons.edit, tr('قلم', 'Pen')),
        'highlight' => (Icons.highlight, tr('تظليل', 'Highlight')),
        'underline' => (Icons.format_underlined, tr('تسطير', 'Underline')),
        'strikeout' => (Icons.strikethrough_s, tr('شطب', 'Strikeout')),
        'redact' => (Icons.security_rounded, tr('طمس أمني', 'Redact')),
        'note' => (Icons.sticky_note_2_rounded, tr('ملاحظة', 'Note')),
        'add_img' => (Icons.add_photo_alternate_rounded, tr('صورة', 'Image')),
        'add_page' => (Icons.note_add_rounded, tr('صفحة', 'Page')),
        'whiteout' => (Icons.cleaning_services_outlined, tr('تغطية', 'Cover')),
        'eraser' => (Icons.auto_fix_normal, tr('ممحاة', 'Eraser')),
        'shape' => (Icons.category, tr('أشكال', 'Shapes')),
        'sign' => (Icons.gesture, tr('توقيع', 'Sign')),
        'stamp' => (Icons.verified, tr('ختم', 'Stamp')),
        _ => (Icons.pan_tool, tr('تصفح', 'Scroll')),
      };

  void _handleToolTap(EditTool tl) {
    if (tl == EditTool.addImg) {
      onAddImageTap();
      return;
    }
    if (tl == EditTool.addPage) {
      onAddPageTap();
      return;
    }
    if (tool == tl && tl != EditTool.pan) {
      onSelectTool(EditTool.pan);
      return;
    }
    if (tl == EditTool.sign) {
      onSignTap();
      return;
    }
    if (tl == EditTool.stamp) {
      onStampTap();
      return;
    }
    onSelectTool(tl);
  }

  Widget _tactileToolBtn(
    BuildContext context,
    EditTool tl,
    IconData icon,
    String label, {
    Key? key,
    VoidCallback? onTap,
    Color? dangerColor,
    bool vertical = false,
  }) {
    final active = tool == tl && dangerColor == null && tl != EditTool.addImg && tl != EditTool.addPage;
    final cs = Theme.of(context).colorScheme;
    final fg = dangerColor ?? (active ? Colors.white : cs.onSurface);
    return Padding(
      key: key,
      padding: vertical
          ? const EdgeInsets.symmetric(vertical: 2.5, horizontal: 4)
          : const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: active ? Colors.blue : cs.surface,
        elevation: active ? 2 : 0.5,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap ?? () => _handleToolTap(tl),
          child: Container(
            width: vertical ? double.infinity : null,
            padding: EdgeInsets.symmetric(horizontal: vertical ? 4 : 11, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: dangerColor ?? (active ? Colors.blue.shade700 : cs.outlineVariant),
                width: active ? 1.8 : 1.1,
              ),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 19, color: fg),
              const SizedBox(height: 1),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: vertical ? 9.5 : 10.5, color: fg),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sizeControlRow({
    required BuildContext context,
    required double value,
    required double min,
    required double max,
    required double step,
    required int displayNum,
    required Color previewColor,
    required double previewDia,
    required ValueChanged<double> onChanged,
    List<(String, double)> presets = const [],
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
      child: Row(children: [
        Text(tr('حجم الخط', 'Size'), style: TextStyle(fontSize: 11.5, color: cs.onSurface)),
        const SizedBox(width: 6),
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: cs.surface,
            shape: BoxShape.circle,
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Container(
            width: previewDia.clamp(3.0, 20.0),
            height: previewDia.clamp(3.0, 20.0),
            decoration: BoxDecoration(
              color: previewColor == Colors.white ? Colors.black : previewColor,
              shape: BoxShape.circle,
            ),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          icon: const Icon(Icons.remove_circle_outline, size: 18),
          onPressed: () => onChanged((value - step).clamp(min, max)),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              min: min,
              max: max,
              value: value.clamp(min, max),
              onChanged: onChanged,
            ),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          icon: const Icon(Icons.add_circle_outline, size: 18),
          onPressed: () => onChanged((value + step).clamp(min, max)),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text('$displayNum', style: TextStyle(fontSize: 11, color: cs.onPrimaryContainer)),
        ),
        if (presets.isNotEmpty) ...[
          const SizedBox(width: 4),
          for (final pr in presets)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onChanged(pr.$2),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: (value - pr.$2).abs() < step ? Colors.blue : cs.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: (value - pr.$2).abs() < step ? Colors.blue : cs.outlineVariant),
                  ),
                  child: Text(
                    pr.$1,
                    style: TextStyle(
                      fontSize: 10,
                      color: (value - pr.$2).abs() < step ? Colors.white : cs.onSurface,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ]),
    );
  }

  void _showReorderSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (b) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(b).size.height * 0.74,
          child: ListenableBuilder(
            listenable: Listenable.merge([AppState.editToolsOrder, AppState.hiddenEditTools]),
            builder: (_, _) {
              final order = AppState.editToolsOrder.value;
              final hidden = AppState.hiddenEditTools.value;
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        tr('ترتيب وإظهار/إخفاء أدوات التعديل', 'Reorder & hide editing tools'),
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.restore, size: 18),
                      label: Text(tr('إظهار الكل', 'Reset all')),
                      onPressed: AppState.resetEditToolsOrder,
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Text(
                    tr('اسحب الأداة لتغيير ترتيبها، واستخدم المفتاح لإخفائها أو إعادة إظهارها — يُحفظ تلقائياً.',
                        'Drag to reorder and toggle switch to hide or show tools. Saved automatically.'),
                    style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ClipRect(
                    child: ReorderableListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                      itemCount: order.length,
                      onReorder: (oldIdx, newIdx) {
                        final next = [...order];
                        if (newIdx > oldIdx) newIdx--;
                        final item = next.removeAt(oldIdx);
                        next.insert(newIdx, item);
                        AppState.setEditToolsOrder(next);
                      },
                      itemBuilder: (_, i) {
                        final id = order[i];
                        final meta = _toolMeta(id);
                        final isVis = !hidden.contains(id);
                        return Card(
                          key: ValueKey('ed_sheet_$id'),
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            leading: Icon(meta.$1, color: isVis ? Colors.blue : Colors.grey),
                            title: Text(meta.$2, style: TextStyle(color: isVis ? null : Colors.grey)),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              Switch(
                                value: isVis,
                                onChanged: (_) => AppState.toggleHiddenEditTool(id),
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

  /// Public context options strip so PdfScreen can render it cleanly when side-docked.
  Widget buildContextOptions(BuildContext context) {
    final sel = selectedItem;
    if (tool == EditTool.select && sel != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
          child: Row(children: [
            if (sel.type == AnnType.text || sel.type == AnnType.stamp)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.edit, size: 16),
                label: Text(tr('تعديل', 'Edit')),
                onPressed: onEditSelectedText,
              ),
            if (sel.type == AnnType.note)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.sticky_note_2, size: 16),
                label: Text(tr('فتح الملاحظة', 'Open note')),
                onPressed: onEditSelectedNoteOrImage,
              ),
            if (sel.type == AnnType.image) ...[
              FilledButton.tonalIcon(
                icon: const Icon(Icons.tune, size: 16),
                label: Text(tr('إعدادات الصورة', 'Image settings')),
                onPressed: onEditSelectedNoteOrImage,
              ),
              IconButton(
                tooltip: tr('تدوير 90°', 'Rotate 90°'),
                icon: const Icon(Icons.rotate_right),
                onPressed: onRotateSelectedImage,
              ),
            ],
            if (sel.type == AnnType.text ||
                sel.type == AnnType.stamp ||
                sel.type == AnnType.sign ||
                sel.type == AnnType.image ||
                sel.type == AnnType.note) ...[
              IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => onScaleSelected(-0.15)),
              Text('${(sel.scale * 100).round()}%'),
              IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => onScaleSelected(0.15)),
            ],
            if (sel.type != AnnType.note)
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
        ),
        if (sel.type == AnnType.text || sel.type == AnnType.stamp)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Row(children: [
              for (final f in kPdfFonts)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(f.$2, style: TextStyle(fontFamily: f.$1, fontSize: 11.5, fontWeight: FontWeight.w700)),
                    selected: sel.fontFamily == f.$1,
                    onSelected: (_) => onFontSelected(f.$1),
                  ),
                ),
            ]),
          ),
      ]);
    }
    if (tool == EditTool.underline || tool == EditTool.strikeout) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
          child: Row(children: [
            for (final c in editPalette.take(8))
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
            const SizedBox(width: 8),
            Text(
              tool == EditTool.underline
                  ? tr('اسحب تحت السطر للتسطير', 'Drag under text to underline')
                  : tr('اسحب فوق السطر للشطب', 'Drag across text to strikeout'),
              style: const TextStyle(fontSize: 11.5),
            ),
          ]),
        ),
        _sizeControlRow(
          context: context,
          value: strokeW,
          min: 0.001,
          max: 0.02,
          step: 0.002,
          displayNum: (strokeW * 1000).round(),
          previewColor: color,
          previewDia: strokeW * 600,
          onChanged: onStrokeW,
        ),
      ]);
    }
    if (tool == EditTool.redact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(children: [
          const Icon(Icons.security_rounded, color: Colors.red, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr(
                'اسحب فوق النص الحساس لتحديد منطقة الطمس الأمني، ثم اضغط «تطبيق الطمس النهائي» لحذفه نهائياً.',
                'Drag over sensitive text to mark redaction areas, then apply permanent redaction.',
              ),
              style: const TextStyle(fontSize: 11.5, color: Colors.red),
            ),
          ),
        ]),
      );
    }
    if (tool == EditTool.note) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.add_comment_rounded, size: 17),
            label: Text(tr('إضافة ملاحظة في وسط الصفحة', 'Add note at center')),
            onPressed: onPlaceNoteCenter,
          ),
          const SizedBox(width: 8),
          Text(
            tr('أو اضغط أي مكان بالصفحة (نص + صور + قلم)', 'Or tap page (text + images + pen)'),
            style: const TextStyle(fontSize: 11.5),
          ),
        ]),
      );
    }
    if (tool == EditTool.pen) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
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
            const SizedBox(width: 8),
            const Icon(Icons.opacity, size: 16),
            SizedBox(width: 78, child: Slider(min: 0.2, max: 1.0, value: opacity, onChanged: onOpacity)),
          ]),
        ),
        _sizeControlRow(
          context: context,
          value: strokeW,
          min: 0.001,
          max: 0.03,
          step: 0.002,
          displayNum: (strokeW * 1000).round(),
          previewColor: color,
          previewDia: strokeW * 600,
          onChanged: onStrokeW,
          presets: [
            (tr('رفيع', 'Thin'), 0.003),
            (tr('متوسط', 'Med'), 0.007),
            (tr('عريض', 'Bold'), 0.015),
          ],
        ),
      ]);
    }
    if (tool == EditTool.highlight) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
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
          ]),
        ),
        _sizeControlRow(
          context: context,
          value: highlightW,
          min: 0.01,
          max: 0.07,
          step: 0.004,
          displayNum: (highlightW * 1000).round(),
          previewColor: highlightColor.withValues(alpha: 0.55),
          previewDia: highlightW * 280,
          onChanged: onHighlightW,
          presets: [
            (tr('رفيع', 'Thin'), 0.016),
            (tr('متوسط', 'Med'), 0.03),
            (tr('عريض', 'Wide'), 0.052),
          ],
        ),
      ]);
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
      return Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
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
        ),
        _sizeControlRow(
          context: context,
          value: strokeW,
          min: 0.001,
          max: 0.025,
          step: 0.002,
          displayNum: (strokeW * 1000).round(),
          previewColor: color,
          previewDia: strokeW * 600,
          onChanged: onStrokeW,
        ),
      ]);
    }
    if (tool == EditTool.sign) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.draw, size: 16),
            label: Text(tr('رسم توقيع جديد', 'New signature')),
            onPressed: onNewSignature,
          ),
          const SizedBox(width: 8),
          for (final col in [Colors.black, const Color(0xFF1E88E5), const Color(0xFFE53935)])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => onSigColor(col),
                child: CircleAvatar(
                  radius: 12,
                  backgroundColor: col,
                  child: lastSigColor == col ? const Icon(Icons.check, size: 14, color: Colors.white) : null,
                ),
              ),
            ),
          const SizedBox(width: 8),
          Text(
            tr('اضغط في الصفحة لوضع التوقيع', 'Tap page to place'),
            style: const TextStyle(fontSize: 11.5),
          ),
        ]),
      );
    }
    if (tool == EditTool.stamp) {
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
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(children: [
          for (final st in presets)
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: ActionChip(
                label: Text(st.$1, style: TextStyle(color: st.$2, fontSize: 11.5)),
                side: BorderSide(color: st.$2, width: 1.5),
                onPressed: () => onStampPreset(st.$1, st.$2),
              ),
            ),
          ActionChip(
            avatar: const Icon(Icons.add, size: 16),
            label: Text(tr('مخصص', 'Custom'), style: const TextStyle(fontSize: 11.5)),
            onPressed: onCustomStamp,
          ),
        ]),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _utilityMiniBtn(BuildContext context, IconData icon, String label, VoidCallback onTap, {bool vertical = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: vertical
          ? const EdgeInsets.symmetric(vertical: 2.5, horizontal: 4)
          : const EdgeInsets.fromLTRB(2, 0, 4, 4),
      child: Material(
        color: cs.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: vertical ? double.infinity : null,
            padding: EdgeInsets.symmetric(horizontal: vertical ? 4 : 8, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 18, color: cs.primary),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: vertical ? 9 : 10, color: cs.primary),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isVert = dock == BarDock.left || dock == BarDock.right;

    if (isVert) {
      return Container(
        width: 74,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          border: Border(
            right: dock == BarDock.left ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
            left: dock == BarDock.right ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
          ),
        ),
        child: SafeArea(
          top: false,
          bottom: false,
          left: dock == BarDock.left,
          right: dock == BarDock.right,
          child: Column(children: [
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge([AppState.editToolsOrder, AppState.hiddenEditTools]),
                builder: (_, _) {
                  final hidden = AppState.hiddenEditTools.value;
                  final vis = AppState.editToolsOrder.value.where((id) => !hidden.contains(id)).toList();
                  return ListView(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    children: [
                      for (final id in vis)
                        _tactileToolBtn(context, _toolFromId(id), _toolMeta(id).$1, _toolMeta(id).$2,
                            key: ValueKey('ed_v_$id'), vertical: true),
                      if (curPageHasEdits)
                        _tactileToolBtn(
                          context,
                          EditTool.eraser,
                          Icons.delete_sweep,
                          tr('مسح', 'Clear'),
                          onTap: onClearPage,
                          dangerColor: Colors.red,
                          vertical: true,
                        ),
                    ],
                  );
                },
              ),
            ),
            const Divider(height: 1),
            _utilityMiniBtn(context, Icons.tune, tr('ترتيب', 'Order'), () => _showReorderSheet(context), vertical: true),
            _utilityMiniBtn(context, Icons.open_with_rounded, tr('مكان', 'Dock'), onChangeDock, vertical: true),
          ]),
        ),
      );
    }

    final barH = (64 * AppState.fontScale.value.clamp(0.9, 1.35)).toDouble();
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        border: Border(
          top: dock == BarDock.bottom ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
          bottom: dock == BarDock.top ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: Offset(0, dock == BarDock.top ? 2 : -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        bottom: dock == BarDock.bottom,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          buildContextOptions(context),
          SizedBox(
            height: barH,
            child: Row(children: [
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([AppState.editToolsOrder, AppState.hiddenEditTools]),
                  builder: (_, _) {
                    final hidden = AppState.hiddenEditTools.value;
                    final vis = AppState.editToolsOrder.value.where((id) => !hidden.contains(id)).toList();
                    return ReorderableListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(6, 3, 2, 7),
                      buildDefaultDragHandles: false,
                      itemCount: vis.length,
                      onReorder: (oldIdx, newIdx) {
                        final full = [...AppState.editToolsOrder.value];
                        final movedId = vis[oldIdx];
                        final oldFullIdx = full.indexOf(movedId);
                        var targetIdx = newIdx >= vis.length ? full.length : full.indexOf(vis[newIdx]);
                        full.removeAt(oldFullIdx);
                        if (oldFullIdx < targetIdx) targetIdx--;
                        full.insert(targetIdx.clamp(0, full.length).toInt(), movedId);
                        AppState.setEditToolsOrder(full);
                      },
                      itemBuilder: (_, i) {
                        final id = vis[i];
                        final tl = _toolFromId(id);
                        final meta = _toolMeta(id);
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey('ed_bar_$id'),
                          index: i,
                          child: _tactileToolBtn(context, tl, meta.$1, meta.$2),
                        );
                      },
                    );
                  },
                ),
              ),
              if (curPageHasEdits)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _tactileToolBtn(
                    context,
                    EditTool.eraser,
                    Icons.delete_sweep,
                    tr('مسح', 'Clear'),
                    onTap: onClearPage,
                    dangerColor: Colors.red,
                  ),
                ),
              _utilityMiniBtn(context, Icons.tune, tr('ترتيب', 'Order'), () => _showReorderSheet(context)),
              _utilityMiniBtn(context, Icons.open_with_rounded, tr('مكان', 'Dock'), onChangeDock),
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

    final saved = await busy<SafeSaveResult>(context, (st) async {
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
      return await streamSavePdfDocument(
        doc: out,
        target: dest,
        onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
        beforeSwap: () async {
          if (mounted) {
            setState(() => doc = null);
            await WidgetsBinding.instance.endOfFrame;
          }
          for (final xd in _extraDocs) {
            xd.dispose();
          }
          _extraDocs.clear();
          d.dispose();
        },
      );
    });

    if (saved != null && mounted) {
      _dirty = false;
      notifySaveResult(context, saved);
      savedSnack(context, saved.path);
      Navigator.pop(context, saved.path);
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
