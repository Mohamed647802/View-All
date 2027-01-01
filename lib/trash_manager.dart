import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'core.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'viewers.dart';

class TrashItem {
  final String id;
  final String originalPath;
  final String trashPath;
  final String name;
  final bool isDir;
  final int size;
  final int deletedAtMs;

  const TrashItem({
    required this.id,
    required this.originalPath,
    required this.trashPath,
    required this.name,
    required this.isDir,
    required this.size,
    required this.deletedAtMs,
  });

  DateTime get deletedAt => DateTime.fromMillisecondsSinceEpoch(deletedAtMs);

  int daysLeft(int retentionDays) {
    if (retentionDays <= 0) return -1;
    final elapsed = DateTime.now().difference(deletedAt).inDays;
    return (retentionDays - elapsed).clamp(0, retentionDays);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'originalPath': originalPath,
        'trashPath': trashPath,
        'name': name,
        'isDir': isDir,
        'size': size,
        'deletedAtMs': deletedAtMs,
      };

  static TrashItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}';
    final orig = '${raw['originalPath'] ?? ''}';
    final tp = '${raw['trashPath'] ?? ''}';
    final nm = '${raw['name'] ?? ''}';
    if (id.isEmpty || orig.isEmpty || tp.isEmpty) return null;
    return TrashItem(
      id: id,
      originalPath: orig,
      trashPath: tp,
      name: nm.isNotEmpty ? nm : p.basename(orig),
      isDir: raw['isDir'] == true,
      size: (raw['size'] as num?)?.toInt() ?? 0,
      deletedAtMs: (raw['deletedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class TrashManager {
  TrashManager._();
  static final TrashManager instance = TrashManager._();

  final items = ValueNotifier<List<TrashItem>>([]);
  final trashRev = ValueNotifier<int>(0);
  bool _initialized = false;

  int get totalBytes => items.value.fold<int>(0, (acc, e) => acc + e.size);

  static bool isInTrashPath(String path) {
    final low = path.replaceAll('\\', '/').toLowerCase();
    return low.contains('/.recentlydeleted/') ||
        low.contains('/.viewalltrash/') ||
        low.endsWith('/.recentlydeleted') ||
        low.endsWith('/.viewalltrash');
  }

  Future<File> _manifestFile() async {
    final sup = await getApplicationSupportDirectory();
    return File(p.join(sup.path, 'va_trash_manifest.json'));
  }

  Future<void> _saveManifest(List<TrashItem> list) async {
    final f = await _manifestFile();
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(list.map((e) => e.toJson()).toList()), flush: true);
    await tmp.rename(f.path);
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await reload(purgeExpired: true);
  }

  Future<void> reload({bool purgeExpired = false}) async {
    try {
      final f = await _manifestFile();
      if (!await f.exists()) {
        items.value = [];
        return;
      }
      final raw = jsonDecode(await f.readAsString());
      final loaded = <TrashItem>[];
      if (raw is List) {
        for (final entry in raw) {
          final it = TrashItem.fromJson(entry);
          if (it != null) loaded.add(it);
        }
      }
      final retention = AppState.trashRetentionDays.value;
      final now = DateTime.now();
      final kept = <TrashItem>[];
      var changed = false;
      for (final it in loaded) {
        final exists = it.isDir
            ? Directory(it.trashPath).existsSync()
            : File(it.trashPath).existsSync();
        if (!exists) {
          changed = true;
          continue;
        }
        if (purgeExpired && retention > 0) {
          final ageDays = now.difference(it.deletedAt).inDays;
          if (ageDays >= retention) {
            await _deleteOnDisk(it.trashPath, it.isDir);
            changed = true;
            continue;
          }
        }
        kept.add(it);
      }
      kept.sort((a, b) => b.deletedAtMs.compareTo(a.deletedAtMs));
      if (changed) {
        await _saveManifest(kept);
      }
      items.value = kept;
      trashRev.value++;
    } catch (_) {
      items.value = [];
    }
  }

  Future<Directory> _ensureTrashDirFor(String srcPath) async {
    final vol = volumeForPath(srcPath);
    final preferred = vol.isPrimary
        ? p.join(await outDirPath(), '.RecentlyDeleted')
        : p.join(vol.path, '.ViewAllTrash');
    try {
      final dir = Directory(preferred);
      if (!await dir.exists()) await dir.create(recursive: true);
      final nomedia = File(p.join(dir.path, '.nomedia'));
      if (!await nomedia.exists()) {
        await nomedia.writeAsString('', flush: true);
      }
      return dir;
    } catch (_) {
      final fallback = Directory(p.join(await outDirPath(), '.RecentlyDeleted'));
      if (!await fallback.exists()) await fallback.create(recursive: true);
      final nomedia = File(p.join(fallback.path, '.nomedia'));
      if (!await nomedia.exists()) {
        await nomedia.writeAsString('', flush: true).catchError((_) => nomedia);
      }
      return fallback;
    }
  }

  int _measureEntityBytes(String path, bool isDir) {
    if (!isDir) {
      try {
        return File(path).lengthSync();
      } catch (_) {
        return 0;
      }
    }
    var sum = 0;
    void walk(Directory d) {
      try {
        for (final e in d.listSync(followLinks: false)) {
          if (e is Directory) {
            walk(e);
          } else if (e is File) {
            try {
              sum += e.lengthSync();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }

    walk(Directory(path));
    return sum;
  }

  Future<void> _copyDir(Directory src, Directory dst) async {
    await dst.create(recursive: true);
    await for (final e in src.list(followLinks: false)) {
      final next = p.join(dst.path, p.basename(e.path));
      if (e is Directory) {
        await _copyDir(e, Directory(next));
      } else if (e is File) {
        await streamCopyFile(e.path, next);
      }
    }
  }

  Future<void> _deleteOnDisk(String path, bool isDir) async {
    try {
      if (isDir) {
        final d = Directory(path);
        if (await d.exists()) await d.delete(recursive: true);
      } else {
        final f = File(path);
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
  }

  Future<void> _moveEntity(String src, String dst, bool isDir) async {
    await Directory(p.dirname(dst)).create(recursive: true);
    try {
      if (isDir) {
        await Directory(src).rename(dst);
      } else {
        await File(src).rename(dst);
      }
    } catch (_) {
      if (isDir) {
        await _copyDir(Directory(src), Directory(dst));
        await Directory(src).delete(recursive: true);
      } else {
        await streamCopyFile(src, dst);
        await File(src).delete();
      }
    }
  }

  Future<List<TrashItem>> moveToTrash(
    List<String> paths, {
    void Function(String)? onStatus,
  }) async {
    await init();
    final added = <TrashItem>[];
    final current = [...items.value];
    for (var i = 0; i < paths.length; i++) {
      final src = paths[i];
      onStatus?.call('${i + 1}/${paths.length}');
      final ty = FileSystemEntity.typeSync(src, followLinks: false);
      if (ty == FileSystemEntityType.notFound) continue;
      final isDir = ty == FileSystemEntityType.directory;
      final name = p.basename(src);
      final sz = _measureEntityBytes(src, isDir);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final id = '${nowMs}_${i}_${src.hashCode.abs()}';
      try {
        final tDir = await _ensureTrashDirFor(src);
        final safeName = name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
        final dst = p.join(tDir.path, '${id}_$safeName');
        await _moveEntity(src, dst, isDir);
        invalidateThumbCache(src);
        final item = TrashItem(
          id: id,
          originalPath: src,
          trashPath: dst,
          name: name,
          isDir: isDir,
          size: sz,
          deletedAtMs: nowMs,
        );
        added.add(item);
        current.insert(0, item);
      } catch (_) {}
    }
    if (added.isNotEmpty) {
      await _saveManifest(current);
      items.value = current;
      trashRev.value++;
    }
    return added;
  }

  Future<String> _uniqueRestorePath(String originalPath, bool isDir) async {
    if (!File(originalPath).existsSync() && !Directory(originalPath).existsSync()) {
      return originalPath;
    }
    final dir = p.dirname(originalPath);
    final base = isDir ? p.basename(originalPath) : p.basenameWithoutExtension(originalPath);
    final ext = isDir ? '' : p.extension(originalPath);
    var n = 1;
    var cand = p.join(dir, '$base ($n)$ext');
    while (File(cand).existsSync() || Directory(cand).existsSync()) {
      n++;
      cand = p.join(dir, '$base ($n)$ext');
    }
    return cand;
  }

  Future<List<String>> restoreItems(
    List<String> ids, {
    void Function(String)? onStatus,
  }) async {
    await init();
    final idSet = ids.toSet();
    final current = [...items.value];
    final restored = <String>[];
    final remaining = <TrashItem>[];
    var done = 0;

    for (final it in current) {
      if (!idSet.contains(it.id)) {
        remaining.add(it);
        continue;
      }
      done++;
      onStatus?.call('$done/${ids.length}');
      final exists = it.isDir
          ? Directory(it.trashPath).existsSync()
          : File(it.trashPath).existsSync();
      if (!exists) continue;
      try {
        final target = await _uniqueRestorePath(it.originalPath, it.isDir);
        await _moveEntity(it.trashPath, target, it.isDir);
        restored.add(target);
      } catch (_) {
        remaining.add(it);
      }
    }

    await _saveManifest(remaining);
    items.value = remaining;
    trashRev.value++;
    if (restored.isNotEmpty) {
      fileManagerRev.value++;
      loadIndex(silent: true);
    }
    return restored;
  }

  Future<int> deletePermanently(
    List<String> ids, {
    void Function(String)? onStatus,
  }) async {
    await init();
    final idSet = ids.toSet();
    final current = [...items.value];
    final remaining = <TrashItem>[];
    var count = 0;

    for (final it in current) {
      if (!idSet.contains(it.id)) {
        remaining.add(it);
        continue;
      }
      count++;
      onStatus?.call('$count/${ids.length}');
      await _deleteOnDisk(it.trashPath, it.isDir);
      invalidateThumbCache(it.trashPath);
    }

    await _saveManifest(remaining);
    items.value = remaining;
    trashRev.value++;
    return count;
  }

  Future<int> emptyTrash({void Function(String)? onStatus}) async {
    await init();
    final allIds = items.value.map((e) => e.id).toList();
    if (allIds.isEmpty) return 0;
    return deletePermanently(allIds, onStatus: onStatus);
  }
}

class RecentlyDeletedScreen extends StatefulWidget {
  const RecentlyDeletedScreen({super.key});

  @override
  State<RecentlyDeletedScreen> createState() => _RecentlyDeletedScreenState();
}

class _RecentlyDeletedScreenState extends State<RecentlyDeletedScreen> {
  final Set<String> _selected = {};
  bool _manualSelecting = false;
  bool get _selecting => _manualSelecting || _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    TrashManager.instance.reload(purgeExpired: true);
  }

  void _toggle(String id) {
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
      if (_selected.isEmpty) _manualSelecting = false;
    });
  }

  void _clearSel() {
    setState(() {
      _selected.clear();
      _manualSelecting = false;
    });
  }

  Future<void> _restoreIds(List<String> ids) async {
    if (ids.isEmpty) return;
    final restored = await busy<List<String>>(context, (st) async {
      st(tr('جاري استعادة الملفات...', 'Restoring items...'));
      return TrashManager.instance.restoreItems(ids, onStatus: st);
    });
    if (!mounted) return;
    _clearSel();
    if (restored != null && restored.isNotEmpty) {
      bumpFileManager();
      notifyCmd(
        context,
        tr('تمت استعادة ${restored.length} عنصر إلى مكانه الأصلي',
            'Restored ${restored.length} item(s)'),
        icon: Icons.restore_from_trash_rounded,
      );
    }
  }

  Future<void> _deletePermIds(List<String> ids) async {
    if (ids.isEmpty) return;
    final ok = await confirmCmd(
      context,
      title: ids.length == 1
          ? tr('حذف نهائي من الجهاز؟', 'Delete permanently?')
          : tr('حذف ${ids.length} عنصر نهائياً؟', 'Permanently delete ${ids.length} items?'),
      desc: tr(
        'الحذف من المحذوفة مؤخراً يحذف الملفات نهائياً من الجهاز ولا يمكن استعادتها مرة أخرى.',
        'Deleting from Recently Deleted permanently removes files and cannot be undone.',
      ),
      icon: Icons.delete_forever_rounded,
      force: true,
      danger: true,
      confirmLabel: tr('حذف نهائي', 'Delete forever'),
    );
    if (!ok || !mounted) return;
    final count = await busy<int>(context, (st) async {
      st(tr('جاري الحذف النهائي...', 'Deleting permanently...'));
      return TrashManager.instance.deletePermanently(ids, onStatus: st);
    });
    if (!mounted) return;
    _clearSel();
    if (count != null && count > 0) {
      notifyCmd(
        context,
        tr('تم الحذف النهائي لـ $count عنصر', 'Permanently deleted $count item(s)'),
        icon: Icons.delete_forever_rounded,
      );
    }
  }

  Future<void> _emptyAll() async {
    final all = TrashManager.instance.items.value;
    if (all.isEmpty) return;
    final ok = await confirmCmd(
      context,
      title: tr('إفراغ المحذوفة مؤخراً بالكامل؟', 'Empty Recently Deleted?'),
      desc: tr(
        'سيتم حذف جميع العناصر (${all.length} عنصر • ${fmtSize(TrashManager.instance.totalBytes)}) نهائياً من الجهاز ولا يمكن التراجع.',
        'All ${all.length} items (${fmtSize(TrashManager.instance.totalBytes)}) will be permanently deleted.',
      ),
      icon: Icons.delete_sweep_rounded,
      force: true,
      danger: true,
      confirmLabel: tr('إفراغ السلة', 'Empty trash'),
    );
    if (!ok || !mounted) return;
    final count = await busy<int>(context, (st) async {
      st(tr('جاري إفراغ السلة...', 'Emptying trash...'));
      return TrashManager.instance.emptyTrash(onStatus: st);
    });
    if (!mounted) return;
    _clearSel();
    if (count != null) {
      notifyCmd(
        context,
        tr('تم إفراغ المحذوفة مؤخراً ($count عنصر)', 'Emptied $count item(s)'),
        icon: Icons.check_circle,
      );
    }
  }

  void _previewItem(TrashItem it) {
    if (it.isDir) {
      notifyCmd(
        context,
        tr('هذا مجلد محذوف — يمكنك استعادته لفتحه في مكانه الأصلي',
            'Trashed folder — restore it to browse its contents'),
        icon: Icons.folder_rounded,
      );
      return;
    }
    if (!File(it.trashPath).existsSync()) return;
    openFile(context, infoOf(it.trashPath), forceViewOnly: true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        TrashManager.instance.items,
        TrashManager.instance.trashRev,
        AppState.trashRetentionDays,
        AppState.lang,
        AppState.thumbSize,
      ]),
      builder: (_, _) {
        final list = TrashManager.instance.items.value;
        final retention = AppState.trashRetentionDays.value;
        final totalBytes = TrashManager.instance.totalBytes;
        final thumbSz = AppState.thumbSize.value.clamp(46.0, 74.0);
        final rad = (thumbSz * 0.19).clamp(8.0, 14.0);
        final allSelected = list.isNotEmpty && _selected.length == list.length;

        return Scaffold(
          appBar: _selecting
              ? AppBar(
                  leading: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _clearSel,
                  ),
                  title: Text('${_selected.length} ${tr('محدد', 'selected')}'),
                  actions: [
                    TextButton.icon(
                      icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
                      label: Text(allSelected ? tr('إلغاء الكل', 'None') : tr('الكل', 'All')),
                      onPressed: () {
                        setState(() {
                          if (allSelected) {
                            _selected.clear();
                          } else {
                            _selected
                              ..clear()
                              ..addAll(list.map((e) => e.id));
                          }
                        });
                      },
                    ),
                  ],
                )
              : AppBar(
                  title: Text('${tr('المحذوفة مؤخراً', 'Recently Deleted')} (${list.length})'),
                  actions: [
                    if (list.isNotEmpty) ...[
                      IconButton(
                        tooltip: tr('تحديد متعدد', 'Multi-select'),
                        icon: const Icon(Icons.checklist_rtl_rounded),
                        onPressed: () => setState(() => _manualSelecting = true),
                      ),
                      PopupMenuButton<String>(
                        onSelected: (v) {
                          if (v == 'restore_all') {
                            _restoreIds(list.map((e) => e.id).toList());
                          } else if (v == 'empty') {
                            _emptyAll();
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'restore_all',
                            child: Row(children: [
                              const Icon(Icons.restore_from_trash_rounded, color: Colors.green, size: 19),
                              const SizedBox(width: 8),
                              Text(tr('استعادة الكل', 'Restore all')),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'empty',
                            child: Row(children: [
                              const Icon(Icons.delete_forever_rounded, color: Colors.red, size: 19),
                              const SizedBox(width: 8),
                              Text(tr('إفراغ السلة نهائياً', 'Empty trash'), style: const TextStyle(color: Colors.red)),
                            ]),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
          body: Column(children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: cs.surfaceContainerHighest.withValues(alpha: 0.65),
              child: Row(children: [
                Icon(Icons.auto_delete_rounded, size: 19, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    retention > 0
                        ? tr(
                            'تُحذف العناصر تلقائياً بعد $retention يوماً • الحجم: ${fmtSize(totalBytes)}',
                            'Items auto-delete after $retention days • Size: ${fmtSize(totalBytes)}',
                          )
                        : tr(
                            'الاحتفاظ اليدوي مفعّل (بدون حذف تلقائي) • الحجم: ${fmtSize(totalBytes)}',
                            'Manual retention (no auto-delete) • Size: ${fmtSize(totalBytes)}',
                          ),
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              ]),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.delete_outline_rounded, size: 68, color: cs.onSurfaceVariant.withValues(alpha: 0.45)),
                          const SizedBox(height: 12),
                          Text(
                            tr('مجلد المحذوفة مؤخراً فارغ', 'Recently Deleted is empty'),
                            style: const TextStyle(fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr('الملفات التي تحذفها ستظهر هنا لتتمكن من استعادتها أو حذفها نهائياً.',
                                'Deleted files appear here so you can restore or permanently delete them.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                          ),
                        ]),
                      ),
                    )
                  : AppScrollbar(
                      storageKey: 'recently_deleted_list',
                      builder: (_, sc) => ListView.builder(
                        controller: sc,
                        padding: const EdgeInsets.only(bottom: 84),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final it = list[i];
                          final sel = _selected.contains(it.id);
                          final leftDays = it.daysLeft(retention);
                          final leftStr = retention > 0
                              ? tr('متبقي $leftDays يوم', '$leftDays d left')
                              : tr('يدوي', 'Manual');
                          final origDir = p.dirname(it.originalPath);
                          final fInfo = it.isDir
                              ? null
                              : FInfo(it.trashPath, it.size, it.deletedAt);

                          return Material(
                            color: sel ? cs.primaryContainer.withValues(alpha: 0.48) : Colors.transparent,
                            child: InkWell(
                              onTap: _selecting ? () => _toggle(it.id) : () => _previewItem(it),
                              onLongPress: () => _toggle(it.id),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                child: Row(children: [
                                  SizedBox(
                                    width: thumbSz,
                                    height: thumbSz,
                                    child: Stack(children: [
                                      it.isDir
                                          ? FolderThumbnail(size: thumbSz, radius: rad)
                                          : FileThumbnail(fInfo!, size: thumbSz, radius: rad),
                                      if (_selecting)
                                        Positioned.fill(
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: sel
                                                  ? cs.primary.withValues(alpha: 0.35)
                                                  : Colors.black.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(rad),
                                              border: Border.all(
                                                color: sel ? cs.primary : Colors.white70,
                                                width: 2.2,
                                              ),
                                            ),
                                            child: Align(
                                              alignment: Alignment.topRight,
                                              child: Padding(
                                                padding: const EdgeInsets.all(3),
                                                child: Icon(
                                                  sel ? Icons.check_circle : Icons.radio_button_unchecked,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ]),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          it.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 14.5),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${fmtSize(it.size)} • ${fmtDateShort(it.deletedAt)} • $leftStr',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                                        ),
                                        Text(
                                          origDir,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 10.5, color: cs.primary.withValues(alpha: 0.85)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_selecting)
                                    IconButton(
                                      tooltip: tr('معاينة', 'Preview'),
                                      icon: Icon(Icons.visibility_rounded, color: cs.primary),
                                      onPressed: () => _previewItem(it),
                                    )
                                  else ...[
                                    IconButton(
                                      tooltip: tr('استعادة', 'Restore'),
                                      icon: const Icon(Icons.restore_from_trash_rounded, color: Colors.green),
                                      onPressed: () => _restoreIds([it.id]),
                                    ),
                                    IconButton(
                                      tooltip: tr('حذف نهائي', 'Delete forever'),
                                      icon: const Icon(Icons.delete_forever_rounded, color: Colors.red),
                                      onPressed: () => _deletePermIds([it.id]),
                                    ),
                                  ],
                                ]),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
            if (_selecting)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  border: Border(top: BorderSide(color: cs.outlineVariant)),
                ),
                child: SafeArea(
                  top: false,
                  child: Row(children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.restore_from_trash_rounded, color: Colors.green),
                        label: Text(tr('استعادة (${_selected.length})', 'Restore (${_selected.length})')),
                        onPressed: _selected.isEmpty ? null : () => _restoreIds(_selected.toList()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                        icon: const Icon(Icons.delete_forever_rounded),
                        label: Text(tr('حذف نهائي (${_selected.length})', 'Delete (${_selected.length})')),
                        onPressed: _selected.isEmpty ? null : () => _deletePermIds(_selected.toList()),
                      ),
                    ),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}
