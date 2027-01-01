import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:photo_view/photo_view.dart';
import 'core.dart';
import 'file_thumbs.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'viewers.dart';

// ───────────────────────── Full-screen Previews ─────────────────────────

Future<void> showImagePreview(
  BuildContext c,
  String path, {
  int quarterTurns = 0,
  bool? selected,
  VoidCallback? onToggleSelect,
}) {
  var sel = selected ?? false;
  return Navigator.push(
    c,
    MaterialPageRoute(
      builder: (pc) => StatefulBuilder(
        builder: (ctx, set) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black87,
            foregroundColor: Colors.white,
            title: Text(p.basename(path), overflow: TextOverflow.ellipsis),
            actions: [
              if (onToggleSelect != null)
                TextButton.icon(
                  onPressed: () {
                    onToggleSelect();
                    set(() => sel = !sel);
                  },
                  icon: Icon(
                    sel ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: sel ? Colors.lightGreenAccent : Colors.white,
                  ),
                  label: Text(
                    sel ? tr('محددة', 'Selected') : tr('تحديد', 'Select'),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
            ],
          ),
          body: RotatedBox(
            quarterTurns: quarterTurns,
            child: isHeicPath(path)
                ? FutureBuilder<String>(
                    future: resolveHeicDisplayPath(path, maxDim: 2560),
                    builder: (_, snap) {
                      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                      return PhotoView(
                        imageProvider: FileImage(File(snap.data!)),
                        minScale: PhotoViewComputedScale.contained,
                        maxScale: PhotoViewComputedScale.covered * 4,
                        backgroundDecoration: const BoxDecoration(color: Colors.black),
                      );
                    },
                  )
                : PhotoView(
                    imageProvider: FileImage(File(path)),
                    minScale: PhotoViewComputedScale.contained,
                    maxScale: PhotoViewComputedScale.covered * 4,
                    backgroundDecoration: const BoxDecoration(color: Colors.black),
                  ),
          ),
        ),
      ),
    ),
  );
}

Future<void> showPdfPagePreview(
  BuildContext c,
  PdfDocument doc,
  int pageNumber, {
  bool? selected,
  VoidCallback? onToggleSelect,
}) {
  var sel = selected ?? false;
  return Navigator.push(
    c,
    MaterialPageRoute(
      builder: (pc) => StatefulBuilder(
        builder: (ctx, set) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black87,
            foregroundColor: Colors.white,
            title: Text('${t('page')} $pageNumber / ${doc.pages.length}'),
            actions: [
              if (onToggleSelect != null)
                TextButton.icon(
                  onPressed: () {
                    onToggleSelect();
                    set(() => sel = !sel);
                  },
                  icon: Icon(
                    sel ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: sel ? Colors.lightGreenAccent : Colors.white,
                  ),
                  label: Text(
                    sel ? tr('محددة', 'Selected') : tr('تحديد', 'Select'),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
            ],
          ),
          body: InteractiveViewer(
            minScale: 1,
            maxScale: 4.5,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: AspectRatio(
                  aspectRatio: doc.pages[pageNumber - 1].width / doc.pages[pageNumber - 1].height,
                  child: PdfPageView(
                    document: doc,
                    pageNumber: pageNumber,
                    maximumDpi: 240,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// ───────────────────────── Visual Image Grid Picker ─────────────────────────

class ImageGridPickerScreen extends StatefulWidget {
  final bool multi;
  final List<String> initialSelected;
  const ImageGridPickerScreen({
    this.multi = true,
    this.initialSelected = const [],
    super.key,
  });

  @override
  State<ImageGridPickerScreen> createState() => _ImageGridPickerScreenState();
}

class _ImageGridPickerScreenState extends State<ImageGridPickerScreen> {
  late final List<String> sel = [...widget.initialSelected];
  String q = '';
  String? volFilter; // null = all volumes
  String? folder; // null = all

  @override
  void initState() {
    super.initState();
    if (index.value == null) loadIndex();
  }

  void _toggle(String path) {
    if (!widget.multi) {
      Navigator.pop(context, [path]);
      return;
    }
    setState(() {
      if (sel.contains(path)) {
        sel.remove(path);
      } else {
        sel.add(path);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<FInfo>?>(
      valueListenable: index,
      builder: (_, allFiles, _) {
        if (allFiles == null) {
          return Scaffold(
            appBar: AppBar(title: Text(tr('اختر الصور', 'Select images'))),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        final allImgs = allFiles.where((f) => f.type == FType.image).toList()
          ..sort((a, b) => b.modified.compareTo(a.modified));

        final volCounts = <String, int>{};
        for (final f in allImgs) {
          final vp = volumeForPath(f.path).path;
          volCounts[vp] = (volCounts[vp] ?? 0) + 1;
        }
        final vols = storageVolumes.value.where((v) => (volCounts[v.path] ?? 0) > 0).toList();
        if (volFilter != null && !volCounts.containsKey(volFilter)) {
          volFilter = null;
        }

        final imgs = volFilter == null
            ? allImgs
            : allImgs.where((f) => volumeForPath(f.path).path == volFilter).toList();

        final folderCounts = <String, int>{};
        for (final f in imgs) {
          final fn = p.basename(p.dirname(f.path));
          folderCounts[fn] = (folderCounts[fn] ?? 0) + 1;
        }
        final folders = folderCounts.keys.toList()
          ..sort((a, b) => (folderCounts[b] ?? 0).compareTo(folderCounts[a] ?? 0));
        if (folder != null && !folderCounts.containsKey(folder)) {
          folder = null;
        }

        final filtered = imgs.where((f) {
          if (folder != null && p.basename(p.dirname(f.path)) != folder) return false;
          if (q.isNotEmpty && !f.name.toLowerCase().contains(q)) return false;
          return true;
        }).toList();

        return Scaffold(
          appBar: AppBar(
            title: TextField(
              decoration: InputDecoration(
                hintText: tr('ابحث في الصور...', 'Search images...'),
                border: InputBorder.none,
              ),
              onChanged: (v) => setState(() => q = v.toLowerCase()),
            ),
            actions: [
              if (widget.multi)
                IconButton(
                  tooltip: tr('تحديد الظاهر', 'Select visible'),
                  icon: const Icon(Icons.select_all),
                  onPressed: () {
                    setState(() {
                      for (final f in filtered) {
                        if (!sel.contains(f.path)) sel.add(f.path);
                      }
                    });
                    notifyCmd(context, tr('تم تحديد كل الصور الظاهرة', 'Selected visible images'),
                        icon: Icons.select_all);
                  },
                ),
            ],
          ),
          body: Column(children: [
            if (vols.length > 1)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6, left: 2),
                      child: ChoiceChip(
                        label: Text('${tr('كل الوحدات', 'All drives')} (${allImgs.length})'),
                        selected: volFilter == null,
                        onSelected: (_) => setState(() {
                          volFilter = null;
                          folder = null;
                        }),
                      ),
                    ),
                    for (final v in vols)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          avatar: Icon(volumeIcon(v), size: 16),
                          label: Text('${friendlyVolumeTitle(v)} (${volCounts[v.path]})'),
                          selected: volFilter == v.path,
                          onSelected: (_) => setState(() {
                            volFilter = v.path;
                            folder = null;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            if (folders.isNotEmpty)
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6, left: 2),
                      child: ChoiceChip(
                        label: Text('${tr('الكل', 'All')} (${imgs.length})'),
                        selected: folder == null,
                        onSelected: (_) => setState(() => folder = null),
                      ),
                    ),
                    for (final fn in folders)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text('$fn (${folderCounts[fn]})'),
                          selected: folder == fn,
                          onSelected: (_) => setState(() => folder = fn),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(child: Text(t('empty')))
                  : GridView.builder(
                      padding: const EdgeInsets.all(6),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 6,
                        mainAxisSpacing: 6,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final f = filtered[i];
                        final order = sel.indexOf(f.path);
                        final isSel = order >= 0;
                        return GestureDetector(
                          onTap: () => _toggle(f.path),
                          onLongPress: () => showImagePreview(
                            context,
                            f.path,
                            selected: isSel,
                            onToggleSelect: widget.multi ? () => _toggle(f.path) : null,
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSel ? Colors.blue : Colors.grey.withValues(alpha: .3),
                                width: isSel ? 3 : 1,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(fit: StackFit.expand, children: [
                                isHeicPath(f.path)
                                    ? FileThumbnail(f, size: 160, radius: 8)
                                    : Image.file(
                                        File(f.path),
                                        cacheWidth: 280,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                                      ),
                                if (isSel)
                                  Container(color: Colors.blue.withValues(alpha: .22)),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: isSel ? Colors.blue : Colors.black45,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white, width: 1.5),
                                    ),
                                    alignment: Alignment.center,
                                    child: isSel
                                        ? Text(
                                            '${order + 1}',
                                            style: const TextStyle(color: Colors.white, fontSize: 12),
                                          )
                                        : null,
                                  ),
                                ),
                                Positioned(
                                  bottom: 4,
                                  left: 4,
                                  child: InkWell(
                                    onTap: () => showImagePreview(
                                      context,
                                      f.path,
                                      selected: isSel,
                                      onToggleSelect: widget.multi ? () => _toggle(f.path) : null,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(Icons.visibility, color: Colors.white, size: 16),
                                    ),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (widget.multi)
              SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    border: Border(top: BorderSide(color: Colors.grey.withValues(alpha: .25))),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (sel.isNotEmpty)
                      SizedBox(
                        height: 54,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          itemCount: sel.length,
                          itemBuilder: (_, i) {
                            final path = sel[i];
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Stack(children: [
                                GestureDetector(
                                  onTap: () => showImagePreview(
                                    context,
                                    path,
                                    selected: true,
                                    onToggleSelect: () => _toggle(path),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: isHeicPath(path)
                                        ? FileThumbnail(infoOf(path), size: 48, radius: 6)
                                        : Image.file(
                                            File(path),
                                            width: 48,
                                            height: 48,
                                            cacheWidth: 140,
                                            fit: BoxFit.cover,
                                          ),
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: GestureDetector(
                                    onTap: () => setState(() => sel.removeAt(i)),
                                    child: Container(
                                      decoration: const BoxDecoration(
                                        color: Colors.red,
                                        shape: BoxShape.circle,
                                      ),
                                      padding: const EdgeInsets.all(2),
                                      child: const Icon(Icons.close, size: 11, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ]),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 6),
                    Row(children: [
                      if (sel.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(sel.clear),
                          child: Text(tr('مسح التحديد', 'Clear')),
                        ),
                      const Spacer(),
                      FilledButton.icon(
                        onPressed: sel.isEmpty ? null : () => Navigator.pop(context, sel),
                        icon: const Icon(Icons.check),
                        label: Text('${tr('تأكيد', 'Confirm')} (${sel.length})'),
                      ),
                    ]),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}

// ───────────────────────── PDF → Images (with thumbnails) ─────────────────────────

Uint8List _encodeImageBytes(List args) {
  final bytes = args[0] as Uint8List;
  final w = args[1] as int;
  final h = args[2] as int;
  final isPng = args[3] as bool;
  final im = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: bytes.buffer,
    order: img.ChannelOrder.bgra,
    numChannels: 4,
  );
  if (isPng) return Uint8List.fromList(img.encodePng(im));
  return Uint8List.fromList(img.encodeJpg(im.convert(numChannels: 3), quality: 88));
}

class PdfToImagesScreen extends StatefulWidget {
  final String pdfPath;
  const PdfToImagesScreen(this.pdfPath, {super.key});

  @override
  State<PdfToImagesScreen> createState() => _PdfToImagesScreenState();
}

class _PdfToImagesScreenState extends State<PdfToImagesScreen> {
  PdfDocument? doc;
  final selected = <int>{}; // 1-based page numbers
  bool asPng = true;
  double scale = 2.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final d = await openDoc(context, widget.pdfPath);
      if (d == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      setState(() => doc = d);
    });
  }

  @override
  void dispose() {
    doc?.dispose();
    super.dispose();
  }

  void _toggle(int n) {
    setState(() {
      if (selected.contains(n)) {
        selected.remove(n);
      } else {
        selected.add(n);
      }
    });
  }

  Future<void> _selectRange() async {
    final d = doc;
    if (d == null) return;
    final s = await askText(
      context,
      tr('تحديد نطاق صفحات', 'Select page range'),
      hint: '1-3, 5, 8-',
    );
    if (s == null || s.trim().isEmpty) return;
    final nums = parseRanges(s, d.pages.length);
    setState(() => selected.addAll(nums));
    if (mounted) {
      notifyCmd(
        context,
        tr('تم تحديد ${nums.length} صفحة', 'Selected ${nums.length} pages'),
        icon: Icons.filter_list,
      );
    }
  }

  Future<void> _convert() async {
    final d = doc;
    if (d == null || selected.isEmpty) return;
    final pages = selected.toList()..sort();
    final fmt = asPng ? 'PNG' : 'JPG';
    final ok = await confirmCmd(
      context,
      title: tr('تحويل PDF إلى صور', 'Convert PDF to images'),
      desc: tr(
        'سيتم تحويل ${pages.length} صفحة محددة إلى صور بصيغة $fmt ودقة ${scale}x وحفظها في مجلد View All بدون تعديل الملف الأصلي.',
        'Will convert ${pages.length} selected page(s) to $fmt at ${scale}x inside View All folder without modifying the original PDF.',
      ),
      icon: Icons.image,
      confirmLabel: tr('تحويل الآن', 'Convert'),
    );
    if (!ok || !mounted) return;

    final result = await busy<(String, List<String>)>(context, (st) async {
      final dir = await uniquePath(
        await outDirPath(),
        '${p.basenameWithoutExtension(widget.pdfPath)}_images',
      );
      await Directory(dir).create(recursive: true);
      final outPaths = <String>[];
      final ext = asPng ? 'png' : 'jpg';
      for (var i = 0; i < pages.length; i++) {
        final pn = pages[i];
        st('${i + 1}/${pages.length} (${t('page')} $pn)');
        final pg = d.pages[pn - 1];
        final im = await renderPage(pg, scale);
        if (im == null) continue;
        final data = await compute(_encodeImageBytes, [im.pixels, im.width, im.height, asPng]);
        im.dispose();
        final outFile = p.join(dir, 'page_${pn.toString().padLeft(3, '0')}.$ext');
        await File(outFile).writeAsBytes(data);
        outPaths.add(outFile);
      }
      loadIndex();
      return (dir, outPaths);
    });

    if (result == null || !mounted) return;
    final (dir, paths) = result;
    final openNow = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: Colors.green, size: 40),
        title: Text(tr('تم التحويل بنجاح', 'Conversion complete')),
        content: Text(
          tr('تم حفظ ${paths.length} صورة في:\n$dir', 'Saved ${paths.length} images to:\n$dir'),
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(tr('إغلاق', 'Close'))),
          if (paths.isNotEmpty)
            FilledButton.icon(
              onPressed: () => Navigator.pop(dc, true),
              icon: const Icon(Icons.photo_library),
              label: Text(tr('معاينة الصور', 'View images')),
            ),
        ],
      ),
    );
    if (openNow == true && mounted && paths.isNotEmpty) {
      final infos = paths.map(infoOf).toList();
      Navigator.push(context, MaterialPageRoute(builder: (_) => ImageScreen(infos, 0)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = doc;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('PDF ← صور', 'PDF → Images')),
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                child: Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
                  ActionChip(
                    avatar: const Icon(Icons.select_all, size: 18),
                    label: Text(tr('تحديد الكل', 'All')),
                    onPressed: () {
                      setState(() {
                        selected
                          ..clear()
                          ..addAll(List.generate(d.pages.length, (i) => i + 1));
                      });
                      notifyCmd(context, tr('تم تحديد جميع الصفحات (${d.pages.length})', 'All pages selected'));
                    },
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.deselect, size: 18),
                    label: Text(tr('إلغاء الكل', 'None')),
                    onPressed: () {
                      setState(selected.clear);
                      notifyCmd(context, tr('تم إلغاء التحديد', 'Selection cleared'));
                    },
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.format_list_numbered, size: 18),
                    label: Text(tr('نطاق', 'Range')),
                    onPressed: _selectRange,
                  ),
                  ChoiceChip(
                    label: const Text('PNG'),
                    selected: asPng,
                    onSelected: (_) {
                      setState(() => asPng = true);
                      notifyCmd(context, tr('تم اختيار صيغة PNG (جودة عالية)', 'Format: PNG'));
                    },
                  ),
                  ChoiceChip(
                    label: const Text('JPG'),
                    selected: !asPng,
                    onSelected: (_) {
                      setState(() => asPng = false);
                      notifyCmd(context, tr('تم اختيار صيغة JPG (حجم أصغر)', 'Format: JPG'));
                    },
                  ),
                  for (final sc in [1.5, 2.0, 3.0])
                    ChoiceChip(
                      label: Text('${sc}x'),
                      selected: scale == sc,
                      onSelected: (_) {
                        setState(() => scale = sc);
                        notifyCmd(context, tr('دقة الإخراج: ${sc}x', 'Resolution: ${sc}x'));
                      },
                    ),
                ]),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(10),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: adaptiveCols(MediaQuery.sizeOf(context).width, tileWidth: 165, min: 2, max: 6),
                    childAspectRatio: .68,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: d.pages.length,
                  itemBuilder: (_, i) {
                    final pn = i + 1;
                    final isSel = selected.contains(pn);
                    return GestureDetector(
                      onTap: () => _toggle(pn),
                      onLongPress: () => showPdfPagePreview(
                        context,
                        d,
                        pn,
                        selected: isSel,
                        onToggleSelect: () => _toggle(pn),
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: isSel
                              ? Colors.blue.withValues(alpha: .14)
                              : Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: .5),
                          border: Border.all(
                            color: isSel ? Colors.blue : Colors.grey.withValues(alpha: .35),
                            width: isSel ? 3 : 1,
                          ),
                        ),
                        child: Column(children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(fit: StackFit.expand, children: [
                                Container(
                                  color: Colors.white,
                                  child: PdfPageView(document: d, pageNumber: pn, maximumDpi: 130),
                                ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: CircleAvatar(
                                    radius: 13,
                                    backgroundColor: isSel ? Colors.blue : Colors.black45,
                                    child: Icon(
                                      isSel ? Icons.check : Icons.circle_outlined,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  bottom: 4,
                                  left: 4,
                                  child: InkWell(
                                    onTap: () => showPdfPagePreview(
                                      context,
                                      d,
                                      pn,
                                      selected: isSel,
                                      onToggleSelect: () => _toggle(pn),
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.all(5),
                                      decoration: BoxDecoration(
                                        color: Colors.black54,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(Icons.visibility, size: 16, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('${t('page')} $pn', style: const TextStyle(fontSize: 13)),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: selected.isEmpty ? null : _convert,
                      icon: const Icon(Icons.image),
                      label: Text(
                        tr('تحويل (${selected.length}) صفحة إلى صور',
                            'Convert (${selected.length}) page(s)'),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
    );
  }
}

// ───────────────────────── Images → PDF (with thumbnails, reorder, undo/redo) ─────────────────────────

enum _PageFit { original, a4Full, a4Margin }

class _ImgEntry {
  final String path;
  int rot; // quarter turns CW
  _ImgEntry(this.path, [this.rot = 0]);
  _ImgEntry copy() => _ImgEntry(path, rot);
}

(Uint8List, double, double)? _buildJpgForPdf(List args) {
  final bytes = args[0] as Uint8List;
  final rot = args[1] as int;
  final fitIdx = args[2] as int;
  final quality = args[3] as int;
  var im = img.decodeImage(bytes);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  if (rot % 4 != 0) {
    im = img.copyRotate(im, angle: (rot % 4) * 90);
  }
  im = im.convert(numChannels: 3);

  if (fitIdx == 0) {
    final maxSide = math.max(im.width, im.height);
    if (maxSide > 2400) {
      final sc = 2400.0 / maxSide;
      im = img.copyResize(im, width: (im.width * sc).round(), height: (im.height * sc).round());
    }
    final jpg = Uint8List.fromList(img.encodeJpg(im, quality: quality));
    final w = 595.0;
    final h = w * im.height / im.width;
    return (jpg, w, h);
  }

  final cw = quality >= 80 ? 1240 : 992;
  final ch = quality >= 80 ? 1754 : 1403;
  final margin = fitIdx == 2 ? (cw * 0.06).round() : 0;
  final availW = cw - margin * 2;
  final availH = ch - margin * 2;
  final scale = math.min(availW / im.width, availH / im.height);
  final dw = (im.width * scale).round().clamp(1, availW);
  final dh = (im.height * scale).round().clamp(1, availH);
  final resized = img.copyResize(im, width: dw, height: dh);
  final canvas = img.Image(width: cw, height: ch, numChannels: 3);
  img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
  final dx = ((cw - dw) / 2).round();
  final dy = ((ch - dh) / 2).round();
  img.compositeImage(canvas, resized, dstX: dx, dstY: dy);
  final jpg = Uint8List.fromList(img.encodeJpg(canvas, quality: quality));
  return (jpg, 595.0, 842.0);
}

class ImagesToPdfScreen extends StatefulWidget {
  final List<String>? initialPaths;
  const ImagesToPdfScreen({this.initialPaths, super.key});

  @override
  State<ImagesToPdfScreen> createState() => _ImagesToPdfScreenState();
}

class _ImagesToPdfScreenState extends State<ImagesToPdfScreen> {
  final List<_ImgEntry> entries = [];
  final _undo = <List<_ImgEntry>>[];
  final _redo = <List<_ImgEntry>>[];
  final nameCtrl = TextEditingController(text: 'images');
  _PageFit fit = _PageFit.a4Margin;
  int quality = 85;

  @override
  void initState() {
    super.initState();
    final init = widget.initialPaths;
    if (init != null && init.isNotEmpty) {
      entries.addAll(init.map(_ImgEntry.new));
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _addImages());
    }
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    super.dispose();
  }

  void _pushUndo() {
    _undo.add(entries.map((e) => e.copy()).toList());
    _redo.clear();
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _redo.add(entries.map((e) => e.copy()).toList());
    setState(() {
      entries
        ..clear()
        ..addAll(_undo.removeLast());
    });
    notifyCmd(context, tr('تم التراجع خطوة', 'Undone'), icon: Icons.undo);
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _undo.add(entries.map((e) => e.copy()).toList());
    setState(() {
      entries
        ..clear()
        ..addAll(_redo.removeLast());
    });
    notifyCmd(context, tr('تمت الإعادة خطوة', 'Redone'), icon: Icons.redo);
  }

  Future<void> _addImages() async {
    final l = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => const ImageGridPickerScreen(multi: true)),
    );
    if (l == null || l.isEmpty || !mounted) return;
    _pushUndo();
    setState(() {
      entries.addAll(l.map(_ImgEntry.new));
    });
    notifyCmd(context, tr('تمت إضافة ${l.length} صورة', 'Added ${l.length} images'),
        icon: Icons.add_photo_alternate);
  }

  Future<void> _buildPdf() async {
    if (entries.isEmpty) return;
    var fname = nameCtrl.text.trim();
    if (fname.isEmpty) fname = 'images';
    if (!fname.toLowerCase().endsWith('.pdf')) fname = '$fname.pdf';
    final fitLabel = switch (fit) {
      _PageFit.original => tr('مقاس الصورة الأصلي', 'Original size'),
      _PageFit.a4Full => tr('A4 ملء الصفحة', 'A4 full'),
      _PageFit.a4Margin => tr('A4 مع هوامش', 'A4 with margins'),
    };
    final ok = await confirmCmd(
      context,
      title: tr('إنشاء ملف PDF من الصور', 'Create PDF from images'),
      desc: tr(
        'سيتم إنشاء ملف "$fname" من ${entries.length} صورة ($fitLabel) وحفظه داخل مجلد View All.',
        'Will create "$fname" from ${entries.length} image(s) ($fitLabel) inside View All folder.',
      ),
      icon: Icons.picture_as_pdf,
      confirmLabel: tr('إنشاء الآن', 'Create'),
    );
    if (!ok || !mounted) return;

    final savedPath = await busy<String>(context, (st) async {
      final parts = <PdfDocument>[];
      try {
        for (var i = 0; i < entries.length; i++) {
          st('${i + 1}/${entries.length}');
          final e = entries[i];
          final decSrc = await resolveHeicDisplayPath(e.path, maxDim: 0);
          final raw = await File(decSrc).readAsBytes();
          final res = await compute(_buildJpgForPdf, [raw, e.rot, fit.index, quality]);
          if (res == null) continue;
          parts.add(await jpegPage(
            res.$1,
            res.$2,
            res.$3,
            'img_${DateTime.now().microsecondsSinceEpoch}_$i',
          ));
        }
        if (parts.isEmpty) throw tr('تعذر قراءة الصور المحددة', 'No readable images');
        final out = await PdfDocument.createNew(
          sourceName: 'images_${DateTime.now().microsecondsSinceEpoch}.pdf',
        );
        out.pages = [for (final x in parts) x.pages.first];
        final dst = await uniquePath(await outDirPath(), fname);
        final saved = await streamSavePdfDocument(
          doc: out,
          target: PdfSaveTarget(path: dst, overwrite: false),
          onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
        );
        return saved.path;
      } finally {
        for (final x in parts) {
          x.dispose();
        }
      }
    });

    if (savedPath != null && mounted) {
      savedSnack(context, savedPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('صور ← PDF', 'Images → PDF')),
        actions: [
          IconButton(
            tooltip: tr('تراجع', 'Undo'),
            icon: const Icon(Icons.undo),
            onPressed: _undo.isEmpty ? null : _doUndo,
          ),
          IconButton(
            tooltip: tr('إعادة', 'Redo'),
            icon: const Icon(Icons.redo),
            onPressed: _redo.isEmpty ? null : _doRedo,
          ),
          IconButton(
            tooltip: tr('إضافة صور', 'Add images'),
            icon: const Icon(Icons.add_photo_alternate),
            onPressed: _addImages,
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: entries.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.photo_library_outlined, size: 64, color: Colors.grey),
                    const SizedBox(height: 12),
                    Text(tr('لم يتم اختيار صور بعد', 'No images selected yet')),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _addImages,
                      icon: const Icon(Icons.add_photo_alternate),
                      label: Text(tr('اختيار صور', 'Pick images')),
                    ),
                  ]),
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: entries.length,
                  onReorder: (a, b) {
                    _pushUndo();
                    setState(() {
                      if (b > a) b--;
                      entries.insert(b, entries.removeAt(a));
                    });
                  },
                  itemBuilder: (_, i) {
                    final e = entries[i];
                    final fi = infoOf(e.path);
                    return Card(
                      key: ObjectKey(e),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        leading: GestureDetector(
                          onTap: () => showImagePreview(context, e.path, quarterTurns: e.rot),
                          child: SizedBox(
                            width: 64,
                            height: 64,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Stack(fit: StackFit.expand, children: [
                                RotatedBox(
                                  quarterTurns: e.rot,
                                  child: isHeicPath(e.path)
                                      ? FileThumbnail(fi, size: 64, radius: 8)
                                      : Image.file(
                                          File(e.path),
                                          cacheWidth: 240,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                                        ),
                                ),
                                Positioned(
                                  bottom: 2,
                                  left: 2,
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Icon(Icons.visibility, size: 12, color: Colors.white),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                        ),
                        title: Text(fi.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('#${i + 1} • ${fmtSize(fi.size)}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: tr('معاينة', 'Preview'),
                            icon: const Icon(Icons.visibility),
                            onPressed: () => showImagePreview(context, e.path, quarterTurns: e.rot),
                          ),
                          IconButton(
                            tooltip: t('rotate'),
                            icon: const Icon(Icons.rotate_right),
                            onPressed: () {
                              _pushUndo();
                              setState(() => e.rot = (e.rot + 1) % 4);
                            },
                          ),
                          IconButton(
                            tooltip: tr('حذف', 'Delete'),
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () {
                              _pushUndo();
                              setState(() => entries.removeAt(i));
                            },
                          ),
                          const Icon(Icons.drag_handle),
                        ]),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              border: Border(top: BorderSide(color: Colors.grey.withValues(alpha: .25))),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: tr('اسم ملف PDF الناتج', 'Output PDF name'),
                  border: const OutlineInputBorder(),
                  suffixText: '.pdf',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
                ChoiceChip(
                  label: Text(tr('أصلي', 'Original')),
                  selected: fit == _PageFit.original,
                  onSelected: (_) => setState(() => fit = _PageFit.original),
                ),
                ChoiceChip(
                  label: Text(tr('A4 كامل', 'A4 Full')),
                  selected: fit == _PageFit.a4Full,
                  onSelected: (_) => setState(() => fit = _PageFit.a4Full),
                ),
                ChoiceChip(
                  label: Text(tr('A4 هوامش', 'A4 Margin')),
                  selected: fit == _PageFit.a4Margin,
                  onSelected: (_) => setState(() => fit = _PageFit.a4Margin),
                ),
                ChoiceChip(
                  label: Text(tr('جودة عالية', 'High')),
                  selected: quality == 85,
                  onSelected: (_) => setState(() => quality = 85),
                ),
                ChoiceChip(
                  label: Text(tr('متوسطة', 'Medium')),
                  selected: quality == 65,
                  onSelected: (_) => setState(() => quality = 65),
                ),
              ]),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: entries.isEmpty ? null : _buildPdf,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text(tr('إنشاء PDF (${entries.length})', 'Create PDF (${entries.length})')),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
