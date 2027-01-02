import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';
import 'package:photo_view/photo_view.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'core.dart';
import 'excel_suite.dart';
import 'image_convert.dart';
import 'office_studio.dart';
import 'other_viewers.dart';
import 'pdf_convert.dart';
import 'pdf_editor.dart';
import 'pdf_ocr_scanner.dart';
import 'pdf_pro_tools.dart';
import 'pdf_tabs_session.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'stylus_support.dart';
import 'tool_thumbs.dart';
import 'tts_helper.dart';
import 'universal_save.dart';
import 'word_ppt_suite.dart';

void openFile(
  BuildContext c,
  FInfo f, {
  List<FInfo>? siblings,
  bool forceViewOnly = false,
  bool startInEditMode = false,
  String? initialAction,
}) {
  AppState.addRecent(f.path);
  Widget w;
  switch (f.type) {
    case FType.pdf:
      PdfTabsSession.openOrActivate(f.path);
      w = PdfWorkspaceScreen(
        initialFile: f,
        forceViewOnly: forceViewOnly,
        startInEditMode: startInEditMode,
        initialAction: initialAction,
      );
    case FType.image:
      final imgs = (siblings ?? [f]).where((x) => x.type == FType.image).toList();
      w = ImageScreen(imgs, imgs.indexWhere((x) => x.path == f.path).clamp(0, 9999));
    case FType.video:
      final vids = (siblings ?? [f]).where((x) => x.type == FType.video).toList();
      w = MediaViewerScreen(f, isVideo: true, siblings: vids.isEmpty ? [f] : vids);
    case FType.audio:
      final auds = (siblings ?? [f]).where((x) => x.type == FType.audio).toList();
      w = MediaViewerScreen(f, isVideo: false, siblings: auds.isEmpty ? [f] : auds);
    case FType.office:
      final ext = p.extension(f.path).toLowerCase();
      if (ext == '.xlsx' || ext == '.xls' || ext == '.xltx' || ext == '.ods' || ext == '.tsv') {
        w = ExcelSuiteScreen(initialPath: f.path, startInEdit: startInEditMode);
      } else if (ext == '.pptx' || ext == '.ppt' || ext == '.potx' || ext == '.odp') {
        w = PowerPointSuiteScreen(initialPath: f.path, startInEdit: startInEditMode);
      } else {
        w = WordSuiteScreen(initialPath: f.path, startInEdit: startInEditMode);
      }
    case FType.code:
      w = CodeViewerScreen(f, forceViewOnly: forceViewOnly);
    case FType.archive:
      w = ArchiveViewerScreen(f);
    case FType.book:
      w = EpubViewerScreen(f);
    case FType.apk:
      w = ApkViewerScreen(f);
    case FType.other:
      w = UniversalFileViewerScreen(f, forceViewOnly: forceViewOnly);
  }
  Navigator.push(c, MaterialPageRoute(builder: (_) => w));
}

void shareFile(String path) =>
    SharePlus.instance.share(ShareParams(files: [XFile(path)]));

class _PageAnnPainter extends CustomPainter {
  final List<AnnItem> items;
  final int? selectedId;
  final VoidCallback? onAsyncAssetLoaded;
  _PageAnnPainter(this.items, this.selectedId, {this.onAsyncAssetLoaded});

  @override
  void paint(Canvas canvas, Size size) {
    paintAnnotations(
      canvas,
      size,
      items,
      selectedId: selectedId,
      onAsyncAssetLoaded: onAsyncAssetLoaded,
    );
  }

  @override
  bool shouldRepaint(covariant _PageAnnPainter o) => true;
}

class PdfScreen extends StatefulWidget {
  final FInfo f;
  final bool startInEditMode;
  final bool forceViewOnly;
  final String? initialAction;
  final bool embeddedInWorkspace;
  final ValueChanged<bool>? onFullscreenChanged;
  final void Function(int page, int? total)? onPageInfo;
  final void Function(String oldPath, String newPath)? onPathRenamed;
  final void Function(Future<void> Function() flushFn)? onRegisterFlush;

  const PdfScreen(
    this.f, {
    this.startInEditMode = false,
    this.forceViewOnly = false,
    this.initialAction,
    this.embeddedInWorkspace = false,
    this.onFullscreenChanged,
    this.onPageInfo,
    this.onPathRenamed,
    this.onRegisterFlush,
    super.key,
  });

  @override
  State<PdfScreen> createState() => _PdfScreenState();
}

class _PdfScreenState extends State<PdfScreen> {
  final ctrl = PdfViewerController();
  late final PdfTextSearcher searcher = PdfTextSearcher(ctrl)
    ..addListener(() {
      if (mounted) setState(() {});
    });
  final qc = TextEditingController();
  final _paintRev = ValueNotifier<int>(0);

  late FInfo curFile = widget.f;
  late bool _curForcedViewOnly = widget.forceViewOnly;
  bool isViewOnly = false;
  bool _checkedViewOnly = false;
  bool _didAutoStartEdit = false;
  bool _immersiveFullscreen = false;

  PdfDocument? _doc;
  bool night = false, searching = false, showTtsBar = false;
  late int page = AppState.lastPage(widget.f.path);
  String? pw;

  // Inline multi-page editor + crash-safe instant journal + atomic streaming commit
  bool editing = false;
  PdfSaveMode? _sessionMode;
  String? _sessionCopyPath;
  Timer? _autoSaveTimer;
  bool _autoSaving = false;
  bool _autoSaveError = false;
  bool _hasJournalChanges = false;
  bool _swappingFile = false;
  bool _disposed = false;

  // Samsung S Pen / Stylus smart mode state
  bool _sPenActive = false;
  StylusMode _sPenMode = StylusMode.navigate;
  bool _stylusSeenInSession = false;
  bool _isSideEraserDown = false;
  double _lastPointerPressure = 1.0;
  int? _hoverPageIdx;
  Offset? _hoverLocalPos;
  final Map<int, List<LaserTrailPoint>> _laserByPage = {};
  Timer? _laserTimer;
  Color _laserColor = const Color(0xFFFF1744);
  String _selectedPdfText = '';
  PdfTextSelectionDelegate? _pdfSelDelegate;

  Map<int, List<AnnItem>> pagesItems = {};
  final _undoStack = <Map<int, List<AnnItem>>>[];
  final _redoStack = <Map<int, List<AnnItem>>>[];
  bool _dirty = false;

  EditTool tool = EditTool.pen;
  ShapeKind shapeKind = ShapeKind.rect;
  bool shapeFilled = false;
  bool highlightStraight = false;
  Color color = const Color(0xFFE53935);
  Color highlightColor = const Color(0xFFFDD835);
  Color whiteoutColor = Colors.white;
  double strokeW = 0.004;
  double highlightW = 0.028;
  double opacity = 1.0;

  int? selectedId;
  int? selectedPageIdx;
  AnnItem? _activeItem;
  int? _activePageIdx;
  Offset? _dragLastNorm;
  bool _pendingUndoPushed = false;
  bool _multiTouchScrolling = false;
  bool _didModifyInScale = false;

  // Auto-hiding side scrollbar state (honors AppState.scrollbarAlways)
  final _scrollBarActive = ValueNotifier<bool>(false);
  Timer? _scrollBarTimer;
  double? _lastCtrlY;
  int? _lastCtrlPage;

  // PDF Pro state (v1.9): vector layer, AcroForms, jump-back links, tabs & split view
  bool _hasEmbeddedVectorLayer = false;
  List<PdfFormFieldItem> _formFields = [];
  bool _formsDirty = false;
  final List<FInfo> _openTabs = [];
  bool _showTabBar = false;
  FInfo? _splitFile;
  double _splitRatio = 0.5;

  @override
  void initState() {
    super.initState();
    _openTabs.add(widget.f);
    ctrl.addListener(_onCtrlScroll);
    widget.onRegisterFlush?.call(_flushAutoSaveAndBump);
    _restoreJournalOrVectorLayer();
    _reloadFormFields();
  }

  Future<void> _restoreJournalOrVectorLayer() async {
    final snap = await PdfEditJournal.load(curFile.path);
    final embedded = await PdfProChannel.loadEmbeddedLayer(curFile.path, password: pw);
    if (!mounted) return;
    final hasVec = embedded.hasVaAnnotations || (embedded.layerJson?.isNotEmpty ?? false);
    if (snap != null) {
      setState(() {
        pagesItems = snap.pagesItems;
        _sessionMode ??= snap.sessionMode;
        _sessionCopyPath ??= snap.sessionCopyPath;
        _hasEmbeddedVectorLayer = hasVec;
        _dirty = true;
        _hasJournalChanges = true;
      });
      _repaint();
      notifyCmd(
        context,
        tr('تمت استعادة تعديلات غير محفوظة من الجلسة السابقة', 'Restored unsaved edits from previous session'),
        icon: Icons.restore_page_rounded,
      );
      return;
    }
    if (embedded.layerJson != null && embedded.layerJson!.isNotEmpty) {
      final decoded = PdfEditJournal.decodePagesJson(embedded.layerJson!);
      if (decoded.isNotEmpty) {
        setState(() {
          pagesItems = decoded;
          _hasEmbeddedVectorLayer = true;
          _dirty = false;
          _hasJournalChanges = false;
        });
        _repaint();
      }
    } else if (hasVec) {
      setState(() => _hasEmbeddedVectorLayer = true);
    }
  }

  Future<void> _reloadFormFields() async {
    final fields = await PdfProChannel.getFormFields(curFile.path, password: pw);
    if (!mounted) return;
    setState(() {
      _formFields = fields;
      _formsDirty = false;
    });
  }

  Future<void> _onTapFormField(PdfFormFieldItem f) async {
    final changed = await editSingleFormFieldDialog(context, f);
    if (changed && mounted) {
      setState(() => _formsDirty = true);
    }
  }

  Future<void> _saveFormFields() async {
    if (!_formsDirty || _formFields.isEmpty) return;
    final target = await resolveSaveTarget(context, curFile.path, suffix: '_filled');
    if (target == null || !mounted) return;
    final vals = <String, dynamic>{
      for (final f in _formFields) f.name: f.type == 'checkbox' ? f.checked : f.value,
    };
    final res = await busy<SafeSaveResult>(context, (st) async {
      st(tr('جاري حفظ النموذج...', 'Saving form...'));
      return PdfProChannel.runStagingSave(
        srcPath: curFile.path,
        target: target,
        releaseLiveViewerBeforeSwap: target.overwrite
            ? () async {
                if (mounted) {
                  setState(() => _swappingFile = true);
                  await WidgetsBinding.instance.endOfFrame;
                  await Future<void>.delayed(const Duration(milliseconds: 50));
                }
              }
            : null,
        action: (tmp) => PdfProChannel.fillFormFields(
          srcPath: curFile.path,
          dstPath: tmp,
          password: pw,
          values: vals,
        ),
      );
    }).whenComplete(() {
      if (mounted) setState(() => _swappingFile = false);
    });
    if (res != null && mounted) {
      setState(() {
        curFile = infoOf(res.path);
        _formsDirty = false;
      });
      AppState.bumpFileRev(res.path);
      notifySaveResult(context, res);
    }
  }

  void _handlePdfLinkTap(PdfLink link) {
    if (link.dest != null) {
      final prev = page;
      ctrl.goToDest(link.dest);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('تم الانتقال للرابط الداخلي', 'Jumped to internal link')),
            duration: const Duration(seconds: 4),
            action: SnackBarAction(
              label: tr('رجوع لـ $prev', 'Back to $prev'),
              onPressed: () => ctrl.goToPage(pageNumber: prev),
            ),
          ),
        );
      }
      return;
    }
    final url = link.url?.toString();
    if (url != null && url.isNotEmpty && mounted) {
      showDialog(
        context: context,
        builder: (dc) => AlertDialog(
          title: Text(tr('رابط خارجي', 'External Link')),
          content: SelectableText(url),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: url));
                Navigator.pop(dc);
                notifyCmd(context, tr('تم نسخ الرابط', 'Link copied'), icon: Icons.copy);
              },
              child: Text(tr('نسخ', 'Copy')),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.open_in_new, size: 17),
              label: Text(tr('فتح الرابط', 'Open')),
              onPressed: () {
                Navigator.pop(dc);
                PdfProChannel.openExternalUri(url);
              },
            ),
          ],
        ),
      );
    }
  }

  Future<void> _applySelectionMarkup(AnnType type, Color col) async {
    final del = _pdfSelDelegate;
    if (del == null || !del.hasSelectedText) return;
    if (isViewOnly) {
      final ok = await _enterEditSession();
      if (!ok || !mounted) return;
    }
    _sessionMode ??= AppState.pdfSaveMode.value == PdfSaveMode.copy ? PdfSaveMode.copy : PdfSaveMode.same;
    final ranges = await del.getSelectedTextRanges();
    if (ranges.isEmpty || !mounted) return;
    _pushUndo();
    for (final range in ranges) {
      final pg = range.pageText.pageNumber >= 1 && _doc != null && range.pageNumber <= _doc!.pages.length
          ? _doc!.pages[range.pageNumber - 1]
          : null;
      final pwPt = pg?.width ?? 595.0;
      final phPt = pg?.height ?? 842.0;
      final charRects = range.pageText.charRects;
      final lineQuads = <Rect>[];
      Rect? curLine;
      for (var i = range.start; i < range.end && i < charRects.length; i++) {
        final cr = charRects[i];
        if (cr.isEmpty) continue;
        final nr = Rect.fromLTRB(
          (cr.left / pwPt).clamp(0.0, 1.0),
          (1.0 - cr.top / phPt).clamp(0.0, 1.0),
          (cr.right / pwPt).clamp(0.0, 1.0),
          (1.0 - cr.bottom / phPt).clamp(0.0, 1.0),
        );
        if (nr.isEmpty) continue;
        if (curLine == null) {
          curLine = nr;
        } else {
          final dy = (nr.center.dy - curLine.center.dy).abs();
          if (dy < math.max(curLine.height, nr.height) * 0.65) {
            curLine = curLine.expandToInclude(nr);
          } else {
            lineQuads.add(curLine);
            curLine = nr;
          }
        }
      }
      if (curLine != null) lineQuads.add(curLine);
      if (lineQuads.isNotEmpty) {
        _listOf(range.pageNumber - 1).add(AnnItem(
          id: nextAnnId(),
          type: type,
          quads: lineQuads,
          text: range.text,
          color: col,
          strokeW: 0.004,
          opacity: type == AnnType.highlight ? 0.45 : 1.0,
        ));
      }
    }
    await del.clearTextSelection();
    if (mounted) {
      setState(() => _selectedPdfText = '');
      _repaint();
      _scheduleAutoSave();
      notifyCmd(
        context,
        type == AnnType.redact
            ? tr('تم تحديد منطقة طمس أمني — اضغط تطبيق الطمس النهائي أعلى الشاشة', 'Redaction marked — tap Apply Redaction above')
            : tr('تمت إضافة العلامة على النص', 'Text markup added'),
        icon: type == AnnType.redact ? Icons.security : Icons.highlight,
      );
    }
  }

  Future<void> _openNewTab() async {
    final l = await pick(context, FType.pdf);
    if (l == null || l.isEmpty || !mounted) return;
    final nf = infoOf(l.first);
    final existIdx = _openTabs.indexWhere((t) => p.equals(t.path, nf.path));
    if (existIdx >= 0) {
      await _switchToTab(_openTabs[existIdx]);
      return;
    }
    setState(() {
      _openTabs.add(nf);
      _showTabBar = true;
    });
    await _switchToTab(nf);
  }

  Future<void> _switchToTab(FInfo nextFile) async {
    if (p.equals(curFile.path, nextFile.path)) return;
    if (_dirty && AppState.autoSavePdf.value) {
      await _flushAutoSaveAndBump();
    }
    if (!mounted) return;
    setState(() {
      curFile = nextFile;
      page = AppState.lastPage(nextFile.path);
      editing = false;
      pagesItems.clear();
      _undoStack.clear();
      _redoStack.clear();
      _dirty = false;
      _hasJournalChanges = false;
      _hasEmbeddedVectorLayer = false;
      _selectedPdfText = '';
      selectedId = null;
      selectedPageIdx = null;
      _formFields = [];
      _formsDirty = false;
      _sessionMode = null;
      _sessionCopyPath = null;
      pw = null;
    });
    _repaint();
    AppState.addRecent(nextFile.path);
    await _restoreJournalOrVectorLayer();
    await _reloadFormFields();
  }

  Future<void> _toggleSplitView() async {
    if (_splitFile != null) {
      setState(() => _splitFile = null);
      return;
    }
    final l = await pick(context, FType.pdf);
    if (l == null || l.isEmpty || !mounted) return;
    setState(() {
      _splitFile = infoOf(l.first);
      _showTabBar = true;
    });
  }

  void _setFullscreen(bool v) {
    if (_immersiveFullscreen == v) return;
    setState(() => _immersiveFullscreen = v);
    widget.onFullscreenChanged?.call(v);
    SystemChrome.setEnabledSystemUIMode(v ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  void _onCtrlScroll() {
    if (!ctrl.isReady) return;
    final y = ctrl.value.y;
    final pn = ctrl.pageNumber;
    if (_lastCtrlY == null) {
      _lastCtrlY = y;
      _lastCtrlPage = pn;
      return;
    }
    if ((y - _lastCtrlY!).abs() > 1.2 || pn != _lastCtrlPage) {
      _lastCtrlY = y;
      _lastCtrlPage = pn;
      _pingScrollbar();
    }
  }

  void _pingScrollbar() {
    if (!_scrollBarActive.value) _scrollBarActive.value = true;
    _scrollBarTimer?.cancel();
    _scrollBarTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!_disposed) _scrollBarActive.value = false;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    ctrl.removeListener(_onCtrlScroll);
    _scrollBarTimer?.cancel();
    _scrollBarActive.dispose();
    _autoSaveTimer?.cancel();
    _laserTimer?.cancel();
    TtsController.instance.stop();
    searcher.dispose();
    qc.dispose();
    _paintRev.dispose();
    super.dispose();
  }

  void _repaint() => _paintRev.value++;

  void _ensureLaserTimer() {
    _laserTimer ??= Timer.periodic(const Duration(milliseconds: 36), (t) {
      final now = DateTime.now();
      var anyLeft = false;
      for (final list in _laserByPage.values) {
        list.removeWhere((q) => now.difference(q.at).inMilliseconds > 1400);
        if (list.isNotEmpty) anyLeft = true;
      }
      _repaint();
      if (!anyLeft) {
        t.cancel();
        _laserTimer = null;
      }
    });
  }

  Future<void> _onPdfSelectionChanged(PdfTextSelection selection) async {
    _pdfSelDelegate = selection is PdfTextSelectionDelegate ? selection : null;
    if (!selection.hasSelectedText) {
      if (_selectedPdfText.isNotEmpty && mounted) {
        setState(() => _selectedPdfText = '');
      }
      return;
    }
    try {
      final txt = (await selection.getSelectedText()).trim();
      if (mounted && txt != _selectedPdfText) {
        setState(() => _selectedPdfText = txt);
      }
    } catch (_) {}
  }

  void _toggleSPen() {
    final next = !_sPenActive;
    setState(() {
      _sPenActive = next;
      if (next) {
        _sPenMode = AppState.defaultStylusMode.value;
      }
    });
    if (next) {
      _applySPenMode(_sPenMode);
    } else {
      setState(() {
        _selectedPdfText = '';
        if (editing && tool != EditTool.pan) {
          tool = EditTool.pan;
        }
      });
      notifyCmd(context, tr('تم إيقاف شريط S Pen', 'S Pen bar closed'), icon: Icons.draw_rounded);
    }
  }

  Future<void> _applySPenMode(StylusMode mode) async {
    if (mode == StylusMode.write ||
        mode == StylusMode.highlight ||
        mode == StylusMode.eraser ||
        mode == StylusMode.note) {
      if (!editing) {
        final ok = await _enterEditSession();
        if (!ok || !mounted) return;
      }
      setState(() {
        _sPenActive = true;
        _sPenMode = mode;
        _selectedPdfText = '';
        tool = switch (mode) {
          StylusMode.write => EditTool.pen,
          StylusMode.highlight => EditTool.highlight,
          StylusMode.eraser => EditTool.eraser,
          StylusMode.note => EditTool.note,
          _ => EditTool.pan,
        };
      });
      _repaint();
      return;
    }

    setState(() {
      _sPenActive = true;
      _sPenMode = mode;
      if (mode != StylusMode.selectText) _selectedPdfText = '';
      if (editing) tool = EditTool.pan;
    });
    _repaint();
  }

  Future<bool> _enterEditSession() async {
    if (isViewOnly) {
      final copyPath = await promptViewOnlyCreateCopy(context, curFile.path, doc: _doc);
      if (copyPath == null || !mounted) return false;
      await PdfEditJournal.delete(curFile.path);
      setState(() {
        curFile = infoOf(copyPath);
        _curForcedViewOnly = false;
        isViewOnly = false;
        _sessionMode = PdfSaveMode.same;
        _sessionCopyPath = null;
        editing = true;
        tool = EditTool.pen;
      });
      AppState.addRecent(copyPath);
      return true;
    }

    if (_sessionMode == null) {
      final mode = await resolveUpfrontEditMode(context, curFile.path);
      if (mode == null || !mounted) return false;
      _sessionMode = mode;
    }

    setState(() {
      editing = true;
      if (tool == EditTool.pan) tool = EditTool.pen;
    });
    return true;
  }

  PdfDocumentRefFile _docRef() => PdfDocumentRefFile(
        curFile.path,
        key: PdfDocumentRefKey(curFile.path, [AppState.revOf(curFile.path)]),
        passwordProvider: () async =>
            pw = await askText(context, tr('كلمة المرور', 'Password'), obscure: true),
      );

  List<int> get bookmarks =>
      (AppState.prefs.getStringList('bm:${curFile.path}') ?? []).map(int.parse).toList()..sort();

  List<AnnItem> _listOf(int pageIdx) => pagesItems.putIfAbsent(pageIdx, () => []);

  AnnItem? get _selectedItem {
    if (selectedId == null || selectedPageIdx == null) return null;
    for (final x in _listOf(selectedPageIdx!)) {
      if (x.id == selectedId) return x;
    }
    return null;
  }

  Map<int, List<AnnItem>> _snapshot() => {
        for (final e in pagesItems.entries) e.key: e.value.map((x) => x.clone()).toList(),
      };

  Future<PdfSaveTarget> _resolveSessionTarget() async {
    if (_sessionMode == PdfSaveMode.copy) {
      if (_sessionCopyPath != null) {
        return PdfSaveTarget(path: _sessionCopyPath!, overwrite: true);
      }
      final base = p.basenameWithoutExtension(curFile.path);
      final srcDir = p.dirname(curFile.path);
      final targetDir = await Directory(srcDir).exists() ? srcDir : await outDirPath();
      final copyPath = await uniquePath(targetDir, '${base}_edited.pdf');
      _sessionCopyPath = copyPath;
      return PdfSaveTarget(path: copyPath, overwrite: false);
    }
    return PdfSaveTarget(path: curFile.path, overwrite: true);
  }

  /// Instant crash-safe sidecar journal auto-save (< 3 ms, safe for 2 GB PDFs, zero xref corruption).
  void _scheduleAutoSave() {
    if (!AppState.autoSavePdf.value || isViewOnly || _sessionMode == null) return;
    _hasJournalChanges = pagesItems.values.any((l) => l.isNotEmpty);
    _autoSaveError = false;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 220), () {
      _persistJournal();
    });
  }

  Future<void> _persistJournal() async {
    if (_disposed || isViewOnly || _sessionMode == null) return;
    try {
      await PdfEditJournal.save(
        curFile.path,
        pagesItems: _snapshot(),
        sessionMode: _sessionMode,
        sessionCopyPath: _sessionCopyPath,
      );
      _hasJournalChanges = pagesItems.values.any((l) => l.isNotEmpty);
      _autoSaveError = false;
    } catch (_) {
      _autoSaveError = true;
    }
    if (mounted) setState(() {});
  }

  Future<SafeSaveResult?> _commitEditsToPdf({bool showSnack = true}) async {
    _autoSaveTimer?.cancel();
    final hasAny = pagesItems.values.any((l) => l.isNotEmpty);
    final hasRedact = pagesItems.values.any((l) => l.any((x) => x.type == AnnType.redact));
    if (hasRedact) {
      final redRes = await executeTrueRedaction(
        context: context,
        sourcePdfPath: curFile.path,
        pagesItems: _snapshot(),
        password: pw,
        releaseLiveViewerBeforeSwap: () async {
          if (mounted) {
            setState(() => _swappingFile = true);
            await WidgetsBinding.instance.endOfFrame;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        },
      ).whenComplete(() {
        if (mounted) setState(() => _swappingFile = false);
      });
      if (redRes != null && mounted) {
        await PdfEditJournal.delete(curFile.path);
        setState(() {
          curFile = infoOf(redRes.path);
          _dirty = false;
          _hasJournalChanges = false;
          _undoStack.clear();
          _redoStack.clear();
          pagesItems.clear();
          _hasEmbeddedVectorLayer = false;
        });
        await _restoreJournalOrVectorLayer();
        _repaint();
      }
      return redRes;
    }
    if (!hasAny && !_hasEmbeddedVectorLayer) {
      await PdfEditJournal.delete(curFile.path);
      if (mounted) {
        setState(() {
          _dirty = false;
          _hasJournalChanges = false;
        });
      }
      return null;
    }
    if (_autoSaving) return null;

    if (isViewOnly) {
      final copyPath = await promptViewOnlyCreateCopy(context, curFile.path, doc: _doc);
      if (copyPath == null || !mounted) return null;
      await PdfEditJournal.delete(curFile.path);
      curFile = infoOf(copyPath);
      _curForcedViewOnly = false;
      isViewOnly = false;
      _sessionMode = PdfSaveMode.same;
      _sessionCopyPath = null;
    }

    if (!mounted) return null;
    final mode = _sessionMode ?? await resolveUpfrontEditMode(context, curFile.path);
    if (mode == null || !mounted) return null;
    _sessionMode = mode;

    final target = await _resolveSessionTarget();
    final snap = _snapshot();
    final oldPath = curFile.path;
    final savedPage = page;
    final overwritingLive = target.overwrite && p.equals(target.path, curFile.path);
    final clearEmptyVec = !hasAny && _hasEmbeddedVectorLayer;

    if (!mounted) return null;
    setState(() {
      _autoSaving = true;
      _autoSaveError = false;
    });

    SafeSaveResult? res;
    try {
      res = await busy<SafeSaveResult?>(context, (st) async {
        st(tr('جاري حفظ التعديلات بأمان...', 'Saving edits safely...'));
        return await commitPdfAnnotationsToFile(
          sourcePdfPath: oldPath,
          password: pw,
          pagesItems: snap,
          target: target,
          onStatus: st,
          clearExistingVectorLayer: clearEmptyVec,
          releaseLiveViewerBeforeSwap: overwritingLive
              ? () async {
                  if (mounted) {
                    setState(() => _swappingFile = true);
                    await WidgetsBinding.instance.endOfFrame;
                    await Future<void>.delayed(const Duration(milliseconds: 50));
                  }
                }
              : null,
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _autoSaving = false;
          _swappingFile = false;
        });
      }
    }

    if (res == null || !mounted) {
      setState(() => _autoSaveError = true);
      return null;
    }

    await PdfEditJournal.delete(oldPath);
    if (res.path != oldPath) {
      await PdfEditJournal.delete(res.path);
    }

    final keepVectorLive = AppState.vectorPdfSave.value || clearEmptyVec;
    setState(() {
      curFile = infoOf(res!.path);
      page = savedPage;
      isViewOnly = false;
      _curForcedViewOnly = false;
      if (keepVectorLive) {
        _hasEmbeddedVectorLayer = hasAny;
      } else {
        pagesItems.clear();
        _hasEmbeddedVectorLayer = false;
      }
      _undoStack.clear();
      _redoStack.clear();
      _dirty = false;
      _hasJournalChanges = false;
      _autoSaveError = false;
      _sessionCopyPath = null;
      selectedId = null;
      selectedPageIdx = null;
    });
    _repaint();
    AppState.addRecent(res.path);

    if (showSnack && mounted) {
      notifySaveResult(
        context,
        res,
        okMessage: mode == PdfSaveMode.copy
            ? tr('تم الحفظ في النسخة الجديدة: ${p.basename(res.path)}', 'Saved to copy: ${p.basename(res.path)}')
            : (keepVectorLive && hasAny
                ? tr('تم الحفظ المتجهي القابل لإعادة التعديل بأمان', 'Saved editable vector layer safely')
                : tr('تم حفظ التعديل في نفس الملف بأمان', 'Saved safely to current PDF')),
      );
    }
    return res;
  }

  Future<void> _flushAutoSaveAndBump() async {
    _autoSaveTimer?.cancel();
    final hasAny = pagesItems.values.any((l) => l.isNotEmpty);
    if (!hasAny) {
      await PdfEditJournal.delete(curFile.path);
      return;
    }
    if (AppState.autoSavePdf.value && !isViewOnly && _sessionMode != null) {
      await _commitEditsToPdf(showSnack: false);
    }
  }

  void _pushUndo() {
    _undoStack.add(_snapshot());
    if (_undoStack.length > 60) _undoStack.removeAt(0);
    _redoStack.clear();
    _dirty = true;
    setState(() {});
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_snapshot());
    setState(() {
      pagesItems = _undoStack.removeLast();
      _ensureSelectedValid();
      _dirty = pagesItems.values.any((l) => l.isNotEmpty);
    });
    _repaint();
    _scheduleAutoSave();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_snapshot());
    setState(() {
      pagesItems = _redoStack.removeLast();
      _ensureSelectedValid();
      _dirty = pagesItems.values.any((l) => l.isNotEmpty);
    });
    _repaint();
    _scheduleAutoSave();
  }

  void _ensureSelectedValid() {
    if (selectedId == null || selectedPageIdx == null) return;
    if (!(_listOf(selectedPageIdx!).any((x) => x.id == selectedId))) {
      selectedId = null;
      selectedPageIdx = null;
    }
  }

  Future<void> _detectViewOnly(PdfDocument d) async {
    final vo = await isPdfViewOnly(curFile.path, doc: d, forced: _curForcedViewOnly);
    if (!mounted) return;
    setState(() {
      isViewOnly = vo;
      _checkedViewOnly = true;
    });
    if ((widget.startInEditMode || widget.initialAction == 'add_img' || widget.initialAction == 'redact') && !_didAutoStartEdit) {
      _didAutoStartEdit = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (!editing) await _toggleEditMode();
        if (!mounted || !editing) return;
        if (widget.initialAction == 'add_img') {
          await _handleAddImageTap();
        } else if (widget.initialAction == 'redact') {
          setState(() => tool = EditTool.redact);
        }
      });
    }
  }

  Future<void> _toggleEditMode() async {
    if (editing) {
      if (AppState.autoSavePdf.value && pagesItems.values.any((l) => l.isNotEmpty)) {
        await _commitEditsToPdf();
      }
      if (!mounted) return;
      setState(() {
        editing = false;
        selectedId = null;
        selectedPageIdx = null;
      });
      _repaint();
      return;
    }
    await _enterEditSession();
  }

  Future<void> _saveEdits() async {
    if (_doc == null) return;
    final hasAny = pagesItems.values.any((l) => l.isNotEmpty);
    if (!hasAny) {
      notifyCmd(context, tr('لا توجد تعديلات لحفظها', 'No edits to save'), icon: Icons.info_outline);
      return;
    }
    await _commitEditsToPdf();
  }

  void _applySavedPath(String? savedPath) {
    if (savedPath == null || !mounted) return;
    final oldPath = curFile.path;
    _autoSaveTimer?.cancel();
    PdfEditJournal.delete(oldPath);
    setState(() {
      curFile = infoOf(savedPath);
      isViewOnly = false;
      _curForcedViewOnly = false;
      pagesItems.clear();
      _undoStack.clear();
      _redoStack.clear();
      _dirty = false;
      _hasJournalChanges = false;
      _autoSaveError = false;
      _sessionCopyPath = null;
    });
    _repaint();
    AppState.addRecent(savedPath);
    if (!p.equals(oldPath, savedPath)) {
      PdfTabsSession.updatePath(oldPath, savedPath);
      widget.onPathRenamed?.call(oldPath, savedPath);
    }
  }

  void _toggleBookmark() {
    final l = bookmarks;
    final added = !l.contains(page);
    added ? l.add(page) : l.remove(page);
    AppState.prefs.setStringList('bm:${curFile.path}', l.map((e) => '$e').toList());
    setState(() {});
    notifyCmd(
      context,
      added
          ? tr('تمت إضافة علامة مرجعية للصفحة $page', 'Bookmarked page $page')
          : tr('تمت إزالة العلامة المرجعية من الصفحة $page', 'Bookmark removed'),
      icon: added ? Icons.bookmark : Icons.bookmark_border,
    );
  }

  Future<void> _readCurrentPage() async {
    final d = _doc;
    if (d == null) return;
    final idx = (page - 1).clamp(0, d.pages.length - 1);
    final raw = await d.pages[idx].loadText();
    final text = raw?.fullText.trim() ?? '';
    if (text.isEmpty) {
      if (mounted) {
        notifyCmd(context, tr('لا يوجد نص مقروء في الصفحة $page', 'No readable text on page $page'),
            icon: Icons.record_voice_over);
      }
      return;
    }
    await TtsController.instance.speak(
      text,
      onFinished: () {
        if (!mounted || !showTtsBar || _doc == null) return;
        if (page < _doc!.pages.length) {
          final next = page + 1;
          ctrl.goToPage(pageNumber: next);
          setState(() => page = next);
          _readCurrentPage();
        }
      },
    );
  }

  Future<void> _toggleTts() async {
    if (showTtsBar) {
      await TtsController.instance.stop();
      if (mounted) setState(() => showTtsBar = false);
      return;
    }
    setState(() => showTtsBar = true);
    await _readCurrentPage();
  }

  Future<void> _tool(String v) async {
    if (const {'organize', 'watermark', 'numbers', 'split', 'compress', 'images', 'unlock', 'share', 'add_page', 'save_as'}.contains(v)) {
      await _flushAutoSaveAndBump();
      if (!mounted) return;
    }
    final path = _sessionCopyPath ?? curFile.path;
    switch (v) {
      case 'annotate':
        await _toggleEditMode();
      case 'save_as':
        final saved = await saveFileAnywhereDialog(context, sourcePath: path, suggestedName: curFile.name);
        if (saved != null && isExternalTempPath(curFile.path)) {
          _applySavedPath(saved);
        }
      case 'spen':
        _toggleSPen();
      case 'view_mode':
        await showReadingModeSheet(context);
      case 'tabs_split':
        setState(() => _showTabBar = !_showTabBar);
        if (_showTabBar && _openTabs.length == 1 && _splitFile == null) {
          await _toggleSplitView();
        }
      case 'add_img':
        if (!editing) {
          await _toggleEditMode();
          if (!mounted || !editing) return;
        }
        await _handleAddImageTap();
      case 'add_page':
        await _handleAddPageTap();
      case 'organize':
        final saved = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => OrganizeScreen(path, forcedViewOnly: _curForcedViewOnly)),
        );
        _applySavedPath(saved);
      case 'ocr':
        final saved = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => PdfOcrScreen(path, initialPage: page, password: pw)),
        );
        _applySavedPath(saved);
      case 'crop':
        final saved = await showCropMarginsDialog(
          context,
          path,
          currentPage: page,
          password: pw,
          releaseLiveViewerBeforeSwap: () async {
            if (mounted) {
              setState(() => _swappingFile = true);
              await WidgetsBinding.instance.endOfFrame;
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
          },
        ).whenComplete(() {
          if (mounted) setState(() => _swappingFile = false);
        });
        _applySavedPath(saved);
      case 'forms':
        final saved = await showAcroFormsSheet(
          context,
          path,
          password: pw,
          initialFields: _formFields.isNotEmpty ? _formFields : null,
          releaseLiveViewerBeforeSwap: () async {
            if (mounted) {
              setState(() => _swappingFile = true);
              await WidgetsBinding.instance.endOfFrame;
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
          },
        ).whenComplete(() {
          if (mounted) setState(() => _swappingFile = false);
        });
        if (saved != null) {
          _applySavedPath(saved);
          await _reloadFormFields();
        }
      case 'ann_summary':
        _panel(initialTab: 3);
      case 'lock_pdf':
        final saved = await lockPdfDialog(context, path, password: pw);
        if (saved != null && mounted) savedSnack(context, saved);
      case 'redact':
        if (!editing) {
          await _toggleEditMode();
          if (!mounted || !editing) return;
        }
        setState(() => tool = EditTool.redact);
      case 'flatten':
        final saved = await flattenPdfDialog(
          context,
          path,
          password: pw,
          releaseLiveViewerBeforeSwap: () async {
            if (mounted) {
              setState(() => _swappingFile = true);
              await WidgetsBinding.instance.endOfFrame;
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
          },
        ).whenComplete(() {
          if (mounted) setState(() => _swappingFile = false);
        });
        if (saved != null) {
          if (p.equals(saved, path)) {
            setState(() {
              pagesItems.clear();
              _hasEmbeddedVectorLayer = false;
              _dirty = false;
            });
          }
          _applySavedPath(saved);
        }
      case 'print':
        await printPdfDialog(context, path, password: pw);
      case 'metadata':
        final saved = await showPdfMetadataDialog(
          context,
          path,
          password: pw,
          releaseLiveViewerBeforeSwap: () async {
            if (mounted) {
              setState(() => _swappingFile = true);
              await WidgetsBinding.instance.endOfFrame;
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
          },
        ).whenComplete(() {
          if (mounted) setState(() => _swappingFile = false);
        });
        _applySavedPath(saved);
      case 'watermark':
        final saved = await watermarkPdfDialog(context, path, doc: _doc, forcedViewOnly: _curForcedViewOnly);
        _applySavedPath(saved);
      case 'numbers':
        final saved = await pageNumbersDialog(context, path, doc: _doc, forcedViewOnly: _curForcedViewOnly);
        _applySavedPath(saved);
      case 'extract':
        await extractTextDialog(context, path, currentPage: page);
      case 'split':
        splitDialog(context, path);
      case 'compress':
        final saved = await compressDialog(context, path, doc: _doc, forcedViewOnly: _curForcedViewOnly);
        _applySavedPath(saved);
      case 'images':
        Navigator.push(context, MaterialPageRoute(builder: (_) => PdfToImagesScreen(path)));
      case 'unlock':
        final saved = await unlockPdf(context, path);
        _applySavedPath(saved);
      case 'tools':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PdfToolsScreen()));
      case 'panel':
        _panel();
      case 'night':
        setState(() => night = !night);
      case 'goto':
        await _goto();
      case 'bookmark':
        _toggleBookmark();
      case 'tts':
        await _toggleTts();
      case 'fav':
        AppState.toggleFav(curFile.path);
        notifyCmd(
          context,
          AppState.favs.value.contains(curFile.path)
              ? tr('تمت الإضافة للمفضلة', 'Added to favorites')
              : tr('تمت الإزالة من المفضلة', 'Removed from favorites'),
          icon: Icons.star,
        );
      case 'share':
        shareFile(path);
    }
  }

  void _showVisualToolsSheet() {
    final marked = bookmarks.contains(page);
    final map = <String, (ThumbKind, String, String)>{
      'annotate': (ThumbKind.annotate, tr('كتابة وتعليق وتوقيع', 'Write & annotate'), tr('تعديل مباشر وحفظ متجهي قابل للتحرير', 'Inline editable vector layer')),
      'save_as': (ThumbKind.saveAs, tr('حفظ نسخة في مكان تختاره', 'Save copy to chosen folder'), tr('اختيار المجلد أو إنشاء مجلد جديد / SD / USB', 'Pick folder, create folder, SD/USB/SAF')),
      'spen': (ThumbKind.sPen, tr('أداة القلم الذكي S Pen', 'Samsung S Pen mode'), tr('تنقل سلس، تحديد نص، ضغط القلم، ليزر وممحاة', 'Smooth scroll, text select, pressure, laser')),
      'view_mode': (ThumbKind.viewMode, tr('أوضاع العرض وألوان الورق', 'Display & paper themes'), tr('تقليب كتاب، صفحتان، ورق دافئ، قفل أفقي', 'Book flip, spread, sepia, lock pan')),
      'tabs_split': (ThumbKind.splitView, tr('التبويبات وعرض ملفين معاً', 'Tabs & Split View'), tr('مقارنة كتاب وملخص جنباً إلى جنب', 'Side-by-side dual PDFs')),
      'add_img': (ThumbKind.addImage, tr('إضافة صورة على الصفحة', 'Add image on page'), tr('حجم وتدوير وشفافية وإطار وموضع', 'Size, rotate, opacity, border')),
      'add_page': (ThumbKind.addPage, tr('إضافة صفحة جديدة', 'Add new page'), tr('بيضاء/مسطّرة/مربعات/منقّطة/صورة', 'Blank/lined/grid/dotted/image')),
      'organize': (ThumbKind.organize, tr('ترتيب وتدوير وحذف الصفحات', 'Organize pages'), tr('سحب، تدوير، تكرار، إضافة بيضاء/صور', 'Reorder, rotate, insert')),
      'ocr': (ThumbKind.ocr, tr('التعرف الضوئي OCR', 'Offline OCR (AR/EN)'), tr('استخراج النص أو تحويل لـ PDF قابل للبحث', 'Extract or searchable PDF')),
      'crop': (ThumbKind.cropMargins, tr('قص الهوامش البيضاء', 'Crop margins'), tr('اكتشاف تلقائي وتكبير مساحة القراءة', 'Auto-detect & enlarge text')),
      'forms': (ThumbKind.forms, tr('تعبئة نموذج PDF (AcroForms)', 'Fill PDF form'), _formFields.isNotEmpty ? '${_formFields.length} ${tr('حقل', 'fields')}' : tr('كشف وتعبئة حقول الاستمارة', 'Detect & fill fields')),
      'ann_summary': (ThumbKind.annSummary, tr('ملخص التعليقات والملاحظات', 'Annotations summary'), tr('عرض وتصدير كل الملاحظات والتظليلات', 'View & export highlights')),
      'extract': (ThumbKind.extractText, tr('استخراج ونسخ النص', 'Extract text'), tr('نسخ النص أو حفظه TXT أو تشغيل OCR', 'Copy, TXT, or OCR')),
      'watermark': (ThumbKind.watermark, tr('علامة مائية', 'Watermark'), tr('ختم نص مائل أو أعلى/أسفل', 'Diagonal/header/footer stamp')),
      'numbers': (ThumbKind.pageNumbers, tr('ترقيم الصفحات', 'Page numbers'), tr('إضافة أرقام الصفحات تلقائياً', 'Auto bottom numbering')),
      'split': (ThumbKind.split, tr('تقسيم / استخراج صفحات', 'Split / extract'), tr('فصل نطاق محدد إلى ملف جديد', 'Extract range to PDF')),
      'compress': (ThumbKind.compress, tr('ضغط حجم PDF', 'Compress PDF'), tr('تصغير حجم الملف', 'Reduce file size')),
      'images': (ThumbKind.pdfToImg, tr('تحويل PDF ← صور', 'PDF → Images'), tr('اختيار مصغّرات الصفحات للتحويل', 'Pick page thumbnails')),
      'lock_pdf': (ThumbKind.lockPdf, tr('قفل وتشفير بكلمة مرور', 'Encrypt & lock PDF'), tr('حماية بـ AES-256 وصلاحيات', 'AES-256 & permissions')),
      'unlock': (ThumbKind.unlock, tr('فك الحماية', 'Unlock PDF'), tr('إزالة كلمة المرور', 'Remove password')),
      'redact': (ThumbKind.redact, tr('طمس أمني نهائي', 'True redaction'), tr('حذف النصوص الحساسة نهائياً من الملف', 'Permanently erase content')),
      'flatten': (ThumbKind.flatten, tr('تسطيح الملف (Flatten)', 'Flatten PDF'), tr('دمج التعليقات نهائياً قبل المشاركة', 'Bake annotations before sharing')),
      'print': (ThumbKind.printPdf, tr('طباعة الملف', 'Print PDF'), tr('إرسال للطابعة أو نطاق صفحات', 'System print dialog')),
      'metadata': (ThumbKind.metadata, tr('البيانات الوصفية (Metadata)', 'PDF metadata'), tr('عرض وتعديل العنوان والمؤلف والموضوع', 'Edit title, author, subject')),
      'panel': (ThumbKind.thumbnails, tr('الصفحات المصغّرة والفهرس', 'Thumbnails & outline'), tr('معاينة سريعة للانتقال', 'Quick jump panel')),
      'night': (ThumbKind.nightMode, tr('وضع القراءة الليلي', 'Night mode'), night ? tr('مفعّل الآن', 'Currently ON') : tr('متوقف', 'Currently OFF')),
      'goto': (ThumbKind.gotoPage, tr('اذهب لصفحة', 'Go to page'), '${t('page')} $page / ${_doc?.pages.length ?? '?'}'),
      'bookmark': (ThumbKind.bookmark, marked ? tr('إزالة علامة مرجعية', 'Remove bookmark') : tr('إضافة علامة مرجعية', 'Bookmark page'), '${t('page')} $page'),
      'tts': (ThumbKind.tts, tr('قراءة صوتية (TTS)', 'Read aloud'), showTtsBar ? tr('إيقاف القراءة', 'Stop reading') : tr('بدء قراءة الصفحة', 'Read current page')),
      'fav': (ThumbKind.favorite, AppState.favs.value.contains(curFile.path) ? tr('إزالة من المفضلة', 'Unfavorite') : tr('إضافة للمفضلة', 'Add to favorites'), tr('وصول سريع من تبويب المفضلة', 'Quick access')),
      'share': (ThumbKind.share, tr('مشاركة الملف', 'Share PDF'), tr('إرسال عبر التطبيقات', 'Send to apps')),
      'tools': (ThumbKind.merge, tr('كل أدوات PDF الشاملة', 'All PDF Tools'), tr('فتح قسم الأدوات المستقل', 'Standalone tools hub')),
    };

    var manageMode = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (b) => StatefulBuilder(
        builder: (sbCtx, setSheet) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sbCtx).size.height * 0.80,
            child: ListenableBuilder(
              listenable: Listenable.merge([AppState.pdfMenuOrder, AppState.hiddenPdfMenuTools]),
              builder: (_, _) {
                final order = AppState.pdfMenuOrder.value;
                final hidden = AppState.hiddenPdfMenuTools.value;
                final shownIds = manageMode ? order : order.where((id) => !hidden.contains(id)).toList();
                return Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
                    child: Row(children: [
                      Expanded(
                        child: Text(
                          manageMode ? tr('ترتيب وإظهار/إخفاء', 'Reorder & hide') : tr('أدوات وخيارات PDF', 'PDF tools & options'),
                          style: const TextStyle(fontSize: 16.5),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          minimumSize: const Size(0, 34),
                        ),
                        icon: Icon(manageMode ? Icons.check : Icons.tune, size: 17),
                        label: Text(manageMode ? tr('تم', 'Done') : tr('ترتيب وإخفاء', 'Order / Hide'),
                            style: const TextStyle(fontSize: 12)),
                        onPressed: () => setSheet(() => manageMode = !manageMode),
                      ),
                      IconButton(
                        tooltip: tr('استعادة وإظهار الكل', 'Reset & show all'),
                        icon: const Icon(Icons.restore),
                        onPressed: AppState.resetPdfMenuOrder,
                      ),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
                    ]),
                  ),
                  if (manageMode)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Text(
                        tr('اسحب لإعادة الترتيب أو استخدم المفتاح لإخفاء/إظهار أي أداة — يُحفظ تلقائياً.',
                            'Drag to reorder and toggle switch to hide or show tools. Saved automatically.'),
                        style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                    ),
                  const Divider(height: 1),
                  Expanded(
                    child: ClipRect(
                      child: ReorderableListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                        itemCount: shownIds.length,
                        onReorder: (oldIdx, newIdx) {
                          if (manageMode) {
                            final next = [...order];
                            if (newIdx > oldIdx) newIdx--;
                            final item = next.removeAt(oldIdx);
                            next.insert(newIdx, item);
                            AppState.setPdfMenuOrder(next);
                          } else {
                            final full = [...order];
                            final movedId = shownIds[oldIdx];
                            final oldFullIdx = full.indexOf(movedId);
                            var targetIdx = newIdx >= shownIds.length ? full.length : full.indexOf(shownIds[newIdx]);
                            full.removeAt(oldFullIdx);
                            if (oldFullIdx < targetIdx) targetIdx--;
                            full.insert(targetIdx.clamp(0, full.length).toInt(), movedId);
                            AppState.setPdfMenuOrder(full);
                          }
                        },
                        itemBuilder: (_, i) {
                          final id = shownIds[i];
                          final e = map[id]!;
                          final isVis = !hidden.contains(id);
                          return Card(
                            key: ValueKey('menu_$id'),
                            margin: const EdgeInsets.only(bottom: 5),
                            child: ListTile(
                              leading: Opacity(opacity: isVis ? 1.0 : 0.35, child: ToolThumb(e.$1, size: 44)),
                              title: Text(e.$2, style: TextStyle(color: isVis ? null : Colors.grey)),
                              subtitle: Text(e.$3, maxLines: 1, overflow: TextOverflow.ellipsis),
                              trailing: manageMode
                                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                                      Switch(
                                        value: isVis,
                                        onChanged: (_) => AppState.toggleHiddenPdfMenuTool(id),
                                      ),
                                      const Icon(Icons.drag_handle),
                                    ])
                                  : const Icon(Icons.drag_handle),
                              onTap: manageMode
                                  ? () => AppState.toggleHiddenPdfMenuTool(id)
                                  : () {
                                      Navigator.pop(b);
                                      _tool(id);
                                    },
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
      ),
    );
  }

  void _panel({int initialTab = 0}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SizedBox(
        height: MediaQuery.of(context).size.height * .78,
        child: DefaultTabController(
          length: 4,
          initialIndex: initialTab.clamp(0, 3),
          child: Column(children: [
            TabBar(tabs: [
              const Tab(icon: Icon(Icons.grid_view)),
              const Tab(icon: Icon(Icons.list)),
              const Tab(icon: Icon(Icons.bookmark)),
              Tab(icon: const Icon(Icons.comment_outlined), text: tr('التعليقات', 'Notes')),
            ]),
            Expanded(
              child: PdfDocumentViewBuilder(
                documentRef: _docRef(),
                builder: (c, doc) {
                  if (doc == null) return const Center(child: CircularProgressIndicator());
                  return TabBarView(children: [
                    GridView.builder(
                      padding: const EdgeInsets.all(8),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: adaptiveCols(MediaQuery.sizeOf(c).width, tileWidth: 125, min: 3, max: 6),
                        childAspectRatio: .62,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: doc.pages.length,
                      itemBuilder: (_, i) => InkWell(
                        onTap: () {
                          Navigator.pop(context);
                          ctrl.goToPage(pageNumber: i + 1);
                        },
                        child: Column(children: [
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                border: Border.all(
                                  color: i + 1 == page ? Colors.blue : Colors.grey.withValues(alpha: .3),
                                  width: i + 1 == page ? 2.5 : 1,
                                ),
                              ),
                              child: PdfPageView(document: doc, pageNumber: i + 1, maximumDpi: 80),
                            ),
                          ),
                          Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontWeight: i + 1 == page ? FontWeight.w900 : FontWeight.w700,
                              color: i + 1 == page ? Colors.blue : null,
                            ),
                          ),
                        ]),
                      ),
                    ),
                    FutureBuilder<List<PdfOutlineNode>>(
                      future: doc.loadOutline(),
                      builder: (_, s) {
                        final flat = <(PdfOutlineNode, int)>[];
                        void walk(List<PdfOutlineNode> l, int d) {
                          for (final n in l) {
                            flat.add((n, d));
                            walk(n.children, d + 1);
                          }
                        }

                        walk(s.data ?? [], 0);
                        if (flat.isEmpty) return Center(child: Text(t('empty')));
                        return ListView(children: [
                          for (final e in flat)
                            ListTile(
                              contentPadding: EdgeInsets.only(left: 16.0 + e.$2 * 16, right: 16),
                              title: Text(e.$1.title),
                              onTap: () {
                                final pn = e.$1.dest?.pageNumber;
                                Navigator.pop(context);
                                if (pn != null) ctrl.goToPage(pageNumber: pn);
                              },
                            ),
                        ]);
                      },
                    ),
                    bookmarks.isEmpty
                        ? Center(child: Text(t('empty')))
                        : ListView(children: [
                            for (final b in bookmarks)
                              ListTile(
                                leading: const Icon(Icons.bookmark, color: Colors.blue),
                                title: Text('${t('page')} $b'),
                                onTap: () {
                                  Navigator.pop(context);
                                  ctrl.goToPage(pageNumber: b);
                                },
                              ),
                          ]),
                    AnnotationsSummaryTab(
                      pdfName: curFile.name,
                      bookmarks: bookmarks,
                      pagesItems: pagesItems,
                      onJumpToPage: (pn) => ctrl.goToPage(pageNumber: pn),
                    ),
                  ]);
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _goto() async {
    final s = await askText(context, t('goto'), hint: '1 - ${_doc?.pages.length ?? '?'}');
    final n = int.tryParse(s ?? '');
    if (n != null) ctrl.goToPage(pageNumber: n);
  }

  // ── Inline Gesture Handlers (ONLY onTapUp + onScale*, NEVER onPan*) ──

  Offset _norm(Offset local, Size s) =>
      Offset((local.dx / s.width).clamp(0.0, 1.0), (local.dy / s.height).clamp(0.0, 1.0));

  Future<void> _openExistingNote(int pageIdx, AnnItem item) async {
    final updated = await showNoteEditorSheet(context, existing: item.note);
    if (updated == null || !mounted) return;
    _pushUndo();
    item.note = updated;
    item.color = updated.cardColor;
    _repaint();
    _scheduleAutoSave();
  }

  Future<void> _placeNoteAtCenter() async {
    final created = await showNoteEditorSheet(context);
    if (created == null || !mounted) return;
    final pageIdx = (page - 1).clamp(0, math.max(0, (_doc?.pages.length ?? 1) - 1)).toInt();
    _pushUndo();
    final item = AnnItem(
      id: nextAnnId(),
      type: AnnType.note,
      color: created.cardColor,
      pos: const Offset(0.5, 0.5),
      note: created,
    );
    setState(() {
      _listOf(pageIdx).add(item);
      selectedId = item.id;
      selectedPageIdx = pageIdx;
      tool = EditTool.select;
    });
    _repaint();
    _scheduleAutoSave();
  }

  Future<void> _handleAddImageTap() async {
    final created = await showAddImageSettingsDialog(context);
    if (created == null || !mounted) return;
    final pageIdx = (page - 1).clamp(0, math.max(0, (_doc?.pages.length ?? 1) - 1)).toInt();
    _pushUndo();
    setState(() {
      _listOf(pageIdx).add(created);
      selectedId = created.id;
      selectedPageIdx = pageIdx;
      tool = EditTool.select;
    });
    _repaint();
    _scheduleAutoSave();
  }

  Future<void> _handleAddPageTap() async {
    await _flushAutoSaveAndBump();
    if (!mounted) return;
    final path = _sessionCopyPath ?? curFile.path;
    final target = (_sessionMode != null && !isViewOnly) ? await _resolveSessionTarget() : null;
    if (!mounted) return;
    final res = await addPageToPdfDialog(
      context,
      path,
      doc: _doc,
      currentPage: page,
      forcedViewOnly: _curForcedViewOnly,
      existingTarget: target,
    );
    if (res == null || !mounted) return;
    _applySavedPath(res.$1);
    final jumpPage = res.$2;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ctrl.isReady) {
        ctrl.goToPage(pageNumber: jumpPage);
      }
    });
  }

  Future<void> _editSelectedNoteOrImage() async {
    final sel = _selectedItem;
    final pi = selectedPageIdx;
    if (sel == null || pi == null) return;
    if (sel.type == AnnType.note) {
      await _openExistingNote(pi, sel);
    } else if (sel.type == AnnType.image) {
      final edited = await showAddImageSettingsDialog(context, existing: sel);
      if (edited != null && mounted) {
        _pushUndo();
        final list = _listOf(pi);
        final idx = list.indexWhere((x) => x.id == sel.id);
        if (idx >= 0) list[idx] = edited;
        _repaint();
        _scheduleAutoSave();
      }
    }
  }

  void _rotateSelectedImage() {
    final sel = _selectedItem;
    if (sel == null || sel.type != AnnType.image) return;
    _pushUndo();
    sel.quarterTurns = (sel.quarterTurns + 1) % 4;
    _repaint();
    _scheduleAutoSave();
  }

  void _showBarDockSheet() {
    Widget dockRow(String title, BarDock current, ValueChanged<BarDock> onPick) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in [
                (BarDock.top, Icons.border_top_rounded, tr('أعلى', 'Top')),
                (BarDock.bottom, Icons.border_bottom_rounded, tr('أسفل', 'Bottom')),
                (BarDock.right, Icons.border_right_rounded, tr('اليمين', 'Right')),
                (BarDock.left, Icons.border_left_rounded, tr('اليسار', 'Left')),
              ])
                ChoiceChip(
                  avatar: Icon(d.$2, size: 18),
                  label: Text(d.$3),
                  selected: current == d.$1,
                  onSelected: (_) => onPick(d.$1),
                ),
            ]),
          ],
        );

    showModalBottomSheet(
      context: context,
      builder: (b) => SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([AppState.pdfBarDock, AppState.editBarDock]),
          builder: (_, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.open_with_rounded, color: Colors.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(tr('تغيير مكان الأشرطة في PDF', 'PDF bar positions'), style: const TextStyle(fontSize: 16.5)),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
              ]),
              const Divider(),
              dockRow(
                tr('مكان شريط التحكم الرئيسي (تعديل / تراجع / حفظ / أدوات)', 'Main action bar position'),
                AppState.pdfBarDock.value,
                (d) {
                  AppState.setPdfBarDock(d);
                  notifyCmd(b, tr('تم نقل شريط التحكم الرئيسي', 'Main bar moved'), icon: Icons.open_with_rounded);
                },
              ),
              const SizedBox(height: 16),
              dockRow(
                tr('مكان شريط أدوات التعديل (قلم / نص / ملاحظة / ...)', 'Editing toolbar position'),
                AppState.editBarDock.value,
                (d) {
                  AppState.setEditBarDock(d);
                  notifyCmd(b, tr('تم نقل شريط أدوات التعديل', 'Editing bar moved'), icon: Icons.open_with_rounded);
                },
              ),
              const SizedBox(height: 8),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _handlePageTap(int pageIdx, TapUpDetails d, Size s) async {
    if (_immersiveFullscreen) {
      _setFullscreen(false);
      return;
    }
    final n = _norm(d.localPosition, s);
    final list = _listOf(pageIdx);
    if (tool == EditTool.text) {
      final created = await showTextAnnotationDialog(context, defaultColor: color);
      if (created != null && mounted) {
        _pushUndo();
        created.pos = n;
        setState(() {
          _listOf(pageIdx).add(created);
          selectedId = created.id;
          selectedPageIdx = pageIdx;
          tool = EditTool.select;
        });
        _repaint();
        _scheduleAutoSave();
      }
    } else if (tool == EditTool.note) {
      final created = await showNoteEditorSheet(context);
      if (created != null && mounted) {
        _pushUndo();
        final item = AnnItem(
          id: nextAnnId(),
          type: AnnType.note,
          color: created.cardColor,
          pos: n,
          note: created,
        );
        setState(() {
          _listOf(pageIdx).add(item);
          selectedId = item.id;
          selectedPageIdx = pageIdx;
          tool = EditTool.select;
        });
        _repaint();
        _scheduleAutoSave();
      }
    } else if (tool == EditTool.sign) {
      if (lastSig == null) {
        final ok = await showSignatureDialog(context);
        if (!ok || !mounted) return;
      }
      _pushUndo();
      final item = AnnItem(
        id: nextAnnId(),
        type: AnnType.sign,
        color: lastSigColor,
        sig: lastSig!.map((st) => List<Offset>.from(st)).toList(),
        pos: n,
        scale: 1.0,
      );
      setState(() {
        _listOf(pageIdx).add(item);
        selectedId = item.id;
        selectedPageIdx = pageIdx;
        tool = EditTool.select;
      });
      _repaint();
      _scheduleAutoSave();
    } else if (tool == EditTool.select) {
      final hit = hitTestAnnotation(list, n, s);
      if (hit != null && hit.type == AnnType.note && selectedId == hit.id && selectedPageIdx == pageIdx) {
        await _openExistingNote(pageIdx, hit);
        return;
      }
      if (hit == null && selectedId == null && AppState.tapPdfFullscreen.value) {
        _setFullscreen(true);
        return;
      }
      setState(() {
        selectedId = hit?.id;
        selectedPageIdx = hit == null ? null : pageIdx;
      });
      _repaint();
    } else if (tool == EditTool.eraser) {
      final hit = hitTestAnnotation(list, n, s);
      if (hit != null) {
        _pushUndo();
        list.removeWhere((x) => x.id == hit.id);
        _repaint();
        _scheduleAutoSave();
      }
    }
  }

  void _handleScaleStart(int pageIdx, ScaleStartDetails d, Size s) {
    _pendingUndoPushed = false;
    _multiTouchScrolling = false;
    _didModifyInScale = false;
    if (d.pointerCount >= 2) {
      _multiTouchScrolling = true;
      return;
    }
    final n = _norm(d.localFocalPoint, s);
    _activePageIdx = pageIdx;
    if (_sPenActive && _sPenMode == StylusMode.laser) {
      _laserByPage.putIfAbsent(pageIdx, () => []).add(LaserTrailPoint(n, DateTime.now()));
      _ensureLaserTimer();
      _repaint();
      return;
    }
    if (tool == EditTool.pan ||
        tool == EditTool.text ||
        tool == EditTool.sign ||
        tool == EditTool.stamp ||
        tool == EditTool.note ||
        tool == EditTool.addImg ||
        tool == EditTool.addPage) {
      return;
    }
    final list = _listOf(pageIdx);

    if (tool == EditTool.eraser || _isSideEraserDown) {
      final hit = hitTestAnnotation(list, n, s);
      if (hit != null) {
        _pushUndo();
        _pendingUndoPushed = true;
        _didModifyInScale = true;
        list.removeWhere((x) => x.id == hit.id);
        _repaint();
      }
      return;
    }

    if (tool == EditTool.select) {
      final hit = hitTestAnnotation(list, n, s);
      if (hit != null) {
        _pushUndo();
        _pendingUndoPushed = true;
        _didModifyInScale = true;
        setState(() {
          selectedId = hit.id;
          selectedPageIdx = pageIdx;
          _activeItem = hit;
          _dragLastNorm = n;
        });
        _repaint();
      } else {
        setState(() {
          selectedId = null;
          selectedPageIdx = null;
        });
        _repaint();
      }
      return;
    }

    _pushUndo();
    _pendingUndoPushed = true;
    _didModifyInScale = true;
    final AnnItem it;
    switch (tool) {
      case EditTool.pen:
        it = AnnItem(
          id: nextAnnId(),
          type: AnnType.pen,
          pts: [n],
          pressures: [_lastPointerPressure],
          color: color,
          strokeW: strokeW,
          opacity: opacity,
        );
      case EditTool.highlight:
        it = AnnItem(
          id: nextAnnId(),
          type: AnnType.highlight,
          pts: highlightStraight ? [n, n] : [n],
          color: highlightColor,
          strokeW: highlightW,
          opacity: opacity,
        );
      case EditTool.underline:
        it = AnnItem(
          id: nextAnnId(),
          type: AnnType.underline,
          pts: [n, n],
          color: color,
          strokeW: strokeW,
          opacity: opacity,
        );
      case EditTool.strikeout:
        it = AnnItem(
          id: nextAnnId(),
          type: AnnType.strikeout,
          pts: [n, n],
          color: color,
          strokeW: strokeW,
          opacity: opacity,
        );
      case EditTool.redact:
        it = AnnItem(
          id: nextAnnId(),
          type: AnnType.redact,
          pts: [n, n],
          color: Colors.black,
          opacity: 1.0,
        );
      case EditTool.whiteout:
        it = AnnItem(id: nextAnnId(), type: AnnType.whiteout, pts: [n, n], color: whiteoutColor, bgColor: whiteoutColor);
      case EditTool.shape:
        final annT = switch (shapeKind) {
          ShapeKind.rect => AnnType.rect,
          ShapeKind.oval => AnnType.oval,
          ShapeKind.line => AnnType.line,
          ShapeKind.arrow => AnnType.arrow,
        };
        it = AnnItem(id: nextAnnId(), type: annT, pts: [n, n], color: color, strokeW: strokeW, opacity: opacity, filled: shapeFilled);
      default:
        return;
    }
    _activeItem = it;
    list.add(it);
    _repaint();
  }

  void _handleScaleUpdate(int pageIdx, ScaleUpdateDetails d, Size s) {
    if (d.pointerCount >= 2 || _multiTouchScrolling) {
      if (!_multiTouchScrolling) {
        _multiTouchScrolling = true;
        final act = _activeItem;
        final ap = _activePageIdx;
        if (act != null && ap != null && tool != EditTool.select && (act.type == AnnType.pen || act.type == AnnType.highlight) && act.pts.length < 5) {
          _listOf(ap).removeWhere((x) => x.id == act.id);
          if (_pendingUndoPushed && _undoStack.isNotEmpty) {
            _undoStack.removeLast();
            _dirty = pagesItems.values.any((l) => l.isNotEmpty);
          }
          _activeItem = null;
          _pendingUndoPushed = false;
          _didModifyInScale = false;
          _repaint();
          setState(() {});
        }
      }
      if (ctrl.isReady) {
        final m = ctrl.value.clone();
        m.x += d.focalPointDelta.dx;
        m.y += d.focalPointDelta.dy;
        ctrl.value = m;
      }
      return;
    }

    final n = _norm(d.localFocalPoint, s);
    final pi = _activePageIdx ?? pageIdx;
    if (_sPenActive && _sPenMode == StylusMode.laser) {
      _laserByPage.putIfAbsent(pi, () => []).add(LaserTrailPoint(n, DateTime.now()));
      _ensureLaserTimer();
      _repaint();
      return;
    }
    final list = _listOf(pi);
    if (tool == EditTool.eraser || _isSideEraserDown) {
      final hit = hitTestAnnotation(list, n, s);
      if (hit != null) {
        if (!_pendingUndoPushed) {
          _pushUndo();
          _pendingUndoPushed = true;
        }
        _didModifyInScale = true;
        list.removeWhere((x) => x.id == hit.id);
        _repaint();
      }
      return;
    }

    final act = _activeItem;
    if (act == null) return;
    if (tool == EditTool.select && _dragLastNorm != null) {
      final delta = n - _dragLastNorm!;
      _dragLastNorm = n;
      _didModifyInScale = true;
      if (act.type == AnnType.text ||
          act.type == AnnType.stamp ||
          act.type == AnnType.sign ||
          act.type == AnnType.image ||
          act.type == AnnType.note) {
        act.pos = Offset((act.pos.dx + delta.dx).clamp(0.0, 1.0), (act.pos.dy + delta.dy).clamp(0.0, 1.0));
      } else if (act.quads != null && act.quads!.isNotEmpty) {
        for (var i = 0; i < act.quads!.length; i++) {
          act.quads![i] = act.quads![i].shift(delta);
        }
      } else {
        for (var i = 0; i < act.pts.length; i++) {
          act.pts[i] = Offset((act.pts[i].dx + delta.dx).clamp(0.0, 1.0), (act.pts[i].dy + delta.dy).clamp(0.0, 1.0));
        }
      }
      _repaint();
      return;
    }

    if (act.type == AnnType.pen) {
      act.pts.add(n);
      act.pressures?.add(_lastPointerPressure);
    } else if (act.type == AnnType.highlight && !highlightStraight) {
      act.pts.add(n);
    } else if (act.pts.length >= 2) {
      act.pts[1] = n;
    }
    _didModifyInScale = true;
    _repaint();
  }

  void _handleScaleEnd(ScaleEndDetails _) {
    final modified = _didModifyInScale && !_multiTouchScrolling;
    _activeItem = null;
    _activePageIdx = null;
    _dragLastNorm = null;
    _pendingUndoPushed = false;
    _multiTouchScrolling = false;
    _didModifyInScale = false;
    if (modified) _scheduleAutoSave();
  }

  Future<void> _onSignBtnTap() async {
    if (lastSig == null) {
      final ok = await showSignatureDialog(context);
      if (!ok || !mounted) return;
    }
    setState(() {
      tool = EditTool.sign;
      selectedId = null;
      selectedPageIdx = null;
    });
    _repaint();
  }

  Future<void> _onNewSignature() async {
    final ok = await showSignatureDialog(context);
    if (ok && mounted) {
      setState(() => tool = EditTool.sign);
    }
  }

  void _onStampBtnTap() {
    setState(() {
      tool = EditTool.stamp;
      selectedId = null;
      selectedPageIdx = null;
    });
    _repaint();
  }

  void _placeStamp(String text, Color col) {
    final pageIdx = (page - 1).clamp(0, math.max(0, (_doc?.pages.length ?? 1) - 1)).toInt();
    _pushUndo();
    final item = AnnItem(
      id: nextAnnId(),
      type: AnnType.stamp,
      text: text,
      color: col,
      fontSize: 0.042,
      pos: const Offset(0.5, 0.5),
    );
    setState(() {
      _listOf(pageIdx).add(item);
      selectedId = item.id;
      selectedPageIdx = pageIdx;
      tool = EditTool.select;
    });
    _repaint();
    _scheduleAutoSave();
  }

  Future<void> _onCustomStamp() async {
    final txt = await askText(context, tr('نص الختم', 'Stamp text'));
    if (txt != null && txt.trim().isNotEmpty && mounted) {
      _placeStamp(txt.trim(), color);
    }
  }

  Future<void> _onClearCurPage() async {
    final pageIdx = (page - 1).clamp(0, math.max(0, (_doc?.pages.length ?? 1) - 1)).toInt();
    if (_listOf(pageIdx).isEmpty) return;
    final ok = await confirmCmd(
      context,
      title: tr('مسح تعديلات الصفحة $page', 'Clear page $page edits'),
      desc: tr('يمكنك التراجع عن المسح بزر التراجع.', 'You can undo this clear.'),
      icon: Icons.delete_sweep,
      danger: true,
      confirmLabel: tr('مسح', 'Clear'),
    );
    if (!ok || !mounted) return;
    _pushUndo();
    setState(() {
      _listOf(pageIdx).clear();
      if (selectedPageIdx == pageIdx) {
        selectedId = null;
        selectedPageIdx = null;
      }
    });
    _repaint();
    _scheduleAutoSave();
  }

  Widget _ttsControlBar() {
    final tts = TtsController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([tts.speaking, tts.rate]),
      builder: (_, _) => SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Row(children: [
            IconButton(
              icon: const Icon(Icons.skip_previous),
              onPressed: page > 1
                  ? () {
                      final prev = page - 1;
                      ctrl.goToPage(pageNumber: prev);
                      setState(() => page = prev);
                      _readCurrentPage();
                    }
                  : null,
            ),
            IconButton.filled(
              icon: Icon(tts.speaking.value ? Icons.stop : Icons.play_arrow),
              onPressed: () => tts.speaking.value ? tts.stop() : _readCurrentPage(),
            ),
            IconButton(
              icon: const Icon(Icons.skip_next),
              onPressed: _doc != null && page < _doc!.pages.length
                  ? () {
                      final next = page + 1;
                      ctrl.goToPage(pageNumber: next);
                      setState(() => page = next);
                      _readCurrentPage();
                    }
                  : null,
            ),
            const SizedBox(width: 6),
            Expanded(child: Text('${t('page')} $page / ${_doc?.pages.length ?? '?'}', overflow: TextOverflow.ellipsis)),
            ActionChip(
              label: Text('${tts.rate.value}x'),
              onPressed: () {
                tts.cycleRate();
                if (tts.speaking.value) _readCurrentPage();
              },
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () async {
                await tts.stop();
                if (mounted) setState(() => showTtsBar = false);
              },
            ),
          ]),
        ),
      ),
    );
  }

  Widget _mainActionBar({bool vertical = false, BarDock dock = BarDock.top}) {
    final cs = Theme.of(context).colorScheme;
    final canSave = _dirty || _hasJournalChanges || _autoSaveError;

    if (vertical) {
      Widget vBtn(IconData icon, String label, VoidCallback? onTap, {Color? bg, Color? fg}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5, horizontal: 4),
            child: Material(
              color: bg ?? cs.surface,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: bg != null ? bg.withValues(alpha: 0.7) : cs.outlineVariant,
                    ),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 19, color: fg ?? (onTap == null ? Colors.grey : cs.onSurface)),
                    const SizedBox(height: 1),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 9.5, color: fg ?? (onTap == null ? Colors.grey : cs.onSurface)),
                    ),
                  ]),
                ),
              ),
            ),
          );

      return Container(
        width: 72,
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              vBtn(
                editing ? Icons.check : Icons.edit,
                editing ? tr('قراءة', 'Done') : tr('تعديل', 'Edit'),
                _toggleEditMode,
                bg: editing ? Colors.green.shade700 : Colors.blue,
                fg: Colors.white,
              ),
              vBtn(
                Icons.draw_rounded,
                'S Pen',
                _toggleSPen,
                bg: _sPenActive ? const Color(0xFF0288D1) : null,
                fg: _sPenActive ? Colors.white : const Color(0xFF0288D1),
              ),
              vBtn(Icons.undo, tr('تراجع', 'Undo'), _undoStack.isEmpty ? null : _undo),
              vBtn(Icons.redo, tr('إعادة', 'Redo'), _redoStack.isEmpty ? null : _redo),
              vBtn(
                _autoSaveError ? Icons.error_outline : Icons.save,
                tr('حفظ', 'Save'),
                canSave ? _saveEdits : null,
                bg: canSave ? Colors.orange.shade800 : null,
                fg: canSave ? Colors.white : null,
              ),
              ValueListenableBuilder<bool>(
                valueListenable: AppState.autoSavePdf,
                builder: (_, autoOn, _) => vBtn(
                  _autoSaveError
                      ? Icons.sync_problem
                      : autoOn
                          ? Icons.cloud_done
                          : Icons.cloud_off,
                  autoOn ? tr('تلقائي ✓', 'Auto ✓') : tr('تلقائي', 'Auto'),
                  () {
                    final next = !autoOn;
                    AppState.setAutoSavePdf(next);
                    if (next && (_dirty || _hasJournalChanges)) _scheduleAutoSave();
                  },
                  fg: _autoSaveError
                      ? Colors.red
                      : autoOn
                          ? Colors.green.shade700
                          : Colors.grey,
                ),
              ),
              vBtn(Icons.apps, tr('أدوات', 'Tools'), _showVisualToolsSheet),
              vBtn(Icons.open_with_rounded, tr('مكان', 'Dock'), _showBarDockSheet, fg: cs.primary),
            ]),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(
          bottom: dock == BarDock.top ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
          top: dock == BarDock.bottom ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
        ),
      ),
      child: SafeArea(
        top: false,
        bottom: dock == BarDock.bottom && !editing && !showTtsBar,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: editing ? Colors.green.shade700 : Colors.blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 36),
              ),
              icon: Icon(editing ? Icons.check : Icons.edit, size: 18),
              label: Text(editing ? tr('قراءة', 'Done') : tr('تعديل', 'Edit')),
              onPressed: _toggleEditMode,
            ),
            const SizedBox(width: 6),
            _sPenActive
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0288D1),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      minimumSize: const Size(0, 36),
                    ),
                    icon: const Icon(Icons.draw_rounded, size: 18),
                    label: Text(tr('قلم S Pen ✓', 'S Pen ✓')),
                    onPressed: _toggleSPen,
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0288D1),
                      side: const BorderSide(color: Color(0xFF0288D1), width: 1.4),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      minimumSize: const Size(0, 36),
                    ),
                    icon: const Icon(Icons.draw_rounded, size: 18),
                    label: Text(tr('قلم S Pen', 'S Pen')),
                    onPressed: _toggleSPen,
                  ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 36),
              ),
              icon: const Icon(Icons.undo, size: 18),
              label: Text(tr('تراجع', 'Undo')),
              onPressed: _undoStack.isEmpty ? null : _undo,
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 36),
              ),
              icon: const Icon(Icons.redo, size: 18),
              label: Text(tr('إعادة', 'Redo')),
              onPressed: _redoStack.isEmpty ? null : _redo,
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: canSave ? Colors.orange.shade800 : null,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 36),
              ),
              icon: Icon(_autoSaveError ? Icons.error_outline : Icons.save, size: 18),
              label: Text(tr('حفظ', 'Save')),
              onPressed: canSave ? _saveEdits : null,
            ),
            const SizedBox(width: 6),
            ValueListenableBuilder<bool>(
              valueListenable: AppState.autoSavePdf,
              builder: (_, autoOn, _) => FilterChip(
                visualDensity: VisualDensity.compact,
                selected: autoOn,
                showCheckmark: false,
                avatar: _autoSaving
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(
                        _autoSaveError
                            ? Icons.sync_problem
                            : autoOn
                                ? Icons.cloud_done
                                : Icons.cloud_off,
                        size: 16,
                        color: _autoSaveError
                            ? Colors.red
                            : autoOn
                                ? Colors.green.shade700
                                : Colors.grey,
                      ),
                label: Text(
                  _autoSaving
                      ? tr('حفظ...', 'Saving...')
                      : autoOn
                          ? tr('حفظ تلقائي ✓', 'Auto-save ✓')
                          : tr('حفظ تلقائي', 'Auto-save'),
                  style: const TextStyle(fontSize: 11.5),
                ),
                onSelected: (v) {
                  AppState.setAutoSavePdf(v);
                  if (v && (_dirty || _hasJournalChanges)) {
                    _scheduleAutoSave();
                  }
                  notifyCmd(
                    context,
                    v
                        ? tr('تم تفعيل الحفظ التلقائي بعد كل تعديل', 'Auto-save enabled')
                        : tr('تم إيقاف الحفظ التلقائي (الحفظ اليدوي)', 'Auto-save turned off'),
                    icon: v ? Icons.cloud_done : Icons.cloud_off,
                  );
                },
              ),
            ),
            const SizedBox(width: 6),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 36),
              ),
              icon: const Icon(Icons.apps, size: 18),
              label: Text(tr('أدوات', 'Tools')),
              onPressed: _showVisualToolsSheet,
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: tr('تغيير مكان الشريط (فوق / تحت / يمين / يسار)', 'Move bar position'),
              icon: Icon(Icons.open_with_rounded, size: 20, color: cs.primary),
              onPressed: _showBarDockSheet,
            ),
          ]),
        ),
      ),
    );
  }

  InlineEditBottomPanel _buildEditPanel(BarDock dock, bool curPageHasEdits) => InlineEditBottomPanel(
        tool: tool,
        shapeKind: shapeKind,
        shapeFilled: shapeFilled,
        highlightStraight: highlightStraight,
        color: color,
        highlightColor: highlightColor,
        whiteoutColor: whiteoutColor,
        strokeW: strokeW,
        highlightW: highlightW,
        opacity: opacity,
        selectedItem: _selectedItem,
        curPageHasEdits: curPageHasEdits,
        dock: dock,
        onSelectTool: (tl) => setState(() {
          tool = tl;
          if (tl != EditTool.select) {
            selectedId = null;
            selectedPageIdx = null;
          }
          _repaint();
        }),
        onShapeKind: (sk) => setState(() => shapeKind = sk),
        onShapeFilled: (v) => setState(() => shapeFilled = v),
        onHighlightStraight: (v) => setState(() => highlightStraight = v),
        onColor: (c) => setState(() => color = c),
        onHighlightColor: (c) => setState(() => highlightColor = c),
        onWhiteoutColor: (c) => setState(() => whiteoutColor = c),
        onStrokeW: (v) => setState(() => strokeW = v),
        onHighlightW: (v) => setState(() => highlightW = v),
        onOpacity: (v) => setState(() => opacity = v),
        onSignTap: _onSignBtnTap,
        onNewSignature: _onNewSignature,
        onSigColor: (c) => setState(() => lastSigColor = c),
        onStampTap: _onStampBtnTap,
        onStampPreset: _placeStamp,
        onCustomStamp: _onCustomStamp,
        onAddImageTap: _handleAddImageTap,
        onAddPageTap: _handleAddPageTap,
        onPlaceNoteCenter: _placeNoteAtCenter,
        onEditSelectedNoteOrImage: _editSelectedNoteOrImage,
        onRotateSelectedImage: _rotateSelectedImage,
        onChangeDock: _showBarDockSheet,
        onClearPage: _onClearCurPage,
        onEditSelectedText: () async {
          final sel = _selectedItem;
          final pi = selectedPageIdx;
          if (sel == null || pi == null) return;
          final edited = await showTextAnnotationDialog(context, existing: sel);
          if (edited != null && mounted) {
            _pushUndo();
            final list = _listOf(pi);
            final idx = list.indexWhere((x) => x.id == sel.id);
            if (idx >= 0) list[idx] = edited;
            _repaint();
            _scheduleAutoSave();
          }
        },
        onFontSelected: (fam) {
          final sel = _selectedItem;
          if (sel == null) return;
          _pushUndo();
          sel.fontFamily = fam;
          _repaint();
          _scheduleAutoSave();
        },
        onScaleSelected: (delta) {
          final sel = _selectedItem;
          if (sel == null) return;
          _pushUndo();
          sel.scale = (sel.scale + delta).clamp(0.4, 3.0);
          _repaint();
          _scheduleAutoSave();
        },
        onColorSelected: (c) {
          final sel = _selectedItem;
          if (sel == null) return;
          _pushUndo();
          sel.color = c;
          _repaint();
          _scheduleAutoSave();
        },
        onDuplicateSelected: () {
          final sel = _selectedItem;
          final pi = selectedPageIdx;
          if (sel == null || pi == null) return;
          _pushUndo();
          final dup = AnnItem(
            id: nextAnnId(),
            type: sel.type,
            pts: sel.pts.map((q) => Offset((q.dx + 0.03).clamp(0, 1), (q.dy + 0.03).clamp(0, 1))).toList(),
            color: sel.color,
            bgColor: sel.bgColor,
            strokeW: sel.strokeW,
            opacity: sel.opacity,
            text: sel.text,
            fontFamily: sel.fontFamily,
            fontSize: sel.fontSize,
            bold: sel.bold,
            italic: sel.italic,
            underline: sel.underline,
            filled: sel.filled,
            align: sel.align,
            pos: Offset((sel.pos.dx + 0.04).clamp(0, 1), (sel.pos.dy + 0.04).clamp(0, 1)),
            scale: sel.scale,
            sig: sel.sig?.map((st) => List<Offset>.from(st)).toList(),
            imagePath: sel.imagePath,
            imgAspect: sel.imgAspect,
            quarterTurns: sel.quarterTurns,
            borderRadius: sel.borderRadius,
            hasBorder: sel.hasBorder,
            note: sel.note?.clone(),
          );
          _listOf(pi).add(dup);
          setState(() => selectedId = dup.id);
          _repaint();
          _scheduleAutoSave();
        },
        onDeleteSelected: () {
          final sel = _selectedItem;
          final pi = selectedPageIdx;
          if (sel == null || pi == null) return;
          _pushUndo();
          _listOf(pi).removeWhere((x) => x.id == sel.id);
          setState(() {
            selectedId = null;
            selectedPageIdx = null;
          });
          _repaint();
          _scheduleAutoSave();
        },
      );

  @override
  Widget build(BuildContext context) {
    final total = _doc?.pages.length;
    final curPageHasEdits = (pagesItems[(page - 1).clamp(0, 99999)]?.isNotEmpty ?? false);
    final needFlushOnPop = _autoSaving || _hasJournalChanges || (_dirty && AppState.autoSavePdf.value);
    final needPromptOnPop = _dirty && !AppState.autoSavePdf.value;
    final isLaserMode = _sPenActive && _sPenMode == StylusMode.laser;
    final isSelectTextMode = _sPenActive && _sPenMode == StylusMode.selectText;
    final isNavMode = _sPenActive && _sPenMode == StylusMode.navigate;

    // Fixes pdfrx's desktop-style S Pen drag-to-select bug!
    // NOTE: pdfrx PdfTextSelectionParams.== omits `enabled`, so we vary
    // enableSelectionHandles & showContextMenuAutomatically across states.
    final PdfTextSelectionParams textSelParams = isNavMode
        ? const PdfTextSelectionParams(
            enabled: false,
            enableSelectionHandles: false,
            showContextMenuAutomatically: false,
          )
        : isSelectTextMode
            ? PdfTextSelectionParams(
                enabled: true,
                enableSelectionHandles: false,
                showContextMenuAutomatically: true,
                onTextSelectionChange: _onPdfSelectionChanged,
              )
            : PdfTextSelectionParams(
                enabled: true,
                enableSelectionHandles: true,
                showContextMenuAutomatically: true,
                onTextSelectionChange: _onPdfSelectionChanged,
              );

    return ListenableBuilder(
      listenable: Listenable.merge([
        AppState.pdfBarDock,
        AppState.editBarDock,
        AppState.stylusPalmRejection,
        AppState.stylusHoverCursor,
        AppState.pdfViewLayout,
        AppState.pdfReadingTheme,
        AppState.pdfLockHorizontal,
        AppState.pdfTwoPageCover,
      ]),
      builder: (_, _) {
        final pdfDock = AppState.pdfBarDock.value;
        final editDock = AppState.editBarDock.value;
        final viewLayout = AppState.pdfViewLayout.value;
        final rTheme = AppState.pdfReadingTheme.value;
        final lockHoriz = AppState.pdfLockHorizontal.value;
        final twoPageCover = AppState.pdfTwoPageCover.value;
        final hasPendingRedact = pagesItems.values.any((l) => l.any((x) => x.type == AnnType.redact));
        final editPanel = editing ? _buildEditPanel(editDock, curPageHasEdits) : null;
        final sideContext = editing && editPanel != null && (editDock == BarDock.left || editDock == BarDock.right);
        final activePenColor = isLaserMode
            ? _laserColor
            : (tool == EditTool.highlight ? highlightColor : color);
        final activePenW = tool == EditTool.highlight ? (highlightW * 550) : (strokeW * 900);

        final PdfPageLayoutStrategy layoutStrategy = switch (viewLayout) {
          PdfViewLayout.horizontalBook => const SequentialPagesLayout(
              scrollDirection: Axis.horizontal,
              fitMode: PdfFitMode.fit,
            ),
          PdfViewLayout.horizontalContinuous => const SequentialPagesLayout(
              scrollDirection: Axis.horizontal,
              fitMode: PdfFitMode.none,
            ),
          PdfViewLayout.twoPageSpread => FacingPagesLayout(
              coverPage: twoPageCover,
              rightToLeft: AppState.lang.value == 'ar',
              fitMode: PdfFitMode.fit,
            ),
          PdfViewLayout.verticalContinuous => const SequentialPagesLayout(),
        };
        final pageColorFilter = night
            ? colorFilterForReadingTheme(PdfReadingTheme.night)
            : colorFilterForReadingTheme(rTheme);

        return PopScope(
          canPop: widget.embeddedInWorkspace || (!needFlushOnPop && !needPromptOnPop),
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop || widget.embeddedInWorkspace) return;
            if (AppState.autoSavePdf.value || !needPromptOnPop) {
              await _flushAutoSaveAndBump();
              if (context.mounted) Navigator.pop(context);
              return;
            }
            final leave = await confirmCmd(
              context,
              title: tr('تعديلات غير محفوظة', 'Unsaved edits'),
              desc: tr('لديك تعديلات لم تُحفظ بعد. هل تريد الخروج بدون حفظ؟', 'Leave without saving?'),
              icon: Icons.warning_amber_rounded,
              force: true,
              danger: true,
              confirmLabel: tr('خروج', 'Leave'),
            );
            if (leave && context.mounted) {
              await PdfEditJournal.delete(curFile.path);
              if (context.mounted) Navigator.pop(context);
            }
          },
          child: Scaffold(
            appBar: _immersiveFullscreen
                ? null
                : AppBar(
                    title: searching
                        ? TextField(
                            controller: qc,
                            autofocus: true,
                            decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                            onSubmitted: (v) => v.isEmpty ? searcher.resetTextSearch() : searcher.startTextSearch(v),
                          )
                        : Row(children: [
                            Expanded(
                              child: Text(
                                '${curFile.name}  ($page${total != null ? '/$total' : ''})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (_checkedViewOnly && isViewOnly)
                              Container(
                                margin: const EdgeInsets.symmetric(horizontal: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.amber.shade800,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  tr('للعرض فقط', 'View only'),
                                  style: const TextStyle(color: Colors.white, fontSize: 10.5),
                                ),
                              ),
                          ]),
                    leading: searching
                        ? IconButton(
                            icon: const Icon(Icons.arrow_back),
                            onPressed: () {
                              searcher.resetTextSearch();
                              setState(() => searching = false);
                            },
                          )
                        : null,
                    actions: searching
                        ? [
                            if (searcher.matches.isNotEmpty)
                              Center(child: Text('${(searcher.currentIndex ?? -1) + 1}/${searcher.matches.length}')),
                            IconButton(icon: const Icon(Icons.keyboard_arrow_up), onPressed: () => searcher.goToPrevMatch()),
                            IconButton(icon: const Icon(Icons.keyboard_arrow_down), onPressed: () => searcher.goToNextMatch()),
                          ]
                        : [
                            IconButton(tooltip: t('search'), icon: const Icon(Icons.search), onPressed: () => setState(() => searching = true)),
                            IconButton(
                              tooltip: tr('أوضاع العرض وألوان الورق', 'Display & paper themes'),
                              icon: const Icon(Icons.chrome_reader_mode_outlined),
                              onPressed: () => showReadingModeSheet(context),
                            ),
                            IconButton(
                              tooltip: tr('الصفحات والفهرس والتعليقات', 'Pages, outline & notes'),
                              icon: const Icon(Icons.view_sidebar),
                              onPressed: _panel,
                            ),
                            IconButton(
                              tooltip: tr('قراءة صوتية', 'Read aloud'),
                              icon: Icon(showTtsBar ? Icons.stop_circle : Icons.record_voice_over),
                              onPressed: _toggleTts,
                            ),
                          ],
                  ),
            body: Column(children: [
              if (!_immersiveFullscreen && isExternalTempPath(curFile.path))
                IncomingExternalFileBanner(
                  filePath: curFile.path,
                  onSaved: (newPath) => _applySavedPath(newPath),
                ),
              if (!widget.embeddedInWorkspace && !_immersiveFullscreen && (_showTabBar || _openTabs.length > 1 || _splitFile != null))
                _buildTabsAndSplitStrip(),
              if (!_immersiveFullscreen && pdfDock == BarDock.top) _mainActionBar(dock: BarDock.top),
              if (!_immersiveFullscreen && _formFields.isNotEmpty)
                Container(
                  width: double.infinity,
                  color: Colors.blue.withValues(alpha: 0.12),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Row(children: [
                    const Icon(Icons.dynamic_form_rounded, size: 17, color: Colors.blue),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${tr('نموذج تفاعلي', 'Interactive Form')} (${_formFields.length})',
                        style: const TextStyle(fontSize: 12.5, color: Colors.blue),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _tool('forms'),
                      child: Text(tr('قائمة الحقول', 'All Fields'), style: const TextStyle(fontSize: 12)),
                    ),
                    if (_formsDirty)
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                        icon: const Icon(Icons.save, size: 15),
                        label: Text(tr('حفظ النموذج', 'Save Form'), style: const TextStyle(fontSize: 12)),
                        onPressed: _saveFormFields,
                      ),
                  ]),
                ),
              if (!_immersiveFullscreen && hasPendingRedact)
                Container(
                  width: double.infinity,
                  color: Colors.red.shade900,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Row(children: [
                    const Icon(Icons.security_rounded, size: 18, color: Colors.white),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr('مناطق طمس أمني غير مطبّقة بعد', 'Pending security redaction boxes'),
                        style: const TextStyle(fontSize: 12, color: Colors.white),
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _commitEditsToPdf(showSnack: true),
                      child: Text(tr('تطبيق الطمس النهائي', 'Apply Redaction'), style: const TextStyle(fontSize: 11.5)),
                    ),
                  ]),
                ),
              if (!_immersiveFullscreen && _sPenActive)
                StylusAdaptiveBar(
                  mode: _sPenMode,
                  onModeChanged: _applySPenMode,
                  color: activePenColor,
                  onColorChanged: (c) => setState(() {
                    if (isLaserMode) {
                      _laserColor = c;
                    } else if (tool == EditTool.highlight) {
                      highlightColor = c;
                    } else {
                      color = c;
                    }
                  }),
                  strokeWidth: tool == EditTool.highlight ? highlightW * 640 : strokeW * 1200,
                  onStrokeWidthChanged: (v) => setState(() {
                    if (tool == EditTool.highlight) {
                      highlightW = (v / 640).clamp(0.012, 0.06);
                    } else {
                      strokeW = (v / 1200).clamp(0.0015, 0.018);
                    }
                  }),
                  stylusDetected: _stylusSeenInSession,
                  canUndo: _undoStack.isNotEmpty,
                  canRedo: _redoStack.isNotEmpty,
                  onUndo: _undo,
                  onRedo: _redo,
                  onClear: curPageHasEdits ? _onClearCurPage : null,
                  onExportOrSave: (_dirty || _hasJournalChanges) ? _saveEdits : null,
                  exportLabel: tr('حفظ PDF', 'Save PDF'),
                  onClose: _toggleSPen,
                ),
              if (!_immersiveFullscreen && editPanel != null && editDock == BarDock.top) editPanel,
              Expanded(
                child: Row(
                  textDirection: TextDirection.ltr,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_immersiveFullscreen && pdfDock == BarDock.left)
                      _mainActionBar(vertical: true, dock: BarDock.left),
                    if (!_immersiveFullscreen && editPanel != null && editDock == BarDock.left) editPanel,
                    Expanded(
                      flex: _splitFile == null ? 1 : (_splitRatio * 100).round().clamp(25, 75),
                      child: Stack(children: [
                        Column(children: [
                          Expanded(
                            child: _swappingFile
                                ? Center(
                                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                                      const CircularProgressIndicator(),
                                      const SizedBox(height: 12),
                                      Text(tr('جاري تحديث وحفظ ملف PDF بأمان...', 'Safely updating PDF file...')),
                                    ]),
                                  )
                                : ValueListenableBuilder<int>(
                                    valueListenable: AppState.fileRev,
                                    builder: (_, _, _) {
                                      final rev = AppState.revOf(curFile.path);
                                      Widget viewer = PdfViewer(
                                        _docRef(),
                                        key: ValueKey('${curFile.path}:$rev'),
                                        controller: ctrl,
                                        initialPageNumber: page.clamp(1, 99999),
                                        params: PdfViewerParams(
                                          textSelectionParams: textSelParams,
                                          layoutStrategy: layoutStrategy,
                                          paging: viewLayout == PdfViewLayout.horizontalBook ? const PdfPaging() : null,
                                          panAxis: lockHoriz ? PanAxis.vertical : PanAxis.free,
                                          pageImageColorFilter: pageColorFilter,
                                          annotationRenderingMode: _hasEmbeddedVectorLayer
                                              ? PdfAnnotationRenderingMode.none
                                              : PdfAnnotationRenderingMode.annotationAndForms,
                                          linkHandlerParams: PdfLinkHandlerParams(
                                            enableAutoLinkDetection: true,
                                            laidOverPageOverlays: !editing && !_sPenActive,
                                            onLinkTap: _handlePdfLinkTap,
                                          ),
                                          pagePaintCallbacks: [searcher.pageTextMatchPaintCallback],
                                          onGeneralTap: (ctx, controller, details) {
                                            if (details.type != PdfViewerGeneralTapType.tap) return false;
                                            if (details.tapOn == PdfViewerPart.selectedText) return false;
                                            if (_immersiveFullscreen) {
                                              _setFullscreen(false);
                                              return true;
                                            }
                                            if (controller.isReady) {
                                              final rects = controller.layout.pageLayouts;
                                              final dp = details.documentPosition;
                                              for (var i = 0; i < rects.length; i++) {
                                                final r = rects[i];
                                                if (r.contains(dp)) {
                                                  final norm = Offset(
                                                    ((dp.dx - r.left) / r.width).clamp(0.0, 1.0),
                                                    ((dp.dy - r.top) / r.height).clamp(0.0, 1.0),
                                                  );
                                                  final hit = hitTestAnnotation(pagesItems[i] ?? const [], norm, r.size);
                                                  if (hit != null && hit.type == AnnType.note) {
                                                    _openExistingNote(i, hit);
                                                    return true;
                                                  }
                                                  break;
                                                }
                                              }
                                            }
                                            if (AppState.tapPdfFullscreen.value && (!editing || tool == EditTool.pan) && !isLaserMode) {
                                              _setFullscreen(true);
                                            }
                                            return false;
                                          },
                                          onDocumentChanged: (d) {
                                            _doc = d;
                                            if (d != null) {
                                              _detectViewOnly(d);
                                              PdfTabsSession.updatePageInfo(curFile.path, page: page, totalPages: d.pages.length);
                                              widget.onPageInfo?.call(page, d.pages.length);
                                            }
                                          },
                                          onPageChanged: (n) {
                                            if (n != null) {
                                              page = n;
                                              AppState.saveLastPage(curFile.path, n);
                                              PdfTabsSession.updatePageInfo(curFile.path, page: n, totalPages: _doc?.pages.length);
                                              widget.onPageInfo?.call(n, _doc?.pages.length);
                                              if (mounted) setState(() {});
                                            }
                                          },
                                          viewerOverlayBuilder: (context, size, handleLinkTap) {
                                            final totalPages = _doc?.pages.length ?? 0;
                                            Widget fadeWrap(Widget child) => ListenableBuilder(
                                                  listenable: Listenable.merge([_scrollBarActive, AppState.scrollbarAlways]),
                                                  builder: (_, _) {
                                                    final show = AppState.scrollbarAlways.value || _scrollBarActive.value;
                                                    return IgnorePointer(
                                                      ignoring: !show,
                                                      child: AnimatedOpacity(
                                                        opacity: show ? 1.0 : 0.0,
                                                        duration: const Duration(milliseconds: 220),
                                                        child: child,
                                                      ),
                                                    );
                                                  },
                                                );
                                            return [
                                              if (totalPages > 1)
                                                Positioned(
                                                  right: 12,
                                                  top: totalPages > 2 ? 36 : 12,
                                                  bottom: totalPages > 2 ? 36 : 12,
                                                  width: 3,
                                                  child: fadeWrap(
                                                    Container(
                                                      decoration: BoxDecoration(
                                                        color: Colors.grey.withValues(alpha: 0.25),
                                                        borderRadius: BorderRadius.circular(2),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              if (totalPages > 2)
                                                Positioned(
                                                  right: 4,
                                                  top: 4,
                                                  child: fadeWrap(
                                                    Material(
                                                      color: Colors.black.withValues(alpha: 0.5),
                                                      shape: const CircleBorder(),
                                                      child: InkWell(
                                                        customBorder: const CircleBorder(),
                                                        onTap: () {
                                                          _pingScrollbar();
                                                          ctrl.goToPage(pageNumber: 1);
                                                        },
                                                        child: const Padding(
                                                          padding: EdgeInsets.all(5),
                                                          child: Icon(Icons.keyboard_arrow_up, color: Colors.white, size: 18),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              if (totalPages > 2)
                                                Positioned(
                                                  right: 4,
                                                  bottom: 4,
                                                  child: fadeWrap(
                                                    Material(
                                                      color: Colors.black.withValues(alpha: 0.5),
                                                      shape: const CircleBorder(),
                                                      child: InkWell(
                                                        customBorder: const CircleBorder(),
                                                        onTap: () {
                                                          _pingScrollbar();
                                                          ctrl.goToPage(pageNumber: totalPages);
                                                        },
                                                        child: const Padding(
                                                          padding: EdgeInsets.all(5),
                                                          child: Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 18),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              if (totalPages > 1)
                                                PdfViewerScrollThumb(
                                                  controller: ctrl,
                                                  orientation: ScrollbarOrientation.right,
                                                  margin: 3,
                                                  thumbSize: const Size(48, 30),
                                                  thumbBuilder: (ctx, sz, pageNum, _) => fadeWrap(
                                                    Container(
                                                      decoration: BoxDecoration(
                                                        color: Colors.blue.withValues(alpha: 0.88),
                                                        borderRadius: BorderRadius.circular(15),
                                                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 4)],
                                                      ),
                                                      alignment: Alignment.center,
                                                      child: Text(
                                                        '${pageNum ?? page}/$totalPages',
                                                        style: const TextStyle(color: Colors.white, fontSize: 10.5),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ];
                                          },
                                          pageOverlaysBuilder: (ctx, pageRect, pdfPage) {
                                            final pageIdx = pdfPage.pageNumber - 1;
                                            final drawOverlay = isLaserMode || (editing && tool != EditTool.pan);
                                            final palmReject = AppState.stylusPalmRejection.value &&
                                                (_sPenActive || _stylusSeenInSession);

                                            final paintWidget = ValueListenableBuilder<int>(
                                              valueListenable: _paintRev,
                                              builder: (_, _, _) => Stack(fit: StackFit.expand, children: [
                                                CustomPaint(
                                                  painter: _PageAnnPainter(
                                                    pagesItems[pageIdx] ?? const [],
                                                    selectedPageIdx == pageIdx ? selectedId : null,
                                                    onAsyncAssetLoaded: _repaint,
                                                  ),
                                                  size: Size(pageRect.width, pageRect.height),
                                                ),
                                                CustomPaint(
                                                  painter: StylusHoverAndLaserPainter(
                                                    hoverLocalPos: _hoverPageIdx == pageIdx ? _hoverLocalPos : null,
                                                    cursorColor: activePenColor,
                                                    cursorRadius: activePenW.clamp(3.0, 18.0),
                                                    isEraserCursor: tool == EditTool.eraser || _isSideEraserDown,
                                                    isLaserCursor: isLaserMode,
                                                    laserPoints: _laserByPage[pageIdx] ?? const [],
                                                    laserColor: _laserColor,
                                                    showHover: AppState.stylusHoverCursor.value && (_sPenActive || _stylusSeenInSession),
                                                  ),
                                                  size: Size(pageRect.width, pageRect.height),
                                                ),
                                              ]),
                                            );

                                            return [
                                              Listener(
                                                behavior: HitTestBehavior.translucent,
                                                onPointerHover: (e) {
                                                  if (isStylusEvent(e) || _sPenActive) {
                                                    if (isStylusEvent(e) && !_stylusSeenInSession) {
                                                      setState(() => _stylusSeenInSession = true);
                                                    }
                                                    _hoverPageIdx = pageIdx;
                                                    _hoverLocalPos = e.localPosition;
                                                    _isSideEraserDown = isStylusEraserEvent(e);
                                                    _repaint();
                                                  }
                                                },
                                                onPointerDown: (e) {
                                                  if (isStylusEvent(e) && !_stylusSeenInSession) {
                                                    setState(() => _stylusSeenInSession = true);
                                                  }
                                                  _lastPointerPressure = normalizeStylusPressure(e);
                                                  _isSideEraserDown = isStylusEraserEvent(e);
                                                },
                                                onPointerMove: (e) {
                                                  _lastPointerPressure = normalizeStylusPressure(e);
                                                  _isSideEraserDown = isStylusEraserEvent(e);
                                                },
                                                onPointerUp: (_) {
                                                  _isSideEraserDown = false;
                                                  if (_hoverPageIdx == pageIdx) _hoverLocalPos = null;
                                                  _repaint();
                                                },
                                                onPointerCancel: (_) {
                                                  _isSideEraserDown = false;
                                                  if (_hoverPageIdx == pageIdx) _hoverLocalPos = null;
                                                  _repaint();
                                                },
                                                child: !drawOverlay
                                                    ? IgnorePointer(child: paintWidget)
                                                    : GestureDetector(
                                                        behavior: HitTestBehavior.opaque,
                                                        dragStartBehavior: DragStartBehavior.down,
                                                        supportedDevices: palmReject
                                                            ? const {
                                                                PointerDeviceKind.stylus,
                                                                PointerDeviceKind.invertedStylus,
                                                                PointerDeviceKind.mouse,
                                                              }
                                                            : null,
                                                        onTapUp: (d) => _handlePageTap(pageIdx, d, pageRect.size),
                                                        onScaleStart: (d) => _handleScaleStart(pageIdx, d, pageRect.size),
                                                        onScaleUpdate: (d) => _handleScaleUpdate(pageIdx, d, pageRect.size),
                                                        onScaleEnd: _handleScaleEnd,
                                                        child: paintWidget,
                                                      ),
                                              ),
                                              if (!drawOverlay && _formFields.isNotEmpty)
                                                ...buildPageFormOverlays(
                                                  context: ctx,
                                                  pageIndex: pageIdx,
                                                  pageSize: pageRect.size,
                                                  fields: _formFields,
                                                  onTapField: _onTapFormField,
                                                ),
                                            ];
                                          },
                                        ),
                                      );
                                      return viewer;
                                    },
                                  ),
                          ),
                          if (!_immersiveFullscreen && sideContext)
                            Container(
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                              ),
                              child: SafeArea(
                                top: false,
                                bottom: pdfDock != BarDock.bottom && !showTtsBar,
                                child: editPanel.buildContextOptions(context),
                              ),
                            ),
                        ]),
                        if (_selectedPdfText.isNotEmpty && (!editing || isSelectTextMode))
                          Positioned(
                            bottom: 14,
                            left: 10,
                            right: 10,
                            child: Center(
                              child: Material(
                                elevation: 6,
                                color: Theme.of(context).colorScheme.inverseSurface,
                                borderRadius: BorderRadius.circular(24),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  child: Wrap(spacing: 2, runSpacing: 2, alignment: WrapAlignment.center, children: [
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: const Color(0xFFFDD835), visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.highlight, size: 16),
                                      label: Text(tr('تظليل', 'Highlight'), style: const TextStyle(fontSize: 11.5)),
                                      onPressed: () => _applySelectionMarkup(AnnType.highlight, highlightColor),
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.lightBlueAccent, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.format_underlined, size: 16),
                                      label: Text(tr('تسطير', 'Underline'), style: const TextStyle(fontSize: 11.5)),
                                      onPressed: () => _applySelectionMarkup(AnnType.underline, color),
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.orangeAccent, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.strikethrough_s, size: 16),
                                      label: Text(tr('شطب', 'Strike'), style: const TextStyle(fontSize: 11.5)),
                                      onPressed: () => _applySelectionMarkup(AnnType.strikeout, Colors.redAccent),
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.redAccent, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.security, size: 16),
                                      label: Text(tr('طمس', 'Redact'), style: const TextStyle(fontSize: 11.5)),
                                      onPressed: () => _applySelectionMarkup(AnnType.redact, Colors.black),
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.copy, size: 16),
                                      label: Text(tr('نسخ', 'Copy'), style: const TextStyle(fontSize: 11.5)),
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: _selectedPdfText));
                                        _pdfSelDelegate?.clearTextSelection();
                                        setState(() => _selectedPdfText = '');
                                        notifyCmd(context, tr('تم نسخ النص المحدد', 'Selected text copied'), icon: Icons.copy);
                                      },
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.cyanAccent, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.record_voice_over, size: 16),
                                      label: Text(tr('قراءة', 'Speak'), style: const TextStyle(fontSize: 11.5)),
                                      onPressed: () => TtsController.instance.speak(_selectedPdfText),
                                    ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(foregroundColor: Colors.amberAccent, visualDensity: VisualDensity.compact),
                                      icon: const Icon(Icons.sticky_note_2, size: 16),
                                      label: Text(tr('ملاحظة', 'Note'), style: const TextStyle(fontSize: 11.5)),
                                      onPressed: () async {
                                        final ok = await _enterEditSession();
                                        if (!ok || !mounted) return;
                                        final noteText = _selectedPdfText;
                                        _pdfSelDelegate?.clearTextSelection();
                                        setState(() => _selectedPdfText = '');
                                        final pi = (page - 1).clamp(0, math.max(0, (_doc?.pages.length ?? 1) - 1)).toInt();
                                        _pushUndo();
                                        _listOf(pi).add(AnnItem(
                                          id: nextAnnId(),
                                          type: AnnType.note,
                                          color: const Color(0xFFFFF59D),
                                          pos: const Offset(0.5, 0.5),
                                          note: PdfNoteData(title: tr('مقتطف', 'Excerpt'), text: noteText),
                                        ));
                                        _repaint();
                                        _scheduleAutoSave();
                                      },
                                    ),
                                  ]),
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ),
                    if (_splitFile != null) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (d) {
                          final w = MediaQuery.sizeOf(context).width;
                          if (w > 120) {
                            setState(() => _splitRatio = (_splitRatio + d.delta.dx / w).clamp(0.25, 0.75));
                          }
                        },
                        child: Container(
                          width: 10,
                          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45),
                          child: const Center(child: Icon(Icons.drag_indicator, size: 14)),
                        ),
                      ),
                      Expanded(
                        flex: ((1 - _splitRatio) * 100).round().clamp(25, 75),
                        child: _SecondaryPdfPane(
                          file: _splitFile!,
                          onSwap: () async {
                            final old = curFile;
                            final next = _splitFile!;
                            setState(() => _splitFile = old);
                            await _switchToTab(next);
                          },
                          onClose: () => setState(() => _splitFile = null),
                        ),
                      ),
                    ],
                    if (!_immersiveFullscreen && editPanel != null && editDock == BarDock.right) editPanel,
                    if (!_immersiveFullscreen && pdfDock == BarDock.right)
                      _mainActionBar(vertical: true, dock: BarDock.right),
                  ],
                ),
              ),
              if (!_immersiveFullscreen && editPanel != null && editDock == BarDock.bottom) editPanel,
              if (!_immersiveFullscreen && pdfDock == BarDock.bottom) _mainActionBar(dock: BarDock.bottom),
              if (!_immersiveFullscreen && showTtsBar) _ttsControlBar(),
            ]),
          ),
        );
      },
    );
  }

  Widget _buildTabsAndSplitStrip() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      width: double.infinity,
      color: cs.surfaceContainerHighest,
      child: Row(children: [
        Expanded(
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            itemCount: _openTabs.length,
            itemBuilder: (_, i) {
              final tab = _openTabs[i];
              final active = p.equals(tab.path, curFile.path);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  color: active ? cs.primaryContainer : cs.surface,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _switchToTab(tab),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: Text(tab.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: active ? cs.onPrimaryContainer : cs.onSurface)),
                        ),
                        if (_openTabs.length > 1)
                          InkWell(
                            onTap: () {
                              setState(() {
                                _openTabs.removeAt(i);
                                if (active && _openTabs.isNotEmpty) {
                                  _switchToTab(_openTabs.first);
                                }
                              });
                            },
                            child: const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.close, size: 14)),
                          ),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        IconButton(
          tooltip: tr('فتح تبويب PDF جديد', 'New PDF tab'),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add, size: 18),
          onPressed: _openNewTab,
        ),
        IconButton(
          tooltip: _splitFile == null ? tr('تقسيم الشاشة (ملفان معاً)', 'Split View') : tr('إغلاق التقسيم', 'Close Split View'),
          visualDensity: VisualDensity.compact,
          icon: Icon(_splitFile == null ? Icons.vertical_split_rounded : Icons.view_stream_outlined, size: 18, color: _splitFile != null ? Colors.blue : null),
          onPressed: _toggleSplitView,
        ),
        if (_openTabs.length == 1 && _splitFile == null)
          IconButton(
            tooltip: tr('إخفاء الشريط', 'Hide bar'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 16),
            onPressed: () => setState(() => _showTabBar = false),
          ),
      ]),
    );
  }
}

/// Persistent Multi-Tab PDF Workspace host.
/// Leaving this screen via Back keeps all open tabs saved in [PdfTabsSession].
class PdfWorkspaceScreen extends StatefulWidget {
  final FInfo initialFile;
  final bool forceViewOnly;
  final bool startInEditMode;
  final String? initialAction;

  const PdfWorkspaceScreen({
    required this.initialFile,
    this.forceViewOnly = false,
    this.startInEditMode = false,
    this.initialAction,
    super.key,
  });

  @override
  State<PdfWorkspaceScreen> createState() => _PdfWorkspaceScreenState();
}

class _PdfWorkspaceScreenState extends State<PdfWorkspaceScreen> {
  final List<String> _lruPaths = [];
  final Map<String, Future<void> Function()> _flushMap = {};
  bool _childFullscreen = false;
  FInfo? _splitFile;
  double _splitRatio = 0.5;
  bool _flushingPop = false;

  @override
  void initState() {
    super.initState();
    PdfTabsSession.openOrActivate(widget.initialFile.path);
    _touchLru(PdfTabsSession.activePath.value ?? widget.initialFile.path);
  }

  void _touchLru(String path) {
    final maxKeep = AppState.pdfKeepAliveTabs.value.clamp(1, 5).toInt();
    _lruPaths.removeWhere((x) => p.equals(x, path));
    _lruPaths.insert(0, path);
    while (_lruPaths.length > maxKeep) {
      final evicted = _lruPaths.removeLast();
      final fn = _flushMap.remove(evicted);
      if (fn != null) unawaited(fn().catchError((_) {}));
    }
  }

  Future<void> _flushAllAndPop() async {
    if (_flushingPop) return;
    _flushingPop = true;
    try {
      final fns = _flushMap.values.toList();
      for (final fn in fns) {
        try {
          await fn();
        } catch (_) {}
      }
    } finally {
      _flushingPop = false;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _closeTab(PdfOpenTab tab) async {
    final fn = _flushMap.remove(tab.path);
    if (fn != null) {
      try {
        await fn();
      } catch (_) {}
    }
    _lruPaths.removeWhere((x) => p.equals(x, tab.path));
    if (_splitFile != null && p.equals(_splitFile!.path, tab.path)) {
      setState(() => _splitFile = null);
    }
    final rem = PdfTabsSession.closeTab(tab.path);
    if (rem == 0) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final nextAct = PdfTabsSession.activePath.value;
    if (nextAct != null) {
      setState(() => _touchLru(nextAct));
    }
  }

  Future<void> _pickAndOpenNewTab() async {
    final picked = await pick(context, FType.pdf);
    if (picked == null || picked.isEmpty || !mounted) return;
    for (final fp in picked) {
      PdfTabsSession.openOrActivate(fp);
      AppState.addRecent(fp);
      _touchLru(fp);
    }
    setState(() {});
  }

  Future<void> _toggleSplitView(List<PdfOpenTab> tabs, String activePath) async {
    if (_splitFile != null) {
      setState(() => _splitFile = null);
      return;
    }
    final otherTabs = tabs.where((t) => !p.equals(t.path, activePath)).toList();
    if (otherTabs.isEmpty) {
      final l = await pick(context, FType.pdf);
      if (l == null || l.isEmpty || !mounted) return;
      setState(() => _splitFile = infoOf(l.first));
      return;
    }
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            title: Text(tr('اختر ملف PDF للعرض المقسّم', 'Choose PDF for Split View'),
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          for (final t in otherTabs)
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
              title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${tr('ص', 'p')} ${t.lastPage}${t.totalPages > 0 ? '/${t.totalPages}' : ''}'),
              onTap: () => Navigator.pop(b, t.path),
            ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.folder_open_rounded, color: Colors.blue),
            title: Text(tr('اختيار ملف PDF من الجهاز...', 'Pick another PDF from device...')),
            onTap: () => Navigator.pop(b, '__PICK__'),
          ),
        ]),
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen == '__PICK__') {
      final l = await pick(context, FType.pdf);
      if (l == null || l.isEmpty || !mounted) return;
      setState(() => _splitFile = infoOf(l.first));
    } else {
      setState(() => _splitFile = infoOf(chosen));
    }
  }

  void _showTabContextMenu(PdfOpenTab tab, String activePath) {
    final hasClosed = PdfTabsSession.recentlyClosed.value.isNotEmpty;
    showModalBottomSheet(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
            title: Text(tab.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${tr('ص', 'p')} ${tab.lastPage}${tab.totalPages > 0 ? '/${tab.totalPages}' : ''}'),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(tab.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded, color: Colors.amber.shade800),
            title: Text(tab.pinned ? tr('إلغاء تثبيت التبويب', 'Unpin tab') : tr('تثبيت التبويب', 'Pin tab')),
            onTap: () {
              Navigator.pop(b);
              PdfTabsSession.togglePin(tab.path);
            },
          ),
          if (!p.equals(tab.path, activePath))
            ListTile(
              leading: const Icon(Icons.vertical_split_rounded, color: Colors.blue),
              title: Text(tr('فتح بجانب التبويب الحالي (تقسيم الشاشة)', 'Open in Split View')),
              onTap: () {
                Navigator.pop(b);
                setState(() => _splitFile = infoOf(tab.path));
              },
            ),
          ListTile(
            leading: const Icon(Icons.share_rounded),
            title: Text(t('share')),
            onTap: () {
              Navigator.pop(b);
              shareFile(tab.path);
            },
          ),
          if (hasClosed)
            ListTile(
              leading: const Icon(Icons.restore_page_rounded, color: Colors.teal),
              title: Text(tr('إعادة فتح آخر تبويب مغلق', 'Reopen last closed tab')),
              onTap: () {
                Navigator.pop(b);
                final r = PdfTabsSession.reopenLastClosed();
                if (r != null) setState(() => _touchLru(r.path));
              },
            ),
          ListTile(
            leading: const Icon(Icons.close, color: Colors.red),
            title: Text(tr('إغلاق هذا التبويب', 'Close this tab'), style: const TextStyle(color: Colors.red)),
            onTap: () {
              Navigator.pop(b);
              _closeTab(tab);
            },
          ),
          ListTile(
            leading: const Icon(Icons.tab_unselected_rounded),
            title: Text(tr('إغلاق التبويبات الأخرى', 'Close other tabs')),
            onTap: () {
              Navigator.pop(b);
              PdfTabsSession.closeOthers(tab.path);
              setState(() {});
            },
          ),
          ListTile(
            leading: const Icon(Icons.clear_all_rounded, color: Colors.red),
            title: Text(tr('إغلاق كل التبويبات', 'Close all tabs'), style: const TextStyle(color: Colors.red)),
            onTap: () {
              Navigator.pop(b);
              _flushMap.clear();
              _lruPaths.clear();
              PdfTabsSession.closeAll(includePinned: true);
              if (mounted) Navigator.pop(context);
            },
          ),
        ]),
      ),
    );
  }

  void _showTabsOverviewSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (b) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(b).height * 0.72,
          child: ListenableBuilder(
            listenable: Listenable.merge([PdfTabsSession.tabs, PdfTabsSession.activePath, PdfTabsSession.recentlyClosed]),
            builder: (_, _) {
              final tabs = PdfTabsSession.tabs.value;
              final active = PdfTabsSession.activePath.value ?? '';
              final closed = PdfTabsSession.recentlyClosed.value;
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(children: [
                    const Icon(Icons.layers_rounded, color: Colors.red),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${tr('ملفات PDF المفتوحة', 'Open PDF tabs')} (${tabs.length})',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(tr('تبويب', 'Add')),
                      onPressed: () {
                        Navigator.pop(b);
                        _pickAndOpenNewTab();
                      },
                    ),
                    TextButton(
                      onPressed: tabs.isEmpty
                          ? null
                          : () {
                              Navigator.pop(b);
                              _flushMap.clear();
                              _lruPaths.clear();
                              PdfTabsSession.closeAll(includePinned: true);
                              if (mounted) Navigator.pop(context);
                            },
                      child: Text(tr('إغلاق الكل', 'Close all'), style: const TextStyle(color: Colors.red)),
                    ),
                  ]),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ReorderableListView.builder(
                    itemCount: tabs.length,
                    onReorder: (oldI, newI) => PdfTabsSession.reorder(oldI, newI),
                    itemBuilder: (_, i) {
                      final tab = tabs[i];
                      final isAct = p.equals(tab.path, active);
                      return ListTile(
                        key: ValueKey('ov_${tab.path}'),
                        selected: isAct,
                        leading: Icon(
                          tab.pinned ? Icons.push_pin_rounded : Icons.picture_as_pdf,
                          color: tab.pinned ? Colors.amber.shade800 : Colors.red,
                        ),
                        title: Text(tab.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${tr('صفحة', 'Page')} ${tab.lastPage}${tab.totalPages > 0 ? '/${tab.totalPages}' : ''}'),
                        onTap: () {
                          Navigator.pop(b);
                          PdfTabsSession.openOrActivate(tab.path);
                          setState(() => _touchLru(tab.path));
                        },
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            icon: Icon(tab.pinned ? Icons.push_pin : Icons.push_pin_outlined, size: 18),
                            onPressed: () => PdfTabsSession.togglePin(tab.path),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              _closeTab(tab);
                              if (PdfTabsSession.tabs.value.isEmpty && b.mounted) {
                                Navigator.pop(b);
                              }
                            },
                          ),
                          const Icon(Icons.drag_handle, size: 18, color: Colors.grey),
                        ]),
                      );
                    },
                  ),
                ),
                if (closed.isNotEmpty) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        tr('المغلقة مؤخراً (اضغط لإعادة الفتح)', 'Recently closed'),
                        style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 46,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      itemCount: closed.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final ct = closed[i];
                        return ActionChip(
                          avatar: const Icon(Icons.restore_page_rounded, size: 16),
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 150),
                            child: Text(ct.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5)),
                          ),
                          onPressed: () {
                            Navigator.pop(b);
                            PdfTabsSession.openOrActivate(ct.path);
                            setState(() => _touchLru(ct.path));
                          },
                        );
                      },
                    ),
                  ),
                ],
              ]);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        PdfTabsSession.tabs,
        PdfTabsSession.activePath,
        AppState.pdfAlwaysShowTabBar,
        AppState.pdfKeepAliveTabs,
      ]),
      builder: (_, _) {
        final tabs = PdfTabsSession.tabs.value;
        if (tabs.isEmpty) {
          return Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('العودة', 'Back')),
              ),
            ),
          );
        }
        final activeRaw = PdfTabsSession.activePath.value;
        var activeIdx = activeRaw != null ? tabs.indexWhere((t) => p.equals(t.path, activeRaw)) : 0;
        if (activeIdx < 0) activeIdx = 0;
        final activeTab = tabs[activeIdx];
        if (!_lruPaths.any((x) => p.equals(x, activeTab.path))) {
          _touchLru(activeTab.path);
        }

        final showStrip = !_childFullscreen &&
            (AppState.pdfAlwaysShowTabBar.value || tabs.length > 1 || _splitFile != null);

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _flushAllAndPop();
          },
          child: Scaffold(
            body: Column(children: [
              if (showStrip)
                Material(
                  color: cs.surfaceContainerHighest,
                  elevation: 1,
                  child: SafeArea(
                    bottom: false,
                    child: SizedBox(
                      height: 44,
                      child: Row(children: [
                        Expanded(
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                            itemCount: tabs.length,
                            itemBuilder: (_, i) {
                              final tab = tabs[i];
                              final isActive = i == activeIdx;
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                                child: Material(
                                  color: isActive ? cs.primaryContainer : cs.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      PdfTabsSession.openOrActivate(tab.path);
                                      setState(() => _touchLru(tab.path));
                                    },
                                    onLongPress: () => _showTabContextMenu(tab, activeTab.path),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isActive ? cs.primary : cs.outlineVariant.withValues(alpha: 0.45),
                                          width: isActive ? 1.5 : 0.8,
                                        ),
                                      ),
                                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                                        if (tab.pinned)
                                          Padding(
                                            padding: const EdgeInsetsDirectional.only(end: 3),
                                            child: Icon(Icons.push_pin_rounded, size: 13, color: Colors.amber.shade800),
                                          ),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 128),
                                          child: Text(
                                            tab.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                                              color: isActive ? cs.onPrimaryContainer : cs.onSurface,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: isActive
                                                ? cs.primary.withValues(alpha: 0.16)
                                                : cs.surfaceContainerHighest,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            '${tab.lastPage}${tab.totalPages > 0 ? '/${tab.totalPages}' : ''}',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              color: isActive ? cs.primary : cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                        if (!tab.pinned)
                                          InkWell(
                                            borderRadius: BorderRadius.circular(10),
                                            onTap: () => _closeTab(tab),
                                            child: const Padding(
                                              padding: EdgeInsetsDirectional.only(start: 4, top: 2, bottom: 2),
                                              child: Icon(Icons.close, size: 15),
                                            ),
                                          ),
                                      ]),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: tr('فتح PDF في تبويب جديد', 'New PDF tab'),
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_rounded, size: 20),
                          onPressed: _pickAndOpenNewTab,
                        ),
                        IconButton(
                          tooltip: _splitFile == null ? tr('تقسيم الشاشة (ملفان)', 'Split View') : tr('إغلاق التقسيم', 'Close Split'),
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            _splitFile == null ? Icons.vertical_split_rounded : Icons.view_stream_outlined,
                            size: 19,
                            color: _splitFile != null ? cs.primary : null,
                          ),
                          onPressed: () => _toggleSplitView(tabs, activeTab.path),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _showTabsOverviewSheet,
                          child: Container(
                            margin: const EdgeInsetsDirectional.only(end: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              border: Border.all(color: cs.primary, width: 1.4),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Text('${tabs.length}', style: TextStyle(fontSize: 11.5, color: cs.primary, fontWeight: FontWeight.w800)),
                              Icon(Icons.arrow_drop_down, size: 15, color: cs.primary),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              Expanded(
                child: Row(children: [
                  Expanded(
                    flex: _splitFile == null ? 100 : (_splitRatio * 100).round().clamp(25, 75).toInt(),
                    child: IndexedStack(
                      index: activeIdx,
                      children: [
                        for (final tab in tabs)
                          if (_lruPaths.any((x) => p.equals(x, tab.path)))
                            PdfScreen(
                              infoOf(tab.path),
                              key: ValueKey('pdf_ws_${tab.path}'),
                              embeddedInWorkspace: true,
                              forceViewOnly: p.equals(tab.path, widget.initialFile.path) ? widget.forceViewOnly : false,
                              startInEditMode: p.equals(tab.path, widget.initialFile.path) ? widget.startInEditMode : false,
                              initialAction: p.equals(tab.path, widget.initialFile.path) ? widget.initialAction : null,
                              onFullscreenChanged: (v) {
                                if (mounted && _childFullscreen != v) {
                                  setState(() => _childFullscreen = v);
                                }
                              },
                              onRegisterFlush: (fn) => _flushMap[tab.path] = fn,
                              onPathRenamed: (oldP, newP) {
                                final prev = _flushMap.remove(oldP);
                                if (prev != null) _flushMap[newP] = prev;
                                _lruPaths.removeWhere((x) => p.equals(x, oldP));
                                _touchLru(newP);
                                PdfTabsSession.updatePath(oldP, newP);
                                if (mounted) setState(() {});
                              },
                            )
                          else
                            const SizedBox.shrink(),
                      ],
                    ),
                  ),
                  if (_splitFile != null) ...[
                    GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragUpdate: (d) {
                        final w = MediaQuery.sizeOf(context).width;
                        if (w > 120) {
                          final delta = Directionality.of(context) == TextDirection.rtl ? -d.delta.dx : d.delta.dx;
                          setState(() => _splitRatio = (_splitRatio + delta / w).clamp(0.25, 0.75).toDouble());
                        }
                      },
                      child: Container(
                        width: 10,
                        color: cs.outlineVariant.withValues(alpha: 0.45),
                        child: const Center(child: Icon(Icons.drag_indicator, size: 14)),
                      ),
                    ),
                    Expanded(
                      flex: ((1 - _splitRatio) * 100).round().clamp(25, 75).toInt(),
                      child: _SecondaryPdfPane(
                        file: _splitFile!,
                        onSwap: () {
                          final old = infoOf(activeTab.path);
                          final next = _splitFile!;
                          PdfTabsSession.openOrActivate(next.path);
                          setState(() {
                            _touchLru(next.path);
                            _splitFile = old;
                          });
                        },
                        onClose: () => setState(() => _splitFile = null),
                      ),
                    ),
                  ],
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// Compact banner showing open persistent PDF tabs on HomeTab and the PDF category view.
class OpenPdfTabsBanner extends StatelessWidget {
  const OpenPdfTabsBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        PdfTabsSession.tabs,
        PdfTabsSession.activePath,
        AppState.pdfShowOpenTabsBanner,
      ]),
      builder: (_, _) {
        if (!AppState.pdfShowOpenTabsBanner.value) return const SizedBox.shrink();
        final tabs = PdfTabsSession.tabs.value;
        if (tabs.isEmpty) return const SizedBox.shrink();
        final act = PdfTabsSession.activePath.value ?? '';
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.fromLTRB(10, 6, 6, 8),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.red.withValues(alpha: 0.25)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.layers_rounded, size: 17, color: Colors.red),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${tr('ملفات PDF المفتوحة', 'Open PDF tabs')} (${tabs.length})',
                  style: const TextStyle(fontSize: 12.5, color: Colors.red, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => PdfTabsSession.closeAll(includePinned: false),
                child: Text(tr('إغلاق الكل', 'Close all'), style: const TextStyle(fontSize: 11.5, color: Colors.red)),
              ),
            ]),
            const SizedBox(height: 4),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: tabs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final tab = tabs[i];
                  final isAct = p.equals(tab.path, act);
                  return InputChip(
                    visualDensity: VisualDensity.compact,
                    selected: isAct,
                    avatar: Icon(
                      tab.pinned ? Icons.push_pin_rounded : Icons.picture_as_pdf,
                      size: 15,
                      color: tab.pinned ? Colors.amber.shade800 : Colors.red,
                    ),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        '${tab.name} (${tab.lastPage})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: isAct ? cs.primary : cs.onSurface),
                      ),
                    ),
                    onPressed: () => openFile(context, infoOf(tab.path)),
                    onDeleted: tab.pinned ? null : () => PdfTabsSession.closeTab(tab.path),
                  );
                },
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _SecondaryPdfPane extends StatefulWidget {
  final FInfo file;
  final VoidCallback onSwap;
  final VoidCallback onClose;
  const _SecondaryPdfPane({required this.file, required this.onSwap, required this.onClose});

  @override
  State<_SecondaryPdfPane> createState() => _SecondaryPdfPaneState();
}

class _SecondaryPdfPaneState extends State<_SecondaryPdfPane> {
  final _ctrl = PdfViewerController();
  late final PdfTextSearcher _searcher = PdfTextSearcher(_ctrl)..addListener(() { if (mounted) setState(() {}); });
  final _qc = TextEditingController();
  bool _searching = false;
  int _page = 1;
  int? _total;

  @override
  void dispose() {
    _searcher.dispose();
    _qc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Row(children: [
          if (_searching)
            Expanded(
              child: TextField(
                controller: _qc,
                autofocus: true,
                decoration: InputDecoration(hintText: t('search'), border: InputBorder.none, isDense: true),
                onSubmitted: (v) => v.isEmpty ? _searcher.resetTextSearch() : _searcher.startTextSearch(v),
              ),
            )
          else
            Expanded(
              child: Text(
                '${widget.file.name} ($_page${_total != null ? '/$_total' : ''})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(_searching ? Icons.close : Icons.search, size: 17),
            onPressed: () {
              if (_searching) _searcher.resetTextSearch();
              setState(() => _searching = !_searching);
            },
          ),
          IconButton(
            tooltip: tr('تبديل مع الملف الرئيسي', 'Swap with main'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.swap_horiz, size: 17),
            onPressed: widget.onSwap,
          ),
          IconButton(
            tooltip: tr('إغلاق', 'Close'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 17),
            onPressed: widget.onClose,
          ),
        ]),
      ),
      Expanded(
        child: PdfViewer(
          PdfDocumentRefFile(widget.file.path),
          key: ValueKey('split:${widget.file.path}'),
          controller: _ctrl,
          params: PdfViewerParams(
            pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
            onDocumentChanged: (d) {
              if (mounted) setState(() => _total = d?.pages.length);
            },
            onPageChanged: (n) {
              if (n != null && mounted) setState(() => _page = n);
            },
          ),
        ),
      ),
    ]);
  }
}

class _ImgStrokePainter extends CustomPainter {
  final List<StylusLayerStroke> strokes;
  _ImgStrokePainter(this.strokes);

  @override
  void paint(Canvas c, Size s) => paintStylusLayerStrokes(c, s, strokes);

  @override
  bool shouldRepaint(covariant _ImgStrokePainter old) => true;
}

Uint8List _compositeImgJpg(List<dynamic> args) {
  final im = img.Image.fromBytes(
    width: args[1] as int,
    height: args[2] as int,
    bytes: (args[0] as Uint8List).buffer,
    order: img.ChannelOrder.rgba,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(im.convert(numChannels: 3), quality: 92));
}

Uint8List _compositeImgPng(List<dynamic> args) {
  final im = img.Image.fromBytes(
    width: args[1] as int,
    height: args[2] as int,
    bytes: (args[0] as Uint8List).buffer,
    order: img.ChannelOrder.rgba,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodePng(im));
}

class ImageScreen extends StatefulWidget {
  final List<FInfo> imgs;
  final int index;
  const ImageScreen(this.imgs, this.index, {super.key});
  @override
  State<ImageScreen> createState() => _ImageScreenState();
}

class _ImageScreenState extends State<ImageScreen> {
  late final List<FInfo> _imgs = List<FInfo>.from(widget.imgs);
  late final PageController pc = PageController(initialPage: widget.index);
  late int cur = widget.index;
  final rot = <int, int>{};
  final Map<String, String> _heicDecodedPaths = {};
  bool _hdFullRes = false;
  Timer? slide;

  Future<String> _ensureDisplayImagePath(String path) async {
    if (!isHeicPath(path)) return path;
    final key = '$path::${_hdFullRes ? 0 : 2560}';
    final existing = _heicDecodedPaths[key];
    if (existing != null && File(existing).existsSync()) return existing;
    final resolved = await resolveHeicDisplayPath(path, maxDim: _hdFullRes ? 0 : 2560);
    _heicDecodedPaths[key] = resolved;
    return resolved;
  }

  // Samsung S Pen annotation state per image index
  bool _sPenActive = false;
  StylusMode _sPenMode = StylusMode.navigate;
  bool _stylusDetected = false;
  bool _isSideEraserDown = false;
  double _lastPressure = 1.0;
  Offset? _hoverLocal;
  Color _penColor = const Color(0xFFE53935);
  Color _hlColor = const Color(0xFFFDD835);
  Color _laserColor = const Color(0xFFFF1744);
  double _penW = 4.0;
  double _hlW = 18.0;
  final Map<int, List<StylusLayerStroke>> _strokesByIdx = {};
  final List<List<StylusLayerStroke>> _undo = [];
  final List<List<StylusLayerStroke>> _redo = [];
  final List<LaserTrailPoint> _laserPts = [];
  Timer? _laserTimer;
  StylusLayerStroke? _activeStroke;
  bool _undoPushed = false;
  final _paintRev = ValueNotifier<int>(0);
  final _imgKey = GlobalKey();
  int _revBump = 0;

  @override
  void dispose() {
    slide?.cancel();
    _laserTimer?.cancel();
    _paintRev.dispose();
    super.dispose();
  }

  List<StylusLayerStroke> _curStrokes() => _strokesByIdx.putIfAbsent(cur, () => []);

  void _pushUndo() {
    _undo.add(_curStrokes().map((s) => s.clone()).toList());
    if (_undo.length > 40) _undo.removeAt(0);
    _redo.clear();
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _redo.add(_curStrokes().map((s) => s.clone()).toList());
    setState(() => _strokesByIdx[cur] = _undo.removeLast());
    _paintRev.value++;
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _undo.add(_curStrokes().map((s) => s.clone()).toList());
    setState(() => _strokesByIdx[cur] = _redo.removeLast());
    _paintRev.value++;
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
    final list = _curStrokes();
    final before = list.length;
    list.removeWhere((st) => st.pts.any((q) => (q - norm).distance < 0.036));
    return list.length != before;
  }

  Future<void> _saveAnnotatedImage() async {
    final f = _imgs[cur];
    final strokes = _curStrokes();
    if (strokes.isEmpty) {
      notifyCmd(context, tr('لا توجد كتابات لحفظها على الصورة', 'No ink to save'), icon: Icons.info_outline);
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(tr('حفظ تعديلات القلم على الصورة', 'Save S Pen edits'), textAlign: TextAlign.center),
        content: Text(tr('هل تريد الحفظ في نفس الصورة أم إنشاء نسخة جديدة؟', 'Save into the same image or create a copy?'),
            textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          OutlinedButton(onPressed: () => Navigator.pop(dc, 'copy'), child: Text(tr('نسخة جديدة', 'New copy'))),
          FilledButton(onPressed: () => Navigator.pop(dc, 'same'), child: Text(tr('نفس الصورة', 'Same image'))),
        ],
      ),
    );
    if (choice == null || !mounted) return;

    final saved = await busy<SafeSaveResult>(context, (st) async {
      st(tr('جاري دمج وحفظ الصورة...', 'Compositing & saving image...'));
      final boundary = _imgKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw 'Image canvas unavailable';
      final image = await boundary.toImage(pixelRatio: 2.0);
      final w = image.width, h = image.height;
      final bd = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      image.dispose();
      final ext = p.extension(f.path).toLowerCase();
      final isPng = ext == '.png';
      final encoded = await compute(
        isPng ? _compositeImgPng : _compositeImgJpg,
        [bd.buffer.asUint8List(), w, h],
      );
      final dstPath = choice == 'same'
          ? f.path
          : await uniquePath(
              p.dirname(f.path),
              '${p.basenameWithoutExtension(f.path)}_spen.${isPng ? 'png' : 'jpg'}',
            );
      final tmp = File('$dstPath.va_img_${DateTime.now().microsecondsSinceEpoch}.tmp');
      try {
        await tmp.writeAsBytes(encoded, flush: true);
      } catch (_) {
        final fallback = await uniquePath(
          await outDirPath(),
          '${p.basenameWithoutExtension(f.path)}_spen.${isPng ? 'png' : 'jpg'}',
        );
        final fbTmp = File('$fallback.tmp');
        await fbTmp.writeAsBytes(encoded, flush: true);
        return atomicReplaceFile(stagedTmpPath: fbTmp.path, targetPath: fallback, overwrite: false);
      }
      return atomicReplaceFile(
        stagedTmpPath: tmp.path,
        targetPath: dstPath,
        overwrite: choice == 'same',
      );
    });
    if (saved != null && mounted) {
      if (choice == 'same') {
        imageCache.evict(FileImage(File(f.path)));
        setState(() {
          _strokesByIdx[cur]?.clear();
          _undo.clear();
          _redo.clear();
          _revBump++;
        });
        _paintRev.value++;
      }
      loadIndex(silent: true);
      notifySaveResult(context, saved);
      savedSnack(context, saved.path);
    }
  }

  Future<Uint8List> _transformImageIsolate(Map<String, dynamic> args) async {
    final path = args['path'] as String;
    final bytes = await File(path).readAsBytes();
    var decoded = img.decodeImage(bytes);
    if (decoded == null) throw 'Cannot decode image';
    final turns = (args['turns'] as int) % 4;
    if (turns > 0) decoded = img.copyRotate(decoded, angle: turns * 90);
    if (args['flipH'] == true) decoded = img.flipHorizontal(decoded);
    if (args['flipV'] == true) decoded = img.flipVertical(decoded);
    final cropPct = (args['cropPct'] as double).clamp(0.0, 0.35);
    if (cropPct > 0.01) {
      final dx = (decoded.width * cropPct).round();
      final dy = (decoded.height * cropPct).round();
      final cw = math.max(16, decoded.width - dx * 2);
      final ch = math.max(16, decoded.height - dy * 2);
      decoded = img.copyCrop(decoded, x: dx, y: dy, width: cw, height: ch);
    }
    final maxW = args['maxW'] as int;
    if (maxW > 0 && decoded.width > maxW) {
      decoded = img.copyResize(decoded, width: maxW);
    }
    final ext = p.extension(path).toLowerCase();
    if (ext == '.png') return Uint8List.fromList(img.encodePng(decoded));
    return Uint8List.fromList(img.encodeJpg(decoded.convert(numChannels: 3), quality: 92));
  }

  Future<void> _showImageTransformSheet() async {
    final f = _imgs[cur];
    var turns = (rot[cur] ?? 0) % 4;
    var flipH = false;
    var flipV = false;
    var cropPct = 0.0;
    var maxW = 0;

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (b) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('تعديل أساسي للصورة', 'Basic image edit'), style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.rotate_right, size: 18),
                  label: Text('${tr('تدوير', 'Rotate')} ${turns * 90}°'),
                  onPressed: () => set(() => turns = (turns + 1) % 4),
                ),
                FilterChip(
                  label: Text(tr('قلب أفقي', 'Flip H')),
                  selected: flipH,
                  onSelected: (v) => set(() => flipH = v),
                ),
                FilterChip(
                  label: Text(tr('قلب عمودي', 'Flip V')),
                  selected: flipV,
                  onSelected: (v) => set(() => flipV = v),
                ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Text('${tr('قص الحواف', 'Crop margin')}: ${(cropPct * 100).round()}%'),
                Expanded(
                  child: Slider(
                    min: 0,
                    max: 0.30,
                    divisions: 15,
                    value: cropPct,
                    onChanged: (v) => set(() => cropPct = v),
                  ),
                ),
              ]),
              Wrap(spacing: 6, children: [
                for (final e in [(0, tr('الحجم الأصلي', 'Original')), (1920, '1920px'), (1280, '1280px'), (800, '800px')])
                  ChoiceChip(label: Text(e.$2, style: const TextStyle(fontSize: 12)), selected: maxW == e.$1, onSelected: (_) => set(() => maxW = e.$1)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.save_alt_rounded, size: 18),
                    label: Text(tr('حفظ في...', 'Save to...')),
                    onPressed: () => Navigator.pop(b, 'save_as'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: Text(tr('حفظ نفس الصورة', 'Overwrite')),
                    onPressed: isExternalTempPath(f.path) ? null : () => Navigator.pop(b, 'same'),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    final out = await busy<Uint8List>(context, (st) async {
      st(tr('جاري معالجة الصورة...', 'Processing image...'));
      final decPath = await resolveHeicDisplayPath(f.path, maxDim: 0);
      return compute(_transformImageIsolate, {
        'path': decPath,
        'turns': turns,
        'flipH': flipH,
        'flipV': flipV,
        'cropPct': cropPct,
        'maxW': maxW,
      });
    });
    if (out == null || !mounted) return;
    final ext = p.extension(f.path).toLowerCase() == '.png' ? 'png' : 'jpg';
    if (action == 'save_as') {
      await saveBytesAnywhereDialog(
        context,
        bytes: out,
        suggestedName: '${p.basenameWithoutExtension(f.path)}_edited.$ext',
        initialDir: isExternalTempPath(f.path) ? null : p.dirname(f.path),
        allowedExtensions: [ext],
      );
    } else {
      final tmp = '${f.path}.va_imged_${DateTime.now().microsecondsSinceEpoch}.tmp';
      await File(tmp).writeAsBytes(out, flush: true);
      final res = await atomicReplaceFile(stagedTmpPath: tmp, targetPath: f.path, overwrite: true);
      if (mounted) {
        imageCache.evict(FileImage(File(f.path)));
        setState(() {
          rot[cur] = 0;
          _revBump++;
        });
        loadIndex(silent: true);
        notifySaveResult(context, res);
      }
    }
  }

  void _toggleSlide() {
    if (slide != null) {
      slide!.cancel();
      slide = null;
    } else {
      slide = Timer.periodic(const Duration(seconds: 3), (_) {
        final n = (cur + 1) % _imgs.length;
        pc.animateToPage(n, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      });
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_imgs.isEmpty) return const Scaffold(backgroundColor: Colors.black);
    final f = _imgs[cur.clamp(0, _imgs.length - 1)];
    final activeColor = switch (_sPenMode) {
      StylusMode.highlight => _hlColor,
      StylusMode.laser => _laserColor,
      _ => _penColor,
    };
    final activeW = _sPenMode == StylusMode.highlight ? _hlW : _penW;
    final drawActive = _sPenActive &&
        (_sPenMode == StylusMode.write ||
            _sPenMode == StylusMode.highlight ||
            _sPenMode == StylusMode.eraser ||
            _sPenMode == StylusMode.laser);

    return ValueListenableBuilder<bool>(
      valueListenable: AppState.stylusPalmRejection,
      builder: (_, palmOn, _) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black87,
          foregroundColor: Colors.white,
          title: Text(f.name, overflow: TextOverflow.ellipsis),
          actions: [
            ViewerQuickSaveButton(
              filePath: f.path,
              color: Colors.white,
              onSaved: (newPath) => setState(() => _imgs[cur] = infoOf(newPath)),
            ),
            IconButton(
              tooltip: _hdFullRes ? tr('الدقة الكاملة (مفعّلة)', 'Full HD (On)') : tr('الدقة الكاملة (توفير الذاكرة)', 'Full HD (Off)'),
              icon: Icon(
                _hdFullRes ? Icons.hd_rounded : Icons.hd_outlined,
                color: _hdFullRes ? Colors.lightBlueAccent : Colors.white70,
              ),
              onPressed: () {
                setState(() => _hdFullRes = !_hdFullRes);
                notifyCmd(
                  context,
                  _hdFullRes
                      ? tr('عرض الصورة بالدقة الأصلية الكاملة', 'Showing full original resolution')
                      : tr('وضع التصفح السريع لتوفير الذاكرة', 'Fast memory-safe resolution enabled'),
                  icon: Icons.hd_rounded,
                );
              },
            ),
            IconButton(
              tooltip: tr('تعديل / قص / قلب', 'Edit / crop / flip'),
              icon: const Icon(Icons.crop_rotate_rounded, color: Colors.white),
              onPressed: _showImageTransformSheet,
            ),
            IconButton(
              tooltip: tr('أداة القلم S Pen', 'S Pen tool'),
              icon: Icon(
                Icons.draw_rounded,
                color: _sPenActive ? Colors.lightBlueAccent : Colors.white,
              ),
              onPressed: () {
                setState(() {
                  _sPenActive = !_sPenActive;
                  if (_sPenActive) {
                    _sPenMode = AppState.defaultStylusMode.value == StylusMode.selectText ||
                            AppState.defaultStylusMode.value == StylusMode.note
                        ? StylusMode.write
                        : AppState.defaultStylusMode.value;
                  }
                });
                notifyCmd(
                  context,
                  _sPenActive ? stylusModeDesc(_sPenMode) : tr('تم إيقاف شريط S Pen', 'S Pen closed'),
                  icon: Icons.draw_rounded,
                );
              },
            ),
            ViewerEssentialsPopupMenu(
              filePath: f.path,
              onSavedCopy: (newPath) => setState(() => _imgs[cur] = infoOf(newPath)),
              onRenamed: (newPath) => setState(() => _imgs[cur] = infoOf(newPath)),
              onDeleted: () {
                if (_imgs.length <= 1) {
                  Navigator.of(context).pop();
                } else {
                  setState(() {
                    _imgs.removeAt(cur);
                    if (cur >= _imgs.length) cur = _imgs.length - 1;
                  });
                }
              },
              onExtraSelected: (v) {
                switch (v) {
                  case 'convert':
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ImageConvertScreen(initialPaths: [f.path])));
                  case 'to_pdf':
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ImagesToPdfScreen(initialPaths: [f.path])));
                  case 'slide':
                    _toggleSlide();
                  case 'rot':
                    setState(() => rot[cur] = ((rot[cur] ?? 0) + 1) % 4);
                }
              },
              extraItems: [
                PopupMenuItem(value: 'convert', child: Text(tr('تحويل صيغة الصورة', 'Convert format'))),
                PopupMenuItem(value: 'to_pdf', child: Text(tr('تحويل إلى PDF', 'Image → PDF'))),
                PopupMenuItem(value: 'rot', child: Text(t('rotate'))),
                PopupMenuItem(value: 'slide', child: Text(slide != null ? tr('إيقاف العرض', 'Stop slideshow') : t('slideshow'))),
              ],
            ),
          ],
        ),
        body: Column(children: [
            IncomingExternalFileBanner(
              filePath: f.path,
              onSaved: (newPath) => setState(() => _imgs[cur] = infoOf(newPath)),
            ),
          if (_sPenActive)
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: StylusAdaptiveBar(
                mode: _sPenMode,
                availableModes: const [
                  StylusMode.navigate,
                  StylusMode.write,
                  StylusMode.highlight,
                  StylusMode.eraser,
                  StylusMode.laser,
                ],
                onModeChanged: (m) => setState(() => _sPenMode = m),
                color: activeColor,
                onColorChanged: (c) => setState(() {
                  if (_sPenMode == StylusMode.highlight) {
                    _hlColor = c;
                  } else if (_sPenMode == StylusMode.laser) {
                    _laserColor = c;
                  } else {
                    _penColor = c;
                  }
                }),
                strokeWidth: activeW,
                onStrokeWidthChanged: (v) => setState(() {
                  if (_sPenMode == StylusMode.highlight) {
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
                onClear: _curStrokes().isNotEmpty
                    ? () {
                        _pushUndo();
                        setState(() => _curStrokes().clear());
                        _paintRev.value++;
                      }
                    : null,
                onExportOrSave: _curStrokes().isNotEmpty ? _saveAnnotatedImage : null,
                exportLabel: tr('حفظ الصورة', 'Save image'),
                onClose: () => setState(() => _sPenActive = false),
              ),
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
                    if (isStylusEvent(e) || _sPenActive) {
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
                  child: Stack(fit: StackFit.expand, children: [
                    RepaintBoundary(
                      key: _imgKey,
                      child: Stack(fit: StackFit.expand, children: [
                        PageView.builder(
                          controller: pc,
                          physics: drawActive ? const NeverScrollableScrollPhysics() : null,
                          itemCount: _imgs.length,
                          onPageChanged: (i) {
                            _undo.clear();
                            _redo.clear();
                            setState(() => cur = i);
                            _paintRev.value++;
                          },
                          itemBuilder: (_, i) {
                            final origPath = _imgs[i].path;
                            Widget buildPv(String displayPath) {
                              final rawImg = FileImage(File(displayPath));
                              return RotatedBox(
                                quarterTurns: rot[i] ?? 0,
                                child: PhotoView(
                                  key: ValueKey('${displayPath}_${_revBump}_$_hdFullRes'),
                                  imageProvider: _hdFullRes
                                      ? rawImg
                                      : ResizeImage.resizeIfNeeded(2560, null, rawImg),
                                  minScale: PhotoViewComputedScale.contained,
                                  maxScale: PhotoViewComputedScale.covered * 4,
                                ),
                              );
                            }

                            if (!isHeicPath(origPath)) return buildPv(origPath);
                            final cacheKey = '$origPath::${_hdFullRes ? 0 : 2560}';
                            final cached = _heicDecodedPaths[cacheKey];
                            if (cached != null && File(cached).existsSync()) {
                              return buildPv(cached);
                            }
                            return FutureBuilder<String>(
                              future: _ensureDisplayImagePath(origPath),
                              builder: (_, snap) {
                                if (!snap.hasData) {
                                  return const Center(child: CircularProgressIndicator());
                                }
                                return buildPv(snap.data!);
                              },
                            );
                          },
                        ),
                        IgnorePointer(
                          child: ValueListenableBuilder<int>(
                            valueListenable: _paintRev,
                            builder: (_, _, _) => CustomPaint(
                              painter: _ImgStrokePainter(_curStrokes()),
                              size: size,
                            ),
                          ),
                        ),
                      ]),
                    ),
                    IgnorePointer(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _paintRev,
                        builder: (_, _, _) => CustomPaint(
                          painter: StylusHoverAndLaserPainter(
                            hoverLocalPos: _hoverLocal,
                            cursorColor: activeColor,
                            cursorRadius: activeW * 0.5,
                            isEraserCursor: _sPenMode == StylusMode.eraser || _isSideEraserDown,
                            isLaserCursor: _sPenMode == StylusMode.laser,
                            laserPoints: _laserPts,
                            laserColor: _laserColor,
                            showHover: _sPenActive && AppState.stylusHoverCursor.value,
                          ),
                          size: size,
                        ),
                      ),
                    ),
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
                          if (_sPenMode == StylusMode.eraser || _isSideEraserDown) {
                            if (_hitErase(normOf(d.localPosition))) {
                              _pushUndo();
                              _paintRev.value++;
                              setState(() {});
                            }
                          }
                        },
                        onPanStart: (d) {
                          final norm = normOf(d.localPosition);
                          _undoPushed = false;
                          if (_sPenMode == StylusMode.laser) {
                            _laserPts.add(LaserTrailPoint(norm, DateTime.now()));
                            _ensureLaserTimer();
                            _paintRev.value++;
                            return;
                          }
                          if (_sPenMode == StylusMode.eraser || _isSideEraserDown) {
                            _pushUndo();
                            _undoPushed = true;
                            if (_hitErase(norm)) _paintRev.value++;
                            return;
                          }
                          _pushUndo();
                          _undoPushed = true;
                          final st = StylusLayerStroke(
                            pts: [norm],
                            pressures: [_lastPressure],
                            color: _sPenMode == StylusMode.highlight ? _hlColor : _penColor,
                            widthPx: _sPenMode == StylusMode.highlight ? _hlW : _penW,
                            highlight: _sPenMode == StylusMode.highlight,
                          );
                          _activeStroke = st;
                          _curStrokes().add(st);
                          _paintRev.value++;
                        },
                        onPanUpdate: (d) {
                          final norm = normOf(d.localPosition);
                          if (_sPenMode == StylusMode.laser) {
                            _laserPts.add(LaserTrailPoint(norm, DateTime.now()));
                            _ensureLaserTimer();
                            _paintRev.value++;
                            return;
                          }
                          if (_sPenMode == StylusMode.eraser || _isSideEraserDown) {
                            if (!_undoPushed) {
                              _pushUndo();
                              _undoPushed = true;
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
                          _activeStroke = null;
                          _undoPushed = false;
                          if (mounted) setState(() {});
                        },
                      ),
                  ]),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
