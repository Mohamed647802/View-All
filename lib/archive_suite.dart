import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'core.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'main.dart';
import 'universal_save.dart';
import 'viewers.dart';

const _arcCh = MethodChannel('com.viewall/archive');

const kSupportedArchiveExts = <String>{
  '.zip', '.rar', '.7z', '.tar', '.gz', '.tgz', '.bz2', '.tbz2', '.xz', '.txz', '.cbr', '.cbz',
};

bool isSupportedArchivePath(String path) {
  final low = path.toLowerCase();
  if (low.endsWith('.tar.gz') || low.endsWith('.tar.bz2') || low.endsWith('.tar.xz')) return true;
  return kSupportedArchiveExts.contains(p.extension(low));
}

String archiveStemName(String path) {
  final name = p.basename(path);
  final low = name.toLowerCase();
  for (final dExt in ['.tar.gz', '.tar.bz2', '.tar.xz']) {
    if (low.endsWith(dExt)) return name.substring(0, name.length - dExt.length);
  }
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

String uniqueArchiveDirPath(String parentDir, String desiredName) {
  final clean = desiredName.trim().replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
  final stem = clean.isEmpty ? 'extracted' : clean;
  var cand = p.join(parentDir, stem);
  var i = 1;
  while (Directory(cand).existsSync() || File(cand).existsSync()) {
    cand = p.join(parentDir, '$stem ($i)');
    i++;
  }
  return cand;
}

class ArchiveEntryInfo {
  final String path;
  final String name;
  final bool isDir;
  final int size;
  final int compressedSize;
  final int modifiedMs;
  final bool encrypted;

  const ArchiveEntryInfo({
    required this.path,
    required this.name,
    required this.isDir,
    required this.size,
    required this.compressedSize,
    required this.modifiedMs,
    required this.encrypted,
  });

  double get ratio => (size > 0 && compressedSize > 0 && compressedSize < size)
      ? (1.0 - compressedSize / size) * 100.0
      : 0.0;
}

class ArchiveInspectResult {
  final bool encrypted;
  final bool needsPassword;
  final String format;
  final int totalEntries;
  final int totalFiles;
  final int totalUnpackedBytes;
  final int compressedBytes;
  final List<ArchiveEntryInfo> entries;

  const ArchiveInspectResult({
    required this.encrypted,
    required this.needsPassword,
    required this.format,
    required this.totalEntries,
    required this.totalFiles,
    required this.totalUnpackedBytes,
    required this.compressedBytes,
    required this.entries,
  });
}

Future<ArchiveInspectResult> inspectArchiveNative(String path, {String? password}) async {
  final raw = await _arcCh.invokeMethod<Map>('inspectArchive', {
    'path': path,
    if (password != null && password.isNotEmpty) 'password': password,
  });
  if (raw == null) throw StateError('Empty archive response');
  final entries = <ArchiveEntryInfo>[];
  final rawList = raw['entries'];
  if (rawList is List) {
    for (final it in rawList) {
      if (it is Map) {
        entries.add(ArchiveEntryInfo(
          path: '${it['path'] ?? ''}',
          name: '${it['name'] ?? ''}',
          isDir: it['isDir'] == true,
          size: (it['size'] as num?)?.toInt() ?? 0,
          compressedSize: (it['compressedSize'] as num?)?.toInt() ?? 0,
          modifiedMs: (it['modifiedMs'] as num?)?.toInt() ?? 0,
          encrypted: it['encrypted'] == true,
        ));
      }
    }
  }
  return ArchiveInspectResult(
    encrypted: raw['encrypted'] == true,
    needsPassword: raw['needsPassword'] == true,
    format: '${raw['format'] ?? ''}',
    totalEntries: (raw['totalEntries'] as num?)?.toInt() ?? entries.length,
    totalFiles: (raw['totalFiles'] as num?)?.toInt() ?? entries.where((e) => !e.isDir).length,
    totalUnpackedBytes: (raw['totalUnpackedBytes'] as num?)?.toInt() ?? 0,
    compressedBytes: (raw['compressedBytes'] as num?)?.toInt() ?? 0,
    entries: entries,
  );
}

Future<String?> _askArchivePassword(BuildContext context, {bool retry = false}) async {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dc) => AlertDialog(
      icon: const Icon(Icons.lock_rounded, color: Colors.amber),
      title: Text(retry ? tr('كلمة المرور غير صحيحة', 'Incorrect password') : tr('الأرشيف محمي بكلمة مرور', 'Password-protected archive')),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        obscureText: true,
        decoration: InputDecoration(
          labelText: tr('كلمة المرور', 'Password'),
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(dc, ctrl.text), child: Text(tr('فك الحماية', 'Unlock'))),
      ],
    ),
  );
}

Future<void> _showRar5Dialog(BuildContext context, String archivePath) async {
  await showDialog<void>(
    context: context,
    builder: (dc) => AlertDialog(
      icon: const Icon(Icons.info_outline_rounded, color: Colors.amber, size: 36),
      title: Text(tr('ملف RAR5 أو مشفّر', 'RAR5 or encrypted RAR')),
      content: Text(
        tr(
          'المحرك المدمج يدعم فك ضغط ملفات ZIP (مع كلمة مرور AES-256)، و7Z (مع كلمة مرور)، وTAR / GZ / BZ2 / XZ، وRAR4.\n\nهذا الملف بصيغة RAR5 الحديثة أو مشفّر — يمكنك فتحه فوراً بتطبيق خارجي (مثل RAR / ZArchiver) أو مشاركته.',
          'The built-in engine supports ZIP (AES-256), 7Z, TAR/GZ/BZ2/XZ, and RAR4.\n\nThis archive uses RAR5 or RAR encryption. You can open it with an external app like RAR / ZArchiver.',
        ),
        textAlign: TextAlign.center,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
        FilledButton.icon(
          icon: const Icon(Icons.apps_rounded),
          label: Text(tr('فتح بتطبيق خارجي', 'Open with...')),
          onPressed: () {
            Navigator.pop(dc);
            openWithExternal(context, archivePath);
          },
        ),
      ],
    ),
  );
}

Future<Map<String, dynamic>?> _runExtractWithProgress(
  BuildContext context, {
  required String archivePath,
  required String destDir,
  String? password,
  List<String>? selectedEntries,
  String conflictPolicy = 'rename',
  bool avoidDoubleFolder = true,
}) async {
  final progressNotifier = ValueNotifier<Map<String, dynamic>>({
    'done': 0,
    'total': 1,
    'entry': p.basename(archivePath),
  });
  var cancelled = false;
  var dialogOpen = true;

  _arcCh.setMethodCallHandler((call) async {
    if (call.method == 'onProgress' && call.arguments is Map) {
      final m = call.arguments as Map;
      progressNotifier.value = {
        'done': (m['done'] as num?)?.toInt() ?? 0,
        'total': ((m['total'] as num?)?.toInt() ?? 1).clamp(1, 9999999).toInt(),
        'entry': '${m['currentEntry'] ?? ''}',
      };
    }
  });

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dc) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(tr('جاري فك الضغط...', 'Extracting...')),
        content: ValueListenableBuilder<Map<String, dynamic>>(
          valueListenable: progressNotifier,
          builder: (_, st, _) {
            final done = st['done'] as int;
            final total = st['total'] as int;
            final frac = total > 0 ? (done / total).clamp(0.0, 1.0).toDouble() : null;
            final entry = '${st['entry'] ?? ''}';
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LinearProgressIndicator(value: frac),
              const SizedBox(height: 10),
              Text('$done / $total', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              if (entry.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(entry, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
              ],
            ]);
          },
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              _arcCh.invokeMethod('cancelArchiveJob');
            },
            child: Text(t('cancel'), style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    ),
  ).whenComplete(() => dialogOpen = false);

  try {
    final res = await _arcCh.invokeMethod<Map>('extractArchive', {
      'path': archivePath,
      'destDir': destDir,
      if (password != null && password.isNotEmpty) 'password': password,
      if (selectedEntries != null && selectedEntries.isNotEmpty) 'selectedEntries': selectedEntries,
      'conflictPolicy': conflictPolicy,
      'avoidDoubleFolder': avoidDoubleFolder,
    });
    if (dialogOpen && context.mounted) Navigator.of(context, rootNavigator: true).pop();
    _arcCh.setMethodCallHandler(null);
    progressNotifier.dispose();
    if (res == null) return null;
    return {
      'destDir': '${res['destDir'] ?? destDir}',
      'extractedCount': (res['extractedCount'] as num?)?.toInt() ?? 0,
      'skippedCount': (res['skippedCount'] as num?)?.toInt() ?? 0,
    };
  } on PlatformException catch (e) {
    if (dialogOpen && context.mounted) Navigator.of(context, rootNavigator: true).pop();
    _arcCh.setMethodCallHandler(null);
    progressNotifier.dispose();
    if (cancelled || e.code == 'CANCELLED') {
      if (context.mounted) notifyCmd(context, tr('تم إلغاء فك الضغط', 'Extraction cancelled'), icon: Icons.cancel_outlined);
      return null;
    }
    if (e.code == 'WRONG_PASSWORD') rethrow;
    if (e.code == 'RAR5_OR_ENCRYPTED') {
      if (context.mounted) await _showRar5Dialog(context, archivePath);
      return null;
    }
    if (context.mounted) {
      notifyCmd(context, tr('فشل فك الضغط: ${e.message}', 'Extraction failed: ${e.message}'), icon: Icons.error_outline);
    }
    return null;
  } catch (e) {
    if (dialogOpen && context.mounted) Navigator.of(context, rootNavigator: true).pop();
    _arcCh.setMethodCallHandler(null);
    progressNotifier.dispose();
    if (context.mounted) notifyCmd(context, '$e', icon: Icons.error_outline);
    return null;
  }
}

Future<String?> _performExtractFlow(
  BuildContext context, {
  required String archivePath,
  required String destDir,
  String? password,
  List<String>? selectedEntries,
  String conflictPolicy = 'rename',
  bool avoidDoubleFolder = true,
  bool openWhenDone = true,
}) async {
  var pw = password;
  var retried = false;
  while (true) {
    try {
      final res = await _runExtractWithProgress(
        context,
        archivePath: archivePath,
        destDir: destDir,
        password: pw,
        selectedEntries: selectedEntries,
        conflictPolicy: conflictPolicy,
        avoidDoubleFolder: avoidDoubleFolder,
      );
      if (res == null) return null;
      final outDir = res['destDir'] as String;
      final count = res['extractedCount'] as int;
      await upsertPathsInIndex([outDir]);
      bumpFileManager(targetDir: p.dirname(outDir));
      if (context.mounted) {
        if (openWhenDone && AppState.archiveOpenFolderAfterExtract.value) {
          clearCategoryFilters();
          curDir.value = outDir;
          tabIdx.value = 1;
          notifyCmd(context, tr('تم فك $count ملف إلى: ${p.basename(outDir)}', 'Extracted $count file(s)'), icon: Icons.folder_open_rounded);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(tr('تم فك $count ملف إلى "${p.basename(outDir)}"', 'Extracted $count file(s) to "${p.basename(outDir)}"')),
              action: SnackBarAction(
                label: tr('فتح المجلد', 'Open'),
                onPressed: () {
                  clearCategoryFilters();
                  curDir.value = outDir;
                  tabIdx.value = 1;
                },
              ),
            ),
          );
        }
      }
      return outDir;
    } on PlatformException catch (e) {
      if (e.code == 'WRONG_PASSWORD' && context.mounted) {
        final entered = await _askArchivePassword(context, retry: retried);
        if (entered == null) return null;
        pw = entered;
        retried = true;
        continue;
      }
      return null;
    }
  }
}

/// One-tap extraction into a brand new folder `<ArchiveName>/` beside the archive.
Future<String?> extractArchiveToNewFolder(
  BuildContext context,
  String archivePath, {
  String? password,
  List<String>? selectedEntries,
  bool openWhenDone = true,
}) async {
  final dest = uniqueArchiveDirPath(p.dirname(archivePath), archiveStemName(archivePath));
  return _performExtractFlow(
    context,
    archivePath: archivePath,
    destDir: dest,
    password: password,
    selectedEntries: selectedEntries,
    conflictPolicy: 'rename',
    avoidDoubleFolder: AppState.archiveAvoidDoubleFolder.value,
    openWhenDone: openWhenDone,
  );
}

/// Smart extraction directly into the archive's parent folder.
Future<String?> extractArchiveHereSmart(
  BuildContext context,
  String archivePath, {
  String? password,
  List<String>? selectedEntries,
}) async {
  return _performExtractFlow(
    context,
    archivePath: archivePath,
    destDir: p.dirname(archivePath),
    password: password,
    selectedEntries: selectedEntries,
    conflictPolicy: 'rename',
    avoidDoubleFolder: false,
    openWhenDone: false,
  );
}

/// Dispatches based on `AppState.archiveDefaultExtractMode`.
Future<String?> runDefaultArchiveExtract(BuildContext context, String archivePath) {
  return switch (AppState.archiveDefaultExtractMode.value) {
    1 => extractArchiveCustomDialog(context, archivePath),
    2 => extractArchiveHereSmart(context, archivePath),
    _ => extractArchiveToNewFolder(context, archivePath),
  };
}

/// Rich extraction options dialog: new folder / here / custom folder + conflict policy + password.
Future<String?> extractArchiveCustomDialog(
  BuildContext context,
  String archivePath, {
  List<String>? selectedEntries,
  String? knownPassword,
}) async {
  var mode = 0; // 0=new folder, 1=here, 2=custom
  var conflict = 'rename'; // rename | overwrite | skip
  var avoidDouble = AppState.archiveAvoidDoubleFolder.value;
  var openAfter = AppState.archiveOpenFolderAfterExtract.value;
  final folderCtrl = TextEditingController(text: archiveStemName(archivePath));
  final pwCtrl = TextEditingController(text: knownPassword ?? '');

  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (_, setS) => AlertDialog(
        title: Text(tr('خيارات فك الضغط', 'Extract options')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            RadioGroup<int>(
              groupValue: mode,
              onChanged: (v) => setS(() => mode = v ?? 0),
              child: Column(children: [
                RadioListTile<int>(
                  value: 0,
                  dense: true,
                  title: Text(tr('مجلد جديد باسم الأرشيف', 'New folder named after archive')),
                ),
                RadioListTile<int>(
                  value: 1,
                  dense: true,
                  title: Text(tr('فك هنا في نفس المجلد', 'Extract here')),
                ),
                RadioListTile<int>(
                  value: 2,
                  dense: true,
                  title: Text(tr('اختيار مجلد آخر...', 'Choose destination folder...')),
                ),
              ]),
            ),
            if (mode == 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  controller: folderCtrl,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: tr('اسم المجلد الجديد', 'New folder name'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Text(tr('عند وجود ملف بنفس الاسم:', 'When file exists:'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final item in [
                ('rename', tr('إعادة تسمية', 'Auto-rename')),
                ('overwrite', tr('استبدال', 'Overwrite')),
                ('skip', tr('تخطي', 'Skip')),
              ])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(item.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: conflict == item.$1,
                  onSelected: (_) => setS(() => conflict = item.$1),
                ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: pwCtrl,
              obscureText: true,
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('كلمة المرور (إن وجدت)', 'Password (optional)'),
                border: const OutlineInputBorder(),
              ),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('تجنب إنشاء مجلد مزدوج', 'Avoid double folder'), style: const TextStyle(fontSize: 12.5)),
              value: avoidDouble,
              onChanged: (v) => setS(() => avoidDouble = v),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('فتح المجلد بعد الانتهاء', 'Open folder after extract'), style: const TextStyle(fontSize: 12.5)),
              value: openAfter,
              onChanged: (v) => setS(() => openAfter = v),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.unarchive_rounded),
            label: Text(tr('فك الضغط الآن', 'Extract')),
            onPressed: () => Navigator.pop(dc, true),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;

  String destDir;
  if (mode == 0) {
    destDir = uniqueArchiveDirPath(p.dirname(archivePath), folderCtrl.text);
  } else if (mode == 1) {
    destDir = p.dirname(archivePath);
  } else {
    final chosen = await pickSaveLocationDialog(
      context,
      initialFileName: folderCtrl.text.trim().isEmpty ? archiveStemName(archivePath) : folderCtrl.text.trim(),
      title: tr('اختر مجلد فك الضغط', 'Choose extraction destination'),
    );
    if (chosen == null || !context.mounted) return null;
    destDir = p.join(chosen.dir, archiveStemName(archivePath));
    if (Directory(destDir).existsSync()) {
      destDir = uniqueArchiveDirPath(chosen.dir, archiveStemName(archivePath));
    }
  }
  return _performExtractFlow(
    context,
    archivePath: archivePath,
    destDir: destDir,
    password: pwCtrl.text.trim().isEmpty ? null : pwCtrl.text.trim(),
    selectedEntries: selectedEntries,
    conflictPolicy: conflict,
    avoidDoubleFolder: mode == 0 ? avoidDouble : false,
    openWhenDone: openAfter && mode != 1,
  );
}

Future<void> testArchiveIntegrityDialog(
  BuildContext context,
  String archivePath, {
  String? knownPassword,
}) async {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(children: [
        const CircularProgressIndicator(),
        const SizedBox(width: 16),
        Expanded(child: Text(tr('جاري فحص سلامة الأرشيف...', 'Testing archive integrity...'))),
      ]),
    ),
  );
  try {
    final res = await _arcCh.invokeMethod<Map>('testArchive', {
      'path': archivePath,
      if (knownPassword != null && knownPassword.isNotEmpty) 'password': knownPassword,
    });
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    final ok = res?['ok'] == true;
    final tested = (res?['testedCount'] as num?)?.toInt() ?? 0;
    final failed = '${res?['failedEntry'] ?? ''}';
    final err = '${res?['error'] ?? ''}';
    showDialog<void>(
      context: context,
      builder: (dc) => AlertDialog(
        icon: Icon(ok ? Icons.verified_rounded : Icons.error_outline_rounded, color: ok ? Colors.green : Colors.red, size: 40),
        title: Text(ok ? tr('الأرشيف سليم ✓', 'Archive OK ✓') : tr('يوجد ملف تالف', 'Corrupted archive')),
        content: Text(
          ok
              ? tr('تم فحص $tested ملف بنجاح بدون أي أخطاء.', 'Verified $tested file(s) with no errors.')
              : tr('فشل فحص الملف: $failed\n$err', 'Failed on: $failed\n$err'),
          textAlign: TextAlign.center,
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(dc), child: Text(t('ok')))],
      ),
    );
  } on PlatformException catch (e) {
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (e.code == 'RAR5_OR_ENCRYPTED') {
      await _showRar5Dialog(context, archivePath);
    } else if (e.code == 'WRONG_PASSWORD') {
      final pw = await _askArchivePassword(context);
      if (pw != null && context.mounted) {
        await testArchiveIntegrityDialog(context, archivePath, knownPassword: pw);
      }
    } else {
      notifyCmd(context, '${e.message}', icon: Icons.error_outline);
    }
  }
}

/// Advanced compression dialog creating ZIP (optional AES-256 password), 7Z, or TAR.GZ.
Future<String?> showCreateArchiveDialog(
  BuildContext context,
  List<String> sourcePaths, {
  String? initialDir,
}) async {
  if (sourcePaths.isEmpty) return null;
  final parent = initialDir ?? p.dirname(sourcePaths.first);
  final defaultBase = sourcePaths.length == 1
      ? p.basenameWithoutExtension(sourcePaths.first)
      : 'Archive_${DateTime.now().millisecondsSinceEpoch}';
  final nameCtrl = TextEditingController(text: defaultBase);
  final pwCtrl = TextEditingController();
  var fmt = 'zip';
  var level = 1;

  final ok = await showDialog<bool>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (_, setS) => AlertDialog(
        title: Text(tr('ضغط متقدم (${sourcePaths.length})', 'Create archive')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('اسم الملف المضغوط', 'Archive name'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Text(tr('الصيغة:', 'Format:'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final f in [('zip', 'ZIP (AES-256)'), ('7z', '7Z'), ('tar.gz', 'TAR.GZ')])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(f.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: fmt == f.$1,
                  onSelected: (_) => setS(() => fmt = f.$1),
                ),
            ]),
            const SizedBox(height: 8),
            Text(tr('مستوى الضغط:', 'Compression level:'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              for (final l in [(0, tr('سريع', 'Fast')), (1, tr('متوازن', 'Normal')), (2, tr('أقصى ضغط', 'Max'))])
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(l.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: level == l.$1,
                  onSelected: (_) => setS(() => level = l.$1),
                ),
            ]),
            if (fmt == 'zip') ...[
              const SizedBox(height: 10),
              TextField(
                controller: pwCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: tr('كلمة مرور اختيارية (AES-256)', 'Optional password (AES-256)'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton.icon(
            icon: const Icon(Icons.folder_zip_rounded),
            label: Text(tr('ضغط الآن', 'Compress')),
            onPressed: () => Navigator.pop(dc, true),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;

  final stem = nameCtrl.text.trim().isEmpty ? defaultBase : nameCtrl.text.trim();
  var outPath = p.join(parent, '$stem.$fmt');
  var idx = 1;
  while (File(outPath).existsSync()) {
    outPath = p.join(parent, '$stem ($idx).$fmt');
    idx++;
  }

  final progress = ValueNotifier<String>(tr('جاري التحضير...', 'Preparing...'));
  _arcCh.setMethodCallHandler((call) async {
    if (call.method == 'onProgress' && call.arguments is Map) {
      final m = call.arguments as Map;
      progress.value = '${m['done']}/${m['total']} — ${m['currentEntry']}';
    }
  });
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: Text(tr('جاري ضغط الملفات...', 'Compressing...')),
      content: ValueListenableBuilder<String>(
        valueListenable: progress,
        builder: (_, txt, _) => Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 14),
          Expanded(child: Text(txt, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
      ),
    ),
  );
  try {
    final created = await _arcCh.invokeMethod<String>('createArchive', {
      'sourcePaths': sourcePaths,
      'outPath': outPath,
      'format': fmt,
      if (fmt == 'zip' && pwCtrl.text.isNotEmpty) 'password': pwCtrl.text,
      'compressionLevel': level,
    });
    _arcCh.setMethodCallHandler(null);
    progress.dispose();
    if (!context.mounted) return created;
    Navigator.of(context, rootNavigator: true).pop();
    if (created != null) {
      await upsertPathsInIndex([created]);
      bumpFileManager(targetDir: p.dirname(created));
      notifyCmd(context, tr('تم إنشاء الأرشيف: ${p.basename(created)}', 'Archive created'), icon: Icons.folder_zip_rounded);
    }
    return created;
  } catch (e) {
    _arcCh.setMethodCallHandler(null);
    progress.dispose();
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      notifyCmd(context, tr('فشل الضغط: $e', 'Compression failed: $e'), icon: Icons.error_outline);
    }
    return null;
  }
}

/// Full-featured native archive viewer with folder-tree breadcrumbs, search, multi-select,
/// integrity test, password unlock, and 1-tap Extract to New Folder.
class ProArchiveViewerScreen extends StatefulWidget {
  final FInfo file;
  const ProArchiveViewerScreen(this.file, {super.key});

  @override
  State<ProArchiveViewerScreen> createState() => _ProArchiveViewerScreenState();
}

class _ProArchiveViewerScreenState extends State<ProArchiveViewerScreen> {
  late FInfo _curFile = widget.file;
  ArchiveInspectResult? _info;
  bool _loading = true;
  bool _rar5Blocked = false;
  String? _error;
  String? _password;
  String _folderPrefix = '';
  bool _flatMode = false;
  bool _searching = false;
  String _query = '';
  int _sortMode = 0; // 0=name, 1=size, 2=ratio
  final _searchCtrl = TextEditingController();
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({String? password}) async {
    setState(() {
      _loading = true;
      _error = null;
      _rar5Blocked = false;
    });
    try {
      final res = await inspectArchiveNative(_curFile.path, password: password ?? _password);
      if (res.needsPassword && mounted) {
        final entered = await _askArchivePassword(context);
        if (entered != null) {
          _password = entered;
          await _load(password: entered);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _info = res;
        _loading = false;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (e.code == 'RAR5_OR_ENCRYPTED') {
          _rar5Blocked = true;
        } else {
          _error = e.message ?? e.code;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _openEntry(ArchiveEntryInfo e) async {
    try {
      final outPath = await _arcCh.invokeMethod<String>('extractSingleToTemp', {
        'path': _curFile.path,
        'entryPath': e.path,
        if (_password != null && _password!.isNotEmpty) 'password': _password,
      });
      if (outPath != null && outPath.isNotEmpty && mounted) {
        openFile(context, infoOf(outPath));
      }
    } on PlatformException catch (err) {
      if (err.code == 'WRONG_PASSWORD' && mounted) {
        final pw = await _askArchivePassword(context, retry: true);
        if (pw != null) {
          _password = pw;
          await _openEntry(e);
        }
      } else if (err.code == 'RAR5_OR_ENCRYPTED' && mounted) {
        await _showRar5Dialog(context, _curFile.path);
      } else if (mounted) {
        notifyCmd(context, '${err.message}', icon: Icons.error_outline);
      }
    }
  }

  List<_DisplayArcItem> _buildVisibleItems() {
    final all = _info?.entries ?? const <ArchiveEntryInfo>[];
    final q = _query.trim().toLowerCase();
    final out = <_DisplayArcItem>[];

    if (_flatMode || q.isNotEmpty) {
      for (final e in all) {
        if (e.isDir) continue;
        if (q.isNotEmpty && !e.name.toLowerCase().contains(q) && !e.path.toLowerCase().contains(q)) {
          continue;
        }
        out.add(_DisplayArcItem(
          fullPath: e.path,
          name: _flatMode && q.isEmpty ? e.path : e.name,
          isDir: false,
          size: e.size,
          ratio: e.ratio,
          entry: e,
        ));
      }
    } else {
      final pfx = _folderPrefix.isEmpty ? '' : '$_folderPrefix/';
      final seenDirs = <String>{};
      for (final e in all) {
        if (pfx.isNotEmpty && !e.path.startsWith(pfx)) continue;
        final rest = pfx.isEmpty ? e.path : e.path.substring(pfx.length);
        if (rest.isEmpty) continue;
        final slash = rest.indexOf('/');
        if (slash > 0) {
          final dirName = rest.substring(0, slash);
          final dirFull = '$pfx$dirName';
          if (seenDirs.add(dirFull)) {
            out.add(_DisplayArcItem(fullPath: dirFull, name: dirName, isDir: true, size: 0, ratio: 0));
          }
        } else if (e.isDir) {
          final dirFull = '$pfx$rest';
          if (seenDirs.add(dirFull)) {
            out.add(_DisplayArcItem(fullPath: dirFull, name: rest, isDir: true, size: 0, ratio: 0));
          }
        } else {
          out.add(_DisplayArcItem(fullPath: e.path, name: rest, isDir: false, size: e.size, ratio: e.ratio, entry: e));
        }
      }
    }

    out.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return switch (_sortMode) {
        1 => b.size.compareTo(a.size),
        2 => b.ratio.compareTo(a.ratio),
        _ => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      };
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = _buildVisibleItems();
    final info = _info;
    final savedPct = (info != null && info.totalUnpackedBytes > 0 && info.compressedBytes < info.totalUnpackedBytes)
        ? ((1.0 - info.compressedBytes / info.totalUnpackedBytes) * 100.0).round()
        : 0;
    final segs = _folderPrefix.isEmpty ? const <String>[] : _folderPrefix.split('/');

    return PopScope(
      canPop: _folderPrefix.isEmpty || _flatMode,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final parts = _folderPrefix.split('/');
        parts.removeLast();
        setState(() => _folderPrefix = parts.join('/'));
      },
      child: Scaffold(
        appBar: AppBar(
          title: _searching
              ? TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                  onChanged: (v) => setState(() => _query = v),
                )
              : Text(_curFile.name, overflow: TextOverflow.ellipsis),
          actions: [
            if (!_rar5Blocked && info != null) ...[
              IconButton(
                icon: Icon(_searching ? Icons.close : Icons.search),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) {
                    _query = '';
                    _searchCtrl.clear();
                  }
                }),
              ),
              IconButton(
                tooltip: _flatMode ? tr('عرض كمجلدات', 'Tree view') : tr('عرض كل الملفات', 'Flat view'),
                icon: Icon(_flatMode ? Icons.account_tree_outlined : Icons.view_list_rounded),
                onPressed: () => setState(() => _flatMode = !_flatMode),
              ),
              PopupMenuButton<int>(
                tooltip: tr('ترتيب', 'Sort'),
                icon: const Icon(Icons.sort),
                onSelected: (v) => setState(() => _sortMode = v),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 0, child: Text(t('name'))),
                  PopupMenuItem(value: 1, child: Text(t('size'))),
                  PopupMenuItem(value: 2, child: Text(tr('نسبة الضغط', 'Compression ratio'))),
                ],
              ),
            ],
            ViewerQuickSaveButton(
              filePath: _curFile.path,
              onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
            ),
            ViewerEssentialsPopupMenu(
              filePath: _curFile.path,
              onSavedCopy: (newPath) => setState(() => _curFile = infoOf(newPath)),
              onRenamed: (newPath) => setState(() => _curFile = infoOf(newPath)),
            ),
          ],
        ),
        body: Column(children: [
          IncomingExternalFileBanner(
            filePath: _curFile.path,
            onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
          ),
          // Action strip: 1-tap Extract to New Folder + Extract Here + Custom + Test
          if (!_rar5Blocked && !_loading && info != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color: cs.surfaceContainerLow,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.create_new_folder_rounded, size: 17),
                    label: Text(
                      _selected.isNotEmpty
                          ? tr('فك المحدد (${_selected.length}) لمجلد جديد', 'Extract selected')
                          : tr('فك إلى مجلد جديد', 'Extract to folder'),
                    ),
                    onPressed: () async {
                      final out = await extractArchiveToNewFolder(
                        context,
                        _curFile.path,
                        password: _password,
                        selectedEntries: _selected.isEmpty ? null : _selected.toList(),
                      );
                      if (out != null && AppState.archiveOpenFolderAfterExtract.value && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.unarchive_outlined, size: 17),
                    label: Text(tr('فك هنا', 'Here')),
                    onPressed: () => extractArchiveHereSmart(
                      context,
                      _curFile.path,
                      password: _password,
                      selectedEntries: _selected.isEmpty ? null : _selected.toList(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.drive_file_move_outlined, size: 17),
                    label: Text(tr('فك إلى...', 'Extract to...')),
                    onPressed: () => extractArchiveCustomDialog(
                      context,
                      _curFile.path,
                      selectedEntries: _selected.isEmpty ? null : _selected.toList(),
                      knownPassword: _password,
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.verified_outlined, size: 17),
                    label: Text(tr('فحص', 'Test')),
                    onPressed: () => testArchiveIntegrityDialog(context, _curFile.path, knownPassword: _password),
                  ),
                  if (info.encrypted) ...[
                    const SizedBox(width: 6),
                    ActionChip(
                      avatar: const Icon(Icons.lock_open, size: 15),
                      label: Text(tr('كلمة مرور', 'Password'), style: const TextStyle(fontSize: 11.5)),
                      onPressed: () async {
                        final pw = await _askArchivePassword(context);
                        if (pw != null) {
                          _password = pw;
                          _load(password: pw);
                        }
                      },
                    ),
                  ],
                ]),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              child: Text(
                '${info.format.toUpperCase()} • ${info.totalFiles} ${tr('ملف', 'files')} • '
                '${tr('المضغوط', 'Packed')}: ${fmtSize(info.compressedBytes)} • '
                '${tr('المفكوك', 'Unpacked')}: ${fmtSize(info.totalUnpackedBytes)}'
                '${savedPct > 0 ? ' • ${tr('توفير', 'Saved')} $savedPct%' : ''}',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ),
            if (!_flatMode && segs.isNotEmpty)
              Container(
                height: 36,
                width: double.infinity,
                color: cs.surfaceContainerLow,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: [
                    Center(
                      child: InkWell(
                        onTap: () => setState(() => _folderPrefix = ''),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          child: Text(tr('الجذر', 'Root'), style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                    for (var i = 0; i < segs.length; i++) ...[
                      const Icon(Icons.chevron_left, size: 15),
                      Center(
                        child: InkWell(
                          onTap: () => setState(() => _folderPrefix = segs.take(i + 1).join('/')),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: Text(
                              segs[i],
                              style: TextStyle(
                                fontSize: 12,
                                color: i == segs.length - 1 ? cs.primary : cs.onSurfaceVariant,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rar5Blocked
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.folder_zip, size: 64, color: Colors.brown),
                            const SizedBox(height: 12),
                            Text(
                              tr(
                                'هذا الأرشيف بصيغة RAR5 الحديثة أو مشفّر.\nيمكنك فتحه بتطبيق خارجي أو حفظه في أي مكان.',
                                'This archive uses RAR5 or RAR encryption.\nOpen it with an external app or save it anywhere.',
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 14),
                            Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                              FilledButton.icon(
                                icon: const Icon(Icons.apps_rounded),
                                label: Text(tr('فتح بتطبيق آخر', 'Open with...')),
                                onPressed: () => openWithExternal(context, _curFile.path),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.save_alt_rounded),
                                label: Text(tr('حفظ في...', 'Save to...')),
                                onPressed: () => saveFileAnywhereDialog(context, sourcePath: _curFile.path),
                              ),
                            ]),
                          ]),
                        ),
                      )
                    : _error != null
                        ? Center(child: Text(_error!, textAlign: TextAlign.center))
                        : items.isEmpty
                            ? Center(child: Text(t('empty')))
                            : AppScrollbar(
                                storageKey: 'arc:${_curFile.path}:$_folderPrefix',
                                builder: (_, sc) => ListView.builder(
                                  controller: sc,
                                  itemCount: items.length,
                                  itemBuilder: (_, i) {
                                    final it = items[i];
                                    final sel = _selected.contains(it.fullPath);
                                    final ft = it.isDir ? FType.other : typeOf(it.name);
                                    return ListTile(
                                      leading: it.isDir
                                          ? const FolderThumbnail(size: 38, radius: 9)
                                          : Icon(iconOf(ft), color: colorOf(ft)),
                                      title: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                      subtitle: it.isDir
                                          ? Text(tr('مجلد', 'Folder'), style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant))
                                          : Text(
                                              '${fmtSize(it.size)}${it.ratio >= 1 ? ' • -${it.ratio.round()}%' : ''}',
                                              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                                            ),
                                      trailing: Checkbox(
                                        value: sel,
                                        onChanged: (_) => setState(() {
                                          if (!_selected.remove(it.fullPath)) _selected.add(it.fullPath);
                                        }),
                                      ),
                                      onTap: () {
                                        if (it.isDir) {
                                          setState(() => _folderPrefix = it.fullPath);
                                        } else if (it.entry != null) {
                                          _openEntry(it.entry!);
                                        }
                                      },
                                    );
                                  },
                                ),
                              ),
          ),
        ]),
      ),
    );
  }
}

class _DisplayArcItem {
  final String fullPath;
  final String name;
  final bool isDir;
  final int size;
  final double ratio;
  final ArchiveEntryInfo? entry;

  const _DisplayArcItem({
    required this.fullPath,
    required this.name,
    required this.isDir,
    required this.size,
    required this.ratio,
    this.entry,
  });
}
