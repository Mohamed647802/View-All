import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'core.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'main.dart';
import 'universal_save.dart';
import 'viewers.dart';

const _filesChSaf = MethodChannel('com.viewall/files');

class FullAccessStatus {
  final int sdkInt;
  final bool allFilesGranted;
  final bool directAndroidDataReadable;
  final bool directAndroidObbReadable;
  final int persistedTreesCount;

  const FullAccessStatus({
    required this.sdkInt,
    required this.allFilesGranted,
    required this.directAndroidDataReadable,
    required this.directAndroidObbReadable,
    required this.persistedTreesCount,
  });

  static Future<FullAccessStatus> fetch() async {
    try {
      final m = await _filesChSaf.invokeMethod<Map>('getFullAccessStatus');
      if (m != null) {
        return FullAccessStatus(
          sdkInt: (m['sdkInt'] as num?)?.toInt() ?? 0,
          allFilesGranted: m['allFilesGranted'] == true,
          directAndroidDataReadable: m['directAndroidDataReadable'] == true,
          directAndroidObbReadable: m['directAndroidObbReadable'] == true,
          persistedTreesCount: (m['persistedTreesCount'] as num?)?.toInt() ?? 0,
        );
      }
    } catch (_) {}
    return const FullAccessStatus(
      sdkInt: 0,
      allFilesGranted: false,
      directAndroidDataReadable: false,
      directAndroidObbReadable: false,
      persistedTreesCount: 0,
    );
  }
}

class PersistedSafTree {
  final String treeUri;
  final String docId;
  final bool canRead;
  final bool canWrite;

  const PersistedSafTree({
    required this.treeUri,
    required this.docId,
    required this.canRead,
    required this.canWrite,
  });

  String get displayLabel {
    if (docId.startsWith('primary:')) {
      final rel = docId.substring('primary:'.length);
      return rel.isEmpty ? tr('ذاكرة الهاتف (SAF)', 'Internal Storage (SAF)') : rel;
    }
    return docId.isNotEmpty ? docId : treeUri;
  }

  static Future<List<PersistedSafTree>> listAll() async {
    try {
      final raw = await _filesChSaf.invokeMethod<List<dynamic>>('listPersistedSafTrees');
      if (raw == null) return const [];
      return [
        for (final it in raw)
          if (it is Map)
            PersistedSafTree(
              treeUri: '${it['treeUri'] ?? ''}',
              docId: '${it['docId'] ?? ''}',
              canRead: it['canRead'] == true,
              canWrite: it['canWrite'] == true,
            ),
      ].where((e) => e.treeUri.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> release(String treeUri) async {
    try {
      return await _filesChSaf.invokeMethod<bool>('releaseSafTree', {'treeUri': treeUri}) == true;
    } catch (_) {
      return false;
    }
  }
}

class AndroidDataTarget {
  final String packageName;
  final String label;
  final String iconPath;
  final String targetRelPath;
  final String absPath;
  final bool folderExists;
  final bool directReadable;
  final String safTreeUri;
  final bool isGranted;
  final bool isSystemApp;
  final bool rootTreeReadable;

  const AndroidDataTarget({
    required this.packageName,
    required this.label,
    required this.iconPath,
    required this.targetRelPath,
    required this.absPath,
    required this.folderExists,
    required this.directReadable,
    required this.safTreeUri,
    required this.isGranted,
    required this.isSystemApp,
    required this.rootTreeReadable,
  });

  static Future<List<AndroidDataTarget>> list(String kind) async {
    try {
      final raw = await _filesChSaf.invokeMethod<List<dynamic>>(
        'listAndroidDataTargets',
        {'kind': kind},
      );
      if (raw == null) return const [];
      return [
        for (final m in raw)
          if (m is Map)
            AndroidDataTarget(
              packageName: '${m['packageName'] ?? ''}',
              label: '${m['label'] ?? ''}',
              iconPath: '${m['iconPath'] ?? ''}',
              targetRelPath: '${m['targetRelPath'] ?? ''}',
              absPath: '${m['absPath'] ?? ''}',
              folderExists: m['folderExists'] == true,
              directReadable: m['directReadable'] == true,
              safTreeUri: '${m['safTreeUri'] ?? ''}',
              isGranted: m['isGranted'] == true,
              isSystemApp: m['isSystemApp'] == true,
              rootTreeReadable: m['rootTreeReadable'] == true,
            ),
      ].where((e) => e.packageName.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }
}

Future<Map<String, String>?> requestSafTreeForPath(String targetRelPath) async {
  try {
    final res = await _filesChSaf.invokeMethod<Map>(
      'requestSafTreeForPath',
      {'targetRelPath': targetRelPath},
    );
    if (res == null) return null;
    final uri = '${res['treeUri'] ?? ''}';
    final docId = '${res['docId'] ?? ''}';
    if (uri.isEmpty) return null;
    return {'treeUri': uri, 'docId': docId};
  } catch (_) {
    return null;
  }
}

Future<bool> openSystemDocumentsUi(String targetRelPath) async {
  try {
    return await _filesChSaf.invokeMethod<bool>(
          'openSystemDocumentsUi',
          {'targetRelPath': targetRelPath},
        ) ==
        true;
  } catch (_) {
    return false;
  }
}

/// Checks if a local path is restricted Android/data or Android/obb that fails direct list().
bool isAndroidRestrictedDir(String path) {
  final norm = path.replaceAll('\\', '/').toLowerCase();
  return norm.endsWith('/android/data') ||
      norm.contains('/android/data/') ||
      norm.endsWith('/android/obb') ||
      norm.contains('/android/obb/');
}

class _SafEntry {
  final String docId;
  final String name;
  final String mime;
  final bool isDir;
  final int size;
  final int modifiedMs;

  const _SafEntry({
    required this.docId,
    required this.name,
    required this.mime,
    required this.isDir,
    required this.size,
    required this.modifiedMs,
  });

  DateTime get modified => DateTime.fromMillisecondsSinceEpoch(modifiedMs);
}

/// Full in-app browser for any persisted SAF tree (`Android/data`, `Android/obb`, `Android/data/<pkg>`, USB, etc.).
class SafTreeBrowserScreen extends StatefulWidget {
  final String treeUri;
  final String title;
  final String? initialDocId;

  const SafTreeBrowserScreen({
    required this.treeUri,
    required this.title,
    this.initialDocId,
    super.key,
  });

  @override
  State<SafTreeBrowserScreen> createState() => _SafTreeBrowserScreenState();
}

class _SafTreeBrowserScreenState extends State<SafTreeBrowserScreen> {
  final List<(String title, String? docId)> _crumbs = [];
  List<_SafEntry> _items = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  bool _searching = false;
  final _searchCtrl = TextEditingController();

  String? get _currentDocId => _crumbs.isEmpty ? widget.initialDocId : _crumbs.last.$2;

  @override
  void initState() {
    super.initState();
    _crumbs.add((widget.title, widget.initialDocId));
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await _filesChSaf.invokeMethod<List<dynamic>>('listSafChildren', {
        'treeUri': widget.treeUri,
        if (_currentDocId != null) 'parentDocId': _currentDocId,
      });
      final parsed = <_SafEntry>[
        for (final m in (raw ?? const []))
          if (m is Map)
            _SafEntry(
              docId: '${m['docId'] ?? ''}',
              name: '${m['name'] ?? ''}',
              mime: '${m['mime'] ?? ''}',
              isDir: m['isDir'] == true,
              size: (m['size'] as num?)?.toInt() ?? 0,
              modifiedMs: (m['modifiedMs'] as num?)?.toInt() ?? 0,
            ),
      ];
      parsed.sort((a, b) {
        if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      if (mounted) {
        setState(() {
          _items = parsed;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _openEntry(_SafEntry e) async {
    if (e.isDir) {
      _crumbs.add((e.name, e.docId));
      setState(() {
        _searching = false;
        _query = '';
        _searchCtrl.clear();
      });
      await _load();
      return;
    }
    String? localPath;
    try {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          content: Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text(tr('جاري فتح ${e.name}...', 'Opening ${e.name}...'))),
          ]),
        ),
      );
      localPath = await _filesChSaf.invokeMethod<String>('materializeSafDocument', {
        'treeUri': widget.treeUri,
        'docId': e.docId,
        'displayName': e.name,
      });
    } catch (err) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        notifyCmd(context, tr('تعذّر فتح الملف: $err', 'Failed to open: $err'), icon: Icons.error_outline);
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (localPath != null && localPath.isNotEmpty) {
      openFile(context, infoOf(localPath), forceViewOnly: false);
    }
  }

  Future<void> _copyEntryToLocal(_SafEntry e) async {
    try {
      final localPath = await _filesChSaf.invokeMethod<String>('materializeSafDocument', {
        'treeUri': widget.treeUri,
        'docId': e.docId,
        'displayName': e.name,
      });
      if (localPath != null && mounted) {
        await saveFileAnywhereDialog(context, sourcePath: localPath, suggestedName: e.name);
      }
    } catch (err) {
      if (mounted) notifyCmd(context, '$err', icon: Icons.error_outline);
    }
  }

  Future<void> _createFolder() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(tr('مجلد جديد داخل SAF', 'New folder')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('اسم المجلد', 'Folder name')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dc, ctrl.text.trim()), child: Text(tr('إنشاء', 'Create'))),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    try {
      await _filesChSaf.invokeMethod('safCreateFolder', {
        'treeUri': widget.treeUri,
        if (_currentDocId != null) 'parentDocId': _currentDocId,
        'name': name,
      });
      await _load();
    } catch (e) {
      if (mounted) notifyCmd(context, tr('تعذّر الإنشاء: $e', 'Create failed: $e'), icon: Icons.error_outline);
    }
  }

  Future<void> _renameEntry(_SafEntry e) async {
    final ctrl = TextEditingController(text: e.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(tr('إعادة التسمية', 'Rename')),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dc, ctrl.text.trim()), child: Text(tr('حفظ', 'Save'))),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == e.name) return;
    try {
      await _filesChSaf.invokeMethod('safRenameDocument', {
        'treeUri': widget.treeUri,
        'docId': e.docId,
        'newName': name,
      });
      await _load();
    } catch (err) {
      if (mounted) notifyCmd(context, '$err', icon: Icons.error_outline);
    }
  }

  Future<void> _deleteEntry(_SafEntry e) async {
    final ok = await confirmCmd(
      context,
      title: tr('حذف نهائي من SAF', 'Delete from SAF'),
      desc: tr('سيتم حذف "${e.name}" نهائياً. هل أنت متأكد؟', 'Permanently delete "${e.name}"?'),
      icon: Icons.delete_forever_rounded,
      danger: true,
      force: true,
      confirmLabel: tr('حذف', 'Delete'),
    );
    if (!ok) return;
    try {
      await _filesChSaf.invokeMethod('safDeleteDocument', {
        'treeUri': widget.treeUri,
        'docId': e.docId,
      });
      await _load();
    } catch (err) {
      if (mounted) notifyCmd(context, '$err', icon: Icons.error_outline);
    }
  }

  Future<void> _importFromClipboard() async {
    final clip = fileClipboard.value;
    if (clip == null || clip.paths.isEmpty) return;
    var count = 0;
    for (final src in clip.paths) {
      if (!File(src).existsSync()) continue;
      try {
        await _filesChSaf.invokeMethod('safUploadFromLocal', {
          'treeUri': widget.treeUri,
          if (_currentDocId != null) 'parentDocId': _currentDocId,
          'sourcePath': src,
        });
        count++;
      } catch (_) {}
    }
    if (mounted) {
      notifyCmd(context, tr('تم نسخ $count ملف داخل المجلد', 'Uploaded $count file(s)'), icon: Icons.upload_file);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty ? _items : _items.where((e) => e.name.toLowerCase().contains(q)).toList();

    return PopScope(
      canPop: _crumbs.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_crumbs.length > 1) {
          _crumbs.removeLast();
          _load();
        }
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
              : Text(_crumbs.isEmpty ? widget.title : _crumbs.last.$1, overflow: TextOverflow.ellipsis),
          actions: [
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
              tooltip: tr('مجلد جديد', 'New folder'),
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: _createFolder,
            ),
            if (fileClipboard.value != null && fileClipboard.value!.paths.isNotEmpty)
              IconButton(
                tooltip: tr('لصق الملفات المنسوخة هنا', 'Paste clipboard files here'),
                icon: const Icon(Icons.paste_rounded),
                onPressed: _importFromClipboard,
              ),
            IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          ],
        ),
        body: Column(children: [
          // Breadcrumbs
          Container(
            height: 38,
            width: double.infinity,
            color: cs.surfaceContainerLow,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: _crumbs.length,
              separatorBuilder: (_, _) => const Icon(Icons.chevron_left, size: 16),
              itemBuilder: (_, i) {
                final isLast = i == _crumbs.length - 1;
                return Center(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: isLast
                        ? null
                        : () {
                            _crumbs.removeRange(i + 1, _crumbs.length);
                            _load();
                          },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Text(
                        _crumbs[i].$1,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isLast ? cs.primary : cs.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.lock_outline, size: 52, color: Colors.amber),
                            const SizedBox(height: 10),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              icon: const Icon(Icons.refresh),
                              label: Text(tr('إعادة المحاولة', 'Retry')),
                              onPressed: _load,
                            ),
                          ]),
                        ),
                      )
                    : filtered.isEmpty
                        ? Center(child: Text(t('empty')))
                        : AppScrollbar(
                            storageKey: 'saf:${widget.treeUri}:${_currentDocId ?? ''}',
                            builder: (_, sc) => ListView.builder(
                              controller: sc,
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final e = filtered[i];
                                final ft = e.isDir ? FType.other : typeOf(e.name);
                                return ListTile(
                                  leading: e.isDir
                                      ? const FolderThumbnail(size: 40, radius: 10)
                                      : Icon(iconOf(ft), color: colorOf(ft), size: 30),
                                  title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                    e.isDir
                                        ? tr('مجلد (SAF)', 'Folder (SAF)')
                                        : '${fmtSize(e.size)} • ${fmtDateShort(e.modified)}',
                                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                                  ),
                                  onTap: () => _openEntry(e),
                                  trailing: PopupMenuButton<String>(
                                    onSelected: (v) {
                                      switch (v) {
                                        case 'copy':
                                          _copyEntryToLocal(e);
                                        case 'rename':
                                          _renameEntry(e);
                                        case 'delete':
                                          _deleteEntry(e);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      if (!e.isDir)
                                        PopupMenuItem(
                                          value: 'copy',
                                          child: Text(tr('نسخ / حفظ خارج SAF...', 'Save copy to phone...')),
                                        ),
                                      PopupMenuItem(value: 'rename', child: Text(tr('إعادة التسمية', 'Rename'))),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text(tr('حذف نهائي', 'Delete'), style: const TextStyle(color: Colors.red)),
                                      ),
                                    ],
                                  ),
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

/// Reusable hub to grant & browse Android/data and Android/obb via all available Android methods.
class AndroidDataHubView extends StatefulWidget {
  final String initialKind; // 'data' | 'obb'
  const AndroidDataHubView({this.initialKind = 'data', super.key});

  @override
  State<AndroidDataHubView> createState() => _AndroidDataHubViewState();
}

class _AndroidDataHubViewState extends State<AndroidDataHubView> {
  late String _kind = widget.initialKind == 'obb' ? 'obb' : 'data';
  FullAccessStatus? _status;
  List<AndroidDataTarget> _targets = const [];
  List<PersistedSafTree> _trees = const [];
  bool _loading = true;
  int _filter = 0; // 0=all, 1=granted, 2=user apps, 3=system apps
  String _query = '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      FullAccessStatus.fetch(),
      AndroidDataTarget.list(_kind),
      PersistedSafTree.listAll(),
    ]);
    if (!mounted) return;
    setState(() {
      _status = results[0] as FullAccessStatus;
      _targets = results[1] as List<AndroidDataTarget>;
      _trees = results[2] as List<PersistedSafTree>;
      _loading = false;
    });
  }

  Future<void> _grantRootTree() async {
    final res = await requestSafTreeForPath('Android/$_kind');
    if (res != null && mounted) {
      notifyCmd(context, tr('تم منح الصلاحية لـ Android/$_kind بنجاح', 'Access granted!'), icon: Icons.verified_rounded);
      await _reload();
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SafTreeBrowserScreen(
              treeUri: res['treeUri']!,
              title: 'Android/$_kind',
            ),
          ),
        );
      }
    }
  }

  Future<void> _openTarget(AndroidDataTarget t) async {
    if (t.directReadable) {
      if (Navigator.canPop(context)) Navigator.pop(context);
      clearCategoryFilters();
      curDir.value = t.absPath;
      tabIdx.value = 1;
      return;
    }
    if (t.safTreeUri.isNotEmpty) {
      final expectedDocId = 'primary:${t.targetRelPath}';
      final isRootTree = !t.safTreeUri.toLowerCase().contains(Uri.encodeComponent(t.packageName).toLowerCase()) &&
          !t.safTreeUri.toLowerCase().contains(t.packageName.toLowerCase());
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SafTreeBrowserScreen(
            treeUri: t.safTreeUri,
            title: '${t.label} ($_kind)',
            initialDocId: isRootTree ? expectedDocId : null,
          ),
        ),
      );
      return;
    }
    final res = await requestSafTreeForPath(t.targetRelPath);
    if (res != null && mounted) {
      notifyCmd(context, tr('تم منح الصلاحية لـ ${t.label}', 'Permission granted'), icon: Icons.check_circle);
      await _reload();
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SafTreeBrowserScreen(
              treeUri: res['treeUri']!,
              title: '${t.label} ($_kind)',
            ),
          ),
        );
      }
    } else if (mounted) {
      notifyCmd(
        context,
        tr('لو منع النظام الاختيار، جرّب "متصفح النظام الأصلي" بالأعلى', 'If blocked by Android 14+, try System DocumentsUI above'),
        icon: Icons.info_outline,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final st = _status;
    final q = _query.trim().toLowerCase();
    final filtered = _targets.where((t) {
      if (_filter == 1 && !t.isGranted) return false;
      if (_filter == 2 && t.isSystemApp) return false;
      if (_filter == 3 && !t.isSystemApp) return false;
      if (q.isNotEmpty && !t.label.toLowerCase().contains(q) && !t.packageName.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return Column(children: [
      // Status + Action Banner
      Container(
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.admin_panel_settings_rounded, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr(
                  'الوصول الكامل لمجلدات Android/$_kind ${st != null && st.sdkInt > 0 ? "(Android API ${st.sdkInt})" : ""}',
                  'Full Access to Android/$_kind',
                ),
                style: TextStyle(fontSize: 13.5, color: cs.primary, fontWeight: FontWeight.w800),
              ),
            ),
            SegmentedButton<String>(
              style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: 'data', label: Text('data')),
                ButtonSegment(value: 'obb', label: Text('obb')),
              ],
              selected: {_kind},
              onSelectionChanged: (s) {
                setState(() => _kind = s.first);
                _reload();
              },
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            tr(
              'على أندرويد 11–13 يمكنك ربط مجلد Android/$_kind بالكامل بضغطة واحدة عبر SAF. وعلى أندرويد 14–16 يمكنك منح الصلاحية لمجلد كل تطبيق منفرداً أو فتح متصفح النظام الأصلي DocumentsUI.',
              'On Android 11–13 link Android/$_kind directly via SAF. On Android 14–16 grant per-app folders or launch System DocumentsUI.',
            ),
            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (st != null && !st.allFilesGranted)
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.folder_open, size: 16),
                label: Text(tr('صلاحية كل الملفات', 'All-files permission'), style: const TextStyle(fontSize: 11.5)),
                onPressed: () async {
                  await Permission.manageExternalStorage.request();
                  _reload();
                },
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.link_rounded, size: 16),
              label: Text(tr('ربط Android/$_kind (SAF)', 'Link Android/$_kind (SAF)'), style: const TextStyle(fontSize: 11.5)),
              onPressed: _grantRootTree,
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(tr('متصفح النظام (DocumentsUI)', 'System DocumentsUI'), style: const TextStyle(fontSize: 11.5)),
              onPressed: () => openSystemDocumentsUi('Android/$_kind'),
            ),
            if (_trees.isNotEmpty)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.verified_user_outlined, size: 16),
                label: Text('${tr('صلاحيات محفوظة', 'Granted')} (${_trees.length})', style: const TextStyle(fontSize: 11.5)),
                onPressed: () {
                  showModalBottomSheet(
                    context: context,
                    builder: (b) => SafeArea(
                      child: ListView(shrinkWrap: true, children: [
                        ListTile(title: Text(tr('مجلدات SAF المربوطة', 'Persisted SAF Folders'), style: const TextStyle(fontWeight: FontWeight.w800))),
                        for (final tree in _trees)
                          ListTile(
                            leading: const FolderThumbnail(size: 36, radius: 8),
                            title: Text(tree.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(tree.canWrite ? tr('قراءة وكتابة', 'Read/Write') : tr('قراءة فقط', 'Read-only')),
                            onTap: () {
                              Navigator.pop(b);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => SafTreeBrowserScreen(treeUri: tree.treeUri, title: tree.displayLabel),
                                ),
                              );
                            },
                            trailing: IconButton(
                              icon: const Icon(Icons.link_off, color: Colors.red),
                              onPressed: () async {
                                await PersistedSafTree.release(tree.treeUri);
                                if (b.mounted) Navigator.pop(b);
                                _reload();
                              },
                            ),
                          ),
                      ]),
                    ),
                  );
                },
              ),
          ]),
        ]),
      ),
      // Search & Filter chips
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: TextField(
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            hintText: tr('ابحث باسم التطبيق أو الحزمة (whatsapp, telegram...)', 'Search app name or package...'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final item in [
              (0, tr('الكل (${_targets.length})', 'All')),
              (1, tr('المفتوحة (${_targets.where((x) => x.isGranted).length})', 'Granted')),
              (2, tr('تطبيقات المستخدم', 'User apps')),
              (3, tr('النظام', 'System')),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(item.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: _filter == item.$1,
                  onSelected: (_) => setState(() => _filter = item.$1),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 4),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : filtered.isEmpty
                ? Center(child: Text(t('empty')))
                : AppScrollbar(
                    storageKey: 'android_data:$_kind',
                    builder: (_, sc) => ListView.builder(
                      controller: sc,
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final app = filtered[i];
                        return ListTile(
                          leading: app.iconPath.isNotEmpty && File(app.iconPath).existsSync()
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.file(
                                    File(app.iconPath),
                                    width: 40,
                                    height: 40,
                                    fit: BoxFit.cover,
                                    cacheWidth: 96,
                                  ),
                                )
                              : const Icon(Icons.android_rounded, size: 36, color: Colors.green),
                          title: Text(app.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            app.packageName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                          ),
                          trailing: app.isGranted
                              ? Chip(
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: Colors.green.withValues(alpha: 0.16),
                                  avatar: const Icon(Icons.check_circle, size: 15, color: Colors.green),
                                  label: Text(tr('مفتوح ✓', 'Open'), style: const TextStyle(fontSize: 11, color: Colors.green)),
                                )
                              : FilledButton.tonal(
                                  style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () => _openTarget(app),
                                  child: Text(tr('منح صلاحية', 'Grant'), style: const TextStyle(fontSize: 11.5)),
                                ),
                          onTap: () => _openTarget(app),
                        );
                      },
                    ),
                  ),
      ),
    ]);
  }
}

class AndroidDataExplorerScreen extends StatelessWidget {
  final String initialKind;
  const AndroidDataExplorerScreen({this.initialKind = 'data', super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('متصفح وصلاحيات Android/data و OBB', 'Android/data & OBB Access')),
      ),
      body: AndroidDataHubView(initialKind: initialKind),
    );
  }
}

/// Ensures local path basename for callers that only import saf_data_access.
String safBaseName(String fp) => p.basename(fp);
