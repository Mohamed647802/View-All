import 'dart:math' as math;
import 'package:flutter/material.dart';

enum ThumbKind {
  sameFile,
  newCopy,
  annotate,
  organize,
  merge,
  split,
  compress,
  pdfToImg,
  imgToPdf,
  imgConvert,
  extractText,
  watermark,
  pageNumbers,
  unlock,
  thumbnails,
  nightMode,
  gotoPage,
  bookmark,
  favorite,
  share,
  tts,
  addImage,
  addPage,
  note,
  sPen,
  ocr,
  scanner,
  docToPdf,
  cropMargins,
  forms,
  lockPdf,
  redact,
  flatten,
  printPdf,
  metadata,
  viewMode,
  splitView,
  annSummary,
  saveAs,
  newPdf,
}

/// Expressive miniature visual thumbnail illustrating each PDF/image tool's purpose.
class ToolThumb extends StatelessWidget {
  final ThumbKind kind;
  final double size;
  const ToolThumb(this.kind, {this.size = 46, super.key});

  @override
  Widget build(BuildContext context) {
    final bg = _bgColor(kind);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(color: bg.withValues(alpha: 0.35), width: 1.2),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: CustomPaint(
          painter: _ThumbPainter(kind, bg),
          size: Size(size, size),
        ),
      ),
    );
  }

  static Color _bgColor(ThumbKind k) => switch (k) {
        ThumbKind.sameFile => const Color(0xFF1E88E5),
        ThumbKind.newCopy => const Color(0xFF00897B),
        ThumbKind.annotate => const Color(0xFFE53935),
        ThumbKind.organize => const Color(0xFF5E35B1),
        ThumbKind.merge => const Color(0xFF3949AB),
        ThumbKind.split => const Color(0xFFFB8C00),
        ThumbKind.compress => const Color(0xFF6D4C41),
        ThumbKind.pdfToImg => const Color(0xFF43A047),
        ThumbKind.imgToPdf => const Color(0xFFD81B60),
        ThumbKind.imgConvert => const Color(0xFF00ACC1),
        ThumbKind.extractText => const Color(0xFF546E7A),
        ThumbKind.watermark => const Color(0xFFC62828),
        ThumbKind.pageNumbers => const Color(0xFF0277BD),
        ThumbKind.unlock => const Color(0xFF2E7D32),
        ThumbKind.thumbnails => const Color(0xFF1565C0),
        ThumbKind.nightMode => const Color(0xFF283593),
        ThumbKind.gotoPage => const Color(0xFF00695C),
        ThumbKind.bookmark => const Color(0xFFEF6C00),
        ThumbKind.favorite => const Color(0xFFF9A825),
        ThumbKind.share => const Color(0xFF039BE5),
        ThumbKind.tts => const Color(0xFF7B1FA2),
        ThumbKind.addImage => const Color(0xFF2E7D32),
        ThumbKind.addPage => const Color(0xFF1976D2),
        ThumbKind.note => const Color(0xFFF9A825),
        ThumbKind.sPen => const Color(0xFF0288D1),
        ThumbKind.ocr => const Color(0xFF6A1B9A),
        ThumbKind.scanner => const Color(0xFF00838F),
        ThumbKind.docToPdf => const Color(0xFFD84315),
        ThumbKind.cropMargins => const Color(0xFF2E7D32),
        ThumbKind.forms => const Color(0xFF1565C0),
        ThumbKind.lockPdf => const Color(0xFFC62828),
        ThumbKind.redact => const Color(0xFF212121),
        ThumbKind.flatten => const Color(0xFF4E342E),
        ThumbKind.printPdf => const Color(0xFF37474F),
        ThumbKind.metadata => const Color(0xFF4527A0),
        ThumbKind.viewMode => const Color(0xFF0277BD),
        ThumbKind.splitView => const Color(0xFF00695C),
        ThumbKind.annSummary => const Color(0xFFF57F17),
        ThumbKind.saveAs => const Color(0xFF00838F),
        ThumbKind.newPdf => const Color(0xFFC62828),
      };
}

class _ThumbPainter extends CustomPainter {
  final ThumbKind kind;
  final Color accent;
  _ThumbPainter(this.kind, this.accent);

  void _page(Canvas c, Rect r, {Color fill = Colors.white, Color border = const Color(0xFFB0BEC5)}) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(r.width * 0.14));
    c.drawRRect(rr, Paint()..color = fill);
    c.drawRRect(
      rr,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  void _lines(Canvas c, Rect r, int count, {Color color = const Color(0xFFCFD8DC)}) {
    final p = Paint()
      ..color = color
      ..strokeWidth = math.max(1.2, r.height * 0.06)
      ..strokeCap = StrokeCap.round;
    final left = r.left + r.width * 0.18;
    final right = r.right - r.width * 0.18;
    for (var i = 0; i < count; i++) {
      final y = r.top + r.height * (0.26 + i * (0.52 / math.max(1, count)));
      final end = (i == count - 1) ? left + (right - left) * 0.65 : right;
      c.drawLine(Offset(left, y), Offset(end, y), p);
    }
  }

  void _text(Canvas c, String txt, Offset center, double fs, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: txt,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: fs,
          fontWeight: FontWeight.w900,
          color: color,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    tp.paint(c, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  void _badge(Canvas c, Offset center, double radius, Color color, String label, {Color fg = Colors.white}) {
    c.drawCircle(center, radius, Paint()..color = color);
    c.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    _text(c, label, center, radius * 1.15, fg);
  }

  void _photo(Canvas c, Rect r) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(r.width * 0.14));
    c.drawRRect(rr, Paint()..color = const Color(0xFFE3F2FD));
    c.save();
    c.clipRRect(rr);
    c.drawCircle(
      Offset(r.left + r.width * 0.72, r.top + r.height * 0.28),
      r.width * 0.14,
      Paint()..color = const Color(0xFFFFB300),
    );
    final m1 = Path()
      ..moveTo(r.left, r.bottom)
      ..lineTo(r.left + r.width * 0.36, r.top + r.height * 0.48)
      ..lineTo(r.left + r.width * 0.7, r.bottom)
      ..close();
    c.drawPath(m1, Paint()..color = const Color(0xFF43A047));
    final m2 = Path()
      ..moveTo(r.left + r.width * 0.42, r.bottom)
      ..lineTo(r.left + r.width * 0.74, r.top + r.height * 0.56)
      ..lineTo(r.right, r.bottom)
      ..close();
    c.drawPath(m2, Paint()..color = const Color(0xFF2E7D32));
    c.restore();
    c.drawRRect(
      rr,
      Paint()
        ..color = const Color(0xFF1E88E5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width;
    final h = s.height;
    switch (kind) {
      case ThumbKind.sameFile:
        final r = Rect.fromLTWH(w * 0.18, h * 0.12, w * 0.52, h * 0.74);
        _page(c, r, border: accent);
        _lines(c, r, 4, color: accent.withValues(alpha: 0.4));
        _badge(c, Offset(w * 0.7, h * 0.7), w * 0.18, const Color(0xFF2E7D32), '✓');
      case ThumbKind.newCopy:
        _page(c, Rect.fromLTWH(w * 0.12, h * 0.12, w * 0.46, h * 0.64),
            fill: const Color(0xFFECEFF1), border: const Color(0xFF90A4AE));
        final r2 = Rect.fromLTWH(w * 0.30, h * 0.22, w * 0.48, h * 0.64);
        _page(c, r2, border: accent);
        _lines(c, r2, 3, color: accent.withValues(alpha: 0.45));
        _badge(c, Offset(w * 0.74, h * 0.74), w * 0.17, accent, '+');
      case ThumbKind.annotate:
        final r = Rect.fromLTWH(w * 0.14, h * 0.1, w * 0.6, h * 0.78);
        _page(c, r, border: accent);
        c.drawRect(
          Rect.fromLTWH(r.left + r.width * 0.14, r.top + r.height * 0.46, r.width * 0.72, r.height * 0.14),
          Paint()..color = const Color(0xFFFDD835).withValues(alpha: 0.7),
        );
        _text(c, 'أ', Offset(r.left + r.width * 0.36, r.top + r.height * 0.3), w * 0.24, accent);
        final sig = Path()
          ..moveTo(r.left + r.width * 0.18, r.top + r.height * 0.76)
          ..quadraticBezierTo(r.left + r.width * 0.42, r.top + r.height * 0.62, r.left + r.width * 0.6, r.top + r.height * 0.78)
          ..quadraticBezierTo(r.left + r.width * 0.75, r.top + r.height * 0.85, r.left + r.width * 0.86, r.top + r.height * 0.7);
        c.drawPath(
          sig,
          Paint()
            ..color = const Color(0xFF1E88E5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round,
        );
        final pen = Paint()
          ..color = accent
          ..strokeWidth = w * 0.08
          ..strokeCap = StrokeCap.round;
        c.drawLine(Offset(w * 0.85, h * 0.18), Offset(w * 0.62, h * 0.44), pen);
      case ThumbKind.organize:
        final c1 = Rect.fromLTWH(w * 0.1, h * 0.18, w * 0.28, h * 0.42);
        final c2 = Rect.fromLTWH(w * 0.36, h * 0.36, w * 0.28, h * 0.42);
        final c3 = Rect.fromLTWH(w * 0.62, h * 0.18, w * 0.28, h * 0.42);
        _page(c, c1, border: accent);
        _text(c, '1', c1.center, w * 0.18, accent);
        _page(c, c2, fill: const Color(0xFFEDE7F6), border: accent);
        _text(c, '2', c2.center, w * 0.18, accent);
        _page(c, c3, border: accent);
        _text(c, '3', c3.center, w * 0.18, accent);
        _text(c, '⇄', Offset(w * 0.5, h * 0.16), w * 0.2, const Color(0xFFFB8C00));
      case ThumbKind.merge:
        final p1 = Rect.fromLTWH(w * 0.08, h * 0.18, w * 0.32, h * 0.48);
        final p2 = Rect.fromLTWH(w * 0.2, h * 0.32, w * 0.32, h * 0.48);
        final p3 = Rect.fromLTWH(w * 0.6, h * 0.2, w * 0.32, h * 0.6);
        _page(c, p1, border: accent);
        _page(c, p2, border: accent);
        _lines(c, p2, 2);
        _page(c, p3, fill: const Color(0xFFE8EAF6), border: accent);
        _lines(c, p3, 3, color: accent.withValues(alpha: 0.55));
        _text(c, '→', Offset(w * 0.52, h * 0.5), w * 0.22, accent);
      case ThumbKind.split:
        final left = Rect.fromLTWH(w * 0.08, h * 0.2, w * 0.32, h * 0.6);
        final right = Rect.fromLTWH(w * 0.6, h * 0.2, w * 0.32, h * 0.6);
        _page(c, left, border: accent);
        _lines(c, left, 3);
        _page(c, right, border: accent);
        _lines(c, right, 3);
        final dash = Paint()
          ..color = Colors.red
          ..strokeWidth = 1.6;
        for (var y = h * 0.12; y < h * 0.88; y += h * 0.12) {
          c.drawLine(Offset(w * 0.5, y), Offset(w * 0.5, y + h * 0.06), dash);
        }
      case ThumbKind.compress:
        final box = Rect.fromLTWH(w * 0.28, h * 0.26, w * 0.44, h * 0.48);
        _page(c, box, border: accent, fill: const Color(0xFFEFEBE9));
        _text(c, 'KB', box.center, w * 0.19, accent);
        final ap = Paint()
          ..color = const Color(0xFFE53935)
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
        c.drawLine(Offset(w * 0.06, h * 0.5), Offset(w * 0.24, h * 0.5), ap);
        c.drawLine(Offset(w * 0.94, h * 0.5), Offset(w * 0.76, h * 0.5), ap);
        c.drawLine(Offset(w * 0.5, h * 0.06), Offset(w * 0.5, h * 0.22), ap);
        c.drawLine(Offset(w * 0.5, h * 0.94), Offset(w * 0.5, h * 0.78), ap);
      case ThumbKind.pdfToImg:
        final pg = Rect.fromLTWH(w * 0.08, h * 0.18, w * 0.34, h * 0.58);
        _page(c, pg, border: Colors.red);
        _lines(c, pg, 3, color: Colors.red.withValues(alpha: 0.4));
        _photo(c, Rect.fromLTWH(w * 0.54, h * 0.26, w * 0.38, h * 0.48));
        _text(c, '→', Offset(w * 0.48, h * 0.5), w * 0.2, accent);
      case ThumbKind.imgToPdf:
        _photo(c, Rect.fromLTWH(w * 0.08, h * 0.26, w * 0.38, h * 0.48));
        final pg = Rect.fromLTWH(w * 0.58, h * 0.16, w * 0.34, h * 0.64);
        _page(c, pg, border: accent);
        _text(c, 'PDF', pg.center, w * 0.14, accent);
        _text(c, '→', Offset(w * 0.51, h * 0.5), w * 0.2, accent);
      case ThumbKind.imgConvert:
        _photo(c, Rect.fromLTWH(w * 0.12, h * 0.12, w * 0.56, h * 0.5));
        final pill = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.14, h * 0.58, w * 0.74, h * 0.3),
          Radius.circular(h * 0.12),
        );
        c.drawRRect(pill, Paint()..color = accent);
        _text(c, 'JPG⇄PNG', pill.center, w * 0.15, Colors.white);
      case ThumbKind.extractText:
        final pg = Rect.fromLTWH(w * 0.1, h * 0.14, w * 0.42, h * 0.72);
        _page(c, pg, border: accent);
        _lines(c, pg, 4, color: accent.withValues(alpha: 0.5));
        final tag = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.42, h * 0.48, w * 0.5, h * 0.34),
          Radius.circular(h * 0.1),
        );
        c.drawRRect(tag, Paint()..color = accent);
        _text(c, 'TXT', tag.center, w * 0.19, Colors.white);
      case ThumbKind.watermark:
        final pg = Rect.fromLTWH(w * 0.16, h * 0.1, w * 0.68, h * 0.8);
        _page(c, pg, border: const Color(0xFF90A4AE));
        _lines(c, pg, 4);
        c.save();
        c.translate(w * 0.5, h * 0.5);
        c.rotate(-0.55);
        c.drawRect(
          Rect.fromCenter(center: Offset.zero, width: w * 0.68, height: h * 0.2),
          Paint()..color = accent.withValues(alpha: 0.22),
        );
        _text(c, 'سري', Offset.zero, w * 0.2, accent);
        c.restore();
      case ThumbKind.pageNumbers:
        final pg = Rect.fromLTWH(w * 0.16, h * 0.1, w * 0.68, h * 0.8);
        _page(c, pg, border: accent);
        _lines(c, pg, 3);
        final pill = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.28, h * 0.62, w * 0.44, h * 0.2),
          Radius.circular(h * 0.08),
        );
        c.drawRRect(pill, Paint()..color = accent);
        _text(c, '1 / 5', pill.center, w * 0.14, Colors.white);
      case ThumbKind.unlock:
        final pg = Rect.fromLTWH(w * 0.14, h * 0.12, w * 0.52, h * 0.72);
        _page(c, pg, border: accent);
        _lines(c, pg, 3);
        final body = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.48, h * 0.52, w * 0.36, h * 0.3),
          Radius.circular(w * 0.06),
        );
        c.drawRRect(body, Paint()..color = accent);
        c.drawArc(
          Rect.fromLTWH(w * 0.53, h * 0.32, w * 0.24, h * 0.28),
          math.pi,
          math.pi * 0.85,
          false,
          Paint()
            ..color = accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
        );
      case ThumbKind.thumbnails:
        for (var r = 0; r < 2; r++) {
          for (var col = 0; col < 2; col++) {
            final rect = Rect.fromLTWH(
              w * (0.14 + col * 0.38),
              h * (0.14 + r * 0.38),
              w * 0.32,
              h * 0.32,
            );
            _page(c, rect, border: accent);
            _lines(c, rect, 2, color: accent.withValues(alpha: 0.45));
          }
        }
      case ThumbKind.nightMode:
        c.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.14, h * 0.1, w * 0.72, h * 0.8), Radius.circular(w * 0.14)),
          Paint()..color = const Color(0xFF1A237E),
        );
        c.drawCircle(Offset(w * 0.52, h * 0.5), w * 0.24, Paint()..color = const Color(0xFFFFEE58));
        c.drawCircle(Offset(w * 0.62, h * 0.44), w * 0.2, Paint()..color = const Color(0xFF1A237E));
      case ThumbKind.gotoPage:
        final pg = Rect.fromLTWH(w * 0.16, h * 0.12, w * 0.68, h * 0.76);
        _page(c, pg, border: accent);
        _text(c, '12', Offset(w * 0.5, h * 0.5), w * 0.3, accent);
      case ThumbKind.bookmark:
        final pg = Rect.fromLTWH(w * 0.16, h * 0.1, w * 0.68, h * 0.8);
        _page(c, pg, border: const Color(0xFF90A4AE));
        final bm = Path()
          ..moveTo(w * 0.52, h * 0.1)
          ..lineTo(w * 0.74, h * 0.1)
          ..lineTo(w * 0.74, h * 0.56)
          ..lineTo(w * 0.63, h * 0.44)
          ..lineTo(w * 0.52, h * 0.56)
          ..close();
        c.drawPath(bm, Paint()..color = accent);
      case ThumbKind.favorite:
        final cx = w * 0.5, cy = h * 0.5, outer = w * 0.34, inner = w * 0.15;
        final star = Path();
        for (var i = 0; i < 10; i++) {
          final a = -math.pi / 2 + i * math.pi / 5;
          final rr = i.isEven ? outer : inner;
          final pt = Offset(cx + math.cos(a) * rr, cy + math.sin(a) * rr);
          i == 0 ? star.moveTo(pt.dx, pt.dy) : star.lineTo(pt.dx, pt.dy);
        }
        star.close();
        c.drawPath(star, Paint()..color = accent);
      case ThumbKind.share:
        final a = Offset(w * 0.28, h * 0.5);
        final b = Offset(w * 0.72, h * 0.24);
        final d = Offset(w * 0.72, h * 0.76);
        final lp = Paint()
          ..color = accent
          ..strokeWidth = 2.4;
        c.drawLine(a, b, lp);
        c.drawLine(a, d, lp);
        for (final pt in [a, b, d]) {
          c.drawCircle(pt, w * 0.11, Paint()..color = accent);
        }
      case ThumbKind.tts:
        final sp = Path()
          ..moveTo(w * 0.16, h * 0.4)
          ..lineTo(w * 0.32, h * 0.4)
          ..lineTo(w * 0.5, h * 0.22)
          ..lineTo(w * 0.5, h * 0.78)
          ..lineTo(w * 0.32, h * 0.6)
          ..lineTo(w * 0.16, h * 0.6)
          ..close();
        c.drawPath(sp, Paint()..color = accent);
        final wp = Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round;
        c.drawArc(Rect.fromCircle(center: Offset(w * 0.52, h * 0.5), radius: w * 0.16), -0.8, 1.6, false, wp);
        c.drawArc(Rect.fromCircle(center: Offset(w * 0.52, h * 0.5), radius: w * 0.3), -0.8, 1.6, false, wp);
      case ThumbKind.addImage:
        final pg = Rect.fromLTWH(w * 0.12, h * 0.1, w * 0.62, h * 0.78);
        _page(c, pg, border: accent);
        _photo(c, Rect.fromLTWH(w * 0.2, h * 0.24, w * 0.46, h * 0.42));
        _badge(c, Offset(w * 0.74, h * 0.72), w * 0.18, accent, '+');
      case ThumbKind.addPage:
        final pg = Rect.fromLTWH(w * 0.16, h * 0.1, w * 0.56, h * 0.76);
        _page(c, pg, border: accent);
        _lines(c, pg, 4, color: accent.withValues(alpha: 0.45));
        _badge(c, Offset(w * 0.74, h * 0.72), w * 0.18, accent, '+');
      case ThumbKind.note:
        final r = Rect.fromLTWH(w * 0.14, h * 0.14, w * 0.72, h * 0.72);
        final rr = RRect.fromRectAndRadius(r, Radius.circular(w * 0.12));
        c.drawRRect(rr, Paint()..color = const Color(0xFFFFF176));
        c.drawRRect(
          rr,
          Paint()
            ..color = const Color(0xFFF57F17)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        c.drawRect(
          Rect.fromLTWH(r.left, r.top, r.width, r.height * 0.2),
          Paint()..color = const Color(0xFFFBC02D),
        );
        final fold = Path()
          ..moveTo(r.right - w * 0.2, r.bottom)
          ..lineTo(r.right, r.bottom - h * 0.2)
          ..lineTo(r.right - w * 0.2, r.bottom - h * 0.2)
          ..close();
        c.drawPath(fold, Paint()..color = const Color(0xFFF9A825));
        final scrib = Path()
          ..moveTo(r.left + w * 0.12, r.top + h * 0.36)
          ..quadraticBezierTo(r.left + w * 0.32, r.top + h * 0.28, r.left + w * 0.46, r.top + h * 0.42)
          ..quadraticBezierTo(r.left + w * 0.56, r.top + h * 0.5, r.left + w * 0.62, r.top + h * 0.36);
        c.drawPath(
          scrib,
          Paint()
            ..color = const Color(0xFFE53935)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round,
        );
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(r.left + w * 0.12, r.top + h * 0.48, w * 0.3, h * 0.2),
            Radius.circular(w * 0.05),
          ),
          Paint()..color = const Color(0xFF43A047),
        );
        c.drawCircle(
          Offset(r.left + w * 0.33, r.top + h * 0.54),
          w * 0.04,
          Paint()..color = const Color(0xFFFFEE58),
        );
      case ThumbKind.sPen:
        final wave = Path()
          ..moveTo(w * 0.14, h * 0.72)
          ..cubicTo(w * 0.32, h * 0.84, w * 0.42, h * 0.54, w * 0.64, h * 0.68)
          ..quadraticBezierTo(w * 0.76, h * 0.76, w * 0.84, h * 0.64);
        c.drawPath(
          wave,
          Paint()
            ..color = accent.withValues(alpha: 0.75)
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.065
            ..strokeCap = StrokeCap.round,
        );
        c.save();
        c.translate(w * 0.54, h * 0.42);
        c.rotate(-0.78);
        final body = RRect.fromRectAndRadius(
          Rect.fromCenter(center: const Offset(4, 0), width: w * 0.56, height: h * 0.16),
          Radius.circular(w * 0.06),
        );
        c.drawRRect(body, Paint()..color = const Color(0xFF1565C0));
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(w * 0.04, -h * 0.02), width: w * 0.14, height: h * 0.045),
            Radius.circular(w * 0.02),
          ),
          Paint()..color = const Color(0xFF81D4FA),
        );
        final tip = Path()
          ..moveTo(-w * 0.24, -h * 0.075)
          ..lineTo(-w * 0.38, 0)
          ..lineTo(-w * 0.24, h * 0.075)
          ..close();
        c.drawPath(tip, Paint()..color = const Color(0xFFE0F7FA));
        c.drawCircle(Offset(-w * 0.37, 0), w * 0.028, Paint()..color = const Color(0xFF00ACC1));
        c.restore();
      case ThumbKind.ocr:
        _page(c, Rect.fromLTWH(w * 0.2, h * 0.14, w * 0.6, h * 0.72));
        final scanP = Paint()..color = accent..strokeWidth = w * 0.06..strokeCap = StrokeCap.round;
        c.drawLine(Offset(w * 0.14, h * 0.5), Offset(w * 0.86, h * 0.5), scanP);
        for (final yy in [0.28, 0.38, 0.64, 0.74]) {
          c.drawLine(Offset(w * 0.29, h * yy), Offset(w * (yy == 0.74 ? 0.55 : 0.71), h * yy),
              Paint()..color = accent.withValues(alpha: yy < 0.5 ? 0.5 : 0.9)..strokeWidth = w * 0.045..strokeCap = StrokeCap.round);
        }
      case ThumbKind.scanner:
        final cornerP = Paint()..color = accent..style = PaintingStyle.stroke..strokeWidth = w * 0.065..strokeCap = StrokeCap.round;
        final l = w * 0.16, t = h * 0.16, r = w * 0.84, b = h * 0.84, d = w * 0.18;
        c.drawPath(Path()..moveTo(l, t + d)..lineTo(l, t)..lineTo(l + d, t), cornerP);
        c.drawPath(Path()..moveTo(r - d, t)..lineTo(r, t)..lineTo(r, t + d), cornerP);
        c.drawPath(Path()..moveTo(l, b - d)..lineTo(l, b)..lineTo(l + d, b), cornerP);
        c.drawPath(Path()..moveTo(r - d, b)..lineTo(r, b)..lineTo(r, b - d), cornerP);
        _page(c, Rect.fromLTWH(w * 0.28, h * 0.26, w * 0.44, h * 0.48));
        c.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.1, Paint()..color = accent.withValues(alpha: 0.75));
      case ThumbKind.docToPdf:
        _page(c, Rect.fromLTWH(w * 0.12, h * 0.2, w * 0.36, h * 0.56), border: Colors.blueGrey);
        for (final yy in [0.34, 0.46, 0.58]) {
          c.drawLine(Offset(w * 0.18, h * yy), Offset(w * 0.42, h * yy),
              Paint()..color = Colors.blueGrey.shade300..strokeWidth = w * 0.04);
        }
        c.drawLine(Offset(w * 0.47, h * 0.5), Offset(w * 0.56, h * 0.5),
            Paint()..color = accent..strokeWidth = w * 0.06..strokeCap = StrokeCap.round);
        _page(c, Rect.fromLTWH(w * 0.54, h * 0.18, w * 0.36, h * 0.62), fill: accent, border: accent);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.6, h * 0.4, w * 0.24, h * 0.18), Radius.circular(w * 0.04)),
            Paint()..color = Colors.white);
      case ThumbKind.cropMargins:
        _page(c, Rect.fromLTWH(w * 0.16, h * 0.14, w * 0.68, h * 0.72), border: Colors.grey.shade400);
        final cropR = Rect.fromLTWH(w * 0.28, h * 0.26, w * 0.44, h * 0.48);
        c.drawRect(cropR, Paint()..color = accent.withValues(alpha: 0.18));
        c.drawRect(cropR, Paint()..color = accent..style = PaintingStyle.stroke..strokeWidth = w * 0.055);
      case ThumbKind.forms:
        _page(c, Rect.fromLTWH(w * 0.18, h * 0.14, w * 0.64, h * 0.72));
        for (final yy in [0.28, 0.46]) {
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.26, h * yy, w * 0.48, h * 0.11), Radius.circular(w * 0.03)),
              Paint()..color = accent.withValues(alpha: 0.25));
        }
        c.drawRect(Rect.fromLTWH(w * 0.26, h * 0.65, w * 0.13, h * 0.13),
            Paint()..color = accent);
        c.drawLine(Offset(w * 0.45, h * 0.715), Offset(w * 0.73, h * 0.715),
            Paint()..color = accent.withValues(alpha: 0.65)..strokeWidth = w * 0.05..strokeCap = StrokeCap.round);
      case ThumbKind.lockPdf:
        _page(c, Rect.fromLTWH(w * 0.2, h * 0.14, w * 0.6, h * 0.72));
        c.drawArc(Rect.fromLTWH(w * 0.36, h * 0.3, w * 0.28, h * 0.26), math.pi, math.pi, false,
            Paint()..color = accent..style = PaintingStyle.stroke..strokeWidth = w * 0.075);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.3, h * 0.44, w * 0.4, h * 0.28), Radius.circular(w * 0.06)),
            Paint()..color = accent);
        c.drawCircle(Offset(w * 0.5, h * 0.57), w * 0.05, Paint()..color = Colors.white);
      case ThumbKind.redact:
        _page(c, Rect.fromLTWH(w * 0.18, h * 0.14, w * 0.64, h * 0.72));
        c.drawLine(Offset(w * 0.27, h * 0.3), Offset(w * 0.73, h * 0.3),
            Paint()..color = Colors.grey.shade400..strokeWidth = w * 0.05);
        c.drawRect(Rect.fromLTWH(w * 0.26, h * 0.42, w * 0.48, h * 0.14), Paint()..color = Colors.black);
        c.drawRect(Rect.fromLTWH(w * 0.26, h * 0.62, w * 0.34, h * 0.12), Paint()..color = Colors.black);
      case ThumbKind.flatten:
        final p1 = Rect.fromLTWH(w * 0.18, h * 0.24, w * 0.52, h * 0.56);
        final p2 = Rect.fromLTWH(w * 0.3, h * 0.16, w * 0.52, h * 0.56);
        _page(c, p2, fill: accent.withValues(alpha: 0.25), border: accent);
        _page(c, p1, fill: Colors.white, border: accent);
        c.drawLine(Offset(w * 0.44, h * 0.42), Offset(w * 0.44, h * 0.62),
            Paint()..color = accent..strokeWidth = w * 0.065..strokeCap = StrokeCap.round);
        c.drawPath(Path()..moveTo(w * 0.35, h * 0.55)..lineTo(w * 0.44, h * 0.64)..lineTo(w * 0.53, h * 0.55),
            Paint()..color = accent..style = PaintingStyle.stroke..strokeWidth = w * 0.06..strokeCap = StrokeCap.round);
      case ThumbKind.printPdf:
        _page(c, Rect.fromLTWH(w * 0.28, h * 0.14, w * 0.44, h * 0.26));
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.14, h * 0.34, w * 0.72, h * 0.32), Radius.circular(w * 0.07)),
            Paint()..color = accent);
        _page(c, Rect.fromLTWH(w * 0.28, h * 0.54, w * 0.44, h * 0.32));
        c.drawCircle(Offset(w * 0.74, h * 0.44), w * 0.035, Paint()..color = Colors.lightGreenAccent);
      case ThumbKind.metadata:
        _page(c, Rect.fromLTWH(w * 0.2, h * 0.14, w * 0.6, h * 0.72));
        c.drawCircle(Offset(w * 0.5, h * 0.36), w * 0.12, Paint()..color = accent);
        c.drawRect(Rect.fromLTWH(w * 0.47, h * 0.5, w * 0.06, h * 0.22), Paint()..color = accent);
        c.drawCircle(Offset(w * 0.5, h * 0.32), w * 0.03, Paint()..color = Colors.white);
      case ThumbKind.viewMode:
        _page(c, Rect.fromLTWH(w * 0.14, h * 0.22, w * 0.34, h * 0.56), fill: const Color(0xFFFFF8E1), border: accent);
        _page(c, Rect.fromLTWH(w * 0.52, h * 0.22, w * 0.34, h * 0.56), fill: const Color(0xFF263238), border: accent);
        c.drawLine(Offset(w * 0.2, h * 0.4), Offset(w * 0.42, h * 0.4), Paint()..color = accent..strokeWidth = w * 0.045);
        c.drawLine(Offset(w * 0.58, h * 0.4), Offset(w * 0.8, h * 0.4), Paint()..color = Colors.white70..strokeWidth = w * 0.045);
      case ThumbKind.splitView:
        _page(c, Rect.fromLTWH(w * 0.12, h * 0.18, w * 0.34, h * 0.64), border: accent);
        _page(c, Rect.fromLTWH(w * 0.54, h * 0.18, w * 0.34, h * 0.64), border: accent);
        c.drawLine(Offset(w * 0.5, h * 0.14), Offset(w * 0.5, h * 0.86),
            Paint()..color = accent..strokeWidth = w * 0.05..strokeCap = StrokeCap.round);
      case ThumbKind.annSummary:
        _page(c, Rect.fromLTWH(w * 0.18, h * 0.14, w * 0.64, h * 0.72));
        for (final pair in [(0.30, Color(0xFFFDD835)), (0.48, Color(0xFF42A5F5)), (0.66, Color(0xFFEF5350))]) {
          c.drawCircle(Offset(w * 0.3, h * pair.$1), w * 0.05, Paint()..color = pair.$2);
          c.drawLine(Offset(w * 0.4, h * pair.$1), Offset(w * 0.72, h * pair.$1),
              Paint()..color = Colors.blueGrey.shade300..strokeWidth = w * 0.05..strokeCap = StrokeCap.round);
        }
      case ThumbKind.saveAs:
        final folder = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.12, h * 0.34, w * 0.76, h * 0.5), Radius.circular(w * 0.1));
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.12, h * 0.24, w * 0.34, h * 0.2), Radius.circular(w * 0.07)),
            Paint()..color = accent.withValues(alpha: 0.75));
        c.drawRRect(folder, Paint()..color = accent);
        c.drawLine(Offset(w * 0.5, h * 0.12), Offset(w * 0.5, h * 0.58),
            Paint()..color = Colors.white..strokeWidth = w * 0.08..strokeCap = StrokeCap.round);
        c.drawPath(
          Path()..moveTo(w * 0.36, h * 0.46)..lineTo(w * 0.5, h * 0.62)..lineTo(w * 0.64, h * 0.46),
          Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = w * 0.07..strokeCap = StrokeCap.round,
        );
      case ThumbKind.newPdf:
        final pg = Rect.fromLTWH(w * 0.18, h * 0.12, w * 0.56, h * 0.76);
        _page(c, pg, border: accent);
        _lines(c, pg, 4, color: accent.withValues(alpha: 0.35));
        _badge(c, Offset(w * 0.72, h * 0.72), w * 0.18, accent, '+');
    }
  }

  @override
  bool shouldRepaint(covariant _ThumbPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.accent != accent;
}
