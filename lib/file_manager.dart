import 'dart:io';
import 'dart:ui' as ui;
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';
import 'core.dart';
import 'file_thumbs.dart';
import 'image_convert.dart';
import 'main.dart';
import 'pdf_tools.dart';
import 'viewers.dart';

const _filesCh = MethodChannel('com.viewall/files');
const _apkCh = MethodChannel('com.viewall/apk');

class FileClipState {
  final List<String> paths;
  final bool isMove;
  const FileClipState({required this.paths, required this.isMove});
}

final fileClipboard = ValueNotifier<FileClipState?>(null);
final fileManagerRev = ValueNotifier<int>(0);

void bumpFileManager() {
  fileManagerRev.value++;
  loadIndex();
}

Future<Map<String, int>?> fetchStorageInfo([String? path]) async {
  try {
    final res = await _filesCh.invokeMethod<Map>('storageInfo', {'path': path ?? root});
    if (res == null) return null;
    return {
      'totalBytes': (res['totalBytes'] as num?)?.toInt() ?? 0,
      'freeBytes': (res['freeBytes'] as num?)?.toInt() ?? 0,
    };
  } catch (_) {
    return null;
  }
}

Future<void> openWithExternal(BuildContext context, String path) async {
  try {
    await _filesCh.invokeMethod('openWith', {
      'path': path,
      'title': tr('فتح باستخدام...', 'Open with...'),
    });
  } catch (e) {
    if (context.mounted) {
      notifyCmd(context, tr('لا يوجد تطبيق مناسب أو تعذّر الفتح: $e', 'Cannot open externally: $e'),
          icon: Icons.error_outline);
    }
  }
}

void sharePaths(List<String> paths) {
  final files = paths.where((x) => File(x).existsSync()).map((x) => XFile(x)).toList();
  if (files.isEmpty) return;
  SharePlus.instance.share(ShareParams(files: files));
}

void _updateTrackedPaths(String oldPath, String? newPath) {
  bool favChanged = false;
  final favs = [...AppState.favs.value];
  for (var i = 0; i < favs.length; i++) {
    if (favs[i] == oldPath) {
      if (newPath == null) {
        favs.removeAt(i);
        i--;
      } else {
        favs[i] = newPath;
      }
      favChanged = true;
    } else if (favs[i].startsWith('$oldPath/')) {
      if (newPath == null) {
        favs.removeAt(i);
        i--;
      } else {
        favs[i] = '$newPath${favs[i].substring(oldPath.length)}';
      }
      favChanged = true;
    }
  }
  if (favChanged) {
    AppState.favs.value = favs;
    AppState.prefs.setStringList('favs', favs);
  }

  bool recChanged = false;
  final recs = [...AppState.recents.value];
  for (var i = 0; i < recs.length; i++) {
    if (recs[i] == oldPath) {
      if (newPath == null) {
        recs.removeAt(i);
        i--;
      } else {
        recs[i] = newPath;
      }
      recChanged = true;
    } else if (recs[i].startsWith('$oldPath/')) {
      if (newPath == null) {
        recs.removeAt(i);
        i--;
      } else {
        recs[i] = '$newPath${recs[i].substring(oldPath.length)}';
      }
      recChanged = true;
    }
  }
  if (recChanged) {
    AppState.recents.value = recs;
    AppState.prefs.setStringList('recents', recs);
  }
  invalidateThumbCache(oldPath);
}

Future<void> _copyDirectorySync(Directory src, Directory dst) async {
  await dst.create(recursive: true);
  await for (final entity in src.list(followLinks: false)) {
    final targetPath = p.join(dst.path, p.basename(entity.path));
    if (entity is Directory) {
      await _copyDirectorySync(entity, Directory(targetPath));
    } else if (entity is File) {
      await entity.copy(targetPath);
    }
  }
}

Future<String> _uniqueEntityPath(String dir, String name, bool isDir) async {
  var candidate = p.join(dir, name);
  final base = isDir ? name : p.basenameWithoutExtension(name);
  final ext = isDir ? '' : p.extension(name);
  var i = 1;
  while (await File(candidate).exists() || await Directory(candidate).exists()) {
    candidate = p.join(dir, '$base ($i)$ext');
    i++;
  }
  return candidate;
}

Future<void> _deleteTarget(String path) async {
  final t = FileSystemEntity.typeSync(path, followLinks: false);
  if (t == FileSystemEntityType.directory) {
    await Directory(path).delete(recursive: true);
  } else if (t != FileSystemEntityType.notFound) {
    await File(path).delete();
  }
}

// ───────────────────────── ZIP Compress & Extract Isolates ─────────────────────────

int _compressEntitiesIsolate(Map<String, dynamic> args) {
  final paths = (args['paths'] as List).cast<String>();
  final outZip = args['outZip'] as String;
  final arc = Archive();
  var count = 0;

  void addFile(File f, String arcName) {
    final bytes = f.readAsBytesSync();
    arc.addFile(ArchiveFile(arcName, bytes.length, bytes));
    count++;
  }

  void addDir(Directory d, String prefix) {
    for (final e in d.listSync(followLinks: false)) {
      final name = p.basename(e.path);
      final rel = prefix.isEmpty ? name : '$prefix/$name';
      if (e is Directory) {
        addDir(e, rel);
      } else if (e is File) {
        addFile(e, rel);
      }
    }
  }

  for (final x in paths) {
    final ty = FileSystemEntity.typeSync(x, followLinks: false);
    if (ty == FileSystemEntityType.file) {
      addFile(File(x), p.basename(x));
    } else if (ty == FileSystemEntityType.directory) {
      addDir(Directory(x), p.basename(x));
    }
  }

  final encoded = ZipEncoder().encode(arc);
  File(outZip).writeAsBytesSync(encoded, flush: true);
  return count;
}

int _extractArchiveHereIsolate(Map<String, String> args) {
  final path = args['path']!;
  final outDir = args['outDir']!;
  final bytes = File(path).readAsBytesSync();
  final ext = p.extension(path).toLowerCase();
  Archive? arc;
  if (ext == '.zip') {
    arc = ZipDecoder().decodeBytes(bytes);
  } else if (ext == '.tar') {
    arc = TarDecoder().decodeBytes(bytes);
  } else if (ext == '.gz' || ext == '.tgz') {
    final decoded = GZipDecoder().decodeBytes(bytes);
    if (path.toLowerCase().endsWith('.tar.gz') || ext == '.tgz') {
      arc = TarDecoder().decodeBytes(decoded);
    } else {
      final target = File(p.join(outDir, p.basenameWithoutExtension(path)));
      target.parent.createSync(recursive: true);
      target.writeAsBytesSync(decoded, flush: true);
      return 1;
    }
  }
  if (arc == null) return 0;
  var count = 0;
  for (final f in arc.files) {
    final safeRel = f.name.replaceAll('..', '_');
    final targetPath = p.join(outDir, safeRel);
    if (f.isFile) {
      final file = File(targetPath);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(f.content, flush: true);
      count++;
    } else {
      Directory(targetPath).createSync(recursive: true);
    }
  }
  return count;
}

Future<String?> compressEntitiesToZip(BuildContext context, List<String> paths, {String? destDir}) async {
  if (paths.isEmpty) return null;
  final parent = destDir ?? p.dirname(paths.first);
  final defaultBase = paths.length == 1
      ? p.basenameWithoutExtension(paths.first)
      : 'archive_${DateTime.now().millisecondsSinceEpoch % 100000}';
  final outZip = await _uniqueEntityPath(parent, '$defaultBase.zip', false);
  if (!context.mounted) return null;
  final count = await busy<int>(context, (st) async {
    st(tr('جاري الضغط إلى ZIP...', 'Compressing to ZIP...'));
    return compute(_compressEntitiesIsolate, {'paths': paths, 'outZip': outZip});
  });
  if (count != null && context.mounted) {
    bumpFileManager();
    notifyCmd(context, tr('تم إنشاء الأرشيف: ${p.basename(outZip)} ($count ملف)', 'Created ${p.basename(outZip)}'),
        icon: Icons.folder_zip);
    return outZip;
  }
  return null;
}

Future<void> extractArchiveHere(BuildContext context, String path) async {
  final parent = p.dirname(path);
  final base = p.basenameWithoutExtension(path);
  final outDir = await _uniqueEntityPath(parent, base, true);
  await Directory(outDir).create(recursive: true);
  if (!context.mounted) return;
  final count = await busy<int>(context, (st) async {
    st(tr('جاري فك الضغط...', 'Extracting...'));
    return compute(_extractArchiveHereIsolate, {'path': path, 'outDir': outDir});
  });
  if (count != null && context.mounted) {
    bumpFileManager();
    notifyCmd(context, tr('تم استخراج $count ملف في ${p.basename(outDir)}', 'Extracted $count files'),
        icon: Icons.unarchive);
  }
}

// ───────────────────────── Basic File & Folder CRUD ─────────────────────────

Future<void> createNewFolderDialog(BuildContext context, String parentDir) async {
  final name = await askText(
    context,
    tr('مجلد جديد', 'New folder'),
    hint: tr('اسم المجلد...', 'Folder name...'),
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  final clean = name.trim().replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
  final target = p.join(parentDir, clean);
  try {
    if (await Directory(target).exists() || await File(target).exists()) {
      if (context.mounted) {
        notifyCmd(context, tr('يوجد عنصر بنفس الاسم بالفعل', 'An item with this name already exists'),
            icon: Icons.warning_amber_rounded);
      }
      return;
    }
    await Directory(target).create(recursive: true);
    bumpFileManager();
    if (context.mounted) {
      notifyCmd(context, tr('تم إنشاء المجلد: $clean', 'Created folder: $clean'), icon: Icons.create_new_folder);
    }
  } catch (e) {
    if (context.mounted) notifyCmd(context, '${tr('خطأ', 'Error')}: $e', icon: Icons.error_outline);
  }
}

Future<void> createNewTextFileDialog(BuildContext context, String parentDir) async {
  final name = await askText(
    context,
    tr('ملف نصي جديد', 'New text file'),
    initial: 'note.txt',
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return;
  var clean = name.trim().replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
  if (!clean.contains('.')) clean = '$clean.txt';
  final target = await _uniqueEntityPath(parentDir, clean, false);
  try {
    await File(target).writeAsString('', flush: true);
    bumpFileManager();
    if (context.mounted) {
      notifyCmd(context, tr('تم إنشاء الملف: ${p.basename(target)}', 'Created file: ${p.basename(target)}'),
          icon: Icons.note_add);
    }
  } catch (e) {
    if (context.mounted) notifyCmd(context, '${tr('خطأ', 'Error')}: $e', icon: Icons.error_outline);
  }
}

Future<void> renameEntityDialog(BuildContext context, String oldPath) async {
  final oldName = p.basename(oldPath);
  final tc = TextEditingController(text: oldName);
  final dotIdx = oldName.lastIndexOf('.');
  if (FileSystemEntity.typeSync(oldPath) == FileSystemEntityType.file && dotIdx > 0) {
    tc.selection = TextSelection(baseOffset: 0, extentOffset: dotIdx);
  }
  final newName = await showDialog<String>(
    context: context,
    builder: (dc) => AlertDialog(
      title: Text(tr('إعادة تسمية', 'Rename')),
      content: TextField(
        controller: tc,
        autofocus: true,
        decoration: InputDecoration(
          hintText: tr('الاسم الجديد', 'New name'),
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(dc, tc.text.trim()), child: Text(t('ok'))),
      ],
    ),
  );
  tc.dispose();
  if (newName == null || newName.isEmpty || newName == oldName || !context.mounted) return;
  if (RegExp(r'[/\\:*?"<>|]').hasMatch(newName)) {
    notifyCmd(context, tr('الاسم يحتوي على رموز غير مسموحة', 'Name contains invalid characters'),
        icon: Icons.warning_amber_rounded);
    return;
  }
  final newPath = p.join(p.dirname(oldPath), newName);
  if (await File(newPath).exists() || await Directory(newPath).exists()) {
    if (context.mounted) {
      notifyCmd(context, tr('يوجد ملف أو مجلد بنفس الاسم', 'Name already exists'), icon: Icons.warning_amber_rounded);
    }
    return;
  }
  try {
    if (FileSystemEntity.typeSync(oldPath) == FileSystemEntityType.directory) {
      await Directory(oldPath).rename(newPath);
    } else {
      await File(oldPath).rename(newPath);
    }
    _updateTrackedPaths(oldPath, newPath);
    bumpFileManager();
    if (context.mounted) {
      notifyCmd(context, tr('تمت إعادة التسمية إلى: $newName', 'Renamed to $newName'), icon: Icons.drive_file_rename_outline);
    }
  } catch (e) {
    if (context.mounted) notifyCmd(context, '${tr('خطأ', 'Error')}: $e', icon: Icons.error_outline);
  }
}

Future<void> duplicateEntity(BuildContext context, String srcPath) async {
  final isDir = FileSystemEntity.typeSync(srcPath) == FileSystemEntityType.directory;
  final dstPath = await _uniqueEntityPath(p.dirname(srcPath), p.basename(srcPath), isDir);
  if (!context.mounted) return;
  final ok = await busy<bool>(context, (st) async {
    st(tr('جاري إنشاء نسخة...', 'Duplicating...'));
    if (isDir) {
      await _copyDirectorySync(Directory(srcPath), Directory(dstPath));
    } else {
      await File(srcPath).copy(dstPath);
    }
    return true;
  });
  if (ok == true && context.mounted) {
    bumpFileManager();
    notifyCmd(context, tr('تم إنشاء نسخة: ${p.basename(dstPath)}', 'Duplicated: ${p.basename(dstPath)}'),
        icon: Icons.file_copy);
  }
}

Future<bool> deleteEntities(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return false;
  final title = paths.length == 1
      ? tr('حذف نهائي؟', 'Delete permanently?')
      : tr('حذف ${paths.length} عنصر نهائياً؟', 'Delete ${paths.length} items?');
  final desc = paths.length == 1
      ? tr('سيتم حذف "${p.basename(paths.first)}" نهائياً من الجهاز ولا يمكن التراجع.',
          '"${p.basename(paths.first)}" will be permanently deleted.')
      : tr('سيتم حذف ${paths.length} عناصر نهائياً من الجهاز ولا يمكن التراجع.',
          '${paths.length} items will be permanently deleted.');
  final ok = await confirmCmd(
    context,
    title: title,
    desc: desc,
    icon: Icons.delete_forever,
    force: true,
    danger: true,
    confirmLabel: tr('حذف', 'Delete'),
  );
  if (!ok || !context.mounted) return false;
  final deleted = await busy<int>(context, (st) async {
    var count = 0;
    for (var i = 0; i < paths.length; i++) {
      st('${i + 1}/${paths.length}');
      final target = paths[i];
      try {
        await _deleteTarget(target);
        _updateTrackedPaths(target, null);
        count++;
      } catch (_) {}
    }
    return count;
  });
  if (deleted != null && context.mounted) {
    bumpFileManager();
    notifyCmd(context, tr('تم حذف $deleted عنصر', 'Deleted $deleted item(s)'), icon: Icons.delete_outline);
    return true;
  }
  return false;
}

enum _ConflictAction { overwrite, keepBoth, skip }

Future<(_ConflictAction, bool)?> _askConflict(BuildContext c, String name) async {
  var applyAll = false;
  return showDialog<(_ConflictAction, bool)>(
    context: c,
    barrierDismissible: false,
    builder: (dc) => StatefulBuilder(
      builder: (_, set) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 34),
        title: Text(tr('ملف بنفس الاسم موجود', 'Item already exists'), textAlign: TextAlign.center),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
            tr('العنصر "$name" موجود بالفعل في هذا المجلد. ماذا تريد أن تفعل؟',
                '"$name" already exists here. What would you like to do?'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: applyAll,
            onChanged: (v) => set(() => applyAll = v ?? false),
            title: Text(tr('تطبيق على الكل', 'Apply to all')),
          ),
        ]),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dc, (_ConflictAction.skip, applyAll)),
            child: Text(tr('تخطي', 'Skip')),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dc, (_ConflictAction.keepBoth, applyAll)),
            child: Text(tr('الاحتفاظ بالاثنين', 'Keep both')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dc, (_ConflictAction.overwrite, applyAll)),
            child: Text(tr('استبدال', 'Overwrite')),
          ),
        ],
      ),
    ),
  );
}

Future<void> pasteClipboardInto(BuildContext context, String destDir) async {
  final clip = fileClipboard.value;
  if (clip == null || clip.paths.isEmpty) return;

  _ConflictAction? remembered;
  var doneCount = 0;

  for (var i = 0; i < clip.paths.length; i++) {
    final src = clip.paths[i];
    if (!File(src).existsSync() && !Directory(src).existsSync()) continue;
    final isDir = FileSystemEntity.typeSync(src) == FileSystemEntityType.directory;
    if (isDir && (p.equals(destDir, src) || p.isWithin(src, destDir))) {
      if (context.mounted) {
        notifyCmd(context, tr('لا يمكن نقل/نسخ المجلد داخل نفسه', 'Cannot paste folder into itself'),
            icon: Icons.block);
      }
      continue;
    }

    final baseName = p.basename(src);
    var targetPath = p.join(destDir, baseName);
    if (p.equals(src, targetPath)) {
      if (clip.isMove) continue;
      targetPath = await _uniqueEntityPath(destDir, baseName, isDir);
    } else if (await File(targetPath).exists() || await Directory(targetPath).exists()) {
      _ConflictAction act;
      if (remembered != null) {
        act = remembered;
      } else {
        if (!context.mounted) return;
        final ans = await _askConflict(context, baseName);
        if (ans == null) return;
        act = ans.$1;
        if (ans.$2) remembered = act;
      }
      if (act == _ConflictAction.skip) continue;
      if (act == _ConflictAction.keepBoth) {
        targetPath = await _uniqueEntityPath(destDir, baseName, isDir);
      } else {
        await _deleteTarget(targetPath);
      }
    }

    if (!context.mounted) return;
    final res = await busy<bool>(context, (st) async {
      st('${i + 1}/${clip.paths.length}: $baseName');
      if (clip.isMove) {
        try {
          if (isDir) {
            await Directory(src).rename(targetPath);
          } else {
            await File(src).rename(targetPath);
          }
        } catch (_) {
          if (isDir) {
            await _copyDirectorySync(Directory(src), Directory(targetPath));
            await Directory(src).delete(recursive: true);
          } else {
            await File(src).copy(targetPath);
            await File(src).delete();
          }
        }
        _updateTrackedPaths(src, targetPath);
      } else {
        if (isDir) {
          await _copyDirectorySync(Directory(src), Directory(targetPath));
        } else {
          await File(src).copy(targetPath);
        }
      }
      return true;
    });
    if (res == true) doneCount++;
  }

  fileClipboard.value = null;
  bumpFileManager();
  if (context.mounted) {
    notifyCmd(
      context,
      clip.isMove
          ? tr('تم نقل $doneCount عنصر إلى ${p.basename(destDir)}', 'Moved $doneCount item(s)')
          : tr('تم نسخ $doneCount عنصر إلى ${p.basename(destDir)}', 'Copied $doneCount item(s)'),
      icon: Icons.check_circle,
    );
  }
}

// ───────────────────────── Entity Info Dialog ─────────────────────────

Map<String, int> _scanFolderStats(String path) {
  var files = 0, folders = 0, bytes = 0;
  void walk(Directory d) {
    try {
      for (final e in d.listSync(followLinks: false)) {
        if (e is Directory) {
          folders++;
          walk(e);
        } else if (e is File) {
          files++;
          try {
            bytes += e.lengthSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
  walk(Directory(path));
  return {'files': files, 'folders': folders, 'bytes': bytes};
}

int _countArchiveEntries(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    final ext = p.extension(path).toLowerCase();
    if (ext == '.zip' || ext == '.epub') return ZipDecoder().decodeBytes(bytes).length;
    if (ext == '.tar') return TarDecoder().decodeBytes(bytes).length;
  } catch (_) {}
  return -1;
}

Future<List<(String, String)>> _loadExtraMeta(String path, bool isDir) async {
  final out = <(String, String)>[];
  if (isDir) {
    final st = await compute(_scanFolderStats, path);
    out.add((tr('عدد الملفات', 'Files'), '${st['files']}'));
    out.add((tr('المجلدات الفرعية', 'Subfolders'), '${st['folders']}'));
    out.add((tr('الحجم الكلي', 'Total size'), '${fmtSize(st['bytes']!)} (${st['bytes']} B)'));
    return out;
  }

  final f = infoOf(path);
  switch (f.type) {
    case FType.image:
      try {
        final bytes = await File(path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        out.add((tr('الأبعاد', 'Dimensions'), '${frame.image.width} × ${frame.image.height} px'));
        frame.image.dispose();
        codec.dispose();
      } catch (_) {}
    case FType.pdf:
      try {
        final doc = await PdfDocument.openFile(path);
        out.add((tr('عدد الصفحات', 'Pages'), '${doc.pages.length}'));
        out.add((tr('محمي / للعرض فقط', 'Protected / view-only'), doc.permissions == null ? tr('لا', 'No') : tr('نعم / مقيّد', 'Yes / restricted')));
        doc.dispose();
      } catch (_) {
        out.add((tr('حالة الحماية', 'Security'), tr('محمي بكلمة مرور أو تعذّر الفتح', 'Password-protected or unreadable')));
      }
    case FType.video:
    case FType.audio:
      try {
        final m = await _filesCh.invokeMethod<Map>('mediaInfo', {'path': path});
        if (m != null) {
          final durMs = (m['durationMs'] as num?)?.toInt() ?? 0;
          if (durMs > 0) {
            final sec = durMs ~/ 1000;
            final min = sec ~/ 60;
            final s = (sec % 60).toString().padLeft(2, '0');
            out.add((tr('المدة', 'Duration'), '$min:$s'));
          }
          final w = (m['width'] as num?)?.toInt() ?? 0;
          final h = (m['height'] as num?)?.toInt() ?? 0;
          if (w > 0 && h > 0) out.add((tr('الدقة', 'Resolution'), '$w × $h'));
          final artist = (m['artist'] as String?) ?? '';
          if (artist.isNotEmpty) out.add((tr('الفنان', 'Artist'), artist));
          final album = (m['album'] as String?) ?? '';
          if (album.isNotEmpty) out.add((tr('الألبوم', 'Album'), album));
          final br = (m['bitrate'] as num?)?.toInt() ?? 0;
          if (br > 0) out.add((tr('معدل البت', 'Bitrate'), '${(br / 1000).round()} kbps'));
        }
      } catch (_) {}
    case FType.apk:
      try {
        final m = await _apkCh.invokeMethod<Map>('inspect', {'path': path});
        if (m != null) {
          out.add((tr('اسم التطبيق', 'App label'), '${m['label'] ?? ''}'));
          out.add((tr('الحزمة', 'Package'), '${m['packageName'] ?? ''}'));
          out.add((tr('الإصدار', 'Version'), '${m['versionName'] ?? ''} (${m['versionCode'] ?? ''})'));
          out.add(('SDK', '${m['minSdk'] ?? '?'} → ${m['targetSdk'] ?? '?'}'));
        }
      } catch (_) {}
    case FType.archive:
      final c = await compute(_countArchiveEntries, path);
      if (c >= 0) out.add((tr('عدد العناصر داخل الأرشيف', 'Entries'), '$c'));
    default:
      break;
  }
  return out;
}

Future<void> showEntityInfoDialog(BuildContext context, String path) async {
  final isDir = FileSystemEntity.typeSync(path) == FileSystemEntityType.directory;
  final stat = FileStat.statSync(path);
  final writable = (() {
    try {
      return (stat.mode & 0x92) != 0;
    } catch (_) {
      return true;
    }
  })();

  await showDialog(
    context: context,
    builder: (dc) => AlertDialog(
      title: Row(children: [
        isDir ? const FolderThumbnail(size: 46) : FileThumbnail(infoOf(path), size: 46),
        const SizedBox(width: 10),
        Expanded(
          child: Text(p.basename(path), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5)),
        ),
      ]),
      content: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          _infoRow(tr('النوع', 'Type'), isDir ? tr('مجلد', 'Folder') : typeLabelOf(path)),
          if (!isDir) _infoRow(tr('الحجم', 'Size'), '${fmtSize(stat.size)} (${stat.size} B)'),
          _infoRow(tr('آخر تعديل', 'Modified'), fmtDateShort(stat.modified)),
          _infoRow(tr('الصلاحية', 'Access'), writable ? tr('قراءة وكتابة', 'Read / Write') : tr('للقراءة فقط', 'Read only')),
          _infoRow(tr('المسار', 'Path'), path),
          FutureBuilder<List<(String, String)>>(
            future: _loadExtraMeta(path, isDir),
            builder: (_, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                );
              }
              final extra = snap.data ?? [];
              if (extra.isEmpty) return const SizedBox.shrink();
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Divider(),
                for (final e in extra) _infoRow(e.$1, e.$2),
              ]);
            },
          ),
        ]),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.copy, size: 17),
          label: Text(tr('نسخ المسار', 'Copy path')),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: path));
            notifyCmd(dc, tr('تم نسخ المسار', 'Path copied'), icon: Icons.copy);
          },
        ),
        TextButton.icon(
          icon: const Icon(Icons.folder_open, size: 17),
          label: Text(tr('الموقع', 'Location')),
          onPressed: () {
            Navigator.pop(dc);
            catFilter.value = null;
            curDir.value = p.dirname(path);
            tabIdx.value = 1;
          },
        ),
        FilledButton(onPressed: () => Navigator.pop(dc), child: Text(t('ok'))),
      ],
    ),
  );
}

Widget _infoRow(String label, String val) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 92,
          child: Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12.5)),
        ),
        Expanded(child: SelectableText(val, style: const TextStyle(fontSize: 12.5))),
      ]),
    );

// ───────────────────────── Actions Bottom Sheet ─────────────────────────

Future<void> showFileOrFolderActionsSheet(
  BuildContext context,
  FileSystemEntity entity, {
  List<FInfo>? siblings,
  bool showOpenLocation = false,
}) async {
  final path = entity.path;
  final isDir = entity is Directory || FileSystemEntity.typeSync(path) == FileSystemEntityType.directory;
  final info = isDir ? null : infoOf(path);
  final name = p.basename(path);
  final ext = p.extension(path).toLowerCase();
  final isFav = !isDir && AppState.favs.value.contains(path);

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (b) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(b).size.height * 0.84),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
            child: Row(children: [
              isDir ? const FolderThumbnail(size: 46) : FileThumbnail(info!, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                  Text(
                    isDir ? tr('مجلد', 'Folder') : '${typeLabelOf(path)} • ${fmtSize(info!.size)}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ]),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                  leading: const Icon(Icons.open_in_new_rounded, color: Colors.blue),
                  title: Text(tr('فتح', 'Open')),
                  onTap: () {
                    Navigator.pop(b);
                    if (isDir) {
                      catFilter.value = null;
                      curDir.value = path;
                      tabIdx.value = 1;
                    } else {
                      openFile(context, info!, siblings: siblings);
                    }
                  },
                ),
                if (!isDir && info!.type == FType.pdf)
                  ListTile(
                    leading: const Icon(Icons.edit_document, color: Colors.red),
                    title: Text(tr('تعديل وكتابة على PDF', 'Edit / annotate PDF')),
                    onTap: () {
                      Navigator.pop(b);
                      openFile(context, info, startInEditMode: true);
                    },
                  ),
                if (!isDir && info!.type == FType.image)
                  ListTile(
                    leading: const Icon(Icons.transform, color: Colors.teal),
                    title: Text(tr('تحويل صيغة الصورة', 'Convert image format')),
                    onTap: () {
                      Navigator.pop(b);
                      Navigator.push(context, MaterialPageRoute(builder: (_) => ImageConvertScreen(initialPaths: [path])));
                    },
                  ),
                if (!isDir && const {'.zip', '.tar', '.gz', '.tgz'}.contains(ext))
                  ListTile(
                    leading: const Icon(Icons.unarchive, color: Colors.amber),
                    title: Text(tr('فك الضغط هنا', 'Extract here')),
                    onTap: () {
                      Navigator.pop(b);
                      extractArchiveHere(context, path);
                    },
                  ),
                if (!isDir)
                  ListTile(
                    leading: const Icon(Icons.apps_rounded, color: Colors.indigo),
                    title: Text(tr('فتح باستخدام تطبيق آخر...', 'Open with...')),
                    onTap: () {
                      Navigator.pop(b);
                      openWithExternal(context, path);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.share_rounded, color: Colors.lightBlue),
                  title: Text(isDir ? tr('ضغط ومشاركة كـ ZIP', 'Zip & share') : t('share')),
                  onTap: () async {
                    Navigator.pop(b);
                    if (isDir) {
                      final zip = await compressEntitiesToZip(context, [path]);
                      if (zip != null) sharePaths([zip]);
                    } else {
                      sharePaths([path]);
                    }
                  },
                ),
                if (!isDir)
                  ListTile(
                    leading: Icon(isFav ? Icons.star : Icons.star_border, color: Colors.amber),
                    title: Text(isFav ? tr('إزالة من المفضلة', 'Remove from favorites') : tr('إضافة إلى المفضلة', 'Add to favorites')),
                    onTap: () {
                      Navigator.pop(b);
                      AppState.toggleFav(path);
                      notifyCmd(
                        context,
                        isFav ? tr('تمت الإزالة من المفضلة', 'Removed from favorites') : tr('تمت الإضافة إلى المفضلة', 'Added to favorites'),
                        icon: Icons.star,
                      );
                    },
                  ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: Text(tr('نسخ', 'Copy')),
                  onTap: () {
                    Navigator.pop(b);
                    fileClipboard.value = FileClipState(paths: [path], isMove: false);
                    catFilter.value = null;
                    tabIdx.value = 1;
                    notifyCmd(context, tr('انتقل إلى المجلد المطلوب ثم اضغط "لصق هنا"', 'Navigate and tap Paste'), icon: Icons.copy);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.drive_file_move_rounded),
                  title: Text(tr('نقل (قص)', 'Move (Cut)')),
                  onTap: () {
                    Navigator.pop(b);
                    fileClipboard.value = FileClipState(paths: [path], isMove: true);
                    catFilter.value = null;
                    tabIdx.value = 1;
                    notifyCmd(context, tr('انتقل إلى المجلد المطلوب ثم اضغط "لصق هنا"', 'Navigate and tap Paste'), icon: Icons.drive_file_move);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.file_copy_outlined),
                  title: Text(tr('تكرار في نفس المكان', 'Duplicate here')),
                  onTap: () {
                    Navigator.pop(b);
                    duplicateEntity(context, path);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.drive_file_rename_outline),
                  title: Text(tr('إعادة تسمية', 'Rename')),
                  onTap: () {
                    Navigator.pop(b);
                    renameEntityDialog(context, path);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.folder_zip_outlined),
                  title: Text(tr('ضغط إلى ملف ZIP', 'Compress to ZIP')),
                  onTap: () {
                    Navigator.pop(b);
                    compressEntitiesToZip(context, [path]);
                  },
                ),
                if (showOpenLocation)
                  ListTile(
                    leading: const Icon(Icons.folder_open_rounded),
                    title: Text(tr('فتح موقع الملف', 'Open file location')),
                    onTap: () {
                      Navigator.pop(b);
                      catFilter.value = null;
                      curDir.value = p.dirname(path);
                      tabIdx.value = 1;
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: Text(tr('نسخ المسار', 'Copy path')),
                  onTap: () {
                    Navigator.pop(b);
                    Clipboard.setData(ClipboardData(text: path));
                    notifyCmd(context, tr('تم نسخ المسار', 'Path copied'), icon: Icons.copy);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: Text(tr('معلومات وتفاصيل الملف', 'File / folder info')),
                  onTap: () {
                    Navigator.pop(b);
                    showEntityInfoDialog(context, path);
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_forever_rounded, color: Colors.red),
                  title: Text(tr('حذف', 'Delete'), style: const TextStyle(color: Colors.red)),
                  onTap: () {
                    Navigator.pop(b);
                    deleteEntities(context, [path]);
                  },
                ),
              ]),
            ),
          ),
        ]),
      ),
    ),
  );
}

// ───────────────────────── Floating Clipboard Paste Bar ─────────────────────────

class ClipboardPasteBar extends StatelessWidget {
  final String currentDir;
  const ClipboardPasteBar({required this.currentDir, super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FileClipState?>(
      valueListenable: fileClipboard,
      builder: (_, clip, _) {
        if (clip == null || clip.paths.isEmpty) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            border: Border(top: BorderSide(color: cs.primary.withValues(alpha: 0.35))),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 8, offset: const Offset(0, -2))],
          ),
          child: SafeArea(
            top: false,
            child: Row(children: [
              Icon(clip.isMove ? Icons.drive_file_move : Icons.copy, color: cs.onPrimaryContainer, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  clip.isMove
                      ? tr('نقل (${clip.paths.length})', 'Move (${clip.paths.length})')
                      : tr('نسخ (${clip.paths.length})', 'Copy (${clip.paths.length})'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: cs.onPrimaryContainer, fontSize: 13),
                ),
              ),
              IconButton(
                tooltip: tr('مجلد جديد', 'New folder'),
                icon: Icon(Icons.create_new_folder_outlined, color: cs.onPrimaryContainer),
                onPressed: () => createNewFolderDialog(context, currentDir),
              ),
              TextButton(
                onPressed: () => fileClipboard.value = null,
                child: Text(t('cancel')),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.content_paste_rounded, size: 17),
                label: Text(tr('لصق هنا', 'Paste')),
                onPressed: () => pasteClipboardInto(context, currentDir),
              ),
            ]),
          ),
        );
      },
    );
  }
}
