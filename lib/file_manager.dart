import 'dart:io';
import 'dart:ui' as ui;
import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';
import 'archive_suite.dart';
import 'core.dart';
import 'doc_to_pdf.dart';
import 'file_thumbs.dart';
import 'image_convert.dart';
import 'main.dart';
import 'office_studio.dart';
import 'other_viewers.dart';
import 'pdf_convert.dart';
import 'pdf_pro_tools.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'trash_manager.dart';
import 'universal_save.dart';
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

void bumpFileManager({String? targetDir, bool fullRescan = false}) {
  fileManagerRev.value++;
  if (!fullRescan && AppState.instantIncrementalRefresh.value) {
    quickDeltaRefresh(activeDir: targetDir ?? curDir.value);
  } else {
    loadIndex(silent: true);
  }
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

Future<void> _copyDirectorySync(Directory src, Directory dst, {void Function(String)? status}) async {
  await dst.create(recursive: true);
  await for (final entity in src.list(followLinks: false)) {
    final targetPath = p.join(dst.path, p.basename(entity.path));
    if (entity is Directory) {
      await _copyDirectorySync(entity, Directory(targetPath), status: status);
    } else if (entity is File) {
      status?.call(p.basename(entity.path));
      await streamCopyFile(entity.path, targetPath);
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

// ───────────────────────── Streaming ZIP Compress & Extract Isolates ─────────────────────────

Future<int> _compressEntitiesIsolate(Map<String, dynamic> args) async {
  final paths = (args['paths'] as List).cast<String>();
  final outZip = args['outZip'] as String;
  final enc = ZipFileEncoder();
  enc.create(outZip);
  var count = 0;

  Future<void> addDir(Directory d, String prefix) async {
    await for (final e in d.list(followLinks: false)) {
      final name = p.basename(e.path);
      final rel = prefix.isEmpty ? name : '$prefix/$name';
      if (e is Directory) {
        await addDir(e, rel);
      } else if (e is File) {
        await enc.addFile(e, rel);
        count++;
      }
    }
  }

  try {
    for (final x in paths) {
      final ty = FileSystemEntity.typeSync(x, followLinks: false);
      if (ty == FileSystemEntityType.file) {
        await enc.addFile(File(x), p.basename(x));
        count++;
      } else if (ty == FileSystemEntityType.directory) {
        await addDir(Directory(x), p.basename(x));
      }
    }
  } finally {
    await enc.close();
  }
  return count;
}

Future<int> _extractArchiveHereIsolate(Map<String, String> args) async {
  final path = args['path']!;
  final outDir = args['outDir']!;
  final low = path.toLowerCase();
  final ext = p.extension(low);
  var count = 0;

  if (ext == '.zip') {
    final inp = InputFileStream(path);
    try {
      final arc = ZipDecoder().decodeStream(inp);
      for (final f in arc.files) {
        final safeRel = f.name.replaceAll('..', '_');
        final targetPath = p.join(outDir, safeRel);
        if (f.isFile) {
          final file = File(targetPath);
          await file.parent.create(recursive: true);
          final out = OutputFileStream(targetPath);
          try {
            f.writeContent(out);
          } finally {
            await out.close();
          }
          count++;
        } else {
          await Directory(targetPath).create(recursive: true);
        }
      }
    } finally {
      await inp.close();
    }
    return count;
  }

  if (ext == '.tar') {
    final inp = InputFileStream(path);
    try {
      final arc = TarDecoder().decodeStream(inp);
      for (final f in arc.files) {
        final safeRel = f.name.replaceAll('..', '_');
        final targetPath = p.join(outDir, safeRel);
        if (f.isFile) {
          final file = File(targetPath);
          await file.parent.create(recursive: true);
          final out = OutputFileStream(targetPath);
          try {
            f.writeContent(out);
          } finally {
            await out.close();
          }
          count++;
        } else {
          await Directory(targetPath).create(recursive: true);
        }
      }
    } finally {
      await inp.close();
    }
    return count;
  }

  if (ext == '.gz' || ext == '.tgz') {
    final isTarGz = low.endsWith('.tar.gz') || ext == '.tgz';
    final tmpRaw = p.join(outDir, isTarGz ? '.va_tmp.tar' : p.basenameWithoutExtension(path));
    await Directory(outDir).create(recursive: true);
    final inp = InputFileStream(path);
    final out = OutputFileStream(tmpRaw);
    try {
      GZipDecoder().decodeStream(inp, out);
    } finally {
      await inp.close();
      await out.close();
    }
    if (!isTarGz) return 1;
    final tarInp = InputFileStream(tmpRaw);
    try {
      final arc = TarDecoder().decodeStream(tarInp);
      for (final f in arc.files) {
        final safeRel = f.name.replaceAll('..', '_');
        final targetPath = p.join(outDir, safeRel);
        if (f.isFile) {
          final file = File(targetPath);
          await file.parent.create(recursive: true);
          final eOut = OutputFileStream(targetPath);
          try {
            f.writeContent(eOut);
          } finally {
            await eOut.close();
          }
          count++;
        } else {
          await Directory(targetPath).create(recursive: true);
        }
      }
    } finally {
      await tarInp.close();
      await File(tmpRaw).delete().catchError((_) => File(tmpRaw));
    }
    return count;
  }

  return 0;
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
    bumpFileManager(targetDir: parentDir);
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
    await upsertPathsInIndex([target]);
    bumpFileManager(targetDir: parentDir);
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
    renamePathInIndex(oldPath, newPath);
    bumpFileManager(targetDir: p.dirname(oldPath));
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
    await upsertPathsInIndex([dstPath]);
    bumpFileManager(targetDir: p.dirname(srcPath));
    notifyCmd(context, tr('تم إنشاء نسخة: ${p.basename(dstPath)}', 'Duplicated: ${p.basename(dstPath)}'),
        icon: Icons.file_copy);
  }
}

Future<bool> deleteEntities(
  BuildContext context,
  List<String> paths, {
  bool forcePermanent = false,
}) async {
  if (paths.isEmpty) return false;
  final alreadyInTrash = paths.every(TrashManager.isInTrashPath);
  final useTrash = !forcePermanent && !alreadyInTrash && AppState.useTrashOnDelete.value;

  if (useTrash) {
    final title = paths.length == 1
        ? tr('نقل إلى المحذوفة مؤخراً؟', 'Move to Recently Deleted?')
        : tr('نقل ${paths.length} عنصر إلى المحذوفة مؤخراً؟', 'Move ${paths.length} items to Recently Deleted?');
    final desc = paths.length == 1
        ? tr('سيتم نقل "${p.basename(paths.first)}" إلى مجلد المحذوفة مؤخراً ويمكنك استعادته لاحقاً.',
            '"${p.basename(paths.first)}" will be moved to Recently Deleted and can be restored later.')
        : tr('سيتم نقل ${paths.length} عنصر إلى مجلد المحذوفة مؤخراً ويمكنك استعادتها لاحقاً.',
            '${paths.length} items will be moved to Recently Deleted and can be restored later.');
    final choice = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded, color: Colors.orange, size: 36),
        title: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(desc, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.45)),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dc),
            child: Text(t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dc, 'perm'),
            child: Text(tr('حذف نهائي', 'Permanent'), style: const TextStyle(color: Colors.red)),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.auto_delete_rounded, size: 18),
            onPressed: () => Navigator.pop(dc, 'trash'),
            label: Text(tr('نقل للسلة', 'Move to trash')),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return false;
    if (choice == 'perm') {
      return deleteEntities(context, paths, forcePermanent: true);
    }

    final moved = await busy<List<TrashItem>>(context, (st) async {
      st(tr('جاري النقل إلى المحذوفة مؤخراً...', 'Moving to Recently Deleted...'));
      final res = await TrashManager.instance.moveToTrash(paths, onStatus: st);
      for (final item in res) {
        _updateTrackedPaths(item.originalPath, null);
      }
      return res;
    });
    if (moved != null && moved.isNotEmpty) {
      removePathsFromIndex(moved.map((e) => e.originalPath));
      fileManagerRev.value++;
      loadIndex(silent: true);
      if (context.mounted) {
        final messenger = ScaffoldMessenger.of(context);
        final movedIds = moved.map((e) => e.id).toList();
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            content: Text(
              tr('تم نقل ${moved.length} عنصر إلى المحذوفة مؤخراً',
                  'Moved ${moved.length} item(s) to Recently Deleted'),
            ),
            action: SnackBarAction(
              label: tr('تراجع', 'Undo'),
              onPressed: () async {
                await TrashManager.instance.restoreItems(movedIds);
                bumpFileManager();
              },
            ),
          ),
        );
      }
      return true;
    }
    return false;
  }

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
    confirmLabel: tr('حذف نهائي', 'Delete forever'),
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
    removePathsFromIndex(paths);
    fileManagerRev.value++;
    loadIndex(silent: true);
    notifyCmd(context, tr('تم حذف $deleted عنصر نهائياً', 'Permanently deleted $deleted item(s)'), icon: Icons.delete_forever);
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
      if (!isDir) {
        final sz = await File(src).length().catchError((_) => 0);
        if (!clip.isMove || volumeForPath(src).path != volumeForPath(destDir).path) {
          await checkEnoughDiskSpace(destDir, sz);
        }
      }
      if (clip.isMove) {
        try {
          if (isDir) {
            await Directory(src).rename(targetPath);
          } else {
            await File(src).rename(targetPath);
          }
        } catch (_) {
          if (isDir) {
            await _copyDirectorySync(Directory(src), Directory(targetPath), status: st);
            await Directory(src).delete(recursive: true);
          } else {
            await streamCopyFile(
              src,
              targetPath,
              onProgress: (c, tot) => st('$baseName: ${fmtSize(c)} / ${fmtSize(tot)}'),
            );
            await File(src).delete();
          }
        }
        _updateTrackedPaths(src, targetPath);
      } else {
        if (isDir) {
          await _copyDirectorySync(Directory(src), Directory(targetPath), status: st);
        } else {
          await streamCopyFile(
            src,
            targetPath,
            onProgress: (c, tot) => st('$baseName: ${fmtSize(c)} / ${fmtSize(tot)}'),
          );
        }
      }
      return true;
    });
    if (res == true) doneCount++;
  }

  fileClipboard.value = null;
  await refreshDirectoryInIndex(destDir);
  bumpFileManager(targetDir: destDir);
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
  InputFileStream? inp;
  try {
    final ext = p.extension(path).toLowerCase();
    if (ext == '.zip' || ext == '.epub') {
      inp = InputFileStream(path);
      return ZipDecoder().decodeStream(inp).length;
    }
    if (ext == '.tar') {
      inp = InputFileStream(path);
      return TarDecoder().decodeStream(inp).length;
    }
  } catch (_) {
  } finally {
    inp?.close();
  }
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
      if (f.size <= 35 * 1024 * 1024) {
        try {
          final srcPath = await resolveHeicDisplayPath(path, maxDim: 0);
          final bytes = await File(srcPath).readAsBytes();
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          out.add((tr('الأبعاد', 'Dimensions'), '${frame.image.width} × ${frame.image.height} px'));
          frame.image.dispose();
          codec.dispose();
        } catch (_) {}
      }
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
            clearCategoryFilters();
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
  VoidCallback? onStartSelect,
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
                if (onStartSelect != null)
                  ListTile(
                    leading: const Icon(Icons.checklist_rtl_rounded, color: Colors.blue),
                    title: Text(tr('تحديد متعدد', 'Select multiple')),
                    onTap: () {
                      Navigator.pop(b);
                      onStartSelect();
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.open_in_new_rounded, color: Colors.blue),
                  title: Text(tr('فتح', 'Open')),
                  onTap: () {
                    Navigator.pop(b);
                    if (isDir) {
                      clearCategoryFilters();
                      curDir.value = path;
                      tabIdx.value = 1;
                    } else {
                      openFile(context, info!, siblings: siblings);
                    }
                  },
                ),
                if (!isDir)
                  ListTile(
                    leading: const Icon(Icons.save_alt_rounded, color: Colors.teal),
                    title: Text(tr('حفظ نسخة في مكان تختاره...', 'Save copy to chosen folder...')),
                    subtitle: Text(tr('اختيار المجلد أو إنشاء مجلد جديد / SD / USB', 'Pick folder, create folder, SD/USB/SAF'), style: const TextStyle(fontSize: 11.5)),
                    onTap: () {
                      Navigator.pop(b);
                      saveFileAnywhereDialog(context, sourcePath: path);
                    },
                  ),
                if (!isDir && (ext == '.xlsx' || ext == '.csv'))
                  ListTile(
                    leading: const Icon(Icons.table_chart_rounded, color: Colors.green),
                    title: Text(tr('تعديل الجدول', 'Edit table')),
                    onTap: () {
                      Navigator.pop(b);
                      openTableEditorFromFile(context, path);
                    },
                  ),
                if (!isDir && (ext == '.docx' || ext == '.pptx'))
                  ListTile(
                    leading: const Icon(Icons.edit_note_rounded, color: Colors.blue),
                    title: Text(ext == '.docx' ? tr('تعديل مستند Word', 'Edit Word doc') : tr('تعديل الشرائح', 'Edit slides')),
                    onTap: () async {
                      Navigator.pop(b);
                      final d = await compute(parseOfficeFilePublic, path);
                      if (!context.mounted) return;
                      if (ext == '.docx') {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => DocxEditorScreen(
                              initialPath: path,
                              initialBlocks: d.docBlocks
                                  .map((blk) => EditableDocBlock(isHeading: blk.isHeading, isTable: blk.isTable, text: blk.text, rows: blk.rows))
                                  .toList(),
                            ),
                          ),
                        );
                      } else {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PptxEditorScreen(
                              initialPath: path,
                              initialSlides: d.slides
                                  .map((sl) => EditableSlide(
                                        title: sl.isNotEmpty ? sl.first : '',
                                        bullets: sl.length > 1 ? sl.sublist(1) : [''],
                                      ))
                                  .toList(),
                            ),
                          ),
                        );
                      }
                    },
                  ),
                if (!isDir && info!.type == FType.pdf) ...[
                  ListTile(
                    leading: const Icon(Icons.edit_document, color: Colors.red),
                    title: Text(tr('تعديل وكتابة على PDF', 'Edit / annotate PDF')),
                    onTap: () {
                      Navigator.pop(b);
                      openFile(context, info, startInEditMode: true);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.print_rounded, color: Colors.blueGrey),
                    title: Text(tr('طباعة PDF', 'Print PDF')),
                    onTap: () {
                      Navigator.pop(b);
                      printPdfDialog(context, path);
                    },
                  ),
                ],
                if (!isDir && const {FType.office, FType.code, FType.book}.contains(info!.type))
                  ListTile(
                    leading: const Icon(Icons.picture_as_pdf_rounded, color: Colors.deepOrange),
                    title: Text(tr('تحويل إلى PDF', 'Convert to PDF')),
                    onTap: () {
                      Navigator.pop(b);
                      convertAnyFileToPdfDialog(context, initialPath: path);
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
                if (!isDir && isSupportedArchivePath(path)) ...[
                  ListTile(
                    leading: const Icon(Icons.create_new_folder_rounded, color: Colors.amber),
                    title: Text(
                      tr('فك الضغط إلى مجلد جديد ("${archiveStemName(path)}/")', 'Extract to new folder ("${archiveStemName(path)}/")'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onTap: () {
                      Navigator.pop(b);
                      extractArchiveToNewFolder(context, path);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.unarchive_outlined, color: Colors.orange),
                    title: Text(tr('فك الضغط هنا', 'Extract here')),
                    onTap: () {
                      Navigator.pop(b);
                      extractArchiveHereSmart(context, path);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.drive_file_move_outlined, color: Colors.blue),
                    title: Text(tr('فك الضغط إلى مكان آخر...', 'Extract to...')),
                    onTap: () {
                      Navigator.pop(b);
                      extractArchiveCustomDialog(context, path);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.verified_outlined, color: Colors.green),
                    title: Text(tr('فحص سلامة الأرشيف', 'Test archive integrity')),
                    onTap: () {
                      Navigator.pop(b);
                      testArchiveIntegrityDialog(context, path);
                    },
                  ),
                ],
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
                    clearCategoryFilters();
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
                    clearCategoryFilters();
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
                  title: Text(tr('ضغط متقدم (ZIP / 7Z / TAR.GZ + كلمة مرور)', 'Compress (ZIP / 7Z / TAR.GZ)')),
                  onTap: () {
                    Navigator.pop(b);
                    showCreateArchiveDialog(context, [path]);
                  },
                ),
                if (showOpenLocation)
                  ListTile(
                    leading: const Icon(Icons.folder_open_rounded),
                    title: Text(tr('فتح موقع الملف', 'Open file location')),
                    onTap: () {
                      Navigator.pop(b);
                      clearCategoryFilters();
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

// ───────────────────────── Destination Folder Picker (Multi-Volume) ─────────────────────────

Future<String?> pickDestinationFolderDialog(BuildContext context, {String? initialDir}) async {
  await refreshVolumes();
  var dirPath = initialDir ?? curDir.value;
  if (!Directory(dirPath).existsSync()) {
    dirPath = storageVolumes.value.first.path;
  }
  if (!context.mounted) return null;

  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (b) => StatefulBuilder(
      builder: (ctx, set) {
        final cs = Theme.of(ctx).colorScheme;
        final vols = storageVolumes.value;
        final activeVol = volumeForPath(dirPath);
        final atRoot = isVolumeRoot(dirPath);
        final dirs = <Directory>[];
        try {
          for (final e in Directory(dirPath).listSync(followLinks: false)) {
            if (e is Directory && (AppState.showHiddenFiles.value || !p.basename(e.path).startsWith('.'))) {
              dirs.add(e);
            }
          }
          dirs.sort((a, c) => p.basename(a.path).toLowerCase().compareTo(p.basename(c.path).toLowerCase()));
        } catch (_) {}

        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
                child: Row(children: [
                  if (!atRoot)
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => set(() => dirPath = p.dirname(dirPath)),
                    )
                  else
                    const Icon(Icons.folder_copy_rounded, color: Colors.blue),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('اختر المجلد الوجهة', 'Choose destination folder'), style: const TextStyle(fontSize: 16)),
                      Text(
                        dirPath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                      ),
                    ]),
                  ),
                  IconButton(
                    tooltip: tr('مجلد جديد', 'New folder'),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    onPressed: () async {
                      await createNewFolderDialog(ctx, dirPath);
                      set(() {});
                    },
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
                ]),
              ),
              if (vols.length > 1)
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    itemCount: vols.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final v = vols[i];
                      final sel = activeVol.path == v.path;
                      return ChoiceChip(
                        avatar: Icon(volumeIcon(v), size: 16),
                        label: Text(
                          '${friendlyVolumeTitle(v)}${v.freeBytes > 0 ? ' • ${fmtSize(v.freeBytes)}' : ''}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: sel,
                        onSelected: (_) => set(() => dirPath = v.path),
                      );
                    },
                  ),
                ),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  children: [
                    for (final q in <(String, String, IconData)>[
                      ('View All', p.join(vols.first.path, 'View All'), Icons.auto_awesome_rounded),
                      ('Download', p.join(activeVol.path, 'Download'), Icons.download_rounded),
                      ('Documents', p.join(activeVol.path, 'Documents'), Icons.description_rounded),
                      ('Pictures', p.join(activeVol.path, 'Pictures'), Icons.photo_library_rounded),
                      for (final pin in AppState.pinnedSaveDirs.value)
                        (p.basename(pin).isEmpty ? pin : p.basename(pin), pin, Icons.push_pin_rounded),
                    ])
                      if (Directory(q.$2).existsSync() || q.$1 == 'View All')
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            avatar: Icon(q.$3, size: 14),
                            label: Text(q.$1, style: const TextStyle(fontSize: 11.5)),
                            onPressed: () {
                              if (!Directory(q.$2).existsSync()) {
                                Directory(q.$2).createSync(recursive: true);
                              }
                              set(() => dirPath = q.$2);
                            },
                          ),
                        ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: dirs.isEmpty
                    ? Center(child: Text(tr('لا توجد مجلدات فرعية', 'No subfolders')))
                    : ListView.builder(
                        itemCount: dirs.length,
                        itemBuilder: (_, i) {
                          final d = dirs[i];
                          return ListTile(
                            leading: const FolderThumbnail(size: 40, radius: 9),
                            title: Text(p.basename(d.path), maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => set(() => dirPath = d.path),
                          );
                        },
                      ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  border: Border(top: BorderSide(color: cs.outlineVariant)),
                ),
                child: Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(b),
                      child: Text(t('cancel')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check_rounded),
                      label: Text(tr('اختيار هذا المجلد', 'Select this folder')),
                      onPressed: activeVol.readOnly ? null : () => Navigator.pop(b, dirPath),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        );
      },
    ),
  );
}

Future<bool> copyOrMoveDirectToFolder(
  BuildContext context,
  List<String> paths, {
  required bool isMove,
}) async {
  if (paths.isEmpty) return false;
  final dest = await pickDestinationFolderDialog(context);
  if (dest == null || !context.mounted) return false;
  fileClipboard.value = FileClipState(paths: paths, isMove: isMove);
  await pasteClipboardInto(context, dest);
  return true;
}

// ───────────────────────── Batch Info & Full Batch Actions ─────────────────────────

Map<String, dynamic> _scanBatchStats(List<String> paths) {
  var files = 0, folders = 0, bytes = 0;
  final byType = <int, int>{};
  void walkDir(Directory d) {
    try {
      for (final e in d.listSync(followLinks: false)) {
        if (e is Directory) {
          folders++;
          walkDir(e);
        } else if (e is File) {
          files++;
          try {
            bytes += e.lengthSync();
          } catch (_) {}
          final ty = typeOf(e.path).index;
          byType[ty] = (byType[ty] ?? 0) + 1;
        }
      }
    } catch (_) {}
  }

  for (final x in paths) {
    final t = FileSystemEntity.typeSync(x, followLinks: false);
    if (t == FileSystemEntityType.directory) {
      folders++;
      walkDir(Directory(x));
    } else if (t == FileSystemEntityType.file) {
      files++;
      try {
        bytes += File(x).lengthSync();
      } catch (_) {}
      final ty = typeOf(x).index;
      byType[ty] = (byType[ty] ?? 0) + 1;
    }
  }
  return {'files': files, 'folders': folders, 'bytes': bytes, 'byType': byType};
}

Future<void> showBatchInfoDialog(BuildContext context, List<String> paths) async {
  if (paths.isEmpty) return;
  final vols = paths.map((x) => friendlyVolumeTitle(volumeForPath(x))).toSet().join('، ');
  await showDialog(
    context: context,
    builder: (dc) => AlertDialog(
      icon: const Icon(Icons.info_outline_rounded, color: Colors.blue, size: 34),
      title: Text(tr('معلومات العناصر المحددة', 'Selected items info'), textAlign: TextAlign.center),
      content: FutureBuilder<Map<String, dynamic>>(
        future: compute(_scanBatchStats, paths),
        builder: (_, snap) {
          if (!snap.hasData) {
            return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
          }
          final st = snap.data!;
          final byType = (st['byType'] as Map<int, int>);
          return SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _infoRow(tr('العناصر المحددة', 'Selected'), '${paths.length}'),
              _infoRow(tr('إجمالي الملفات', 'Total files'), '${st['files']}'),
              if ((st['folders'] as int) > 0) _infoRow(tr('المجلدات', 'Folders'), '${st['folders']}'),
              _infoRow(tr('الحجم الكلي', 'Total size'), '${fmtSize(st['bytes'] as int)} (${st['bytes']} B)'),
              _infoRow(tr('وحدة التخزين', 'Storage'), vols),
              if (byType.isNotEmpty) ...[
                const Divider(),
                for (final e in byType.entries)
                  _infoRow(t(FType.values[e.key].name), '${e.value} ${tr('ملف', 'file(s)')}'),
              ],
            ]),
          );
        },
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.copy, size: 17),
          label: Text(tr('نسخ المسارات', 'Copy paths')),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: paths.join('\n')));
            notifyCmd(dc, tr('تم نسخ جميع المسارات', 'Paths copied'), icon: Icons.copy);
          },
        ),
        FilledButton(onPressed: () => Navigator.pop(dc), child: Text(t('ok'))),
      ],
    ),
  );
}

Future<void> _duplicateEntitiesBatch(BuildContext context, List<String> paths) async {
  final ok = await busy<int>(context, (st) async {
    var done = 0;
    for (var i = 0; i < paths.length; i++) {
      final src = paths[i];
      st('${i + 1}/${paths.length}');
      final isDir = FileSystemEntity.typeSync(src) == FileSystemEntityType.directory;
      try {
        final dst = await _uniqueEntityPath(p.dirname(src), p.basename(src), isDir);
        if (isDir) {
          await _copyDirectorySync(Directory(src), Directory(dst));
        } else {
          await File(src).copy(dst);
        }
        done++;
      } catch (_) {}
    }
    return done;
  });
  if (ok != null && context.mounted) {
    bumpFileManager();
    notifyCmd(context, tr('تم تكرار $ok عنصر', 'Duplicated $ok item(s)'), icon: Icons.file_copy);
  }
}

void _batchSetFavorites(BuildContext context, List<String> filePaths, {required bool add}) {
  final l = [...AppState.favs.value];
  var changed = 0;
  for (final path in filePaths) {
    if (add) {
      if (!l.contains(path)) {
        l.insert(0, path);
        changed++;
      }
    } else {
      if (l.remove(path)) changed++;
    }
  }
  AppState.favs.value = l;
  AppState.prefs.setStringList('favs', l);
  notifyCmd(
    context,
    add
        ? tr('تمت إضافة $changed ملف إلى المفضلة', 'Added $changed to favorites')
        : tr('تمت إزالة $changed ملف من المفضلة', 'Removed $changed from favorites'),
    icon: Icons.star,
  );
}

Future<void> showBatchActionsSheet(
  BuildContext context,
  List<String> paths, {
  String? currentDir,
  required VoidCallback onClearSelection,
}) async {
  if (paths.isEmpty) return;
  final filePaths = paths.where((x) => FileSystemEntity.typeSync(x) == FileSystemEntityType.file).toList();
  final pdfs = filePaths.where((x) => typeOf(x) == FType.pdf).toList();
  final imgs = filePaths.where((x) => typeOf(x) == FType.image).toList();
  final allFav = filePaths.isNotEmpty && filePaths.every((x) => AppState.favs.value.contains(x));

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (b) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(b).size.height * 0.85),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
            child: Row(children: [
              const Icon(Icons.checklist_rtl_rounded, color: Colors.blue),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('إجراءات على ${paths.length} عنصر محدد', 'Actions for ${paths.length} selected'),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                  leading: const Icon(Icons.drive_file_move_rounded, color: Colors.blue),
                  title: Text(tr('نقل مباشر إلى مجلد...', 'Move directly to folder...')),
                  subtitle: Text(tr('يدعم الهاتف وبطاقة SD وفلاشة USB', 'Supports phone, SD card & USB')),
                  onTap: () async {
                    Navigator.pop(b);
                    final done = await copyOrMoveDirectToFolder(context, paths, isMove: true);
                    if (done) onClearSelection();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.copy_all_rounded, color: Colors.teal),
                  title: Text(tr('نسخ مباشر إلى مجلد...', 'Copy directly to folder...')),
                  subtitle: Text(tr('يدعم الهاتف وبطاقة SD وفلاشة USB', 'Supports phone, SD card & USB')),
                  onTap: () async {
                    Navigator.pop(b);
                    final done = await copyOrMoveDirectToFolder(context, paths, isMove: false);
                    if (done) onClearSelection();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.content_copy_rounded),
                  title: Text(tr('نسخ إلى الحافظة (لصق لاحقاً)', 'Copy to clipboard')),
                  onTap: () {
                    Navigator.pop(b);
                    fileClipboard.value = FileClipState(paths: paths, isMove: false);
                    onClearSelection();
                    clearCategoryFilters();
                    tabIdx.value = 1;
                    notifyCmd(context, tr('اختر المجلد ثم اضغط "لصق هنا"', 'Navigate and tap Paste'), icon: Icons.copy);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.content_cut_rounded),
                  title: Text(tr('نقل (قص) إلى الحافظة', 'Move (cut) to clipboard')),
                  onTap: () {
                    Navigator.pop(b);
                    fileClipboard.value = FileClipState(paths: paths, isMove: true);
                    onClearSelection();
                    clearCategoryFilters();
                    tabIdx.value = 1;
                    notifyCmd(context, tr('اختر المجلد ثم اضغط "لصق هنا"', 'Navigate and tap Paste'), icon: Icons.drive_file_move);
                  },
                ),
                if (filePaths.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.share_rounded, color: Colors.lightBlue),
                    title: Text(tr('مشاركة الملفات المحددة (${filePaths.length})', 'Share selected')),
                    onTap: () {
                      Navigator.pop(b);
                      sharePaths(filePaths);
                      onClearSelection();
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.folder_zip_outlined, color: Colors.amber),
                  title: Text(tr('ضغط متقدم (ZIP / 7Z / TAR.GZ + كلمة مرور)', 'Compress (ZIP / 7Z / TAR.GZ)')),
                  onTap: () async {
                    Navigator.pop(b);
                    await showCreateArchiveDialog(context, paths, initialDir: currentDir ?? p.dirname(paths.first));
                    onClearSelection();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.file_copy_outlined),
                  title: Text(tr('تكرار العناصر في مكانها', 'Duplicate in place')),
                  onTap: () async {
                    Navigator.pop(b);
                    await _duplicateEntitiesBatch(context, paths);
                    onClearSelection();
                  },
                ),
                if (filePaths.isNotEmpty)
                  ListTile(
                    leading: Icon(allFav ? Icons.star_outline : Icons.star, color: Colors.amber),
                    title: Text(allFav ? tr('إزالة الكل من المفضلة', 'Remove all from favorites') : tr('إضافة الكل إلى المفضلة', 'Add all to favorites')),
                    onTap: () {
                      Navigator.pop(b);
                      _batchSetFavorites(context, filePaths, add: !allFav);
                      onClearSelection();
                    },
                  ),
                if (pdfs.length >= 2)
                  ListTile(
                    leading: const Icon(Icons.merge_type, color: Colors.red),
                    title: Text(tr('دمج ملفات PDF المحددة (${pdfs.length})', 'Merge selected PDFs')),
                    onTap: () async {
                      Navigator.pop(b);
                      final r = await busy(context, (st) => mergePdfs(context, pdfs, st));
                      if (r != null && context.mounted) savedSnack(context, r);
                      onClearSelection();
                    },
                  ),
                if (imgs.isNotEmpty) ...[
                  ListTile(
                    leading: const Icon(Icons.picture_as_pdf, color: Colors.pink),
                    title: Text(tr('تحويل الصور المحددة إلى PDF (${imgs.length})', 'Images → PDF')),
                    onTap: () {
                      Navigator.pop(b);
                      onClearSelection();
                      Navigator.push(context, MaterialPageRoute(builder: (_) => ImagesToPdfScreen(initialPaths: imgs)));
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.transform, color: Colors.teal),
                    title: Text(tr('تحويل صيغ الصور المحددة (${imgs.length})', 'Convert image formats')),
                    onTap: () {
                      Navigator.pop(b);
                      onClearSelection();
                      Navigator.push(context, MaterialPageRoute(builder: (_) => ImageConvertScreen(initialPaths: imgs)));
                    },
                  ),
                ],
                ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: Text(tr('نسخ جميع المسارات', 'Copy all paths')),
                  onTap: () {
                    Navigator.pop(b);
                    Clipboard.setData(ClipboardData(text: paths.join('\n')));
                    notifyCmd(context, tr('تم نسخ المسارات', 'Paths copied'), icon: Icons.copy);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded, color: Colors.indigo),
                  title: Text(tr('معلومات العناصر المحددة (العدد والحجم)', 'Selected items info')),
                  onTap: () {
                    Navigator.pop(b);
                    showBatchInfoDialog(context, paths);
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_forever_rounded, color: Colors.red),
                  title: Text(tr('حذف نهائي (${paths.length})', 'Delete permanently'), style: const TextStyle(color: Colors.red)),
                  onTap: () async {
                    Navigator.pop(b);
                    final ok = await deleteEntities(context, paths);
                    if (ok) onClearSelection();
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

class MultiSelectActionBar extends StatelessWidget {
  final List<String> paths;
  final String? currentDir;
  final VoidCallback onClearSelection;

  const MultiSelectActionBar({
    required this.paths,
    this.currentDir,
    required this.onClearSelection,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final byPath = currentCatalog().byPath;
    final filePaths = paths
        .where((x) => byPath.containsKey(x) || (!x.endsWith('/') && p.extension(x).isNotEmpty))
        .toList();
    final pdfCount = filePaths.where((x) => typeOf(x) == FType.pdf).length;
    final allImgs = filePaths.isNotEmpty && filePaths.length == paths.length && filePaths.every((x) => typeOf(x) == FType.image);

    Widget btn(IconData icon, String label, VoidCallback? onTap, {Color? color}) => InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: onTap == null ? Colors.grey : color, size: 22),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 10.5, color: onTap == null ? Colors.grey : color)),
            ]),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 6, offset: const Offset(0, -1))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            btn(Icons.copy_rounded, tr('نسخ', 'Copy'), paths.isEmpty ? null : () {
              fileClipboard.value = FileClipState(paths: paths, isMove: false);
              onClearSelection();
              if (catFilter.value != null) {
                clearCategoryFilters();
                tabIdx.value = 1;
              }
              notifyCmd(context, tr('اختر المجلد ثم اضغط "لصق هنا"', 'Navigate and tap Paste'), icon: Icons.copy);
            }),
            btn(Icons.drive_file_move_rounded, tr('نقل', 'Move'), paths.isEmpty ? null : () async {
              final done = await copyOrMoveDirectToFolder(context, paths, isMove: true);
              if (done) onClearSelection();
            }),
            if (pdfCount >= 2 && pdfCount == filePaths.length)
              btn(Icons.merge_type, tr('دمج', 'Merge'), () async {
                final pdfs = filePaths.where((x) => typeOf(x) == FType.pdf).toList();
                final r = await busy(context, (st) => mergePdfs(context, pdfs, st));
                if (r != null && context.mounted) savedSnack(context, r);
                onClearSelection();
              }, color: Colors.indigo)
            else if (allImgs)
              btn(Icons.picture_as_pdf, 'PDF', () {
                onClearSelection();
                Navigator.push(context, MaterialPageRoute(builder: (_) => ImagesToPdfScreen(initialPaths: filePaths)));
              }, color: Colors.pink)
            else
              btn(Icons.share_rounded, t('share'), filePaths.isEmpty ? null : () {
                sharePaths(filePaths);
                onClearSelection();
              }),
            btn(Icons.delete_forever_rounded, tr('حذف', 'Delete'), paths.isEmpty ? null : () async {
              final ok = await deleteEntities(context, paths);
              if (ok) onClearSelection();
            }, color: Colors.red),
            btn(Icons.more_horiz_rounded, tr('المزيد', 'More'), paths.isEmpty ? null : () {
              showBatchActionsSheet(context, paths, currentDir: currentDir, onClearSelection: onClearSelection);
            }),
          ]),
        ),
      ),
    );
  }
}

