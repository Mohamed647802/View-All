import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';
import 'core.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'universal_save.dart';

/// Shared cached Arabic+Latin font bundle for `package:pdf` generation.
class _PdfFontBundle {
  final pw.Font regular;
  final pw.Font bold;
  final pw.Font mono;
  const _PdfFontBundle(this.regular, this.bold, this.mono);

  static _PdfFontBundle? _cached;

  static Future<_PdfFontBundle> load() async {
    if (_cached != null) return _cached!;
    final regData = await rootBundle.load('assets/fonts/Cairo.ttf');
    final boldData = await rootBundle.load('assets/fonts/Tajawal-Bold.ttf');
    final monoData = await rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf');
    _cached = _PdfFontBundle(
      pw.Font.ttf(regData),
      pw.Font.ttf(boldData),
      pw.Font.ttf(monoData),
    );
    return _cached!;
  }
}

bool _hasArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

enum _DocBlockKind { h1, h2, body, code, quote, bullet, divider, table }

class _DocBlock {
  final _DocBlockKind kind;
  final String text;
  final List<List<String>>? rows;
  const _DocBlock(this.kind, this.text, {this.rows});
}

List<List<String>> _parseCsvRows(String input, {int maxRows = 400}) {
  final out = <List<String>>[];
  final lines = const LineSplitter().convert(input);
  for (final line in lines) {
    if (out.length >= maxRows) break;
    if (line.trim().isEmpty) continue;
    final row = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        row.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    row.add(buf.toString().trim());
    out.add(row);
  }
  return out;
}

List<_DocBlock> _parseMarkdownBlocks(String text) {
  final blocks = <_DocBlock>[];
  final lines = const LineSplitter().convert(text);
  var inCode = false;
  final codeBuf = StringBuffer();
  for (final raw in lines) {
    final trimmed = raw.trimRight();
    if (trimmed.startsWith('```')) {
      if (inCode) {
        blocks.add(_DocBlock(_DocBlockKind.code, codeBuf.toString()));
        codeBuf.clear();
        inCode = false;
      } else {
        inCode = true;
      }
      continue;
    }
    if (inCode) {
      codeBuf.writeln(raw);
      continue;
    }
    if (trimmed.isEmpty) continue;
    if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
      blocks.add(const _DocBlock(_DocBlockKind.divider, ''));
    } else if (trimmed.startsWith('# ')) {
      blocks.add(_DocBlock(_DocBlockKind.h1, trimmed.substring(2).trim()));
    } else if (trimmed.startsWith('## ') || trimmed.startsWith('### ')) {
      blocks.add(_DocBlock(_DocBlockKind.h2, trimmed.replaceFirst(RegExp(r'^#+\s*'), '')));
    } else if (trimmed.startsWith('> ')) {
      blocks.add(_DocBlock(_DocBlockKind.quote, trimmed.substring(2).trim()));
    } else if (RegExp(r'^([-*+]|\d+\.)\s+').hasMatch(trimmed)) {
      blocks.add(_DocBlock(_DocBlockKind.bullet, trimmed.replaceFirst(RegExp(r'^([-*+]|\d+\.)\s+'), '')));
    } else {
      blocks.add(_DocBlock(_DocBlockKind.body, trimmed.replaceAll('**', '').replaceAll('`', '')));
    }
  }
  if (inCode && codeBuf.isNotEmpty) {
    blocks.add(_DocBlock(_DocBlockKind.code, codeBuf.toString()));
  }
  return blocks;
}

List<_DocBlock> _parseHtmlBlocks(String htmlStr) {
  final doc = html_parser.parse(htmlStr);
  doc.querySelectorAll('script,style,noscript').forEach((e) => e.remove());
  final blocks = <_DocBlock>[];
  final root = doc.body;
  if (root == null) return blocks;
  for (final el in root.children) {
    final tag = el.localName?.toLowerCase() ?? '';
    final txt = el.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (txt.isEmpty) continue;
    switch (tag) {
      case 'h1':
        blocks.add(_DocBlock(_DocBlockKind.h1, txt));
      case 'h2':
      case 'h3':
      case 'h4':
        blocks.add(_DocBlock(_DocBlockKind.h2, txt));
      case 'pre':
      case 'code':
        blocks.add(_DocBlock(_DocBlockKind.code, el.text.trim()));
      case 'blockquote':
        blocks.add(_DocBlock(_DocBlockKind.quote, txt));
      case 'ul':
      case 'ol':
        for (final li in el.querySelectorAll('li')) {
          final lt = li.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (lt.isNotEmpty) blocks.add(_DocBlock(_DocBlockKind.bullet, lt));
        }
      case 'table':
        final rows = <List<String>>[];
        for (final tr in el.querySelectorAll('tr').take(250)) {
          final cells = tr
              .querySelectorAll('th,td')
              .map((c) => c.text.replaceAll(RegExp(r'\s+'), ' ').trim())
              .toList();
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) blocks.add(_DocBlock(_DocBlockKind.table, '', rows: rows));
      default:
        blocks.add(_DocBlock(_DocBlockKind.body, txt));
    }
  }
  if (blocks.isEmpty) {
    final fallback = root.text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    if (fallback.isNotEmpty) {
      for (final para in fallback.split('\n')) {
        if (para.trim().isNotEmpty) blocks.add(_DocBlock(_DocBlockKind.body, para.trim()));
      }
    }
  }
  return blocks;
}

String _colLettersToIdx(String ref) {
  return ref.replaceAll(RegExp(r'[0-9]'), '');
}

int _excelColToIndex(String col) {
  var idx = 0;
  for (final code in col.toUpperCase().codeUnits) {
    if (code >= 65 && code <= 90) idx = idx * 26 + (code - 64);
  }
  return (idx - 1).clamp(0, 200);
}

List<_DocBlock> _parseZipOfficeOrEpub(String path, String ext) {
  final blocks = <_DocBlock>[];
  InputFileStream? input;
  try {
    input = InputFileStream(path);
    final archive = ZipDecoder().decodeStream(input);
    if (ext == '.docx') {
      final docFile = archive.files.where((f) => f.name == 'word/document.xml').firstOrNull;
      if (docFile != null) {
        final xml = XmlDocument.parse(utf8.decode(docFile.content as List<int>, allowMalformed: true));
        final body = xml.findAllElements('body', namespace: '*').firstOrNull;
        if (body != null) {
          for (final node in body.childElements) {
            final ln = node.localName;
            if (ln == 'p') {
              final txt = node.findAllElements('t', namespace: '*').map((e) => e.innerText).join().trim();
              if (txt.isEmpty) continue;
              final st = node.findAllElements('pStyle', namespace: '*').firstOrNull?.getAttribute('w:val') ?? '';
              if (st.toLowerCase().contains('heading1') || st.toLowerCase() == 'title') {
                blocks.add(_DocBlock(_DocBlockKind.h1, txt));
              } else if (st.toLowerCase().contains('heading')) {
                blocks.add(_DocBlock(_DocBlockKind.h2, txt));
              } else {
                blocks.add(_DocBlock(_DocBlockKind.body, txt));
              }
            } else if (ln == 'tbl') {
              final rows = <List<String>>[];
              for (final tr in node.findElements('tr', namespace: '*').take(250)) {
                final r = <String>[];
                for (final tc in tr.findElements('tc', namespace: '*')) {
                  r.add(tc.findAllElements('t', namespace: '*').map((e) => e.innerText).join(' ').trim());
                }
                if (r.isNotEmpty) rows.add(r);
              }
              if (rows.isNotEmpty) blocks.add(_DocBlock(_DocBlockKind.table, '', rows: rows));
            }
          }
        }
      }
    } else if (ext == '.xlsx') {
      final shared = <String>[];
      final ssFile = archive.files.where((f) => f.name == 'xl/sharedStrings.xml').firstOrNull;
      if (ssFile != null) {
        final xml = XmlDocument.parse(utf8.decode(ssFile.content as List<int>, allowMalformed: true));
        for (final si in xml.findAllElements('si', namespace: '*')) {
          shared.add(si.findAllElements('t', namespace: '*').map((e) => e.innerText).join());
        }
      }
      final sheetNames = <String>[];
      final wbFile = archive.files.where((f) => f.name == 'xl/workbook.xml').firstOrNull;
      if (wbFile != null) {
        final xml = XmlDocument.parse(utf8.decode(wbFile.content as List<int>, allowMalformed: true));
        for (final sh in xml.findAllElements('sheet', namespace: '*')) {
          sheetNames.add(sh.getAttribute('name') ?? 'Sheet');
        }
      }
      final sheets = archive.files
          .where((f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml'))
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      for (var i = 0; i < sheets.length; i++) {
        final title = i < sheetNames.length ? sheetNames[i] : 'Sheet ${i + 1}';
        blocks.add(_DocBlock(_DocBlockKind.h2, title));
        final xml = XmlDocument.parse(utf8.decode(sheets[i].content as List<int>, allowMalformed: true));
        final rows = <List<String>>[];
        for (final rowEl in xml.findAllElements('row', namespace: '*').take(250)) {
          final cells = <int, String>{};
          var maxCol = -1;
          for (final c in rowEl.findElements('c', namespace: '*')) {
            final col = _excelColToIndex(_colLettersToIdx(c.getAttribute('r') ?? 'A1'));
            if (col > maxCol) maxCol = col;
            final ty = c.getAttribute('t');
            String val = '';
            if (ty == 's') {
              final si = int.tryParse(c.findElements('v', namespace: '*').firstOrNull?.innerText ?? '');
              if (si != null && si >= 0 && si < shared.length) val = shared[si];
            } else if (ty == 'inlineStr') {
              val = c.findAllElements('t', namespace: '*').map((e) => e.innerText).join();
            } else {
              val = c.findElements('v', namespace: '*').firstOrNull?.innerText ?? '';
            }
            cells[col] = val;
          }
          if (maxCol >= 0) {
            final colsCap = maxCol.clamp(0, 12);
            rows.add([for (var k = 0; k <= colsCap; k++) cells[k] ?? '']);
          }
        }
        if (rows.isNotEmpty) blocks.add(_DocBlock(_DocBlockKind.table, '', rows: rows));
      }
    } else if (ext == '.pptx') {
      final slides = archive.files
          .where((f) => f.name.startsWith('ppt/slides/slide') && f.name.endsWith('.xml'))
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      for (var i = 0; i < slides.length; i++) {
        blocks.add(_DocBlock(_DocBlockKind.h2, '${tr('شريحة', 'Slide')} ${i + 1}'));
        final xml = XmlDocument.parse(utf8.decode(slides[i].content as List<int>, allowMalformed: true));
        for (final pEl in xml.findAllElements('p', namespace: '*')) {
          final t = pEl.findAllElements('t', namespace: '*').map((e) => e.innerText).join().trim();
          if (t.isNotEmpty) blocks.add(_DocBlock(_DocBlockKind.body, t));
        }
        blocks.add(const _DocBlock(_DocBlockKind.divider, ''));
      }
    } else if (ext == '.epub') {
      final container = archive.files.where((f) => f.name.endsWith('container.xml')).firstOrNull;
      if (container != null) {
        final cXml = XmlDocument.parse(utf8.decode(container.content as List<int>, allowMalformed: true));
        final opfPath = cXml.findAllElements('rootfile', namespace: '*').firstOrNull?.getAttribute('full-path');
        final opfFile = opfPath == null ? null : archive.files.where((f) => f.name == opfPath).firstOrNull;
        if (opfFile != null) {
          final opfDir = p.posix.dirname(opfPath!);
          final opfXml = XmlDocument.parse(utf8.decode(opfFile.content as List<int>, allowMalformed: true));
          final manifest = <String, String>{};
          for (final item in opfXml.findAllElements('item', namespace: '*')) {
            final id = item.getAttribute('id');
            final href = item.getAttribute('href');
            if (id != null && href != null) {
              manifest[id] = opfDir == '.' ? href : p.posix.normalize(p.posix.join(opfDir, href));
            }
          }
          for (final ref in opfXml.findAllElements('itemref', namespace: '*').take(120)) {
            final idref = ref.getAttribute('idref');
            final chPath = idref == null ? null : manifest[idref];
            final chFile = chPath == null ? null : archive.files.where((f) => f.name == chPath).firstOrNull;
            if (chFile != null) {
              final htmlStr = utf8.decode(chFile.content as List<int>, allowMalformed: true);
              blocks.addAll(_parseHtmlBlocks(htmlStr));
              blocks.add(const _DocBlock(_DocBlockKind.divider, ''));
            }
          }
        }
      }
    }
  } finally {
    input?.close();
  }
  return blocks;
}

Future<String> _readWindowedText(String path, {int maxBytes = 1024 * 512}) async {
  final f = File(path);
  final len = await f.length();
  final raf = await f.open(mode: FileMode.read);
  try {
    final toRead = len > maxBytes ? maxBytes : len;
    final bytes = await raf.read(toRead);
    final str = utf8.decode(bytes, allowMalformed: true);
    if (len > maxBytes) {
      return '$str\n\n... (${tr('تم الاكتفاء بأول 512 KB للحفاظ على سرعة التحويل', 'Truncated to first 512 KB for fast PDF export')})';
    }
    return str;
  } finally {
    await raf.close();
  }
}

Future<List<_DocBlock>> _extractLegacyBinaryText(String path) async {
  final f = File(path);
  final raf = await f.open(mode: FileMode.read);
  try {
    final len = await f.length();
    final bytes = await raf.read(len > 1024 * 1024 ? 1024 * 1024 : len);
    final sb = StringBuffer();
    final runs = <String>[];
    for (final b in bytes) {
      if ((b >= 32 && b <= 126) || b == 10 || b == 13 || b == 9) {
        sb.writeCharCode(b);
      } else {
        if (sb.length >= 6) runs.add(sb.toString().trim());
        sb.clear();
      }
    }
    if (sb.length >= 6) runs.add(sb.toString().trim());
    return runs
        .where((s) => s.length >= 6 && RegExp(r'[A-Za-z0-9]').hasMatch(s))
        .take(500)
        .map((s) => _DocBlock(_DocBlockKind.body, s))
        .toList();
  } finally {
    await raf.close();
  }
}

List<pw.Widget> _renderBlocksToWidgets(
  List<_DocBlock> blocks,
  _PdfFontBundle fonts, {
  double fontSize = 11.5,
  bool lineNumbers = false,
}) {
  final out = <pw.Widget>[];
  var codeLineBase = 1;
  for (final b in blocks) {
    final rtl = _hasArabic(b.text);
    final dir = rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    final align = rtl ? pw.TextAlign.right : pw.TextAlign.left;
    switch (b.kind) {
      case _DocBlockKind.h1:
        out.add(
          pw.Container(
            width: double.infinity,
            margin: const pw.EdgeInsets.only(top: 12, bottom: 6),
            padding: const pw.EdgeInsets.only(bottom: 4),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: PdfColors.blue700, width: 1.5)),
            ),
            child: pw.Directionality(
              textDirection: dir,
              child: pw.Text(
                b.text,
                textAlign: align,
                style: pw.TextStyle(font: fonts.bold, fontSize: fontSize + 6, color: PdfColors.blue900),
              ),
            ),
          ),
        );
      case _DocBlockKind.h2:
        out.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
            child: pw.Directionality(
              textDirection: dir,
              child: pw.Text(
                b.text,
                textAlign: align,
                style: pw.TextStyle(font: fonts.bold, fontSize: fontSize + 2.5, color: PdfColors.blueGrey800),
              ),
            ),
          ),
        );
      case _DocBlockKind.body:
        out.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Directionality(
              textDirection: dir,
              child: pw.Text(
                b.text,
                textAlign: align,
                style: pw.TextStyle(font: fonts.regular, fontSize: fontSize, lineSpacing: 3),
              ),
            ),
          ),
        );
      case _DocBlockKind.bullet:
        out.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 3, left: 10, right: 10),
            child: pw.Directionality(
              textDirection: dir,
              child: pw.Text(
                '• ${b.text}',
                textAlign: align,
                style: pw.TextStyle(font: fonts.regular, fontSize: fontSize, lineSpacing: 2.5),
              ),
            ),
          ),
        );
      case _DocBlockKind.quote:
        out.add(
          pw.Container(
            width: double.infinity,
            margin: const pw.EdgeInsets.symmetric(vertical: 4),
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.blueGrey50,
              border: pw.Border(
                right: rtl ? const pw.BorderSide(color: PdfColors.blue600, width: 3) : pw.BorderSide.none,
                left: !rtl ? const pw.BorderSide(color: PdfColors.blue600, width: 3) : pw.BorderSide.none,
              ),
            ),
            child: pw.Directionality(
              textDirection: dir,
              child: pw.Text(
                b.text,
                textAlign: align,
                style: pw.TextStyle(font: fonts.regular, fontSize: fontSize - 0.5, color: PdfColors.blueGrey800),
              ),
            ),
          ),
        );
      case _DocBlockKind.code:
        final lines = const LineSplitter().convert(b.text);
        final chunkSize = 40;
        for (var i = 0; i < lines.length; i += chunkSize) {
          final slice = lines.sublist(i, (i + chunkSize).clamp(0, lines.length));
          final numbered = lineNumbers
              ? [
                  for (var j = 0; j < slice.length; j++)
                    '${(codeLineBase + i + j).toString().padLeft(4)} | ${slice[j]}',
                ].join('\n')
              : slice.join('\n');
          out.add(
            pw.Container(
              width: double.infinity,
              margin: const pw.EdgeInsets.only(bottom: 4),
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: pw.BorderRadius.circular(4),
                border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
              ),
              child: pw.Directionality(
                textDirection: pw.TextDirection.ltr,
                child: pw.Text(
                  numbered,
                  style: pw.TextStyle(font: fonts.mono, fontSize: (fontSize - 2).clamp(7.0, 12.0), color: PdfColors.blueGrey900),
                ),
              ),
            ),
          );
        }
        codeLineBase += lines.length;
      case _DocBlockKind.divider:
        out.add(pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 6),
          child: pw.Divider(color: PdfColors.grey400, thickness: 0.8),
        ));
      case _DocBlockKind.table:
        final rows = b.rows;
        if (rows != null && rows.isNotEmpty) {
          final maxCols = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m).clamp(1, 10);
          final normalized = [
            for (final r in rows)
              [for (var c = 0; c < maxCols; c++) c < r.length ? r[c] : ''],
          ];
          out.add(
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 6),
              child: pw.TableHelper.fromTextArray(
                data: normalized,
                headerStyle: pw.TextStyle(font: fonts.bold, fontSize: (fontSize - 1.5).clamp(7.5, 11.0), color: PdfColors.white),
                headerDecoration: const pw.BoxDecoration(color: PdfColors.blue700),
                cellStyle: pw.TextStyle(font: fonts.regular, fontSize: (fontSize - 2).clamp(7.0, 10.5)),
                cellPadding: const pw.EdgeInsets.all(4),
                border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
                oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey50),
              ),
            ),
          );
        }
    }
  }
  return out;
}

Future<String> _savePdfBytesAtomically(Uint8List bytes, String targetPath) async {
  await Directory(p.dirname(targetPath)).create(recursive: true);
  final tmp = File('$targetPath.va_doc_${DateTime.now().microsecondsSinceEpoch}.tmp');
  await tmp.writeAsBytes(bytes, flush: true);
  final res = await atomicReplaceFile(
    stagedTmpPath: tmp.path,
    targetPath: targetPath,
    overwrite: false,
  );
  return res.path;
}

/// Converts any supported document/code/office/epub/csv/html/markdown file to a styled PDF.
Future<String?> convertAnyFileToPdfDialog(BuildContext context, {String? initialPath}) async {
  String? srcPath = initialPath;
  if (srcPath == null) {
    final picked = await pick(context, FType.office);
    if (picked == null || picked.isEmpty || !context.mounted) return null;
    srcPath = picked.first;
  }

  var pageFmtName = 'A4';
  var landscape = false;
  var fontSize = 11.0;
  var showLineNums = const {'.dart', '.js', '.ts', '.py', '.kt', '.java', '.c', '.cpp', '.json', '.xml', '.yaml', '.sql', '.css', '.sh', '.log'}
      .contains(p.extension(srcPath).toLowerCase());

  if (!context.mounted) return null;
  String? chosenOutPath;
  final go = await showDialog<String>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (_, setSt) => AlertDialog(
        title: Text(tr('تحويل الملف إلى PDF', 'Convert File to PDF')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(p.basename(srcPath!), style: const TextStyle(fontSize: 13.5, color: Colors.blueGrey)),
            const SizedBox(height: 12),
            Text(tr('حجم الصفحة', 'Page size'), style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'A4', label: Text('A4')),
                ButtonSegment(value: 'Letter', label: Text('Letter')),
                ButtonSegment(value: 'A5', label: Text('A5')),
              ],
              selected: {pageFmtName},
              onSelectionChanged: (s) => setSt(() => pageFmtName = s.first),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('اتجاه عرضي (Landscape)', 'Landscape orientation')),
              value: landscape,
              onChanged: (v) => setSt(() => landscape = v),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('أرقام السطور (للكود والنصوص)', 'Line numbers (code/text)')),
              value: showLineNums,
              onChanged: (v) => setSt(() => showLineNums = v),
            ),
            Row(children: [
              Text('${tr('حجم الخط', 'Font size')}: ${fontSize.toStringAsFixed(0)}'),
              Expanded(
                child: Slider(
                  min: 8,
                  max: 18,
                  divisions: 10,
                  value: fontSize,
                  onChanged: (v) => setSt(() => fontSize = v),
                ),
              ),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          OutlinedButton.icon(
            icon: const Icon(Icons.folder_open, size: 17),
            label: Text(tr('اختيار المكان...', 'Choose folder...')),
            onPressed: () => Navigator.pop(dc, 'pick'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(tr('تحويل وحفظ', 'Convert & Save')),
            onPressed: () => Navigator.pop(dc, 'go'),
          ),
        ],
      ),
    ),
  );
  if (go == null || !context.mounted) return null;

  final path = srcPath;
  if (go == 'pick' || AppState.alwaysAskSaveDir.value) {
    final loc = await pickSaveLocationDialog(
      context,
      initialFileName: '${p.basenameWithoutExtension(path)}.pdf',
      initialDir: isExternalTempPath(path) ? null : p.dirname(path),
      allowedExtensions: const ['pdf'],
      title: tr('مكان حفظ PDF المحوّل', 'Where to save converted PDF'),
    );
    if (loc == null || !context.mounted) return null;
    chosenOutPath = loc.path;
  }

  final saved = await busy<String?>(context, (st) async {
    st(tr('جاري تحليل محتوى الملف...', 'Parsing document content...'));
    final ext = p.extension(path).toLowerCase();
    List<_DocBlock> blocks;
    if (const {'.docx', '.xlsx', '.pptx', '.epub'}.contains(ext)) {
      blocks = _parseZipOfficeOrEpub(path, ext);
    } else if (const {'.doc', '.xls', '.ppt'}.contains(ext)) {
      blocks = await _extractLegacyBinaryText(path);
    } else if (ext == '.csv') {
      final raw = await _readWindowedText(path);
      final rows = _parseCsvRows(raw);
      blocks = rows.isEmpty ? const [] : [_DocBlock(_DocBlockKind.table, '', rows: rows)];
    } else if (ext == '.md') {
      blocks = _parseMarkdownBlocks(await _readWindowedText(path));
    } else if (ext == '.html' || ext == '.htm') {
      blocks = _parseHtmlBlocks(await _readWindowedText(path));
    } else if (const {'.dart', '.js', '.ts', '.py', '.kt', '.java', '.c', '.cpp', '.h', '.json', '.xml', '.yaml', '.yml', '.sql', '.css', '.sh', '.log'}.contains(ext)) {
      blocks = [_DocBlock(_DocBlockKind.code, await _readWindowedText(path))];
    } else {
      final raw = await _readWindowedText(path);
      blocks = const LineSplitter()
          .convert(raw)
          .where((l) => l.trim().isNotEmpty)
          .map((l) => _DocBlock(_DocBlockKind.body, l))
          .toList();
    }

    if (blocks.isEmpty) {
      throw Exception(tr('لم يُعثر على محتوى نصي قابل للتحويل في الملف', 'No convertible text content found'));
    }

    st(tr('جاري تنسيق صفحات PDF...', 'Laying out PDF pages...'));
    final fonts = await _PdfFontBundle.load();
    final baseFmt = switch (pageFmtName) {
      'Letter' => PdfPageFormat.letter,
      'A5' => PdfPageFormat.a5,
      _ => PdfPageFormat.a4,
    };
    final fmt = landscape ? baseFmt.landscape : baseFmt;
    final pdfDoc = pw.Document(
      title: p.basenameWithoutExtension(path),
      creator: 'View All',
      theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold, italic: fonts.regular, boldItalic: fonts.bold),
    );
    final widgets = _renderBlocksToWidgets(blocks, fonts, fontSize: fontSize, lineNumbers: showLineNums);
    final title = p.basename(path);
    pdfDoc.addPage(
      pw.MultiPage(
        pageFormat: fmt,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(title, style: pw.TextStyle(font: fonts.bold, fontSize: 9, color: PdfColors.grey600)),
              pw.Text('View All', style: pw.TextStyle(font: fonts.regular, fontSize: 8.5, color: PdfColors.grey500)),
            ],
          ),
        ),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.center,
          child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}',
              style: pw.TextStyle(font: fonts.regular, fontSize: 9, color: PdfColors.grey600)),
        ),
        build: (_) => widgets,
      ),
    );

    st(tr('جاري الحفظ الآمن...', 'Saving safely...'));
    final outPath = chosenOutPath ?? await uniquePath(await outDirPath(), '${p.basenameWithoutExtension(path)}.pdf');
    final bytes = await pdfDoc.save();
    return _savePdfBytesAtomically(bytes, outPath);
  });

  if (saved != null && context.mounted) {
    savedSnack(context, saved);
  }
  return saved;
}

/// Generates a clean styled PDF summary report of PDF bookmarks and annotations.
Future<String?> exportAnnotationsSummaryPdf({
  required BuildContext context,
  required String sourcePdfName,
  required List<int> bookmarks,
  required List<({int page, String kindLabel, String text, Color color})> entries,
}) async {
  return busy<String?>(context, (st) async {
    st(tr('جاري إنشاء ملخص PDF...', 'Building summary PDF...'));
    final fonts = await _PdfFontBundle.load();
    final pdfDoc = pw.Document(
      title: '${tr('ملخص', 'Summary')} - $sourcePdfName',
      creator: 'View All',
      theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
    );
    final widgets = <pw.Widget>[
      pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Text(
          '${tr('ملخص التعليقات والملاحظات', 'Annotations & Notes Summary')}: $sourcePdfName',
          style: pw.TextStyle(font: fonts.bold, fontSize: 16, color: PdfColors.blue900),
        ),
      ),
      pw.SizedBox(height: 8),
      if (bookmarks.isNotEmpty) ...[
        pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Text(
            '${tr('الصفحات المرجعية', 'Bookmarked pages')}: ${bookmarks.join('، ')}',
            style: pw.TextStyle(font: fonts.bold, fontSize: 11.5, color: PdfColors.orange800),
          ),
        ),
        pw.SizedBox(height: 10),
      ],
      pw.Divider(color: PdfColors.grey400),
      for (final e in entries)
        pw.Container(
          margin: const pw.EdgeInsets.only(top: 6, bottom: 4),
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            color: PdfColors.grey50,
            borderRadius: pw.BorderRadius.circular(5),
            border: pw.Border.all(color: PdfColors.grey300, width: 0.6),
          ),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Text('${t('page')} ${e.page}', style: pw.TextStyle(font: fonts.bold, fontSize: 10.5, color: PdfColors.blue800)),
              pw.Directionality(
                textDirection: pw.TextDirection.rtl,
                child: pw.Text(e.kindLabel, style: pw.TextStyle(font: fonts.bold, fontSize: 10, color: PdfColors.blueGrey700)),
              ),
            ]),
            if (e.text.trim().isNotEmpty) ...[
              pw.SizedBox(height: 4),
              pw.Directionality(
                textDirection: _hasArabic(e.text) ? pw.TextDirection.rtl : pw.TextDirection.ltr,
                child: pw.Text(e.text, style: pw.TextStyle(font: fonts.regular, fontSize: 11)),
              ),
            ],
          ]),
        ),
    ];
    pdfDoc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => widgets,
      ),
    );
    final outDir = await outDirPath();
    final base = p.basenameWithoutExtension(sourcePdfName);
    final outPath = await uniquePath(outDir, '${base}_summary.pdf');
    return _savePdfBytesAtomically(await pdfDoc.save(), outPath);
  });
}
