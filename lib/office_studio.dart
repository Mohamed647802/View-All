import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'core.dart';
import 'doc_to_pdf.dart';
import 'file_manager.dart';
import 'other_viewers.dart';
import 'pdf_ocr_scanner.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'universal_save.dart';
import 'viewers.dart';

// ───────────────────────── XML / CSV / OOXML Builders ─────────────────────────

String _xmlEsc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _colLetter(int idx) {
  var n = idx + 1;
  final sb = StringBuffer();
  while (n > 0) {
    final rem = (n - 1) % 26;
    sb.writeCharCode(65 + rem);
    n = (n - 1) ~/ 26;
  }
  return sb.toString().split('').reversed.join();
}

bool _hasArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

List<List<String>> parseCsvString(String input) {
  final out = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (ch == '"') {
      if (inQ && i + 1 < input.length && input[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        inQ = !inQ;
      }
    } else if (ch == ',' && !inQ) {
      row.add(cell.toString());
      cell.clear();
    } else if ((ch == '\n' || ch == '\r') && !inQ) {
      if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') i++;
      row.add(cell.toString());
      cell.clear();
      if (row.any((c) => c.isNotEmpty)) out.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString());
  if (row.any((c) => c.isNotEmpty)) out.add(row);
  return out;
}

String buildCsvString(List<List<String>> rows) {
  final sb = StringBuffer();
  for (final r in rows) {
    for (var i = 0; i < r.length; i++) {
      if (i > 0) sb.write(',');
      final v = r[i];
      if (v.contains(',') || v.contains('"') || v.contains('\n') || v.contains('\r')) {
        sb.write('"${v.replaceAll('"', '""')}"');
      } else {
        sb.write(v);
      }
    }
    sb.writeln();
  }
  return sb.toString();
}

class EditableSheet {
  String name;
  List<List<String>> rows;
  EditableSheet({required this.name, required this.rows});

  EditableSheet normalize() {
    if (rows.isEmpty) rows = [['', '', ''], ['', '', '']];
    final maxC = rows.fold<int>(1, (m, r) => math.max(m, r.length));
    for (final r in rows) {
      while (r.length < maxC) {
        r.add('');
      }
    }
    return this;
  }

  Map<String, dynamic> toMap() => {'name': name, 'rows': rows};
  factory EditableSheet.fromMap(Map<String, dynamic> m) => EditableSheet(
        name: '${m['name'] ?? 'Sheet'}',
        rows: [
          for (final r in (m['rows'] as List))
            [for (final c in (r as List)) '$c'],
        ],
      );
}

void _addUtf8File(Archive arc, String name, String content) {
  final bytes = utf8.encode(content);
  arc.addFile(ArchiveFile(name, bytes.length, bytes));
}

Uint8List buildXlsxBytes(List<EditableSheet> sheets) {
  final safeSheets = sheets.isEmpty ? [EditableSheet(name: 'Sheet 1', rows: [['']])] : sheets;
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
  _addUtf8File(arc, '[Content_Types].xml', ct.toString());

  _addUtf8File(
    arc,
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
  );

  final wb = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
    ..writeln('<sheets>');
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
  _addUtf8File(arc, 'xl/workbook.xml', wb.toString());
  _addUtf8File(arc, 'xl/_rels/workbook.xml.rels', wbRels.toString());

  _addUtf8File(
    arc,
    'xl/styles.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>'
        '<fills count="3"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF1E88E5"/><bgColor indexed="64"/></patternFill></fill></fills>'
        '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>'
        '<border><left style="thin"><color rgb="FFCBD5E1"/></left><right style="thin"><color rgb="FFCBD5E1"/></right>'
        '<top style="thin"><color rgb="FFCBD5E1"/></top><bottom style="thin"><color rgb="FFCBD5E1"/></bottom><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>'
        '</cellXfs></styleSheet>',
  );

  for (var si = 0; si < safeSheets.length; si++) {
    final sheet = safeSheets[si];
    final rtl = sheet.rows.any((r) => r.any(_hasArabic));
    final ws = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..writeln('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..writeln('<sheetViews><sheetView workbookViewId="0" rightToLeft="${rtl ? '1' : '0'}"/></sheetViews>')
      ..writeln('<sheetData>');
    for (var ri = 0; ri < sheet.rows.length; ri++) {
      final row = sheet.rows[ri];
      ws.writeln('<row r="${ri + 1}">');
      final styleId = ri == 0 ? 1 : 0;
      for (var ci = 0; ci < row.length; ci++) {
        final raw = row[ci];
        final ref = '${_colLetter(ci)}${ri + 1}';
        final numVal = num.tryParse(raw.trim());
        if (ri > 0 && raw.trim().isNotEmpty && numVal != null && numVal.isFinite) {
          ws.writeln('<c r="$ref" s="$styleId"><v>${raw.trim()}</v></c>');
        } else {
          ws.writeln('<c r="$ref" s="$styleId" t="inlineStr"><is><t xml:space="preserve">${_xmlEsc(raw)}</t></is></c>');
        }
      }
      ws.writeln('</row>');
    }
    ws.writeln('</sheetData></worksheet>');
    _addUtf8File(arc, 'xl/worksheets/sheet${si + 1}.xml', ws.toString());
  }

  return Uint8List.fromList(ZipEncoder().encode(arc));
}

Uint8List _encodeXlsxIsolate(List<Map<String, dynamic>> rawSheets) =>
    buildXlsxBytes(rawSheets.map(EditableSheet.fromMap).toList());

class EditableDocBlock {
  bool isHeading;
  bool isTable;
  String text;
  List<List<String>> rows;
  EditableDocBlock({this.isHeading = false, this.isTable = false, this.text = '', this.rows = const []});
}

Uint8List buildDocxBytes(List<EditableDocBlock> blocks) {
  final arc = Archive();
  _addUtf8File(
    arc,
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '</Types>',
  );
  _addUtf8File(
    arc,
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
  );

  final body = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>');
  for (final b in blocks) {
    if (b.isTable && b.rows.isNotEmpty) {
      final hasAr = b.rows.any((r) => r.any(_hasArabic));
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
      for (var ri = 0; ri < b.rows.length; ri++) {
        body.writeln('<w:tr>');
        for (final cell in b.rows[ri]) {
          final cAr = _hasArabic(cell);
          body.writeln(
            '<w:tc><w:p><w:pPr>${cAr ? '<w:bidi/>' : ''}</w:pPr>'
            '<w:r><w:rPr>${ri == 0 ? '<w:b/>' : ''}</w:rPr>'
            '<w:t xml:space="preserve">${_xmlEsc(cell)}</w:t></w:r></w:p></w:tc>',
          );
        }
        body.writeln('</w:tr>');
      }
      body.writeln('</w:tbl>');
    } else {
      final isArTxt = _hasArabic(b.text);
      body.writeln(
        '<w:p><w:pPr>${b.isHeading ? '<w:pStyle w:val="Heading1"/>' : ''}${isArTxt ? '<w:bidi/>' : ''}</w:pPr>'
        '<w:r><w:rPr>${b.isHeading ? '<w:b/><w:sz w:val="32"/>' : '<w:sz w:val="24"/>'}</w:rPr>'
        '<w:t xml:space="preserve">${_xmlEsc(b.text)}</w:t></w:r></w:p>',
      );
    }
  }
  body.writeln('<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:body></w:document>');
  _addUtf8File(arc, 'word/document.xml', body.toString());
  return Uint8List.fromList(ZipEncoder().encode(arc));
}

class EditableSlide {
  String title;
  List<String> bullets;
  EditableSlide({required this.title, required this.bullets});
}

Uint8List buildPptxBytes(List<EditableSlide> slides) {
  final safe = slides.isEmpty ? [EditableSlide(title: 'Slide 1', bullets: [''])] : slides;
  final arc = Archive();

  final ct = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
    ..writeln('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
    ..writeln('<Default Extension="xml" ContentType="application/xml"/>')
    ..writeln('<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>');
  for (var i = 0; i < safe.length; i++) {
    ct.writeln('<Override PartName="/ppt/slides/slide${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>');
  }
  ct.writeln('</Types>');
  _addUtf8File(arc, '[Content_Types].xml', ct.toString());

  _addUtf8File(
    arc,
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
        '</Relationships>',
  );

  final pres = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">')
    ..writeln('<p:sldIdLst>');
  final presRels = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..writeln('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < safe.length; i++) {
    pres.writeln('<p:sldId id="${256 + i}" r:id="rId${i + 1}"/>');
    presRels.writeln('<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide${i + 1}.xml"/>');
  }
  pres.writeln('</p:sldIdLst><p:sldSz cx="12192000" cy="6858000" type="screen16x9"/></p:presentation>');
  presRels.writeln('</Relationships>');
  _addUtf8File(arc, 'ppt/presentation.xml', pres.toString());
  _addUtf8File(arc, 'ppt/_rels/presentation.xml.rels', presRels.toString());

  for (var i = 0; i < safe.length; i++) {
    final s = safe[i];
    final paras = StringBuffer();
    if (s.title.trim().isNotEmpty) {
      paras.writeln('<a:p><a:r><a:rPr sz="3200" b="1"/><a:t>${_xmlEsc(s.title)}</a:t></a:r></a:p>');
    }
    for (final b in s.bullets.where((e) => e.trim().isNotEmpty)) {
      paras.writeln('<a:p><a:r><a:rPr sz="2000"/><a:t>• ${_xmlEsc(b)}</a:t></a:r></a:p>');
    }
    _addUtf8File(
      arc,
      'ppt/slides/slide${i + 1}.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
          '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
          '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Content"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
          '<p:spPr><a:xfrm><a:off x="600000" y="500000"/><a:ext cx="10992000" cy="5858000"/></a:xfrm></p:spPr>'
          '<p:txBody><a:bodyPr/><a:lstStyle/>$paras</p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>',
    );
    _addUtf8File(
      arc,
      'ppt/slides/_rels/slide${i + 1}.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"/>',
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(arc));
}

// ───────────────────────── Interactive Table / Spreadsheet Editor ─────────────────────────

class TableEditorScreen extends StatefulWidget {
  final String? initialPath;
  final String? initialDir;
  final List<EditableSheet>? initialSheets;
  final bool preferCsv;

  const TableEditorScreen({
    this.initialPath,
    this.initialDir,
    this.initialSheets,
    this.preferCsv = false,
    super.key,
  });

  @override
  State<TableEditorScreen> createState() => _TableEditorScreenState();
}

class _TableEditorScreenState extends State<TableEditorScreen> {
  late List<EditableSheet> _sheets;
  int _activeIdx = 0;
  String? _savedPath;
  bool _dirty = false;
  bool _searching = false;
  String _query = '';
  final _searchCtrl = TextEditingController();

  EditableSheet get _sheet => _sheets[_activeIdx.clamp(0, _sheets.length - 1)];
  bool get _isCsvPath => _savedPath != null && p.extension(_savedPath!).toLowerCase() == '.csv';

  @override
  void initState() {
    super.initState();
    _savedPath = widget.initialPath;
    if (widget.initialSheets != null && widget.initialSheets!.isNotEmpty) {
      _sheets = widget.initialSheets!.map((s) => EditableSheet(
            name: s.name,
            rows: [for (final r in s.rows) [...r]],
          ).normalize()).toList();
    } else {
      _sheets = [_blankSheet()];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.initialPath == null) _pickTemplate();
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  EditableSheet _blankSheet() => EditableSheet(
        name: tr('ورقة 1', 'Sheet 1'),
        rows: [
          [tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2'), tr('العمود 3', 'Col 3'), tr('العمود 4', 'Col 4')],
          for (var i = 0; i < 6; i++) ['', '', '', ''],
        ],
      );

  Future<void> _pickTemplate() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(tr('اختر قالب الجدول', 'Choose table template'), style: const TextStyle(fontSize: 16)),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.grid_on_rounded, color: Colors.blue),
            title: Text(tr('جدول فارغ', 'Blank table')),
            onTap: () => Navigator.pop(b, 'blank'),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_rounded, color: Colors.green),
            title: Text(tr('جدول مصروفات وميزانية', 'Expenses & budget')),
            onTap: () => Navigator.pop(b, 'budget'),
          ),
          ListTile(
            leading: const Icon(Icons.checklist_rounded, color: Colors.indigo),
            title: Text(tr('جدول مهام ومتابعة', 'Tasks tracker')),
            onTap: () => Navigator.pop(b, 'tasks'),
          ),
          ListTile(
            leading: const Icon(Icons.inventory_2_rounded, color: Colors.orange),
            title: Text(tr('جدول أصناف ومخزون', 'Inventory & prices')),
            onTap: () => Navigator.pop(b, 'inventory'),
          ),
        ]),
      ),
    );
    if (!mounted || choice == null || choice == 'blank') return;
    setState(() {
      _sheets = [
        switch (choice) {
          'budget' => EditableSheet(name: tr('المصروفات', 'Expenses'), rows: [
              [tr('البند', 'Item'), tr('الفئة', 'Category'), tr('المبلغ', 'Amount'), tr('التاريخ', 'Date'), tr('ملاحظات', 'Notes')],
              [tr('مثال: فواتير', 'Bills'), tr('أساسي', 'Essential'), '250', '2026-12-30', ''],
              ['', '', '', '', ''],
              ['', '', '', '', ''],
              ['', '', '', '', ''],
            ]),
          'tasks' => EditableSheet(name: tr('المهام', 'Tasks'), rows: [
              [tr('المهمة', 'Task'), tr('الأولوية', 'Priority'), tr('الحالة', 'Status'), tr('الموعد', 'Due date')],
              [tr('مهمة تجريبية', 'Sample task'), tr('عالية', 'High'), tr('قيد التنفيذ', 'In progress'), '2026-12-31'],
              ['', '', '', ''],
              ['', '', '', ''],
            ]),
          _ => EditableSheet(name: tr('المخزون', 'Inventory'), rows: [
              [tr('الصنف', 'Product'), tr('الكمية', 'Qty'), tr('السعر', 'Price'), tr('الإجمالي', 'Total')],
              [tr('منتج 1', 'Item 1'), '10', '50', '500'],
              ['', '', '', ''],
              ['', '', '', ''],
            ]),
        }
      ];
      _activeIdx = 0;
    });
  }

  Future<void> _editCell(int r, int c) async {
    final tc = TextEditingController(text: _sheet.rows[r][c]);
    final action = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('${_colLetter(c)}${r + 1}${r == 0 ? ' • ${tr('عنوان العمود', 'Header')}' : ''}'),
        content: TextField(
          controller: tc,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(
            hintText: tr('اكتب القيمة...', 'Enter value...'),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => Navigator.pop(dc, 'ok'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, 'clear'), child: Text(tr('مسح', 'Clear'))),
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          OutlinedButton(onPressed: () => Navigator.pop(dc, 'next_col'), child: Text(tr('التالي ←', 'Next'))),
          FilledButton(onPressed: () => Navigator.pop(dc, 'ok'), child: Text(t('ok'))),
        ],
      ),
    );
    final val = tc.text;
    tc.dispose();
    if (!mounted || action == null) return;
    setState(() {
      _sheet.rows[r][c] = action == 'clear' ? '' : val;
      _dirty = true;
    });
    if (action == 'next_col') {
      final nextC = c + 1;
      if (nextC < _sheet.rows[r].length) {
        await _editCell(r, nextC);
      } else if (r + 1 < _sheet.rows.length) {
        await _editCell(r + 1, 0);
      }
    }
  }

  void _addRow() {
    setState(() {
      final cols = _sheet.rows.isEmpty ? 3 : _sheet.rows.first.length;
      _sheet.rows.add(List.filled(cols, ''));
      _dirty = true;
    });
  }

  void _addColumn() {
    setState(() {
      final colIdx = _sheet.rows.isEmpty ? 0 : _sheet.rows.first.length;
      for (var r = 0; r < _sheet.rows.length; r++) {
        _sheet.rows[r].add(r == 0 ? '${tr('عمود', 'Col')} ${colIdx + 1}' : '');
      }
      _dirty = true;
    });
  }

  Future<void> _columnMenu(int c) async {
    final header = _sheet.rows.isNotEmpty && c < _sheet.rows.first.length ? _sheet.rows.first[c] : _colLetter(c);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.view_column_rounded, color: Colors.blue),
            title: Text('${tr('العمود', 'Column')} ${_colLetter(c)} ($header)'),
          ),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.analytics_outlined), title: Text(tr('إحصائيات العمود (المجموع / المتوسط)', 'Column stats (Sum / Avg)')), onTap: () => Navigator.pop(b, 'stats')),
          ListTile(leading: const Icon(Icons.functions_rounded), title: Text(tr('إدراج صف الإجمالي أسفل الجدول', 'Insert Total row')), onTap: () => Navigator.pop(b, 'total')),
          ListTile(leading: const Icon(Icons.arrow_upward), title: Text(tr('فرز تصاعدي', 'Sort ascending')), onTap: () => Navigator.pop(b, 'sort_asc')),
          ListTile(leading: const Icon(Icons.arrow_downward), title: Text(tr('فرز تنازلي', 'Sort descending')), onTap: () => Navigator.pop(b, 'sort_desc')),
          ListTile(leading: const Icon(Icons.add_box_outlined), title: Text(tr('إدراج عمود بعده', 'Insert column after')), onTap: () => Navigator.pop(b, 'ins_after')),
          if (_sheet.rows.first.length > 1)
            ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red), title: Text(tr('حذف العمود', 'Delete column'), style: const TextStyle(color: Colors.red)), onTap: () => Navigator.pop(b, 'del')),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'stats':
        final nums = <double>[];
        var filled = 0;
        for (var r = 1; r < _sheet.rows.length; r++) {
          final v = _sheet.rows[r][c].trim();
          if (v.isNotEmpty) filled++;
          final n = double.tryParse(v);
          if (n != null && n.isFinite) nums.add(n);
        }
        final sum = nums.fold<double>(0, (a, b) => a + b);
        final avg = nums.isEmpty ? 0.0 : sum / nums.length;
        final mn = nums.isEmpty ? 0.0 : nums.reduce(math.min);
        final mx = nums.isEmpty ? 0.0 : nums.reduce(math.max);
        await showDialog(
          context: context,
          builder: (dc) => AlertDialog(
            title: Text('${tr('إحصائيات العمود', 'Column stats')}: $header'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${tr('الخلايا الممتلئة', 'Filled cells')}: $filled'),
              Text('${tr('الأرقام', 'Numeric cells')}: ${nums.length}'),
              if (nums.isNotEmpty) ...[
                const Divider(),
                Text('${tr('المجموع (Sum)', 'Sum')}: ${sum.toStringAsFixed(2)}'),
                Text('${tr('المتوسط (Avg)', 'Average')}: ${avg.toStringAsFixed(2)}'),
                Text('${tr('الأقل (Min)', 'Min')}: ${mn.toStringAsFixed(2)}'),
                Text('${tr('الأعلى (Max)', 'Max')}: ${mx.toStringAsFixed(2)}'),
              ],
            ]),
            actions: [FilledButton(onPressed: () => Navigator.pop(dc), child: Text(t('ok')))],
          ),
        );
      case 'total':
        final cols = _sheet.rows.first.length;
        final row = List<String>.filled(cols, '');
        row[0] = tr('الإجمالي', 'Total');
        for (var ci = 1; ci < cols; ci++) {
          final nums = [
            for (var r = 1; r < _sheet.rows.length; r++) double.tryParse(_sheet.rows[r][ci].trim()),
          ].whereType<double>().toList();
          if (nums.isNotEmpty) {
            final s = nums.fold<double>(0, (a, b) => a + b);
            row[ci] = s == s.roundToDouble() ? '${s.round()}' : s.toStringAsFixed(2);
          }
        }
        setState(() {
          _sheet.rows.add(row);
          _dirty = true;
        });
      case 'sort_asc':
      case 'sort_desc':
        if (_sheet.rows.length <= 2) return;
        final asc = choice == 'sort_asc';
        setState(() {
          final headerRow = _sheet.rows.first;
          final data = _sheet.rows.skip(1).toList();
          data.sort((a, b) {
            final sa = a[c].trim();
            final sb = b[c].trim();
            final na = double.tryParse(sa);
            final nb = double.tryParse(sb);
            final cmp = (na != null && nb != null) ? na.compareTo(nb) : sa.toLowerCase().compareTo(sb.toLowerCase());
            return asc ? cmp : -cmp;
          });
          _sheet.rows = [headerRow, ...data];
          _dirty = true;
        });
      case 'ins_after':
        setState(() {
          for (var r = 0; r < _sheet.rows.length; r++) {
            _sheet.rows[r].insert(c + 1, r == 0 ? tr('عمود جديد', 'New col') : '');
          }
          _dirty = true;
        });
      case 'del':
        setState(() {
          for (final r in _sheet.rows) {
            r.removeAt(c);
          }
          _dirty = true;
        });
    }
  }

  Future<void> _addSheet() async {
    final name = await askText(context, tr('اسم الورقة الجديدة', 'New sheet name'), initial: '${tr('ورقة', 'Sheet')} ${_sheets.length + 1}');
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() {
      _sheets.add(EditableSheet(name: name.trim(), rows: [
        [tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2'), tr('العمود 3', 'Col 3')],
        ['', '', ''],
        ['', '', ''],
      ]));
      _activeIdx = _sheets.length - 1;
      _dirty = true;
    });
  }

  Future<void> _save({required bool saveAs}) async {
    final asCopy = saveAs || _savedPath == null || isExternalTempPath(_savedPath!) || volumeForPath(_savedPath!).readOnly;
    if (asCopy) {
      final exts = widget.preferCsv ? const ['csv', 'xlsx'] : const ['xlsx', 'csv'];
      final suggested = _savedPath != null
          ? p.basename(_savedPath!)
          : 'Table_${DateTime.now().millisecondsSinceEpoch % 100000}.${exts.first}';
      final choice = await pickSaveLocationDialog(
        context,
        initialFileName: suggested,
        initialDir: _savedPath != null && !isExternalTempPath(_savedPath!) ? p.dirname(_savedPath!) : widget.initialDir,
        allowedExtensions: exts,
        title: tr('حفظ الجدول واختيار المكان', 'Save table & choose location'),
      );
      if (choice == null || !mounted) return;
      final isCsv = p.extension(choice.path).toLowerCase() == '.csv';
      final res = await busy<SafeSaveResult>(context, (st) async {
        st(tr('جاري إنشاء وحفظ الجدول...', 'Saving spreadsheet...'));
        final bytes = isCsv
            ? Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(buildCsvString(_sheet.rows))])
            : await compute(_encodeXlsxIsolate, [for (final s in _sheets) s.toMap()]);
        final tmp = '${choice.path}.va_tbl_${DateTime.now().microsecondsSinceEpoch}.tmp';
        await File(tmp).writeAsBytes(bytes, flush: true);
        return atomicReplaceFile(stagedTmpPath: tmp, targetPath: choice.path, overwrite: choice.overwrite);
      });
      if (res != null && mounted) {
        setState(() {
          _savedPath = res.path;
          _dirty = false;
        });
        loadIndex(silent: true);
        fileManagerRev.value++;
        notifySaveResult(context, res);
      }
      return;
    }

    final target = _savedPath!;
    final isCsv = _isCsvPath;
    final res = await busy<SafeSaveResult>(context, (st) async {
      st(tr('جاري حفظ الجدول...', 'Saving table...'));
      final bytes = isCsv
          ? Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(buildCsvString(_sheet.rows))])
          : await compute(_encodeXlsxIsolate, [for (final s in _sheets) s.toMap()]);
      final tmp = '$target.va_tbl_${DateTime.now().microsecondsSinceEpoch}.tmp';
      await File(tmp).writeAsBytes(bytes, flush: true);
      return atomicReplaceFile(stagedTmpPath: tmp, targetPath: target, overwrite: true);
    });
    if (res != null && mounted) {
      setState(() => _dirty = false);
      loadIndex(silent: true);
      fileManagerRev.value++;
      notifyCmd(context, tr('تم حفظ الجدول بنجاح', 'Table saved safely'), icon: Icons.check_circle);
    }
  }

  Future<void> _exportPdf() async {
    final csv = buildCsvString(_sheet.rows);
    final tmpPath = p.join(Directory.systemTemp.path, 'va_tbl_${DateTime.now().microsecondsSinceEpoch}.csv');
    await File(tmpPath).writeAsString(csv, flush: true);
    if (!mounted) return;
    await convertAnyFileToPdfDialog(context, initialPath: tmpPath);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rows = _sheet.rows;
    final cols = rows.isEmpty ? 0 : rows.first.length;
    final q = _query.trim().toLowerCase();

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                onChanged: (v) => setState(() => _query = v),
              )
            : Text(
                '${_savedPath != null ? p.basename(_savedPath!) : tr('جدول جديد', 'New Table')}${_dirty ? ' •' : ''}',
                overflow: TextOverflow.ellipsis,
              ),
        leading: _searching
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() {
                  _searching = false;
                  _query = '';
                  _searchCtrl.clear();
                }),
              )
            : null,
        actions: [
          IconButton(tooltip: t('search'), icon: const Icon(Icons.search), onPressed: () => setState(() => _searching = !_searching)),
          IconButton(tooltip: tr('تحويل إلى PDF', 'Export to PDF'), icon: const Icon(Icons.picture_as_pdf_rounded), onPressed: _exportPdf),
          IconButton(tooltip: tr('حفظ في... (اختيار المكان)', 'Save as...'), icon: const Icon(Icons.save_as_rounded), onPressed: () => _save(saveAs: true)),
          FilledButton.icon(
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.save_rounded, size: 17),
            label: Text(tr('حفظ', 'Save')),
            onPressed: () => _save(saveAs: false),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(children: [
        // Sheet tabs
        Container(
          height: 44,
          color: cs.surfaceContainerHighest,
          child: Row(children: [
            Expanded(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                itemCount: _sheets.length,
                itemBuilder: (_, i) {
                  final sel = i == _activeIdx;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(_sheets[i].name, style: const TextStyle(fontSize: 12)),
                      selected: sel,
                      onSelected: (_) => setState(() => _activeIdx = i),
                    ),
                  );
                },
              ),
            ),
            IconButton(
              tooltip: tr('إضافة ورقة عمل', 'Add sheet'),
              icon: const Icon(Icons.add_box_outlined),
              onPressed: _addSheet,
            ),
          ]),
        ),
        // Quick action bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          color: cs.surfaceContainerLow,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.add, size: 17),
                label: Text(tr('إضافة صف', 'Add row'), style: const TextStyle(fontSize: 12)),
                onPressed: _addRow,
              ),
              const SizedBox(width: 6),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.view_column_rounded, size: 17),
                label: Text(tr('إضافة عمود', 'Add column'), style: const TextStyle(fontSize: 12)),
                onPressed: _addColumn,
              ),
              const SizedBox(width: 6),
              if (rows.length > 1)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                  icon: const Icon(Icons.remove_circle_outline, size: 17),
                  label: Text(tr('حذف آخر صف', 'Remove last row'), style: const TextStyle(fontSize: 12)),
                  onPressed: () => setState(() {
                    rows.removeLast();
                    _dirty = true;
                  }),
                ),
            ]),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(10),
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(flex: 0),
                border: TableBorder.all(color: cs.outlineVariant),
                children: [
                  // Column letter header
                  TableRow(
                    decoration: BoxDecoration(color: cs.surfaceContainerHighest),
                    children: [
                      const SizedBox(width: 38, height: 34, child: Center(child: Text('#', style: TextStyle(fontSize: 11.5)))),
                      for (var c = 0; c < cols; c++)
                        InkWell(
                          onTap: () => _columnMenu(c),
                          onLongPress: () => _columnMenu(c),
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 96),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Text(_colLetter(c), style: TextStyle(fontSize: 12, color: cs.primary)),
                              const Icon(Icons.arrow_drop_down, size: 15),
                            ]),
                          ),
                        ),
                    ],
                  ),
                  for (var r = 0; r < rows.length; r++)
                    TableRow(
                      decoration: r == 0 ? BoxDecoration(color: Colors.blue.withValues(alpha: 0.16)) : null,
                      children: [
                        Container(
                          width: 38,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          color: cs.surfaceContainerLow,
                          child: Text('${r + 1}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5)),
                        ),
                        for (var c = 0; c < cols; c++)
                          InkWell(
                            onTap: () => _editCell(r, c),
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 96, minHeight: 38, maxWidth: 220),
                              color: q.isNotEmpty && rows[r][c].toLowerCase().contains(q)
                                  ? Colors.amber.withValues(alpha: 0.35)
                                  : null,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              child: Text(
                                rows[r][c],
                                style: TextStyle(
                                  fontSize: r == 0 ? 13 : 12.5,
                                  fontWeight: r == 0 ? FontWeight.w800 : FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            tr('اضغط على أي خلية للتعديل • اضغط على حرف العمود (A, B...) للفرز أو حساب المجموع والإجمالي',
                'Tap any cell to edit • Tap column header (A, B...) for sort, sum & total row'),
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────── Word (.DOCX) Editor ─────────────────────────

class DocxEditorScreen extends StatefulWidget {
  final String? initialPath;
  final String? initialDir;
  final List<EditableDocBlock>? initialBlocks;

  const DocxEditorScreen({this.initialPath, this.initialDir, this.initialBlocks, super.key});

  @override
  State<DocxEditorScreen> createState() => _DocxEditorScreenState();
}

class _DocxEditorScreenState extends State<DocxEditorScreen> {
  late List<EditableDocBlock> _blocks;
  String? _savedPath;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _savedPath = widget.initialPath;
    _blocks = widget.initialBlocks != null && widget.initialBlocks!.isNotEmpty
        ? widget.initialBlocks!.map((b) => EditableDocBlock(
              isHeading: b.isHeading,
              isTable: b.isTable,
              text: b.text,
              rows: [for (final r in b.rows) [...r]],
            )).toList()
        : [EditableDocBlock(isHeading: true, text: tr('عنوان المستند', 'Document Title')), EditableDocBlock(text: '')];
  }

  Future<void> _editTableBlock(EditableDocBlock b) async {
    final rows = b.rows.isEmpty
        ? [[tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2')], ['', '']]
        : [for (final r in b.rows) [...r]];
    final updated = await showDialog<List<List<String>>>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('تعديل الجدول داخل المستند', 'Edit inline table')),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: Text(tr('صف', 'Row')),
                      onPressed: () => set(() => rows.add(List.filled(rows.first.length, ''))),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.view_column),
                      label: Text(tr('عمود', 'Col')),
                      onPressed: () => set(() {
                        for (final r in rows) {
                          r.add('');
                        }
                      }),
                    ),
                  ]),
                  Table(
                    defaultColumnWidth: const FixedColumnWidth(110),
                    border: TableBorder.all(color: Colors.grey.shade400),
                    children: [
                      for (var ri = 0; ri < rows.length; ri++)
                        TableRow(children: [
                          for (var ci = 0; ci < rows[ri].length; ci++)
                            Padding(
                              padding: const EdgeInsets.all(4),
                              child: TextFormField(
                                initialValue: rows[ri][ci],
                                decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                                onChanged: (v) => rows[ri][ci] = v,
                              ),
                            ),
                        ]),
                    ],
                  ),
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, rows), child: Text(t('ok'))),
          ],
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        b.rows = updated;
        _dirty = true;
      });
    }
  }

  Future<void> _save({required bool saveAs}) async {
    final asCopy = saveAs || _savedPath == null || isExternalTempPath(_savedPath!) || volumeForPath(_savedPath!).readOnly;
    String targetPath;
    bool overwrite = true;
    if (asCopy) {
      final choice = await pickSaveLocationDialog(
        context,
        initialFileName: _savedPath != null ? p.basename(_savedPath!) : 'Document_${DateTime.now().millisecondsSinceEpoch % 100000}.docx',
        initialDir: _savedPath != null && !isExternalTempPath(_savedPath!) ? p.dirname(_savedPath!) : widget.initialDir,
        allowedExtensions: const ['docx'],
        title: tr('حفظ مستند Word واختيار المكان', 'Save Word doc & choose location'),
      );
      if (choice == null || !mounted) return;
      targetPath = choice.path;
      overwrite = choice.overwrite;
    } else {
      targetPath = _savedPath!;
    }
    final res = await busy<SafeSaveResult>(context, (st) async {
      st(tr('جاري حفظ مستند Word...', 'Saving DOCX...'));
      final bytes = buildDocxBytes(_blocks);
      final tmp = '$targetPath.va_doc_${DateTime.now().microsecondsSinceEpoch}.tmp';
      await File(tmp).writeAsBytes(bytes, flush: true);
      return atomicReplaceFile(stagedTmpPath: tmp, targetPath: targetPath, overwrite: overwrite);
    });
    if (res != null && mounted) {
      setState(() {
        _savedPath = res.path;
        _dirty = false;
      });
      loadIndex(silent: true);
      fileManagerRev.value++;
      notifySaveResult(context, res);
    }
  }

  int get _wordCount {
    var total = 0;
    for (final b in _blocks) {
      if (b.isTable) {
        for (final r in b.rows) {
          for (final c in r) {
            total += c.trim().isEmpty ? 0 : c.trim().split(RegExp(r'\s+')).length;
          }
        }
      } else {
        total += b.text.trim().isEmpty ? 0 : b.text.trim().split(RegExp(r'\s+')).length;
      }
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_savedPath != null ? p.basename(_savedPath!) : tr('مستند Word جديد', 'New Word Doc')}${_dirty ? ' •' : ''}',
            overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: tr('حفظ في...', 'Save as...'), icon: const Icon(Icons.save_as_rounded), onPressed: () => _save(saveAs: true)),
          FilledButton.icon(
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.save_rounded, size: 17),
            label: Text(tr('حفظ', 'Save')),
            onPressed: () => _save(saveAs: false),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.title, size: 17),
              label: Text(tr('عنوان', 'Heading'), style: const TextStyle(fontSize: 12)),
              onPressed: () => setState(() {
                _blocks.add(EditableDocBlock(isHeading: true, text: ''));
                _dirty = true;
              }),
            ),
            const SizedBox(width: 6),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.notes, size: 17),
              label: Text(tr('فقرة', 'Paragraph'), style: const TextStyle(fontSize: 12)),
              onPressed: () => setState(() {
                _blocks.add(EditableDocBlock(text: ''));
                _dirty = true;
              }),
            ),
            const SizedBox(width: 6),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.table_chart_outlined, size: 17),
              label: Text(tr('جدول', 'Table'), style: const TextStyle(fontSize: 12)),
              onPressed: () async {
                final tb = EditableDocBlock(isTable: true, rows: [
                  [tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2')],
                  ['', ''],
                ]);
                setState(() {
                  _blocks.add(tb);
                  _dirty = true;
                });
                await _editTableBlock(tb);
              },
            ),
            const Spacer(),
            Text('$_wordCount ${tr('كلمة', 'w')}', style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.all(10),
            itemCount: _blocks.length,
            onReorder: (o, n) => setState(() {
              if (n > o) n--;
              final item = _blocks.removeAt(o);
              _blocks.insert(n, item);
              _dirty = true;
            }),
            itemBuilder: (_, i) {
              final b = _blocks[i];
              return Card(
                key: ValueKey('docblk_${b.hashCode}_$i'),
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(padding: EdgeInsets.only(top: 10), child: Icon(Icons.drag_indicator, size: 20, color: Colors.grey)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: b.isTable
                          ? InkWell(
                              onTap: () => _editTableBlock(b),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(tr('جدول (${b.rows.length} صف) — اضغط للتعديل', 'Table (${b.rows.length} rows) — tap to edit'),
                                    style: const TextStyle(fontSize: 12, color: Colors.blue)),
                                const SizedBox(height: 4),
                                Table(
                                  border: TableBorder.all(color: Colors.grey.shade400),
                                  children: [
                                    for (final r in b.rows.take(5))
                                      TableRow(children: [
                                        for (final c in r)
                                          Padding(padding: const EdgeInsets.all(4), child: Text(c, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5))),
                                      ]),
                                  ],
                                ),
                              ]),
                            )
                          : TextFormField(
                              initialValue: b.text,
                              maxLines: b.isHeading ? 2 : null,
                              minLines: b.isHeading ? 1 : 2,
                              style: TextStyle(fontSize: b.isHeading ? 18 : 14.5, fontWeight: b.isHeading ? FontWeight.w900 : FontWeight.w600),
                              decoration: InputDecoration(
                                hintText: b.isHeading ? tr('اكتب عنواناً...', 'Heading...') : tr('اكتب فقرة...', 'Paragraph...'),
                                border: InputBorder.none,
                              ),
                              onChanged: (v) {
                                b.text = v;
                                _dirty = true;
                              },
                            ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                      onPressed: () => setState(() {
                        _blocks.removeAt(i);
                        _dirty = true;
                      }),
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

// ───────────────────────── PowerPoint (.PPTX) Editor & Slideshow ─────────────────────────

class PptxEditorScreen extends StatefulWidget {
  final String? initialPath;
  final String? initialDir;
  final List<EditableSlide>? initialSlides;

  const PptxEditorScreen({this.initialPath, this.initialDir, this.initialSlides, super.key});

  @override
  State<PptxEditorScreen> createState() => _PptxEditorScreenState();
}

class _PptxEditorScreenState extends State<PptxEditorScreen> {
  late List<EditableSlide> _slides;
  String? _savedPath;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _savedPath = widget.initialPath;
    _slides = widget.initialSlides != null && widget.initialSlides!.isNotEmpty
        ? widget.initialSlides!.map((s) => EditableSlide(title: s.title, bullets: [...s.bullets])).toList()
        : [EditableSlide(title: tr('شريحة العنوان', 'Title Slide'), bullets: [tr('أضف نقاط الشريحة هنا', 'Add bullet points here')])];
  }

  Future<void> _save({required bool saveAs}) async {
    final asCopy = saveAs || _savedPath == null || isExternalTempPath(_savedPath!) || volumeForPath(_savedPath!).readOnly;
    String targetPath;
    bool overwrite = true;
    if (asCopy) {
      final choice = await pickSaveLocationDialog(
        context,
        initialFileName: _savedPath != null ? p.basename(_savedPath!) : 'Presentation_${DateTime.now().millisecondsSinceEpoch % 100000}.pptx',
        initialDir: _savedPath != null && !isExternalTempPath(_savedPath!) ? p.dirname(_savedPath!) : widget.initialDir,
        allowedExtensions: const ['pptx'],
        title: tr('حفظ العرض التقديمي واختيار المكان', 'Save presentation & choose location'),
      );
      if (choice == null || !mounted) return;
      targetPath = choice.path;
      overwrite = choice.overwrite;
    } else {
      targetPath = _savedPath!;
    }
    final res = await busy<SafeSaveResult>(context, (st) async {
      st(tr('جاري حفظ العرض...', 'Saving PPTX...'));
      final bytes = buildPptxBytes(_slides);
      final tmp = '$targetPath.va_ppt_${DateTime.now().microsecondsSinceEpoch}.tmp';
      await File(tmp).writeAsBytes(bytes, flush: true);
      return atomicReplaceFile(stagedTmpPath: tmp, targetPath: targetPath, overwrite: overwrite);
    });
    if (res != null && mounted) {
      setState(() {
        _savedPath = res.path;
        _dirty = false;
      });
      loadIndex(silent: true);
      fileManagerRev.value++;
      notifySaveResult(context, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_savedPath != null ? p.basename(_savedPath!) : tr('عرض تقديمي جديد', 'New Presentation')}${_dirty ? ' •' : ''}',
            overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: tr('عرض الشرائح', 'Slideshow'),
            icon: const Icon(Icons.play_circle_outline_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PptxSlideshowScreen(title: _savedPath != null ? p.basename(_savedPath!) : tr('عرض', 'Slides'), slides: _slides))),
          ),
          IconButton(tooltip: tr('حفظ في...', 'Save as...'), icon: const Icon(Icons.save_as_rounded), onPressed: () => _save(saveAs: true)),
          FilledButton.icon(
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.save_rounded, size: 17),
            label: Text(tr('حفظ', 'Save')),
            onPressed: () => _save(saveAs: false),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(tr('شريحة جديدة', 'Add slide')),
        onPressed: () => setState(() {
          _slides.add(EditableSlide(title: '${tr('شريحة', 'Slide')} ${_slides.length + 1}', bullets: ['']));
          _dirty = true;
        }),
      ),
      body: ReorderableListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
        itemCount: _slides.length,
        onReorder: (o, n) => setState(() {
          if (n > o) n--;
          final item = _slides.removeAt(o);
          _slides.insert(n, item);
          _dirty = true;
        }),
        itemBuilder: (_, i) {
          final s = _slides[i];
          return Card(
            key: ValueKey('slide_${s.hashCode}_$i'),
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Icon(Icons.drag_indicator, size: 18, color: Colors.grey),
                  const SizedBox(width: 4),
                  Text('${tr('شريحة', 'Slide')} ${i + 1}', style: const TextStyle(color: Colors.blue, fontSize: 12.5)),
                  const Spacer(),
                  if (_slides.length > 1)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline, color: Colors.red, size: 19),
                      onPressed: () => setState(() {
                        _slides.removeAt(i);
                        _dirty = true;
                      }),
                    ),
                ]),
                TextFormField(
                  initialValue: s.title,
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                  decoration: InputDecoration(labelText: tr('عنوان الشريحة', 'Slide title'), isDense: true),
                  onChanged: (v) {
                    s.title = v;
                    _dirty = true;
                  },
                ),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: s.bullets.join('\n'),
                  maxLines: null,
                  minLines: 3,
                  decoration: InputDecoration(
                    labelText: tr('النقاط (كل سطر نقطة)', 'Bullets (one per line)'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) {
                    s.bullets = const LineSplitter().convert(v);
                    _dirty = true;
                  },
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class PptxSlideshowScreen extends StatefulWidget {
  final String title;
  final List<EditableSlide> slides;
  const PptxSlideshowScreen({required this.title, required this.slides, super.key});

  @override
  State<PptxSlideshowScreen> createState() => _PptxSlideshowScreenState();
}

class _PptxSlideshowScreenState extends State<PptxSlideshowScreen> {
  final _pc = PageController();
  int _idx = 0;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text('${widget.title} (${_idx + 1}/${widget.slides.length})', overflow: TextOverflow.ellipsis),
      ),
      body: PageView.builder(
        controller: _pc,
        itemCount: widget.slides.length,
        onPageChanged: (i) => setState(() => _idx = i),
        itemBuilder: (_, i) {
          final s = widget.slides[i];
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(
                        s.title,
                        textDirection: _hasArabic(s.title) ? TextDirection.rtl : TextDirection.ltr,
                        style: const TextStyle(color: Color(0xFF0D47A1), fontSize: 22, fontWeight: FontWeight.w900),
                      ),
                      const Divider(color: Colors.blueAccent),
                      const SizedBox(height: 8),
                      for (final b in s.bullets.where((e) => e.trim().isNotEmpty))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            '• $b',
                            textDirection: _hasArabic(b) ? TextDirection.rtl : TextDirection.ltr,
                            style: const TextStyle(color: Colors.black87, fontSize: 16, height: 1.4),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.chevron_right),
              label: Text(tr('السابق', 'Prev')),
              onPressed: _idx > 0 ? () => _pc.previousPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOut) : null,
            ),
            Text('${_idx + 1} / ${widget.slides.length}', style: const TextStyle(color: Colors.white)),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.chevron_left),
              label: Text(tr('التالي', 'Next')),
              onPressed: _idx < widget.slides.length - 1 ? () => _pc.nextPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOut) : null,
            ),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Blank / Lined / Grid PDF Creator ─────────────────────────

Future<String?> createBlankPdfDialog(BuildContext context, {String? initialDir}) async {
  var template = 'lined'; // blank | lined | grid | dotted
  var pageCount = 5;
  var landscape = false;
  var creamPaper = false;
  var letter = false;

  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(tr('إنشاء ملف PDF جديد', 'Create new PDF')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('نمط الصفحات:', 'Page style:'), style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in [
                ('blank', tr('فارغ أبيض', 'Blank')),
                ('lined', tr('مسطّر كشكول', 'Lined')),
                ('grid', tr('مربعات هندسية', 'Grid')),
                ('dotted', tr('منقّط', 'Dotted')),
              ])
                ChoiceChip(
                  label: Text(e.$2, style: const TextStyle(fontSize: 12)),
                  selected: template == e.$1,
                  onSelected: (_) => set(() => template = e.$1),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Text('${tr('عدد الصفحات', 'Pages')}: $pageCount'),
              Expanded(
                child: Slider(
                  min: 1,
                  max: 100,
                  divisions: 99,
                  value: pageCount.toDouble(),
                  onChanged: (v) => set(() => pageCount = v.round()),
                ),
              ),
            ]),
            Wrap(spacing: 6, children: [
              ChoiceChip(label: const Text('A4'), selected: !letter, onSelected: (_) => set(() => letter = false)),
              ChoiceChip(label: const Text('Letter'), selected: letter, onSelected: (_) => set(() => letter = true)),
              ChoiceChip(label: Text(tr('طولي', 'Portrait')), selected: !landscape, onSelected: (_) => set(() => landscape = false)),
              ChoiceChip(label: Text(tr('عرضي', 'Landscape')), selected: landscape, onSelected: (_) => set(() => landscape = true)),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('لون ورق كريمي مريح للعين', 'Warm cream paper')),
              value: creamPaper,
              onChanged: (v) => set(() => creamPaper = v),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(tr('اختيار المكان والحفظ', 'Choose folder & save'))),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;

  final choice = await pickSaveLocationDialog(
    context,
    initialFileName: 'Notebook_${DateTime.now().millisecondsSinceEpoch % 100000}.pdf',
    initialDir: initialDir,
    allowedExtensions: const ['pdf'],
    title: tr('مكان حفظ ملف PDF الجديد', 'Where to save new PDF'),
  );
  if (choice == null || !context.mounted) return null;

  final res = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري إنشاء الصفحات...', 'Generating PDF pages...'));
    final baseFmt = letter ? PdfPageFormat.letter : PdfPageFormat.a4;
    final fmt = landscape ? baseFmt.landscape : baseFmt;
    final pdfDoc = pw.Document();
    final bg = creamPaper ? PdfColor.fromHex('#FFF8E7') : PdfColors.white;
    final lineCol = PdfColor.fromHex('#CBD5E1');
    final marginCol = PdfColor.fromHex('#FCA5A5');

    for (var i = 0; i < pageCount; i++) {
      pdfDoc.addPage(
        pw.Page(
          pageFormat: fmt,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.CustomPaint(
            size: PdfPoint(fmt.width, fmt.height),
            painter: (canvas, size) {
              canvas
                ..setFillColor(bg)
                ..drawRect(0, 0, size.x, size.y)
                ..fillPath();
              if (template == 'lined') {
                canvas
                  ..setStrokeColor(lineCol)
                  ..setLineWidth(0.7);
                for (double y = 40; y < size.y - 50; y += 26) {
                  canvas
                    ..drawLine(32, y, size.x - 32, y)
                    ..strokePath();
                }
                canvas
                  ..setStrokeColor(marginCol)
                  ..setLineWidth(0.8)
                  ..drawLine(size.x - 54, 30, size.x - 54, size.y - 30)
                  ..strokePath();
              } else if (template == 'grid') {
                canvas
                  ..setStrokeColor(lineCol)
                  ..setLineWidth(0.5);
                for (double y = 24; y < size.y - 20; y += 20) {
                  canvas
                    ..drawLine(20, y, size.x - 20, y)
                    ..strokePath();
                }
                for (double x = 20; x < size.x - 20; x += 20) {
                  canvas
                    ..drawLine(x, 20, x, size.y - 20)
                    ..strokePath();
                }
              } else if (template == 'dotted') {
                canvas.setFillColor(PdfColor.fromHex('#94A3B8'));
                for (double y = 28; y < size.y - 20; y += 22) {
                  for (double x = 28; x < size.x - 20; x += 22) {
                    canvas
                      ..drawEllipse(x, y, 1.0, 1.0)
                      ..fillPath();
                  }
                }
              }
            },
          ),
        ),
      );
    }
    final bytes = await pdfDoc.save();
    final tmp = '${choice.path}.va_newpdf_${DateTime.now().microsecondsSinceEpoch}.tmp';
    await File(tmp).writeAsBytes(bytes, flush: true);
    return atomicReplaceFile(stagedTmpPath: tmp, targetPath: choice.path, overwrite: choice.overwrite);
  });

  if (res != null && context.mounted) {
    loadIndex(silent: true);
    fileManagerRev.value++;
    openFile(context, infoOf(res.path), startInEditMode: true);
    return res.path;
  }
  return null;
}

// ───────────────────────── Universal Other / Binary File Viewer ─────────────────────────

class UniversalFileViewerScreen extends StatefulWidget {
  final FInfo file;
  final bool forceViewOnly;
  const UniversalFileViewerScreen(this.file, {this.forceViewOnly = false, super.key});

  @override
  State<UniversalFileViewerScreen> createState() => _UniversalFileViewerScreenState();
}

class _UniversalFileViewerScreenState extends State<UniversalFileViewerScreen> {
  static const _kChunk = 4096;
  late FInfo _curFile = widget.file;
  int _total = 0;
  int _offset = 0;
  Uint8List _chunk = Uint8List(0);
  String _signature = '';
  bool _looksText = false;
  bool _showTextMode = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(offset: 0);
  }

  String _detectMagic(Uint8List b) {
    if (b.length >= 4 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46) return 'PDF Document (%PDF-)';
    if (b.length >= 4 && b[0] == 0x50 && b[1] == 0x4B && b[2] == 0x03 && b[3] == 0x04) return 'ZIP / Office / APK / EPUB Container';
    if (b.length >= 4 && b[0] == 0x52 && b[1] == 0x61 && b[2] == 0x72 && b[3] == 0x21) return 'RAR Archive';
    if (b.length >= 6 && b[0] == 0x37 && b[1] == 0x7A && b[2] == 0xBC && b[3] == 0xAF) return '7-Zip Archive';
    if (b.length >= 16 && ascii.decode(b.sublist(0, 15), allowInvalid: true) == 'SQLite format 3') return 'SQLite Database';
    if (b.length >= 4 && b[0] == 0x7F && b[1] == 0x45 && b[2] == 0x4C && b[3] == 0x46) return 'ELF Binary / Library';
    if (b.length >= 4 && b[0] == 0x4F && b[1] == 0x54 && b[2] == 0x54 && b[3] == 0x4F) return 'OpenType Font (OTF)';
    if (b.length >= 4 && b[0] == 0x00 && b[1] == 0x01 && b[2] == 0x00 && b[3] == 0x00) return 'TrueType Font (TTF)';
    return tr('بيانات ثنائية / صيغة غير مصنّفة', 'Binary / custom format');
  }

  bool _isProbablyText(Uint8List b) {
    if (b.isEmpty) return true;
    var bad = 0;
    for (final x in b) {
      if (x == 0) return false;
      if (x < 9 || (x > 13 && x < 32)) bad++;
    }
    return bad / b.length < 0.05;
  }

  Future<void> _load({required int offset}) async {
    try {
      final f = File(_curFile.path);
      final total = await f.length();
      final safe = total == 0 ? 0 : offset.clamp(0, math.max(0, total - 1)).toInt();
      final toRead = math.min(_kChunk, math.max(0, total - safe));
      final raf = await f.open(mode: FileMode.read);
      Uint8List bytes;
      try {
        await raf.setPosition(safe);
        bytes = await raf.read(toRead);
      } finally {
        await raf.close().catchError((_) {});
      }
      final sig = offset == 0 ? _detectMagic(bytes) : _signature;
      final txt = offset == 0 ? _isProbablyText(bytes) : _looksText;
      if (!mounted) return;
      setState(() {
        _total = total;
        _offset = safe;
        _chunk = bytes;
        _signature = sig;
        _looksText = txt;
        if (offset == 0 && txt) _showTextMode = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  String _formatHex(Uint8List bytes, int baseOffset) {
    final sb = StringBuffer();
    for (var i = 0; i < bytes.length; i += 16) {
      sb.write((baseOffset + i).toRadixString(16).padLeft(8, '0').toUpperCase());
      sb.write('  ');
      final asciiBuf = StringBuffer();
      for (var j = 0; j < 16; j++) {
        if (i + j < bytes.length) {
          final v = bytes[i + j];
          sb.write('${v.toRadixString(16).padLeft(2, '0').toUpperCase()} ');
          asciiBuf.write(v >= 32 && v <= 126 ? String.fromCharCode(v) : '.');
        } else {
          sb.write('   ');
        }
      }
      sb.writeln(' |$asciiBuf|');
    }
    return sb.toString();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final vol = volumeForPath(_curFile.path);
    final ext = p.extension(_curFile.path).replaceFirst('.', '').toUpperCase();
    final endByte = math.min(_total, _offset + _kChunk);

    return Scaffold(
      appBar: AppBar(
        title: Text(_curFile.name, overflow: TextOverflow.ellipsis),
        actions: [
          ViewerQuickSaveButton(
            filePath: _curFile.path,
            onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
          ),
          ViewerEssentialsPopupMenu(
            filePath: _curFile.path,
            readOnly: widget.forceViewOnly,
            onSavedCopy: (newPath) => setState(() => _curFile = infoOf(newPath)),
            onRenamed: (newPath) => setState(() => _curFile = infoOf(newPath)),
          ),
        ],
      ),
      body: Column(children: [
        IncomingExternalFileBanner(
          filePath: _curFile.path,
          onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : ListView(padding: const EdgeInsets.all(14), children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: cs.primaryContainer,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Center(
                                  child: Text(
                                    ext.isEmpty ? 'BIN' : (ext.length > 4 ? ext.substring(0, 4) : ext),
                                    style: TextStyle(color: cs.primary, fontSize: 12, fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(_curFile.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                                  Text('${fmtSize(_total)} • ${friendlyVolumeTitle(vol)}', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                                  Text(_signature, style: TextStyle(fontSize: 11.5, color: cs.primary)),
                                ]),
                              ),
                            ]),
                            const SizedBox(height: 12),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              FilledButton.icon(
                                icon: const Icon(Icons.save_alt_rounded, size: 18),
                                label: Text(tr('حفظ في مكان تختاره...', 'Save to chosen folder...')),
                                onPressed: () async {
                                  final saved = await saveFileAnywhereDialog(context, sourcePath: _curFile.path);
                                  if (saved != null && mounted) setState(() => _curFile = infoOf(saved));
                                },
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.apps_rounded, size: 18),
                                label: Text(tr('فتح بتطبيق آخر', 'Open with...')),
                                onPressed: () => openWithExternal(context, _curFile.path),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.text_snippet_outlined, size: 18),
                                label: Text(tr('فتح في محرر النصوص', 'Open as text')),
                                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CodeViewerScreen(_curFile, forceViewOnly: widget.forceViewOnly))),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.folder_zip_outlined, size: 18),
                                label: Text(tr('ضغط ZIP', 'Zip')),
                                onPressed: () => compressEntitiesToZip(context, [_curFile.path]),
                              ),
                            ]),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(children: [
                        Text(tr('معاينة المحتوى', 'Content preview'), style: const TextStyle(fontSize: 14)),
                        const Spacer(),
                        if (_looksText)
                          SegmentedButton<bool>(
                            segments: [
                              ButtonSegment(value: true, label: Text(tr('نص', 'Text'))),
                              const ButtonSegment(value: false, label: Text('HEX')),
                            ],
                            selected: {_showTextMode},
                            onSelectionChanged: (s) => setState(() => _showTextMode = s.first),
                          ),
                      ]),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(
                          child: Text(
                            '${fmtSize(_offset)} – ${fmtSize(endByte)} / ${fmtSize(_total)}',
                            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right),
                          onPressed: _offset > 0 ? () => _load(offset: math.max(0, _offset - _kChunk)) : null,
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_left),
                          onPressed: endByte < _total ? () => _load(offset: _offset + _kChunk) : null,
                        ),
                      ]),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SelectableText(
                            _showTextMode ? utf8.decode(_chunk, allowMalformed: true) : _formatHex(_chunk, _offset),
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.35),
                          ),
                        ),
                      ),
                    ]),
        ),
      ]),
    );
  }
}

// ───────────────────────── Create New Hub Sheet ─────────────────────────

Future<void> showCreateNewHubSheet(
  BuildContext context, {
  String? initialDir,
  FType? category,
}) async {
  final dir = (initialDir != null && Directory(initialDir).existsSync() && !isExternalTempPath(initialDir))
      ? initialDir
      : await outDirPath();
  if (!context.mounted) return;

  final items = <(String id, IconData icon, Color color, String title, String desc)>[
    ('table', Icons.table_chart_rounded, Colors.green, tr('جدول جديد (Excel / CSV)', 'New Table (XLSX / CSV)'), tr('إنشاء وتعديل جدول مع فرز وإجمالي ومجموع', 'Spreadsheet with templates, sort & totals')),
    ('folder', Icons.create_new_folder_rounded, Colors.amber.shade800, tr('مجلد جديد', 'New Folder'), tr('إنشاء مجلد في المكان الحالي', 'Create folder inside current directory')),
    ('docx', Icons.description_rounded, Colors.blue, tr('مستند Word جديد (DOCX)', 'New Word Document'), tr('عناوين وفقرات وجداول مدمجة', 'Headings, paragraphs & tables')),
    ('pptx', Icons.slideshow_rounded, Colors.deepOrange, tr('عرض شرائح جديد (PPTX)', 'New Presentation'), tr('شرائح جاهزة مع وضع العرض', 'Slides editor + full-screen slideshow')),
    ('pdf', Icons.picture_as_pdf_rounded, Colors.red, tr('ملف PDF جديد', 'New PDF Notebook'), tr('فارغ، مسطّر، مربعات، أو منقّط', 'Blank, lined, grid or dotted PDF')),
    ('scan', Icons.document_scanner_rounded, Colors.teal, tr('مسح مستند بالكاميرا → PDF', 'Scan Document → PDF'), tr('قص تلقائي وفلاتر مع OCR عربي/إنجليزي', 'Auto-crop, filters & offline OCR')),
    ('text', Icons.note_add_rounded, Colors.blueGrey, tr('ملف نصي / Markdown / JSON', 'New Text / Code File'), tr('اختيار الصيغة والمكان والبدء بالكتابة', 'Pick format, save location & edit')),
    ('zip', Icons.folder_zip_rounded, Colors.brown, tr('أرشيف ZIP مضغوط جديد', 'New ZIP Archive'), tr('اختيار ملفات وضغطها في مكان تختاره', 'Pick files & save compressed ZIP')),
  ];

  // Put category-matched tool first for convenience
  if (category == FType.pdf) {
    items.sort((a, b) => (a.$1 == 'pdf' || a.$1 == 'scan' ? -1 : 0).compareTo(b.$1 == 'pdf' || b.$1 == 'scan' ? -1 : 0));
  } else if (category == FType.code) {
    items.sort((a, b) => (a.$1 == 'text' || a.$1 == 'table' ? -1 : 0).compareTo(b.$1 == 'text' || b.$1 == 'table' ? -1 : 0));
  } else if (category == FType.archive) {
    items.sort((a, b) => (a.$1 == 'zip' ? -1 : 0).compareTo(b.$1 == 'zip' ? -1 : 0));
  }

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (b) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(b).size.height * 0.84),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
            child: Row(children: [
              const Icon(Icons.add_circle_outline_rounded, color: Colors.blue),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('إنشاء جديد (وتحديد مكان الحفظ)', 'Create new'), style: const TextStyle(fontSize: 16))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final it in items)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: it.$3.withValues(alpha: 0.14),
                      child: Icon(it.$2, color: it.$3),
                    ),
                    title: Text(it.$4),
                    subtitle: Text(it.$5, style: const TextStyle(fontSize: 11.5)),
                    onTap: () async {
                      Navigator.pop(b);
                      switch (it.$1) {
                        case 'folder':
                          await createNewFolderDialog(context, dir);
                        case 'table':
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => TableEditorScreen(initialDir: dir, preferCsv: category == FType.code)));
                        case 'docx':
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => DocxEditorScreen(initialDir: dir)));
                        case 'pptx':
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => PptxEditorScreen(initialDir: dir)));
                        case 'pdf':
                          await createBlankPdfDialog(context, initialDir: dir);
                        case 'scan':
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => const DocumentScannerScreen()));
                        case 'text':
                          final saved = await saveStringAnywhereDialog(
                            context,
                            content: '',
                            suggestedName: 'Note_${DateTime.now().millisecondsSinceEpoch % 10000}.txt',
                            initialDir: dir,
                            allowedExtensions: const ['txt', 'md', 'json', 'csv', 'xml', 'html', 'py', 'dart'],
                            title: tr('إنشاء ملف نصي واختيار المكان', 'Create text file'),
                          );
                          if (saved != null && context.mounted) {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => CodeViewerScreen(infoOf(saved))));
                          }
                        case 'zip':
                          final picked = await pick(
                            context,
                            FType.other,
                            allowedTypes: FType.values.toSet(),
                            multi: true,
                          );
                          if (picked == null || picked.isEmpty || !context.mounted) return;
                          final loc = await pickSaveLocationDialog(
                            context,
                            initialFileName: 'Archive_${DateTime.now().millisecondsSinceEpoch % 10000}.zip',
                            initialDir: dir,
                            allowedExtensions: const ['zip'],
                            title: tr('مكان حفظ الأرشيف المضغوط', 'Where to save ZIP'),
                          );
                          if (loc == null || !context.mounted) return;
                          await compressEntitiesToZip(context, picked, destDir: loc.dir);
                      }
                    },
                  ),
              ],
            ),
          ),
        ]),
      ),
    ),
  );
}

Future<void> openTableEditorFromFile(BuildContext context, String path) async {
  final ext = p.extension(path).toLowerCase();
  if (ext == '.csv') {
    final raw = await File(path).readAsString();
    final rows = parseCsvString(raw);
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TableEditorScreen(
          initialPath: path,
          preferCsv: true,
          initialSheets: [EditableSheet(name: p.basenameWithoutExtension(path), rows: rows).normalize()],
        ),
      ),
    );
    return;
  }
  final parsed = await compute(parseOfficeFilePublic, path);
  if (!context.mounted) return;
  final sheets = parsed.sheets
      .map((s) => EditableSheet(name: s.name, rows: [for (final r in s.rows) [...r]]).normalize())
      .toList();
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => TableEditorScreen(initialPath: path, initialSheets: sheets),
    ),
  );
}
