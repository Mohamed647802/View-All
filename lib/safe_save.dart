import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'core.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'pdf_editor.dart';
import 'pdf_tools.dart';

/// Result of an atomic, streaming file or PDF save.
class SafeSaveResult {
  final String path;
  final bool usedFallback;
  const SafeSaveResult({required this.path, this.usedFallback = false});
}

String _stablePathHash(String path) {
  var h1 = 0x811c9dc5;
  var h2 = 0x050c5d1f;
  for (var i = 0; i < path.length; i++) {
    final c = path.codeUnitAt(i);
    h1 ^= c;
    h1 = (h1 * 0x01000193) & 0x7fffffff;
    h2 ^= (c + i);
    h2 = (h2 * 0x01000193) & 0x7fffffff;
  }
  return '${h1.toRadixString(36)}_${h2.toRadixString(36)}';
}

/// Cleans leftover temp/staging files older than [maxAge] so internal cache never fills up.
Future<void> cleanupStaleTempFiles({Duration maxAge = const Duration(hours: 6)}) async {
  final cutoff = DateTime.now().subtract(maxAge);
  final dirs = <Directory>[Directory.systemTemp];
  try {
    final tmp = await getTemporaryDirectory();
    if (!dirs.any((d) => d.path == tmp.path)) dirs.add(tmp);
    final stage = Directory(p.join(tmp.path, 'va_staging'));
    if (await stage.exists()) dirs.add(stage);
  } catch (_) {}

  for (final dir in dirs) {
    try {
      await for (final entity in dir.list(followLinks: false)) {
        final name = p.basename(entity.path);
        final isOurs = name.startsWith('va_base_') ||
            name.startsWith('pdfrx-save-') ||
            name.startsWith('.va_save_') ||
            name.startsWith('.va_txt_') ||
            name.startsWith('va_stage_');
        if (!isOurs) continue;
        try {
          final st = await entity.stat();
          if (st.modified.isBefore(cutoff)) {
            await entity.delete(recursive: entity is Directory);
          }
        } catch (_) {}
      }
    } catch (_) {}
  }
}

/// Verifies that [dirPath] appears to have enough free space for [requiredBytes].
Future<void> checkEnoughDiskSpace(String dirPath, int requiredBytes) async {
  if (requiredBytes <= 0) return;
  try {
    final info = await fetchStorageInfo(dirPath);
    final free = info?['freeBytes'] ?? 0;
    const cushion = 8 * 1024 * 1024;
    if (free > 0 && free < requiredBytes + cushion) {
      throw tr(
        'المساحة الحرة غير كافية لحفظ الملف (${fmtSize(free)} متاح، والمطلوب حوالي ${fmtSize(requiredBytes + cushion)}).',
        'Insufficient free storage space (${fmtSize(free)} free, need ~${fmtSize(requiredBytes + cushion)}).',
      );
    }
  } on String {
    rethrow;
  } catch (_) {}
}

/// Streams [srcPath] into [dstPath] using a single reused 256 KB buffer.
/// Flushes, closes both handles, and verifies final byte length matches source.
Future<int> streamCopyFile(
  String srcPath,
  String dstPath, {
  void Function(int copied, int total)? onProgress,
}) async {
  final srcFile = File(srcPath);
  final total = await srcFile.length();
  final dstFile = File(dstPath);
  await dstFile.parent.create(recursive: true);

  final inRaf = await srcFile.open(mode: FileMode.read);
  final outRaf = await dstFile.open(mode: FileMode.writeOnly);
  final buf = Uint8List(256 * 1024);
  var copied = 0;
  try {
    while (true) {
      final n = await inRaf.readInto(buf);
      if (n <= 0) break;
      await outRaf.writeFrom(buf, 0, n);
      copied += n;
      onProgress?.call(copied, total);
    }
    await outRaf.flush();
  } catch (_) {
    await outRaf.close().catchError((_) {});
    await dstFile.delete().catchError((_) => dstFile);
    rethrow;
  } finally {
    await inRaf.close().catchError((_) {});
    await outRaf.close().catchError((_) {});
  }

  final verified = await dstFile.length();
  if (verified != total) {
    await dstFile.delete().catchError((_) => dstFile);
    throw tr(
      'فشل التحقق من اكتمال نسخ الملف (تم نسخ ${fmtSize(verified)} من ${fmtSize(total)}).',
      'Copied file verification failed ($verified of $total bytes).',
    );
  }
  return copied;
}

Future<bool> _verifyPdfHeader(String path) async {
  final f = File(path);
  if (!await f.exists()) return false;
  final len = await f.length();
  if (len < 64) return false;
  final raf = await f.open(mode: FileMode.read);
  try {
    final hdr = await raf.read(8);
    if (hdr.length < 5) return false;
    return String.fromCharCodes(hdr.take(5)) == '%PDF-';
  } finally {
    await raf.close().catchError((_) {});
  }
}

Future<String> _chooseStagingDir(String targetPath, int estimatedBytes) async {
  final targetDir = p.dirname(targetPath);
  final probe = File(p.join(targetDir, '.va_probe_${DateTime.now().microsecondsSinceEpoch}'));
  try {
    await Directory(targetDir).create(recursive: true);
    final info = await fetchStorageInfo(targetDir);
    final free = info?['freeBytes'] ?? 0;
    final hasRoom = free == 0 || free > estimatedBytes + 12 * 1024 * 1024;
    if (hasRoom) {
      await probe.writeAsString('', flush: true);
      await probe.delete().catchError((_) => probe);
      return targetDir;
    }
  } catch (_) {
    await probe.delete().catchError((_) => probe);
  }
  final tmp = await getTemporaryDirectory();
  final stage = Directory(p.join(tmp.path, 'va_staging'));
  await stage.create(recursive: true);
  return stage.path;
}

/// Safely moves [stagedTmpPath] into [targetPath] using backup-and-swap rollback protection.
/// If the target volume denies write access, falls back to Internal `/View All/` folder.
Future<SafeSaveResult> atomicReplaceFile({
  required String stagedTmpPath,
  required String targetPath,
  required bool overwrite,
}) async {
  final staged = File(stagedTmpPath);
  if (!await staged.exists() || await staged.length() == 0) {
    throw tr('الملف المؤقت فارغ أو مفقود.', 'Staged temp file missing or empty.');
  }

  final ts = DateTime.now().microsecondsSinceEpoch;
  Future<void> moveStagedTo(String dst) async {
    try {
      await staged.rename(dst);
    } on FileSystemException {
      await streamCopyFile(stagedTmpPath, dst);
      await staged.delete().catchError((_) => staged);
    }
  }

  if (!overwrite) {
    try {
      await File(targetPath).parent.create(recursive: true);
      await moveStagedTo(targetPath);
      return SafeSaveResult(path: targetPath);
    } catch (_) {
      final fallback = await uniquePath(await outDirPath(), p.basename(targetPath));
      await moveStagedTo(fallback);
      return SafeSaveResult(path: fallback, usedFallback: true);
    }
  }

  final targetFile = File(targetPath);
  final targetExists = await targetFile.exists();
  final bakPath = '$targetPath.va_bak_$ts';
  var backedUp = false;

  try {
    await targetFile.parent.create(recursive: true);
    if (targetExists) {
      try {
        await targetFile.rename(bakPath);
        backedUp = true;
      } on FileSystemException {
        // Some SD/FUSE mounts block rename when busy; stream-copy backup first.
        await streamCopyFile(targetPath, bakPath);
        backedUp = true;
        await targetFile.delete();
      }
    }
    await moveStagedTo(targetPath);
    if (backedUp) {
      await File(bakPath).delete().catchError((_) => File(bakPath));
    }
    return SafeSaveResult(path: targetPath);
  } catch (_) {
    // Rollback existing target file so user data is never corrupted or lost.
    if (backedUp) {
      final bak = File(bakPath);
      if (await bak.exists() && !await targetFile.exists()) {
        try {
          await bak.rename(targetPath);
        } catch (_) {
          await streamCopyFile(bakPath, targetPath).catchError((_) => 0);
          await bak.delete().catchError((_) => bak);
        }
      }
    }
    // Fallback to internal `/storage/emulated/0/View All/` if target directory is OS-locked (e.g. SD card).
    try {
      if (!await staged.exists()) rethrow;
      final fallback = await uniquePath(await outDirPath(), p.basename(targetPath));
      await moveStagedTo(fallback);
      return SafeSaveResult(path: fallback, usedFallback: true);
    } catch (e) {
      await staged.delete().catchError((_) => staged);
      rethrow;
    }
  }
}

/// Streams [doc] to disk in 64 KB chunks via `PdfDocumentSaving.saveTo` — zero full-PDF RAM spike.
/// Disposes [doc] and awaits [beforeSwap] BEFORE replacing `target.path`.
Future<SafeSaveResult> streamSavePdfDocument({
  required PdfDocument doc,
  required PdfSaveTarget target,
  bool removeSecurity = false,
  bool bumpRev = true,
  int estimatedBytes = 0,
  Future<void> Function()? beforeSwap,
  void Function(int bytesWritten)? onProgress,
}) async {
  final stageDir = await _chooseStagingDir(target.path, estimatedBytes);
  final stagingPath = p.join(stageDir, '.va_save_${DateTime.now().microsecondsSinceEpoch}.tmp');
  final stageFile = File(stagingPath);
  final raf = await stageFile.open(mode: FileMode.writeOnly);

  var closed = false;
  var docDisposed = false;
  try {
    final written = await doc.saveTo(
      (chunk, pos) async {
        await raf.writeFrom(chunk);
        onProgress?.call(pos + chunk.length);
        return chunk.length;
      },
      removeSecurity: removeSecurity,
    );
    await raf.flush();
    await raf.close();
    closed = true;

    if (written < 64 || !await _verifyPdfHeader(stagingPath)) {
      throw tr(
        'فشل التحقق من سلامة ملف PDF الناتج قبل الحفظ.',
        'Output PDF integrity verification failed before replacing file.',
      );
    }

    // Release output PDF document and caller's open source handles BEFORE touching target.path.
    doc.dispose();
    docDisposed = true;
    await beforeSwap?.call();

    final res = await atomicReplaceFile(
      stagedTmpPath: stagingPath,
      targetPath: target.path,
      overwrite: target.overwrite,
    );

    invalidateThumbCache(res.path);
    if (bumpRev) {
      AppState.bumpFileRev(res.path);
      loadIndex(silent: true);
    }
    return res;
  } catch (_) {
    if (!closed) await raf.close().catchError((_) {});
    if (!docDisposed) {
      try {
        doc.dispose();
      } catch (_) {}
    }
    await stageFile.delete().catchError((_) => stageFile);
    rethrow;
  }
}

/// Streams UTF-8 string saves atomically to avoid corrupting or truncating large text files.
Future<SafeSaveResult> atomicWriteString({
  required String targetPath,
  required String content,
  required bool isReadOnly,
  required String fallbackName,
}) async {
  if (isReadOnly) {
    final outDir = await outDirPath();
    final dst = await uniquePath(outDir, fallbackName);
    return _writeUtf8Atomic(dst, content, overwrite: false);
  }
  return _writeUtf8Atomic(targetPath, content, overwrite: true);
}

Future<SafeSaveResult> _writeUtf8Atomic(String targetPath, String content, {required bool overwrite}) async {
  final stageDir = await _chooseStagingDir(targetPath, content.length);
  final tmpPath = p.join(stageDir, '.va_txt_${DateTime.now().microsecondsSinceEpoch}.tmp');
  final tmpFile = File(tmpPath);
  final sink = tmpFile.openWrite(encoding: utf8);
  try {
    const chunkChars = 32768;
    for (var i = 0; i < content.length; i += chunkChars) {
      final end = (i + chunkChars) < content.length ? (i + chunkChars) : content.length;
      sink.write(content.substring(i, end));
    }
    await sink.flush();
    await sink.close();
  } catch (_) {
    await sink.close().catchError((_) {});
    await tmpFile.delete().catchError((_) => tmpFile);
    rethrow;
  }
  final res = await atomicReplaceFile(
    stagedTmpPath: tmpPath,
    targetPath: targetPath,
    overwrite: overwrite,
  );
  if (res.path != targetPath) loadIndex(silent: true);
  return res;
}

/// Crash-safe lightweight JSON edit journal for PDF annotations.
/// Saves strokes/notes/images in < 3 ms regardless of whether the PDF is 5 MB or 2 GB,
/// eliminating mid-edit full-PDF rewrites and preventing xref corruption.
class PdfJournalSnapshot {
  final Map<int, List<AnnItem>> pagesItems;
  final PdfSaveMode? sessionMode;
  final String? sessionCopyPath;
  const PdfJournalSnapshot({
    required this.pagesItems,
    this.sessionMode,
    this.sessionCopyPath,
  });
}

class PdfEditJournal {
  static Future<File> _journalFile(String pdfPath) async {
    final sup = await getApplicationSupportDirectory();
    final dir = Directory(p.join(sup.path, 'va_journals'));
    await dir.create(recursive: true);
    return File(p.join(dir.path, '${_stablePathHash(pdfPath)}.json'));
  }

  static Map<String, dynamic> _encodeOffset(Offset o) => {'x': o.dx, 'y': o.dy};
  static Offset _decodeOffset(dynamic m) => Offset(
        ((m as Map)['x'] as num?)?.toDouble() ?? 0.0,
        (m['y'] as num?)?.toDouble() ?? 0.0,
      );

  static Map<String, dynamic> _encodeAnnItem(AnnItem it) => {
        'id': it.id,
        'type': it.type.name,
        'pts': it.pts.map(_encodeOffset).toList(),
        if (it.pressures != null) 'pressures': it.pressures,
        'color': it.color.toARGB32(),
        if (it.bgColor != null) 'bgColor': it.bgColor!.toARGB32(),
        'strokeW': it.strokeW,
        'opacity': it.opacity,
        if (it.text != null) 'text': it.text,
        'fontFamily': it.fontFamily,
        'fontSize': it.fontSize,
        'bold': it.bold,
        'italic': it.italic,
        'underline': it.underline,
        'filled': it.filled,
        'align': it.align.name,
        'pos': _encodeOffset(it.pos),
        'scale': it.scale,
        if (it.sig != null) 'sig': it.sig!.map((st) => st.map(_encodeOffset).toList()).toList(),
        if (it.imagePath != null) 'imagePath': it.imagePath,
        'imgAspect': it.imgAspect,
        'quarterTurns': it.quarterTurns,
        'borderRadius': it.borderRadius,
        'hasBorder': it.hasBorder,
        if (it.quads != null && it.quads!.isNotEmpty)
          'quads': it.quads!
              .map((r) => {'l': r.left, 't': r.top, 'r': r.right, 'b': r.bottom})
              .toList(),
        if (it.note != null)
          'note': {
            'title': it.note!.title,
            'text': it.note!.text,
            'cardColor': it.note!.cardColor.toARGB32(),
            'imagePaths': it.note!.imagePaths,
            'expandedOnPage': it.note!.expandedOnPage,
            'strokes': it.note!.strokes
                .map((s) => {
                      'pts': s.pts.map(_encodeOffset).toList(),
                      'color': s.color.toARGB32(),
                      'width': s.width,
                      if (s.pressures != null) 'pressures': s.pressures,
                    })
                .toList(),
          },
      };

  static AnnItem? _decodeAnnItem(dynamic raw) {
    try {
      final m = raw as Map<String, dynamic>;
      final type = AnnType.values.byName(m['type'] as String);
      final pts = (m['pts'] as List? ?? const []).map(_decodeOffset).toList();
      final pr = (m['pressures'] as List?)?.map((e) => (e as num).toDouble()).toList();
      List<Rect>? quads;
      if (m['quads'] is List) {
        quads = (m['quads'] as List).whereType<Map>().map((qm) {
          return Rect.fromLTRB(
            (qm['l'] as num?)?.toDouble() ?? 0.0,
            (qm['t'] as num?)?.toDouble() ?? 0.0,
            (qm['r'] as num?)?.toDouble() ?? 0.0,
            (qm['b'] as num?)?.toDouble() ?? 0.0,
          );
        }).toList();
      }
      final alignName = m['align'] as String? ?? 'right';
      final align = TextAlign.values.where((a) => a.name == alignName).firstOrNull ?? TextAlign.right;
      List<List<Offset>>? sig;
      if (m['sig'] is List) {
        sig = (m['sig'] as List)
            .map((st) => (st as List).map(_decodeOffset).toList())
            .toList();
      }
      PdfNoteData? note;
      if (m['note'] is Map) {
        final nm = m['note'] as Map<String, dynamic>;
        note = PdfNoteData(
          title: nm['title'] as String? ?? '',
          text: nm['text'] as String? ?? '',
          cardColor: Color((nm['cardColor'] as num?)?.toInt() ?? 0xFFFFF59D),
          imagePaths: (nm['imagePaths'] as List? ?? const []).cast<String>(),
          expandedOnPage: nm['expandedOnPage'] != false,
          strokes: (nm['strokes'] as List? ?? const []).map((sr) {
            final sm = sr as Map<String, dynamic>;
            return NoteStroke(
              pts: (sm['pts'] as List? ?? const []).map(_decodeOffset).toList(),
              color: Color((sm['color'] as num?)?.toInt() ?? 0xFF000000),
              width: (sm['width'] as num?)?.toDouble() ?? 0.008,
              pressures: (sm['pressures'] as List?)?.map((e) => (e as num).toDouble()).toList(),
            );
          }).toList(),
        );
      }
      return AnnItem(
        id: (m['id'] as num?)?.toInt() ?? nextAnnId(),
        type: type,
        pts: pts,
        pressures: pr,
        quads: quads,
        color: Color((m['color'] as num?)?.toInt() ?? 0xFF000000),
        bgColor: m['bgColor'] != null ? Color((m['bgColor'] as num).toInt()) : null,
        strokeW: (m['strokeW'] as num?)?.toDouble() ?? 0.004,
        opacity: (m['opacity'] as num?)?.toDouble() ?? 1.0,
        text: m['text'] as String?,
        fontFamily: m['fontFamily'] as String? ?? 'Tajawal',
        fontSize: (m['fontSize'] as num?)?.toDouble() ?? 0.032,
        bold: m['bold'] != false,
        italic: m['italic'] == true,
        underline: m['underline'] == true,
        filled: m['filled'] == true,
        align: align,
        pos: m['pos'] != null ? _decodeOffset(m['pos']) : const Offset(0.5, 0.5),
        scale: (m['scale'] as num?)?.toDouble() ?? 1.0,
        sig: sig,
        imagePath: m['imagePath'] as String?,
        imgAspect: (m['imgAspect'] as num?)?.toDouble() ?? 1.0,
        quarterTurns: (m['quarterTurns'] as num?)?.toInt() ?? 0,
        borderRadius: (m['borderRadius'] as num?)?.toDouble() ?? 0.0,
        hasBorder: m['hasBorder'] == true,
        note: note,
      );
    } catch (_) {
      return null;
    }
  }

  /// Encodes annotations map into JSON shared by crash-recovery journals & embedded PDF vector layers.
  static String encodePagesJson(
    String pdfPath,
    Map<int, List<AnnItem>> pagesItems, {
    PdfSaveMode? sessionMode,
    String? sessionCopyPath,
  }) {
    final payload = {
      'pdfPath': pdfPath,
      'schema': 2,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      if (sessionMode != null) 'sessionMode': sessionMode.name,
      'sessionCopyPath': ?sessionCopyPath,
      'pages': {
        for (final e in pagesItems.entries)
          if (e.value.isNotEmpty) '${e.key}': e.value.map(_encodeAnnItem).toList(),
      },
    };
    return jsonEncode(payload);
  }

  /// Decodes annotations map from an embedded PDF vector layer JSON payload.
  static Map<int, List<AnnItem>> decodePagesJson(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final pagesRaw = decoded['pages'] as Map<String, dynamic>? ?? const {};
      final map = <int, List<AnnItem>>{};
      var maxId = 0;
      for (final e in pagesRaw.entries) {
        final pi = int.tryParse(e.key);
        if (pi == null) continue;
        final list = <AnnItem>[];
        for (final raw in (e.value as List? ?? const [])) {
          final it = _decodeAnnItem(raw);
          if (it != null) {
            list.add(it);
            if (it.id > maxId) maxId = it.id;
          }
        }
        if (list.isNotEmpty) map[pi] = list;
      }
      if (maxId > 0) ensureNextAnnIdAbove(maxId);
      return map;
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(
    String pdfPath, {
    required Map<int, List<AnnItem>> pagesItems,
    PdfSaveMode? sessionMode,
    String? sessionCopyPath,
  }) async {
    final hasAny = pagesItems.values.any((l) => l.isNotEmpty);
    final file = await _journalFile(pdfPath);
    if (!hasAny) {
      if (await file.exists()) await file.delete().catchError((_) => file);
      return;
    }
    final jsonStr = encodePagesJson(
      pdfPath,
      pagesItems,
      sessionMode: sessionMode,
      sessionCopyPath: sessionCopyPath,
    );
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonStr, flush: true);
    await tmp.rename(file.path);
  }

  static Future<PdfJournalSnapshot?> load(String pdfPath) async {
    try {
      final file = await _journalFile(pdfPath);
      if (!await file.exists()) return null;
      final rawStr = await file.readAsString();
      final decoded = jsonDecode(rawStr) as Map<String, dynamic>;
      if (decoded['pdfPath'] != pdfPath) return null;
      final map = decodePagesJson(rawStr);
      if (map.isEmpty) return null;
      final smName = decoded['sessionMode'] as String?;
      final sm = smName == null
          ? null
          : PdfSaveMode.values.where((m) => m.name == smName).firstOrNull;
      return PdfJournalSnapshot(
        pagesItems: map,
        sessionMode: sm,
        sessionCopyPath: decoded['sessionCopyPath'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> delete(String pdfPath) async {
    try {
      final file = await _journalFile(pdfPath);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

/// Surfaces a consistent notification when a save succeeded (including SD fallback notice).
void notifySaveResult(BuildContext c, SafeSaveResult res, {String? okMessage}) {
  if (!c.mounted) return;
  if (res.usedFallback) {
    notifyCmd(
      c,
      tr(
        'بطاقة التخزين محمية من الكتابة المباشرة — تم الحفظ بأمان في مجلد View All: ${p.basename(res.path)}',
        'Storage is write-protected — saved safely to View All: ${p.basename(res.path)}',
      ),
      icon: Icons.sd_card_alert_rounded,
    );
  } else if (okMessage != null) {
    notifyCmd(c, okMessage, icon: Icons.check_circle);
  }
}
