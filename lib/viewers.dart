import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import 'core.dart';
import 'pdf_tools.dart';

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
        body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(t('soon'), textAlign: TextAlign.center))),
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
  late final PdfTextSearcher searcher = PdfTextSearcher(ctrl)..addListener(() => mounted ? setState(() {}) : null);
  final qc = TextEditingController();
  bool night = false, searching = false;
  int page = 1;
  String? pw;

  @override
  void dispose() {
    searcher.dispose();
    super.dispose();
  }

  List<int> get bookmarks =>
      (AppState.prefs.getStringList('bm:${widget.f.path}') ?? []).map(int.parse).toList()..sort();

  void _toggleBookmark() {
    final l = bookmarks;
    l.contains(page) ? l.remove(page) : l.add(page);
    AppState.prefs.setStringList('bm:${widget.f.path}', l.map((e) => '$e').toList());
    setState(() {});
  }

  void _tool(String v) {
    final path = widget.f.path;
    Widget? w;
    switch (v) {
      case 'annotate':
        w = AnnotateScreen(path);
      case 'organize':
        w = OrganizeScreen(path);
      case 'split':
        return splitDialog(context, path);
      case 'compress':
        return compressDialog(context, path);
      case 'images':
        busy(context, (st) => pdfToImages(context, path, st)).then((r) {
          if (r != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r)));
        });
        return;
      case 'unlock':
        busy(context, (st) => unlockPdf(context, path)).then((r) => r == null ? null : savedSnack(context, r));
        return;
      case 'tools':
        w = const PdfToolsScreen();
    }
    if (w != null) Navigator.push(context, MaterialPageRoute(builder: (_) => w!));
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
            const TabBar(tabs: [Tab(icon: Icon(Icons.grid_view)), Tab(icon: Icon(Icons.list)), Tab(icon: Icon(Icons.bookmark))]),
            Expanded(
              child: PdfDocumentViewBuilder.file(
                widget.f.path,
                passwordProvider: () => pw,
                builder: (c, doc) {
                  if (doc == null) return const Center(child: CircularProgressIndicator());
                  return TabBarView(children: [
                    GridView.builder(
                      padding: const EdgeInsets.all(8),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, childAspectRatio: .62, crossAxisSpacing: 8, mainAxisSpacing: 8),
                      itemCount: doc.pages.length,
                      itemBuilder: (_, i) => InkWell(
                        onTap: () {
                          Navigator.pop(context);
                          ctrl.goToPage(pageNumber: i + 1);
                        },
                        child: Column(children: [
                          Expanded(child: PdfPageView(document: doc, pageNumber: i + 1, maximumDpi: 80)),
                          Text('${i + 1}', style: TextStyle(fontWeight: i + 1 == page ? FontWeight.bold : null)),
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
                                leading: const Icon(Icons.bookmark),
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

  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    Widget viewer = PdfViewer.file(
      f.path,
      controller: ctrl,
      initialPageNumber: AppState.lastPage(f.path),
      passwordProvider: () async => pw = await askText(context, 'Password', obscure: true),
      params: PdfViewerParams(
        pagePaintCallbacks: [searcher.pageTextMatchPaintCallback],
        onPageChanged: (n) {
          if (n != null) {
            page = n;
            AppState.saveLastPage(f.path, n);
            setState(() {});
          }
        },
      ),
    );
    if (night) {
      viewer = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          -1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0, //
        ]),
        child: viewer,
      );
    }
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
            : Text('${f.name}  ($page)', overflow: TextOverflow.ellipsis),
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
                IconButton(icon: const Icon(Icons.search), onPressed: () => setState(() => searching = true)),
                IconButton(icon: Icon(marked ? Icons.bookmark : Icons.bookmark_border), onPressed: _toggleBookmark),
                IconButton(icon: const Icon(Icons.view_sidebar), onPressed: _panel),
                IconButton(
                  tooltip: t('night'),
                  icon: Icon(night ? Icons.light_mode : Icons.dark_mode),
                  onPressed: () => setState(() => night = !night),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    switch (v) {
                      case 'goto':
                        _goto();
                      case 'share':
                        shareFile(f.path);
                      case 'fav':
                        AppState.toggleFav(f.path);
                      default:
                        _tool(v);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'goto', child: Text(t('goto'))),
                    PopupMenuItem(value: 'fav', child: Text(t('favs'))),
                    PopupMenuItem(value: 'share', child: Text(t('share'))),
                    const PopupMenuDivider(),
                    const PopupMenuItem(value: 'annotate', child: Text('Annotate / تعليق وتوقيع')),
                    const PopupMenuItem(value: 'organize', child: Text('Organize pages / ترتيب الصفحات')),
                    const PopupMenuItem(value: 'split', child: Text('Split / تقسيم')),
                    const PopupMenuItem(value: 'compress', child: Text('Compress / ضغط')),
                    const PopupMenuItem(value: 'images', child: Text('To images / إلى صور')),
                    const PopupMenuItem(value: 'unlock', child: Text('Unlock copy / نسخة بدون حماية')),
                    const PopupMenuItem(value: 'tools', child: Text('PDF Tools')),
                  ],
                ),
              ],
      ),
      body: viewer,
    );
  }

  Future<void> _goto() async {
    final s = await askText(context, t('goto'));
    final n = int.tryParse(s ?? '');
    if (n != null) ctrl.goToPage(pageNumber: n);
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
