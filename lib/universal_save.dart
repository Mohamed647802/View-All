import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'core.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'main.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';

const _filesChSave = MethodChannel('com.viewall/files');

bool isExternalTempPath(String path) =>
    path.contains('/cache/incoming/') ||
    path.contains('/cache/view_only/') ||
    path.contains('/cache/scans/') ||
    path.contains('/cache/frames/') ||
    path.contains('/cache/');

class SaveLocationChoice {
  final String path;
  final String dir;
  final String fileName;
  final bool overwrite;
  final bool usedSystemPicker;

  const SaveLocationChoice({
    required this.path,
    required this.dir,
    required this.fileName,
    required this.overwrite,
    this.usedSystemPicker = false,
  });
}

String _sanitizeFileName(String raw) =>
    raw.trim().replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');

Future<String?> saveViaSystemPicker({
  required String srcPath,
  required String suggestedName,
  String? mimeType,
}) async {
  return _filesChSave.invokeMethod<String>('saveViaSystemPicker', {
    'srcPath': srcPath,
    'suggestedName': suggestedName,
    'mimeType': ?mimeType,
  });
}

/// Full-featured file/folder save location explorer across Internal Storage,
/// SD Cards, USB OTG drives, and optional Android System SAF picker.
Future<SaveLocationChoice?> pickSaveLocationDialog(
  BuildContext context, {
  required String initialFileName,
  String? initialDir,
  List<String>? allowedExtensions,
  String? sourcePathForSystemPicker,
  String? title,
}) async {
  await refreshVolumes();
  String startDir;
  if (initialDir != null && initialDir.isNotEmpty && Directory(initialDir).existsSync() && !isExternalTempPath(initialDir)) {
    startDir = initialDir;
  } else if (Directory(curDir.value).existsSync() && !isExternalTempPath(curDir.value)) {
    startDir = curDir.value;
  } else {
    startDir = await outDirPath();
  }
  if (!Directory(startDir).existsSync()) {
    startDir = storageVolumes.value.first.path;
  }
  if (!context.mounted) return null;

  return showModalBottomSheet<SaveLocationChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (b) => _SaveAsExplorerSheet(
      initialFileName: initialFileName,
      initialDir: startDir,
      allowedExtensions: allowedExtensions,
      sourcePathForSystemPicker: sourcePathForSystemPicker,
      title: title,
    ),
  );
}

class _SaveAsExplorerSheet extends StatefulWidget {
  final String initialFileName;
  final String initialDir;
  final List<String>? allowedExtensions;
  final String? sourcePathForSystemPicker;
  final String? title;

  const _SaveAsExplorerSheet({
    required this.initialFileName,
    required this.initialDir,
    this.allowedExtensions,
    this.sourcePathForSystemPicker,
    this.title,
  });

  @override
  State<_SaveAsExplorerSheet> createState() => _SaveAsExplorerSheetState();
}

class _SaveAsExplorerSheetState extends State<_SaveAsExplorerSheet> {
  late String _dirPath = widget.initialDir;
  late final TextEditingController _nameCtrl;
  final _searchCtrl = TextEditingController();
  bool _searching = false;
  bool _showFiles = true;
  bool _busySaf = false;
  String _query = '';
  String? _selectedExt;

  @override
  void initState() {
    super.initState();
    final raw = widget.initialFileName.trim().isEmpty ? 'file' : widget.initialFileName.trim();
    final exts = widget.allowedExtensions;
    if (exts != null && exts.isNotEmpty) {
      final dotExt = p.extension(raw).replaceFirst('.', '').toLowerCase();
      _selectedExt = exts.contains(dotExt) ? dotExt : exts.first;
      final base = p.extension(raw).isNotEmpty ? p.basenameWithoutExtension(raw) : raw;
      _nameCtrl = TextEditingController(text: base);
    } else {
      _nameCtrl = TextEditingController(text: raw);
      final dot = raw.lastIndexOf('.');
      if (dot > 0) {
        _nameCtrl.selection = TextSelection(baseOffset: 0, extentOffset: dot);
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<(String label, String path, IconData icon)> _quickDirs() {
    final vol = volumeForPath(_dirPath);
    final items = <(String, String, IconData)>[];
    final seen = <String>{};
    void add(String label, String path, IconData icon, {bool mustExist = true}) {
      final norm = path.replaceAll(RegExp(r'/+$'), '');
      if (seen.contains(norm)) return;
      if (mustExist && !Directory(norm).existsSync()) return;
      seen.add(norm);
      items.add((label, norm, icon));
    }

    add('View All', p.join(storageVolumes.value.first.path, 'View All'), Icons.auto_awesome_rounded, mustExist: false);
    add('Download', p.join(vol.path, 'Download'), Icons.download_rounded);
    add('Documents', p.join(vol.path, 'Documents'), Icons.description_rounded);
    add('Pictures', p.join(vol.path, 'Pictures'), Icons.photo_library_rounded);
    add('Movies', p.join(vol.path, 'Movies'), Icons.movie_rounded);
    add('Music', p.join(vol.path, 'Music'), Icons.music_note_rounded);

    for (final pinned in AppState.pinnedSaveDirs.value) {
      add(p.basename(pinned).isEmpty ? pinned : p.basename(pinned), pinned, Icons.push_pin_rounded);
    }
    for (final recent in AppState.recentSaveDirs.value.take(6)) {
      add(p.basename(recent).isEmpty ? recent : p.basename(recent), recent, Icons.history_rounded);
    }
    return items;
  }

  Future<void> _enterDir(String path) async {
    try {
      if (!Directory(path).existsSync()) {
        await Directory(path).create(recursive: true);
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _dirPath = path;
        _query = '';
        _searchCtrl.clear();
        _searching = false;
      });
    }
  }

  Future<void> _createFolderHere() async {
    final name = await askText(
      context,
      tr('مجلد جديد داخل ${p.basename(_dirPath)}', 'New folder in ${p.basename(_dirPath)}'),
      hint: tr('اسم المجلد...', 'Folder name...'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final clean = _sanitizeFileName(name);
    final target = p.join(_dirPath, clean);
    try {
      if (!Directory(target).existsSync()) {
        await Directory(target).create(recursive: true);
      }
      fileManagerRev.value++;
      if (mounted) {
        setState(() => _dirPath = target);
        notifyCmd(context, tr('تم إنشاء المجلد والدخول إليه: $clean', 'Created & opened: $clean'), icon: Icons.create_new_folder);
      }
    } catch (e) {
      if (mounted) {
        notifyCmd(context, '${tr('تعذّر إنشاء المجلد', 'Failed to create folder')}: $e', icon: Icons.error_outline);
      }
    }
  }

  Future<void> _manageFolder(Directory d) async {
    final pinned = AppState.pinnedSaveDirs.value.contains(d.path.replaceAll(RegExp(r'/+$'), ''));
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (mb) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const FolderThumbnail(size: 38),
            title: Text(p.basename(d.path), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(pinned ? Icons.push_pin_outlined : Icons.push_pin, color: Colors.amber),
            title: Text(pinned ? tr('إلغاء التثبيت', 'Unpin folder') : tr('تثبيت للوصول السريع', 'Pin for quick access')),
            onTap: () => Navigator.pop(mb, 'pin'),
          ),
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: Text(tr('إعادة تسمية المجلد', 'Rename folder')),
            onTap: () => Navigator.pop(mb, 'rename'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: Text(tr('حذف المجلد (إن كان فارغاً)', 'Delete folder (if empty)'), style: const TextStyle(color: Colors.red)),
            onTap: () => Navigator.pop(mb, 'delete'),
          ),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'pin') {
      AppState.togglePinSaveDir(d.path);
      setState(() {});
    } else if (choice == 'rename') {
      await renameEntityDialog(context, d.path);
      if (mounted) setState(() {});
    } else if (choice == 'delete') {
      try {
        final entries = d.listSync(followLinks: false);
        if (entries.isNotEmpty) {
          notifyCmd(context, tr('المجلد غير فارغ، احذفه من مدير الملفات', 'Folder is not empty'), icon: Icons.warning_amber_rounded);
          return;
        }
        await d.delete();
        fileManagerRev.value++;
        if (mounted) {
          setState(() {});
          notifyCmd(context, tr('تم حذف المجلد الفارغ', 'Empty folder deleted'), icon: Icons.delete);
        }
      } catch (e) {
        if (mounted) notifyCmd(context, '$e', icon: Icons.error_outline);
      }
    }
  }

  String _resolvedFileName() {
    var clean = _sanitizeFileName(_nameCtrl.text);
    if (clean.isEmpty) clean = 'file_${DateTime.now().millisecondsSinceEpoch % 10000}';
    final exts = widget.allowedExtensions;
    if (exts != null && exts.isNotEmpty && _selectedExt != null) {
      final curExt = p.extension(clean).replaceFirst('.', '').toLowerCase();
      if (curExt != _selectedExt) {
        if (curExt.isNotEmpty && exts.contains(curExt)) {
          clean = p.basenameWithoutExtension(clean);
        }
        clean = '$clean.$_selectedExt';
      }
    } else if (p.extension(clean).isEmpty && p.extension(widget.initialFileName).isNotEmpty) {
      clean = '$clean${p.extension(widget.initialFileName)}';
    }
    return clean;
  }

  Future<void> _confirmSave() async {
    final activeVol = volumeForPath(_dirPath);
    if (activeVol.readOnly) {
      notifyCmd(context, tr('وحدة التخزين للقراءة فقط، اختر مجلداً آخر أو منتقي النظام', 'Drive is read-only'),
          icon: Icons.lock_outline);
      return;
    }
    if (!Directory(_dirPath).existsSync()) {
      try {
        await Directory(_dirPath).create(recursive: true);
      } catch (e) {
        if (mounted) notifyCmd(context, '$e', icon: Icons.error_outline);
        return;
      }
    }
    final fileName = _resolvedFileName();
    var finalPath = p.join(_dirPath, fileName);
    var overwrite = false;
    final src = widget.sourcePathForSystemPicker;
    final sameAsSrc = src != null && p.equals(src, finalPath);

    if (File(finalPath).existsSync() && !sameAsSrc) {
      if (!mounted) return;
      final res = await showDialog<String>(
        context: context,
        builder: (dc) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 34),
          title: Text(tr('الملف موجود بالفعل', 'File already exists'), textAlign: TextAlign.center),
          content: Text(
            tr('يوجد ملف بنفس الاسم "$fileName" في هذا المجلد. ماذا تريد أن تفعل؟',
                '"$fileName" already exists in this folder. What would you like to do?'),
            textAlign: TextAlign.center,
          ),
          actionsAlignment: MainAxisAlignment.spaceEvenly,
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
            OutlinedButton(
              onPressed: () => Navigator.pop(dc, 'keep'),
              child: Text(tr('حفظ باسم تلقائي', 'Keep both')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: () => Navigator.pop(dc, 'replace'),
              child: Text(tr('استبدال', 'Overwrite')),
            ),
          ],
        ),
      );
      if (res == null || !mounted) return;
      if (res == 'replace') {
        overwrite = true;
      } else {
        finalPath = await uniquePath(_dirPath, fileName);
      }
    }

    AppState.recordRecentSaveDir(_dirPath);
    if (!mounted) return;
    Navigator.pop(
      context,
      SaveLocationChoice(
        path: finalPath,
        dir: _dirPath,
        fileName: p.basename(finalPath),
        overwrite: overwrite,
      ),
    );
  }

  Future<void> _useSystemPicker() async {
    final src = widget.sourcePathForSystemPicker;
    if (src == null) return;
    setState(() => _busySaf = true);
    try {
      final resUri = await saveViaSystemPicker(
        srcPath: src,
        suggestedName: _resolvedFileName(),
      );
      if (!mounted) return;
      if (resUri != null && resUri.isNotEmpty) {
        Navigator.pop(
          context,
          SaveLocationChoice(
            path: resUri,
            dir: _dirPath,
            fileName: _resolvedFileName(),
            overwrite: false,
            usedSystemPicker: true,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        notifyCmd(context, '${tr('تعذّر الحفظ عبر منتقي النظام', 'System picker error')}: $e', icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _busySaf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final vols = storageVolumes.value;
    final activeVol = volumeForPath(_dirPath);
    final atRoot = isVolumeRoot(_dirPath);
    final isPinned = AppState.pinnedSaveDirs.value.contains(_dirPath.replaceAll(RegExp(r'/+$'), ''));
    final quick = _quickDirs();

    // Build breadcrumbs
    final crumbs = <(String, String)>[(friendlyVolumeTitle(activeVol), activeVol.path)];
    if (_dirPath != activeVol.path && _dirPath.startsWith(activeVol.path)) {
      var acc = activeVol.path;
      for (final seg in _dirPath.substring(activeVol.path.length).split('/').where((s) => s.isNotEmpty)) {
        acc = p.join(acc, seg);
        crumbs.add((seg, acc));
      }
    }

    // List directory contents
    final dirs = <Directory>[];
    final files = <File>[];
    try {
      final q = _query.trim().toLowerCase();
      for (final e in Directory(_dirPath).listSync(followLinks: false)) {
        final name = p.basename(e.path);
        if (!AppState.showHiddenFiles.value && name.startsWith('.')) continue;
        if (q.isNotEmpty && !name.toLowerCase().contains(q)) continue;
        if (e is Directory) {
          dirs.add(e);
        } else if (e is File && _showFiles) {
          files.add(e);
        }
      }
      dirs.sort((a, b) => p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()));
      files.sort((a, b) => p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()));
    } catch (_) {}

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetH = MediaQuery.sizeOf(context).height * 0.88;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: sheetH,
        child: Column(children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 4),
            child: Row(children: [
              if (!atRoot)
                IconButton(
                  tooltip: tr('رجوع للأعلى', 'Up'),
                  icon: const Icon(Icons.arrow_upward_rounded),
                  onPressed: () => setState(() => _dirPath = p.dirname(_dirPath)),
                )
              else
                Icon(Icons.save_alt_rounded, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    widget.title ?? tr('حفظ الملف واختيار المكان', 'Save file & choose location'),
                    style: const TextStyle(fontSize: 16),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    _dirPath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ]),
              ),
              IconButton(
                tooltip: isPinned ? tr('إلغاء تثبيت المجلد', 'Unpin folder') : tr('تثبيت المجلد للوصول السريع', 'Pin folder'),
                icon: Icon(isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: isPinned ? Colors.amber : null),
                onPressed: () {
                  AppState.togglePinSaveDir(_dirPath);
                  setState(() {});
                },
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ]),
          ),

          // Volumes Row
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              children: [
                for (final v in vols)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      avatar: Icon(volumeIcon(v), size: 16),
                      label: Text(
                        '${friendlyVolumeTitle(v)}${v.freeBytes > 0 ? ' • ${fmtSize(v.freeBytes)}' : ''}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      selected: activeVol.path == v.path,
                      onSelected: (_) => _enterDir(v.path),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.refresh, size: 15),
                  label: Text(tr('فحص SD/USB', 'Scan'), style: const TextStyle(fontSize: 11.5)),
                  onPressed: () async {
                    await refreshVolumes();
                    if (mounted) setState(() {});
                  },
                ),
              ],
            ),
          ),

          // Quick Access & Pinned & Recent
          if (quick.isNotEmpty)
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                itemCount: quick.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final q = quick[i];
                  final sel = _dirPath.replaceAll(RegExp(r'/+$'), '') == q.$2;
                  return ActionChip(
                    backgroundColor: sel ? cs.primaryContainer : null,
                    avatar: Icon(q.$3, size: 15, color: sel ? cs.primary : cs.onSurfaceVariant),
                    label: Text(q.$1, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => _enterDir(q.$2),
                  );
                },
              ),
            ),

          // Breadcrumbs
          Container(
            height: 34,
            width: double.infinity,
            color: cs.surfaceContainerLow,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: crumbs.length,
              separatorBuilder: (_, _) => Icon(Icons.chevron_left, size: 14, color: cs.onSurfaceVariant),
              itemBuilder: (_, i) {
                final last = i == crumbs.length - 1;
                return Center(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: last ? null : () => _enterDir(crumbs[i].$2),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        crumbs[i].$1,
                        style: TextStyle(fontSize: 11.5, color: last ? cs.primary : cs.onSurfaceVariant),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Toolbar: New Folder + Search + Show Files toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: _searching
                ? TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: tr('تصفية المجلدات والملفات...', 'Filter folders & files...'),
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() {
                          _searching = false;
                          _query = '';
                          _searchCtrl.clear();
                        }),
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  )
                : Row(children: [
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                      icon: const Icon(Icons.create_new_folder_outlined, size: 17),
                      label: Text(tr('إنشاء مجلد', 'New folder'), style: const TextStyle(fontSize: 12)),
                      onPressed: activeVol.readOnly ? null : _createFolderHere,
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                      icon: const Icon(Icons.search, size: 17),
                      label: Text(t('search'), style: const TextStyle(fontSize: 12)),
                      onPressed: () => setState(() => _searching = true),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: _showFiles ? tr('إخفاء الملفات الموجودة', 'Hide files') : tr('إظهار الملفات الموجودة', 'Show files'),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(_showFiles ? Icons.visibility : Icons.visibility_off, size: 20),
                      onPressed: () => setState(() => _showFiles = !_showFiles),
                    ),
                  ]),
          ),

          const Divider(height: 1),

          // Folder & File Explorer List
          Expanded(
            child: (dirs.isEmpty && files.isEmpty)
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.folder_open_rounded, size: 46, color: cs.onSurfaceVariant.withValues(alpha: 0.4)),
                      const SizedBox(height: 6),
                      Text(
                        _query.isNotEmpty
                            ? tr('لا توجد نتائج مطابقة', 'No matching items')
                            : tr('مجلد فارغ — اضغط "حفظ هنا" أو أنشئ مجلداً جديداً', 'Empty folder — tap Save Here or create a folder'),
                        style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                        textAlign: TextAlign.center,
                      ),
                    ]),
                  )
                : ListView.builder(
                    itemCount: dirs.length + files.length,
                    itemBuilder: (_, i) {
                      if (i < dirs.length) {
                        final d = dirs[i];
                        return ListTile(
                          dense: true,
                          leading: const FolderThumbnail(size: 40, radius: 9),
                          title: Text(p.basename(d.path), maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.more_vert, size: 18),
                              onPressed: () => _manageFolder(d),
                            ),
                            const Icon(Icons.chevron_left, size: 18),
                          ]),
                          onTap: () => _enterDir(d.path),
                        );
                      }
                      final f = files[i - dirs.length];
                      final info = infoOf(f.path);
                      return Opacity(
                        opacity: 0.72,
                        child: ListTile(
                          dense: true,
                          leading: FileThumbnail(info, size: 36, radius: 8),
                          title: Text(info.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${typeLabelOf(f.path)} • ${fmtSize(info.size)}', style: const TextStyle(fontSize: 11)),
                          onTap: () {
                            final exts = widget.allowedExtensions;
                            setState(() {
                              if (exts != null && exts.isNotEmpty) {
                                _nameCtrl.text = p.basenameWithoutExtension(info.name);
                              } else {
                                _nameCtrl.text = info.name;
                              }
                            });
                            notifyCmd(context, tr('تم نسخ اسم الملف إلى الخانة', 'Filename copied to input'), icon: Icons.edit);
                          },
                        ),
                      );
                    },
                  ),
          ),

          // Bottom Filename & Save Actions
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: tr('اسم الملف', 'File name'),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: cs.surface,
                    ),
                    onSubmitted: (_) => _confirmSave(),
                  ),
                ),
                if (widget.allowedExtensions != null && widget.allowedExtensions!.length > 1) ...[
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _selectedExt,
                    items: [
                      for (final e in widget.allowedExtensions!)
                        DropdownMenuItem(value: e, child: Text('.${e.toUpperCase()}')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedExt = v);
                    },
                  ),
                ] else if (widget.allowedExtensions != null && widget.allowedExtensions!.length == 1) ...[
                  const SizedBox(width: 8),
                  Chip(label: Text('.${widget.allowedExtensions!.first.toUpperCase()}')),
                ],
              ]),
              const SizedBox(height: 8),
              Row(children: [
                if (widget.sourcePathForSystemPicker != null) ...[
                  OutlinedButton.icon(
                    icon: _busySaf
                        ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(tr('منتقي النظام', 'System'), style: const TextStyle(fontSize: 12)),
                    onPressed: _busySaf ? null : _useSystemPicker,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.save_rounded),
                    label: Text(activeVol.readOnly ? tr('للقراءة فقط', 'Read-only') : tr('حفظ هنا', 'Save here')),
                    onPressed: activeVol.readOnly ? null : _confirmSave,
                  ),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

void _showSavedWithOpenLocation(BuildContext context, String savedPath) {
  if (!context.mounted) return;
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 4),
      content: Text('${tr('تم الحفظ بنجاح', 'Saved')}: ${p.basename(savedPath)}'),
      action: SnackBarAction(
        label: tr('فتح الموقع', 'Open folder'),
        onPressed: () {
          clearCategoryFilters();
          curDir.value = p.dirname(savedPath);
          tabIdx.value = 1;
          Navigator.of(context).popUntil((r) => r.isFirst);
        },
      ),
    ),
  );
}

/// Saves ANY file from disk to a user-chosen folder & filename (or system SAF picker).
Future<String?> saveFileAnywhereDialog(
  BuildContext context, {
  required String sourcePath,
  String? suggestedName,
  String? initialDir,
}) async {
  if (!File(sourcePath).existsSync()) {
    notifyCmd(context, tr('الملف غير موجود على الجهاز', 'Source file not found'), icon: Icons.error_outline);
    return null;
  }
  final choice = await pickSaveLocationDialog(
    context,
    initialFileName: suggestedName ?? p.basename(sourcePath),
    initialDir: initialDir,
    sourcePathForSystemPicker: sourcePath,
  );
  if (choice == null || !context.mounted) return null;
  if (choice.usedSystemPicker) {
    notifyCmd(context, tr('تم حفظ الملف عبر منتقي النظام بنجاح', 'Saved via system picker'), icon: Icons.check_circle);
    return sourcePath;
  }
  if (p.equals(sourcePath, choice.path)) {
    notifyCmd(context, tr('تم تحديد نفس مكان الملف الأصلي', 'Same file location'), icon: Icons.info_outline);
    return sourcePath;
  }

  final res = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري حفظ الملف في المكان المحدد...', 'Saving file...'));
    final len = await File(sourcePath).length();
    await checkEnoughDiskSpace(choice.dir, len + 256 * 1024);
    final tmp = '${choice.path}.va_copy_${DateTime.now().microsecondsSinceEpoch}.tmp';
    await streamCopyFile(sourcePath, tmp);
    return atomicReplaceFile(stagedTmpPath: tmp, targetPath: choice.path, overwrite: choice.overwrite);
  });

  if (res != null && context.mounted) {
    loadIndex(silent: true);
    fileManagerRev.value++;
    _showSavedWithOpenLocation(context, res.path);
    return res.path;
  }
  return null;
}

/// Saves generated bytes to a user-chosen folder & filename.
Future<String?> saveBytesAnywhereDialog(
  BuildContext context, {
  required Uint8List bytes,
  required String suggestedName,
  String? initialDir,
  List<String>? allowedExtensions,
  String? title,
}) async {
  final choice = await pickSaveLocationDialog(
    context,
    initialFileName: suggestedName,
    initialDir: initialDir,
    allowedExtensions: allowedExtensions,
    title: title,
  );
  if (choice == null || !context.mounted) return null;

  final res = await busy<SafeSaveResult>(context, (st) async {
    st(tr('جاري حفظ الملف...', 'Saving file...'));
    await checkEnoughDiskSpace(choice.dir, bytes.length + 256 * 1024);
    final tmp = '${choice.path}.va_bin_${DateTime.now().microsecondsSinceEpoch}.tmp';
    await File(tmp).writeAsBytes(bytes, flush: true);
    return atomicReplaceFile(stagedTmpPath: tmp, targetPath: choice.path, overwrite: choice.overwrite);
  });

  if (res != null && context.mounted) {
    loadIndex(silent: true);
    fileManagerRev.value++;
    _showSavedWithOpenLocation(context, res.path);
    return res.path;
  }
  return null;
}

Future<String?> saveStringAnywhereDialog(
  BuildContext context, {
  required String content,
  required String suggestedName,
  String? initialDir,
  List<String>? allowedExtensions,
  String? title,
  bool includeUtf8Bom = false,
}) async {
  final encoded = utf8.encode(content);
  final bytes = includeUtf8Bom ? Uint8List.fromList([0xEF, 0xBB, 0xBF, ...encoded]) : Uint8List.fromList(encoded);
  return saveBytesAnywhereDialog(
    context,
    bytes: bytes,
    suggestedName: suggestedName,
    initialDir: initialDir,
    allowedExtensions: allowedExtensions,
    title: title,
  );
}

// ───────────────────────── Reusable Viewer Essentials ─────────────────────────

class IncomingExternalFileBanner extends StatelessWidget {
  final String filePath;
  final ValueChanged<String>? onSaved;
  const IncomingExternalFileBanner({required this.filePath, this.onSaved, super.key});

  @override
  Widget build(BuildContext context) {
    if (!isExternalTempPath(filePath)) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(children: [
        Icon(Icons.folder_copy_rounded, size: 18, color: cs.onTertiaryContainer),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr('ملف خارجي مؤقت — احفظه في ملفاتك باختيار المكان',
                'Temporary external file — save it anywhere you choose'),
            style: TextStyle(fontSize: 11.5, color: cs.onTertiaryContainer),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        FilledButton.icon(
          style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
          icon: const Icon(Icons.save_alt_rounded, size: 16),
          label: Text(tr('حفظ في...', 'Save to...'), style: const TextStyle(fontSize: 11.5)),
          onPressed: () async {
            final saved = await saveFileAnywhereDialog(context, sourcePath: filePath);
            if (saved != null) onSaved?.call(saved);
          },
        ),
      ]),
    );
  }
}

class ViewerQuickSaveButton extends StatelessWidget {
  final String filePath;
  final String? suggestedName;
  final ValueChanged<String>? onSaved;
  final Color? color;
  const ViewerQuickSaveButton({
    required this.filePath,
    this.suggestedName,
    this.onSaved,
    this.color,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tr('حفظ نسخة في... (اختيار المكان)', 'Save copy to...'),
      icon: Icon(Icons.save_alt_rounded, color: color),
      onPressed: () async {
        final saved = await saveFileAnywhereDialog(
          context,
          sourcePath: filePath,
          suggestedName: suggestedName,
        );
        if (saved != null) onSaved?.call(saved);
      },
    );
  }
}

class ViewerEssentialsPopupMenu extends StatelessWidget {
  final String filePath;
  final bool readOnly;
  final List<PopupMenuEntry<String>> extraItems;
  final ValueChanged<String>? onExtraSelected;
  final ValueChanged<String>? onSavedCopy;
  final ValueChanged<String>? onRenamed;
  final VoidCallback? onDeleted;

  const ViewerEssentialsPopupMenu({
    required this.filePath,
    this.readOnly = false,
    this.extraItems = const [],
    this.onExtraSelected,
    this.onSavedCopy,
    this.onRenamed,
    this.onDeleted,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isTemp = isExternalTempPath(filePath);
    final isFav = AppState.favs.value.contains(filePath);
    return PopupMenuButton<String>(
      onSelected: (v) async {
        switch (v) {
          case 'va_save_as':
            final saved = await saveFileAnywhereDialog(context, sourcePath: filePath);
            if (saved != null) onSavedCopy?.call(saved);
          case 'va_fav':
            AppState.toggleFav(filePath);
            if (context.mounted) {
              notifyCmd(
                context,
                isFav ? tr('تمت الإزالة من المفضلة', 'Removed from favorites') : tr('تمت الإضافة إلى المفضلة', 'Added to favorites'),
                icon: Icons.star,
              );
            }
          case 'va_rename':
            final oldDir = p.dirname(filePath);
            await renameEntityDialog(context, filePath);
            if (!File(filePath).existsSync() && onRenamed != null) {
              try {
                final files = Directory(oldDir).listSync().whereType<File>().toList()
                  ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
                if (files.isNotEmpty) onRenamed!(files.first.path);
              } catch (_) {}
            }
          case 'va_open_loc':
            clearCategoryFilters();
            curDir.value = p.dirname(filePath);
            tabIdx.value = 1;
            Navigator.of(context).popUntil((r) => r.isFirst);
          case 'va_open_with':
            await openWithExternal(context, filePath);
          case 'va_share':
            sharePaths([filePath]);
          case 'va_info':
            await showEntityInfoDialog(context, filePath);
          case 'va_delete':
            final ok = await deleteEntities(context, [filePath]);
            if (ok && context.mounted) {
              if (onDeleted != null) {
                onDeleted!();
              } else {
                Navigator.of(context).pop();
              }
            }
          default:
            onExtraSelected?.call(v);
        }
      },
      itemBuilder: (_) => [
        ...extraItems,
        if (extraItems.isNotEmpty) const PopupMenuDivider(),
        PopupMenuItem(
          value: 'va_save_as',
          child: Row(children: [
            const Icon(Icons.save_alt_rounded, size: 19),
            const SizedBox(width: 8),
            Flexible(child: Text(tr('حفظ في... (اختيار المكان)', 'Save to...'))),
          ]),
        ),
        PopupMenuItem(
          value: 'va_fav',
          child: Row(children: [
            Icon(isFav ? Icons.star : Icons.star_border, size: 19, color: Colors.amber),
            const SizedBox(width: 8),
            Text(isFav ? tr('إزالة من المفضلة', 'Unfavorite') : tr('إضافة للمفضلة', 'Favorite')),
          ]),
        ),
        if (!readOnly && !isTemp)
          PopupMenuItem(
            value: 'va_rename',
            child: Row(children: [
              const Icon(Icons.drive_file_rename_outline, size: 19),
              const SizedBox(width: 8),
              Text(tr('إعادة تسمية', 'Rename')),
            ]),
          ),
        if (!isTemp)
          PopupMenuItem(
            value: 'va_open_loc',
            child: Row(children: [
              const Icon(Icons.folder_open_rounded, size: 19),
              const SizedBox(width: 8),
              Text(tr('فتح موقع الملف', 'Open location')),
            ]),
          ),
        PopupMenuItem(
          value: 'va_open_with',
          child: Row(children: [
            const Icon(Icons.apps_rounded, size: 19),
            const SizedBox(width: 8),
            Text(tr('فتح باستخدام...', 'Open with...')),
          ]),
        ),
        PopupMenuItem(
          value: 'va_share',
          child: Row(children: [
            const Icon(Icons.share_rounded, size: 19),
            const SizedBox(width: 8),
            Text(t('share')),
          ]),
        ),
        PopupMenuItem(
          value: 'va_info',
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, size: 19),
            const SizedBox(width: 8),
            Text(tr('معلومات الملف', 'File info')),
          ]),
        ),
        if (!readOnly && !isTemp)
          PopupMenuItem(
            value: 'va_delete',
            child: Row(children: [
              const Icon(Icons.delete_outline, size: 19, color: Colors.red),
              const SizedBox(width: 8),
              Text(tr('حذف الملف', 'Delete file'), style: const TextStyle(color: Colors.red)),
            ]),
          ),
      ],
    );
  }
}
