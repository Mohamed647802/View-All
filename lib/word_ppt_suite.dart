import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'core.dart';
import 'doc_to_pdf.dart';
import 'file_manager.dart';
import 'office_parsers.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'stylus_support.dart';
import 'tts_helper.dart';
import 'universal_save.dart';

const _filesChSuite = MethodChannel('com.viewall/files');

const _wordFonts = ['Tajawal', 'Cairo', 'Amiri', 'Almarai', 'Changa', 'ReemKufi', 'ArefRuqaa', 'IBMPlexSansArabic', 'monospace'];
const _textPalette = ['000000', '1E88E5', '0D47A1', 'D32F2F', '2E7D32', '6A1B9A', 'EF6C00', '546E7A', 'FFFFFF'];
const _hlPalette = ['', 'FFF59D', 'C8E6C9', 'B2EBF2', 'F8BBD0', 'FFE0B2', 'E2E8F0'];

Color? _hexCol(String hex) {
  final c = hex.replaceAll('#', '').trim();
  if (c.length != 6) return null;
  final v = int.tryParse('FF$c', radix: 16);
  return v != null ? Color(v) : null;
}

bool _isDarkHex(String hex) {
  final col = _hexCol(hex);
  if (col == null) return false;
  return col.computeLuminance() < 0.45;
}

Future<String?> _pickImageNative() async {
  try {
    return await _filesChSuite.invokeMethod<String>('pickVisualImage');
  } catch (_) {
    return null;
  }
}

class WordSuiteScreen extends StatefulWidget {
  final String? initialPath;
  final String? initialDir;
  final List<RichDocBlock>? initialBlocks;
  final bool startInEdit;
  final bool isLegacyFormat;

  const WordSuiteScreen({
    this.initialPath,
    this.initialDir,
    this.initialBlocks,
    this.startInEdit = false,
    this.isLegacyFormat = false,
    super.key,
  });

  @override
  State<WordSuiteScreen> createState() => _WordSuiteScreenState();
}

class _WordSuiteScreenState extends State<WordSuiteScreen> {
  final _sc = ScrollController();
  final _searchCtrl = TextEditingController();
  final _repCtrl = TextEditingController();

  List<RichDocBlock> _blocks = [];
  String? _savedPath;
  String _headerText = '';
  String _footerText = '';
  bool _landscape = false;
  bool _letter = false;
  bool _loading = true;
  bool _editing = false;
  bool _dirty = false;
  bool _isLegacy = false;
  bool _printLayout = false;
  bool _searching = false;
  bool _sPenActive = false;
  StylusMode _sPenMode = StylusMode.navigate;
  int _pageTheme = 0;
  double _zoom = 1.0;
  bool _overviewGridMode = false;
  final Map<int, Offset> _pinchPtrs = {};
  double _pinchStartDist = 0.0;
  double _pinchStartZoom = 1.0;
  int _selectedIdx = 0;
  String _query = '';
  int _matchCursor = 0;
  String? _error;

  final List<List<RichDocBlock>> _undo = [];
  final List<List<RichDocBlock>> _redo = [];
  Timer? _autoSaveTimer;

  @override
  void initState() {
    super.initState();
    _savedPath = widget.initialPath;
    _isLegacy = widget.isLegacyFormat;
    _printLayout = AppState.wordPrintLayout.value;
    _editing = widget.startInEdit || (widget.initialPath != null && AppState.officeOpenInEdit.value);
    if (widget.initialBlocks != null && widget.initialBlocks!.isNotEmpty) {
      _blocks = [for (final b in widget.initialBlocks!) b.copy()];
      _loading = false;
    } else if (widget.initialPath != null) {
      _loadFromDisk(widget.initialPath!);
    } else {
      _blocks = [
        RichDocBlock(kind: 'heading1', text: tr('عنوان المستند', 'Document Title'), bold: true, fontSize: 22),
        RichDocBlock(kind: 'paragraph', text: ''),
      ];
      _loading = false;
    }
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _sc.dispose();
    _searchCtrl.dispose();
    _repCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFromDisk(String path) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tmp = p.join(Directory.systemTemp.path, 'va_office_media');
      await Directory(tmp).create(recursive: true);
      final bundle = await compute(parseRichOfficeFile, {'path': path, 'tempMediaDir': tmp});
      if (!mounted) return;
      setState(() {
        _blocks = bundle.docBlocks.isNotEmpty ? bundle.docBlocks : [RichDocBlock(text: '')];
        _headerText = bundle.headerText;
        _footerText = bundle.footerText;
        _landscape = bundle.landscape;
        _isLegacy = bundle.isLegacyReadOnlyFormat;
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

  void _pushUndo() {
    if (_undo.length >= 25) _undo.removeAt(0);
    _undo.add([for (final b in _blocks) b.copy()]);
    _redo.clear();
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _redo.add([for (final b in _blocks) b.copy()]);
    setState(() {
      _blocks = _undo.removeLast();
      _selectedIdx = _selectedIdx.clamp(0, math.max(0, _blocks.length - 1));
      _dirty = true;
    });
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _undo.add([for (final b in _blocks) b.copy()]);
    setState(() {
      _blocks = _redo.removeLast();
      _selectedIdx = _selectedIdx.clamp(0, math.max(0, _blocks.length - 1));
      _dirty = true;
    });
  }

  void _markDirty() {
    _dirty = true;
    if (AppState.autoSaveOffice.value &&
        _savedPath != null &&
        !_isLegacy &&
        !isExternalTempPath(_savedPath!) &&
        !volumeForPath(_savedPath!).readOnly) {
      _autoSaveTimer?.cancel();
      _autoSaveTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && _dirty) _save(saveAs: false, silent: true);
      });
    }
  }

  RichDocBlock? get _activeBlock =>
      (_blocks.isNotEmpty && _selectedIdx >= 0 && _selectedIdx < _blocks.length) ? _blocks[_selectedIdx] : null;

  void _jumpToBlock(int idx) {
    if (!_sc.hasClients || _blocks.isEmpty) return;
    final frac = idx / math.max(1, _blocks.length);
    _sc.animateTo((frac * _sc.position.maxScrollExtent).clamp(0.0, _sc.position.maxScrollExtent),
        duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  List<int> _matchIndices() {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final hits = <int>[];
    for (var i = 0; i < _blocks.length; i++) {
      final b = _blocks[i];
      if (b.isTable) {
        if (b.tableRows.any((r) => r.any((c) => c.toLowerCase().contains(q)))) hits.add(i);
      } else if (b.text.toLowerCase().contains(q)) {
        hits.add(i);
      }
    }
    return hits;
  }

  void _replaceAll() {
    final find = _searchCtrl.text;
    final rep = _repCtrl.text;
    if (find.isEmpty) return;
    _pushUndo();
    var count = 0;
    setState(() {
      for (final b in _blocks) {
        if (b.isTable) {
          for (final r in b.tableRows) {
            for (var c = 0; c < r.length; c++) {
              final m = find.allMatches(r[c]).length;
              if (m > 0) {
                count += m;
                r[c] = r[c].replaceAll(find, rep);
              }
            }
          }
        } else {
          final m = find.allMatches(b.text).length;
          if (m > 0) {
            count += m;
            b.text = b.text.replaceAll(find, rep);
          }
        }
      }
      if (count > 0) _markDirty();
    });
    notifyCmd(context, tr('تم استبدال $count موضع', 'Replaced $count match(es)'), icon: Icons.find_replace);
  }

  String _plainText() => _blocks
      .map((b) => b.isTable ? b.tableRows.map((r) => r.join('\t')).join('\n') : b.text)
      .where((x) => x.isNotEmpty)
      .join('\n\n');

  void _showStats() {
    final txt = _plainText();
    final words = txt.trim().isEmpty ? 0 : txt.trim().split(RegExp(r'\s+')).length;
    final chars = txt.length;
    final tables = _blocks.where((b) => b.isTable).length;
    final imgs = _blocks.where((b) => b.isImage).length;
    final mins = math.max(1, (words / 200).ceil());
    showDialog(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(tr('إحصائيات المستند', 'Document statistics')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${tr('عدد الكلمات', 'Words')}: $words'),
          Text('${tr('عدد الحروف', 'Characters')}: $chars'),
          Text('${tr('الفقرات والعناوين', 'Paragraphs')}: ${_blocks.where((b) => !b.isTable && !b.isImage && !b.isDividerOrBreak).length}'),
          Text('${tr('الجداول', 'Tables')}: $tables'),
          Text('${tr('الصور المضمنة', 'Images')}: $imgs'),
          Text('${tr('وقت القراءة التقريبي', 'Est. reading time')}: $mins ${tr('دقيقة', 'min')}'),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(dc), child: Text(t('ok')))],
      ),
    );
  }

  void _showOutlineSheet() {
    final headings = <(int idx, RichDocBlock b)>[
      for (var i = 0; i < _blocks.length; i++)
        if (_blocks[i].isHeading) (i, _blocks[i]),
    ];
    showModalBottomSheet(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.toc_rounded, color: Colors.blue), title: Text('${tr('فهرس العناوين', 'Document Outline')} (${headings.length})')),
          const Divider(height: 1),
          if (headings.isEmpty)
            Padding(padding: const EdgeInsets.all(20), child: Text(tr('لا توجد عناوين بعد', 'No headings found')))
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: headings.length,
                itemBuilder: (_, i) {
                  final h = headings[i];
                  final indent = h.$2.kind == 'heading1' ? 0.0 : (h.$2.kind == 'heading2' ? 16.0 : 32.0);
                  return ListTile(
                    contentPadding: EdgeInsetsDirectional.fromSTEB(16 + indent, 0, 16, 0),
                    title: Text(h.$2.text, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () {
                      Navigator.pop(b);
                      _jumpToBlock(h.$1);
                    },
                  );
                },
              ),
            ),
        ]),
      ),
    );
  }

  Future<void> _editTableBlock(RichDocBlock b) async {
    final rows = b.tableRows.isEmpty
        ? [[tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2')], ['', '']]
        : [for (final r in b.tableRows) [...r]];
    var hdrHex = b.tableHeaderHex;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('تعديل الجدول', 'Edit table')),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 4, runSpacing: 4, children: [
                  TextButton.icon(icon: const Icon(Icons.add, size: 17), label: Text(tr('صف', 'Row')), onPressed: () => set(() => rows.add(List.filled(rows.first.length, '')))),
                  TextButton.icon(icon: const Icon(Icons.view_column, size: 17), label: Text(tr('عمود', 'Col')), onPressed: () => set(() {
                    for (final r in rows) {
                      r.add('');
                    }
                  })),
                  if (rows.length > 1)
                    TextButton.icon(icon: const Icon(Icons.remove, size: 17), label: Text(tr('حذف صف', 'Del row')), onPressed: () => set(() => rows.removeLast())),
                ]),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Table(
                    defaultColumnWidth: const FixedColumnWidth(112),
                    border: TableBorder.all(color: Colors.grey.shade400),
                    children: [
                      for (var ri = 0; ri < rows.length; ri++)
                        TableRow(
                          decoration: ri == 0 ? BoxDecoration(color: (_hexCol(hdrHex) ?? Colors.blue).withValues(alpha: 0.25)) : null,
                          children: [
                            for (var ci = 0; ci < rows[ri].length; ci++)
                              Padding(
                                padding: const EdgeInsets.all(4),
                                child: TextFormField(
                                  initialValue: rows[ri][ci],
                                  decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                                  onChanged: (v) => rows[ri][ci] = v,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('ok'))),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      _pushUndo();
      setState(() {
        b.tableRows = rows;
        b.tableHeaderHex = hdrHex;
        _markDirty();
      });
    }
  }

  Future<void> _pageSetupDialog() async {
    final hdrC = TextEditingController(text: _headerText);
    final ftrC = TextEditingController(text: _footerText);
    var land = _landscape;
    var let = _letter;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('إعدادات الصفحة والرأس والتذييل', 'Page setup & header/footer')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 6, children: [
                ChoiceChip(label: const Text('A4'), selected: !let, onSelected: (_) => set(() => let = false)),
                ChoiceChip(label: const Text('Letter'), selected: let, onSelected: (_) => set(() => let = true)),
                ChoiceChip(label: Text(tr('طولي', 'Portrait')), selected: !land, onSelected: (_) => set(() => land = false)),
                ChoiceChip(label: Text(tr('عرضي', 'Landscape')), selected: land, onSelected: (_) => set(() => land = true)),
              ]),
              const SizedBox(height: 10),
              TextField(controller: hdrC, decoration: InputDecoration(labelText: tr('رأس الصفحة (Header)', 'Header text'), border: const OutlineInputBorder())),
              const SizedBox(height: 10),
              TextField(controller: ftrC, decoration: InputDecoration(labelText: tr('تذييل الصفحة (Footer)', 'Footer text'), border: const OutlineInputBorder())),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('ok'))),
          ],
        ),
      ),
    );
    final h = hdrC.text;
    final f = ftrC.text;
    hdrC.dispose();
    ftrC.dispose();
    if (ok == true && mounted) {
      setState(() {
        _headerText = h;
        _footerText = f;
        _landscape = land;
        _letter = let;
        _markDirty();
      });
    }
  }

  Future<void> _insertImage() async {
    final path = await _pickImageNative();
    if (path == null || !mounted) return;
    _pushUndo();
    setState(() {
      final idx = math.min(_selectedIdx + 1, _blocks.length);
      _blocks.insert(idx, RichDocBlock(kind: 'image', imagePath: path, imageWidthFrac: 0.85));
      _selectedIdx = idx;
      _markDirty();
    });
  }

  Future<void> _save({required bool saveAs, bool silent = false}) async {
    final asCopy = saveAs || _savedPath == null || _isLegacy || isExternalTempPath(_savedPath!) || volumeForPath(_savedPath!).readOnly;
    String targetPath;
    bool overwrite = true;
    if (asCopy) {
      if (silent) return;
      final base = _savedPath != null
          ? '${p.basenameWithoutExtension(_savedPath!)}.docx'
          : 'Document_${DateTime.now().millisecondsSinceEpoch % 100000}.docx';
      final choice = await pickSaveLocationDialog(
        context,
        initialFileName: base,
        initialDir: _savedPath != null && !isExternalTempPath(_savedPath!) ? p.dirname(_savedPath!) : widget.initialDir,
        allowedExtensions: const ['docx'],
        title: tr('حفظ مستند Word واختيار المكان', 'Save Word doc & choose folder'),
      );
      if (choice == null || !mounted) return;
      targetPath = choice.path;
      overwrite = choice.overwrite;
    } else {
      targetPath = _savedPath!;
    }
    Future<SafeSaveResult> write() async {
      final bytes = await buildRichDocxBytes(
        _blocks,
        headerText: _headerText,
        footerText: _footerText,
        landscape: _landscape,
        letter: _letter,
      );
      final tmp = '$targetPath.va_doc_${DateTime.now().microsecondsSinceEpoch}.tmp';
      await File(tmp).writeAsBytes(bytes, flush: true);
      return atomicReplaceFile(stagedTmpPath: tmp, targetPath: targetPath, overwrite: overwrite);
    }

    final res = silent
        ? await write()
        : await busy<SafeSaveResult>(context, (st) async {
            st(tr('جاري حفظ مستند Word...', 'Saving Word doc...'));
            return write();
          });
    if (res != null && mounted) {
      setState(() {
        _savedPath = res.path;
        _isLegacy = false;
        _dirty = false;
      });
      loadIndex(silent: true);
      fileManagerRev.value++;
      if (!silent) notifySaveResult(context, res);
    }
  }

  (Color bg, Color fg) _themeColors(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return switch (_pageTheme) {
      1 => (const Color(0xFFF6EED9), const Color(0xFF423523)),
      2 => (const Color(0xFF1E293B), const Color(0xFFE2E8F0)),
      3 => (const Color(0xFF000000), const Color(0xFFD1D5DB)),
      _ => (_printLayout ? Colors.white : cs.surface, _printLayout ? Colors.black87 : cs.onSurface),
    };
  }

  Widget _buildWordRibbon(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = _activeBlock;
    void mut(void Function(RichDocBlock bl) fn) {
      if (b == null) return;
      _pushUndo();
      setState(() {
        fn(b);
        _markDirty();
      });
    }

    return Container(
      decoration: BoxDecoration(color: cs.surfaceContainerLow, border: Border(bottom: BorderSide(color: cs.outlineVariant))),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            ActionChip(avatar: const Icon(Icons.notes, size: 15), label: Text(tr('فقرة', 'Para'), style: const TextStyle(fontSize: 11.5)), onPressed: () {
              _pushUndo();
              setState(() {
                final i = math.min(_selectedIdx + 1, _blocks.length);
                _blocks.insert(i, RichDocBlock());
                _selectedIdx = i;
                _markDirty();
              });
            }),
            const SizedBox(width: 4),
            ActionChip(avatar: const Icon(Icons.title, size: 15), label: Text(tr('عنوان', 'H1'), style: const TextStyle(fontSize: 11.5)), onPressed: () {
              _pushUndo();
              setState(() {
                final i = math.min(_selectedIdx + 1, _blocks.length);
                _blocks.insert(i, RichDocBlock(kind: 'heading1', bold: true, fontSize: 22));
                _selectedIdx = i;
                _markDirty();
              });
            }),
            const SizedBox(width: 4),
            ActionChip(avatar: const Icon(Icons.table_chart_outlined, size: 15), label: Text(tr('جدول', 'Table'), style: const TextStyle(fontSize: 11.5)), onPressed: () async {
              final tb = RichDocBlock(kind: 'table', tableRows: [[tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2')], ['', '']]);
              _pushUndo();
              setState(() {
                final i = math.min(_selectedIdx + 1, _blocks.length);
                _blocks.insert(i, tb);
                _selectedIdx = i;
                _markDirty();
              });
              await _editTableBlock(tb);
            }),
            const SizedBox(width: 4),
            ActionChip(avatar: const Icon(Icons.add_photo_alternate_outlined, size: 15), label: Text(tr('صورة', 'Image'), style: const TextStyle(fontSize: 11.5)), onPressed: _insertImage),
            const SizedBox(width: 4),
            ActionChip(avatar: const Icon(Icons.insert_page_break_outlined, size: 15), label: Text(tr('فاصل صفحة', 'Break'), style: const TextStyle(fontSize: 11.5)), onPressed: () {
              _pushUndo();
              setState(() {
                final i = math.min(_selectedIdx + 1, _blocks.length);
                _blocks.insert(i, RichDocBlock(kind: 'pageBreak'));
                _selectedIdx = i;
                _markDirty();
              });
            }),
            const SizedBox(width: 4),
            ActionChip(avatar: const Icon(Icons.settings_overscan_rounded, size: 15), label: Text(tr('الصفحة', 'Page'), style: const TextStyle(fontSize: 11.5)), onPressed: _pageSetupDialog),
          ]),
        ),
        if (b != null && !b.isDividerOrBreak)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              if (!b.isTable && !b.isImage) ...[
                PopupMenuButton<String>(
                  tooltip: tr('نوع الفقرة', 'Style'),
                  child: Chip(visualDensity: VisualDensity.compact, label: Text(b.kind, style: const TextStyle(fontSize: 11))),
                  onSelected: (k) => mut((bl) {
                    bl.kind = k;
                    if (k == 'heading1') {
                      bl.fontSize = 22;
                      bl.bold = true;
                    } else if (k == 'heading2') {
                      bl.fontSize = 18;
                      bl.bold = true;
                    } else if (k == 'heading3') {
                      bl.fontSize = 16;
                      bl.bold = true;
                    } else if (k == 'paragraph') {
                      bl.fontSize = 14;
                      bl.bold = false;
                    }
                  }),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'paragraph', child: Text(tr('نص عادي', 'Normal'))),
                    PopupMenuItem(value: 'heading1', child: Text(tr('عنوان 1', 'Heading 1'))),
                    PopupMenuItem(value: 'heading2', child: Text(tr('عنوان 2', 'Heading 2'))),
                    PopupMenuItem(value: 'heading3', child: Text(tr('عنوان 3', 'Heading 3'))),
                    PopupMenuItem(value: 'bullet', child: Text(tr('• قائمة نقطية', '• Bullet list'))),
                    PopupMenuItem(value: 'numbered', child: Text(tr('1. قائمة رقمية', '1. Numbered list'))),
                    PopupMenuItem(value: 'checklist', child: Text(tr('☑ قائمة مهام', '☑ Checklist'))),
                    PopupMenuItem(value: 'quote', child: Text(tr('اقتباس', 'Quote'))),
                  ],
                ),
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  tooltip: tr('نوع الخط', 'Font'),
                  child: Chip(visualDensity: VisualDensity.compact, label: Text(b.fontFamily, style: const TextStyle(fontSize: 11))),
                  onSelected: (f) => mut((bl) => bl.fontFamily = f),
                  itemBuilder: (_) => [for (final f in _wordFonts) PopupMenuItem(value: f, child: Text(f, style: TextStyle(fontFamily: f)))],
                ),
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove, size: 17), onPressed: () => mut((bl) => bl.fontSize = (bl.fontSize - 1).clamp(10, 48))),
                Text('${b.fontSize.round()}', style: const TextStyle(fontSize: 12)),
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 17), onPressed: () => mut((bl) => bl.fontSize = (bl.fontSize + 1).clamp(10, 48))),
                IconButton.filledTonal(visualDensity: VisualDensity.compact, isSelected: b.bold, icon: const Icon(Icons.format_bold, size: 18), onPressed: () => mut((bl) => bl.bold = !bl.bold)),
                IconButton.filledTonal(visualDensity: VisualDensity.compact, isSelected: b.italic, icon: const Icon(Icons.format_italic, size: 18), onPressed: () => mut((bl) => bl.italic = !bl.italic)),
                IconButton.filledTonal(visualDensity: VisualDensity.compact, isSelected: b.underline, icon: const Icon(Icons.format_underlined, size: 18), onPressed: () => mut((bl) => bl.underline = !bl.underline)),
                IconButton.filledTonal(visualDensity: VisualDensity.compact, isSelected: b.strike, icon: const Icon(Icons.format_strikethrough, size: 18), onPressed: () => mut((bl) => bl.strike = !bl.strike)),
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.format_align_right, size: 18), onPressed: () => mut((bl) => bl.align = 'start')),
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.format_align_center, size: 18), onPressed: () => mut((bl) => bl.align = 'center')),
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.format_align_left, size: 18), onPressed: () => mut((bl) => bl.align = 'end')),
                IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.format_align_justify, size: 18), onPressed: () => mut((bl) => bl.align = 'justify')),
                const SizedBox(width: 4),
                for (final hx in _textPalette)
                  GestureDetector(
                    onTap: () => mut((bl) => bl.textColorHex = hx),
                    child: Container(
                      width: 20,
                      height: 20,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        color: Color(int.parse('FF$hx', radix: 16)),
                        shape: BoxShape.circle,
                        border: Border.all(color: b.textColorHex == hx ? cs.primary : Colors.grey, width: b.textColorHex == hx ? 2.2 : 1),
                      ),
                    ),
                  ),
                const VerticalDivider(width: 10),
                for (final hx in _hlPalette)
                  GestureDetector(
                    onTap: () => mut((bl) => bl.highlightHex = hx),
                    child: Container(
                      width: 20,
                      height: 20,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        color: hx.isEmpty ? Colors.white : Color(int.parse('FF$hx', radix: 16)),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.grey),
                      ),
                      child: hx.isEmpty ? const Icon(Icons.close, size: 12, color: Colors.red) : null,
                    ),
                  ),
              ],
              if (b.isImage) ...[
                Text('${tr('عرض الصورة', 'Width')}: ${(b.imageWidthFrac * 100).round()}%'),
                SizedBox(width: 120, child: Slider(min: 0.25, max: 1.0, value: b.imageWidthFrac, onChanged: (v) => mut((bl) => bl.imageWidthFrac = v))),
              ],
              IconButton(
                tooltip: tr('تحريك لأعلى', 'Move up'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.arrow_upward, size: 18),
                onPressed: _selectedIdx > 0
                    ? () {
                        _pushUndo();
                        setState(() {
                          final it = _blocks.removeAt(_selectedIdx);
                          _selectedIdx--;
                          _blocks.insert(_selectedIdx, it);
                          _markDirty();
                        });
                      }
                    : null,
              ),
              IconButton(
                tooltip: tr('تحريك لأسفل', 'Move down'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.arrow_downward, size: 18),
                onPressed: _selectedIdx < _blocks.length - 1
                    ? () {
                        _pushUndo();
                        setState(() {
                          final it = _blocks.removeAt(_selectedIdx);
                          _selectedIdx++;
                          _blocks.insert(_selectedIdx, it);
                          _markDirty();
                        });
                      }
                    : null,
              ),
              IconButton(
                tooltip: tr('حذف العنصر', 'Delete block'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                onPressed: () {
                  _pushUndo();
                  setState(() {
                    _blocks.removeAt(_selectedIdx);
                    _selectedIdx = _selectedIdx.clamp(0, math.max(0, _blocks.length - 1));
                    _markDirty();
                  });
                },
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _renderBlock(int i, Color fg, bool selectTextMode, bool isHit) {
    final b = _blocks[i];
    final isSel = _editing && i == _selectedIdx;
    final cs = Theme.of(context).colorScheme;
    final isRtl = b.rtl ?? officeHasArabic(b.text);
    final align = switch (b.align) {
      'center' => TextAlign.center,
      'end' => isRtl ? TextAlign.left : TextAlign.right,
      'justify' => TextAlign.justify,
      _ => isRtl ? TextAlign.right : TextAlign.left,
    };

    Widget inner;
    if (b.kind == 'pageBreak') {
      inner = Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          const Expanded(child: Divider()),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(tr('فاصل صفحة', 'Page break'), style: TextStyle(fontSize: 11, color: cs.primary))),
          const Expanded(child: Divider()),
        ]),
      );
    } else if (b.kind == 'divider') {
      inner = const Divider(height: 20, thickness: 1.5);
    } else if (b.kind == 'image' && b.imagePath.isNotEmpty) {
      final f = File(b.imagePath);
      inner = Center(
        child: FractionallySizedBox(
          widthFactor: b.imageWidthFrac.clamp(0.25, 1.0),
          child: f.existsSync()
              ? ClipRRect(borderRadius: BorderRadius.circular(8), child: Image(image: ResizeImage.resizeIfNeeded(1200, null, FileImage(f)), fit: BoxFit.contain))
              : const Icon(Icons.broken_image_outlined, size: 42),
        ),
      );
    } else if (b.kind == 'table') {
      inner = InkWell(
        onTap: _editing ? () => _editTableBlock(b) : null,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder.all(color: Colors.grey.shade400),
            children: [
              for (var ri = 0; ri < b.tableRows.length; ri++)
                TableRow(
                  decoration: ri == 0 ? BoxDecoration(color: (_hexCol(b.tableHeaderHex) ?? Colors.blue).withValues(alpha: 0.22)) : null,
                  children: [
                    for (final cell in b.tableRows[ri])
                      Padding(padding: EdgeInsets.symmetric(horizontal: (10 * _zoom).clamp(2.5, 16.0).toDouble(), vertical: (7 * _zoom).clamp(2.0, 12.0).toDouble()), child: Text(cell, style: TextStyle(color: fg, fontSize: (13 * _zoom).clamp(3.5, 32.0).toDouble(), fontWeight: ri == 0 ? FontWeight.w800 : FontWeight.w600))),
                  ],
                ),
            ],
          ),
        ),
      );
    } else if (_editing) {
      inner = TextFormField(
        key: ValueKey('wd_${b.hashCode}_${b.kind}_${b.fontFamily}_${b.bold}_${b.italic}_${b.underline}_${b.strike}_${b.fontSize}_${b.align}_${b.textColorHex}'),
        initialValue: b.text,
        maxLines: null,
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        textAlign: align,
        style: TextStyle(
          fontFamily: b.fontFamily,
          fontSize: (b.fontSize * _zoom).clamp(3.5, 54.0).toDouble(),
          fontWeight: (b.bold || b.isHeading) ? FontWeight.w800 : FontWeight.w600,
          fontStyle: b.italic ? FontStyle.italic : FontStyle.normal,
          decoration: TextDecoration.combine([if (b.underline) TextDecoration.underline, if (b.strike) TextDecoration.lineThrough]),
          color: _hexCol(b.textColorHex) ?? fg,
          backgroundColor: _hexCol(b.highlightHex),
          height: b.lineSpacing,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          isDense: true,
          prefixText: b.kind == 'bullet' ? '• ' : (b.kind == 'checklist' ? (b.checked ? '☑ ' : '☐ ') : null),
          hintText: b.isHeading ? tr('اكتب عنواناً...', 'Heading...') : tr('اكتب نصاً...', 'Write text...'),
        ),
        onTap: () => setState(() => _selectedIdx = i),
        onChanged: (v) {
          b.text = v;
          _markDirty();
        },
      );
    } else {
      final prefix = b.kind == 'bullet' ? '• ' : (b.kind == 'checklist' ? (b.checked ? '☑ ' : '☐ ') : '');
      inner = Container(
        decoration: b.kind == 'quote'
            ? BoxDecoration(border: BorderDirectional(start: BorderSide(color: cs.primary, width: 4)), color: cs.primary.withValues(alpha: 0.06))
            : null,
        padding: b.kind == 'quote' ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6) : EdgeInsets.zero,
        child: AdaptiveStylusText(
          '$prefix${b.text}',
          selectTextMode: selectTextMode,
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          style: TextStyle(
            fontFamily: b.fontFamily,
            fontSize: (b.fontSize * _zoom).clamp(3.5, 54.0).toDouble(),
            fontWeight: (b.bold || b.isHeading) ? FontWeight.w800 : FontWeight.w600,
            fontStyle: b.italic ? FontStyle.italic : FontStyle.normal,
            decoration: TextDecoration.combine([if (b.underline) TextDecoration.underline, if (b.strike) TextDecoration.lineThrough]),
            color: _hexCol(b.textColorHex) ?? fg,
            backgroundColor: isHit ? Colors.amber.withValues(alpha: 0.45) : _hexCol(b.highlightHex),
            height: b.lineSpacing,
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: _editing ? () => setState(() => _selectedIdx = i) : null,
      child: Container(
        margin: EdgeInsets.only(bottom: b.isHeading ? 10 : 6, top: b.isHeading ? 10 : 0),
        padding: _editing ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4) : EdgeInsets.zero,
        decoration: isSel
            ? BoxDecoration(border: Border.all(color: cs.primary.withValues(alpha: 0.65), width: 1.5), borderRadius: BorderRadius.circular(8), color: cs.primary.withValues(alpha: 0.04))
            : null,
        child: inner,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _themeColors(context);
    final hits = _searching ? _matchIndices() : const <int>[];
    final hitSet = hits.toSet();
    final selectTextMode = _sPenActive && _sPenMode == StylusMode.selectText;

    return Scaffold(
      backgroundColor: _printLayout ? Colors.blueGrey.shade200 : bg,
      appBar: AppBar(
        backgroundColor: const Color(0xFF185ABD).withValues(alpha: 0.14),
        title: Text('${_savedPath != null ? p.basename(_savedPath!) : tr('مستند Word جديد', 'New Word Doc')}${_dirty ? ' •' : ''}', overflow: TextOverflow.ellipsis),
        actions: [
          if (_editing && _undo.isNotEmpty) IconButton(icon: const Icon(Icons.undo_rounded), onPressed: _doUndo),
          if (_editing && _redo.isNotEmpty) IconButton(icon: const Icon(Icons.redo_rounded), onPressed: _doRedo),
          IconButton(tooltip: _editing ? tr('وضع القراءة', 'Read mode') : tr('تعديل (شريط Word)', 'Edit ribbon'), icon: Icon(_editing ? Icons.visibility_rounded : Icons.edit_rounded), onPressed: () => setState(() => _editing = !_editing)),
          IconButton(
            tooltip: _overviewGridMode ? tr('العودة للقراءة', 'Back to reading') : tr('عرض الصفحات المصغرة', 'Overview pages grid'),
            icon: Icon(_overviewGridMode ? Icons.article_rounded : Icons.grid_view_rounded),
            onPressed: () => setState(() => _overviewGridMode = !_overviewGridMode),
          ),
          IconButton(tooltip: tr('الفهرس', 'Outline'), icon: const Icon(Icons.toc_rounded), onPressed: _showOutlineSheet),
          IconButton(tooltip: t('search'), icon: const Icon(Icons.search), onPressed: () => setState(() => _searching = !_searching)),
          IconButton(tooltip: tr('حفظ باسم في...', 'Save as...'), icon: const Icon(Icons.save_as_rounded), onPressed: () => _save(saveAs: true)),
          if (_editing) IconButton(tooltip: tr('حفظ', 'Save'), icon: const Icon(Icons.save_rounded, color: Color(0xFF185ABD)), onPressed: () => _save(saveAs: false)),
          if (_savedPath != null)
            ViewerEssentialsPopupMenu(
              filePath: _savedPath!,
              onSavedCopy: (np) => setState(() => _savedPath = np),
              onRenamed: (np) => setState(() => _savedPath = np),
              onExtraSelected: (v) {
                switch (v) {
                  case 'layout':
                    setState(() => _printLayout = !_printLayout);
                  case 'theme':
                    setState(() => _pageTheme = (_pageTheme + 1) % 4);
                  case 'stats':
                    _showStats();
                  case 'pdf':
                    if (_savedPath != null) convertAnyFileToPdfDialog(context, initialPath: _savedPath!);
                  case 'spen':
                    setState(() {
                      _sPenActive = !_sPenActive;
                      if (_sPenActive) _sPenMode = AppState.defaultStylusMode.value;
                    });
                  case 'tts':
                    TtsController.instance.speak(_plainText());
                  case 'copy':
                    Clipboard.setData(ClipboardData(text: _plainText()));
                    notifyCmd(context, tr('تم نسخ النص بالكامل', 'All text copied'), icon: Icons.copy);
                }
              },
              extraItems: [
                CheckedPopupMenuItem(value: 'layout', checked: _printLayout, child: Text(tr('تخطيط صفحة الطباعة A4', 'Print layout (A4)'))),
                PopupMenuItem(value: 'theme', child: Text(tr('تغيير لون الصفحة', 'Cycle page theme'))),
                PopupMenuItem(value: 'stats', child: Text(tr('إحصائيات وعدد الكلمات', 'Word count & stats'))),
                PopupMenuItem(value: 'pdf', child: Text(tr('تصدير إلى PDF', 'Export to PDF'))),
                PopupMenuItem(value: 'spen', child: Text(tr('أداة القلم S Pen', 'S Pen tool'))),
                PopupMenuItem(value: 'tts', child: Text(tr('قراءة صوتية', 'Read aloud'))),
                PopupMenuItem(value: 'copy', child: Text(tr('نسخ النص بالكامل', 'Copy all'))),
              ],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('$_error', textAlign: TextAlign.center)))
              : Column(children: [
                  if (_savedPath != null) IncomingExternalFileBanner(filePath: _savedPath!, onSaved: (np) => setState(() => _savedPath = np)),
                  if (_isLegacy)
                    Container(
                      width: double.infinity,
                      color: Colors.amber.withValues(alpha: 0.2),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      child: Text(tr('تنسيق قديم (.doc/.rtf): اضغط "حفظ باسم" لتحويله إلى .docx حديث قابل للتعديل الكامل.', 'Legacy .doc/.rtf: use Save As to upgrade to modern .docx.'), style: const TextStyle(fontSize: 11.5)),
                    ),
                  if (_searching)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      child: Column(children: [
                        Row(children: [
                          Expanded(child: TextField(controller: _searchCtrl, autofocus: true, decoration: InputDecoration(isDense: true, hintText: tr('بحث...', 'Find...')), onChanged: (v) => setState(() {
                            _query = v;
                            _matchCursor = 0;
                          }))),
                          Text('${hits.length}'),
                          IconButton(icon: const Icon(Icons.keyboard_arrow_up), onPressed: hits.isEmpty ? null : () {
                            _matchCursor = (_matchCursor - 1 + hits.length) % hits.length;
                            _jumpToBlock(hits[_matchCursor]);
                          }),
                          IconButton(icon: const Icon(Icons.keyboard_arrow_down), onPressed: hits.isEmpty ? null : () {
                            _matchCursor = (_matchCursor + 1) % hits.length;
                            _jumpToBlock(hits[_matchCursor]);
                          }),
                          IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() {
                            _searching = false;
                            _query = '';
                          })),
                        ]),
                        if (_editing)
                          Row(children: [
                            Expanded(child: TextField(controller: _repCtrl, decoration: InputDecoration(isDense: true, hintText: tr('استبدال بـ...', 'Replace with...')))),
                            TextButton(onPressed: _replaceAll, child: Text(tr('استبدال الكل', 'Replace all'))),
                          ]),
                      ]),
                    ),
                  if (_editing && !_overviewGridMode) _buildWordRibbon(context),
                  Expanded(
                    child: _overviewGridMode
                        ? _buildWordOverviewGrid(context, bg, fg)
                        : Listener(
                            onPointerDown: (e) {
                              _pinchPtrs[e.pointer] = e.position;
                              if (_pinchPtrs.length == 2) {
                                final pts = _pinchPtrs.values.toList();
                                _pinchStartDist = (pts[0] - pts[1]).distance;
                                _pinchStartZoom = _zoom;
                              }
                            },
                            onPointerMove: (e) {
                              if (!_pinchPtrs.containsKey(e.pointer)) return;
                              _pinchPtrs[e.pointer] = e.position;
                              if (_pinchPtrs.length == 2 && _pinchStartDist > 12) {
                                final pts = _pinchPtrs.values.toList();
                                final dist = (pts[0] - pts[1]).distance;
                                final next = (_pinchStartZoom * (dist / _pinchStartDist)).clamp(0.25, 2.50).toDouble();
                                if ((next - _zoom).abs() >= 0.01) setState(() => _zoom = next);
                              }
                            },
                            onPointerUp: (e) {
                              _pinchPtrs.remove(e.pointer);
                              if (_pinchPtrs.length < 2) _pinchStartDist = 0.0;
                            },
                            onPointerCancel: (e) {
                              _pinchPtrs.remove(e.pointer);
                              if (_pinchPtrs.length < 2) _pinchStartDist = 0.0;
                            },
                            child: StylusSmartWorkspace(
                              filePath: _savedPath ?? 'new_word',
                              sectionKey: 'word_doc',
                              barVisible: _sPenActive,
                              mode: _sPenMode,
                              onModeChanged: (m) => setState(() => _sPenMode = m),
                              onCloseBar: () => setState(() => _sPenActive = false),
                              child: AppScrollbar(
                                builder: (_, ctrl) {
                                  final listView = ListView.builder(
                                    controller: ctrl,
                                    padding: EdgeInsets.all(((_printLayout ? 28.0 : 16.0) * _zoom).clamp(6.0, 42.0).toDouble()),
                                    itemCount: _blocks.length + (_headerText.isNotEmpty ? 1 : 0) + (_footerText.isNotEmpty ? 1 : 0),
                                    itemBuilder: (_, idx) {
                                      if (_headerText.isNotEmpty && idx == 0) {
                                        return Padding(padding: EdgeInsets.only(bottom: (14 * _zoom).clamp(4.0, 22.0).toDouble()), child: Text(_headerText, textAlign: TextAlign.center, style: TextStyle(fontSize: (11.5 * _zoom).clamp(4.0, 20.0).toDouble(), color: fg.withValues(alpha: 0.55))));
                                      }
                                      final bIdx = idx - (_headerText.isNotEmpty ? 1 : 0);
                                      if (bIdx >= _blocks.length) {
                                        return Padding(padding: EdgeInsets.only(top: (18 * _zoom).clamp(4.0, 28.0).toDouble()), child: Text(_footerText, textAlign: TextAlign.center, style: TextStyle(fontSize: (11.5 * _zoom).clamp(4.0, 20.0).toDouble(), color: fg.withValues(alpha: 0.55))));
                                      }
                                      return _renderBlock(bIdx, fg, selectTextMode, hitSet.contains(bIdx));
                                    },
                                  );
                                  if (!_printLayout) return ColoredBox(color: bg, child: listView);
                                  final baseW = _landscape ? 920.0 : 680.0;
                                  return Center(
                                    child: Container(
                                      constraints: BoxConstraints(maxWidth: (baseW * _zoom).clamp(170.0, 1800.0).toDouble()),
                                      margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 12)]),
                                      child: listView,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: Row(children: [
                      Text('${_blocks.length} ${tr('عنصر', 'blocks')}', style: const TextStyle(fontSize: 11)),
                      const Spacer(),
                      InkWell(
                        onTap: () => setState(() => _zoom = _zoom <= 0.45 ? 1.0 : 0.35),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(_zoom <= 0.45 ? '100%' : tr('نظرة عامة', 'Overview'), style: TextStyle(fontSize: 10.5, color: Theme.of(context).colorScheme.primary)),
                        ),
                      ),
                      IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 28, minHeight: 28), icon: const Icon(Icons.zoom_out, size: 16), onPressed: () => setState(() => _zoom = (_zoom - 0.1).clamp(0.25, 2.50).toDouble())),
                      SizedBox(
                        width: 84,
                        child: Slider(min: 0.25, max: 2.50, value: _zoom.clamp(0.25, 2.50).toDouble(), onChanged: (v) => setState(() => _zoom = v)),
                      ),
                      Text('${(_zoom * 100).round()}%', style: const TextStyle(fontSize: 11)),
                      IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 28, minHeight: 28), icon: const Icon(Icons.zoom_in, size: 16), onPressed: () => setState(() => _zoom = (_zoom + 0.1).clamp(0.25, 2.50).toDouble())),
                    ]),
                  ),
                ]),
    );
  }

  Widget _buildWordOverviewGrid(BuildContext context, Color bg, Color fg) {
    final cs = Theme.of(context).colorScheme;
    final pages = <List<(int idx, RichDocBlock b)>>[];
    var cur = <(int idx, RichDocBlock b)>[];
    for (var i = 0; i < _blocks.length; i++) {
      final b = _blocks[i];
      if (b.kind == 'pageBreak') {
        if (cur.isNotEmpty) {
          pages.add(cur);
          cur = [];
        }
        continue;
      }
      cur.add((i, b));
      if (cur.length >= 8) {
        pages.add(cur);
        cur = [];
      }
    }
    if (cur.isNotEmpty) pages.add(cur);
    if (pages.isEmpty) return Center(child: Text(tr('المستند فارغ', 'Document is empty')));

    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 900 ? 4 : (w >= 580 ? 3 : 2);
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: _landscape ? 1.32 : 0.72,
      ),
      itemCount: pages.length,
      itemBuilder: (_, pi) {
        final chunk = pages[pi];
        final firstIdx = chunk.first.$1;
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            setState(() {
              _overviewGridMode = false;
              _selectedIdx = firstIdx;
            });
            WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToBlock(firstIdx));
          },
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: cs.outlineVariant),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 5)],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in chunk.take(6))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          entry.$2.kind == 'table'
                              ? '▦ ${tr('جدول', 'Table')} (${entry.$2.tableRows.length})'
                              : (entry.$2.kind == 'image' ? '🖼 ${tr('صورة', 'Image')}' : entry.$2.text),
                          maxLines: entry.$2.isHeading ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          textDirection: (entry.$2.rtl ?? officeHasArabic(entry.$2.text)) ? TextDirection.rtl : TextDirection.ltr,
                          style: TextStyle(
                            color: fg,
                            fontSize: entry.$2.isHeading ? 8.5 : 6.8,
                            fontWeight: entry.$2.isHeading ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(6)),
                child: Text('${tr('صفحة', 'Page')} ${pi + 1}', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: cs.primary)),
              ),
            ]),
          ),
        );
      },
    );
  }
}

const _pptThemes = <(String id, String labelAr, String labelEn, String bgHex, String titleHex, String bodyHex)>[
  ('classic', 'كلاسيك أبيض', 'Classic White', 'FFFFFF', '0D47A1', '1E293B'),
  ('corporate', 'أزرق شركات', 'Corporate Blue', '0F2942', 'FFFFFF', 'E2E8F0'),
  ('midnight', 'داكن أنيق', 'Midnight Dark', '111827', '60A5FA', 'F1F5F9'),
  ('emerald', 'أخضر عصري', 'Emerald Modern', 'ECFDF5', '065F46', '1F2937'),
  ('amber', 'دافئ ذهبي', 'Warm Amber', 'FFFBEB', '92400E', '374151'),
  ('royal', 'بنفسجي ملكي', 'Royal Purple', '2E1065', 'FDE047', 'F3E8FF'),
];

class PowerPointSuiteScreen extends StatefulWidget {
  final String? initialPath;
  final String? initialDir;
  final List<RichSlideData>? initialSlides;
  final bool startInEdit;
  final bool isLegacyFormat;

  const PowerPointSuiteScreen({
    this.initialPath,
    this.initialDir,
    this.initialSlides,
    this.startInEdit = false,
    this.isLegacyFormat = false,
    super.key,
  });

  @override
  State<PowerPointSuiteScreen> createState() => _PowerPointSuiteScreenState();
}

class _PowerPointSuiteScreenState extends State<PowerPointSuiteScreen> {
  List<RichSlideData> _slides = [];
  int _activeIdx = 0;
  bool _loading = true;
  bool _editing = false;
  bool _dirty = false;
  bool _isLegacy = false;
  bool _slideGridOverview = false;
  double _slideZoom = 1.0;
  String? _savedPath;
  String? _error;
  final _notesCtrl = TextEditingController();
  final List<List<RichSlideData>> _undo = [];
  final List<List<RichSlideData>> _redo = [];

  RichSlideData get _slide => _slides[_activeIdx.clamp(0, _slides.length - 1)];

  @override
  void initState() {
    super.initState();
    _savedPath = widget.initialPath;
    _isLegacy = widget.isLegacyFormat;
    _editing = widget.startInEdit || (widget.initialPath != null && AppState.officeOpenInEdit.value);
    if (widget.initialSlides != null && widget.initialSlides!.isNotEmpty) {
      _slides = [for (final s in widget.initialSlides!) s.copy()];
      _loading = false;
      _syncNotes();
    } else if (widget.initialPath != null) {
      _loadFromDisk(widget.initialPath!);
    } else {
      _slides = [_newSlide('titleSlide')];
      _loading = false;
      _syncNotes();
    }
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  void _syncNotes() {
    if (_slides.isNotEmpty) _notesCtrl.text = _slide.speakerNotes;
  }

  RichSlideData _newSlide(String layout) {
    final elems = <RichSlideElement>[
      RichSlideElement(kind: 'title', text: tr('عنوان الشريحة', 'Slide Title'), xFrac: 0.06, yFrac: layout == 'titleSlide' ? 0.30 : 0.07, wFrac: 0.88, hFrac: 0.18, fontSize: layout == 'titleSlide' ? 30 : 24, bold: true, colorHex: '0D47A1'),
    ];
    if (layout == 'titleSlide') {
      elems.add(RichSlideElement(kind: 'body', text: tr('عنوان فرعي أو اسم المتحدث', 'Subtitle or presenter name'), xFrac: 0.08, yFrac: 0.54, wFrac: 0.84, hFrac: 0.18, fontSize: 18, colorHex: '475569'));
    } else if (layout == 'titleAndBody') {
      elems.add(RichSlideElement(kind: 'bullets', bullets: [tr('النقطة الأولى', 'First point'), tr('النقطة الثانية', 'Second point')], xFrac: 0.06, yFrac: 0.28, wFrac: 0.88, hFrac: 0.60, fontSize: 17, colorHex: '1E293B'));
    } else if (layout == 'twoColumn') {
      elems.add(RichSlideElement(kind: 'bullets', bullets: [tr('عمود 1', 'Column 1')], xFrac: 0.05, yFrac: 0.28, wFrac: 0.42, hFrac: 0.60, fontSize: 16));
      elems.add(RichSlideElement(kind: 'bullets', bullets: [tr('عمود 2', 'Column 2')], xFrac: 0.53, yFrac: 0.28, wFrac: 0.42, hFrac: 0.60, fontSize: 16));
    } else if (layout == 'tableSlide') {
      elems.add(RichSlideElement(kind: 'table', tableRows: [[tr('البند', 'Item'), tr('القيمة', 'Value')], ['', '']], xFrac: 0.08, yFrac: 0.30, wFrac: 0.84, hFrac: 0.55));
    }
    return RichSlideData(title: elems.first.text, elements: elems, layout: layout);
  }

  Future<void> _loadFromDisk(String path) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tmp = p.join(Directory.systemTemp.path, 'va_office_media');
      await Directory(tmp).create(recursive: true);
      final bundle = await compute(parseRichOfficeFile, {'path': path, 'tempMediaDir': tmp});
      if (!mounted) return;
      setState(() {
        _slides = bundle.slides.isNotEmpty ? bundle.slides : [_newSlide('titleSlide')];
        _isLegacy = bundle.isLegacyReadOnlyFormat;
        _activeIdx = 0;
        _loading = false;
      });
      _syncNotes();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _pushUndo() {
    if (_undo.length >= 20) _undo.removeAt(0);
    _undo.add([for (final s in _slides) s.copy()]);
    _redo.clear();
  }

  Future<void> _addSlideDialog() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.add_to_queue_rounded, color: Colors.deepOrange), title: Text(tr('اختر تخطيط الشريحة الجديدة', 'Choose slide layout'))),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.title), title: Text(tr('شريحة عنوان', 'Title Slide')), onTap: () => Navigator.pop(b, 'titleSlide')),
          ListTile(leading: const Icon(Icons.format_list_bulleted), title: Text(tr('عنوان ونقاط', 'Title & Bullets')), onTap: () => Navigator.pop(b, 'titleAndBody')),
          ListTile(leading: const Icon(Icons.view_column_rounded), title: Text(tr('عمودان متقابلان', 'Two Columns')), onTap: () => Navigator.pop(b, 'twoColumn')),
          ListTile(leading: const Icon(Icons.table_chart_outlined), title: Text(tr('شريحة جدول', 'Table Slide')), onTap: () => Navigator.pop(b, 'tableSlide')),
          ListTile(leading: const Icon(Icons.crop_square_rounded), title: Text(tr('شريحة فارغة', 'Blank Slide')), onTap: () => Navigator.pop(b, 'blank')),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    _pushUndo();
    setState(() {
      _slides.insert(_activeIdx + 1, _newSlide(choice));
      _activeIdx++;
      _dirty = true;
    });
    _syncNotes();
  }

  Future<void> _editElementDialog(RichSlideElement el) async {
    if (el.kind == 'image') return;
    if (el.kind == 'table') {
      final rows = el.tableRows.isEmpty ? [['A', 'B'], ['', '']] : [for (final r in el.tableRows) [...r]];
      final ok = await showDialog<bool>(
        context: context,
        builder: (dc) => AlertDialog(
          title: Text(tr('تعديل جدول الشريحة', 'Edit slide table')),
          content: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const FixedColumnWidth(100),
              border: TableBorder.all(color: Colors.grey),
              children: [
                for (var ri = 0; ri < rows.length; ri++)
                  TableRow(children: [
                    for (var ci = 0; ci < rows[ri].length; ci++)
                      Padding(padding: const EdgeInsets.all(4), child: TextFormField(initialValue: rows[ri][ci], decoration: const InputDecoration(isDense: true, border: InputBorder.none), onChanged: (v) => rows[ri][ci] = v)),
                  ]),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(t('ok'))),
          ],
        ),
      );
      if (ok == true && mounted) {
        _pushUndo();
        setState(() {
          el.tableRows = rows;
          _dirty = true;
        });
      }
      return;
    }

    final tc = TextEditingController(text: el.kind == 'bullets' ? el.bullets.join('\n') : el.text);
    var fSz = el.fontSize;
    var bold = el.bold;
    final ok = await showDialog<String>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('تعديل نص الشريحة', 'Edit slide text')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: tc, autofocus: true, maxLines: 5, minLines: 2, decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 8),
            Row(children: [
              Text('${tr('الخط', 'Size')}: ${fSz.round()}'),
              Expanded(child: Slider(min: 10, max: 44, value: fSz.clamp(10, 44), onChanged: (v) => set(() => fSz = v))),
              IconButton.filledTonal(isSelected: bold, icon: const Icon(Icons.format_bold), onPressed: () => set(() => bold = !bold)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc, 'del'), child: Text(tr('حذف', 'Delete'), style: const TextStyle(color: Colors.red))),
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(dc, 'ok'), child: Text(t('ok'))),
          ],
        ),
      ),
    );
    final val = tc.text;
    tc.dispose();
    if (!mounted || ok == null) return;
    _pushUndo();
    setState(() {
      if (ok == 'del') {
        _slide.elements.remove(el);
      } else {
        if (el.kind == 'bullets') {
          el.bullets = val.split('\n');
        } else {
          el.text = val;
          if (el.kind == 'title') _slide.title = val;
        }
        el.fontSize = fSz;
        el.bold = bold;
      }
      _dirty = true;
    });
  }

  Future<void> _save({required bool saveAs}) async {
    final asCopy = saveAs || _savedPath == null || _isLegacy || isExternalTempPath(_savedPath!) || volumeForPath(_savedPath!).readOnly;
    String targetPath;
    bool overwrite = true;
    if (asCopy) {
      final base = _savedPath != null
          ? '${p.basenameWithoutExtension(_savedPath!)}.pptx'
          : 'Presentation_${DateTime.now().millisecondsSinceEpoch % 100000}.pptx';
      final choice = await pickSaveLocationDialog(
        context,
        initialFileName: base,
        initialDir: _savedPath != null && !isExternalTempPath(_savedPath!) ? p.dirname(_savedPath!) : widget.initialDir,
        allowedExtensions: const ['pptx'],
        title: tr('حفظ العرض التقديمي واختيار المكان', 'Save presentation & choose folder'),
      );
      if (choice == null || !mounted) return;
      targetPath = choice.path;
      overwrite = choice.overwrite;
    } else {
      targetPath = _savedPath!;
    }
    final res = await busy<SafeSaveResult>(context, (st) async {
      st(tr('جاري حفظ العرض...', 'Saving PowerPoint...'));
      final bytes = await buildRichPptxBytes(_slides);
      final tmp = '$targetPath.va_ppt_${DateTime.now().microsecondsSinceEpoch}.tmp';
      await File(tmp).writeAsBytes(bytes, flush: true);
      return atomicReplaceFile(stagedTmpPath: tmp, targetPath: targetPath, overwrite: overwrite);
    });
    if (res != null && mounted) {
      setState(() {
        _savedPath = res.path;
        _isLegacy = false;
        _dirty = false;
      });
      loadIndex(silent: true);
      fileManagerRev.value++;
      notifySaveResult(context, res);
    }
  }

  Widget _renderSlideCanvas(RichSlideData slide, {bool interactive = false}) {
    final bgCol = _hexCol(slide.bgHex) ?? Colors.white;
    final defaultFg = _isDarkHex(slide.bgHex) ? Colors.white : Colors.black87;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: LayoutBuilder(
        builder: (_, bc) {
          final w = bc.maxWidth;
          final h = bc.maxHeight;
          final scale = (w / 720.0).clamp(0.18, 2.0);
          return Container(
            decoration: BoxDecoration(color: bgCol, borderRadius: BorderRadius.circular(10), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 10)]),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              for (final el in slide.elements)
                Positioned(
                  left: el.xFrac * w,
                  top: el.yFrac * h,
                  width: math.max(20, el.wFrac * w),
                  height: math.max(16, el.hFrac * h),
                  child: GestureDetector(
                    onTap: interactive ? () => _editElementDialog(el) : null,
                    child: Container(
                      decoration: interactive ? BoxDecoration(border: Border.all(color: Colors.blue.withValues(alpha: 0.35), width: 1)) : null,
                      padding: EdgeInsets.all(4 * scale),
                      child: switch (el.kind) {
                        'image' => File(el.imagePath).existsSync()
                            ? Image(image: ResizeImage.resizeIfNeeded(1200, null, FileImage(File(el.imagePath))), fit: BoxFit.contain)
                            : const Icon(Icons.broken_image_outlined),
                        'table' => FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Table(
                              defaultColumnWidth: const IntrinsicColumnWidth(),
                              border: TableBorder.all(color: defaultFg.withValues(alpha: 0.4)),
                              children: [
                                for (final r in el.tableRows)
                                  TableRow(children: [for (final c in r) Padding(padding: const EdgeInsets.all(5), child: Text(c, style: TextStyle(color: defaultFg, fontSize: 13)))]),
                              ],
                            ),
                          ),
                        'bullets' => SingleChildScrollView(
                            physics: interactive ? null : const NeverScrollableScrollPhysics(),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              for (final ln in el.bullets.where((x) => x.trim().isNotEmpty))
                                Padding(
                                  padding: EdgeInsets.only(bottom: 4 * scale),
                                  child: Text('• $ln', textDirection: officeHasArabic(ln) ? TextDirection.rtl : TextDirection.ltr, style: TextStyle(color: _hexCol(el.colorHex) ?? defaultFg, fontSize: (el.fontSize * scale).clamp(4.0, 48.0), fontWeight: el.bold ? FontWeight.w800 : FontWeight.w600)),
                                ),
                            ]),
                          ),
                        _ => Text(
                            el.text,
                            textDirection: officeHasArabic(el.text) ? TextDirection.rtl : TextDirection.ltr,
                            maxLines: 5,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: _hexCol(el.colorHex) ?? defaultFg, fontSize: (el.fontSize * scale).clamp(5.0, 56.0), fontWeight: (el.bold || el.kind == 'title') ? FontWeight.w900 : FontWeight.w600, fontStyle: el.italic ? FontStyle.italic : FontStyle.normal),
                          ),
                      },
                    ),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFFD24726).withValues(alpha: 0.14),
        title: Text('${_savedPath != null ? p.basename(_savedPath!) : tr('عرض تقديمي جديد', 'New Presentation')}${_dirty ? ' •' : ''}', overflow: TextOverflow.ellipsis),
        actions: [
          if (_editing && _undo.isNotEmpty)
            IconButton(icon: const Icon(Icons.undo_rounded), onPressed: () {
              _redo.add([for (final s in _slides) s.copy()]);
              setState(() {
                _slides = _undo.removeLast();
                _activeIdx = _activeIdx.clamp(0, _slides.length - 1);
              });
              _syncNotes();
            }),
          IconButton(
            tooltip: tr('تشغيل العرض (Presenter)', 'Present slideshow'),
            icon: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFFD24726)),
            onPressed: _slides.isEmpty
                ? null
                : () => Navigator.push(context, MaterialPageRoute(builder: (_) => PresentationPlayerScreen(title: _savedPath != null ? p.basename(_savedPath!) : tr('عرض', 'Slides'), slides: _slides, initialIndex: _activeIdx))),
          ),
          IconButton(
            tooltip: _slideGridOverview ? tr('العودة للشريحة', 'Back to slide') : tr('عرض كل الشرائح (شبكة)', 'Slide sorter overview'),
            icon: Icon(_slideGridOverview ? Icons.slideshow_rounded : Icons.grid_view_rounded),
            onPressed: () => setState(() => _slideGridOverview = !_slideGridOverview),
          ),
          IconButton(tooltip: _editing ? tr('وضع العرض', 'View mode') : tr('تعديل الشرائح', 'Edit slides'), icon: Icon(_editing ? Icons.visibility_rounded : Icons.edit_rounded), onPressed: () => setState(() => _editing = !_editing)),
          IconButton(tooltip: tr('حفظ باسم في...', 'Save as...'), icon: const Icon(Icons.save_as_rounded), onPressed: () => _save(saveAs: true)),
          if (_editing) IconButton(tooltip: tr('حفظ', 'Save'), icon: const Icon(Icons.save_rounded, color: Color(0xFFD24726)), onPressed: () => _save(saveAs: false)),
          if (_savedPath != null)
            ViewerEssentialsPopupMenu(
              filePath: _savedPath!,
              onSavedCopy: (np) => setState(() => _savedPath = np),
              onRenamed: (np) => setState(() => _savedPath = np),
              onExtraSelected: (v) {
                if (v == 'pdf' && _savedPath != null) convertAnyFileToPdfDialog(context, initialPath: _savedPath!);
              },
              extraItems: [PopupMenuItem(value: 'pdf', child: Text(tr('تصدير العرض إلى PDF', 'Export to PDF')))],
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('$_error', textAlign: TextAlign.center)))
              : Column(children: [
                  if (_savedPath != null) IncomingExternalFileBanner(filePath: _savedPath!, onSaved: (np) => setState(() => _savedPath = np)),
                  if (_editing && !_slideGridOverview)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      child: Row(children: [
                        ActionChip(avatar: const Icon(Icons.add_box_outlined, size: 15), label: Text(tr('شريحة', 'Slide'), style: const TextStyle(fontSize: 11.5)), onPressed: _addSlideDialog),
                        const SizedBox(width: 4),
                        ActionChip(avatar: const Icon(Icons.text_fields, size: 15), label: Text(tr('نص', 'Text'), style: const TextStyle(fontSize: 11.5)), onPressed: () {
                          _pushUndo();
                          setState(() {
                            _slide.elements.add(RichSlideElement(kind: 'body', text: tr('نص جديد', 'New text'), yFrac: 0.45, fontSize: 18));
                            _dirty = true;
                          });
                        }),
                        const SizedBox(width: 4),
                        ActionChip(avatar: const Icon(Icons.add_photo_alternate_outlined, size: 15), label: Text(tr('صورة', 'Image'), style: const TextStyle(fontSize: 11.5)), onPressed: () async {
                          final imgPath = await _pickImageNative();
                          if (imgPath != null && mounted) {
                            _pushUndo();
                            setState(() {
                              _slide.elements.add(RichSlideElement(kind: 'image', imagePath: imgPath, xFrac: 0.25, yFrac: 0.30, wFrac: 0.5, hFrac: 0.55));
                              _dirty = true;
                            });
                          }
                        }),
                        const SizedBox(width: 4),
                        ActionChip(avatar: const Icon(Icons.copy, size: 15), label: Text(tr('تكرار', 'Duplicate'), style: const TextStyle(fontSize: 11.5)), onPressed: () {
                          _pushUndo();
                          setState(() {
                            _slides.insert(_activeIdx + 1, _slide.copy());
                            _activeIdx++;
                            _dirty = true;
                          });
                          _syncNotes();
                        }),
                        if (_slides.length > 1) ...[
                          const SizedBox(width: 4),
                          ActionChip(avatar: const Icon(Icons.delete_outline, size: 15, color: Colors.red), label: Text(tr('حذف الشريحة', 'Delete'), style: const TextStyle(fontSize: 11.5)), onPressed: () {
                            _pushUndo();
                            setState(() {
                              _slides.removeAt(_activeIdx);
                              _activeIdx = _activeIdx.clamp(0, _slides.length - 1);
                              _dirty = true;
                            });
                            _syncNotes();
                          }),
                        ],
                        const VerticalDivider(width: 14),
                        for (final th in _pptThemes)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: ActionChip(
                              backgroundColor: Color(int.parse('FF${th.$4}', radix: 16)),
                              label: Text(isAr ? th.$2 : th.$3, style: TextStyle(fontSize: 10.5, color: Color(int.parse('FF${th.$5}', radix: 16)))),
                              onPressed: () {
                                _pushUndo();
                                setState(() {
                                  _slide.themeId = th.$1;
                                  _slide.bgHex = th.$4;
                                  for (final el in _slide.elements) {
                                    el.colorHex = el.kind == 'title' ? th.$5 : th.$6;
                                  }
                                  _dirty = true;
                                });
                              },
                            ),
                          ),
                      ]),
                    ),
                  Expanded(
                    child: _slideGridOverview
                        ? _buildSlideSorterGrid(context)
                        : SingleChildScrollView(
                            padding: const EdgeInsets.all(14),
                            child: Column(children: [
                              LayoutBuilder(builder: (_, bc) {
                                final w = math.max(120.0, bc.maxWidth * _slideZoom);
                                final canvas = SizedBox(width: w, child: _renderSlideCanvas(_slide, interactive: _editing));
                                if (_slideZoom <= 1.0) return Center(child: canvas);
                                return SingleChildScrollView(scrollDirection: Axis.horizontal, child: canvas);
                              }),
                              if (_editing)
                                Padding(padding: const EdgeInsets.only(top: 10), child: Text(tr('اضغط على أي عنصر في الشريحة لتعديله أو تغييره', 'Tap any element on the slide to edit'), style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant))),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _notesCtrl,
                                readOnly: !_editing,
                                maxLines: 3,
                                decoration: InputDecoration(labelText: tr('ملاحظات المتحدث (Speaker Notes)', 'Speaker Notes'), border: const OutlineInputBorder()),
                                onChanged: (v) {
                                  _slide.speakerNotes = v;
                                  _dirty = true;
                                },
                              ),
                            ]),
                          ),
                  ),
                  if (!_slideGridOverview)
                    Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      color: cs.surfaceContainerLow,
                      child: Row(children: [
                        Text('${_activeIdx + 1}/${_slides.length}', style: const TextStyle(fontSize: 11)),
                        const Spacer(),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          icon: const Icon(Icons.zoom_out, size: 16),
                          onPressed: () => setState(() => _slideZoom = (_slideZoom - 0.15).clamp(0.30, 2.00).toDouble()),
                        ),
                        SizedBox(
                          width: 90,
                          child: Slider(
                            min: 0.30,
                            max: 2.00,
                            value: _slideZoom.clamp(0.30, 2.00).toDouble(),
                            onChanged: (v) => setState(() => _slideZoom = v),
                          ),
                        ),
                        Text('${(_slideZoom * 100).round()}%', style: const TextStyle(fontSize: 11)),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          icon: const Icon(Icons.zoom_in, size: 16),
                          onPressed: () => setState(() => _slideZoom = (_slideZoom + 0.15).clamp(0.30, 2.00).toDouble()),
                        ),
                      ]),
                    ),
                  Container(
                    height: 92,
                    color: cs.surfaceContainerHighest,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      itemCount: _slides.length + (_editing ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) {
                        if (i == _slides.length) {
                          return InkWell(
                            onTap: _addSlideDialog,
                            child: Container(width: 108, decoration: BoxDecoration(border: Border.all(color: cs.primary), borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.add, color: Colors.deepOrange)),
                          );
                        }
                        final sel = i == _activeIdx;
                        return InkWell(
                          onTap: () {
                            setState(() {
                              _activeIdx = i;
                              _slideGridOverview = false;
                            });
                            _syncNotes();
                          },
                          child: Container(
                            width: 118,
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: sel ? const Color(0xFFD24726) : Colors.transparent, width: 2.5)),
                            child: Stack(children: [
                              Positioned.fill(child: _renderSlideCanvas(_slides[i])),
                              Positioned(
                                bottom: 2,
                                right: 4,
                                child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)), child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 10))),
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

  Widget _buildSlideSorterGrid(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 920 ? 4 : (w >= 600 ? 3 : 2);
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 16 / 10.5,
      ),
      itemCount: _slides.length,
      itemBuilder: (_, i) {
        final sel = i == _activeIdx;
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            setState(() {
              _activeIdx = i;
              _slideGridOverview = false;
            });
            _syncNotes();
          },
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sel ? const Color(0xFFD24726) : cs.outlineVariant, width: sel ? 2.4 : 1),
            ),
            child: Stack(children: [
              Positioned.fill(child: _renderSlideCanvas(_slides[i])),
              Positioned(
                bottom: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: sel ? const Color(0xFFD24726) : Colors.black54, borderRadius: BorderRadius.circular(6)),
                  child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 10.5)),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class PresentationPlayerScreen extends StatefulWidget {
  final String title;
  final List<RichSlideData> slides;
  final int initialIndex;
  const PresentationPlayerScreen({required this.title, required this.slides, this.initialIndex = 0, super.key});

  @override
  State<PresentationPlayerScreen> createState() => _PresentationPlayerScreenState();
}

class _PresentationPlayerScreenState extends State<PresentationPlayerScreen> {
  late int _idx = widget.initialIndex.clamp(0, math.max(0, widget.slides.length - 1));
  bool _showNotes = false;
  bool _landscape = false;
  bool _inkMode = false;
  bool _laserMode = false;
  int _transition = 0;
  int _autoSec = 0;
  int _elapsedSec = 0;
  Timer? _clockTimer;
  Timer? _autoTimer;
  final Map<int, List<List<Offset>>> _inkBySlide = {};
  Offset? _laserPos;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSec++);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _autoTimer?.cancel();
    if (_landscape) SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  void _setAuto(int sec) {
    _autoTimer?.cancel();
    setState(() => _autoSec = sec);
    if (sec > 0) {
      _autoTimer = Timer.periodic(Duration(seconds: sec), (_) {
        if (!mounted) return;
        setState(() => _idx = (_idx + 1) % widget.slides.length);
      });
    }
  }

  String _fmtElapsed() {
    final m = (_elapsedSec ~/ 60).toString().padLeft(2, '0');
    final s = (_elapsedSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final slide = widget.slides[_idx];
    final bgCol = _hexCol(slide.bgHex) ?? Colors.white;
    final fgCol = _isDarkHex(slide.bgHex) ? Colors.white : Colors.black87;
    final strokes = _inkBySlide.putIfAbsent(_idx, () => []);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text('${_idx + 1}/${widget.slides.length}  •  ${_fmtElapsed()}', overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: tr('مؤشر ليزر', 'Laser'), icon: Icon(Icons.adjust, color: _laserMode ? Colors.redAccent : Colors.white), onPressed: () => setState(() {
            _laserMode = !_laserMode;
            if (_laserMode) _inkMode = false;
          })),
          IconButton(tooltip: tr('قلم الشرح', 'Presenter pen'), icon: Icon(Icons.draw_rounded, color: _inkMode ? Colors.amberAccent : Colors.white), onPressed: () => setState(() {
            _inkMode = !_inkMode;
            if (_inkMode) _laserMode = false;
          })),
          IconButton(tooltip: tr('ملاحظات المتحدث', 'Speaker notes'), icon: Icon(Icons.speaker_notes, color: _showNotes ? Colors.lightBlueAccent : Colors.white), onPressed: () => setState(() => _showNotes = !_showNotes)),
          IconButton(tooltip: tr('تدوير أفقي', 'Landscape'), icon: Icon(Icons.screen_rotation, color: _landscape ? Colors.lightBlueAccent : Colors.white), onPressed: () {
            final next = !_landscape;
            setState(() => _landscape = next);
            SystemChrome.setPreferredOrientations(next ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const [DeviceOrientation.portraitUp]);
          }),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'auto0') _setAuto(0);
              if (v == 'auto3') _setAuto(3);
              if (v == 'auto5') _setAuto(5);
              if (v == 'auto10') _setAuto(10);
              if (v == 'trans') setState(() => _transition = (_transition + 1) % 2);
              if (v == 'clear') setState(() => strokes.clear());
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'auto0', child: Text(tr('تقليب يدوي', 'Manual advance'))),
              PopupMenuItem(value: 'auto3', child: Text(tr('تلقائي كل 3 ثوانٍ', 'Auto 3s'))),
              PopupMenuItem(value: 'auto5', child: Text(tr('تلقائي كل 5 ثوانٍ', 'Auto 5s'))),
              PopupMenuItem(value: 'auto10', child: Text(tr('تلقائي كل 10 ثوانٍ', 'Auto 10s'))),
              PopupMenuItem(value: 'trans', child: Text('${tr('الانتقال', 'Transition')}: ${_transition == 0 ? 'Slide' : 'Fade'}')),
              if (strokes.isNotEmpty) PopupMenuItem(value: 'clear', child: Text(tr('مسح رسوم الشريحة', 'Clear slide ink'))),
            ],
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  transitionBuilder: (child, anim) => _transition == 1
                      ? FadeTransition(opacity: anim, child: child)
                      : SlideTransition(position: Tween<Offset>(begin: const Offset(0.08, 0), end: Offset.zero).animate(anim), child: FadeTransition(opacity: anim, child: child)),
                  child: GestureDetector(
                    key: ValueKey(_idx),
                    onPanStart: (_inkMode || _laserMode)
                        ? (d) {
                            if (_laserMode) {
                              setState(() => _laserPos = d.localPosition);
                            } else {
                              setState(() => strokes.add([d.localPosition]));
                            }
                          }
                        : null,
                    onPanUpdate: (_inkMode || _laserMode)
                        ? (d) {
                            if (_laserMode) {
                              setState(() => _laserPos = d.localPosition);
                            } else if (strokes.isNotEmpty) {
                              setState(() => strokes.last.add(d.localPosition));
                            }
                          }
                        : null,
                    onPanEnd: _laserMode ? (_) => setState(() => _laserPos = null) : null,
                    child: LayoutBuilder(
                      builder: (_, bc) {
                        final w = bc.maxWidth;
                        final h = bc.maxHeight;
                        final scale = (w / 720.0).clamp(0.3, 2.0);
                        return Container(
                          decoration: BoxDecoration(color: bgCol, borderRadius: BorderRadius.circular(10)),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(children: [
                            for (final el in slide.elements)
                              Positioned(
                                left: el.xFrac * w,
                                top: el.yFrac * h,
                                width: math.max(20, el.wFrac * w),
                                height: math.max(16, el.hFrac * h),
                                child: switch (el.kind) {
                                  'image' => File(el.imagePath).existsSync() ? Image.file(File(el.imagePath), fit: BoxFit.contain) : const SizedBox.shrink(),
                                  'bullets' => SingleChildScrollView(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                        for (final ln in el.bullets.where((x) => x.trim().isNotEmpty))
                                          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $ln', style: TextStyle(color: _hexCol(el.colorHex) ?? fgCol, fontSize: (el.fontSize * scale).clamp(8.0, 48.0), fontWeight: el.bold ? FontWeight.w800 : FontWeight.w600))),
                                      ]),
                                    ),
                                  _ => Text(el.text, style: TextStyle(color: _hexCol(el.colorHex) ?? fgCol, fontSize: (el.fontSize * scale).clamp(10.0, 56.0), fontWeight: FontWeight.w900)),
                                },
                              ),
                            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _PresenterOverlayPainter(strokes, _laserPos)))),
                          ]),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_showNotes)
          Container(
            width: double.infinity,
            color: Colors.grey.shade900,
            padding: const EdgeInsets.all(12),
            child: Text(slide.speakerNotes.isEmpty ? tr('(لا توجد ملاحظات لهذه الشريحة)', '(No notes for this slide)') : slide.speakerNotes, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            FilledButton.tonalIcon(icon: const Icon(Icons.chevron_right), label: Text(tr('السابق', 'Prev')), onPressed: _idx > 0 ? () => setState(() => _idx--) : null),
            if (_autoSec > 0) Text('AUTO ${_autoSec}s', style: const TextStyle(color: Colors.amberAccent, fontSize: 12)),
            FilledButton.tonalIcon(icon: const Icon(Icons.chevron_left), label: Text(tr('التالي', 'Next')), onPressed: _idx < widget.slides.length - 1 ? () => setState(() => _idx++) : null),
          ]),
        ),
      ),
    );
  }
}

class _PresenterOverlayPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Offset? laser;
  _PresenterOverlayPainter(this.strokes, this.laser);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFFF5252)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final st in strokes) {
      if (st.length < 2) continue;
      final path = Path()..moveTo(st.first.dx, st.first.dy);
      for (var i = 1; i < st.length; i++) {
        path.lineTo(st[i].dx, st[i].dy);
      }
      canvas.drawPath(path, p);
    }
    if (laser != null) {
      canvas.drawCircle(laser!, 12, Paint()..color = const Color(0x66FF1744));
      canvas.drawCircle(laser!, 5, Paint()..color = const Color(0xFFFF1744));
    }
  }

  @override
  bool shouldRepaint(covariant _PresenterOverlayPainter oldDelegate) => true;
}
