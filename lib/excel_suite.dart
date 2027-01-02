import 'dart:async';
import 'dart:convert';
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
import 'office_studio.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'universal_save.dart';

/// Renders 50,000+ rows at 60/120 FPS using ListView.builder with fixed itemExtent,
/// synchronized horizontal scrolling, frozen column headers, frozen row gutter,
/// optional frozen top row (Row 1), and optional frozen first column (Col A).
class VirtualSpreadsheetViewport extends StatefulWidget {
  final RichSheetData sheet;
  final List<int>? visibleRowIndices;
  final int activeRow;
  final int activeCol;
  final int rangeEndRow;
  final int rangeEndCol;
  final double zoom;
  final String searchQuery;
  final bool rtl;
  final bool showColumnLetters;
  final void Function(int row, int col)? onCellTap;
  final void Function(int row, int col)? onCellDoubleTap;
  final void Function(int col)? onColHeaderTap;
  final void Function(int row)? onRowHeaderTap;
  final ScrollController? verticalController;
  final ValueChanged<double>? onZoomChanged;

  const VirtualSpreadsheetViewport({
    required this.sheet,
    this.visibleRowIndices,
    this.activeRow = 0,
    this.activeCol = 0,
    this.rangeEndRow = 0,
    this.rangeEndCol = 0,
    this.zoom = 1.0,
    this.searchQuery = '',
    this.rtl = false,
    this.showColumnLetters = true,
    this.onCellTap,
    this.onCellDoubleTap,
    this.onColHeaderTap,
    this.onRowHeaderTap,
    this.verticalController,
    this.onZoomChanged,
    super.key,
  });

  @override
  State<VirtualSpreadsheetViewport> createState() => _VirtualSpreadsheetViewportState();
}

class _VirtualSpreadsheetViewportState extends State<VirtualSpreadsheetViewport> {
  final _hHeader = ScrollController();
  final _hFrozen = ScrollController();
  final _hBody = ScrollController();
  late final ScrollController _ownV = ScrollController();
  bool _syncingH = false;
  final Map<int, Offset> _activePointers = {};
  double _pinchStartDist = 0.0;
  double _pinchStartZoom = 1.0;

  ScrollController get _vCtrl => widget.verticalController ?? _ownV;

  @override
  void initState() {
    super.initState();
    _hHeader.addListener(() => _syncH(_hHeader));
    _hFrozen.addListener(() => _syncH(_hFrozen));
    _hBody.addListener(() => _syncH(_hBody));
  }

  void _syncH(ScrollController src) {
    if (_syncingH || !src.hasClients) return;
    _syncingH = true;
    final off = src.offset;
    for (final c in [_hHeader, _hFrozen, _hBody]) {
      if (c != src && c.hasClients && (c.offset - off).abs() > 0.5) {
        c.jumpTo(off.clamp(0.0, c.position.maxScrollExtent));
      }
    }
    _syncingH = false;
  }

  void _onPtrDown(PointerDownEvent e) {
    _activePointers[e.pointer] = e.position;
    if (_activePointers.length == 2) {
      final pts = _activePointers.values.toList();
      _pinchStartDist = (pts[0] - pts[1]).distance;
      _pinchStartZoom = widget.zoom;
    }
  }

  void _onPtrMove(PointerMoveEvent e) {
    if (!_activePointers.containsKey(e.pointer)) return;
    _activePointers[e.pointer] = e.position;
    if (_activePointers.length == 2 && _pinchStartDist > 12 && widget.onZoomChanged != null) {
      final pts = _activePointers.values.toList();
      final dist = (pts[0] - pts[1]).distance;
      final minZ = AppState.excelAllowOverviewZoom.value ? 0.15 : 0.50;
      final next = (_pinchStartZoom * (dist / _pinchStartDist)).clamp(minZ, 2.50).toDouble();
      if ((next - widget.zoom).abs() >= 0.01) {
        widget.onZoomChanged!(next);
      }
    }
  }

  void _onPtrUpOrCancel(PointerEvent e) {
    _activePointers.remove(e.pointer);
    if (_activePointers.length < 2) _pinchStartDist = 0.0;
  }

  @override
  void dispose() {
    _hHeader.dispose();
    _hFrozen.dispose();
    _hBody.dispose();
    _ownV.dispose();
    super.dispose();
  }

  double _colW(int ci) => ((widget.sheet.colWidths[ci] ?? 108.0) * widget.zoom).clamp(14.0, 420.0).toDouble();

  Color? _parseHex(String hex) {
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length != 6) return null;
    final v = int.tryParse('FF$clean', radix: 16);
    return v != null ? Color(v) : null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sh = widget.sheet;
    final cols = sh.maxCols;
    final rowH = (38.0 * widget.zoom).clamp(8.0, 84.0).toDouble();
    final headerH = (30.0 * widget.zoom).clamp(12.0, 52.0).toDouble();
    final gutterW = (46.0 * widget.zoom).clamp(18.0, 76.0).toDouble();
    final hPad = (6.0 * widget.zoom).clamp(1.0, 8.0).toDouble();
    final freezeCol = sh.freezeFirstCol && cols > 1;
    final startCol = freezeCol ? 1 : 0;

    final allIndices = widget.visibleRowIndices ?? List<int>.generate(sh.rows.length, (i) => i);
    final freezeTop = sh.freezeTopRow && allIndices.isNotEmpty && allIndices.first == 0;
    final bodyIndices = freezeTop ? allIndices.sublist(1) : allIndices;

    final rMin = math.min(widget.activeRow, widget.rangeEndRow);
    final rMax = math.max(widget.activeRow, widget.rangeEndRow);
    final cMin = math.min(widget.activeCol, widget.rangeEndCol);
    final cMax = math.max(widget.activeCol, widget.rangeEndCol);
    final q = widget.searchQuery.trim().toLowerCase();

    var scrollColsWidth = 0.0;
    for (var ci = startCol; ci < cols; ci++) {
      scrollColsWidth += _colW(ci);
    }

    Widget buildCell(int ri, int ci) {
      final w = _colW(ci);
      final isActive = ri == widget.activeRow && ci == widget.activeCol;
      final inRange = ri >= rMin && ri <= rMax && ci >= cMin && ci <= cMax;
      final k = cellKey(ri, ci);
      final meta = sh.styles[k];
      final hasFormula = sh.formulas.containsKey(k);
      final rawVal = hasFormula ? ExcelFormulaEngine.evaluate(sh, ri, ci) : (ri < sh.rows.length && ci < sh.rows[ri].length ? sh.rows[ri][ci] : '');
      final disp = meta != null ? ExcelFormulaEngine.formatValue(rawVal, meta.numFmt) : rawVal;
      final isHit = q.isNotEmpty && disp.toLowerCase().contains(q);

      Color? bg = meta != null && meta.fillHex.isNotEmpty ? _parseHex(meta.fillHex) : null;
      if (bg == null && ri == 0) bg = cs.primary.withValues(alpha: 0.14);
      if (isHit) bg = Colors.amber.withValues(alpha: 0.42);
      if (inRange && !isActive) bg = cs.primary.withValues(alpha: 0.16);

      final fg = meta != null && meta.textHex.isNotEmpty ? _parseHex(meta.textHex) : cs.onSurface;
      final align = switch (meta?.align ?? 0) {
        1 => Alignment.centerRight,
        2 => Alignment.center,
        3 => Alignment.centerLeft,
        _ => (officeHasArabic(disp) ? Alignment.centerRight : Alignment.centerLeft),
      };
      final fontSz = ((meta?.fontSize ?? (ri == 0 ? 13.0 : 12.2)) * widget.zoom).clamp(3.5, 34.0).toDouble();

      return GestureDetector(
        onTap: () => widget.onCellTap?.call(ri, ci),
        onDoubleTap: () => widget.onCellDoubleTap?.call(ri, ci),
        child: Container(
          width: w,
          height: rowH,
          alignment: align,
          padding: EdgeInsets.symmetric(horizontal: hPad),
          decoration: BoxDecoration(
            color: bg,
            border: isActive
                ? Border.all(color: cs.primary, width: (2.2 * widget.zoom).clamp(1.0, 2.5).toDouble())
                : Border(
                    right: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.55), width: 0.5),
                    bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.55), width: 0.5),
                  ),
          ),
          child: Row(children: [
            if (hasFormula && widget.zoom >= 0.45)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Icon(Icons.functions, size: (11 * widget.zoom).clamp(6.0, 14.0).toDouble(), color: cs.primary.withValues(alpha: 0.7)),
              ),
            Expanded(
              child: Text(
                disp,
                maxLines: 1,
                overflow: TextOverflow.clip,
                textAlign: align == Alignment.center
                    ? TextAlign.center
                    : (align == Alignment.centerRight ? TextAlign.right : TextAlign.left),
                style: TextStyle(
                  color: fg,
                  fontSize: fontSz,
                  fontWeight: (ri == 0 || (meta?.bold ?? false)) ? FontWeight.w800 : FontWeight.w600,
                  fontStyle: (meta?.italic ?? false) ? FontStyle.italic : FontStyle.normal,
                ),
              ),
            ),
          ]),
        ),
      );
    }

    Widget buildRowContent(int ri, {required bool frozenOnly}) {
      if (frozenOnly) return buildCell(ri, 0);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [for (var ci = startCol; ci < cols; ci++) buildCell(ri, ci)],
      );
    }

    Widget buildGutterCell(int ri) {
      final isSel = ri >= rMin && ri <= rMax;
      return GestureDetector(
        onTap: () => widget.onRowHeaderTap?.call(ri),
        child: Container(
          width: gutterW,
          height: rowH,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSel ? cs.primaryContainer : cs.surfaceContainerHighest,
            border: Border(
              right: BorderSide(color: cs.outlineVariant, width: 0.8),
              bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6), width: 0.5),
            ),
          ),
          child: Text(
            '${ri + 1}',
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: (11.0 * widget.zoom).clamp(4.0, 18.0).toDouble(),
              color: isSel ? cs.primary : cs.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    Widget buildColHeaderCell(int ci) {
      final isSel = ci >= cMin && ci <= cMax;
      return GestureDetector(
        onTap: () => widget.onColHeaderTap?.call(ci),
        child: Container(
          width: _colW(ci),
          height: headerH,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSel ? cs.primaryContainer : cs.surfaceContainerHighest,
            border: Border(
              right: BorderSide(color: cs.outlineVariant, width: 0.6),
              bottom: BorderSide(color: cs.outlineVariant, width: 0.9),
            ),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              child: Text(
                officeColLetter(ci),
                overflow: TextOverflow.clip,
                style: TextStyle(
                  fontSize: (11.5 * widget.zoom).clamp(4.5, 19.0).toDouble(),
                  color: isSel ? cs.primary : cs.onSurface,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (widget.zoom >= 0.55) Icon(Icons.arrow_drop_down, size: 15, color: cs.onSurfaceVariant),
          ]),
        ),
      );
    }

    return Listener(
      onPointerDown: _onPtrDown,
      onPointerMove: _onPtrMove,
      onPointerUp: _onPtrUpOrCancel,
      onPointerCancel: _onPtrUpOrCancel,
      child: Directionality(
      textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Column(children: [
        if (widget.showColumnLetters)
          SizedBox(
            height: headerH,
            child: Row(children: [
              Container(
                width: gutterW,
                height: headerH,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  border: Border(
                    right: BorderSide(color: cs.outlineVariant, width: 0.9),
                    bottom: BorderSide(color: cs.outlineVariant, width: 1),
                  ),
                ),
                child: const Text('#', style: TextStyle(fontSize: 11)),
              ),
              if (freezeCol) buildColHeaderCell(0),
              Expanded(
                child: SingleChildScrollView(
                  controller: _hHeader,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: Row(children: [for (var ci = startCol; ci < cols; ci++) buildColHeaderCell(ci)]),
                ),
              ),
            ]),
          ),
        if (freezeTop)
          SizedBox(
            height: rowH,
            child: Row(children: [
              buildGutterCell(0),
              if (freezeCol) buildRowContent(0, frozenOnly: true),
              Expanded(
                child: SingleChildScrollView(
                  controller: _hFrozen,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: buildRowContent(0, frozenOnly: false),
                ),
              ),
            ]),
          ),
        Expanded(
          child: Row(children: [
            SizedBox(
              width: gutterW + (freezeCol ? _colW(0) : 0),
              child: NotificationListener<ScrollNotification>(
                onNotification: (_) => true,
                child: ListView.builder(
                  controller: _vCtrl,
                  itemExtent: rowH,
                  itemCount: bodyIndices.length,
                  itemBuilder: (_, idx) {
                    final ri = bodyIndices[idx];
                    return Row(children: [
                      buildGutterCell(ri),
                      if (freezeCol) buildRowContent(ri, frozenOnly: true),
                    ]);
                  },
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _hBody,
                scrollDirection: Axis.horizontal,
                physics: const ClampingScrollPhysics(),
                child: SizedBox(
                  width: math.max(100, scrollColsWidth),
                  child: _SyncedVerticalBody(
                    leader: _vCtrl,
                    rowHeight: rowH,
                    itemCount: bodyIndices.length,
                    rowBuilder: (idx) => buildRowContent(bodyIndices[idx], frozenOnly: false),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ]),
      ),
    );
  }
}

class _SyncedVerticalBody extends StatefulWidget {
  final ScrollController leader;
  final double rowHeight;
  final int itemCount;
  final Widget Function(int index) rowBuilder;

  const _SyncedVerticalBody({
    required this.leader,
    required this.rowHeight,
    required this.itemCount,
    required this.rowBuilder,
  });

  @override
  State<_SyncedVerticalBody> createState() => _SyncedVerticalBodyState();
}

class _SyncedVerticalBodyState extends State<_SyncedVerticalBody> {
  final _ctrl = ScrollController();
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    widget.leader.addListener(_onLeaderScroll);
    _ctrl.addListener(_onOwnScroll);
  }

  void _onLeaderScroll() {
    if (_syncing || !widget.leader.hasClients || !_ctrl.hasClients) return;
    _syncing = true;
    final target = widget.leader.offset.clamp(0.0, _ctrl.position.maxScrollExtent);
    if ((_ctrl.offset - target).abs() > 0.5) _ctrl.jumpTo(target);
    _syncing = false;
  }

  void _onOwnScroll() {
    if (_syncing || !widget.leader.hasClients || !_ctrl.hasClients) return;
    _syncing = true;
    final target = _ctrl.offset.clamp(0.0, widget.leader.position.maxScrollExtent);
    if ((widget.leader.offset - target).abs() > 0.5) widget.leader.jumpTo(target);
    _syncing = false;
  }

  @override
  void dispose() {
    widget.leader.removeListener(_onLeaderScroll);
    _ctrl.removeListener(_onOwnScroll);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _ctrl,
      interactive: true,
      thickness: 6,
      child: ListView.builder(
        controller: _ctrl,
        itemExtent: widget.rowHeight,
        itemCount: widget.itemCount,
        itemBuilder: (_, idx) => widget.rowBuilder(idx),
      ),
    );
  }
}

Future<Uint8List> _encodeSheetsIsolate(Map<String, dynamic> payload) async {
  final rawList = payload['sheets'] as List<dynamic>;
  final sheets = rawList.map((raw) {
    final m = raw as Map<String, dynamic>;
    final rows = [
      for (final r in (m['rows'] as List<dynamic>)) [for (final c in (r as List<dynamic>)) '$c'],
    ];
    final formulas = <int, String>{};
    (m['formulas'] as Map<dynamic, dynamic>).forEach((k, v) => formulas[k as int] = '$v');
    final styles = <int, RichCellMeta>{};
    (m['styles'] as Map<dynamic, dynamic>).forEach((k, v) {
      final sm = v as Map<dynamic, dynamic>;
      styles[k as int] = RichCellMeta(
        bold: sm['b'] == true,
        italic: sm['i'] == true,
        align: (sm['a'] as int?) ?? 0,
        textHex: '${sm['tc'] ?? ''}',
        fillHex: '${sm['fc'] ?? ''}',
        numFmt: '${sm['nf'] ?? 'general'}',
        fontSize: (sm['sz'] as num?)?.toDouble() ?? 12.5,
      );
    });
    final widths = <int, double>{};
    (m['widths'] as Map<dynamic, dynamic>).forEach((k, v) => widths[k as int] = (v as num).toDouble());
    return RichSheetData(
      name: '${m['name']}',
      rows: rows,
      formulas: formulas,
      styles: styles,
      colWidths: widths,
      freezeTopRow: m['ft'] == true,
      freezeFirstCol: m['fc'] == true,
      rtl: m['rtl'] as bool?,
    );
  }).toList();
  return buildRichXlsxBytes(sheets);
}

Map<String, dynamic> _serializeSheets(List<RichSheetData> sheets) => {
      'sheets': [
        for (final s in sheets)
          {
            'name': s.name,
            'rows': s.rows,
            'formulas': s.formulas,
            'styles': {
              for (final e in s.styles.entries)
                e.key: {
                  'b': e.value.bold,
                  'i': e.value.italic,
                  'a': e.value.align,
                  'tc': e.value.textHex,
                  'fc': e.value.fillHex,
                  'nf': e.value.numFmt,
                  'sz': e.value.fontSize,
                },
            },
            'widths': s.colWidths,
            'ft': s.freezeTopRow,
            'fc': s.freezeFirstCol,
            'rtl': s.rtl,
          },
      ],
    };

const _excelTextColors = ['000000', '1E88E5', 'D32F2F', '2E7D32', '6A1B9A', 'EF6C00', '455A64', 'FFFFFF'];
const _excelFillColors = ['', 'FFF59D', 'C8E6C9', 'BBDEFB', 'F8BBD0', 'FFE0B2', 'E2E8F0', '1E88E5'];

class ExcelSuiteScreen extends StatefulWidget {
  final String? initialPath;
  final String? initialDir;
  final List<RichSheetData>? initialSheets;
  final bool preferCsv;
  final bool startInEdit;
  final bool isLegacyFormat;

  const ExcelSuiteScreen({
    this.initialPath,
    this.initialDir,
    this.initialSheets,
    this.preferCsv = false,
    this.startInEdit = false,
    this.isLegacyFormat = false,
    super.key,
  });

  @override
  State<ExcelSuiteScreen> createState() => _ExcelSuiteScreenState();
}

class _ExcelSuiteScreenState extends State<ExcelSuiteScreen> {
  late List<RichSheetData> _sheets = [];
  int _activeIdx = 0;
  int _activeRow = 0;
  int _activeCol = 0;
  int _rangeEndRow = 0;
  int _rangeEndCol = 0;
  bool _loading = true;
  bool _editing = false;
  bool _dirty = false;
  bool _searching = false;
  bool _isLegacy = false;
  bool _truncated = false;
  int _ribbonTab = 0;
  double _zoom = 1.0;
  String? _savedPath;
  String _searchQuery = '';
  String _filterQuery = '';
  int? _filterCol;
  String? _error;

  final _searchCtrl = TextEditingController();
  final _fxCtrl = TextEditingController();
  final _vCtrl = ScrollController();
  final List<List<RichSheetData>> _undo = [];
  final List<List<RichSheetData>> _redo = [];
  Timer? _autoSaveTimer;

  RichSheetData get _sheet => _sheets[_activeIdx.clamp(0, _sheets.length - 1)];

  bool get _sheetRtl {
    final pref = AppState.excelDirectionMode.value;
    if (pref == 1) return true;
    if (pref == 2) return false;
    return _sheet.rtl ?? _sheet.rows.take(30).any((r) => r.any(officeHasArabic));
  }

  double get _minZoom => AppState.excelAllowOverviewZoom.value ? 0.15 : 0.50;

  void _fitAllColumns([double? availW]) {
    if (_sheets.isEmpty || !mounted) return;
    final w = availW ?? MediaQuery.sizeOf(context).width;
    final cols = math.max(1, _sheet.maxCols);
    var rawTotal = 46.0; // gutter
    for (var ci = 0; ci < cols; ci++) {
      rawTotal += (_sheet.colWidths[ci] ?? 108.0);
    }
    final target = ((w - 8.0) / math.max(1.0, rawTotal)).clamp(_minZoom, 1.50).toDouble();
    setState(() => _zoom = target);
  }

  void _fitWholeSheet([double? availW, double? availH]) {
    if (_sheets.isEmpty || !mounted) return;
    final size = MediaQuery.sizeOf(context);
    final w = availW ?? size.width;
    final h = availH ?? (size.height - (_editing ? 280.0 : 190.0)).clamp(200.0, size.height).toDouble();
    var lastRow = 0;
    var lastCol = 0;
    for (var r = 0; r < _sheet.rows.length; r++) {
      final row = _sheet.rows[r];
      for (var c = 0; c < row.length; c++) {
        if (row[c].trim().isNotEmpty || _sheet.formulas.containsKey(cellKey(r, c))) {
          if (r > lastRow) lastRow = r;
          if (c > lastCol) lastCol = c;
        }
      }
    }
    final usedCols = math.max(1, math.min(_sheet.maxCols, lastCol + 1));
    final usedRows = math.max(1, math.min(_sheet.rows.length, lastRow + 1));
    var rawW = 46.0;
    for (var ci = 0; ci < usedCols; ci++) {
      rawW += (_sheet.colWidths[ci] ?? 108.0);
    }
    final rawH = 30.0 + (usedRows * 38.0);
    final zW = (w - 8.0) / math.max(1.0, rawW);
    final zH = (h - 8.0) / math.max(1.0, rawH);
    final target = math.min(zW, zH).clamp(_minZoom, 1.50).toDouble();
    setState(() => _zoom = target);
    if (_vCtrl.hasClients) _vCtrl.jumpTo(0);
  }

  @override
  void initState() {
    super.initState();
    _savedPath = widget.initialPath;
    _isLegacy = widget.isLegacyFormat;
    _editing = widget.startInEdit || (widget.initialPath != null && AppState.officeOpenInEdit.value);
    if (widget.initialSheets != null && widget.initialSheets!.isNotEmpty) {
      _sheets = [for (final s in widget.initialSheets!) s.copy()];
      _loading = false;
      _syncFxBar();
      if (AppState.excelAutoFitOnOpen.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fitAllColumns();
        });
      }
    } else if (widget.initialPath != null) {
      _loadFromDisk(widget.initialPath!);
    } else {
      _sheets = [_blankSheet()];
      _loading = false;
      _syncFxBar();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pickTemplate();
      });
    }
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _searchCtrl.dispose();
    _fxCtrl.dispose();
    _vCtrl.dispose();
    super.dispose();
  }

  RichSheetData _blankSheet() => RichSheetData(
        name: tr('ورقة 1', 'Sheet 1'),
        rows: [
          [tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2'), tr('العمود 3', 'Col 3'), tr('العمود 4', 'Col 4')],
          for (var i = 0; i < 12; i++) ['', '', '', ''],
        ],
        freezeTopRow: true,
      );

  Future<void> _loadFromDisk(String path) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bundle = await compute(parseRichOfficeFile, {'path': path, 'tempMediaDir': Directory.systemTemp.path});
      if (!mounted) return;
      setState(() {
        _sheets = bundle.sheets.isNotEmpty ? bundle.sheets : [_blankSheet()];
        _activeIdx = 0;
        _isLegacy = bundle.isLegacyReadOnlyFormat;
        _truncated = bundle.truncated;
        _loading = false;
      });
      _syncFxBar();
      if (AppState.excelAutoFitOnOpen.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fitAllColumns();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _pickTemplate() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(tr('اختر قالب جدول Excel', 'Choose Excel template'), style: const TextStyle(fontSize: 16)),
          ),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.grid_on_rounded, color: Colors.blue), title: Text(tr('جدول فارغ', 'Blank sheet')), onTap: () => Navigator.pop(b, 'blank')),
          ListTile(leading: const Icon(Icons.account_balance_wallet_rounded, color: Colors.green), title: Text(tr('ميزانية ومصاريف (مع صيغة SUM)', 'Budget & Expenses (with SUM)')), onTap: () => Navigator.pop(b, 'budget')),
          ListTile(leading: const Icon(Icons.checklist_rounded, color: Colors.indigo), title: Text(tr('قائمة مهام ومتابعة', 'Tasks Tracker')), onTap: () => Navigator.pop(b, 'tasks')),
          ListTile(leading: const Icon(Icons.school_rounded, color: Colors.purple), title: Text(tr('حضور ودرجات الطلاب', 'Attendance & Grades')), onTap: () => Navigator.pop(b, 'grades')),
          ListTile(leading: const Icon(Icons.inventory_2_rounded, color: Colors.orange), title: Text(tr('مخزون وأسعار وإجمالي تلقائي', 'Inventory & Auto-Total')), onTap: () => Navigator.pop(b, 'inventory')),
        ]),
      ),
    );
    if (!mounted || choice == null || choice == 'blank') return;
    setState(() {
      switch (choice) {
        case 'budget':
          final sh = RichSheetData(
            name: tr('المصروفات', 'Expenses'),
            freezeTopRow: true,
            rows: [
              [tr('البند', 'Item'), tr('الفئة', 'Category'), tr('المبلغ', 'Amount'), tr('التاريخ', 'Date'), tr('ملاحظات', 'Notes')],
              [tr('إيجار', 'Rent'), tr('أساسي', 'Core'), '3000', '2026-12-01', ''],
              [tr('فواتير', 'Bills'), tr('أساسي', 'Core'), '450', '2026-12-05', ''],
              [tr('مشتريات', 'Groceries'), tr('يومي', 'Daily'), '1200', '2026-12-10', ''],
              ['', '', '', '', ''],
              [tr('الإجمالي', 'Total'), '', '', '', ''],
            ],
          );
          sh.formulas[cellKey(5, 2)] = 'SUM(C2:C5)';
          sh.styles[cellKey(5, 0)] = RichCellMeta(bold: true, fillHex: 'E2E8F0');
          sh.styles[cellKey(5, 2)] = RichCellMeta(bold: true, fillHex: 'C8E6C9', numFmt: 'currency');
          _sheets = [sh];
        case 'tasks':
          _sheets = [
            RichSheetData(name: tr('المهام', 'Tasks'), freezeTopRow: true, rows: [
              [tr('المهمة', 'Task'), tr('الأولوية', 'Priority'), tr('الحالة', 'Status'), tr('الموعد', 'Due Date')],
              [tr('مهمة تجريبية', 'Sample Task'), tr('عالية', 'High'), tr('قيد التنفيذ', 'In progress'), '2026-12-31'],
              ['', '', '', ''],
              ['', '', '', ''],
            ]),
          ];
        case 'grades':
          final sh = RichSheetData(name: tr('الدرجات', 'Grades'), freezeTopRow: true, rows: [
            [tr('الاسم', 'Name'), tr('الاختبار 1', 'Quiz 1'), tr('الاختبار 2', 'Quiz 2'), tr('النهائي', 'Final'), tr('المجموع', 'Total')],
            [tr('أحمد محمد', 'Ahmed'), '18', '19', '55', ''],
            [tr('سارة علي', 'Sara'), '20', '18', '58', ''],
            ['', '', '', '', ''],
            [tr('المتوسط', 'Average'), '', '', '', ''],
          ]);
          sh.formulas[cellKey(1, 4)] = 'SUM(B2:D2)';
          sh.formulas[cellKey(2, 4)] = 'SUM(B3:D3)';
          sh.formulas[cellKey(4, 4)] = 'AVERAGE(E2:E3)';
          sh.styles[cellKey(4, 0)] = RichCellMeta(bold: true, fillHex: 'BBDEFB');
          _sheets = [sh];
        default:
          final sh = RichSheetData(name: tr('المخزون', 'Inventory'), freezeTopRow: true, rows: [
            [tr('الصنف', 'Item'), tr('الكمية', 'Qty'), tr('السعر', 'Price'), tr('القيمة', 'Value')],
            [tr('منتج 1', 'Product 1'), '10', '50', ''],
            [tr('منتج 2', 'Product 2'), '5', '120', ''],
            [tr('الإجمالي', 'Total'), '', '', ''],
          ]);
          sh.formulas[cellKey(1, 3)] = 'B2*C2';
          sh.formulas[cellKey(2, 3)] = 'B3*C3';
          sh.formulas[cellKey(3, 3)] = 'SUM(D2:D3)';
          sh.styles[cellKey(3, 0)] = RichCellMeta(bold: true, fillHex: 'FFE0B2');
          sh.styles[cellKey(3, 3)] = RichCellMeta(bold: true, fillHex: 'C8E6C9', numFmt: 'currency');
          _sheets = [sh];
      }
      _activeIdx = 0;
    });
    _syncFxBar();
  }

  void _pushUndo() {
    if (_undo.length >= 25) _undo.removeAt(0);
    _undo.add([for (final s in _sheets) s.copy()]);
    _redo.clear();
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _redo.add([for (final s in _sheets) s.copy()]);
    setState(() {
      _sheets = _undo.removeLast();
      _activeIdx = _activeIdx.clamp(0, _sheets.length - 1);
      _dirty = true;
    });
    _syncFxBar();
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _undo.add([for (final s in _sheets) s.copy()]);
    setState(() {
      _sheets = _redo.removeLast();
      _activeIdx = _activeIdx.clamp(0, _sheets.length - 1);
      _dirty = true;
    });
    _syncFxBar();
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

  void _syncFxBar() {
    if (_sheets.isEmpty) return;
    final k = cellKey(_activeRow, _activeCol);
    final f = _sheet.formulas[k];
    if (f != null && f.isNotEmpty) {
      _fxCtrl.text = f.startsWith('=') ? f : '=$f';
    } else if (_activeRow < _sheet.rows.length && _activeCol < _sheet.rows[_activeRow].length) {
      _fxCtrl.text = _sheet.rows[_activeRow][_activeCol];
    } else {
      _fxCtrl.text = '';
    }
  }

  void _commitValue(int r, int c, String raw) {
    _pushUndo();
    _sheet.ensureSize(r + 1, c + 1);
    final k = cellKey(r, c);
    setState(() {
      if (raw.trim().startsWith('=')) {
        _sheet.formulas[k] = raw.trim().substring(1);
        _sheet.rows[r][c] = ExcelFormulaEngine.evaluate(_sheet, r, c);
      } else {
        _sheet.formulas.remove(k);
        _sheet.rows[r][c] = raw;
      }
      _markDirty();
    });
    _syncFxBar();
  }

  Future<void> _editCellDialog(int r, int c) async {
    _sheet.ensureSize(r + 1, c + 1);
    final k = cellKey(r, c);
    final curFormula = _sheet.formulas[k];
    final tc = TextEditingController(text: curFormula != null ? '=$curFormula' : _sheet.rows[r][c]);
    final action = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text('${officeColLetter(c)}${r + 1}${r == 0 ? ' • ${tr('رأس العمود', 'Header')}' : ''}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: tc,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(
              hintText: tr('قيمة أو معادلة مثل =SUM(B2:B10)', 'Value or formula e.g. =SUM(B2:B10)'),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => Navigator.pop(dc, 'ok'),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 4, children: [
            for (final s in ['=', 'SUM(', 'AVERAGE(', 'IF('])
              ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(s, style: const TextStyle(fontSize: 11)),
                onPressed: () {
                  tc.text = s == '=' ? '=${tc.text}' : '=$s';
                  tc.selection = TextSelection.collapsed(offset: tc.text.length);
                },
              ),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, 'clear'), child: Text(tr('مسح', 'Clear'))),
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          OutlinedButton(onPressed: () => Navigator.pop(dc, 'next'), child: Text(tr('التالي ←', 'Next'))),
          FilledButton(onPressed: () => Navigator.pop(dc, 'ok'), child: Text(t('ok'))),
        ],
      ),
    );
    final val = tc.text;
    tc.dispose();
    if (!mounted || action == null) return;
    _commitValue(r, c, action == 'clear' ? '' : val);
    if (action == 'next') {
      final nc = c + 1;
      if (nc < _sheet.maxCols) {
        setState(() {
          _activeCol = nc;
          _rangeEndCol = nc;
        });
        await _editCellDialog(r, nc);
      } else if (r + 1 < _sheet.rows.length) {
        setState(() {
          _activeRow = r + 1;
          _rangeEndRow = r + 1;
          _activeCol = 0;
          _rangeEndCol = 0;
        });
        await _editCellDialog(r + 1, 0);
      }
    }
  }

  void _mutateSelectedStyle(void Function(RichCellMeta m) mut) {
    _pushUndo();
    final rMin = math.min(_activeRow, _rangeEndRow);
    final rMax = math.max(_activeRow, _rangeEndRow);
    final cMin = math.min(_activeCol, _rangeEndCol);
    final cMax = math.max(_activeCol, _rangeEndCol);
    setState(() {
      for (var r = rMin; r <= rMax && r < _sheet.rows.length; r++) {
        for (var c = cMin; c <= cMax && c < _sheet.maxCols; c++) {
          final k = cellKey(r, c);
          final meta = (_sheet.styles[k] ?? RichCellMeta()).copy();
          mut(meta);
          if (meta.isDefault) {
            _sheet.styles.remove(k);
          } else {
            _sheet.styles[k] = meta;
          }
        }
      }
      _markDirty();
    });
  }

  List<int> _visibleRows() {
    if (_filterCol == null || _filterQuery.trim().isEmpty) {
      return List<int>.generate(_sheet.rows.length, (i) => i);
    }
    final q = _filterQuery.trim().toLowerCase();
    final c = _filterCol!;
    final out = <int>[0];
    for (var r = 1; r < _sheet.rows.length; r++) {
      if (c < _sheet.rows[r].length && _sheet.rows[r][c].toLowerCase().contains(q)) out.add(r);
    }
    return out;
  }

  Future<void> _jumpToCellDialog() async {
    final ref = await askText(context, tr('انتقال إلى خلية (مثال: D250)', 'Go to cell (e.g. D250)'), initial: '${officeColLetter(_activeCol)}${_activeRow + 1}');
    if (ref == null || !mounted) return;
    final m = RegExp(r'^([A-Za-z]+)(\d+)$').firstMatch(ref.trim());
    if (m == null) return;
    final c = officeColIndex(m.group(1)!).clamp(0, math.max(0, _sheet.maxCols - 1)).toInt();
    final r = (int.parse(m.group(2)!) - 1).clamp(0, math.max(0, _sheet.rows.length - 1)).toInt();
    setState(() {
      _activeRow = r;
      _rangeEndRow = r;
      _activeCol = c;
      _rangeEndCol = c;
    });
    _syncFxBar();
    if (_vCtrl.hasClients) {
      final rowH = (38.0 * _zoom).clamp(8.0, 84.0).toDouble();
      _vCtrl.animateTo((r * rowH).clamp(0.0, _vCtrl.position.maxScrollExtent), duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  void _sortByCol(int col, bool asc) {
    if (_sheet.rows.length <= 2) return;
    _pushUndo();
    setState(() {
      final header = _sheet.rows.first;
      final data = _sheet.rows.skip(1).toList();
      data.sort((a, b) {
        final sa = col < a.length ? a[col].trim() : '';
        final sb = col < b.length ? b[col].trim() : '';
        final na = double.tryParse(sa.replaceAll(',', ''));
        final nb = double.tryParse(sb.replaceAll(',', ''));
        final cmp = (na != null && nb != null) ? na.compareTo(nb) : sa.toLowerCase().compareTo(sb.toLowerCase());
        return asc ? cmp : -cmp;
      });
      _sheet.rows = [header, ...data];
      _sheet.formulas.clear();
      _markDirty();
    });
  }

  void _insertTotalRow() {
    _pushUndo();
    final cols = _sheet.maxCols;
    final rIdx = _sheet.rows.length;
    final newRow = List<String>.filled(cols, '');
    newRow[0] = tr('الإجمالي', 'Total');
    setState(() {
      _sheet.rows.add(newRow);
      for (var ci = 1; ci < cols; ci++) {
        final hasNum = _sheet.rows.skip(1).take(rIdx - 1).any((r) => ci < r.length && double.tryParse(r[ci].replaceAll(',', '').trim()) != null);
        if (hasNum) {
          final colL = officeColLetter(ci);
          _sheet.formulas[cellKey(rIdx, ci)] = 'SUM(${colL}2:$colL$rIdx)';
          _sheet.styles[cellKey(rIdx, ci)] = RichCellMeta(bold: true, fillHex: 'C8E6C9');
        }
      }
      _sheet.styles[cellKey(rIdx, 0)] = RichCellMeta(bold: true, fillHex: 'E2E8F0');
      _markDirty();
    });
  }

  Future<void> _columnMenu(int c) async {
    final hdr = _sheet.rows.isNotEmpty && c < _sheet.rows.first.length ? _sheet.rows.first[c] : officeColLetter(c);
    final act = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.view_column_rounded, color: Colors.blue), title: Text('${tr('العمود', 'Column')} ${officeColLetter(c)} — $hdr')),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.filter_alt_outlined), title: Text(tr('تصفية هذا العمود (AutoFilter)', 'Filter column')), onTap: () => Navigator.pop(b, 'filter')),
          ListTile(leading: const Icon(Icons.arrow_upward), title: Text(tr('فرز تصاعدي (A→Z)', 'Sort ascending')), onTap: () => Navigator.pop(b, 'sort_asc')),
          ListTile(leading: const Icon(Icons.arrow_downward), title: Text(tr('فرز تنازلي (Z→A)', 'Sort descending')), onTap: () => Navigator.pop(b, 'sort_desc')),
          ListTile(leading: const Icon(Icons.functions_rounded), title: Text(tr('إدراج صف الإجمالي SUM', 'Insert SUM Total row')), onTap: () => Navigator.pop(b, 'total')),
          ListTile(leading: const Icon(Icons.add_box_outlined), title: Text(tr('إدراج عمود بعده', 'Insert column after')), onTap: () => Navigator.pop(b, 'ins')),
          if (_sheet.maxCols > 1)
            ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red), title: Text(tr('حذف العمود', 'Delete column'), style: const TextStyle(color: Colors.red)), onTap: () => Navigator.pop(b, 'del')),
        ]),
      ),
    );
    if (!mounted || act == null) return;
    switch (act) {
      case 'filter':
        final q = await askText(context, tr('تصفية العمود ${officeColLetter(c)} بنص يحتوي:', 'Filter col ${officeColLetter(c)} contains:'), initial: _filterCol == c ? _filterQuery : '');
        if (q != null && mounted) {
          setState(() {
            if (q.trim().isEmpty) {
              _filterCol = null;
              _filterQuery = '';
            } else {
              _filterCol = c;
              _filterQuery = q;
            }
          });
        }
      case 'sort_asc':
        _sortByCol(c, true);
      case 'sort_desc':
        _sortByCol(c, false);
      case 'total':
        _insertTotalRow();
      case 'ins':
        _pushUndo();
        setState(() {
          for (var r = 0; r < _sheet.rows.length; r++) {
            _sheet.rows[r].insert(math.min(c + 1, _sheet.rows[r].length), r == 0 ? tr('عمود جديد', 'New Col') : '');
          }
          _markDirty();
        });
      case 'del':
        _pushUndo();
        setState(() {
          for (final r in _sheet.rows) {
            if (c < r.length) r.removeAt(c);
          }
          _markDirty();
        });
    }
  }

  Future<void> _sheetTabMenu(int idx) async {
    final s = _sheets[idx];
    final act = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.tab_rounded, color: Colors.green), title: Text(s.name)),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.edit), title: Text(tr('إعادة تسمية الورقة', 'Rename sheet')), onTap: () => Navigator.pop(b, 'rename')),
          ListTile(leading: const Icon(Icons.copy), title: Text(tr('تكرار الورقة', 'Duplicate sheet')), onTap: () => Navigator.pop(b, 'dup')),
          ListTile(leading: const Icon(Icons.format_textdirection_r_to_l), title: Text(tr('تبديل اتجاه RTL / LTR', 'Toggle RTL / LTR')), onTap: () => Navigator.pop(b, 'rtl')),
          if (_sheets.length > 1)
            ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red), title: Text(tr('حذف الورقة', 'Delete sheet'), style: const TextStyle(color: Colors.red)), onTap: () => Navigator.pop(b, 'del')),
        ]),
      ),
    );
    if (!mounted || act == null) return;
    switch (act) {
      case 'rename':
        final n = await askText(context, tr('اسم الورقة', 'Sheet name'), initial: s.name);
        if (n != null && n.trim().isNotEmpty && mounted) {
          setState(() {
            s.name = n.trim();
            _markDirty();
          });
        }
      case 'dup':
        _pushUndo();
        final cp = s.copy()..name = '${s.name} (2)';
        setState(() {
          _sheets.insert(idx + 1, cp);
          _activeIdx = idx + 1;
          _markDirty();
        });
      case 'rtl':
        setState(() {
          s.rtl = !(s.rtl ?? _sheetRtl);
          _markDirty();
        });
      case 'del':
        _pushUndo();
        setState(() {
          _sheets.removeAt(idx);
          _activeIdx = _activeIdx.clamp(0, _sheets.length - 1);
          _markDirty();
        });
    }
  }

  Future<void> _save({required bool saveAs, bool silent = false}) async {
    final asCopy = saveAs ||
        _savedPath == null ||
        _isLegacy ||
        isExternalTempPath(_savedPath!) ||
        volumeForPath(_savedPath!).readOnly;
    String targetPath;
    bool overwrite = true;
    if (asCopy) {
      if (silent) return;
      final exts = widget.preferCsv ? const ['csv', 'xlsx'] : const ['xlsx', 'csv'];
      final baseName = _savedPath != null
          ? '${p.basenameWithoutExtension(_savedPath!)}.${exts.first}'
          : 'Spreadsheet_${DateTime.now().millisecondsSinceEpoch % 100000}.${exts.first}';
      final choice = await pickSaveLocationDialog(
        context,
        initialFileName: baseName,
        initialDir: _savedPath != null && !isExternalTempPath(_savedPath!) ? p.dirname(_savedPath!) : widget.initialDir,
        allowedExtensions: exts,
        title: tr('حفظ جدول Excel واختيار المكان', 'Save spreadsheet & choose folder'),
      );
      if (choice == null || !mounted) return;
      targetPath = choice.path;
      overwrite = choice.overwrite;
    } else {
      targetPath = _savedPath!;
    }

    final isCsv = p.extension(targetPath).toLowerCase() == '.csv' || p.extension(targetPath).toLowerCase() == '.tsv';
    Future<SafeSaveResult> doWrite() async {
      final bytes = isCsv
          ? Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(buildCsvString(_sheet.rows))])
          : await compute(_encodeSheetsIsolate, _serializeSheets(_sheets));
      final tmp = '$targetPath.va_xlsx_${DateTime.now().microsecondsSinceEpoch}.tmp';
      await File(tmp).writeAsBytes(bytes, flush: true);
      return atomicReplaceFile(stagedTmpPath: tmp, targetPath: targetPath, overwrite: overwrite);
    }

    final res = silent
        ? await doWrite()
        : await busy<SafeSaveResult>(context, (st) async {
            st(tr('جاري حفظ الجدول...', 'Saving Excel...'));
            return doWrite();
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

  Future<void> _exportPdf() async {
    final csv = buildCsvString(_sheet.rows.take(500).toList());
    final tmpPath = p.join(Directory.systemTemp.path, 'va_xls_${DateTime.now().microsecondsSinceEpoch}.csv');
    await File(tmpPath).writeAsString(csv, flush: true);
    if (!mounted) return;
    await convertAnyFileToPdfDialog(context, initialPath: tmpPath);
  }

  String _selectionSummary() {
    final rMin = math.min(_activeRow, _rangeEndRow);
    final rMax = math.max(_activeRow, _rangeEndRow);
    final cMin = math.min(_activeCol, _rangeEndCol);
    final cMax = math.max(_activeCol, _rangeEndCol);
    final nums = <double>[];
    var count = 0;
    for (var r = rMin; r <= rMax && r < _sheet.rows.length; r++) {
      for (var c = cMin; c <= cMax && c < _sheet.rows[r].length; c++) {
        final v = ExcelFormulaEngine.evaluate(_sheet, r, c).trim();
        if (v.isNotEmpty) count++;
        final n = double.tryParse(v.replaceAll(',', ''));
        if (n != null && n.isFinite) nums.add(n);
      }
    }
    if (nums.isEmpty) {
      return '${tr('الصفوف', 'Rows')}: ${_sheet.rows.length} • ${tr('الخلايا الممتلئة', 'Filled')}: $count';
    }
    final sum = nums.fold<double>(0, (a, b) => a + b);
    final avg = sum / nums.length;
    final mn = nums.reduce(math.min);
    final mx = nums.reduce(math.max);
    return '${tr('العدد', 'Count')}: ${nums.length}  •  ${tr('المجموع', 'Sum')}: ${sum.toStringAsFixed(2)}  •  ${tr('المتوسط', 'Avg')}: ${avg.toStringAsFixed(2)}  •  ${tr('الأدنى', 'Min')}: ${mn.toStringAsFixed(1)}  •  ${tr('الأعلى', 'Max')}: ${mx.toStringAsFixed(1)}';
  }

  Widget _buildRibbon(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final curMeta = _sheet.styles[cellKey(_activeRow, _activeCol)] ?? RichCellMeta();
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Row(children: [
            for (final tb in [(0, tr('الرئيسي', 'Home')), (1, tr('الصيغ', 'Formulas')), (2, tr('البيانات والعرض', 'Data & View'))])
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(tb.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: _ribbonTab == tb.$1,
                  onSelected: (_) => setState(() => _ribbonTab = tb.$1),
                ),
              ),
          ]),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          child: Row(children: [
            if (_ribbonTab == 0) ...[
              IconButton.filledTonal(isSelected: curMeta.bold, tooltip: tr('عريض', 'Bold'), icon: const Icon(Icons.format_bold, size: 19), onPressed: () => _mutateSelectedStyle((m) => m.bold = !curMeta.bold)),
              IconButton.filledTonal(isSelected: curMeta.italic, tooltip: tr('مائل', 'Italic'), icon: const Icon(Icons.format_italic, size: 19), onPressed: () => _mutateSelectedStyle((m) => m.italic = !curMeta.italic)),
              const SizedBox(width: 4),
              IconButton(tooltip: tr('محاذاة يمين', 'Align Right'), icon: const Icon(Icons.format_align_right, size: 19), onPressed: () => _mutateSelectedStyle((m) => m.align = 1)),
              IconButton(tooltip: tr('توسيط', 'Center'), icon: const Icon(Icons.format_align_center, size: 19), onPressed: () => _mutateSelectedStyle((m) => m.align = 2)),
              IconButton(tooltip: tr('محاذاة يسار', 'Align Left'), icon: const Icon(Icons.format_align_left, size: 19), onPressed: () => _mutateSelectedStyle((m) => m.align = 3)),
              const VerticalDivider(width: 12),
              for (final hx in _excelTextColors)
                GestureDetector(
                  onTap: () => _mutateSelectedStyle((m) => m.textHex = hx),
                  child: Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: Color(int.parse('FF$hx', radix: 16)),
                      shape: BoxShape.circle,
                      border: Border.all(color: curMeta.textHex == hx ? cs.primary : Colors.grey, width: curMeta.textHex == hx ? 2.4 : 1),
                    ),
                  ),
                ),
              const VerticalDivider(width: 12),
              const Icon(Icons.format_color_fill_rounded, size: 17),
              for (final hx in _excelFillColors)
                GestureDetector(
                  onTap: () => _mutateSelectedStyle((m) => m.fillHex = hx),
                  child: Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: hx.isEmpty ? Colors.white : Color(int.parse('FF$hx', radix: 16)),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: curMeta.fillHex == hx ? cs.primary : Colors.grey, width: curMeta.fillHex == hx ? 2.2 : 1),
                    ),
                    child: hx.isEmpty ? const Icon(Icons.close, size: 13, color: Colors.red) : null,
                  ),
                ),
              const VerticalDivider(width: 12),
              PopupMenuButton<String>(
                tooltip: tr('تنسيق الأرقام', 'Number format'),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.numbers_rounded, size: 15),
                  label: Text(curMeta.numFmt, style: const TextStyle(fontSize: 11)),
                ),
                onSelected: (nf) => _mutateSelectedStyle((m) => m.numFmt = nf),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'general', child: Text(tr('عام (General)', 'General'))),
                  PopupMenuItem(value: 'decimal', child: Text(tr('رقمي (1,234.50)', 'Decimal (1,234.50)'))),
                  PopupMenuItem(value: 'currency', child: Text(tr('عملة (ج.م)', 'Currency'))),
                  PopupMenuItem(value: 'percent', child: Text(tr('نسبة مئوية (%)', 'Percent (%)'))),
                  PopupMenuItem(value: 'date', child: Text(tr('تاريخ (YYYY-MM-DD)', 'Date'))),
                ],
              ),
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(Icons.add, size: 15),
                label: Text(tr('صف', 'Row'), style: const TextStyle(fontSize: 11.5)),
                onPressed: () {
                  _pushUndo();
                  setState(() {
                    _sheet.rows.add(List.filled(_sheet.maxCols, ''));
                    _markDirty();
                  });
                },
              ),
              const SizedBox(width: 4),
              ActionChip(
                avatar: const Icon(Icons.view_column_rounded, size: 15),
                label: Text(tr('عمود', 'Col'), style: const TextStyle(fontSize: 11.5)),
                onPressed: () {
                  _pushUndo();
                  setState(() {
                    for (var r = 0; r < _sheet.rows.length; r++) {
                      _sheet.rows[r].add(r == 0 ? '${tr('عمود', 'Col')} ${_sheet.maxCols}' : '');
                    }
                    _markDirty();
                  });
                },
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: tr('تضييق العمود', 'Narrow col'),
                icon: const Icon(Icons.unfold_less_rounded, size: 18),
                onPressed: () => setState(() {
                  _sheet.colWidths[_activeCol] = ((_sheet.colWidths[_activeCol] ?? 108) - 20).clamp(60, 300);
                  _markDirty();
                }),
              ),
              IconButton(
                tooltip: tr('توسيع العمود', 'Widen col'),
                icon: const Icon(Icons.unfold_more_rounded, size: 18),
                onPressed: () => setState(() {
                  _sheet.colWidths[_activeCol] = ((_sheet.colWidths[_activeCol] ?? 108) + 20).clamp(60, 300);
                  _markDirty();
                }),
              ),
            ] else if (_ribbonTab == 1) ...[
              for (final fn in [('Σ SUM', '=SUM('), ('AVG', '=AVERAGE('), ('MAX', '=MAX('), ('MIN', '=MIN('), ('COUNT', '=COUNT('), ('IF', '=IF('), ('TODAY', '=TODAY()')])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    avatar: const Icon(Icons.functions_rounded, size: 15),
                    label: Text(fn.$1, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () {
                      _fxCtrl.text = fn.$2;
                      _fxCtrl.selection = TextSelection.collapsed(offset: _fxCtrl.text.length);
                      if (fn.$2.endsWith('()')) _commitValue(_activeRow, _activeCol, fn.$2);
                    },
                  ),
                ),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.calculate_rounded, size: 16),
                label: Text(tr('صف الإجمالي التلقائي', 'Auto Total row'), style: const TextStyle(fontSize: 11.5)),
                onPressed: _insertTotalRow,
              ),
            ] else ...[
              ActionChip(avatar: const Icon(Icons.arrow_upward, size: 15), label: Text(tr('فرز A→Z', 'Sort A→Z'), style: const TextStyle(fontSize: 11.5)), onPressed: () => _sortByCol(_activeCol, true)),
              const SizedBox(width: 4),
              ActionChip(avatar: const Icon(Icons.arrow_downward, size: 15), label: Text(tr('فرز Z→A', 'Sort Z→A'), style: const TextStyle(fontSize: 11.5)), onPressed: () => _sortByCol(_activeCol, false)),
              const SizedBox(width: 4),
              FilterChip(
                label: Text(tr('تجميد الصف 1', 'Freeze Row 1'), style: const TextStyle(fontSize: 11.5)),
                selected: _sheet.freezeTopRow,
                onSelected: (v) => setState(() {
                  _sheet.freezeTopRow = v;
                  _markDirty();
                }),
              ),
              const SizedBox(width: 4),
              FilterChip(
                label: Text(tr('تجميد العمود A', 'Freeze Col A'), style: const TextStyle(fontSize: 11.5)),
                selected: _sheet.freezeFirstCol,
                onSelected: (v) => setState(() {
                  _sheet.freezeFirstCol = v;
                  _markDirty();
                }),
              ),
              const SizedBox(width: 4),
              ActionChip(
                avatar: const Icon(Icons.format_textdirection_r_to_l, size: 15),
                label: Text(_sheetRtl ? 'RTL' : 'LTR', style: const TextStyle(fontSize: 11.5)),
                onPressed: () => setState(() {
                  _sheet.rtl = !_sheetRtl;
                  _markDirty();
                }),
              ),
              if (_filterCol != null) ...[
                const SizedBox(width: 4),
                ActionChip(
                  avatar: const Icon(Icons.filter_alt_off, size: 15, color: Colors.red),
                  label: Text(tr('إلغاء التصفية', 'Clear filter'), style: const TextStyle(fontSize: 11.5)),
                  onPressed: () => setState(() {
                    _filterCol = null;
                    _filterQuery = '';
                  }),
                ),
              ],
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.fit_screen_rounded, size: 15),
                label: Text(tr('الجدول ككل', 'Whole sheet'), style: const TextStyle(fontSize: 11.5)),
                onPressed: _fitWholeSheet,
              ),
              const SizedBox(width: 4),
              ActionChip(
                avatar: const Icon(Icons.swap_horiz_rounded, size: 15),
                label: Text(tr('كل الأعمدة', 'Fit columns'), style: const TextStyle(fontSize: 11.5)),
                onPressed: _fitAllColumns,
              ),
              const SizedBox(width: 6),
              for (final preset in [0.25, 0.50, 0.75, 1.0, 1.50])
                if (preset >= _minZoom)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${(preset * 100).round()}%', style: const TextStyle(fontSize: 10.5)),
                      selected: (_zoom - preset).abs() < 0.03,
                      onSelected: (_) => setState(() => _zoom = preset),
                    ),
                  ),
              const Icon(Icons.zoom_out, size: 16),
              SizedBox(
                width: 120,
                child: Slider(
                  min: _minZoom,
                  max: 2.50,
                  value: _zoom.clamp(_minZoom, 2.50).toDouble(),
                  onChanged: (v) => setState(() => _zoom = v),
                ),
              ),
              Text('${(_zoom * 100).round()}%', style: const TextStyle(fontSize: 11)),
              const Icon(Icons.zoom_in, size: 16),
            ],
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final visible = _loading ? const <int>[] : _visibleRows();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF107C41).withValues(alpha: 0.14),
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                onChanged: (v) => setState(() => _searchQuery = v),
              )
            : Text(
                '${_savedPath != null ? p.basename(_savedPath!) : tr('جدول Excel جديد', 'New Excel')}${_dirty ? ' •' : ''}',
                overflow: TextOverflow.ellipsis,
              ),
        leading: _searching
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() {
                  _searching = false;
                  _searchQuery = '';
                  _searchCtrl.clear();
                }),
              )
            : null,
        actions: [
          if (_editing && _undo.isNotEmpty) IconButton(tooltip: tr('تراجع', 'Undo'), icon: const Icon(Icons.undo_rounded), onPressed: _doUndo),
          if (_editing && _redo.isNotEmpty) IconButton(tooltip: tr('إعادة', 'Redo'), icon: const Icon(Icons.redo_rounded), onPressed: _doRedo),
          if (!_loading && _error == null)
            IconButton(
              tooltip: tr('تصغير لعرض كل الجدول', 'Fit whole sheet'),
              icon: const Icon(Icons.fit_screen_rounded),
              onPressed: _fitWholeSheet,
            ),
          if (!_loading && _error == null)
            IconButton(
              tooltip: tr('احتواء كل الأعمدة', 'Fit all columns'),
              icon: const Icon(Icons.swap_horiz_rounded),
              onPressed: _fitAllColumns,
            ),
          IconButton(
            tooltip: _editing ? tr('وضع القراءة', 'View mode') : tr('تعديل (شريط Excel)', 'Edit ribbon'),
            icon: Icon(_editing ? Icons.visibility_rounded : Icons.edit_rounded),
            onPressed: () => setState(() => _editing = !_editing),
          ),
          IconButton(tooltip: t('search'), icon: const Icon(Icons.search), onPressed: () => setState(() => _searching = !_searching)),
          IconButton(tooltip: tr('تصدير PDF', 'Export PDF'), icon: const Icon(Icons.picture_as_pdf_rounded), onPressed: _exportPdf),
          IconButton(tooltip: tr('حفظ باسم في...', 'Save as...'), icon: const Icon(Icons.save_as_rounded), onPressed: () => _save(saveAs: true)),
          if (_editing) IconButton(tooltip: tr('حفظ', 'Save'), icon: const Icon(Icons.save_rounded, color: Color(0xFF107C41)), onPressed: () => _save(saveAs: false)),
          if (_savedPath != null)
            ViewerEssentialsPopupMenu(
              filePath: _savedPath!,
              onSavedCopy: (np) => setState(() => _savedPath = np),
              onRenamed: (np) => setState(() => _savedPath = np),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('$_error', textAlign: TextAlign.center)))
              : Column(children: [
                  if (_savedPath != null)
                    IncomingExternalFileBanner(filePath: _savedPath!, onSaved: (np) => setState(() => _savedPath = np)),
                  if (_isLegacy || _truncated)
                    Container(
                      width: double.infinity,
                      color: Colors.amber.withValues(alpha: 0.2),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      child: Row(children: [
                        const Icon(Icons.info_outline, size: 17, color: Colors.amber),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _isLegacy
                                ? tr('تنسيق قديم (.xls): اضغط "حفظ باسم" لتحويله إلى .xlsx قابل للتعديل الكامل.', 'Legacy .xls: Save As to upgrade to full .xlsx.')
                                : tr('ملف ضخم: تم تحميل أول 100,000 صف لضمان سرعة فائقة.', 'Huge file: loaded first 100,000 rows for peak speed.'),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ]),
                    ),
                  if (_editing) _buildRibbon(context),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: cs.surface, border: Border(bottom: BorderSide(color: cs.outlineVariant))),
                    child: Row(children: [
                      InkWell(
                        onTap: _jumpToCellDialog,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(8)),
                          child: Text('${officeColLetter(_activeCol)}${_activeRow + 1}', style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: FontWeight.w900)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text('fx', style: TextStyle(fontStyle: FontStyle.italic, color: Color(0xFF107C41), fontSize: 14)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _fxCtrl,
                          readOnly: !_editing,
                          style: const TextStyle(fontSize: 12.5),
                          decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                          onSubmitted: (v) {
                            if (_editing) _commitValue(_activeRow, _activeCol, v);
                          },
                        ),
                      ),
                      if (_editing)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.check_circle, color: Color(0xFF107C41), size: 20),
                          onPressed: () => _commitValue(_activeRow, _activeCol, _fxCtrl.text),
                        )
                      else
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: tr('نسخ الخلية', 'Copy cell'),
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _fxCtrl.text));
                            notifyCmd(context, tr('تم نسخ الخلية', 'Cell copied'), icon: Icons.copy);
                          },
                        ),
                    ]),
                  ),
                  Expanded(
                    child: VirtualSpreadsheetViewport(
                      sheet: _sheet,
                      visibleRowIndices: visible,
                      activeRow: _activeRow,
                      activeCol: _activeCol,
                      rangeEndRow: _rangeEndRow,
                      rangeEndCol: _rangeEndCol,
                      zoom: _zoom,
                      searchQuery: _searchQuery,
                      rtl: _sheetRtl,
                      verticalController: _vCtrl,
                      onZoomChanged: (z) => setState(() => _zoom = z),
                      onCellTap: (r, c) {
                        setState(() {
                          _activeRow = r;
                          _activeCol = c;
                          _rangeEndRow = r;
                          _rangeEndCol = c;
                        });
                        _syncFxBar();
                      },
                      onCellDoubleTap: (r, c) {
                        setState(() {
                          _activeRow = r;
                          _activeCol = c;
                          _rangeEndRow = r;
                          _rangeEndCol = c;
                        });
                        if (_editing) {
                          _editCellDialog(r, c);
                        } else {
                          Clipboard.setData(ClipboardData(text: ExcelFormulaEngine.evaluate(_sheet, r, c)));
                          notifyCmd(context, tr('تم نسخ قيمة الخلية', 'Copied cell value'), icon: Icons.copy);
                        }
                      },
                      onColHeaderTap: (c) {
                        setState(() {
                          _activeCol = c;
                          _rangeEndCol = c;
                          _activeRow = 0;
                          _rangeEndRow = math.max(0, _sheet.rows.length - 1);
                        });
                        if (_editing) _columnMenu(c);
                      },
                      onRowHeaderTap: (r) {
                        setState(() {
                          _activeRow = r;
                          _rangeEndRow = r;
                          _activeCol = 0;
                          _rangeEndCol = math.max(0, _sheet.maxCols - 1);
                        });
                        _syncFxBar();
                      },
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    color: const Color(0xFF107C41).withValues(alpha: 0.1),
                    child: Row(children: [
                      Expanded(
                        child: Text(_selectionSummary(), textAlign: TextAlign.start, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Color(0xFF0A5A2F))),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: _fitAllColumns,
                        child: Text('${(_zoom * 100).round()}% ▾', style: const TextStyle(fontSize: 10.5, color: Color(0xFF0A5A2F), fontWeight: FontWeight.w800)),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                        tooltip: tr('تصغير', 'Zoom out'),
                        icon: const Icon(Icons.remove_circle_outline, size: 16, color: Color(0xFF0A5A2F)),
                        onPressed: () => setState(() => _zoom = (_zoom - 0.15).clamp(_minZoom, 2.50).toDouble()),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                        tooltip: tr('تكبير', 'Zoom in'),
                        icon: const Icon(Icons.add_circle_outline, size: 16, color: Color(0xFF0A5A2F)),
                        onPressed: () => setState(() => _zoom = (_zoom + 0.15).clamp(_minZoom, 2.50).toDouble()),
                      ),
                    ]),
                  ),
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
                              child: GestureDetector(
                                onLongPress: () => _sheetTabMenu(i),
                                child: ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(_sheets[i].name, style: const TextStyle(fontSize: 12)),
                                  selected: sel,
                                  onSelected: (_) {
                                    if (sel && _editing) {
                                      _sheetTabMenu(i);
                                    } else {
                                      setState(() {
                                        _activeIdx = i;
                                        _activeRow = 0;
                                        _activeCol = 0;
                                        _rangeEndRow = 0;
                                        _rangeEndCol = 0;
                                        _filterCol = null;
                                        _filterQuery = '';
                                      });
                                      _syncFxBar();
                                    }
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (_editing)
                        IconButton(
                          tooltip: tr('إضافة ورقة عمل', 'Add sheet'),
                          icon: const Icon(Icons.add_box_outlined),
                          onPressed: () async {
                            final n = await askText(context, tr('اسم الورقة الجديدة', 'New sheet name'), initial: '${tr('ورقة', 'Sheet')} ${_sheets.length + 1}');
                            if (n != null && n.trim().isNotEmpty && mounted) {
                              _pushUndo();
                              setState(() {
                                _sheets.add(RichSheetData(name: n.trim(), rows: [
                                  [tr('العمود 1', 'Col 1'), tr('العمود 2', 'Col 2'), tr('العمود 3', 'Col 3')],
                                  for (var k = 0; k < 6; k++) ['', '', ''],
                                ]));
                                _activeIdx = _sheets.length - 1;
                                _markDirty();
                              });
                            }
                          },
                        ),
                    ]),
                  ),
                ]),
    );
  }
}
