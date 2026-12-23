import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import 'core.dart';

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
  bool night = false;
  int page = 1;

  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    Widget viewer = PdfViewer.file(
      f.path,
      controller: ctrl,
      initialPageNumber: AppState.lastPage(f.path),
      passwordProvider: () => _askPassword(context),
      params: PdfViewerParams(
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
          -1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0,
        ]),
        child: viewer,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(f.name, overflow: TextOverflow.ellipsis),
        actions: [
          ValueListenableBuilder(
            valueListenable: AppState.favs,
            builder: (_, l, __) => IconButton(
              icon: Icon(l.contains(f.path) ? Icons.star : Icons.star_border),
              onPressed: () => AppState.toggleFav(f.path),
            ),
          ),
          IconButton(
            tooltip: t('night'),
            icon: Icon(night ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => setState(() => night = !night),
          ),
          IconButton(tooltip: t('goto'), icon: const Icon(Icons.pin), onPressed: _goto),
          IconButton(tooltip: t('share'), icon: const Icon(Icons.share), onPressed: () => shareFile(f.path)),
        ],
      ),
      body: viewer,
    );
  }

  Future<void> _goto() async {
    final tc = TextEditingController();
    final n = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('goto')),
        content: TextField(controller: tc, keyboardType: TextInputType.number, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t('cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, int.tryParse(tc.text)), child: Text(t('ok'))),
        ],
      ),
    );
    if (n != null) ctrl.goToPage(pageNumber: n);
  }
}

Future<String?> _askPassword(BuildContext context) async {
  final tc = TextEditingController();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Text('Password'),
      content: TextField(controller: tc, obscureText: true, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(t('cancel'))),
        TextButton(onPressed: () => Navigator.pop(c, tc.text), child: Text(t('ok'))),
      ],
    ),
  );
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
