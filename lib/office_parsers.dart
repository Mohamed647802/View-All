import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

bool officeHasArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

String _xmlEsc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String officeColLetter(int idx) {
  var n = idx + 1;
  final sb = StringBuffer();
  while (n > 0) {
    final rem = (n - 1) % 26;
    sb.writeCharCode(65 + rem);
    n = (n - 1) ~/ 26;
  }
  return sb.toString().split('').reversed.join();
}

int officeColIndex(String ref) {
  final letters = ref.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
  var idx = 0;
  for (var i = 0; i < letters.length; i++) {
    idx = idx * 26 + (letters.codeUnitAt(i) - 64);
  }
  return math.max(0, idx - 1);
}

int cellKey(int r, int c) => (r << 16) | (c & 0xFFFF);

String? _evAttr(XmlStartElementEvent ev, String localName) {
  for (final a in ev.attributes) {
    final n = a.name;
    if (n == localName || n.endsWith(':$localName')) return a.value;
  }
  return null;
}

String _localTag(String qualified) {
  final idx = qualified.indexOf(':');
  return idx >= 0 ? qualified.substring(idx + 1) : qualified;
}

String _cleanHex(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final h = raw.replaceAll('#', '').trim().toUpperCase();
  if (h == 'AUTO' || h == 'NONE') return '';
  if (h.length == 8) return h.substring(2);
  if (h.length == 6 && RegExp(r'^[0-9A-F]{6}$').hasMatch(h)) return h;
  return '';
}

String _extractFileToDir(ArchiveFile af, String outDir, String prefix) {
  final base = p.basename(af.name).replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final target = p.join(outDir, '${prefix}_$base');
  try {
    final f = File(target);
    f.parent.createSync(recursive: true);
    if (!f.existsSync() || f.lengthSync() == 0) {
      final out = OutputFileStream(target);
      try {
        af.writeContent(out);
      } finally {
        out.close();
      }
    }
    return target;
  } catch (_) {
    return '';
  }
}

void _addUtf8Entry(Archive arc, String name, String content) {
  final bytes = utf8.encode(content);
  arc.addFile(ArchiveFile(name, bytes.length, bytes));
}

String _normalizeZipPath(String baseDir, String target) {
  final clean = target.replaceAll('\\', '/');
  if (clean.startsWith('/')) return clean.substring(1);
  return p.posix.normalize(p.posix.join(baseDir, clean));
}

class RichDocBlock {
  /// paragraph | heading1 | heading2 | heading3 | bullet | numbered | checklist | quote | table | image | pageBreak | divider
  String kind;
  String text;
  bool bold;
  bool italic;
  bool underline;
  bool strike;
  double fontSize;
  String fontFamily;
  String textColorHex;
  String highlightHex;
  String align;
  bool? rtl;
  double lineSpacing;
  int indentLevel;
  bool checked;
  List<List<String>> tableRows;
  String tableHeaderHex;
  String imagePath;
  double imageWidthFrac;

  RichDocBlock({
    this.kind = 'paragraph',
    this.text = '',
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.fontSize = 14,
    this.fontFamily = 'Tajawal',
    this.textColorHex = '',
    this.highlightHex = '',
    this.align = 'start',
    this.rtl,
    this.lineSpacing = 1.45,
    this.indentLevel = 0,
    this.checked = false,
    this.tableRows = const [],
    this.tableHeaderHex = '1E88E5',
    this.imagePath = '',
    this.imageWidthFrac = 0.85,
  });

  RichDocBlock copy() => RichDocBlock(
        kind: kind,
        text: text,
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
        fontSize: fontSize,
        fontFamily: fontFamily,
        textColorHex: textColorHex,
        highlightHex: highlightHex,
        align: align,
        rtl: rtl,
        lineSpacing: lineSpacing,
        indentLevel: indentLevel,
        checked: checked,
        tableRows: [for (final r in tableRows) [...r]],
        tableHeaderHex: tableHeaderHex,
        imagePath: imagePath,
        imageWidthFrac: imageWidthFrac,
      );

  bool get isHeading => kind == 'heading1' || kind == 'heading2' || kind == 'heading3';
  bool get isTable => kind == 'table';
  bool get isImage => kind == 'image';
  bool get isDividerOrBreak => kind == 'pageBreak' || kind == 'divider';
}

class RichCellMeta {
  String? formula;
  bool bold;
  bool italic;
  int align;
  String textHex;
  String fillHex;
  String numFmt;
  double fontSize;

  RichCellMeta({
    this.formula,
    this.bold = false,
    this.italic = false,
    this.align = 0,
    this.textHex = '',
    this.fillHex = '',
    this.numFmt = 'general',
    this.fontSize = 12.5,
  });

  RichCellMeta copy() => RichCellMeta(
        formula: formula,
        bold: bold,
        italic: italic,
        align: align,
        textHex: textHex,
        fillHex: fillHex,
        numFmt: numFmt,
        fontSize: fontSize,
      );

  bool get isDefault =>
      (formula == null || formula!.isEmpty) &&
      !bold &&
      !italic &&
      align == 0 &&
      textHex.isEmpty &&
      fillHex.isEmpty &&
      numFmt == 'general' &&
      (fontSize - 12.5).abs() < 0.01;
}

class RichSheetData {
  String name;
  List<List<String>> rows;
  Map<int, String> formulas;
  Map<int, RichCellMeta> styles;
  Map<int, double> colWidths;
  bool freezeTopRow;
  bool freezeFirstCol;
  bool? rtl;

  RichSheetData({
    required this.name,
    required this.rows,
    Map<int, String>? formulas,
    Map<int, RichCellMeta>? styles,
    Map<int, double>? colWidths,
    this.freezeTopRow = false,
    this.freezeFirstCol = false,
    this.rtl,
  })  : formulas = formulas ?? {},
        styles = styles ?? {},
        colWidths = colWidths ?? {};

  int get maxCols {
    var m = 1;
    for (final r in rows) {
      if (r.length > m) m = r.length;
    }
    return m;
  }

  void ensureSize(int minRows, int minCols) {
    final targetCols = math.max(maxCols, minCols);
    while (rows.length < minRows) {
      rows.add(List.filled(targetCols, ''));
    }
    for (final r in rows) {
      while (r.length < targetCols) {
        r.add('');
      }
    }
  }

  RichSheetData copy() => RichSheetData(
        name: name,
        rows: [for (final r in rows) [...r]],
        formulas: Map<int, String>.from(formulas),
        styles: {for (final e in styles.entries) e.key: e.value.copy()},
        colWidths: Map<int, double>.from(colWidths),
        freezeTopRow: freezeTopRow,
        freezeFirstCol: freezeFirstCol,
        rtl: rtl,
      );
}

class RichSlideElement {
  String kind;
  String text;
  List<String> bullets;
  List<List<String>> tableRows;
  String imagePath;
  double xFrac;
  double yFrac;
  double wFrac;
  double hFrac;
  double fontSize;
  bool bold;
  bool italic;
  String align;
  String colorHex;
  String fillHex;

  RichSlideElement({
    required this.kind,
    this.text = '',
    this.bullets = const [],
    this.tableRows = const [],
    this.imagePath = '',
    this.xFrac = 0.06,
    this.yFrac = 0.08,
    this.wFrac = 0.88,
    this.hFrac = 0.25,
    this.fontSize = 18,
    this.bold = false,
    this.italic = false,
    this.align = 'start',
    this.colorHex = '',
    this.fillHex = '',
  });

  RichSlideElement copy() => RichSlideElement(
        kind: kind,
        text: text,
        bullets: [...bullets],
        tableRows: [for (final r in tableRows) [...r]],
        imagePath: imagePath,
        xFrac: xFrac,
        yFrac: yFrac,
        wFrac: wFrac,
        hFrac: hFrac,
        fontSize: fontSize,
        bold: bold,
        italic: italic,
        align: align,
        colorHex: colorHex,
        fillHex: fillHex,
      );
}

class RichSlideData {
  String title;
  List<RichSlideElement> elements;
  String bgHex;
  String themeId;
  String speakerNotes;
  String layout;

  RichSlideData({
    required this.title,
    required this.elements,
    this.bgHex = 'FFFFFF',
    this.themeId = 'classic',
    this.speakerNotes = '',
    this.layout = 'titleAndBody',
  });

  RichSlideData copy() => RichSlideData(
        title: title,
        elements: [for (final e in elements) e.copy()],
        bgHex: bgHex,
        themeId: themeId,
        speakerNotes: speakerNotes,
        layout: layout,
      );
}

class ParsedOfficeBundle {
  final String kind;
  final String sourceExt;
  final bool isLegacyReadOnlyFormat;
  final List<RichDocBlock> docBlocks;
  final String headerText;
  final String footerText;
  final String pageSize;
  final bool landscape;
  final List<RichSheetData> sheets;
  final List<RichSlideData> slides;
  final int totalRowsCount;
  final bool truncated;

  const ParsedOfficeBundle({
    required this.kind,
    required this.sourceExt,
    this.isLegacyReadOnlyFormat = false,
    this.docBlocks = const [],
    this.headerText = '',
    this.footerText = '',
    this.pageSize = 'a4',
    this.landscape = false,
    this.sheets = const [],
    this.slides = const [],
    this.totalRowsCount = 0,
    this.truncated = false,
  });
}

class ExcelFormulaEngine {
  static String formatValue(String raw, String numFmt) {
    if (numFmt == 'general' || raw.isEmpty) return raw;
    final n = double.tryParse(raw.trim());
    if (n == null || !n.isFinite) return raw;
    switch (numFmt) {
      case 'decimal':
        return _withCommas(n, 2);
      case 'currency':
        return '${_withCommas(n, 2)} ج.م';
      case 'percent':
        return '${(n * 100).toStringAsFixed(1)}%';
      case 'date':
        if (n > 20000 && n < 80000) {
          final dt = DateTime(1899, 12, 30).add(Duration(days: n.round()));
          return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        }
        return raw;
      default:
        return raw;
    }
  }

  static String _withCommas(double v, int decimals) {
    final fixed = v.toStringAsFixed(decimals);
    final parts = fixed.split('.');
    final intPart = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    return parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  }

  static String evaluate(RichSheetData sheet, int r, int c, {Set<int>? visiting}) {
    final key = cellKey(r, c);
    final f = sheet.formulas[key];
    if (f == null || f.trim().isEmpty) {
      if (r >= 0 && r < sheet.rows.length && c >= 0 && c < sheet.rows[r].length) {
        return sheet.rows[r][c];
      }
      return '';
    }
    final seen = visiting ?? <int>{};
    if (!seen.add(key)) return '#CYCLE!';
    try {
      final expr = f.trim().startsWith('=') ? f.trim().substring(1).trim() : f.trim();
      final res = _evalExpr(sheet, expr, seen);
      if (res is double) {
        if (!res.isFinite) return '#DIV/0!';
        if (res == res.roundToDouble() && res.abs() < 1e14) return res.round().toString();
        return double.parse(res.toStringAsFixed(6)).toString();
      }
      return '$res';
    } catch (_) {
      return '#ERR!';
    } finally {
      seen.remove(key);
    }
  }

  static List<String> _expandRange(RichSheetData sheet, String range, Set<int> seen) {
    final parts = range.split(':');
    if (parts.length == 1) {
      final (rr, cc) = _parseRef(parts[0]);
      if (rr == null || cc == null) return const [];
      return [evaluate(sheet, rr, cc, visiting: seen)];
    }
    final (r1, c1) = _parseRef(parts[0]);
    final (r2, c2) = _parseRef(parts[1]);
    if (r1 == null || c1 == null || r2 == null || c2 == null) return const [];
    final ra = math.max(0, math.min(r1, r2));
    final rb = math.min(sheet.rows.length - 1, math.max(r1, r2));
    final ca = math.max(0, math.min(c1, c2));
    final cb = math.max(ca, math.max(c1, c2));
    final out = <String>[];
    for (var ri = ra; ri <= rb; ri++) {
      final row = sheet.rows[ri];
      final limitC = math.min(cb, row.length - 1);
      for (var ci = ca; ci <= limitC; ci++) {
        out.add(evaluate(sheet, ri, ci, visiting: seen));
      }
    }
    return out;
  }

  static (int?, int?) _parseRef(String raw) {
    final clean = raw.replaceAll('\$', '').trim().toUpperCase();
    final m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(clean);
    if (m == null) return (null, null);
    final c = officeColIndex(m.group(1)!);
    final r = int.parse(m.group(2)!) - 1;
    return (r, c);
  }

  static List<String> _splitArgs(String s) {
    final args = <String>[];
    var depth = 0;
    var inQ = false;
    final sb = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '"') inQ = !inQ;
      if (!inQ) {
        if (ch == '(') depth++;
        if (ch == ')') depth--;
        if (ch == ',' && depth == 0) {
          args.add(sb.toString().trim());
          sb.clear();
          continue;
        }
      }
      sb.write(ch);
    }
    if (sb.isNotEmpty) args.add(sb.toString().trim());
    return args;
  }

  static List<double> _numericArgs(RichSheetData sheet, List<String> args, Set<int> seen) {
    final out = <double>[];
    for (final a in args) {
      if (a.contains(':') && RegExp(r'^\$?[A-Za-z]+\$?\d+:\$?[A-Za-z]+\$?\d+$').hasMatch(a.trim())) {
        for (final v in _expandRange(sheet, a.trim(), seen)) {
          final n = double.tryParse(v.replaceAll(',', '').trim());
          if (n != null && n.isFinite) out.add(n);
        }
      } else {
        final v = _evalExpr(sheet, a, seen);
        final n = v is double ? v : double.tryParse('$v'.replaceAll(',', '').trim());
        if (n != null && n.isFinite) out.add(n);
      }
    }
    return out;
  }

  static dynamic _evalExpr(RichSheetData sheet, String expr, Set<int> seen) {
    final e = expr.trim();
    if (e.isEmpty) return '';
    if (e.startsWith('"') && e.endsWith('"') && e.length >= 2) {
      return e.substring(1, e.length - 1).replaceAll('""', '"');
    }
    for (final op in ['<=', '>=', '<>', '!=', '=', '<', '>']) {
      final idx = _findTopLevelOp(e, op);
      if (idx > 0) {
        final l = _evalExpr(sheet, e.substring(0, idx), seen);
        final r = _evalExpr(sheet, e.substring(idx + op.length), seen);
        final ln = l is double ? l : double.tryParse('$l'.replaceAll(',', '').trim());
        final rn = r is double ? r : double.tryParse('$r'.replaceAll(',', '').trim());
        final cmp = (ln != null && rn != null) ? ln.compareTo(rn) : '$l'.toLowerCase().compareTo('$r'.toLowerCase());
        return switch (op) {
          '=' => cmp == 0 ? 1.0 : 0.0,
          '<>' || '!=' => cmp != 0 ? 1.0 : 0.0,
          '<' => cmp < 0 ? 1.0 : 0.0,
          '>' => cmp > 0 ? 1.0 : 0.0,
          '<=' => cmp <= 0 ? 1.0 : 0.0,
          _ => cmp >= 0 ? 1.0 : 0.0,
        };
      }
    }
    var idx = _findTopLevelAddSub(e);
    if (idx > 0) {
      final op = e[idx];
      final l = _toDouble(_evalExpr(sheet, e.substring(0, idx), seen));
      final r = _toDouble(_evalExpr(sheet, e.substring(idx + 1), seen));
      return op == '+' ? l + r : l - r;
    }
    idx = _findTopLevelMulDiv(e);
    if (idx > 0) {
      final op = e[idx];
      final l = _toDouble(_evalExpr(sheet, e.substring(0, idx), seen));
      final r = _toDouble(_evalExpr(sheet, e.substring(idx + 1), seen));
      return op == '*' ? l * r : (r == 0 ? double.infinity : l / r);
    }
    idx = _findTopLevelOp(e, '^');
    if (idx > 0) {
      final l = _toDouble(_evalExpr(sheet, e.substring(0, idx), seen));
      final r = _toDouble(_evalExpr(sheet, e.substring(idx + 1), seen));
      return math.pow(l, r).toDouble();
    }
    if (e.endsWith('%')) {
      return _toDouble(_evalExpr(sheet, e.substring(0, e.length - 1), seen)) / 100.0;
    }
    if (e.startsWith('(') && e.endsWith(')')) {
      return _evalExpr(sheet, e.substring(1, e.length - 1), seen);
    }
    final fnMatch = RegExp(r'^([A-Za-z_][A-Za-z0-9_]*)\((.*)\)$', dotAll: true).firstMatch(e);
    if (fnMatch != null) {
      final fn = fnMatch.group(1)!.toUpperCase();
      final args = _splitArgs(fnMatch.group(2)!);
      switch (fn) {
        case 'SUM':
          return _numericArgs(sheet, args, seen).fold<double>(0, (a, b) => a + b);
        case 'AVERAGE':
        case 'AVG':
          final ns = _numericArgs(sheet, args, seen);
          return ns.isEmpty ? 0.0 : ns.fold<double>(0, (a, b) => a + b) / ns.length;
        case 'MIN':
          final ns = _numericArgs(sheet, args, seen);
          return ns.isEmpty ? 0.0 : ns.reduce(math.min);
        case 'MAX':
          final ns = _numericArgs(sheet, args, seen);
          return ns.isEmpty ? 0.0 : ns.reduce(math.max);
        case 'COUNT':
          return _numericArgs(sheet, args, seen).length.toDouble();
        case 'COUNTA':
          var cnt = 0;
          for (final a in args) {
            if (a.contains(':') && RegExp(r'^\$?[A-Za-z]+\$?\d+:\$?[A-Za-z]+\$?\d+$').hasMatch(a)) {
              cnt += _expandRange(sheet, a, seen).where((x) => x.trim().isNotEmpty).length;
            } else if ('${_evalExpr(sheet, a, seen)}'.trim().isNotEmpty) {
              cnt++;
            }
          }
          return cnt.toDouble();
        case 'ABS':
          return args.isEmpty ? 0.0 : _toDouble(_evalExpr(sheet, args[0], seen)).abs();
        case 'ROUND':
          if (args.isEmpty) return 0.0;
          final v = _toDouble(_evalExpr(sheet, args[0], seen));
          final d = args.length > 1 ? _toDouble(_evalExpr(sheet, args[1], seen)).round().clamp(0, 10) : 0;
          final fac = math.pow(10, d);
          return (v * fac).round() / fac;
        case 'IF':
          if (args.length < 2) return '';
          final cond = _evalExpr(sheet, args[0], seen);
          final truthy = cond is double ? cond != 0 : ('$cond'.isNotEmpty && '$cond'.toUpperCase() != 'FALSE' && '$cond' != '0');
          return truthy ? _evalExpr(sheet, args[1], seen) : (args.length > 2 ? _evalExpr(sheet, args[2], seen) : '');
        case 'CONCAT':
        case 'CONCATENATE':
          final sb = StringBuffer();
          for (final a in args) {
            if (a.contains(':') && RegExp(r'^\$?[A-Za-z]+\$?\d+:\$?[A-Za-z]+\$?\d+$').hasMatch(a)) {
              sb.writeAll(_expandRange(sheet, a, seen));
            } else {
              sb.write(_evalExpr(sheet, a, seen));
            }
          }
          return sb.toString();
        case 'UPPER':
          return args.isEmpty ? '' : '${_evalExpr(sheet, args[0], seen)}'.toUpperCase();
        case 'LOWER':
          return args.isEmpty ? '' : '${_evalExpr(sheet, args[0], seen)}'.toLowerCase();
        case 'LEN':
          return args.isEmpty ? 0.0 : '${_evalExpr(sheet, args[0], seen)}'.length.toDouble();
        case 'TODAY':
          final now = DateTime.now();
          return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      }
    }
    final (rr, cc) = _parseRef(e);
    if (rr != null && cc != null) {
      final raw = evaluate(sheet, rr, cc, visiting: seen);
      final n = double.tryParse(raw.replaceAll(',', '').trim());
      return n ?? raw;
    }
    final numLit = double.tryParse(e);
    if (numLit != null) return numLit;
    return e;
  }

  static double _toDouble(dynamic v) =>
      v is double ? v : (double.tryParse('$v'.replaceAll(',', '').trim()) ?? 0.0);

  static int _findTopLevelOp(String s, String op) {
    var depth = 0;
    var inQ = false;
    for (var i = s.length - op.length; i >= 0; i--) {
      final ch = s[i];
      if (ch == '"') inQ = !inQ;
      if (inQ) continue;
      if (ch == ')') depth++;
      if (ch == '(') depth--;
      if (depth == 0 && s.startsWith(op, i)) return i;
    }
    return -1;
  }

  static int _findTopLevelAddSub(String s) {
    var depth = 0;
    var inQ = false;
    for (var i = s.length - 1; i > 0; i--) {
      final ch = s[i];
      if (ch == '"') inQ = !inQ;
      if (inQ) continue;
      if (ch == ')') depth++;
      if (ch == '(') depth--;
      if (depth == 0 && (ch == '+' || ch == '-')) {
        final prev = s[i - 1].trim();
        if (prev.isNotEmpty && !'(*+-/^=<>eE,'.contains(prev[prev.length - 1])) {
          return i;
        }
      }
    }
    return -1;
  }

  static int _findTopLevelMulDiv(String s) {
    var depth = 0;
    var inQ = false;
    for (var i = s.length - 1; i > 0; i--) {
      final ch = s[i];
      if (ch == '"') inQ = !inQ;
      if (inQ) continue;
      if (ch == ')') depth++;
      if (ch == '(') depth--;
      if (depth == 0 && (ch == '*' || ch == '/')) return i;
    }
    return -1;
  }
}

Future<ParsedOfficeBundle> parseRichOfficeFile(Map<String, String> args) async {
  final path = args['path']!;
  final mediaDir = args['tempMediaDir'] ?? Directory.systemTemp.path;
  final ext = p.extension(path).toLowerCase();

  if (ext == '.xlsx' || ext == '.xltx') return _parseXlsxStreaming(path, ext);
  if (ext == '.csv' || ext == '.tsv') return _parseDelimitedStreaming(path, ext);
  if (ext == '.ods') return _parseOdsStreaming(path, ext);
  if (ext == '.docx' || ext == '.dotx') return _parseDocxRich(path, ext, mediaDir);
  if (ext == '.odt') return _parseOdtRich(path, ext, mediaDir);
  if (ext == '.rtf') return _parseRtfArabic(path, ext);
  if (ext == '.pptx' || ext == '.potx') return _parsePptxRich(path, ext, mediaDir);
  if (ext == '.odp') return _parseOdpRich(path, ext, mediaDir);
  return _parseLegacyBinary(path, ext);
}

Future<ParsedOfficeBundle> _parseXlsxStreaming(String path, String ext) async {
  const maxRows = 100000;
  const maxCols = 256;
  var truncated = false;
  final inp = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeStream(inp);
    final shared = <String>[];
    final ssFile = arc.findFile('xl/sharedStrings.xml');
    if (ssFile != null) {
      final raw = utf8.decode(ssFile.content, allowMalformed: true);
      var inSi = false;
      var inT = false;
      var inRPh = false;
      final sb = StringBuffer();
      for (final ev in parseEvents(raw)) {
        if (ev is XmlStartElementEvent) {
          final loc = _localTag(ev.name);
          if (loc == 'si') {
            inSi = true;
            sb.clear();
          } else if (loc == 'rPh') {
            inRPh = true;
          } else if (loc == 't' && inSi && !inRPh) {
            inT = true;
          }
        } else if (ev is XmlEndElementEvent) {
          final loc = _localTag(ev.name);
          if (loc == 't') {
            inT = false;
          } else if (loc == 'rPh') {
            inRPh = false;
          } else if (loc == 'si') {
            shared.add(sb.toString());
            inSi = false;
          }
        } else if (inT && ev is XmlTextEvent) {
          sb.write(ev.value);
        } else if (inT && ev is XmlCDATAEvent) {
          sb.write(ev.value);
        }
      }
    }

    final xfMetas = <RichCellMeta>[];
    final stylesFile = arc.findFile('xl/styles.xml');
    if (stylesFile != null) {
      try {
        final sDoc = XmlDocument.parse(utf8.decode(stylesFile.content, allowMalformed: true));
        final fonts = <(bool bold, bool italic, String color, double sz)>[];
        for (final fEl in sDoc.findAllElements('font', namespace: '*')) {
          final b = fEl.findElements('b', namespace: '*').isNotEmpty;
          final it = fEl.findElements('i', namespace: '*').isNotEmpty;
          final col = _cleanHex(fEl.findElements('color', namespace: '*').firstOrNull?.getAttribute('rgb'));
          final sz = double.tryParse(fEl.findElements('sz', namespace: '*').firstOrNull?.getAttribute('val') ?? '') ?? 12.5;
          fonts.add((b, it, col, sz.clamp(8.0, 32.0)));
        }
        final fills = <String>[];
        for (final fl in sDoc.findAllElements('fill', namespace: '*')) {
          final fg = _cleanHex(fl.findAllElements('fgColor', namespace: '*').firstOrNull?.getAttribute('rgb'));
          fills.add(fg == '000000' ? '' : fg);
        }
        final cellXfsEl = sDoc.findAllElements('cellXfs', namespace: '*').firstOrNull;
        if (cellXfsEl != null) {
          for (final xf in cellXfsEl.findElements('xf', namespace: '*')) {
            final fId = int.tryParse(xf.getAttribute('fontId') ?? '') ?? 0;
            final flId = int.tryParse(xf.getAttribute('fillId') ?? '') ?? 0;
            final nfId = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;
            final alEl = xf.findElements('alignment', namespace: '*').firstOrNull;
            final horiz = alEl?.getAttribute('horizontal') ?? '';
            final align = switch (horiz) { 'right' => 1, 'center' => 2, 'left' => 3, _ => 0 };
            final nf = switch (nfId) {
              9 || 10 => 'percent',
              14 || 15 || 16 || 17 || 22 => 'date',
              2 || 4 || 44 => 'decimal',
              _ => 'general',
            };
            final font = fId < fonts.length ? fonts[fId] : (false, false, '', 12.5);
            final fill = flId >= 2 && flId < fills.length ? fills[flId] : '';
            xfMetas.add(RichCellMeta(bold: font.$1, italic: font.$2, textHex: font.$3, fillHex: fill, numFmt: nf, align: align, fontSize: font.$4));
          }
        }
      } catch (_) {}
    }

    final relTargets = <String, String>{};
    final wbRelsFile = arc.findFile('xl/_rels/workbook.xml.rels');
    if (wbRelsFile != null) {
      final rDoc = XmlDocument.parse(utf8.decode(wbRelsFile.content, allowMalformed: true));
      for (final rel in rDoc.findAllElements('Relationship', namespace: '*')) {
        final id = rel.getAttribute('Id');
        final tgt = rel.getAttribute('Target');
        if (id != null && tgt != null) relTargets[id] = _normalizeZipPath('xl', tgt);
      }
    }

    final sheetSpecs = <(String name, ArchiveFile file)>[];
    final wbFile = arc.findFile('xl/workbook.xml');
    if (wbFile != null) {
      final wbDoc = XmlDocument.parse(utf8.decode(wbFile.content, allowMalformed: true));
      for (final sh in wbDoc.findAllElements('sheet', namespace: '*')) {
        final name = sh.getAttribute('name') ?? 'Sheet ${sheetSpecs.length + 1}';
        final rid = sh.getAttribute('r:id') ?? sh.getAttribute('id', namespace: '*') ?? '';
        final tgtPath = relTargets[rid];
        final af = tgtPath != null ? arc.findFile(tgtPath) : null;
        if (af != null) sheetSpecs.add((name, af));
      }
    }
    if (sheetSpecs.isEmpty) {
      final fallbackFiles = arc.files
          .where((f) => f.isFile && RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name))
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      for (var i = 0; i < fallbackFiles.length; i++) {
        sheetSpecs.add(('Sheet ${i + 1}', fallbackFiles[i]));
      }
    }

    final sheets = <RichSheetData>[];
    var totalRowsAll = 0;
    for (final spec in sheetSpecs) {
      final rawXml = utf8.decode(spec.$2.content, allowMalformed: true);
      final rows = <List<String>>[];
      final formulas = <int, String>{};
      final styles = <int, RichCellMeta>{};
      final colWidths = <int, double>{};
      bool? rtl;
      var freezeTop = false;
      var freezeCol = false;

      var inRow = false;
      var curRowIdx = -1;
      var curCells = <int, String>{};
      var maxCInRow = -1;
      var curCellIdx = -1;
      var curCellType = '';
      var curStyleIdx = -1;
      var inV = false;
      var inT = false;
      var inF = false;
      final vBuf = StringBuffer();
      final tBuf = StringBuffer();
      final fBuf = StringBuffer();

      for (final ev in parseEvents(rawXml)) {
        if (ev is XmlStartElementEvent) {
          final loc = _localTag(ev.name);
          if (loc == 'sheetView') {
            final rv = _evAttr(ev, 'rightToLeft');
            if (rv == '1' || rv == 'true') rtl = true;
          } else if (loc == 'pane') {
            if ((double.tryParse(_evAttr(ev, 'ySplit') ?? '') ?? 0) >= 1) freezeTop = true;
            if ((double.tryParse(_evAttr(ev, 'xSplit') ?? '') ?? 0) >= 1) freezeCol = true;
          } else if (loc == 'col') {
            final mn = (int.tryParse(_evAttr(ev, 'min') ?? '') ?? 1) - 1;
            final mx = (int.tryParse(_evAttr(ev, 'max') ?? '') ?? (mn + 1)) - 1;
            final w = double.tryParse(_evAttr(ev, 'width') ?? '');
            if (w != null && w > 0) {
              for (var ci = mn; ci <= mx && ci < maxCols; ci++) {
                colWidths[ci] = (w * 8.2).clamp(64.0, 280.0);
              }
            }
          } else if (loc == 'row') {
            if (rows.length >= maxRows) {
              truncated = true;
              break;
            }
            inRow = true;
            final rAttr = int.tryParse(_evAttr(ev, 'r') ?? '');
            curRowIdx = rAttr != null ? (rAttr - 1) : rows.length;
            if (curRowIdx < 0) curRowIdx = rows.length;
            curCells = <int, String>{};
            maxCInRow = -1;
          } else if (loc == 'c' && inRow) {
            final ref = _evAttr(ev, 'r') ?? '';
            curCellIdx = ref.isNotEmpty ? officeColIndex(ref) : (maxCInRow + 1);
            curCellType = _evAttr(ev, 't') ?? '';
            curStyleIdx = int.tryParse(_evAttr(ev, 's') ?? '') ?? -1;
            vBuf.clear();
            tBuf.clear();
            fBuf.clear();
          } else if (loc == 'v' && inRow) {
            inV = true;
          } else if (loc == 't' && inRow) {
            inT = true;
          } else if (loc == 'f' && inRow) {
            inF = true;
          }
        } else if (ev is XmlEndElementEvent) {
          final loc = _localTag(ev.name);
          if (loc == 'v') {
            inV = false;
          } else if (loc == 't') {
            inT = false;
          } else if (loc == 'f') {
            inF = false;
          } else if (loc == 'c' && inRow) {
            if (curCellIdx >= 0 && curCellIdx < maxCols) {
              String val = '';
              if (curCellType == 's') {
                final sIdx = int.tryParse(vBuf.toString().trim());
                if (sIdx != null && sIdx >= 0 && sIdx < shared.length) val = shared[sIdx];
              } else if (curCellType == 'inlineStr' || curCellType == 'str') {
                val = tBuf.isNotEmpty ? tBuf.toString() : vBuf.toString();
              } else if (curCellType == 'b') {
                val = vBuf.toString().trim() == '1' ? 'TRUE' : 'FALSE';
              } else {
                val = vBuf.toString();
              }
              final formulaStr = fBuf.toString().trim();
              if (formulaStr.isNotEmpty) formulas[cellKey(rows.length, curCellIdx)] = formulaStr;
              if (curStyleIdx >= 0 && curStyleIdx < xfMetas.length && !xfMetas[curStyleIdx].isDefault) {
                styles[cellKey(rows.length, curCellIdx)] = xfMetas[curStyleIdx].copy();
              }
              curCells[curCellIdx] = val;
              if (curCellIdx > maxCInRow) maxCInRow = curCellIdx;
            }
          } else if (loc == 'row' && inRow) {
            inRow = false;
            rows.add(maxCInRow >= 0 ? [for (var k = 0; k <= maxCInRow; k++) curCells[k] ?? ''] : ['']);
          }
        } else if (ev is XmlTextEvent) {
          if (inV) vBuf.write(ev.value);
          if (inT) tBuf.write(ev.value);
          if (inF) fBuf.write(ev.value);
        } else if (ev is XmlCDATAEvent) {
          if (inV) vBuf.write(ev.value);
          if (inT) tBuf.write(ev.value);
          if (inF) fBuf.write(ev.value);
        }
      }
      while (rows.isNotEmpty && rows.last.every((c) => c.isEmpty)) {
        rows.removeLast();
      }
      if (rows.isEmpty) rows.add(['', '', '']);
      totalRowsAll += rows.length;
      sheets.add(RichSheetData(
        name: spec.$1,
        rows: rows,
        formulas: formulas,
        styles: styles,
        colWidths: colWidths,
        freezeTopRow: freezeTop,
        freezeFirstCol: freezeCol,
        rtl: rtl,
      ));
    }

    return ParsedOfficeBundle(
      kind: 'excel',
      sourceExt: ext,
      sheets: sheets,
      totalRowsCount: totalRowsAll,
      truncated: truncated,
    );
  } finally {
    await inp.close();
  }
}

Future<ParsedOfficeBundle> _parseDelimitedStreaming(String path, String ext) async {
  const maxRows = 100000;
  var truncated = false;
  final f = File(path);
  final rawLen = await f.length();
  final toRead = math.min(rawLen, 24 * 1024 * 1024);
  if (rawLen > toRead) truncated = true;
  final raf = await f.open(mode: FileMode.read);
  Uint8List bytes;
  try {
    bytes = await raf.read(toRead);
  } finally {
    await raf.close().catchError((_) {});
  }
  var content = utf8.decode(bytes, allowMalformed: true);
  if (content.startsWith('\uFEFF')) content = content.substring(1);

  String delim = ext == '.tsv' ? '\t' : ',';
  if (ext != '.tsv') {
    final firstLine = content.split('\n').first;
    final commas = ','.allMatches(firstLine).length;
    final semis = ';'.allMatches(firstLine).length;
    final tabs = '\t'.allMatches(firstLine).length;
    if (tabs > commas && tabs > semis) {
      delim = '\t';
    } else if (semis > commas) {
      delim = ';';
    }
  }

  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  for (var i = 0; i < content.length; i++) {
    final ch = content[i];
    if (ch == '"') {
      if (inQ && i + 1 < content.length && content[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        inQ = !inQ;
      }
    } else if (ch == delim && !inQ) {
      row.add(cell.toString());
      cell.clear();
    } else if ((ch == '\n' || ch == '\r') && !inQ) {
      if (ch == '\r' && i + 1 < content.length && content[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      if (row.any((c) => c.isNotEmpty)) {
        rows.add(row);
        if (rows.length >= maxRows) {
          truncated = true;
          break;
        }
      }
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString());
  if (row.any((c) => c.isNotEmpty) && rows.length < maxRows) rows.add(row);
  if (rows.isEmpty) rows.add(['', '', '']);

  return ParsedOfficeBundle(
    kind: 'excel',
    sourceExt: ext,
    sheets: [RichSheetData(name: p.basenameWithoutExtension(path), rows: rows)],
    totalRowsCount: rows.length,
    truncated: truncated,
  );
}

Future<ParsedOfficeBundle> _parseOdsStreaming(String path, String ext) async {
  const maxRows = 50000;
  final inp = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeStream(inp);
    final contentFile = arc.findFile('content.xml');
    if (contentFile == null) {
      return ParsedOfficeBundle(kind: 'excel', sourceExt: ext, sheets: [RichSheetData(name: 'Sheet 1', rows: [['']])]);
    }
    final xmlRaw = utf8.decode(contentFile.content, allowMalformed: true);
    final sheets = <RichSheetData>[];
    var totalRows = 0;

    String? sheetName;
    var rows = <List<String>>[];
    var curRow = <String>[];
    var repeatCols = 1;
    var inCell = false;
    var inP = false;
    final pBuf = StringBuffer();

    for (final ev in parseEvents(xmlRaw)) {
      if (ev is XmlStartElementEvent) {
        final loc = _localTag(ev.name);
        if (loc == 'table') {
          sheetName = _evAttr(ev, 'name') ?? 'Sheet ${sheets.length + 1}';
          rows = [];
        } else if (loc == 'table-row' && sheetName != null) {
          curRow = [];
        } else if (loc == 'table-cell' && sheetName != null) {
          inCell = true;
          repeatCols = (int.tryParse(_evAttr(ev, 'number-columns-repeated') ?? '') ?? 1).clamp(1, 64);
          pBuf.clear();
        } else if (loc == 'p' && inCell) {
          inP = true;
        }
      } else if (ev is XmlEndElementEvent) {
        final loc = _localTag(ev.name);
        if (loc == 'p' && inP) {
          inP = false;
          if (pBuf.isNotEmpty) pBuf.write('\n');
        } else if (loc == 'table-cell' && inCell) {
          inCell = false;
          final txt = pBuf.toString().trim();
          for (var k = 0; k < repeatCols && curRow.length < 128; k++) {
            curRow.add(txt);
          }
        } else if (loc == 'table-row' && sheetName != null) {
          if (curRow.any((c) => c.isNotEmpty) && rows.length < maxRows) {
            while (curRow.isNotEmpty && curRow.last.isEmpty) {
              curRow.removeLast();
            }
            rows.add(curRow);
          }
        } else if (loc == 'table' && sheetName != null) {
          if (rows.isEmpty) rows = [['', '']];
          totalRows += rows.length;
          sheets.add(RichSheetData(name: sheetName, rows: rows));
          sheetName = null;
        }
      } else if (inP && ev is XmlTextEvent) {
        pBuf.write(ev.value);
      }
    }
    if (sheets.isEmpty) sheets.add(RichSheetData(name: 'Sheet 1', rows: [['']]));
    return ParsedOfficeBundle(kind: 'excel', sourceExt: ext, sheets: sheets, totalRowsCount: totalRows);
  } finally {
    await inp.close();
  }
}

Future<ParsedOfficeBundle> _parseDocxRich(String path, String ext, String mediaDir) async {
  final inp = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeStream(inp);
    final docXmlFile = arc.findFile('word/document.xml');
    if (docXmlFile == null) return ParsedOfficeBundle(kind: 'word', sourceExt: ext, docBlocks: []);

    final rels = <String, String>{};
    final relsFile = arc.findFile('word/_rels/document.xml.rels');
    if (relsFile != null) {
      final rDoc = XmlDocument.parse(utf8.decode(relsFile.content, allowMalformed: true));
      for (final rel in rDoc.findAllElements('Relationship', namespace: '*')) {
        final id = rel.getAttribute('Id');
        final tgt = rel.getAttribute('Target');
        if (id != null && tgt != null) rels[id] = _normalizeZipPath('word', tgt);
      }
    }

    String readPlainPart(String zipPath) {
      final f = arc.findFile(zipPath);
      if (f == null) return '';
      try {
        final d = XmlDocument.parse(utf8.decode(f.content, allowMalformed: true));
        return d.findAllElements('t', namespace: '*').map((e) => e.innerText).join(' ').trim();
      } catch (_) {
        return '';
      }
    }

    final headerText = readPlainPart('word/header1.xml');
    final footerText = readPlainPart('word/footer1.xml');
    final docPrefix = '${p.basenameWithoutExtension(path).hashCode.abs()}';

    final xml = XmlDocument.parse(utf8.decode(docXmlFile.content, allowMalformed: true));
    final body = xml.findAllElements('body', namespace: '*').firstOrNull;
    final blocks = <RichDocBlock>[];
    var landscape = false;

    if (body != null) {
      for (final node in body.childElements) {
        final loc = node.name.local;
        if (loc == 'sectPr') {
          final pgSz = node.findElements('pgSz', namespace: '*').firstOrNull;
          final orient = pgSz?.getAttribute('w:orient') ?? pgSz?.getAttribute('orient');
          if (orient == 'landscape') landscape = true;
          continue;
        }
        if (loc == 'p') {
          final brs = node.findAllElements('br', namespace: '*');
          final hasPageBreak = brs.any((b) => (b.getAttribute('w:type') ?? b.getAttribute('type')) == 'page');

          final pPr = node.findElements('pPr', namespace: '*').firstOrNull;
          final pStyle = (pPr?.findElements('pStyle', namespace: '*').firstOrNull?.getAttribute('w:val') ??
                  pPr?.findElements('pStyle', namespace: '*').firstOrNull?.getAttribute('val') ??
                  '')
              .toLowerCase();
          final hasNum = pPr?.findElements('numPr', namespace: '*').isNotEmpty == true;
          final jc = pPr?.findElements('jc', namespace: '*').firstOrNull?.getAttribute('w:val') ??
              pPr?.findElements('jc', namespace: '*').firstOrNull?.getAttribute('val') ??
              '';
          final hasBidi = pPr?.findElements('bidi', namespace: '*').isNotEmpty == true;

          String kind = 'paragraph';
          double defSz = 14;
          bool defBold = false;
          if (pStyle.contains('title') || pStyle == 'heading1' || pStyle == '1') {
            kind = 'heading1';
            defSz = 22;
            defBold = true;
          } else if (pStyle.contains('heading2') || pStyle == '2') {
            kind = 'heading2';
            defSz = 18;
            defBold = true;
          } else if (pStyle.contains('heading') || pStyle == '3') {
            kind = 'heading3';
            defSz = 16;
            defBold = true;
          } else if (pStyle.contains('quote')) {
            kind = 'quote';
          } else if (hasNum) {
            kind = 'bullet';
          }

          final sb = StringBuffer();
          var anyBold = defBold;
          var anyItalic = false;
          var anyUnderline = false;
          var anyStrike = false;
          var textHex = '';
          var hlHex = '';
          var szPt = defSz;
          var fontFam = 'Tajawal';

          for (final r in node.findAllElements('r', namespace: '*')) {
            final rPr = r.findElements('rPr', namespace: '*').firstOrNull;
            if (rPr != null) {
              if (rPr.findElements('b', namespace: '*').isNotEmpty) anyBold = true;
              if (rPr.findElements('i', namespace: '*').isNotEmpty) anyItalic = true;
              if (rPr.findElements('u', namespace: '*').isNotEmpty) anyUnderline = true;
              if (rPr.findElements('strike', namespace: '*').isNotEmpty) anyStrike = true;
              if (textHex.isEmpty) {
                textHex = _cleanHex(rPr.findElements('color', namespace: '*').firstOrNull?.getAttribute('w:val') ??
                    rPr.findElements('color', namespace: '*').firstOrNull?.getAttribute('val'));
              }
              if (hlHex.isEmpty) {
                final hl = rPr.findElements('highlight', namespace: '*').firstOrNull?.getAttribute('w:val') ?? '';
                if (hl == 'yellow') hlHex = 'FFF59D';
                if (hl == 'green') hlHex = 'C8E6C9';
                if (hl == 'cyan') hlHex = 'B2EBF2';
                if (hl == 'pink' || hl == 'magenta') hlHex = 'F8BBD0';
              }
              final szVal = int.tryParse(rPr.findElements('sz', namespace: '*').firstOrNull?.getAttribute('w:val') ?? '');
              if (szVal != null && szVal > 0) szPt = (szVal / 2.0).clamp(9.0, 48.0);
              final rFonts = rPr.findElements('rFonts', namespace: '*').firstOrNull;
              final fAttr = rFonts?.getAttribute('w:ascii') ?? rFonts?.getAttribute('w:cs') ?? '';
              if (fAttr.isNotEmpty) {
                const supported = {'Tajawal', 'Cairo', 'Amiri', 'Almarai', 'Changa', 'ReemKufi', 'ArefRuqaa', 'IBMPlexSansArabic'};
                if (supported.contains(fAttr)) fontFam = fAttr;
              }
            }
            for (final child in r.childElements) {
              if (child.name.local == 't') sb.write(child.innerText);
              if (child.name.local == 'tab') sb.write('\t');
              if (child.name.local == 'br' && (child.getAttribute('w:type') ?? '') != 'page') sb.write('\n');
            }
          }

          final txt = sb.toString();
          if (txt.trim().isNotEmpty) {
            blocks.add(RichDocBlock(
              kind: kind,
              text: txt,
              bold: anyBold,
              italic: anyItalic,
              underline: anyUnderline,
              strike: anyStrike,
              fontSize: szPt,
              fontFamily: fontFam,
              textColorHex: textHex,
              highlightHex: hlHex,
              align: switch (jc) { 'center' => 'center', 'right' => 'end', 'both' => 'justify', _ => 'start' },
              rtl: hasBidi ? true : (officeHasArabic(txt) ? true : null),
            ));
          }

          for (final blip in node.findAllElements('blip', namespace: '*')) {
            final rid = blip.getAttribute('r:embed') ?? blip.getAttribute('embed', namespace: '*');
            final imgZip = rid != null ? rels[rid] : null;
            final af = imgZip != null ? arc.findFile(imgZip) : null;
            if (af != null) {
              final extracted = _extractFileToDir(af, mediaDir, 'docx_$docPrefix');
              if (extracted.isNotEmpty) {
                blocks.add(RichDocBlock(kind: 'image', imagePath: extracted, imageWidthFrac: 0.9));
              }
            }
          }
          if (hasPageBreak) blocks.add(RichDocBlock(kind: 'pageBreak'));
        } else if (loc == 'tbl') {
          final rows = <List<String>>[];
          for (final tr in node.findElements('tr', namespace: '*')) {
            final row = <String>[];
            for (final tc in tr.findElements('tc', namespace: '*')) {
              final cellText = tc.findAllElements('p', namespace: '*').map(
                    (pp) => pp.findAllElements('t', namespace: '*').map((e) => e.innerText).join(),
                  ).join('\n');
              row.add(cellText.trim());
            }
            if (row.isNotEmpty) rows.add(row);
          }
          if (rows.isNotEmpty) blocks.add(RichDocBlock(kind: 'table', tableRows: rows));
        }
      }
    }

    return ParsedOfficeBundle(
      kind: 'word',
      sourceExt: ext,
      docBlocks: blocks,
      headerText: headerText,
      footerText: footerText,
      landscape: landscape,
    );
  } finally {
    await inp.close();
  }
}

Future<ParsedOfficeBundle> _parseOdtRich(String path, String ext, String mediaDir) async {
  final inp = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeStream(inp);
    final contentFile = arc.findFile('content.xml');
    if (contentFile == null) return ParsedOfficeBundle(kind: 'word', sourceExt: ext);
    final doc = XmlDocument.parse(utf8.decode(contentFile.content, allowMalformed: true));
    final body = doc.findAllElements('text', namespace: '*').firstOrNull;
    final blocks = <RichDocBlock>[];
    final prefix = 'odt_${p.basenameWithoutExtension(path).hashCode.abs()}';

    void walkNodes(XmlElement parent) {
      for (final el in parent.childElements) {
        final loc = el.name.local;
        if (loc == 'h') {
          final lvl = int.tryParse(el.getAttribute('text:outline-level') ?? '1') ?? 1;
          final txt = el.innerText.trim();
          if (txt.isNotEmpty) {
            blocks.add(RichDocBlock(
              kind: lvl <= 1 ? 'heading1' : (lvl == 2 ? 'heading2' : 'heading3'),
              text: txt,
              bold: true,
              fontSize: lvl <= 1 ? 22 : (lvl == 2 ? 18 : 16),
              rtl: officeHasArabic(txt) ? true : null,
            ));
          }
        } else if (loc == 'p') {
          for (final img in el.findAllElements('image', namespace: '*')) {
            final href = img.getAttribute('xlink:href');
            final af = href != null ? arc.findFile(href) : null;
            if (af != null) {
              final extracted = _extractFileToDir(af, mediaDir, prefix);
              if (extracted.isNotEmpty) blocks.add(RichDocBlock(kind: 'image', imagePath: extracted));
            }
          }
          final txt = el.innerText.trim();
          if (txt.isNotEmpty) blocks.add(RichDocBlock(text: txt, rtl: officeHasArabic(txt) ? true : null));
        } else if (loc == 'list') {
          for (final li in el.findAllElements('p', namespace: '*')) {
            final txt = li.innerText.trim();
            if (txt.isNotEmpty) blocks.add(RichDocBlock(kind: 'bullet', text: txt, rtl: officeHasArabic(txt) ? true : null));
          }
        } else if (loc == 'table') {
          final rows = <List<String>>[];
          for (final tr in el.findElements('table-row', namespace: '*')) {
            final row = <String>[];
            for (final tc in tr.findElements('table-cell', namespace: '*')) {
              row.add(tc.innerText.trim());
            }
            if (row.any((c) => c.isNotEmpty)) rows.add(row);
          }
          if (rows.isNotEmpty) blocks.add(RichDocBlock(kind: 'table', tableRows: rows));
        } else {
          walkNodes(el);
        }
      }
    }

    if (body != null) walkNodes(body);
    return ParsedOfficeBundle(kind: 'word', sourceExt: ext, docBlocks: blocks);
  } finally {
    await inp.close();
  }
}

const _cp1256 = <int>[
  0x20AC, 0x067E, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0679, 0x2039, 0x0152, 0x0686, 0x0698, 0x0688,
  0x06AF, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x06A9, 0x2122, 0x0691, 0x203A, 0x0153, 0x200C, 0x200D, 0x06BA,
  0x00A0, 0x060C, 0x00A2, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7, 0x00A8, 0x00A9, 0x06BE, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x00AF,
  0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x00B4, 0x00B5, 0x00B6, 0x00B7, 0x00B8, 0x00B9, 0x061B, 0x00BB, 0x00BC, 0x00BD, 0x00BE, 0x061F,
  0x06C1, 0x0621, 0x0622, 0x0623, 0x0624, 0x0625, 0x0626, 0x0627, 0x0628, 0x0629, 0x062A, 0x062B, 0x062C, 0x062D, 0x062E, 0x062F,
  0x0630, 0x0631, 0x0632, 0x0633, 0x0634, 0x0635, 0x0636, 0x00D7, 0x0637, 0x0638, 0x0639, 0x063A, 0x0640, 0x0641, 0x0642, 0x0643,
  0x00E0, 0x0644, 0x00E2, 0x0645, 0x0646, 0x0647, 0x0648, 0x00E7, 0x00E8, 0x00E9, 0x00EA, 0x00EB, 0x0649, 0x064A, 0x00EE, 0x00EF,
  0x064B, 0x064C, 0x064D, 0x064E, 0x00F4, 0x064F, 0x0650, 0x00F7, 0x0651, 0x00F9, 0x0652, 0x00FB, 0x00FC, 0x200E, 0x200F, 0x06D2,
];

Future<ParsedOfficeBundle> _parseRtfArabic(String path, String ext) async {
  final f = File(path);
  final len = await f.length();
  final raf = await f.open(mode: FileMode.read);
  Uint8List bytes;
  try {
    bytes = await raf.read(math.min(len, 12 * 1024 * 1024));
  } finally {
    await raf.close().catchError((_) {});
  }
  final raw = latin1.decode(bytes);
  final blocks = <RichDocBlock>[];
  final sb = StringBuffer();
  var bold = false;
  var italic = false;
  var skipDepth = -1;
  var depth = 0;

  void flush() {
    final t = sb.toString().trim();
    if (t.isNotEmpty) {
      blocks.add(RichDocBlock(text: t, bold: bold, italic: italic, rtl: officeHasArabic(t) ? true : null));
    }
    sb.clear();
  }

  for (var i = 0; i < raw.length; i++) {
    final ch = raw[i];
    if (ch == '{') {
      depth++;
      if (i + 1 < raw.length && raw[i + 1] == '\\') {
        final peek = raw.substring(i, math.min(raw.length, i + 20));
        if (RegExp(r'^\{\\(fonttbl|colortbl|stylesheet|info|pict|\*)').hasMatch(peek)) {
          if (skipDepth < 0) skipDepth = depth;
        }
      }
      continue;
    }
    if (ch == '}') {
      if (depth == skipDepth) skipDepth = -1;
      depth = math.max(0, depth - 1);
      continue;
    }
    if (skipDepth >= 0) continue;
    if (ch == '\\' && i + 1 < raw.length) {
      final nxt = raw[i + 1];
      if (nxt == '\'' && i + 3 < raw.length) {
        final hex = int.tryParse(raw.substring(i + 2, i + 4), radix: 16);
        if (hex != null) sb.writeCharCode(hex >= 0x80 ? _cp1256[hex - 0x80] : hex);
        i += 3;
        continue;
      }
      if (nxt == '\\' || nxt == '{' || nxt == '}') {
        sb.write(nxt);
        i++;
        continue;
      }
      final m = RegExp(r'^\\([a-zA-Z]+)(-?\d*) ?').firstMatch(raw.substring(i));
      if (m != null) {
        final word = m.group(1)!;
        final param = int.tryParse(m.group(2) ?? '');
        i += m.group(0)!.length - 1;
        if (word == 'u' && param != null) {
          sb.writeCharCode(param < 0 ? param + 65536 : param);
          if (i + 1 < raw.length && raw[i + 1] == '?') i++;
        } else if (word == 'par' || word == 'line') {
          flush();
        } else if (word == 'tab') {
          sb.write('\t');
        } else if (word == 'b') {
          bold = param != 0;
        } else if (word == 'i') {
          italic = param != 0;
        }
      }
      continue;
    }
    if (ch != '\r' && ch != '\n') sb.write(ch);
  }
  flush();
  return ParsedOfficeBundle(kind: 'word', sourceExt: ext, docBlocks: blocks, isLegacyReadOnlyFormat: true);
}

Future<ParsedOfficeBundle> _parsePptxRich(String path, String ext, String mediaDir) async {
  final inp = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeStream(inp);
    var slideCx = 12192000.0;
    var slideCy = 6858000.0;
    final presFile = arc.findFile('ppt/presentation.xml');
    if (presFile != null) {
      final pDoc = XmlDocument.parse(utf8.decode(presFile.content, allowMalformed: true));
      final sz = pDoc.findAllElements('sldSz', namespace: '*').firstOrNull;
      if (sz != null) {
        slideCx = (double.tryParse(sz.getAttribute('cx') ?? '') ?? slideCx).clamp(1000, 1e10);
        slideCy = (double.tryParse(sz.getAttribute('cy') ?? '') ?? slideCy).clamp(1000, 1e10);
      }
    }

    final slideFiles = arc.files
        .where((f) => f.isFile && RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name))
        .toList()
      ..sort((a, b) {
        int n(String s) => int.tryParse(RegExp(r'slide(\d+)\.xml').firstMatch(s)?.group(1) ?? '0') ?? 0;
        return n(a.name).compareTo(n(b.name));
      });
    final prefix = 'ppt_${p.basenameWithoutExtension(path).hashCode.abs()}';
    final slides = <RichSlideData>[];

    for (var si = 0; si < slideFiles.length; si++) {
      final sf = slideFiles[si];
      final slideNum = RegExp(r'slide(\d+)\.xml').firstMatch(sf.name)?.group(1) ?? '${si + 1}';
      final rels = <String, String>{};
      final relsFile = arc.findFile('ppt/slides/_rels/slide$slideNum.xml.rels');
      String notesText = '';
      if (relsFile != null) {
        final rDoc = XmlDocument.parse(utf8.decode(relsFile.content, allowMalformed: true));
        for (final rel in rDoc.findAllElements('Relationship', namespace: '*')) {
          final id = rel.getAttribute('Id');
          final tgt = rel.getAttribute('Target');
          if (id != null && tgt != null) {
            final norm = _normalizeZipPath('ppt/slides', tgt);
            rels[id] = norm;
            if (norm.contains('notesSlides/')) {
              final nf = arc.findFile(norm);
              if (nf != null) {
                try {
                  final nDoc = XmlDocument.parse(utf8.decode(nf.content, allowMalformed: true));
                  notesText = nDoc.findAllElements('t', namespace: '*').map((e) => e.innerText).join(' ').trim();
                } catch (_) {}
              }
            }
          }
        }
      }

      final xml = XmlDocument.parse(utf8.decode(sf.content, allowMalformed: true));
      final bgClr = _cleanHex(xml.findAllElements('bg', namespace: '*').firstOrNull?.findAllElements('srgbClr', namespace: '*').firstOrNull?.getAttribute('val'));
      final bgHex = bgClr.isNotEmpty ? bgClr : 'FFFFFF';
      final elements = <RichSlideElement>[];
      var slideTitle = '';

      final spTree = xml.findAllElements('spTree', namespace: '*').firstOrNull;
      if (spTree != null) {
        for (final node in spTree.childElements) {
          final loc = node.name.local;
          if (loc == 'sp') {
            final xfrm = node.findAllElements('xfrm', namespace: '*').firstOrNull;
            final off = xfrm?.findElements('off', namespace: '*').firstOrNull;
            final extEl = xfrm?.findElements('ext', namespace: '*').firstOrNull;
            final xf = ((double.tryParse(off?.getAttribute('x') ?? '') ?? 600000) / slideCx).clamp(0.0, 0.92);
            final yf = ((double.tryParse(off?.getAttribute('y') ?? '') ?? 600000) / slideCy).clamp(0.0, 0.92);
            final wf = ((double.tryParse(extEl?.getAttribute('cx') ?? '') ?? slideCx * 0.85) / slideCx).clamp(0.12, 1.0 - xf);
            final hf = ((double.tryParse(extEl?.getAttribute('cy') ?? '') ?? slideCy * 0.28) / slideCy).clamp(0.08, 1.0 - yf);

            final paras = <String>[];
            var anyBold = false;
            var anyItalic = false;
            var fontSize = 18.0;
            var txtHex = '';
            for (final pEl in node.findAllElements('p', namespace: '*')) {
              final line = pEl.findAllElements('t', namespace: '*').map((e) => e.innerText).join().trim();
              if (line.isNotEmpty) paras.add(line);
              for (final rPr in pEl.findAllElements('rPr', namespace: '*')) {
                if (rPr.getAttribute('b') == '1') anyBold = true;
                if (rPr.getAttribute('i') == '1') anyItalic = true;
                final szRaw = int.tryParse(rPr.getAttribute('sz') ?? '');
                if (szRaw != null && szRaw > 0) fontSize = (szRaw / 100.0).clamp(10.0, 54.0);
                if (txtHex.isEmpty) {
                  txtHex = _cleanHex(rPr.findAllElements('srgbClr', namespace: '*').firstOrNull?.getAttribute('val'));
                }
              }
            }
            if (paras.isEmpty) continue;
            final isTitle = slideTitle.isEmpty && (fontSize >= 24 || yf < 0.25);
            if (isTitle) {
              slideTitle = paras.join(' ');
              elements.add(RichSlideElement(kind: 'title', text: slideTitle, xFrac: xf, yFrac: yf, wFrac: wf, hFrac: hf, fontSize: math.max(fontSize, 22), bold: true, italic: anyItalic, colorHex: txtHex));
            } else if (paras.length > 1) {
              elements.add(RichSlideElement(kind: 'bullets', bullets: paras, xFrac: xf, yFrac: yf, wFrac: wf, hFrac: hf, fontSize: fontSize, bold: anyBold, italic: anyItalic, colorHex: txtHex));
            } else {
              elements.add(RichSlideElement(kind: 'body', text: paras.first, xFrac: xf, yFrac: yf, wFrac: wf, hFrac: hf, fontSize: fontSize, bold: anyBold, italic: anyItalic, colorHex: txtHex));
            }
          } else if (loc == 'pic') {
            final blip = node.findAllElements('blip', namespace: '*').firstOrNull;
            final rid = blip?.getAttribute('r:embed') ?? blip?.getAttribute('embed', namespace: '*');
            final imgZip = rid != null ? rels[rid] : null;
            final af = imgZip != null ? arc.findFile(imgZip) : null;
            if (af != null) {
              final extracted = _extractFileToDir(af, mediaDir, '${prefix}_s$slideNum');
              if (extracted.isNotEmpty) {
                final xfrm = node.findAllElements('xfrm', namespace: '*').firstOrNull;
                final off = xfrm?.findElements('off', namespace: '*').firstOrNull;
                final extEl = xfrm?.findElements('ext', namespace: '*').firstOrNull;
                final xf = ((double.tryParse(off?.getAttribute('x') ?? '') ?? 1200000) / slideCx).clamp(0.0, 0.9);
                final yf = ((double.tryParse(off?.getAttribute('y') ?? '') ?? 1800000) / slideCy).clamp(0.0, 0.9);
                final wf = ((double.tryParse(extEl?.getAttribute('cx') ?? '') ?? slideCx * 0.5) / slideCx).clamp(0.15, 1.0 - xf);
                final hf = ((double.tryParse(extEl?.getAttribute('cy') ?? '') ?? slideCy * 0.5) / slideCy).clamp(0.15, 1.0 - yf);
                elements.add(RichSlideElement(kind: 'image', imagePath: extracted, xFrac: xf, yFrac: yf, wFrac: wf, hFrac: hf));
              }
            }
          } else if (loc == 'graphicFrame') {
            final tbl = node.findAllElements('tbl', namespace: '*').firstOrNull;
            if (tbl != null) {
              final rows = <List<String>>[];
              for (final tr in tbl.findElements('tr', namespace: '*')) {
                final row = <String>[];
                for (final tc in tr.findElements('tc', namespace: '*')) {
                  row.add(tc.findAllElements('t', namespace: '*').map((e) => e.innerText).join(' ').trim());
                }
                if (row.isNotEmpty) rows.add(row);
              }
              if (rows.isNotEmpty) {
                elements.add(RichSlideElement(kind: 'table', tableRows: rows, xFrac: 0.06, yFrac: 0.25, wFrac: 0.88, hFrac: 0.62));
              }
            }
          }
        }
      }

      slides.add(RichSlideData(title: slideTitle.isNotEmpty ? slideTitle : 'Slide ${si + 1}', elements: elements, bgHex: bgHex, speakerNotes: notesText));
    }

    return ParsedOfficeBundle(kind: 'ppt', sourceExt: ext, slides: slides);
  } finally {
    await inp.close();
  }
}

Future<ParsedOfficeBundle> _parseOdpRich(String path, String ext, String mediaDir) async {
  final inp = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeStream(inp);
    final contentFile = arc.findFile('content.xml');
    if (contentFile == null) return ParsedOfficeBundle(kind: 'ppt', sourceExt: ext);
    final doc = XmlDocument.parse(utf8.decode(contentFile.content, allowMalformed: true));
    final slides = <RichSlideData>[];
    final prefix = 'odp_${p.basenameWithoutExtension(path).hashCode.abs()}';

    for (final page in doc.findAllElements('page', namespace: '*')) {
      final elems = <RichSlideElement>[];
      var title = '';
      var curY = 0.08;
      for (final pEl in page.findAllElements('p', namespace: '*')) {
        final t = pEl.innerText.trim();
        if (t.isEmpty) continue;
        if (title.isEmpty) {
          title = t;
          elems.add(RichSlideElement(kind: 'title', text: t, yFrac: curY, fontSize: 24, bold: true));
        } else {
          elems.add(RichSlideElement(kind: 'body', text: t, yFrac: curY.clamp(0.1, 0.85), fontSize: 16));
        }
        curY += 0.14;
      }
      for (final img in page.findAllElements('image', namespace: '*')) {
        final href = img.getAttribute('xlink:href');
        final af = href != null ? arc.findFile(href) : null;
        if (af != null) {
          final extracted = _extractFileToDir(af, mediaDir, prefix);
          if (extracted.isNotEmpty) {
            elems.add(RichSlideElement(kind: 'image', imagePath: extracted, xFrac: 0.15, yFrac: 0.35, wFrac: 0.7, hFrac: 0.5));
          }
        }
      }
      slides.add(RichSlideData(title: title.isEmpty ? 'Slide ${slides.length + 1}' : title, elements: elems));
    }
    return ParsedOfficeBundle(kind: 'ppt', sourceExt: ext, slides: slides);
  } finally {
    await inp.close();
  }
}

Future<ParsedOfficeBundle> _parseLegacyBinary(String path, String ext) async {
  final f = File(path);
  final total = await f.length();
  final toRead = math.min(total, 10 * 1024 * 1024);
  final raf = await f.open(mode: FileMode.read);
  Uint8List bytes;
  try {
    bytes = await raf.read(toRead);
  } finally {
    await raf.close().catchError((_) {});
  }

  final runs = <String>[];
  final sb = StringBuffer();
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    final cu = bytes[i] | (bytes[i + 1] << 8);
    final isPrintable = (cu >= 0x20 && cu <= 0x7E) ||
        (cu >= 0x0600 && cu <= 0x06FF) ||
        (cu >= 0xFB50 && cu <= 0xFEFF) ||
        cu == 0x0A ||
        cu == 0x0D;
    if (isPrintable) {
      sb.writeCharCode(cu);
    } else {
      final s = sb.toString().trim();
      if (s.length >= 6 && RegExp(r'[A-Za-z\u0600-\u06FF]{2,}').hasMatch(s)) runs.add(s);
      sb.clear();
    }
  }
  final tail = sb.toString().trim();
  if (tail.length >= 6 && RegExp(r'[A-Za-z\u0600-\u06FF]{2,}').hasMatch(tail)) runs.add(tail);

  if (runs.isEmpty) {
    final sbA = StringBuffer();
    for (final b in bytes) {
      if ((b >= 32 && b <= 126) || b == 10 || b == 13) {
        sbA.writeCharCode(b);
      } else {
        if (sbA.length >= 8) runs.add(sbA.toString().trim());
        sbA.clear();
      }
    }
  }

  if (ext == '.xls') {
    final sheetRows = runs.take(500).map((r) => [r]).toList();
    return ParsedOfficeBundle(
      kind: 'excel',
      sourceExt: ext,
      isLegacyReadOnlyFormat: true,
      sheets: [RichSheetData(name: 'Legacy Sheet', rows: sheetRows.isEmpty ? [['']] : sheetRows)],
      totalRowsCount: sheetRows.length,
    );
  }
  if (ext == '.ppt') {
    return ParsedOfficeBundle(
      kind: 'ppt',
      sourceExt: ext,
      isLegacyReadOnlyFormat: true,
      slides: [
        RichSlideData(
          title: p.basenameWithoutExtension(path),
          elements: [RichSlideElement(kind: 'bullets', bullets: runs.take(40).toList(), yFrac: 0.2, hFrac: 0.72)],
        ),
      ],
    );
  }
  return ParsedOfficeBundle(
    kind: 'word',
    sourceExt: ext,
    isLegacyReadOnlyFormat: true,
    docBlocks: runs.take(1000).map((r) => RichDocBlock(text: r, rtl: officeHasArabic(r) ? true : null)).toList(),
  );
}

Uint8List buildRichXlsxBytes(List<RichSheetData> sheets) {
  final safeSheets = sheets.isEmpty ? [RichSheetData(name: 'Sheet 1', rows: [['']])] : sheets;
  final arc = Archive();

  final ct = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
    ..writeln('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
    ..writeln('<Default Extension="xml" ContentType="application/xml"/>')
    ..writeln('<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>')
    ..writeln('<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
  for (var i = 0; i < safeSheets.length; i++) {
    ct.writeln('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
  }
  ct.writeln('</Types>');
  _addUtf8Entry(arc, '[Content_Types].xml', ct.toString());

  _addUtf8Entry(
    arc,
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
  );

  final wb = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  final wbRels = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < safeSheets.length; i++) {
    final sName = _xmlEsc(safeSheets[i].name.trim().isEmpty ? 'Sheet ${i + 1}' : safeSheets[i].name.trim());
    final truncated = sName.length > 31 ? sName.substring(0, 31) : sName;
    wb.writeln('<sheet name="$truncated" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    wbRels.writeln('<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>');
  }
  wb.writeln('</sheets></workbook>');
  wbRels.writeln('<Relationship Id="rId${safeSheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
  wbRels.writeln('</Relationships>');
  _addUtf8Entry(arc, 'xl/workbook.xml', wb.toString());
  _addUtf8Entry(arc, 'xl/_rels/workbook.xml.rels', wbRels.toString());

  final fonts = <String>['<font><sz val="11"/><name val="Calibri"/></font>'];
  final fontIdx = <String, int>{'default': 0};
  final fills = <String>[
    '<fill><patternFill patternType="none"/></fill>',
    '<fill><patternFill patternType="gray125"/></fill>',
  ];
  final fillIdx = <String, int>{'': 0};
  final xfs = <String>['<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>'];
  final xfIdx = <String, int>{'default': 0};

  int ensureFont(bool b, bool it, String colHex, double sz) {
    final k = '${b ? 1 : 0}_${it ? 1 : 0}_${colHex}_${sz.round()}';
    if (fontIdx.containsKey(k)) return fontIdx[k]!;
    final sb = StringBuffer('<font>');
    if (b) sb.write('<b/>');
    if (it) sb.write('<i/>');
    sb.write('<sz val="${sz.round().clamp(8, 36)}"/>');
    if (colHex.isNotEmpty) sb.write('<color rgb="FF$colHex"/>');
    sb.write('<name val="Calibri"/></font>');
    final id = fonts.length;
    fonts.add(sb.toString());
    fontIdx[k] = id;
    return id;
  }

  int ensureFill(String fillHex) {
    if (fillHex.isEmpty) return 0;
    if (fillIdx.containsKey(fillHex)) return fillIdx[fillHex]!;
    final id = fills.length;
    fills.add('<fill><patternFill patternType="solid"><fgColor rgb="FF$fillHex"/><bgColor indexed="64"/></patternFill></fill>');
    fillIdx[fillHex] = id;
    return id;
  }

  int ensureXf(RichCellMeta? meta, {bool header = false}) {
    final b = meta?.bold ?? header;
    final it = meta?.italic ?? false;
    final txt = _cleanHex(meta?.textHex).isNotEmpty ? _cleanHex(meta?.textHex) : (header ? 'FFFFFF' : '');
    final bg = _cleanHex(meta?.fillHex).isNotEmpty ? _cleanHex(meta?.fillHex) : (header ? '1E88E5' : '');
    final sz = meta?.fontSize ?? 11.0;
    final align = meta?.align ?? 0;
    final nf = switch (meta?.numFmt ?? 'general') { 'decimal' => 4, 'currency' => 4, 'percent' => 10, 'date' => 14, _ => 0 };
    final key = '$b|$it|$txt|$bg|${sz.round()}|$align|$nf';
    if (xfIdx.containsKey(key)) return xfIdx[key]!;
    final fId = ensureFont(b, it, txt, sz);
    final flId = ensureFill(bg);
    final hStr = switch (align) { 1 => 'right', 2 => 'center', 3 => 'left', _ => '' };
    final alXml = hStr.isNotEmpty ? '<alignment horizontal="$hStr" vertical="center"/>' : '';
    final id = xfs.length;
    xfs.add('<xf numFmtId="$nf" fontId="$fId" fillId="$flId" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyNumberFormat="1"${hStr.isNotEmpty ? ' applyAlignment="1"' : ''}>$alXml</xf>');
    xfIdx[key] = id;
    return id;
  }

  final sheetXmls = <String>[];
  for (final sheet in safeSheets) {
    final rtl = sheet.rtl ?? sheet.rows.any((r) => r.any(officeHasArabic));
    final ws = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<sheetViews><sheetView workbookViewId="0" rightToLeft="${rtl ? '1' : '0'}">');
    if (sheet.freezeTopRow || sheet.freezeFirstCol) {
      final ys = sheet.freezeTopRow ? 1 : 0;
      final xs = sheet.freezeFirstCol ? 1 : 0;
      final topLeft = '${officeColLetter(xs)}${ys + 1}';
      ws.write('<pane xSplit="$xs" ySplit="$ys" topLeftCell="$topLeft" activePane="bottomRight" state="frozen"/>');
    }
    ws.writeln('</sheetView></sheetViews>');
    if (sheet.colWidths.isNotEmpty) {
      ws.writeln('<cols>');
      for (final e in sheet.colWidths.entries) {
        final wChars = (e.value / 8.2).clamp(6.0, 60.0).toStringAsFixed(1);
        ws.writeln('<col min="${e.key + 1}" max="${e.key + 1}" width="$wChars" customWidth="1"/>');
      }
      ws.writeln('</cols>');
    }
    ws.writeln('<sheetData>');
    for (var ri = 0; ri < sheet.rows.length; ri++) {
      final row = sheet.rows[ri];
      ws.writeln('<row r="${ri + 1}">');
      for (var ci = 0; ci < row.length; ci++) {
        final k = cellKey(ri, ci);
        final meta = sheet.styles[k];
        final formula = sheet.formulas[k];
        final sId = ensureXf(meta, header: ri == 0);
        final ref = '${officeColLetter(ci)}${ri + 1}';
        if (formula != null && formula.trim().isNotEmpty) {
          final fClean = formula.trim().startsWith('=') ? formula.trim().substring(1) : formula.trim();
          final evalVal = ExcelFormulaEngine.evaluate(sheet, ri, ci);
          ws.writeln('<c r="$ref" s="$sId"><f>${_xmlEsc(fClean)}</f><v>${_xmlEsc(evalVal)}</v></c>');
        } else {
          final raw = row[ci];
          final numVal = num.tryParse(raw.trim());
          if (ri > 0 && raw.trim().isNotEmpty && numVal != null && numVal.isFinite) {
            ws.writeln('<c r="$ref" s="$sId"><v>${raw.trim()}</v></c>');
          } else {
            ws.writeln('<c r="$ref" s="$sId" t="inlineStr"><is><t xml:space="preserve">${_xmlEsc(raw)}</t></is></c>');
          }
        }
      }
      ws.writeln('</row>');
    }
    ws.writeln('</sheetData></worksheet>');
    sheetXmls.add(ws.toString());
  }

  _addUtf8Entry(
    arc,
    'xl/styles.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="${fonts.length}">${fonts.join()}</fonts>'
        '<fills count="${fills.length}">${fills.join()}</fills>'
        '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>'
        '<border><left style="thin"><color rgb="FFCBD5E1"/></left><right style="thin"><color rgb="FFCBD5E1"/></right>'
        '<top style="thin"><color rgb="FFCBD5E1"/></top><bottom style="thin"><color rgb="FFCBD5E1"/></bottom><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="${xfs.length}">${xfs.join()}</cellXfs></styleSheet>',
  );

  for (var si = 0; si < sheetXmls.length; si++) {
    _addUtf8Entry(arc, 'xl/worksheets/sheet${si + 1}.xml', sheetXmls[si]);
  }
  return Uint8List.fromList(ZipEncoder().encode(arc));
}

Future<Uint8List> buildRichDocxBytes(
  List<RichDocBlock> blocks, {
  String headerText = '',
  String footerText = '',
  bool landscape = false,
  bool letter = false,
}) async {
  final arc = Archive();
  final rels = <String>[];
  final mediaExts = <String>{};
  var nextRid = 1;
  var imgCount = 0;

  if (headerText.trim().isNotEmpty) {
    final rid = 'rId${nextRid++}';
    rels.add('<Relationship Id="$rid" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>');
    _addUtf8Entry(
      arc,
      'word/header1.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:p><w:pPr><w:jc w:val="center"/>${officeHasArabic(headerText) ? '<w:bidi/>' : ''}</w:pPr>'
          '<w:r><w:rPr><w:sz w:val="18"/><w:color w:val="64748B"/></w:rPr><w:t>${_xmlEsc(headerText)}</w:t></w:r></w:p></w:hdr>',
    );
  }
  final hdrRid = headerText.trim().isNotEmpty ? 'rId1' : null;
  final ftrStartRid = nextRid;
  if (footerText.trim().isNotEmpty) {
    final rid = 'rId${nextRid++}';
    rels.add('<Relationship Id="$rid" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>');
    _addUtf8Entry(
      arc,
      'word/footer1.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:p><w:pPr><w:jc w:val="center"/>${officeHasArabic(footerText) ? '<w:bidi/>' : ''}</w:pPr>'
          '<w:r><w:rPr><w:sz w:val="18"/><w:color w:val="64748B"/></w:rPr><w:t>${_xmlEsc(footerText)}</w:t></w:r></w:p></w:ftr>',
    );
  }
  final ftrRid = footerText.trim().isNotEmpty ? 'rId$ftrStartRid' : null;

  final body = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>');

  var numCounter = 1;
  for (final b in blocks) {
    if (b.kind == 'pageBreak') {
      body.writeln('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      continue;
    }
    if (b.kind == 'divider') {
      body.writeln('<w:p><w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:color="94A3B8"/></w:pBdr></w:pPr></w:p>');
      continue;
    }
    if (b.kind == 'image' && b.imagePath.isNotEmpty) {
      final imgFile = File(b.imagePath);
      if (await imgFile.exists()) {
        final rawExt = p.extension(b.imagePath).replaceFirst('.', '').toLowerCase();
        final ext = (rawExt == 'png' || rawExt == 'jpg' || rawExt == 'jpeg' || rawExt == 'webp') ? (rawExt == 'jpeg' ? 'jpg' : rawExt) : 'jpg';
        mediaExts.add(ext);
        imgCount++;
        final mediaName = 'image$imgCount.$ext';
        final imgBytes = await imgFile.readAsBytes();
        arc.addFile(ArchiveFile('word/media/$mediaName', imgBytes.length, imgBytes));
        final rid = 'rId${nextRid++}';
        rels.add('<Relationship Id="$rid" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/$mediaName"/>');
        final cx = (5400000 * b.imageWidthFrac.clamp(0.25, 1.0)).round();
        final cy = (cx * 0.65).round();
        body.writeln(
          '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:drawing>'
          '<wp:inline><wp:extent cx="$cx" cy="$cy"/><wp:docPr id="$imgCount" name="Img $imgCount"/>'
          '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
          '<pic:pic><pic:nvPicPr><pic:cNvPr id="$imgCount" name="$mediaName"/><pic:cNvPicPr/></pic:nvPicPr>'
          '<pic:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
          '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm><a:prstGeom prst="rect"/></pic:spPr>'
          '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>',
        );
      }
      continue;
    }
    if (b.kind == 'table' && b.tableRows.isNotEmpty) {
      final hasAr = b.tableRows.any((r) => r.any(officeHasArabic));
      final hdrHex = _cleanHex(b.tableHeaderHex).isNotEmpty ? _cleanHex(b.tableHeaderHex) : '1E88E5';
      body.writeln(
        '<w:tbl><w:tblPr>${hasAr ? '<w:bidiVisual/>' : ''}'
        '<w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:color="94A3B8"/>'
        '<w:bottom w:val="single" w:sz="4" w:color="94A3B8"/>'
        '<w:left w:val="single" w:sz="4" w:color="94A3B8"/>'
        '<w:right w:val="single" w:sz="4" w:color="94A3B8"/>'
        '<w:insideH w:val="single" w:sz="4" w:color="CBD5E1"/>'
        '<w:insideV w:val="single" w:sz="4" w:color="CBD5E1"/>'
        '</w:tblBorders></w:tblPr>',
      );
      for (var ri = 0; ri < b.tableRows.length; ri++) {
        body.writeln('<w:tr>');
        for (final cell in b.tableRows[ri]) {
          final cAr = officeHasArabic(cell);
          body.writeln(
            '<w:tc><w:tcPr>${ri == 0 ? '<w:shd w:val="clear" w:fill="$hdrHex"/>' : ''}</w:tcPr>'
            '<w:p><w:pPr>${cAr ? '<w:bidi/>' : ''}</w:pPr>'
            '<w:r><w:rPr>${ri == 0 ? '<w:b/><w:color w:val="FFFFFF"/>' : ''}</w:rPr>'
            '<w:t xml:space="preserve">${_xmlEsc(cell)}</w:t></w:r></w:p></w:tc>',
          );
        }
        body.writeln('</w:tr>');
      }
      body.writeln('</w:tbl>');
      continue;
    }

    final isRtl = b.rtl ?? officeHasArabic(b.text);
    final jcVal = switch (b.align) {
      'center' => 'center',
      'end' => isRtl ? 'left' : 'right',
      'justify' => 'both',
      _ => isRtl ? 'right' : 'left',
    };
    final pStyle = switch (b.kind) {
      'heading1' => '<w:pStyle w:val="Heading1"/>',
      'heading2' => '<w:pStyle w:val="Heading2"/>',
      'heading3' => '<w:pStyle w:val="Heading3"/>',
      'quote' => '<w:pStyle w:val="Quote"/><w:pBdr><w:right w:val="single" w:sz="16" w:color="1E88E5"/></w:pBdr>',
      _ => '',
    };
    final displayText = switch (b.kind) {
      'bullet' => '• ${b.text}',
      'numbered' => '${numCounter++}. ${b.text}',
      'checklist' => '${b.checked ? '☑' : '☐'} ${b.text}',
      _ => b.text,
    };
    if (b.kind != 'numbered') numCounter = 1;
    final szHalfPt = (b.fontSize * 2).round().clamp(16, 96);
    final txtHex = _cleanHex(b.textColorHex);
    final hlHex = _cleanHex(b.highlightHex);
    body.writeln(
      '<w:p><w:pPr>$pStyle<w:jc w:val="$jcVal"/>${isRtl ? '<w:bidi/>' : ''}'
      '<w:spacing w:line="${(b.lineSpacing * 240).round()}" w:lineRule="auto"/></w:pPr>'
      '<w:r><w:rPr>'
      '<w:rFonts w:ascii="${_xmlEsc(b.fontFamily)}" w:hAnsi="${_xmlEsc(b.fontFamily)}" w:cs="${_xmlEsc(b.fontFamily)}"/>'
      '${(b.bold || b.isHeading) ? '<w:b/>' : ''}'
      '${b.italic ? '<w:i/>' : ''}'
      '${b.underline ? '<w:u w:val="single"/>' : ''}'
      '${b.strike ? '<w:strike/>' : ''}'
      '${txtHex.isNotEmpty ? '<w:color w:val="$txtHex"/>' : ''}'
      '${hlHex.isNotEmpty ? '<w:shd w:val="clear" w:fill="$hlHex"/>' : ''}'
      '<w:sz w:val="$szHalfPt"/><w:szCs w:val="$szHalfPt"/>'
      '</w:rPr><w:t xml:space="preserve">${_xmlEsc(displayText)}</w:t></w:r></w:p>',
    );
  }

  final wTw = letter ? (landscape ? 15840 : 12240) : (landscape ? 16838 : 11906);
  final hTw = letter ? (landscape ? 12240 : 15840) : (landscape ? 11906 : 16838);
  body.writeln(
    '<w:sectPr>'
    '${hdrRid != null ? '<w:headerReference w:type="default" r:id="$hdrRid"/>' : ''}'
    '${ftrRid != null ? '<w:footerReference w:type="default" r:id="$ftrRid"/>' : ''}'
    '<w:pgSz w:w="$wTw" w:h="$hTw"${landscape ? ' w:orient="landscape"' : ''}/></w:sectPr></w:body></w:document>',
  );
  _addUtf8Entry(arc, 'word/document.xml', body.toString());

  final ct = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
    ..writeln('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
    ..writeln('<Default Extension="xml" ContentType="application/xml"/>');
  for (final e in mediaExts) {
    final mime = e == 'png' ? 'image/png' : (e == 'webp' ? 'image/webp' : 'image/jpeg');
    ct.writeln('<Default Extension="$e" ContentType="$mime"/>');
  }
  ct.writeln('<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>');
  if (hdrRid != null) ct.writeln('<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>');
  if (ftrRid != null) ct.writeln('<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>');
  ct.writeln('</Types>');
  _addUtf8Entry(arc, '[Content_Types].xml', ct.toString());

  _addUtf8Entry(
    arc,
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
  );
  if (rels.isNotEmpty) {
    _addUtf8Entry(
      arc,
      'word/_rels/document.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${rels.join()}</Relationships>',
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(arc));
}

Future<Uint8List> buildRichPptxBytes(List<RichSlideData> slides) async {
  final safe = slides.isEmpty
      ? [RichSlideData(title: 'Slide 1', elements: [RichSlideElement(kind: 'title', text: 'Slide 1')])]
      : slides;
  final arc = Archive();
  final mediaExts = <String>{};
  var imgCount = 0;

  const cxMax = 12192000.0;
  const cyMax = 6858000.0;

  final pres = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:sldIdLst>');
  final presRels = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  final ct = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
    ..writeln('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
    ..writeln('<Default Extension="xml" ContentType="application/xml"/>')
    ..writeln('<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>');

  for (var i = 0; i < safe.length; i++) {
    final s = safe[i];
    final sNum = i + 1;
    pres.writeln('<p:sldId id="${256 + i}" r:id="rId$sNum"/>');
    presRels.writeln('<Relationship Id="rId$sNum" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide$sNum.xml"/>');
    ct.writeln('<Override PartName="/ppt/slides/slide$sNum.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>');

    final slideRels = <String>[];
    var ridSeq = 1;
    final spTree = StringBuffer()
      ..writeln('<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>');
    var spId = 2;

    for (final el in s.elements) {
      final ox = (el.xFrac * cxMax).round();
      final oy = (el.yFrac * cyMax).round();
      final ex = (el.wFrac * cxMax).round();
      final ey = (el.hFrac * cyMax).round();
      if (el.kind == 'image' && el.imagePath.isNotEmpty) {
        final imgF = File(el.imagePath);
        if (await imgF.exists()) {
          final rawExt = p.extension(el.imagePath).replaceFirst('.', '').toLowerCase();
          final ext = (rawExt == 'png' || rawExt == 'jpg' || rawExt == 'jpeg' || rawExt == 'webp') ? (rawExt == 'jpeg' ? 'jpg' : rawExt) : 'jpg';
          mediaExts.add(ext);
          imgCount++;
          final mediaName = 'slide_img_$imgCount.$ext';
          final bytes = await imgF.readAsBytes();
          arc.addFile(ArchiveFile('ppt/media/$mediaName', bytes.length, bytes));
          final rid = 'rId${ridSeq++}';
          slideRels.add('<Relationship Id="$rid" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="../media/$mediaName"/>');
          spTree.writeln(
            '<p:pic><p:nvPicPr><p:cNvPr id="${spId++}" name="$mediaName"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>'
            '<p:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>'
            '<p:spPr><a:xfrm><a:off x="$ox" y="$oy"/><a:ext cx="$ex" cy="$ey"/></a:xfrm><a:prstGeom prst="rect"/></p:spPr></p:pic>',
          );
        }
        continue;
      }
      if (el.kind == 'table' && el.tableRows.isNotEmpty) {
        final colW = (ex / math.max(1, el.tableRows.first.length)).round();
        final rowH = (ey / math.max(1, el.tableRows.length)).round();
        final tblBuf = StringBuffer()
          ..writeln('<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="${spId++}" name="Table"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
              '<p:xfrm><a:off x="$ox" y="$oy"/><a:ext cx="$ex" cy="$ey"/></p:xfrm>'
              '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl><a:tblGrid>');
        for (var c = 0; c < el.tableRows.first.length; c++) {
          tblBuf.writeln('<a:gridCol w="$colW"/>');
        }
        tblBuf.writeln('</a:tblGrid>');
        for (final r in el.tableRows) {
          tblBuf.writeln('<a:tr h="$rowH">');
          for (final cell in r) {
            tblBuf.writeln('<a:tc><a:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr sz="1600"/><a:t>${_xmlEsc(cell)}</a:t></a:r></a:p></a:txBody></a:tc>');
          }
          tblBuf.writeln('</a:tr>');
        }
        tblBuf.writeln('</a:tbl></a:graphicData></a:graphic></p:graphicFrame>');
        spTree.writeln(tblBuf.toString());
        continue;
      }
      final sz100 = (el.fontSize * 100).round().clamp(1000, 7200);
      final colHex = _cleanHex(el.colorHex);
      final paras = StringBuffer();
      final lines = el.kind == 'bullets' ? el.bullets : [el.text];
      for (final ln in lines.where((x) => x.trim().isNotEmpty)) {
        final txt = el.kind == 'bullets' ? '• $ln' : ln;
        paras.writeln(
          '<a:p><a:r><a:rPr sz="$sz100"${el.bold ? ' b="1"' : ''}${el.italic ? ' i="1"' : ''}>'
          '${colHex.isNotEmpty ? '<a:solidFill><a:srgbClr val="$colHex"/></a:solidFill>' : ''}'
          '</a:rPr><a:t>${_xmlEsc(txt)}</a:t></a:r></a:p>',
        );
      }
      spTree.writeln(
        '<p:sp><p:nvSpPr><p:cNvPr id="${spId++}" name="Shape"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
        '<p:spPr><a:xfrm><a:off x="$ox" y="$oy"/><a:ext cx="$ex" cy="$ey"/></a:xfrm></p:spPr>'
        '<p:txBody><a:bodyPr/><a:lstStyle/>$paras</p:txBody></p:sp>',
      );
    }

    if (s.speakerNotes.trim().isNotEmpty) {
      final rid = 'rId${ridSeq++}';
      slideRels.add('<Relationship Id="$rid" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide" Target="../notesSlides/notesSlide$sNum.xml"/>');
      ct.writeln('<Override PartName="/ppt/notesSlides/notesSlide$sNum.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml"/>');
      _addUtf8Entry(
        arc,
        'ppt/notesSlides/notesSlide$sNum.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<p:notes xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
            '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
            '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Notes"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
            '<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>${_xmlEsc(s.speakerNotes)}</a:t></a:r></a:p></p:txBody></p:sp>'
            '</p:spTree></p:cSld></p:notes>',
      );
    }

    final bgHex = _cleanHex(s.bgHex).isNotEmpty ? _cleanHex(s.bgHex) : 'FFFFFF';
    _addUtf8Entry(
      arc,
      'ppt/slides/slide$sNum.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
          '<p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="$bgHex"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>'
          '<p:spTree>$spTree</p:spTree></p:cSld></p:sld>',
    );
    _addUtf8Entry(
      arc,
      'ppt/slides/_rels/slide$sNum.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${slideRels.join()}</Relationships>',
    );
  }

  for (final e in mediaExts) {
    final mime = e == 'png' ? 'image/png' : (e == 'webp' ? 'image/webp' : 'image/jpeg');
    ct.writeln('<Default Extension="$e" ContentType="$mime"/>');
  }
  ct.writeln('</Types>');
  pres.writeln('</p:sldIdLst><p:sldSz cx="${cxMax.round()}" cy="${cyMax.round()}" type="screen16x9"/></p:presentation>');
  presRels.writeln('</Relationships>');
  _addUtf8Entry(arc, '[Content_Types].xml', ct.toString());
  _addUtf8Entry(
    arc,
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
        '</Relationships>',
  );
  _addUtf8Entry(arc, 'ppt/presentation.xml', pres.toString());
  _addUtf8Entry(arc, 'ppt/_rels/presentation.xml.rels', presRels.toString());
  return Uint8List.fromList(ZipEncoder().encode(arc));
}
