import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import 'core.dart';

const _filesCh = MethodChannel('com.viewall/files');

final _thumbCache = <String, String>{};
final _snippetCache = <String, List<String>>{};
final _jobQueue = Queue<Future<void> Function()>();
int _inFlight = 0;

void _scheduleJob(Future<void> Function() job) {
  _jobQueue.addFirst(job);
  while (_jobQueue.length > 64) {
    _jobQueue.removeLast();
  }
  _drainQueue();
}

void _drainQueue() {
  final maxConcurrent = AppState.thumbConcurrency.value.clamp(2, 8).toInt();
  while (_inFlight < maxConcurrent && _jobQueue.isNotEmpty) {
    final job = _jobQueue.removeFirst();
    _inFlight++;
    job().whenComplete(() {
      _inFlight--;
      _drainQueue();
    });
  }
}

void invalidateThumbCache(String path) {
  final prefix = '${_pathHash(path)}_';
  _thumbCache.removeWhere((k, _) => k.startsWith(prefix));
  _snippetCache.removeWhere((k, _) => k.startsWith(prefix));
}

String _pathHash(String path) {
  var h = 0x811c9dc5;
  for (var i = 0; i < path.length; i++) {
    h ^= path.codeUnitAt(i);
    h = (h * 0x01000193) & 0x7fffffff;
  }
  return h.toRadixString(36);
}

String _cacheKeyOf(FInfo f) => '${_pathHash(f.path)}_${f.size}_${f.modified.millisecondsSinceEpoch}';

Future<String?> _decodeExoticImageToCache(Map<String, String> args) async {
  try {
    final src = args['src']!;
    final outPath = args['out']!;
    final outFile = File(outPath);
    if (await outFile.exists() && await outFile.length() > 0) return outPath;
    if (await File(src).length() > 50 * 1024 * 1024) return null;
    final bytes = await File(src).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final baked = img.bakeOrientation(decoded);
    final resized = (baked.width > 256 || baked.height > 256)
        ? img.copyResize(baked, width: baked.width >= baked.height ? 256 : null, height: baked.height > baked.width ? 256 : null)
        : baked;
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(img.encodePng(resized), flush: true);
    return outPath;
  } catch (_) {
    return null;
  }
}

Future<String?> _extractEpubCoverToCache(Map<String, String> args) async {
  InputFileStream? inp;
  try {
    final src = args['src']!;
    final outPath = args['out']!;
    final outFile = File(outPath);
    if (await outFile.exists() && await outFile.length() > 0) return outPath;
    inp = InputFileStream(src);
    final arc = ZipDecoder().decodeStream(inp);

    ArchiveFile? coverEntry;
    final container = arc.findFile('META-INF/container.xml');
    if (container != null) {
      final cXml = XmlDocument.parse(utf8.decode(container.content, allowMalformed: true));
      final opfPath = cXml.findAllElements('rootfile', namespace: '*').firstOrNull?.getAttribute('full-path');
      if (opfPath != null) {
        final opfFile = arc.findFile(opfPath);
        if (opfFile != null) {
          final opfDir = p.posix.dirname(opfPath);
          final opfXml = XmlDocument.parse(utf8.decode(opfFile.content, allowMalformed: true));
          String? coverId;
          for (final meta in opfXml.findAllElements('meta', namespace: '*')) {
            if (meta.getAttribute('name') == 'cover') {
              coverId = meta.getAttribute('content');
              break;
            }
          }
          for (final item in opfXml.findAllElements('item', namespace: '*')) {
            final props = item.getAttribute('properties') ?? '';
            final id = item.getAttribute('id') ?? '';
            final href = item.getAttribute('href') ?? '';
            final mediaType = item.getAttribute('media-type') ?? '';
            if (mediaType.startsWith('image/') &&
                (props.contains('cover-image') || (coverId != null && id == coverId))) {
              final full = opfDir == '.' ? Uri.decodeFull(href) : p.posix.normalize(p.posix.join(opfDir, Uri.decodeFull(href)));
              coverEntry = arc.findFile(full);
              if (coverEntry != null) break;
            }
          }
        }
      }
    }

    coverEntry ??= arc.files.where((f) {
      if (!f.isFile) return false;
      final low = f.name.toLowerCase();
      return low.contains('cover') && (low.endsWith('.jpg') || low.endsWith('.jpeg') || low.endsWith('.png') || low.endsWith('.webp'));
    }).firstOrNull;

    if (coverEntry == null) return null;
    await outFile.parent.create(recursive: true);
    final out = OutputFileStream(outPath);
    try {
      coverEntry.writeContent(out);
    } finally {
      await out.close();
    }
    if (await outFile.length() == 0) {
      await outFile.delete().catchError((_) => outFile);
      return null;
    }
    return outPath;
  } catch (_) {
    return null;
  } finally {
    await inp?.close();
  }
}

class _FolderGraphicPainter extends CustomPainter {
  final Color base;
  _FolderGraphicPainter(this.base);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final backColor = Color.lerp(base, Colors.black, 0.14)!;
    final topColor = Color.lerp(base, Colors.white, 0.22)!;
    final botColor = Color.lerp(base, Colors.black, 0.16)!;
    final rim = w * 0.09;

    // Soft drop shadow
    final shadowRr = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.07, h * 0.28, w * 0.86, h * 0.63),
      Radius.circular(rim),
    );
    c.drawRRect(
      shadowRr,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );

    // Back plate + folder tab
    final backPath = Path()
      ..moveTo(w * 0.06, h * 0.24)
      ..quadraticBezierTo(w * 0.06, h * 0.14, w * 0.16, h * 0.14)
      ..lineTo(w * 0.36, h * 0.14)
      ..quadraticBezierTo(w * 0.42, h * 0.14, w * 0.46, h * 0.20)
      ..lineTo(w * 0.51, h * 0.25)
      ..lineTo(w * 0.84, h * 0.25)
      ..quadraticBezierTo(w * 0.94, h * 0.25, w * 0.94, h * 0.35)
      ..lineTo(w * 0.94, h * 0.78)
      ..quadraticBezierTo(w * 0.94, h * 0.88, w * 0.84, h * 0.88)
      ..lineTo(w * 0.16, h * 0.88)
      ..quadraticBezierTo(w * 0.06, h * 0.88, w * 0.06, h * 0.78)
      ..close();
    c.drawPath(backPath, Paint()..color = backColor);

    // Subtle crisp paper sheet peeking inside the folder mouth
    final paper = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.13, h * 0.28, w * 0.74, h * 0.22),
      Radius.circular(w * 0.045),
    );
    c.drawRRect(paper, Paint()..color = Colors.white.withValues(alpha: 0.88));

    // Glossy 2-tone front pocket
    final frontRect = Rect.fromLTWH(w * 0.06, h * 0.34, w * 0.88, h * 0.54);
    final frontRr = RRect.fromRectAndRadius(frontRect, Radius.circular(rim));
    c.drawRRect(
      frontRr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [topColor, base, botColor],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(frontRect),
    );

    // Delicate top highlight sheen line
    c.drawLine(
      Offset(w * 0.14, h * 0.365),
      Offset(w * 0.86, h * 0.365),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.40)
        ..strokeWidth = (h * 0.025).clamp(1.0, 2.2)
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _FolderGraphicPainter old) => old.base != base;
}

/// Customizable folder thumbnail artwork driven by `AppState.folderColor`.
class FolderThumbnail extends StatelessWidget {
  final double size;
  final double radius;
  const FolderThumbnail({this.size = 48, this.radius = 10, super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.folderColor, AppState.cleanFolderIcon]),
      builder: (context, _) {
        final col = AppState.folderColor.value;
        final clean = AppState.cleanFolderIcon.value;
        if (clean) {
          return Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: col.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Icon(Icons.folder_rounded, color: col, size: size * 0.68),
          );
        }
        return RepaintBoundary(
          child: SizedBox(
            width: size,
            height: size,
            child: CustomPaint(
              isComplex: true,
              willChange: false,
              painter: _FolderGraphicPainter(col),
              size: Size(size, size),
            ),
          ),
        );
      },
    );
  }
}

/// Category folder thumbnail: ALWAYS shows an actual colored Folder picture
/// (NEVER a PDF/file page preview), with a small category icon badge and file count pill.
class CategoryFolderThumbnail extends StatelessWidget {
  final FInfo leadFile;
  final int count;
  final double size;
  final double radius;
  const CategoryFolderThumbnail({
    required this.leadFile,
    required this.count,
    this.size = 62,
    this.radius = 12,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final accent = colorOf(leadFile.type);
    final badgeSz = (size * 0.36).clamp(18.0, 34.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        FolderThumbnail(size: size, radius: radius),
        Positioned(
          right: -2,
          bottom: -1,
          child: Container(
            width: badgeSz,
            height: badgeSz,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: accent.withValues(alpha: 0.45), width: 1.2),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 3),
              ],
            ),
            child: Icon(iconOf(leadFile.type), color: accent, size: badgeSz * 0.6),
          ),
        ),
        Positioned(
          left: -2,
          top: -1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white, width: 1.3),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 2),
              ],
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontFamily: 'Tajawal',
                color: Colors.white,
                fontSize: (size * 0.165).clamp(8.5, 11.5),
                fontWeight: FontWeight.w900,
                height: 1.05,
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Per-file specific thumbnail modeled after Android's official Files app.
class FileThumbnail extends StatefulWidget {
  final FInfo file;
  final double size;
  final double radius;
  const FileThumbnail(this.file, {this.size = 48, this.radius = 10, super.key});

  @override
  State<FileThumbnail> createState() => _FileThumbnailState();
}

class _FileThumbnailState extends State<FileThumbnail> {
  String? _thumbResult;
  List<String>? _snippet;
  bool _disposed = false;
  late String _key;

  String get _ext => p.extension(widget.file.path).replaceFirst('.', '').toLowerCase();

  bool get _isStandardImage =>
      const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'}.contains(_ext);

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  @override
  void didUpdateWidget(covariant FileThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newKey = _cacheKeyOf(widget.file);
    if (newKey != _key) {
      _thumbResult = null;
      _snippet = null;
      _initLoad();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _initLoad() {
    _key = _cacheKeyOf(widget.file);
    final ty = widget.file.type;

    if (ty == FType.pdf || ty == FType.video || ty == FType.audio || ty == FType.apk || ty == FType.book || (ty == FType.image && !_isStandardImage)) {
      if (_thumbCache.containsKey(_key)) {
        _thumbResult = _thumbCache[_key];
        return;
      }
      final kind = switch (ty) {
        FType.pdf => 'pdf',
        FType.video => 'video',
        FType.audio => 'audio',
        FType.apk => 'apk',
        FType.book => 'epub',
        _ => (_ext == 'heic' || _ext == 'heif') ? 'heic' : 'exotic_img',
      };
      final keySnap = _key;
      final pathSnap = widget.file.path;
      _scheduleJob(() async {
        if (_disposed || _key != keySnap) return;
        String? res;
        try {
          if (kind == 'epub') {
            final out = p.join(Directory.systemTemp.path, 'va_epub_thumbs', '$keySnap.img');
            res = await compute(_extractEpubCoverToCache, {'src': pathSnap, 'out': out});
          } else if (kind == 'exotic_img') {
            final out = p.join(Directory.systemTemp.path, 'va_ex_thumbs', '$keySnap.png');
            res = await compute(_decodeExoticImageToCache, {'src': pathSnap, 'out': out});
          } else {
            res = await _filesCh.invokeMethod<String>('getThumbnail', {
              'path': pathSnap,
              'kind': kind,
              'cacheKey': keySnap,
            });
          }
        } catch (_) {}
        _thumbCache[keySnap] = res ?? '';
        if (!_disposed && mounted && _key == keySnap && (res != null && res.isNotEmpty)) {
          setState(() => _thumbResult = res);
        }
      });
    } else if (ty == FType.code) {
      if (_snippetCache.containsKey(_key)) {
        _snippet = _snippetCache[_key];
        return;
      }
      final keySnap = _key;
      final pathSnap = widget.file.path;
      _scheduleJob(() async {
        if (_disposed || _key != keySnap) return;
        var lines = <String>[];
        try {
          final raf = await File(pathSnap).open(mode: FileMode.read);
          try {
            final chunk = await raf.read(320);
            final raw = utf8.decode(chunk, allowMalformed: true);
            lines = const LineSplitter()
                .convert(raw)
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .take(5)
                .map((e) => e.length > 26 ? e.substring(0, 26) : e)
                .toList();
          } finally {
            await raf.close();
          }
        } catch (_) {}
        _snippetCache[keySnap] = lines;
        if (!_disposed && mounted && _key == keySnap && lines.isNotEmpty) {
          setState(() => _snippet = lines);
        }
      });
    }
  }

  Widget _clip(Widget child) => ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: SizedBox(width: widget.size, height: widget.size, child: child),
      );

  Widget _pillBadge(String text, Color bg, {Color fg = Colors.white, Alignment alignment = Alignment.bottomRight}) {
    final s = widget.size;
    return Align(
      alignment: alignment,
      child: Container(
        margin: EdgeInsets.all(math.max(2, s * 0.05)),
        padding: EdgeInsets.symmetric(horizontal: math.max(3, s * 0.07), vertical: 1),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(4),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 2)],
        ),
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'Tajawal',
            fontSize: (s * 0.165).clamp(6.5, 11.0),
            fontWeight: FontWeight.w900,
            color: fg,
            height: 1.05,
          ),
        ),
      ),
    );
  }

  Widget _buildImage() {
    final cw = (widget.size * 3).round().clamp(96, 480);
    if (_isStandardImage) {
      return _clip(
        Container(
          color: Colors.grey.withValues(alpha: 0.15),
          child: Image.file(
            File(widget.file.path),
            width: widget.size,
            height: widget.size,
            cacheWidth: cw,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.low,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _styledPhotoFallback(),
          ),
        ),
      );
    }
    final res = _thumbResult;
    if (res != null && res.isNotEmpty) {
      return _clip(
        Stack(fit: StackFit.expand, children: [
          Image.file(
            File(res),
            fit: BoxFit.cover,
            cacheWidth: cw,
            errorBuilder: (_, _, _) => _styledPhotoFallback(),
          ),
          _pillBadge(_ext.toUpperCase(), Colors.black54),
        ]),
      );
    }
    return _clip(_styledPhotoFallback());
  }

  Widget _styledPhotoFallback() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF43A047), Color(0xFF1B5E20)],
          ),
        ),
        child: Stack(children: [
          Center(child: Icon(Icons.image_rounded, color: Colors.white, size: widget.size * 0.56)),
          _pillBadge(_ext.toUpperCase(), Colors.black45),
        ]),
      );

  Widget _buildPdf() {
    final res = _thumbResult;
    if (res == 'LOCKED') {
      return _clip(
        Container(
          decoration: const BoxDecoration(
            color: Color(0xFFFFEBEE),
            border: Border.fromBorderSide(BorderSide(color: Color(0xFFEF9A9A))),
          ),
          child: Stack(children: [
            Center(child: Icon(Icons.lock_rounded, color: const Color(0xFFD32F2F), size: widget.size * 0.48)),
            _pillBadge('PDF', const Color(0xFFD32F2F)),
          ]),
        ),
      );
    }
    if (res != null && res.isNotEmpty) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.35), width: 1),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 3, offset: const Offset(0, 1))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius - 1),
          child: Stack(fit: StackFit.expand, children: [
            Image.file(
              File(res),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              cacheWidth: (widget.size * 3).round().clamp(96, 480),
              errorBuilder: (_, _, _) => _pdfFallback(),
            ),
            _pillBadge('PDF', const Color(0xFFE53935)),
          ]),
        ),
      );
    }
    return _clip(_pdfFallback());
  }

  Widget _pdfFallback() => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: const Color(0xFFE53935).withValues(alpha: 0.45)),
        ),
        child: CustomPaint(
          painter: _DocMiniPainter(const Color(0xFFE53935), 'PDF'),
          size: Size(widget.size, widget.size),
        ),
      );

  Widget _buildVideo() {
    final res = _thumbResult;
    if (res != null && res.isNotEmpty) {
      return _clip(
        Stack(fit: StackFit.expand, children: [
          Image.file(
            File(res),
            fit: BoxFit.cover,
            cacheWidth: (widget.size * 3).round().clamp(96, 480),
            errorBuilder: (_, _, _) => _videoFallback(),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black.withValues(alpha: 0.42)],
              ),
            ),
          ),
          Center(
            child: Container(
              width: widget.size * 0.44,
              height: widget.size * 0.44,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.4),
              ),
              child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: widget.size * 0.30),
            ),
          ),
        ]),
      );
    }
    return _clip(_videoFallback());
  }

  Widget _videoFallback() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFAB47BC), Color(0xFF4A148C)],
          ),
        ),
        child: Stack(children: [
          Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: widget.size * 0.56)),
          _pillBadge(_ext.toUpperCase(), Colors.black45),
        ]),
      );

  Widget _buildAudio() {
    final res = _thumbResult;
    if (res != null && res.isNotEmpty) {
      return _clip(
        Stack(fit: StackFit.expand, children: [
          Image.file(
            File(res),
            fit: BoxFit.cover,
            cacheWidth: (widget.size * 3).round().clamp(96, 480),
            errorBuilder: (_, _, _) => _audioFallback(),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Container(
              margin: const EdgeInsets.all(2),
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(color: Color(0xFF4A56E2), shape: BoxShape.circle),
              child: Icon(Icons.music_note_rounded, color: Colors.white, size: (widget.size * 0.22).clamp(8.0, 16.0)),
            ),
          ),
        ]),
      );
    }
    return _clip(_audioFallback());
  }

  Widget _audioFallback() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF647DEE), Color(0xFF4A56E2)],
          ),
        ),
        child: Center(
          child: Icon(Icons.music_note_rounded, color: Colors.white, size: widget.size * 0.58),
        ),
      );

  Widget _buildApk() {
    final res = _thumbResult;
    if (res != null && res.isNotEmpty) {
      return _clip(
        Container(
          color: Colors.grey.withValues(alpha: 0.12),
          child: Stack(fit: StackFit.expand, children: [
            Padding(
              padding: EdgeInsets.all(widget.size * 0.06),
              child: Image.file(
                File(res),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => _apkFallback(),
              ),
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                margin: const EdgeInsets.all(2),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: const Color(0xFF43A047),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1),
                ),
                child: Icon(Icons.android, color: Colors.white, size: (widget.size * 0.20).clamp(8.0, 14.0)),
              ),
            ),
          ]),
        ),
      );
    }
    return _clip(_apkFallback());
  }

  Widget _apkFallback() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF66BB6A), Color(0xFF2E7D32)],
          ),
        ),
        child: Stack(children: [
          Center(child: Icon(Icons.android_rounded, color: Colors.white, size: widget.size * 0.58)),
          _pillBadge('APK', Colors.black38),
        ]),
      );

  Widget _buildEpub() {
    final res = _thumbResult;
    if (res != null && res.isNotEmpty) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: Colors.indigo.withValues(alpha: 0.4)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius - 1),
          child: Stack(fit: StackFit.expand, children: [
            Image.file(File(res), fit: BoxFit.cover, errorBuilder: (_, _, _) => _epubFallback()),
            _pillBadge('EPUB', const Color(0xFF3949AB)),
          ]),
        ),
      );
    }
    return _clip(_epubFallback());
  }

  Widget _epubFallback() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF5C6BC0), Color(0xFF283593)],
          ),
        ),
        child: Stack(children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: widget.size * 0.14,
            child: Container(color: Colors.black.withValues(alpha: 0.25)),
          ),
          Center(
            child: Padding(
              padding: EdgeInsets.only(left: widget.size * 0.16, right: 4, bottom: widget.size * 0.2),
              child: Text(
                p.basenameWithoutExtension(widget.file.name),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: (widget.size * 0.15).clamp(6.0, 10.0),
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
          ),
          _pillBadge('EPUB', Colors.white, fg: const Color(0xFF283593)),
        ]),
      );

  Widget _buildCode() {
    final ext = _ext;
    final dark = const {'dart', 'js', 'css', 'json', 'xml', 'html'}.contains(ext);
    final ribbon = switch (ext) {
      'json' => const Color(0xFFF9A825),
      'csv' => const Color(0xFF2E7D32),
      'xml' || 'html' || 'htm' => const Color(0xFFE64A19),
      'dart' => const Color(0xFF0288D1),
      'js' => const Color(0xFFF57C00),
      'css' => const Color(0xFF7B1FA2),
      'md' => const Color(0xFF3949AB),
      _ => const Color(0xFF455A64),
    };
    final bg = dark ? const Color(0xFF1E242B) : Colors.white;
    final fg = dark ? const Color(0xFFD6E1ED) : const Color(0xFF263238);
    final lines = _snippet;
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(widget.radius),
        border: Border.all(color: ribbon.withValues(alpha: 0.5), width: 1.1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius - 1),
        child: Stack(children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: widget.size * 0.25,
            child: Container(
              color: ribbon,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                ext.toUpperCase(),
                style: TextStyle(
                  fontFamily: 'monospace',
                  color: Colors.white,
                  fontSize: (widget.size * 0.165).clamp(6.5, 11.0),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          Positioned(
            top: widget.size * 0.28,
            left: 4,
            right: 4,
            bottom: 3,
            child: (lines != null && lines.isNotEmpty)
                ? Text(
                    lines.join('\n'),
                    maxLines: 5,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: (widget.size * 0.11).clamp(4.5, 8.0),
                      height: 1.2,
                      color: fg.withValues(alpha: 0.9),
                    ),
                  )
                : Icon(ext == 'csv' ? Icons.table_chart_rounded : Icons.code_rounded,
                    color: ribbon.withValues(alpha: 0.7), size: widget.size * 0.42),
          ),
        ]),
      ),
    );
  }

  Widget _buildOffice() {
    final ext = _ext;
    final (accent, badge, mode) = switch (ext) {
      'doc' || 'docx' => (const Color(0xFF1565C0), 'W', 'word'),
      'xls' || 'xlsx' => (const Color(0xFF2E7D32), 'X', 'excel'),
      'ppt' || 'pptx' => (const Color(0xFFD84315), 'P', 'ppt'),
      _ => (const Color(0xFF6A1B9A), 'RTF', 'word'),
    };
    return _clip(
      Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: CustomPaint(
          painter: _OfficeMiniPainter(accent, badge, mode),
          size: Size(widget.size, widget.size),
        ),
      ),
    );
  }

  Widget _buildArchive() {
    final ext = _ext;
    final accent = switch (ext) {
      'zip' => const Color(0xFFF59E0B),
      'rar' => const Color(0xFF8E24AA),
      '7z' => const Color(0xFF00897B),
      _ => const Color(0xFF6D4C41),
    };
    return _clip(
      Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [accent.withValues(alpha: 0.92), accent.withValues(alpha: 0.7)],
          ),
        ),
        child: CustomPaint(
          painter: _ArchiveMiniPainter(ext.toUpperCase()),
          size: Size(widget.size, widget.size),
        ),
      ),
    );
  }

  Widget _buildOther() {
    final ext = _ext.isEmpty ? 'FILE' : _ext.toUpperCase();
    final label = ext.length > 4 ? ext.substring(0, 4) : ext;
    return _clip(
      Container(
        decoration: BoxDecoration(
          color: const Color(0xFFECEFF1),
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: const Color(0xFF90A4AE).withValues(alpha: 0.6)),
        ),
        child: CustomPaint(
          painter: _DocMiniPainter(const Color(0xFF546E7A), label),
          size: Size(widget.size, widget.size),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: switch (widget.file.type) {
      FType.image => _buildImage(),
      FType.pdf => _buildPdf(),
      FType.video => _buildVideo(),
      FType.audio => _buildAudio(),
      FType.apk => _buildApk(),
      FType.book => _buildEpub(),
      FType.code => _buildCode(),
      FType.office => _buildOffice(),
      FType.archive => _buildArchive(),
      FType.other => _buildOther(),
      },
    );
  }
}

class _DocMiniPainter extends CustomPainter {
  final Color accent;
  final String badge;
  _DocMiniPainter(this.accent, this.badge);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    // Header ribbon
    c.drawRect(Rect.fromLTWH(0, 0, w, h * 0.14), Paint()..color = accent);
    // Faint document lines
    final lp = Paint()
      ..color = const Color(0xFFB0BEC5)
      ..strokeWidth = math.max(1.2, h * 0.055)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final y = h * (0.28 + i * 0.14);
      final right = i == 2 ? w * 0.64 : w * 0.84;
      c.drawLine(Offset(w * 0.16, y), Offset(right, y), lp);
    }
    // Bottom badge
    final br = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.12, h * 0.64, w * 0.76, h * 0.27),
      Radius.circular(w * 0.1),
    );
    c.drawRRect(br, Paint()..color = accent);
    final tp = TextPainter(
      text: TextSpan(
        text: badge,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: (w * 0.22).clamp(7.0, 14.0),
          fontWeight: FontWeight.w900,
          color: Colors.white,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset((w - tp.width) / 2, h * 0.775 - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _DocMiniPainter o) => o.accent != accent || o.badge != badge;
}

class _OfficeMiniPainter extends CustomPainter {
  final Color accent;
  final String badge;
  final String mode;
  _OfficeMiniPainter(this.accent, this.badge, this.mode);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    c.drawRect(Rect.fromLTWH(0, 0, w, h * 0.16), Paint()..color = accent);
    if (mode == 'excel') {
      final gp = Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      for (var r = 0; r < 4; r++) {
        final y = h * (0.24 + r * 0.16);
        c.drawLine(Offset(w * 0.1, y), Offset(w * 0.9, y), gp);
      }
      for (var col = 0; col < 3; col++) {
        final x = w * (0.1 + col * 0.28);
        c.drawLine(Offset(x, h * 0.24), Offset(x, h * 0.78), gp);
      }
    } else if (mode == 'ppt') {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.16, h * 0.26, w * 0.68, h * 0.36), const Radius.circular(3)),
        Paint()..color = accent.withValues(alpha: 0.18),
      );
      c.drawRect(Rect.fromLTWH(w * 0.24, h * 0.44, w * 0.1, h * 0.14), Paint()..color = accent);
      c.drawRect(Rect.fromLTWH(w * 0.4, h * 0.34, w * 0.1, h * 0.24), Paint()..color = accent);
      c.drawRect(Rect.fromLTWH(w * 0.56, h * 0.4, w * 0.1, h * 0.18), Paint()..color = accent.withValues(alpha: 0.7));
    } else {
      final lp = Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..strokeWidth = math.max(1.3, h * 0.06)
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 3; i++) {
        final y = h * (0.3 + i * 0.15);
        c.drawLine(Offset(w * 0.14, y), Offset(i == 2 ? w * 0.6 : w * 0.86, y), lp);
      }
    }
    // Badge square at bottom right
    final bx = w * 0.5, by = h * 0.54;
    final rr = RRect.fromRectAndRadius(Rect.fromLTWH(bx, by, w * 0.42, h * 0.38), Radius.circular(w * 0.09));
    c.drawRRect(rr, Paint()..color = accent);
    final tp = TextPainter(
      text: TextSpan(
        text: badge,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: (w * (badge.length > 1 ? 0.15 : 0.24)).clamp(6.0, 14.0),
          fontWeight: FontWeight.w900,
          color: Colors.white,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(rr.center.dx - tp.width / 2, rr.center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _OfficeMiniPainter o) => o.accent != accent || o.badge != badge || o.mode != mode;
}

class _ArchiveMiniPainter extends CustomPainter {
  final String ext;
  _ArchiveMiniPainter(this.ext);

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    // Zipper teeth track down left-center
    final zx = w * 0.36;
    c.drawRect(Rect.fromLTWH(zx - w * 0.05, 0, w * 0.1, h * 0.68), Paint()..color = Colors.black.withValues(alpha: 0.2));
    for (var i = 0; i < 6; i++) {
      final y = h * (0.06 + i * 0.10);
      final left = i.isEven ? zx - w * 0.07 : zx;
      c.drawRect(Rect.fromLTWH(left, y, w * 0.07, h * 0.05), Paint()..color = Colors.white.withValues(alpha: 0.92));
    }
    // Zipper pull
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(zx - w * 0.08, h * 0.64, w * 0.16, h * 0.16), const Radius.circular(3)),
      Paint()..color = Colors.white,
    );
    // Format label pill
    final pill = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.44, h * 0.56, w * 0.48, h * 0.32), const Radius.circular(5));
    c.drawRRect(pill, Paint()..color = Colors.black.withValues(alpha: 0.35));
    final tp = TextPainter(
      text: TextSpan(
        text: ext,
        style: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: (w * 0.18).clamp(6.5, 11.0),
          fontWeight: FontWeight.w900,
          color: Colors.white,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(pill.center.dx - tp.width / 2, pill.center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _ArchiveMiniPainter o) => o.ext != ext;
}
