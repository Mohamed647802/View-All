import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:photo_view/photo_view.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'core.dart';
import 'image_convert.dart';
import 'other_viewers.dart';
import 'pdf_convert.dart';
import 'pdf_editor.dart';
import 'pdf_tools.dart';
import 'tool_thumbs.dart';
import 'tts_helper.dart';

void openFile(
  BuildContext c,
  FInfo f, {
  List<FInfo>? siblings,
  bool forceViewOnly = false,
  bool startInEditMode = false,
}) {
  AppState.addRecent(f.path);
  Widget w;
  switch (f.type) {
    case FType.pdf:
      w = PdfScreen(f, forceViewOnly: forceViewOnly, startInEditMode: startInEditMode);
    case FType.image:
      final imgs = (siblings ?? [f]).where((x) => x.type == FType.image).toList();
      w = ImageScreen(imgs, imgs.indexWhere((x) => x.path == f.path).clamp(0, 9999));
    case FType.video:
      w = MediaViewerScreen(f, isVideo: true);
    case FType.audio:
      w = MediaViewerScreen(f, isVideo: false);
    case FType.office:
      w = OfficeViewerScreen(f);
    case FType.code:
    case FType.other:
      w = CodeViewerScreen(f, forceViewOnly: forceViewOnly);
    case FType.archive:
      w = ArchiveViewerScreen(f);
    case FType.book:
      w = EpubViewerScreen(f);
    case FType.apk:
      w = ApkViewerScreen(f);
  }
  Navigator.push(c, MaterialPageRoute(builder: (_) => w));
}

void shareFile(String path) =>
    SharePlus.instance.share(ShareParams(files: [XFile(path)]));

class _PageAnnPainter extends CustomPainter {
  final List<AnnItem> items;
  final int? selectedId;
  _PageAnnPainter(this.items, this.selectedId);

  @override
  void paint(Canvas canvas, Size size) {
    paintAnnotations(canvas, size, items, selectedId: selectedId);
  }

  @override
  bool shouldRepaint(covariant _PageAnnPainter o) => true;
}

class PdfScreen extends StatefulWidget {
  final FInfo f;
  final bool startInEditMode;
  final bool forceViewOnly;
  const PdfScreen(
    this.f, {
    this.startInEditMode = false,
    this.forceViewOnly = false,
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

  PdfDocument? _doc;
  bool night = false, searching = false, showTtsBar = false;
  late int page = AppState.lastPage(widget.f.path);
  String? pw;

  // Inline multi-page editor + silent auto-save state
  bool editing = false;
  PdfSaveMode? _sessionMode;
  String? _sessionCopyPath;
  String? _basePdfPath;
  Timer? _autoSaveTimer;
  bool _autoSaving = false;
  bool _autoSaveQueued = false;
  bool _autoSaveError = false;
  bool _autoSavedOnce = false;
  bool _hasUnflushedAutoSave = false;
  bool _disposed = false;
  Completer<void>? _activeSaveCompleter;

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

  @override
  void initState() {
    super.initState();
    ctrl.addListener(_onCtrlScroll);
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
    ctrl.removeListener(_onCtrlScroll);
    _scrollBarTimer?.cancel();
    _scrollBarActive.dispose();
    _autoSaveTimer?.cancel();
    final bp = _basePdfPath;
    if (bp != null && !_autoSaving) {
      File(bp).delete().catchError((_) => File(bp));
    }
    TtsController.instance.stop();
    searcher.dispose();
    qc.dispose();
    _paintRev.dispose();
    super.dispose();
  }

  void _repaint() => _paintRev.value++;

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

  Future<String> _ensureBasePdfCopy() async {
    final existing = _basePdfPath;
    if (existing != null && await File(existing).exists()) return existing;
    final tmp = p.join(
      Directory.systemTemp.path,
      'va_base_${DateTime.now().microsecondsSinceEpoch}.pdf',
    );
    await File(curFile.path).copy(tmp);
    _basePdfPath = tmp;
    return tmp;
  }

  void _deleteBaseCopy() {
    final bp = _basePdfPath;
    _basePdfPath = null;
    if (bp != null) {
      File(bp).delete().catchError((_) => File(bp));
    }
  }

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

  void _scheduleAutoSave() {
    if (!AppState.autoSavePdf.value || isViewOnly || _sessionMode == null) return;
    _hasUnflushedAutoSave = true;
    _autoSaveError = false;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 650), () {
      _runAutoSave();
    });
  }

  Future<String?> _runAutoSave({bool force = false}) async {
    if ((!force && !AppState.autoSavePdf.value) || isViewOnly || _sessionMode == null) {
      return null;
    }
    if (_autoSaving) {
      _autoSaveQueued = true;
      await _activeSaveCompleter?.future;
      return _sessionCopyPath ?? curFile.path;
    }

    _autoSaving = true;
    _autoSaveError = false;
    _activeSaveCompleter = Completer<void>();
    if (mounted) setState(() {});

    String? savedPath;
    try {
      do {
        _autoSaveQueued = false;
        final base = await _ensureBasePdfCopy();
        final snap = _snapshot();
        final target = await _resolveSessionTarget();
        final res = await bakeAnnotationsSilent(
          basePdfPath: base,
          password: pw,
          snapshot: snap,
          target: target,
        );
        if (res != null) {
          savedPath = res;
          if (_sessionMode == PdfSaveMode.copy) {
            _sessionCopyPath = res;
          }
          _autoSavedOnce = true;
          AppState.addRecent(res);
        }
        if (!_autoSaveQueued) {
          _hasUnflushedAutoSave = false;
          _dirty = false;
        }
      } while (_autoSaveQueued);
    } catch (_) {
      _autoSaveError = true;
    } finally {
      _autoSaving = false;
      final comp = _activeSaveCompleter;
      _activeSaveCompleter = null;
      if (comp != null && !comp.isCompleted) comp.complete();
      if (_disposed) {
        _deleteBaseCopy();
      } else if (mounted) {
        setState(() {});
      }
    }
    return savedPath;
  }

  Future<void> _flushAutoSaveAndBump({bool bump = true}) async {
    _autoSaveTimer?.cancel();
    if (_autoSaving) {
      await _activeSaveCompleter?.future;
    }
    if ((_hasUnflushedAutoSave || _dirty) && AppState.autoSavePdf.value && !isViewOnly && _sessionMode != null) {
      await _runAutoSave(force: true);
    }
    if (bump && _autoSavedOnce) {
      final pth = _sessionCopyPath ?? curFile.path;
      AppState.bumpFileRev(pth);
      loadIndex();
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
      _dirty = true;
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
      _dirty = true;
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
    if (widget.startInEditMode && !_didAutoStartEdit) {
      _didAutoStartEdit = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !editing) _toggleEditMode();
      });
    }
  }

  Future<void> _toggleEditMode() async {
    if (editing) {
      await _flushAutoSaveAndBump(bump: false);
      if (!mounted) return;
      setState(() {
        editing = false;
        selectedId = null;
        selectedPageIdx = null;
      });
      _repaint();
      return;
    }

    if (isViewOnly) {
      final copyPath = await promptViewOnlyCreateCopy(context, curFile.path, doc: _doc);
      if (copyPath == null || !mounted) return;
      _deleteBaseCopy();
      setState(() {
        curFile = infoOf(copyPath);
        _curForcedViewOnly = false;
        isViewOnly = false;
        _sessionMode = PdfSaveMode.same;
        _sessionCopyPath = null;
        _autoSavedOnce = false;
        editing = true;
        tool = EditTool.pen;
      });
      AppState.addRecent(copyPath);
      _ensureBasePdfCopy();
      return;
    }

    if (_sessionMode == null) {
      final mode = await resolveUpfrontEditMode(context, curFile.path);
      if (mode == null || !mounted) return;
      _sessionMode = mode;
    }

    _ensureBasePdfCopy();
    setState(() {
      editing = true;
      if (tool == EditTool.pan) tool = EditTool.pen;
    });
  }

  Future<void> _saveEdits() async {
    final d = _doc;
    if (d == null) return;
    final hasAny = pagesItems.values.any((l) => l.isNotEmpty);
    if (!hasAny && !_autoSavedOnce) {
      notifyCmd(context, tr('لا توجد تعديلات لحفظها', 'No edits to save'), icon: Icons.info_outline);
      return;
    }

    if (isViewOnly) {
      final copyPath = await promptViewOnlyCreateCopy(context, curFile.path, doc: d);
      if (copyPath == null || !mounted) return;
      _deleteBaseCopy();
      curFile = infoOf(copyPath);
      _curForcedViewOnly = false;
      isViewOnly = false;
      _sessionMode = PdfSaveMode.same;
    }

    final mode = _sessionMode ?? await resolveUpfrontEditMode(context, curFile.path);
    if (mode == null || !mounted) return;
    _sessionMode = mode;

    _autoSaveTimer?.cancel();
    final savedPath = await _runAutoSave(force: true);
    if (savedPath == null || !mounted) return;

    notifyCmd(
      context,
      mode == PdfSaveMode.copy
          ? tr('تم الحفظ في النسخة الجديدة: ${p.basename(savedPath)}', 'Saved to copy: ${p.basename(savedPath)}')
          : tr('تم حفظ التعديل في نفس الملف', 'Saved to current PDF'),
      icon: Icons.check_circle,
    );
  }

  void _applySavedPath(String? savedPath) {
    if (savedPath == null || !mounted) return;
    _autoSaveTimer?.cancel();
    _deleteBaseCopy();
    setState(() {
      curFile = infoOf(savedPath);
      isViewOnly = false;
      _curForcedViewOnly = false;
      pagesItems.clear();
      _undoStack.clear();
      _redoStack.clear();
      _dirty = false;
      _autoSavedOnce = false;
      _hasUnflushedAutoSave = false;
      _autoSaveError = false;
      _sessionCopyPath = null;
    });
    _repaint();
    AppState.addRecent(savedPath);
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
    if (const {'organize', 'watermark', 'numbers', 'split', 'compress', 'images', 'unlock', 'share'}.contains(v)) {
      await _flushAutoSaveAndBump();
      if (!mounted) return;
    }
    final path = _sessionCopyPath ?? curFile.path;
    switch (v) {
      case 'annotate':
        await _toggleEditMode();
      case 'organize':
        final saved = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => OrganizeScreen(path, forcedViewOnly: _curForcedViewOnly)),
        );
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
      'annotate': (ThumbKind.annotate, tr('كتابة وتعليق وتوقيع', 'Write & annotate'), tr('تعديل مباشر داخل صفحات الملف', 'Edit inline on pages')),
      'organize': (ThumbKind.organize, tr('ترتيب وتدوير وحذف الصفحات', 'Organize pages'), tr('سحب، تدوير، تكرار، إضافة بيضاء/صور', 'Reorder, rotate, insert')),
      'extract': (ThumbKind.extractText, tr('استخراج ونسخ النص', 'Extract text'), tr('نسخ النص أو حفظه TXT', 'Copy or save as .txt')),
      'watermark': (ThumbKind.watermark, tr('علامة مائية', 'Watermark'), tr('ختم نص مائل أو أعلى/أسفل', 'Diagonal/header/footer stamp')),
      'numbers': (ThumbKind.pageNumbers, tr('ترقيم الصفحات', 'Page numbers'), tr('إضافة أرقام الصفحات تلقائياً', 'Auto bottom numbering')),
      'split': (ThumbKind.split, tr('تقسيم / استخراج صفحات', 'Split / extract'), tr('فصل نطاق محدد إلى ملف جديد', 'Extract range to PDF')),
      'compress': (ThumbKind.compress, tr('ضغط حجم PDF', 'Compress PDF'), tr('تصغير حجم الملف', 'Reduce file size')),
      'images': (ThumbKind.pdfToImg, tr('تحويل PDF ← صور', 'PDF → Images'), tr('اختيار مصغّرات الصفحات للتحويل', 'Pick page thumbnails')),
      'unlock': (ThumbKind.unlock, tr('فك الحماية', 'Unlock PDF'), tr('إزالة كلمة المرور', 'Remove password')),
      'panel': (ThumbKind.thumbnails, tr('الصفحات المصغّرة والفهرس', 'Thumbnails & outline'), tr('معاينة سريعة للانتقال', 'Quick jump panel')),
      'night': (ThumbKind.nightMode, tr('وضع القراءة الليلي', 'Night mode'), night ? tr('مفعّل الآن', 'Currently ON') : tr('متوقف', 'Currently OFF')),
      'goto': (ThumbKind.gotoPage, tr('اذهب لصفحة', 'Go to page'), '${t('page')} $page / ${_doc?.pages.length ?? '?'}'),
      'bookmark': (ThumbKind.bookmark, marked ? tr('إزالة علامة مرجعية', 'Remove bookmark') : tr('إضافة علامة مرجعية', 'Bookmark page'), '${t('page')} $page'),
      'tts': (ThumbKind.tts, tr('قراءة صوتية (TTS)', 'Read aloud'), showTtsBar ? tr('إيقاف القراءة', 'Stop reading') : tr('بدء قراءة الصفحة', 'Read current page')),
      'fav': (ThumbKind.favorite, AppState.favs.value.contains(curFile.path) ? tr('إزالة من المفضلة', 'Unfavorite') : tr('إضافة للمفضلة', 'Add to favorites'), tr('وصول سريع من تبويب المفضلة', 'Quick access')),
      'share': (ThumbKind.share, tr('مشاركة الملف', 'Share PDF'), tr('إرسال عبر التطبيقات', 'Send to apps')),
      'tools': (ThumbKind.merge, tr('كل أدوات PDF الشاملة', 'All PDF Tools'), tr('فتح قسم الأدوات المستقل', 'Standalone tools hub')),
    };

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (b) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(b).size.height * 0.78,
          child: ValueListenableBuilder<List<String>>(
            valueListenable: AppState.pdfMenuOrder,
            builder: (_, order, _) => Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(children: [
                  Expanded(child: Text(tr('أدوات وخيارات PDF', 'PDF tools & options'), style: const TextStyle(fontSize: 17))),
                  TextButton.icon(
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(tr('استعادة', 'Reset')),
                    onPressed: AppState.resetPdfMenuOrder,
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
                ]),
              ),
              const Divider(height: 1),
              Expanded(
                child: ClipRect(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                    itemCount: order.length,
                    onReorder: (oldIdx, newIdx) {
                      final next = [...order];
                      if (newIdx > oldIdx) newIdx--;
                      final item = next.removeAt(oldIdx);
                      next.insert(newIdx, item);
                      AppState.setPdfMenuOrder(next);
                    },
                    itemBuilder: (_, i) {
                      final id = order[i];
                      final e = map[id]!;
                      return Card(
                        key: ValueKey('menu_$id'),
                        margin: const EdgeInsets.only(bottom: 5),
                        child: ListTile(
                          leading: ToolThumb(e.$1, size: 44),
                          title: Text(e.$2),
                          subtitle: Text(e.$3, maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: const Icon(Icons.drag_handle),
                          onTap: () {
                            Navigator.pop(b);
                            _tool(id);
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  void _panel() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => SizedBox(
        height: MediaQuery.of(context).size.height * .75,
        child: DefaultTabController(
          length: 3,
          child: Column(children: [
            const TabBar(tabs: [
              Tab(icon: Icon(Icons.grid_view)),
              Tab(icon: Icon(Icons.list)),
              Tab(icon: Icon(Icons.bookmark)),
            ]),
            Expanded(
              child: PdfDocumentViewBuilder(
                documentRef: _docRef(),
                builder: (c, doc) {
                  if (doc == null) return const Center(child: CircularProgressIndicator());
                  return TabBarView(children: [
                    GridView.builder(
                      padding: const EdgeInsets.all(8),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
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

  Future<void> _handlePageTap(int pageIdx, TapUpDetails d, Size s) async {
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
    if (tool == EditTool.pan || tool == EditTool.text || tool == EditTool.sign || tool == EditTool.stamp) {
      return;
    }
    final n = _norm(d.localFocalPoint, s);
    final list = _listOf(pageIdx);
    _activePageIdx = pageIdx;

    if (tool == EditTool.eraser) {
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
        it = AnnItem(id: nextAnnId(), type: AnnType.pen, pts: [n], color: color, strokeW: strokeW, opacity: opacity);
      case EditTool.highlight:
        it = AnnItem(
          id: nextAnnId(),
          type: AnnType.highlight,
          pts: highlightStraight ? [n, n] : [n],
          color: highlightColor,
          strokeW: highlightW,
          opacity: opacity,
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
    final list = _listOf(_activePageIdx ?? pageIdx);
    if (tool == EditTool.eraser) {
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
      if (act.type == AnnType.text || act.type == AnnType.stamp || act.type == AnnType.sign) {
        act.pos = Offset((act.pos.dx + delta.dx).clamp(0.0, 1.0), (act.pos.dy + delta.dy).clamp(0.0, 1.0));
      } else {
        for (var i = 0; i < act.pts.length; i++) {
          act.pts[i] = Offset((act.pts[i].dx + delta.dx).clamp(0.0, 1.0), (act.pts[i].dy + delta.dy).clamp(0.0, 1.0));
        }
      }
      _repaint();
      return;
    }

    if (act.type == AnnType.pen || (act.type == AnnType.highlight && !highlightStraight)) {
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

  Widget _mainActionBar() {
    final cs = Theme.of(context).colorScheme;
    final canSave = _dirty || _hasUnflushedAutoSave || _autoSaveError;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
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
                if (v && (_dirty || _hasUnflushedAutoSave)) {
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
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _doc?.pages.length;
    final curPageHasEdits = (pagesItems[(page - 1).clamp(0, 99999)]?.isNotEmpty ?? false);
    final needFlushOnPop = _autoSaving || _hasUnflushedAutoSave || _autoSavedOnce || (_dirty && AppState.autoSavePdf.value);
    final needPromptOnPop = _dirty && !AppState.autoSavePdf.value;
    return PopScope(
      canPop: !needFlushOnPop && !needPromptOnPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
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
          if (_autoSavedOnce) {
            AppState.bumpFileRev(_sessionCopyPath ?? curFile.path);
            loadIndex();
          }
          if (context.mounted) Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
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
                    tooltip: tr('الصفحات والفهرس', 'Thumbnails & outline'),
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
          _mainActionBar(),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: AppState.fileRev,
              builder: (_, _, _) {
                final rev = AppState.revOf(curFile.path);
                Widget viewer = PdfViewer(
                  _docRef(),
                  key: ValueKey('${curFile.path}:$rev'),
                  controller: ctrl,
                  initialPageNumber: page.clamp(1, 99999),
                  params: PdfViewerParams(
                    pagePaintCallbacks: [searcher.pageTextMatchPaintCallback],
                    onDocumentChanged: (d) {
                      _doc = d;
                      if (d != null) _detectViewOnly(d);
                    },
                    onPageChanged: (n) {
                      if (n != null) {
                        page = n;
                        AppState.saveLastPage(curFile.path, n);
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
                      final paintWidget = ValueListenableBuilder<int>(
                        valueListenable: _paintRev,
                        builder: (_, _, _) => CustomPaint(
                          painter: _PageAnnPainter(
                            pagesItems[pageIdx] ?? const [],
                            selectedPageIdx == pageIdx ? selectedId : null,
                          ),
                          size: Size(pageRect.width, pageRect.height),
                        ),
                      );
                      if (!editing || tool == EditTool.pan) {
                        return [IgnorePointer(child: paintWidget)];
                      }
                      return [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) => _handlePageTap(pageIdx, d, pageRect.size),
                          onScaleStart: (d) => _handleScaleStart(pageIdx, d, pageRect.size),
                          onScaleUpdate: (d) => _handleScaleUpdate(pageIdx, d, pageRect.size),
                          onScaleEnd: _handleScaleEnd,
                          child: paintWidget,
                        ),
                      ];
                    },
                  ),
                );
                if (night) {
                  viewer = ColorFiltered(
                    colorFilter: const ColorFilter.matrix([
                      -1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0,
                    ]),
                    child: viewer,
                  );
                }
                return viewer;
              },
            ),
          ),
          if (editing)
            InlineEditBottomPanel(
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
            ),
          if (showTtsBar) _ttsControlBar(),
        ]),
      ),
    );
  }
}

class ImageScreen extends StatefulWidget {
  final List<FInfo> imgs;
  final int index;
  const ImageScreen(this.imgs, this.index, {super.key});
  @override
  State<ImageScreen> createState() => _ImageScreenState();
}

class _ImageScreenState extends State<ImageScreen> {
  late final PageController pc = PageController(initialPage: widget.index);
  late int cur = widget.index;
  final rot = <int, int>{};
  Timer? slide;

  @override
  void dispose() {
    slide?.cancel();
    super.dispose();
  }

  void _toggleSlide() {
    if (slide != null) {
      slide!.cancel();
      slide = null;
    } else {
      slide = Timer.periodic(const Duration(seconds: 3), (_) {
        final n = (cur + 1) % widget.imgs.length;
        pc.animateToPage(n, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      });
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.imgs[cur];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(f.name, overflow: TextOverflow.ellipsis),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
              icon: const Icon(Icons.transform, size: 17),
              label: Text(tr('تحويل', 'Convert')),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ImageConvertScreen(initialPaths: [f.path])),
              ),
            ),
          ),
          IconButton(
            tooltip: t('slideshow'),
            icon: Icon(slide != null ? Icons.pause : Icons.slideshow),
            onPressed: _toggleSlide,
          ),
          IconButton(
            tooltip: t('rotate'),
            icon: const Icon(Icons.rotate_right),
            onPressed: () => setState(() => rot[cur] = ((rot[cur] ?? 0) + 1) % 4),
          ),
          IconButton(icon: const Icon(Icons.share), onPressed: () => shareFile(f.path)),
        ],
      ),
      body: PageView.builder(
        controller: pc,
        itemCount: widget.imgs.length,
        onPageChanged: (i) => setState(() => cur = i),
        itemBuilder: (_, i) => RotatedBox(
          quarterTurns: rot[i] ?? 0,
          child: PhotoView(
            imageProvider: FileImage(File(widget.imgs[i].path)),
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.covered * 4,
          ),
        ),
      ),
    );
  }
}
