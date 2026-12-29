import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'core.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'tool_thumbs.dart';

// ───────────────────────── Hardware S Pen / Stylus Helpers ─────────────────────────

bool isStylusEvent(PointerEvent e) =>
    e.kind == PointerDeviceKind.stylus || e.kind == PointerDeviceKind.invertedStylus;

bool isStylusEraserEvent(PointerEvent e) =>
    e.kind == PointerDeviceKind.invertedStylus ||
    (AppState.stylusSideButtonEraser.value && (e.buttons & kSecondaryStylusButton) != 0);

double normalizeStylusPressure(PointerEvent e) {
  if (!AppState.stylusPressure.value || !isStylusEvent(e)) return 1.0;
  final span = e.pressureMax - e.pressureMin;
  if (span <= 0.001) return 1.0;
  final t = ((e.pressure - e.pressureMin) / span).clamp(0.0, 1.0);
  // Map S Pen raw pressure into natural calligraphic width multiplier.
  return (0.42 + t * 1.30).clamp(0.42, 1.72);
}

String stylusModeLabel(StylusMode m) => switch (m) {
      StylusMode.navigate => tr('تنقل سلس', 'Smooth scroll'),
      StylusMode.selectText => tr('تحديد النص', 'Select text'),
      StylusMode.write => tr('كتابة بالقلم', 'Pen'),
      StylusMode.highlight => tr('تظليل', 'Highlight'),
      StylusMode.eraser => tr('ممحاة', 'Eraser'),
      StylusMode.laser => tr('مؤشر ليزر', 'Laser'),
      StylusMode.note => tr('ملاحظة', 'Note'),
    };

String stylusModeDesc(StylusMode m) => switch (m) {
      StylusMode.navigate => tr(
          'وضع التنقل: سحب القلم يحرّك الصفحة بسلاسة بدون تحديد الكلمات',
          'Scroll mode: S Pen scrolls smoothly without selecting text',
        ),
      StylusMode.selectText => tr(
          'وضع تحديد النص: اسحب القلم فوق الكلمات لتحديدها ونسخها',
          'Select mode: drag S Pen over words to select & copy',
        ),
      StylusMode.write => tr(
          'وضع الكتابة بالقلم: حساسية ضغط S Pen مفعّلة مع رفض راحة اليد',
          'Pen mode: pressure-sensitive ink with palm rejection',
        ),
      StylusMode.highlight => tr(
          'وضع التظليل: ظلل الفقرات المهمة بقلم S Pen',
          'Highlight mode: mark key text with S Pen',
        ),
      StylusMode.eraser => tr(
          'وضع الممحاة: امسح الكتابات (أو اضغط زر القلم الجانبي أثناء الكتابة)',
          'Eraser mode: erase strokes (or hold S Pen side button)',
        ),
      StylusMode.laser => tr(
          'مؤشر ليزر للشرح والعرض: يختفي تلقائياً بدون تعديل الملف',
          'Laser pointer: temporary fading trail, does not alter file',
        ),
      StylusMode.note => tr(
          'وضع الملاحظة: اضغط في أي مكان لإضافة ملاحظة مكتوبة بالقلم',
          'Note mode: tap anywhere to add a quick note',
        ),
    };

IconData stylusModeIcon(StylusMode m) => switch (m) {
      StylusMode.navigate => Icons.pan_tool_alt_rounded,
      StylusMode.selectText => Icons.text_fields_rounded,
      StylusMode.write => Icons.draw_rounded,
      StylusMode.highlight => Icons.border_color_rounded,
      StylusMode.eraser => Icons.cleaning_services_rounded,
      StylusMode.laser => Icons.flare_rounded,
      StylusMode.note => Icons.sticky_note_2_rounded,
    };

// ───────────────────────── Adaptive Text (Zero Accidental S Pen Selection) ─────────────────────────

/// Renders non-blocking [Text] in smooth-scroll mode so dragging S Pen scrolls
/// Office / EPUB / Code files smoothly without hijacking gestures into text selection.
/// Switches to [SelectableText] when [selectTextMode] is true.
class AdaptiveStylusText extends StatelessWidget {
  final String text;
  final bool selectTextMode;
  final TextStyle? style;
  final TextDirection? textDirection;
  final TextAlign? textAlign;

  const AdaptiveStylusText(
    this.text, {
    required this.selectTextMode,
    this.style,
    this.textDirection,
    this.textAlign,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (selectTextMode) {
      return SelectableText(
        text,
        style: style,
        textDirection: textDirection,
        textAlign: textAlign,
      );
    }
    return Text(
      text,
      style: style,
      textDirection: textDirection,
      textAlign: textAlign,
    );
  }
}

// ───────────────────────── Hover Cursor & Fading Laser Painter ─────────────────────────

class LaserTrailPoint {
  final Offset norm;
  final DateTime at;
  const LaserTrailPoint(this.norm, this.at);
}

class StylusHoverAndLaserPainter extends CustomPainter {
  final Offset? hoverLocalPos;
  final Color cursorColor;
  final double cursorRadius;
  final bool isEraserCursor;
  final bool isLaserCursor;
  final List<LaserTrailPoint> laserPoints;
  final Color laserColor;
  final bool showHover;

  StylusHoverAndLaserPainter({
    this.hoverLocalPos,
    required this.cursorColor,
    required this.cursorRadius,
    this.isEraserCursor = false,
    this.isLaserCursor = false,
    this.laserPoints = const [],
    this.laserColor = const Color(0xFFFF1744),
    this.showHover = true,
  });

  @override
  void paint(Canvas c, Size s) {
    final now = DateTime.now();
    // Fading laser trail (~1.4 s lifetime)
    if (laserPoints.isNotEmpty) {
      for (var i = 1; i < laserPoints.length; i++) {
        final a = laserPoints[i - 1];
        final b = laserPoints[i];
        final ageMs = now.difference(b.at).inMilliseconds;
        final life = (1.0 - (ageMs / 1400.0)).clamp(0.0, 1.0);
        if (life <= 0.01) continue;
        final p1 = Offset(a.norm.dx * s.width, a.norm.dy * s.height);
        final p2 = Offset(b.norm.dx * s.width, b.norm.dy * s.height);
        if ((p2 - p1).distance > s.shortestSide * 0.25) continue;
        c.drawLine(
          p1,
          p2,
          Paint()
            ..color = laserColor.withValues(alpha: 0.48 * life)
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 10.0 * life,
        );
        c.drawLine(
          p1,
          p2,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.92 * life)
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 3.2 * life,
        );
      }
      final tip = laserPoints.last;
      final tipLife = (1.0 - (now.difference(tip.at).inMilliseconds / 1400.0)).clamp(0.0, 1.0);
      if (tipLife > 0.05) {
        final pt = Offset(tip.norm.dx * s.width, tip.norm.dy * s.height);
        c.drawCircle(
          pt,
          13.0 * tipLife,
          Paint()
            ..color = laserColor.withValues(alpha: 0.42 * tipLife)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        c.drawCircle(pt, 5.2 * tipLife, Paint()..color = laserColor.withValues(alpha: tipLife));
        c.drawCircle(pt, 2.3 * tipLife, Paint()..color = Colors.white.withValues(alpha: tipLife));
      }
    }

    // Floating S Pen hover cursor
    if (showHover && hoverLocalPos != null) {
      final pos = hoverLocalPos!;
      if (isLaserCursor) {
        c.drawCircle(
          pos,
          10,
          Paint()
            ..color = laserColor.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        c.drawCircle(pos, 4, Paint()..color = laserColor);
      } else if (isEraserCursor) {
        final r = math.max(9.0, cursorRadius + 5.0);
        c.drawCircle(pos, r, Paint()..color = Colors.white.withValues(alpha: 0.45));
        c.drawCircle(
          pos,
          r,
          Paint()
            ..color = Colors.redAccent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      } else {
        final r = cursorRadius.clamp(3.0, 18.0);
        c.drawCircle(pos, r, Paint()..color = cursorColor.withValues(alpha: 0.45));
        c.drawCircle(
          pos,
          r + 2.5,
          Paint()
            ..color = cursorColor.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant StylusHoverAndLaserPainter old) => true;
}

// ───────────────────────── S Pen Settings Sheet ─────────────────────────

Future<void> showStylusSettingsSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (b) => SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          AppState.defaultStylusMode,
          AppState.stylusPalmRejection,
          AppState.stylusPressure,
          AppState.stylusSideButtonEraser,
          AppState.stylusHoverCursor,
        ]),
        builder: (_, _) {
          final cs = Theme.of(b).colorScheme;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const ToolThumb(ThumbKind.sPen, size: 42),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('إعدادات قلم سامسونج S Pen', 'Samsung S Pen settings'), style: const TextStyle(fontSize: 16.5)),
                    Text(
                      tr('يتكيف التطبيق تلقائياً مع القلم في PDF وOffice والكتب والصور',
                          'Adapts PDF, Office, EPUB & Image viewers for S Pen'),
                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  ]),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
              ]),
              const Divider(),
              Text(tr('الوضع الافتراضي عند تفعيل أداة القلم', 'Default mode when S Pen tool opens'),
                  style: const TextStyle(fontSize: 13.5)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in StylusMode.values)
                  ChoiceChip(
                    avatar: Icon(stylusModeIcon(m), size: 17),
                    label: Text(stylusModeLabel(m)),
                    selected: AppState.defaultStylusMode.value == m,
                    onSelected: (_) => AppState.setDefaultStylusMode(m),
                  ),
              ]),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.back_hand_rounded, color: cs.primary),
                title: Text(tr('رفض راحة اليد (القلم يكتب والإصبع يتنقل)', 'Palm rejection (pen writes, finger scrolls)')),
                subtitle: Text(tr('يمنع لمسات اليد أو الأصابع من الرسم أثناء استخدام القلم',
                    'Blocks finger/palm marks while letting fingers pan & zoom')),
                value: AppState.stylusPalmRejection.value,
                onChanged: AppState.setStylusPalmRejection,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.line_weight_rounded, color: cs.primary),
                title: Text(tr('حساسية ضغط القلم', 'Pressure sensitivity')),
                subtitle: Text(tr('يتغير سمك الخط تلقائياً حسب قوة ضغط سن S Pen',
                    'Line thickness adapts smoothly to S Pen tip pressure')),
                value: AppState.stylusPressure.value,
                onChanged: AppState.setStylusPressure,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.cleaning_services_rounded, color: cs.primary),
                title: Text(tr('زر القلم الجانبي للمسح الفوري', 'S Pen side-button instant eraser')),
                subtitle: Text(tr('اضغط زر القلم الجانبي أو اقلب القلم ليتحول لممحاة فوراً',
                    'Hold the S Pen side button (or invert tip) to erase instantly')),
                value: AppState.stylusSideButtonEraser.value,
                onChanged: AppState.setStylusSideButtonEraser,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.adjust_rounded, color: cs.primary),
                title: Text(tr('مؤشر القلم العائم (Hover)', 'Hover cursor preview')),
                subtitle: Text(tr('يعرض نقطة معاينة عند تقريب القلم من شاشة التابلت',
                    'Shows floating tip dot when hovering S Pen above the screen')),
                value: AppState.stylusHoverCursor.value,
                onChanged: AppState.setStylusHoverCursor,
              ),
            ]),
          );
        },
      ),
    ),
  );
}

// ───────────────────────── Adaptive S Pen Toolbar ─────────────────────────

const kStylusPalette = <Color>[
  Color(0xFF1565C0),
  Color(0xFF000000),
  Color(0xFFE53935),
  Color(0xFF2E7D32),
  Color(0xFFFB8C00),
  Color(0xFF8E24AA),
  Color(0xFF00897B),
  Color(0xFFFDD835),
  Color(0xFFFFFFFF),
];

class StylusAdaptiveBar extends StatelessWidget {
  final StylusMode mode;
  final ValueChanged<StylusMode> onModeChanged;
  final List<StylusMode> availableModes;
  final Color color;
  final ValueChanged<Color> onColorChanged;
  final double strokeWidth;
  final ValueChanged<double> onStrokeWidthChanged;
  final bool stylusDetected;
  final bool canUndo;
  final bool canRedo;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onClear;
  final VoidCallback? onExportOrSave;
  final String? exportLabel;
  final VoidCallback? onClose;

  const StylusAdaptiveBar({
    required this.mode,
    required this.onModeChanged,
    this.availableModes = StylusMode.values,
    required this.color,
    required this.onColorChanged,
    required this.strokeWidth,
    required this.onStrokeWidthChanged,
    this.stylusDetected = false,
    this.canUndo = false,
    this.canRedo = false,
    this.onUndo,
    this.onRedo,
    this.onClear,
    this.onExportOrSave,
    this.exportLabel,
    this.onClose,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final showStyleRow = mode == StylusMode.write || mode == StylusMode.highlight || mode == StylusMode.laser;
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.stylusPalmRejection,
      builder: (_, palmOn, _) => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: cs.primaryContainer.withValues(alpha: 0.36),
          border: Border(bottom: BorderSide(color: cs.primary.withValues(alpha: 0.35))),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: stylusDetected ? const Color(0xFF0288D1) : cs.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.draw_rounded, size: 16, color: stylusDetected ? Colors.white : cs.primary),
                  const SizedBox(width: 4),
                  Text(
                    stylusDetected ? 'S Pen ✓' : 'S Pen',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: stylusDetected ? Colors.white : cs.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 6),
              for (final m in availableModes)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(stylusModeIcon(m), size: 16),
                    label: Text(stylusModeLabel(m), style: const TextStyle(fontSize: 11.5)),
                    selected: mode == m,
                    onSelected: (_) {
                      onModeChanged(m);
                      notifyCmd(context, stylusModeDesc(m), icon: stylusModeIcon(m));
                    },
                  ),
                ),
              const SizedBox(width: 4),
              FilterChip(
                visualDensity: VisualDensity.compact,
                selected: palmOn,
                showCheckmark: false,
                avatar: Icon(
                  palmOn ? Icons.back_hand_rounded : Icons.touch_app_rounded,
                  size: 16,
                  color: palmOn ? cs.primary : Colors.grey,
                ),
                label: Text(
                  palmOn ? tr('القلم فقط', 'Pen only') : tr('قلم وإصبع', 'Pen+Touch'),
                  style: const TextStyle(fontSize: 11),
                ),
                onSelected: (v) {
                  AppState.setStylusPalmRejection(v);
                  notifyCmd(
                    context,
                    v
                        ? tr('تم تفعيل رفض راحة اليد: القلم للكتابة والإصبع للتنقل', 'Palm rejection ON')
                        : tr('يمكن الكتابة بالإصبع والقلم معاً', 'Drawing with finger & pen enabled'),
                    icon: v ? Icons.back_hand_rounded : Icons.touch_app_rounded,
                  );
                },
              ),
              IconButton(
                tooltip: tr('إعدادات S Pen', 'S Pen settings'),
                icon: const Icon(Icons.tune_rounded, size: 19),
                visualDensity: VisualDensity.compact,
                onPressed: () => showStylusSettingsSheet(context),
              ),
              if (onClose != null)
                IconButton(
                  tooltip: tr('إخفاء شريط القلم', 'Hide S Pen bar'),
                  icon: const Icon(Icons.close, size: 19),
                  visualDensity: VisualDensity.compact,
                  onPressed: onClose,
                ),
            ]),
          ),
          if (showStyleRow || onExportOrSave != null || canUndo || canRedo || onClear != null)
            Container(
              width: double.infinity,
              color: cs.surface.withValues(alpha: 0.7),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  if (showStyleRow) ...[
                    for (final c in kStylusPalette)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: GestureDetector(
                          onTap: () => onColorChanged(c),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: color == c ? cs.primary : Colors.grey.shade400,
                                width: color == c ? 2.6 : 1.0,
                              ),
                            ),
                            child: color == c
                                ? Icon(
                                    Icons.check,
                                    size: 13,
                                    color: c.computeLuminance() > 0.6 ? Colors.black : Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    if (mode != StylusMode.laser) ...[
                      Icon(Icons.line_weight_rounded, size: 16, color: cs.onSurfaceVariant),
                      SizedBox(
                        width: 110,
                        child: Slider(
                          min: mode == StylusMode.highlight ? 8 : 1.5,
                          max: mode == StylusMode.highlight ? 34 : 16,
                          value: strokeWidth.clamp(
                            mode == StylusMode.highlight ? 8.0 : 1.5,
                            mode == StylusMode.highlight ? 34.0 : 16.0,
                          ),
                          onChanged: onStrokeWidthChanged,
                        ),
                      ),
                    ],
                  ],
                  if (onUndo != null)
                    IconButton(
                      tooltip: tr('تراجع', 'Undo'),
                      icon: const Icon(Icons.undo, size: 19),
                      visualDensity: VisualDensity.compact,
                      onPressed: canUndo ? onUndo : null,
                    ),
                  if (onRedo != null)
                    IconButton(
                      tooltip: tr('إعادة', 'Redo'),
                      icon: const Icon(Icons.redo, size: 19),
                      visualDensity: VisualDensity.compact,
                      onPressed: canRedo ? onRedo : null,
                    ),
                  if (onClear != null)
                    IconButton(
                      tooltip: tr('مسح كتابات الصفحة', 'Clear ink'),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 19, color: Colors.red),
                      visualDensity: VisualDensity.compact,
                      onPressed: onClear,
                    ),
                  if (onExportOrSave != null) ...[
                    const SizedBox(width: 4),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      ),
                      icon: const Icon(Icons.save_alt_rounded, size: 16),
                      label: Text(exportLabel ?? tr('حفظ / تصدير', 'Export'), style: const TextStyle(fontSize: 11.5)),
                      onPressed: onExportOrSave,
                    ),
                  ],
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

// ───────────────────────── Universal S Pen Layer Model & Persistence ─────────────────────────

class StylusLayerStroke {
  final List<Offset> pts; // normalized 0..1 within viewport
  final List<double> pressures;
  final Color color;
  final double widthPx;
  final bool highlight;

  StylusLayerStroke({
    required this.pts,
    required this.pressures,
    required this.color,
    required this.widthPx,
    this.highlight = false,
  });

  StylusLayerStroke clone() => StylusLayerStroke(
        pts: List<Offset>.from(pts),
        pressures: List<double>.from(pressures),
        color: color,
        widthPx: widthPx,
        highlight: highlight,
      );

  Map<String, dynamic> toJson() => {
        'pts': pts.map((o) => {'x': o.dx, 'y': o.dy}).toList(),
        'pr': pressures,
        'c': color.toARGB32(),
        'w': widthPx,
        'h': highlight,
      };

  static StylusLayerStroke fromJson(Map<String, dynamic> m) => StylusLayerStroke(
        pts: (m['pts'] as List? ?? const [])
            .map((e) => Offset(((e as Map)['x'] as num).toDouble(), (e['y'] as num).toDouble()))
            .toList(),
        pressures: (m['pr'] as List? ?? const []).map((e) => (e as num).toDouble()).toList(),
        color: Color((m['c'] as num?)?.toInt() ?? 0xFF1565C0),
        widthPx: (m['w'] as num?)?.toDouble() ?? 3.5,
        highlight: m['h'] == true,
      );
}

class StylusLayerNote {
  final Offset normPos;
  String text;
  Color color;
  StylusLayerNote({required this.normPos, required this.text, this.color = const Color(0xFFFFF59D)});

  StylusLayerNote clone() => StylusLayerNote(normPos: normPos, text: text, color: color);

  Map<String, dynamic> toJson() => {
        'x': normPos.dx,
        'y': normPos.dy,
        't': text,
        'c': color.toARGB32(),
      };

  static StylusLayerNote fromJson(Map<String, dynamic> m) => StylusLayerNote(
        normPos: Offset((m['x'] as num?)?.toDouble() ?? 0.5, (m['y'] as num?)?.toDouble() ?? 0.5),
        text: m['t'] as String? ?? '',
        color: Color((m['c'] as num?)?.toInt() ?? 0xFFFFF59D),
      );
}

class StylusLayerData {
  final List<StylusLayerStroke> strokes;
  final List<StylusLayerNote> notes;
  StylusLayerData({List<StylusLayerStroke>? strokes, List<StylusLayerNote>? notes})
      : strokes = strokes ?? [],
        notes = notes ?? [];
  StylusLayerData clone() => StylusLayerData(
        strokes: strokes.map((s) => s.clone()).toList(),
        notes: notes.map((n) => n.clone()).toList(),
      );
}

String _layerKeyHash(String key) {
  var h1 = 0x811c9dc5;
  var h2 = 0x050c5d1f;
  for (var i = 0; i < key.length; i++) {
    final c = key.codeUnitAt(i);
    h1 ^= c;
    h1 = (h1 * 0x01000193) & 0x7fffffff;
    h2 ^= (c + i * 7);
    h2 = (h2 * 0x01000193) & 0x7fffffff;
  }
  return '${h1.toRadixString(36)}_${h2.toRadixString(36)}';
}

class StylusLayerStore {
  static Future<File> _fileFor(String filePath, String sectionKey) async {
    final sup = await getApplicationSupportDirectory();
    final dir = Directory(p.join(sup.path, 'va_stylus_layers'));
    await dir.create(recursive: true);
    return File(p.join(dir.path, '${_layerKeyHash('$filePath::$sectionKey')}.json'));
  }

  static Future<StylusLayerData> load(String filePath, String sectionKey) async {
    try {
      final f = await _fileFor(filePath, sectionKey);
      if (!await f.exists()) return StylusLayerData();
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return StylusLayerData(
        strokes: (m['strokes'] as List? ?? const [])
            .map((e) => StylusLayerStroke.fromJson(e as Map<String, dynamic>))
            .toList(),
        notes: (m['notes'] as List? ?? const [])
            .map((e) => StylusLayerNote.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    } catch (_) {
      return StylusLayerData();
    }
  }

  static Future<void> save(String filePath, String sectionKey, StylusLayerData data) async {
    try {
      final f = await _fileFor(filePath, sectionKey);
      if (data.strokes.isEmpty && data.notes.isEmpty) {
        if (await f.exists()) await f.delete();
        return;
      }
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'strokes': data.strokes.map((s) => s.toJson()).toList(),
          'notes': data.notes.map((n) => n.toJson()).toList(),
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {}
  }
}

void paintStylusLayerStrokes(Canvas c, Size s, List<StylusLayerStroke> strokes) {
  for (final st in strokes) {
    if (st.pts.isEmpty) continue;
    final col = st.highlight ? st.color.withValues(alpha: 0.34) : st.color;
    final baseW = st.widthPx;
    if (st.pts.length == 1) {
      final pr = st.pressures.isNotEmpty ? st.pressures.first : 1.0;
      c.drawCircle(
        Offset(st.pts.first.dx * s.width, st.pts.first.dy * s.height),
        (baseW * pr * 0.5).clamp(1.0, 40.0),
        Paint()..color = col,
      );
      continue;
    }
    if (!st.highlight && st.pressures.length == st.pts.length) {
      for (var i = 1; i < st.pts.length; i++) {
        final p0 = Offset(st.pts[i - 1].dx * s.width, st.pts[i - 1].dy * s.height);
        final p1 = Offset(st.pts[i].dx * s.width, st.pts[i].dy * s.height);
        final pr = ((st.pressures[i - 1] + st.pressures[i]) * 0.5).clamp(0.4, 2.0);
        c.drawLine(
          p0,
          p1,
          Paint()
            ..color = col
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = (baseW * pr).clamp(1.0, 32.0),
        );
      }
    } else {
      final path = Path()..moveTo(st.pts.first.dx * s.width, st.pts.first.dy * s.height);
      for (final q in st.pts.skip(1)) {
        path.lineTo(q.dx * s.width, q.dy * s.height);
      }
      c.drawPath(
        path,
        Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeCap = st.highlight ? StrokeCap.square : StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = baseW,
      );
    }
  }
}

class _LayerCanvasPainter extends CustomPainter {
  final List<StylusLayerStroke> strokes;
  _LayerCanvasPainter(this.strokes);

  @override
  void paint(Canvas c, Size s) => paintStylusLayerStrokes(c, s, strokes);

  @override
  bool shouldRepaint(covariant _LayerCanvasPainter old) => true;
}

Uint8List _encodeRgbaPng(List<dynamic> args) {
  final im = img.Image.fromBytes(
    width: args[1] as int,
    height: args[2] as int,
    bytes: (args[0] as Uint8List).buffer,
    order: img.ChannelOrder.rgba,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodePng(im));
}

Uint8List _encodeRgbaJpgForPdf(List<dynamic> args) {
  final im = img.Image.fromBytes(
    width: args[1] as int,
    height: args[2] as int,
    bytes: (args[0] as Uint8List).buffer,
    order: img.ChannelOrder.rgba,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(im.convert(numChannels: 3), quality: 90));
}

// ───────────────────────── Universal S Pen Workspace (Office / EPUB / Code) ─────────────────────────

/// Wraps any Office, EPUB, or Code viewer with a persistent, pressure-sensitive S Pen ink,
/// highlighter, side-button eraser, sticky note, hover cursor, fading laser pointer,
/// palm-rejection layer, and 1-tap PNG / PDF export.
class StylusSmartWorkspace extends StatefulWidget {
  final String filePath;
  final String sectionKey;
  final bool barVisible;
  final StylusMode mode;
  final ValueChanged<StylusMode> onModeChanged;
  final VoidCallback onCloseBar;
  final Widget child;

  const StylusSmartWorkspace({
    required this.filePath,
    required this.sectionKey,
    required this.barVisible,
    required this.mode,
    required this.onModeChanged,
    required this.onCloseBar,
    required this.child,
    super.key,
  });

  @override
  State<StylusSmartWorkspace> createState() => _StylusSmartWorkspaceState();
}

class _StylusSmartWorkspaceState extends State<StylusSmartWorkspace> {
  final _boundaryKey = GlobalKey();
  final _paintRev = ValueNotifier<int>(0);
  StylusLayerData _data = StylusLayerData();
  final List<StylusLayerData> _undo = [];
  final List<StylusLayerData> _redo = [];
  final List<LaserTrailPoint> _laserPts = [];
  Timer? _laserTimer;
  Timer? _saveTimer;

  Color _penColor = const Color(0xFF1565C0);
  Color _hlColor = const Color(0xFFFDD835);
  Color _laserColor = const Color(0xFFFF1744);
  double _penW = 3.5;
  double _hlW = 18.0;

  bool _stylusDetected = false;
  bool _isSideEraserDown = false;
  double _lastPressure = 1.0;
  Offset? _hoverLocal;
  StylusLayerStroke? _activeStroke;
  bool _undoPushedForDrag = false;

  @override
  void initState() {
    super.initState();
    _loadLayer();
  }

  @override
  void didUpdateWidget(covariant StylusSmartWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath || oldWidget.sectionKey != widget.sectionKey) {
      _undo.clear();
      _redo.clear();
      _loadLayer();
    }
  }

  @override
  void dispose() {
    _laserTimer?.cancel();
    _saveTimer?.cancel();
    _paintRev.dispose();
    super.dispose();
  }

  Future<void> _loadLayer() async {
    final loaded = await StylusLayerStore.load(widget.filePath, widget.sectionKey);
    if (!mounted) return;
    setState(() => _data = loaded);
    _paintRev.value++;
  }

  void _schedulePersist() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 220), () {
      StylusLayerStore.save(widget.filePath, widget.sectionKey, _data);
    });
  }

  void _pushUndo() {
    _undo.add(_data.clone());
    if (_undo.length > 40) _undo.removeAt(0);
    _redo.clear();
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _redo.add(_data.clone());
    setState(() => _data = _undo.removeLast());
    _paintRev.value++;
    _schedulePersist();
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _undo.add(_data.clone());
    setState(() => _data = _redo.removeLast());
    _paintRev.value++;
    _schedulePersist();
  }

  void _clearLayer() async {
    if (_data.strokes.isEmpty && _data.notes.isEmpty) return;
    final ok = await confirmCmd(
      context,
      title: tr('مسح كتابات القلم', 'Clear S Pen ink'),
      desc: tr('سيتم مسح كتابات وملاحظات القلم من هذا العرض (يمكنك التراجع).',
          'Clears ink & notes on this view (undoable).'),
      icon: Icons.delete_sweep,
      danger: true,
      confirmLabel: tr('مسح', 'Clear'),
    );
    if (!ok || !mounted) return;
    _pushUndo();
    setState(() => _data = StylusLayerData());
    _paintRev.value++;
    _schedulePersist();
  }

  void _ensureLaserTimer() {
    _laserTimer ??= Timer.periodic(const Duration(milliseconds: 36), (t) {
      final now = DateTime.now();
      _laserPts.removeWhere((q) => now.difference(q.at).inMilliseconds > 1400);
      _paintRev.value++;
      if (_laserPts.isEmpty) {
        t.cancel();
        _laserTimer = null;
      }
    });
  }

  bool _hitErase(Offset norm) {
    final before = _data.strokes.length;
    _data.strokes.removeWhere((st) {
      for (final q in st.pts) {
        if ((q - norm).distance < 0.036) return true;
      }
      return false;
    });
    return _data.strokes.length != before;
  }

  Future<void> _addOrEditNote(Offset norm, {StylusLayerNote? existing}) async {
    final txt = await askText(
      context,
      existing == null ? tr('ملاحظة سريعة بالقلم', 'Quick S Pen note') : tr('تعديل الملاحظة', 'Edit note'),
      initial: existing?.text ?? '',
      hint: tr('اكتب ملاحظتك هنا...', 'Write your note...'),
    );
    if (txt == null || !mounted) return;
    if (existing != null) {
      if (txt.trim().isEmpty) {
        _pushUndo();
        setState(() => _data.notes.remove(existing));
      } else {
        _pushUndo();
        setState(() => existing.text = txt.trim());
      }
    } else if (txt.trim().isNotEmpty) {
      _pushUndo();
      setState(() => _data.notes.add(StylusLayerNote(normPos: norm, text: txt.trim())));
    }
    _schedulePersist();
  }

  Future<void> _exportAnnotated() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
            title: Text(tr('تصدير هذا العرض مع كتابات القلم كـ PDF', 'Export annotated view as PDF')),
            onTap: () => Navigator.pop(b, 'pdf'),
          ),
          ListTile(
            leading: const Icon(Icons.image, color: Colors.green),
            title: Text(tr('تصدير هذا العرض مع كتابات القلم كصورة PNG', 'Export annotated view as PNG')),
            onTap: () => Navigator.pop(b, 'png'),
          ),
        ]),
      ),
    );
    if (choice == null || !mounted) return;

    final saved = await busy<SafeSaveResult>(context, (st) async {
      st(tr('جاري التقاط وتجهيز الملف...', 'Rendering annotated view...'));
      final boundary = _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw 'Render boundary unavailable';
      final image = await boundary.toImage(pixelRatio: 2.0);
      final w = image.width, h = image.height;
      final bd = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      image.dispose();
      final outDir = await outDirPath();
      final base = p.basenameWithoutExtension(widget.filePath);

      if (choice == 'png') {
        final png = await compute(_encodeRgbaPng, [bd.buffer.asUint8List(), w, h]);
        final dst = await uniquePath(outDir, '${base}_spen.png');
        await File(dst).writeAsBytes(png, flush: true);
        loadIndex(silent: true);
        return SafeSaveResult(path: dst);
      }

      final jpg = await compute(_encodeRgbaJpgForPdf, [bd.buffer.asUint8List(), w, h]);
      final pw = 595.0;
      final ph = (pw * h / math.max(1, w)).clamp(200.0, 1400.0);
      final doc = await jpegPage(jpg, pw, ph, 'spen_exp_${DateTime.now().microsecondsSinceEpoch}');
      final dst = await uniquePath(outDir, '${base}_spen.pdf');
      return streamSavePdfDocument(
        doc: doc,
        target: PdfSaveTarget(path: dst, overwrite: false),
        onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
      );
    });

    if (saved != null && mounted) {
      savedSnack(context, saved.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = switch (widget.mode) {
      StylusMode.highlight => _hlColor,
      StylusMode.laser => _laserColor,
      _ => _penColor,
    };
    final activeW = widget.mode == StylusMode.highlight ? _hlW : _penW;
    final drawActive = widget.barVisible &&
        (widget.mode == StylusMode.write ||
            widget.mode == StylusMode.highlight ||
            widget.mode == StylusMode.eraser ||
            widget.mode == StylusMode.laser ||
            widget.mode == StylusMode.note);

    return ValueListenableBuilder<bool>(
      valueListenable: AppState.stylusPalmRejection,
      builder: (_, palmOn, _) => Column(children: [
        if (widget.barVisible)
          StylusAdaptiveBar(
            mode: widget.mode,
            onModeChanged: widget.onModeChanged,
            color: activeColor,
            onColorChanged: (c) => setState(() {
              if (widget.mode == StylusMode.highlight) {
                _hlColor = c;
              } else if (widget.mode == StylusMode.laser) {
                _laserColor = c;
              } else {
                _penColor = c;
              }
            }),
            strokeWidth: activeW,
            onStrokeWidthChanged: (v) => setState(() {
              if (widget.mode == StylusMode.highlight) {
                _hlW = v;
              } else {
                _penW = v;
              }
            }),
            stylusDetected: _stylusDetected,
            canUndo: _undo.isNotEmpty,
            canRedo: _redo.isNotEmpty,
            onUndo: _doUndo,
            onRedo: _doRedo,
            onClear: (_data.strokes.isNotEmpty || _data.notes.isNotEmpty) ? _clearLayer : null,
            onExportOrSave: _exportAnnotated,
            exportLabel: tr('حفظ PDF/صورة', 'Export PDF/PNG'),
            onClose: widget.onCloseBar,
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (_, constraints) {
              final size = constraints.biggest;
              Offset normOf(Offset local) => Offset(
                    (local.dx / math.max(1.0, size.width)).clamp(0.0, 1.0),
                    (local.dy / math.max(1.0, size.height)).clamp(0.0, 1.0),
                  );

              return Listener(
                behavior: HitTestBehavior.translucent,
                onPointerHover: (e) {
                  if (isStylusEvent(e) || AppState.stylusHoverCursor.value) {
                    if (isStylusEvent(e) && !_stylusDetected) {
                      setState(() => _stylusDetected = true);
                    }
                    _hoverLocal = e.localPosition;
                    _isSideEraserDown = isStylusEraserEvent(e);
                    _paintRev.value++;
                  }
                },
                onPointerDown: (e) {
                  if (isStylusEvent(e) && !_stylusDetected) {
                    setState(() => _stylusDetected = true);
                  }
                  _lastPressure = normalizeStylusPressure(e);
                  _isSideEraserDown = isStylusEraserEvent(e);
                },
                onPointerMove: (e) {
                  _lastPressure = normalizeStylusPressure(e);
                  _isSideEraserDown = isStylusEraserEvent(e);
                },
                onPointerUp: (_) {
                  _isSideEraserDown = false;
                  _hoverLocal = null;
                  _paintRev.value++;
                },
                onPointerCancel: (_) {
                  _isSideEraserDown = false;
                  _hoverLocal = null;
                  _paintRev.value++;
                },
                child: RepaintBoundary(
                  key: _boundaryKey,
                  child: Stack(fit: StackFit.expand, children: [
                    widget.child,
                    // Persisted S Pen ink + sticky note badges
                    IgnorePointer(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _paintRev,
                        builder: (_, _, _) => CustomPaint(
                          painter: _LayerCanvasPainter(_data.strokes),
                          size: size,
                        ),
                      ),
                    ),
                    // Interactive sticky notes
                    for (final n in _data.notes)
                      Positioned(
                        left: (n.normPos.dx * size.width - 18).clamp(4.0, math.max(4.0, size.width - 44)),
                        top: (n.normPos.dy * size.height - 18).clamp(4.0, math.max(4.0, size.height - 44)),
                        child: GestureDetector(
                          onTap: () => _addOrEditNote(n.normPos, existing: n),
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 160),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: n.color,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.amber.shade700, width: 1.4),
                              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 4)],
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.sticky_note_2, size: 14, color: Colors.black87),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  n.text,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.black87, fontSize: 11),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    // Hover cursor & fading laser pointer
                    IgnorePointer(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _paintRev,
                        builder: (_, _, _) => CustomPaint(
                          painter: StylusHoverAndLaserPainter(
                            hoverLocalPos: _hoverLocal,
                            cursorColor: activeColor,
                            cursorRadius: activeW * 0.5,
                            isEraserCursor: widget.mode == StylusMode.eraser || _isSideEraserDown,
                            isLaserCursor: widget.mode == StylusMode.laser,
                            laserPoints: _laserPts,
                            laserColor: _laserColor,
                            showHover: widget.barVisible && AppState.stylusHoverCursor.value,
                          ),
                          size: size,
                        ),
                      ),
                    ),
                    // Active S Pen gesture layer (passes finger touches straight through when palmOn is true!)
                    if (drawActive)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        dragStartBehavior: DragStartBehavior.down,
                        supportedDevices: palmOn
                            ? const {
                                PointerDeviceKind.stylus,
                                PointerDeviceKind.invertedStylus,
                                PointerDeviceKind.mouse,
                              }
                            : null,
                        onTapUp: (d) {
                          if (widget.mode == StylusMode.note) {
                            _addOrEditNote(normOf(d.localPosition));
                          } else if (widget.mode == StylusMode.eraser || _isSideEraserDown) {
                            if (_hitErase(normOf(d.localPosition))) {
                              _pushUndo();
                              _paintRev.value++;
                              _schedulePersist();
                            }
                          }
                        },
                        onPanStart: (d) {
                          final norm = normOf(d.localPosition);
                          _undoPushedForDrag = false;
                          if (widget.mode == StylusMode.laser) {
                            _laserPts.add(LaserTrailPoint(norm, DateTime.now()));
                            _ensureLaserTimer();
                            _paintRev.value++;
                            return;
                          }
                          if (widget.mode == StylusMode.eraser || _isSideEraserDown) {
                            _pushUndo();
                            _undoPushedForDrag = true;
                            if (_hitErase(norm)) _paintRev.value++;
                            return;
                          }
                          if (widget.mode == StylusMode.write || widget.mode == StylusMode.highlight) {
                            _pushUndo();
                            _undoPushedForDrag = true;
                            final st = StylusLayerStroke(
                              pts: [norm],
                              pressures: [_lastPressure],
                              color: widget.mode == StylusMode.highlight ? _hlColor : _penColor,
                              widthPx: widget.mode == StylusMode.highlight ? _hlW : _penW,
                              highlight: widget.mode == StylusMode.highlight,
                            );
                            _activeStroke = st;
                            _data.strokes.add(st);
                            _paintRev.value++;
                          }
                        },
                        onPanUpdate: (d) {
                          final norm = normOf(d.localPosition);
                          if (widget.mode == StylusMode.laser) {
                            _laserPts.add(LaserTrailPoint(norm, DateTime.now()));
                            _ensureLaserTimer();
                            _paintRev.value++;
                            return;
                          }
                          if (widget.mode == StylusMode.eraser || _isSideEraserDown) {
                            if (!_undoPushedForDrag) {
                              _pushUndo();
                              _undoPushedForDrag = true;
                            }
                            if (_hitErase(norm)) _paintRev.value++;
                            return;
                          }
                          final st = _activeStroke;
                          if (st != null) {
                            st.pts.add(norm);
                            st.pressures.add(_lastPressure);
                            _paintRev.value++;
                          }
                        },
                        onPanEnd: (_) {
                          final hadStroke = _activeStroke != null || widget.mode == StylusMode.eraser || _isSideEraserDown;
                          _activeStroke = null;
                          _undoPushedForDrag = false;
                          if (hadStroke) {
                            setState(() {});
                            _schedulePersist();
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
    );
  }
}
