import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import 'core.dart';
import 'pdf_convert.dart';
import 'pdf_editor.dart';
import 'pdf_tools.dart';
import 'tts_helper.dart';

void openFile(BuildContext c, FInfo f, {List<FInfo>? siblings}) {
  AppState.addRecent(f.path);
  Widget w;
  switch (f.type) {
    case FType.pdf:
      w = PdfScreen(f);
    case FType.image:
      final imgs = (siblings ?? [f]).where((x) => x.type == FType.image).toList();
      w = ImageScreen(imgs, imgs.indexWhere((x) => x.path == f.path).clamp(0, 9999));
    default:
      w = Scaffold(
        appBar: AppBar(title: Text(f.name)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(t('soon'), textAlign: TextAlign.center),
          ),
        ),
      );
  }
  Navigator.push(c, MaterialPageRoute(builder: (_) => w));
}

void shareFile(String path) =>
    SharePlus.instance.share(ShareParams(files: [XFile(path)]));

class PdfScreen extends StatefulWidget {
  final FInfo f;
  const PdfScreen(this.f, {super.key});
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
  late FInfo curFile = widget.f;
  PdfDocument? _doc;
  bool night = false, searching = false, showTtsBar = false;
  late int page = AppState.lastPage(widget.f.path);
  String? pw;

  @override
  void dispose() {
    TtsController.instance.stop();
    searcher.dispose();
    qc.dispose();
    super.dispose();
  }

  PdfDocumentRefFile _docRef() => PdfDocumentRefFile(
        curFile.path,
        key: PdfDocumentRefKey(curFile.path, [AppState.revOf(curFile.path)]),
        passwordProvider: () async =>
            pw = await askText(context, tr('كلمة المرور', 'Password'), obscure: true),
      );

  List<int> get bookmarks =>
      (AppState.prefs.getStringList('bm:${curFile.path}') ?? []).map(int.parse).toList()..sort();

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

  void _applySavedPath(String? savedPath) {
    if (savedPath == null || !mounted) return;
    if (savedPath != curFile.path) {
      setState(() => curFile = infoOf(savedPath));
      AppState.addRecent(savedPath);
      notifyCmd(context, tr('تم فتح النسخة الجديدة المعدّلة', 'Switched to new PDF copy'),
          icon: Icons.check_circle);
    } else {
      setState(() => curFile = infoOf(savedPath));
      notifyCmd(context, tr('تم تحديث نفس الملف بنجاح', 'PDF updated in place'),
          icon: Icons.check_circle);
    }
  }

  Future<void> _readCurrentPage() async {
    final d = _doc;
    if (d == null) {
      notifyCmd(context, tr('انتظر اكتمال تحميل الملف أولاً', 'Wait for document to finish loading'));
      return;
    }
    final idx = (page - 1).clamp(0, d.pages.length - 1);
    final raw = await d.pages[idx].loadText();
    final text = raw?.fullText.trim() ?? '';
    if (text.isEmpty) {
      if (mounted) {
        notifyCmd(
          context,
          tr('لا يوجد نص مقروء في الصفحة $page (قد تكون صورة)', 'No readable text on page $page'),
          icon: Icons.record_voice_over,
        );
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
      if (mounted) notifyCmd(context, tr('تم إيقاف القراءة الصوتية', 'Read aloud stopped'), icon: Icons.stop);
      return;
    }
    setState(() => showTtsBar = true);
    notifyCmd(context, tr('تم تشغيل القراءة الصوتية', 'Read aloud started'), icon: Icons.record_voice_over);
    await _readCurrentPage();
  }

  Future<void> _tool(String v) async {
    final path = curFile.path;
    switch (v) {
      case 'annotate':
        final ok = await confirmCmd(
          context,
          title: tr('كتابة وتعديل PDF', 'Annotate & edit PDF'),
          desc: tr('فتح محرر الكتابة والرسم والتظليل والأشكال والتوقيع عند الصفحة $page.',
              'Open rich editor at page $page.'),
          icon: Icons.edit_note,
        );
        if (!ok || !mounted) return;
        final saved = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => AnnotateScreen(path, initialPage: (page - 1).clamp(0, 99999))),
        );
        _applySavedPath(saved);
      case 'organize':
        final ok = await confirmCmd(
          context,
          title: tr('ترتيب وتعديل الصفحات', 'Organize pages'),
          desc: tr('سحب الصفحات لإعادة ترتيبها، تدوير، حذف، أو إضافة صفحة بيضاء وصور.',
              'Reorder, rotate, duplicate, delete, or insert pages.'),
          icon: Icons.reorder,
        );
        if (!ok || !mounted) return;
        final saved = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => OrganizeScreen(path)),
        );
        _applySavedPath(saved);
      case 'watermark':
        final saved = await watermarkPdfDialog(context, path);
        _applySavedPath(saved);
      case 'numbers':
        final saved = await pageNumbersDialog(context, path);
        _applySavedPath(saved);
      case 'extract':
        await extractTextDialog(context, path, currentPage: page);
      case 'split':
        splitDialog(context, path);
      case 'compress':
        compressDialog(context, path);
      case 'images':
        final ok = await confirmCmd(
          context,
          title: tr('تحويل PDF إلى صور', 'PDF → Images'),
          desc: tr('سيتم عرض مصغّرات كل الصفحات لتختار الصفحات المطلوبة فقط مع إمكانية المعاينة.',
              'Choose specific page thumbnails to convert with preview.'),
          icon: Icons.image,
        );
        if (!ok || !mounted) return;
        Navigator.push(context, MaterialPageRoute(builder: (_) => PdfToImagesScreen(path)));
      case 'unlock':
        final ok = await confirmCmd(
          context,
          title: tr('فك الحماية', 'Unlock PDF'),
          desc: tr('إزالة كلمة المرور عن الملف بعد إدخالها.', 'Remove password protection.'),
          icon: Icons.lock_open,
        );
        if (!ok || !mounted) return;
        final saved = await unlockPdf(context, path);
        _applySavedPath(saved);
      case 'tools':
        Navigator.push(context, MaterialPageRoute(builder: (_) => const PdfToolsScreen()));
    }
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
            Expanded(
              child: Text(
                '${t('page')} $page / ${_doc?.pages.length ?? '?'}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ActionChip(
              label: Text('${tts.rate.value}x'),
              onPressed: () {
                final r = tts.cycleRate();
                notifyCmd(context, tr('سرعة القراءة: ${r}x', 'Speech rate: ${r}x'), icon: Icons.speed);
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

  @override
  Widget build(BuildContext context) {
    final marked = bookmarks.contains(page);
    return Scaffold(
      appBar: AppBar(
        title: searching
            ? TextField(
                controller: qc,
                autofocus: true,
                decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                onSubmitted: (v) => v.isEmpty ? searcher.resetTextSearch() : searcher.startTextSearch(v),
              )
            : Text('${curFile.name}  ($page)', overflow: TextOverflow.ellipsis),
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
                IconButton(
                  tooltip: t('search'),
                  icon: const Icon(Icons.search),
                  onPressed: () {
                    setState(() => searching = true);
                    notifyCmd(context, tr('اكتب كلمة البحث واضغط Enter', 'Type search term and press Enter'),
                        icon: Icons.search);
                  },
                ),
                IconButton(
                  tooltip: tr('تعديل وكتابة', 'Annotate & edit'),
                  icon: const Icon(Icons.edit_note),
                  onPressed: () => _tool('annotate'),
                ),
                IconButton(
                  tooltip: tr('قراءة صوتية', 'Read aloud'),
                  icon: Icon(showTtsBar ? Icons.stop_circle : Icons.record_voice_over),
                  onPressed: _toggleTts,
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'bookmark':
                        _toggleBookmark();
                      case 'panel':
                        _panel();
                      case 'night':
                        setState(() => night = !night);
                        notifyCmd(
                          context,
                          night
                              ? tr('تم تفعيل الوضع الليلي للقراءة', 'Night mode enabled')
                              : tr('تم إيقاف الوضع الليلي', 'Night mode disabled'),
                          icon: night ? Icons.dark_mode : Icons.light_mode,
                        );
                      case 'goto':
                        _goto();
                      case 'share':
                        shareFile(curFile.path);
                        notifyCmd(context, tr('جاري فتح خيارات المشاركة...', 'Opening share sheet...'),
                            icon: Icons.share);
                      case 'fav':
                        AppState.toggleFav(curFile.path);
                        notifyCmd(
                          context,
                          AppState.favs.value.contains(curFile.path)
                              ? tr('تمت الإضافة للمفضلة', 'Added to favorites')
                              : tr('تمت الإزالة من المفضلة', 'Removed from favorites'),
                          icon: Icons.star,
                        );
                      default:
                        _tool(v);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'bookmark',
                      child: ListTile(
                        dense: true,
                        leading: Icon(marked ? Icons.bookmark : Icons.bookmark_border),
                        title: Text(marked
                            ? tr('إزالة علامة مرجعية', 'Remove bookmark')
                            : tr('إضافة علامة مرجعية', 'Bookmark page')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'panel',
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.view_sidebar),
                        title: Text(tr('الصفحات المصغّرة والفهرس', 'Thumbnails & outline')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'night',
                      child: ListTile(
                        dense: true,
                        leading: Icon(night ? Icons.light_mode : Icons.dark_mode),
                        title: Text(t('night')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'goto',
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.pin),
                        title: Text(t('goto')),
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(value: 'annotate', child: Text(tr('كتابة وتعليق وتوقيع', 'Annotate & sign'))),
                    PopupMenuItem(value: 'organize', child: Text(tr('ترتيب وإضافة وحذف الصفحات', 'Organize pages'))),
                    PopupMenuItem(value: 'extract', child: Text(tr('استخراج ونسخ النص', 'Extract / copy text'))),
                    PopupMenuItem(value: 'watermark', child: Text(tr('إضافة علامة مائية', 'Add watermark'))),
                    PopupMenuItem(value: 'numbers', child: Text(tr('ترقيم الصفحات', 'Add page numbers'))),
                    PopupMenuItem(value: 'split', child: Text(tr('تقسيم / استخراج صفحات', 'Split / extract'))),
                    PopupMenuItem(value: 'compress', child: Text(tr('ضغط حجم PDF', 'Compress PDF'))),
                    PopupMenuItem(value: 'images', child: Text(tr('تحويل PDF ← صور', 'PDF → Images'))),
                    PopupMenuItem(value: 'unlock', child: Text(tr('فك الحماية', 'Unlock PDF'))),
                    const PopupMenuDivider(),
                    PopupMenuItem(value: 'fav', child: Text(t('favs'))),
                    PopupMenuItem(value: 'share', child: Text(t('share'))),
                    PopupMenuItem(value: 'tools', child: Text(tr('كل أدوات PDF', 'All PDF tools'))),
                  ],
                ),
              ],
      ),
      body: Column(children: [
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
                  onDocumentChanged: (d) => _doc = d,
                  onPageChanged: (n) {
                    if (n != null) {
                      page = n;
                      AppState.saveLastPage(curFile.path, n);
                      if (mounted) setState(() {});
                    }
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
        if (showTtsBar) _ttsControlBar(),
      ]),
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
      notifyCmd(context, tr('تم إيقاف العرض التلقائي', 'Slideshow stopped'), icon: Icons.pause);
    } else {
      slide = Timer.periodic(const Duration(seconds: 3), (_) {
        final n = (cur + 1) % widget.imgs.length;
        pc.animateToPage(n, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      });
      notifyCmd(context, tr('بدأ العرض التلقائي للصور', 'Slideshow started'), icon: Icons.slideshow);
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
          IconButton(
            tooltip: t('slideshow'),
            icon: Icon(slide != null ? Icons.pause : Icons.slideshow),
            onPressed: _toggleSlide,
          ),
          IconButton(
            tooltip: t('rotate'),
            icon: const Icon(Icons.rotate_right),
            onPressed: () {
              setState(() => rot[cur] = ((rot[cur] ?? 0) + 1) % 4);
              notifyCmd(context, tr('تم تدوير الصورة 90°', 'Rotated 90°'), icon: Icons.rotate_right);
            },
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
