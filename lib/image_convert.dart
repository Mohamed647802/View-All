import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'core.dart';
import 'pdf_convert.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'tool_thumbs.dart';
import 'universal_save.dart';
import 'viewers.dart';

enum ImgOutFormat { jpg, png, webp, bmp, gif, tiff, ico, tga, pdf }

extension ImgOutFormatExt on ImgOutFormat {
  String get label => switch (this) {
        ImgOutFormat.jpg => 'JPG',
        ImgOutFormat.png => 'PNG',
        ImgOutFormat.webp => 'WebP',
        ImgOutFormat.bmp => 'BMP',
        ImgOutFormat.gif => 'GIF',
        ImgOutFormat.tiff => 'TIFF',
        ImgOutFormat.ico => 'ICO',
        ImgOutFormat.tga => 'TGA',
        ImgOutFormat.pdf => 'PDF',
      };

  String get ext => name;

  String get hint => switch (this) {
        ImgOutFormat.jpg => tr('حجم صغير — مناسب للصور العادية', 'Small size — photos'),
        ImgOutFormat.png => tr('بدون فقدان جودة + شفافية', 'Lossless + alpha'),
        ImgOutFormat.webp => tr('صيغة حديثة ممتازة للويب', 'Modern compact format'),
        ImgOutFormat.bmp => tr('خريطة نقطية غير مضغوطة', 'Uncompressed bitmap'),
        ImgOutFormat.gif => tr('صيغة 256 لون', '256-color palette'),
        ImgOutFormat.tiff => tr('دقة عالية للطباعة', 'High print quality'),
        ImgOutFormat.ico => tr('أيقونة (حتى 256×256)', 'Icon (max 256×256)'),
        ImgOutFormat.tga => tr('صيغة رسوميات وتصميم', 'Graphics/design format'),
        ImgOutFormat.pdf => tr('جمع الصور في ملف PDF واحد', 'Merge into 1 PDF'),
      };
}

img.Image _flattenWhite(img.Image src) {
  final bg = img.Image(width: src.width, height: src.height, numChannels: 3);
  img.fill(bg, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(bg, src);
  return bg;
}

Uint8List? _convertImageWorker(List args) {
  final raw = args[0] as Uint8List;
  final fmtIdx = args[1] as int;
  final quality = args[2] as int;
  final scalePct = args[3] as int;
  final webpLossless = args[4] as bool;

  var im = img.decodeImage(raw);
  if (im == null) return null;
  im = img.bakeOrientation(im);

  if (scalePct < 100) {
    final nw = math.max(1, (im.width * scalePct / 100).round());
    final nh = math.max(1, (im.height * scalePct / 100).round());
    im = img.copyResize(im, width: nw, height: nh, interpolation: img.Interpolation.linear);
  }

  final fmt = ImgOutFormat.values[fmtIdx];
  switch (fmt) {
    case ImgOutFormat.jpg:
    case ImgOutFormat.pdf:
      final rgb = im.numChannels == 4 || im.hasAlpha ? _flattenWhite(im) : im.convert(numChannels: 3);
      return Uint8List.fromList(img.encodeJpg(rgb, quality: quality));
    case ImgOutFormat.png:
      return Uint8List.fromList(img.encodePng(im));
    case ImgOutFormat.webp:
      return Uint8List.fromList(img.encodeWebP(im, lossless: webpLossless, quality: quality));
    case ImgOutFormat.bmp:
      return Uint8List.fromList(img.encodeBmp(im));
    case ImgOutFormat.gif:
      return Uint8List.fromList(img.encodeGif(im));
    case ImgOutFormat.tiff:
      return Uint8List.fromList(img.encodeTiff(im));
    case ImgOutFormat.ico:
      if (im.width > 256 || im.height > 256) {
        final k = 256 / math.max(im.width, im.height);
        final iw = math.max(1, (im.width * k).round());
        final ih = math.max(1, (im.height * k).round());
        im = img.copyResize(im, width: iw, height: ih, interpolation: img.Interpolation.linear);
      }
      return Uint8List.fromList(img.encodeIco(im));
    case ImgOutFormat.tga:
      return Uint8List.fromList(img.encodeTga(im));
  }
}

(Uint8List, int, int)? _convertForPdfWorker(List args) {
  final raw = args[0] as Uint8List;
  final quality = args[1] as int;
  final scalePct = args[2] as int;
  var im = img.decodeImage(raw);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  if (scalePct < 100) {
    final nw = math.max(1, (im.width * scalePct / 100).round());
    final nh = math.max(1, (im.height * scalePct / 100).round());
    im = img.copyResize(im, width: nw, height: nh, interpolation: img.Interpolation.linear);
  }
  final rgb = im.numChannels == 4 || im.hasAlpha ? _flattenWhite(im) : im.convert(numChannels: 3);
  return (Uint8List.fromList(img.encodeJpg(rgb, quality: quality)), rgb.width, rgb.height);
}

class ImageConvertScreen extends StatefulWidget {
  final List<String>? initialPaths;
  const ImageConvertScreen({this.initialPaths, super.key});

  @override
  State<ImageConvertScreen> createState() => _ImageConvertScreenState();
}

class _ImageConvertScreenState extends State<ImageConvertScreen> {
  final List<String> paths = [];
  ImgOutFormat format = ImgOutFormat.png;
  int quality = 85;
  bool webpLossless = false;
  int scalePct = 100;

  @override
  void initState() {
    super.initState();
    if (widget.initialPaths != null && widget.initialPaths!.isNotEmpty) {
      paths.addAll(widget.initialPaths!);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _addImages());
    }
  }

  Future<void> _addImages() async {
    final l = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => const ImageGridPickerScreen(multi: true)),
    );
    if (l == null || l.isEmpty || !mounted) return;
    setState(() {
      for (final x in l) {
        if (!paths.contains(x)) paths.add(x);
      }
    });
  }

  Future<void> _convert() async {
    if (paths.isEmpty) return;
    Directory outDir = Directory(p.join(await outDirPath(), 'Converted Images'));
    if (AppState.alwaysAskSaveDir.value && mounted) {
      final loc = await pickSaveLocationDialog(
        context,
        initialFileName: paths.length == 1
            ? '${p.basenameWithoutExtension(paths.first)}.${format.ext}'
            : 'converted_images.${format.ext}',
        initialDir: outDir.path,
        title: tr('اختر مجلد حفظ الصور المحوّلة', 'Choose output folder'),
      );
      if (loc == null || !mounted) return;
      outDir = Directory(loc.dir);
    }
    await outDir.create(recursive: true);

    var beforeBytes = 0;
    for (final x in paths) {
      try {
        beforeBytes += File(x).lengthSync();
      } catch (_) {}
    }

    if (!mounted) return;
    final results = await busy<List<String>>(context, (st) async {
      final outPaths = <String>[];
      if (format == ImgOutFormat.pdf) {
        final parts = <PdfDocument>[];
        try {
          for (var i = 0; i < paths.length; i++) {
            st('${i + 1}/${paths.length}');
            final raw = await File(paths[i]).readAsBytes();
            final res = await compute(_convertForPdfWorker, [raw, quality, scalePct]);
            if (res == null) continue;
            final w = 595.0;
            final h = w * res.$3 / res.$2;
            parts.add(await jpegPage(res.$1, w, h, 'ic_${DateTime.now().microsecondsSinceEpoch}_$i'));
          }
          if (parts.isEmpty) throw tr('تعذر قراءة الصور', 'Could not decode images');
          final out = await PdfDocument.createNew(sourceName: 'converted_${DateTime.now().microsecondsSinceEpoch}.pdf');
          out.pages = [for (final d in parts) d.pages.first];
          final outName = paths.length == 1
              ? '${p.basenameWithoutExtension(paths.first)}.pdf'
              : 'converted_images.pdf';
          final target = await uniquePath(outDir.path, outName);
          final saved = await streamSavePdfDocument(
            doc: out,
            target: PdfSaveTarget(path: target, overwrite: false),
            onProgress: (b) => st('${tr('جاري الحفظ...', 'Saving...')} ${fmtSize(b)}'),
          );
          outPaths.add(saved.path);
        } finally {
          for (final d in parts) {
            d.dispose();
          }
        }
      } else {
        for (var i = 0; i < paths.length; i++) {
          final src = paths[i];
          st('${i + 1}/${paths.length} — ${p.basename(src)}');
          final raw = await File(src).readAsBytes();
          final encoded = await compute(
            _convertImageWorker,
            [raw, format.index, quality, scalePct, webpLossless],
          );
          if (encoded == null) continue;
          final outName = '${p.basenameWithoutExtension(src)}.${format.ext}';
          final target = await uniquePath(outDir.path, outName);
          await File(target).writeAsBytes(encoded, flush: true);
          outPaths.add(target);
        }
      }
      loadIndex();
      return outPaths;
    });

    if (results == null || results.isEmpty || !mounted) return;
    var afterBytes = 0;
    for (final x in results) {
      try {
        afterBytes += File(x).lengthSync();
      } catch (_) {}
    }

    final action = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: Colors.green, size: 42),
        title: Text(tr('تم التحويل بنجاح', 'Conversion complete')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
            tr('تم تحويل ${results.length} ملف إلى صيغة ${format.label}',
                'Converted ${results.length} file(s) to ${format.label}'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '${fmtSize(beforeBytes)}  →  ${fmtSize(afterBytes)}',
            style: const TextStyle(color: Colors.blue, fontSize: 15),
          ),
          const SizedBox(height: 6),
          Text(
            p.basename(outDir.path),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ]),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, 'close'), child: Text(tr('إغلاق', 'Close'))),
          OutlinedButton.icon(
            icon: const Icon(Icons.share),
            label: Text(t('share')),
            onPressed: () => Navigator.pop(dc, 'share'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.visibility),
            label: Text(tr('معاينة', 'Preview')),
            onPressed: () => Navigator.pop(dc, 'open'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'share') {
      shareFile(results.first);
    } else if (action == 'open') {
      if (format == ImgOutFormat.pdf) {
        openFile(context, infoOf(results.first));
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ImageScreen(results.map(infoOf).toList(), 0)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showQuality = format == ImgOutFormat.jpg || format == ImgOutFormat.pdf || (format == ImgOutFormat.webp && !webpLossless);
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          const ToolThumb(ThumbKind.imgConvert, size: 32),
          const SizedBox(width: 8),
          Text(tr('تحويل صيغ الصور', 'Image Converter')),
        ]),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.add_photo_alternate, size: 18),
              label: Text(tr('إضافة', 'Add')),
              onPressed: _addImages,
            ),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: paths.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const ToolThumb(ThumbKind.imgConvert, size: 78),
                    const SizedBox(height: 14),
                    Text(tr('اختر صورة أو أكثر لتحويل صيغتها', 'Select one or more images to convert')),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      icon: const Icon(Icons.add_photo_alternate),
                      label: Text(tr('اختيار صور', 'Pick images')),
                      onPressed: _addImages,
                    ),
                  ]),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: paths.length,
                  itemBuilder: (_, i) {
                    final f = infoOf(paths[i]);
                    final ext = p.extension(f.path).replaceFirst('.', '').toUpperCase();
                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        leading: GestureDetector(
                          onTap: () => showImagePreview(context, f.path),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(
                              File(f.path),
                              width: 56,
                              height: 56,
                              cacheWidth: 200,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                            ),
                          ),
                        ),
                        title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('$ext → ${format.label}  •  ${fmtSize(f.size)}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: tr('معاينة', 'Preview'),
                            icon: const Icon(Icons.visibility),
                            onPressed: () => showImagePreview(context, f.path),
                          ),
                          IconButton(
                            tooltip: tr('إزالة', 'Remove'),
                            icon: const Icon(Icons.close, color: Colors.red),
                            onPressed: () => setState(() => paths.removeAt(i)),
                          ),
                        ]),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              border: Border(top: BorderSide(color: Colors.grey.withValues(alpha: 0.25))),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('اختر الصيغة المطلوبة:', 'Target format:'), style: const TextStyle(fontSize: 13.5)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final f in ImgOutFormat.values)
                  ChoiceChip(
                    label: Text(f.label),
                    selected: format == f,
                    onSelected: (_) => setState(() => format = f),
                  ),
              ]),
              const SizedBox(height: 4),
              Text(format.hint, style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              if (format == ImgOutFormat.webp)
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('بدون فقدان جودة (Lossless)', 'WebP Lossless')),
                  value: webpLossless,
                  onChanged: (v) => setState(() => webpLossless = v),
                ),
              if (showQuality)
                Row(children: [
                  Text('${tr('الجودة', 'Quality')}: $quality%'),
                  Expanded(
                    child: Slider(
                      min: 10,
                      max: 100,
                      divisions: 18,
                      value: quality.toDouble(),
                      onChanged: (v) => setState(() => quality = v.round()),
                    ),
                  ),
                ]),
              if (format != ImgOutFormat.ico)
                Row(children: [
                  Text('${tr('المقاس', 'Resize')}: '),
                  const SizedBox(width: 4),
                  for (final sp in [100, 75, 50, 25])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(
                        label: Text('$sp%'),
                        selected: scalePct == sp,
                        onSelected: (_) => setState(() => scalePct = sp),
                      ),
                    ),
                ]),
              const SizedBox(height: 8),
              FilledButton.icon(
                icon: const Icon(Icons.transform),
                label: Text(tr('تحويل (${paths.length}) إلى ${format.label}',
                    'Convert (${paths.length}) to ${format.label}')),
                onPressed: paths.isEmpty ? null : _convert,
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
