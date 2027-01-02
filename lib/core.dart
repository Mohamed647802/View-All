import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show PointerDeviceKind;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'pdf_tabs_session.dart';

enum FType { pdf, image, video, audio, office, code, archive, book, apk, other }

const _extToType = <String, FType>{
  'pdf': FType.pdf,
  'jpg': FType.image, 'jpeg': FType.image, 'png': FType.image, 'gif': FType.image,
  'webp': FType.image, 'bmp': FType.image, 'tif': FType.image, 'tiff': FType.image,
  'ico': FType.image, 'tga': FType.image, 'heic': FType.image, 'heif': FType.image,
  'mp4': FType.video, 'mkv': FType.video, 'avi': FType.video, 'mov': FType.video,
  'webm': FType.video, '3gp': FType.video, 'm4v': FType.video, 'flv': FType.video, 'ts': FType.video,
  'mp3': FType.audio, 'wav': FType.audio, 'aac': FType.audio, 'm4a': FType.audio,
  'ogg': FType.audio, 'flac': FType.audio, 'opus': FType.audio, 'amr': FType.audio, 'wma': FType.audio,
  'doc': FType.office, 'docx': FType.office, 'dotx': FType.office,
  'xls': FType.office, 'xlsx': FType.office, 'xltx': FType.office,
  'ppt': FType.office, 'pptx': FType.office, 'potx': FType.office,
  'odt': FType.office, 'ods': FType.office, 'odp': FType.office, 'rtf': FType.office, 'tsv': FType.office,
  'txt': FType.code, 'json': FType.code, 'xml': FType.code, 'md': FType.code,
  'html': FType.code, 'htm': FType.code, 'css': FType.code, 'js': FType.code,
  'dart': FType.code, 'csv': FType.code, 'log': FType.code, 'py': FType.code,
  'java': FType.code, 'kt': FType.code, 'c': FType.code, 'cpp': FType.code,
  'h': FType.code, 'sh': FType.code, 'yaml': FType.code, 'yml': FType.code,
  'toml': FType.code, 'ini': FType.code, 'sql': FType.code,
  'zip': FType.archive, 'rar': FType.archive, '7z': FType.archive,
  'tar': FType.archive, 'gz': FType.archive, 'tgz': FType.archive,
  'bz2': FType.archive, 'tbz2': FType.archive, 'xz': FType.archive,
  'txz': FType.archive, 'cbr': FType.archive, 'cbz': FType.archive,
  'epub': FType.book,
  'apk': FType.apk,
};

FType typeOf(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return FType.other;
  final slash = path.lastIndexOf('/');
  if (slash > dot) return FType.other;
  return _extToType[path.substring(dot + 1).toLowerCase()] ?? FType.other;
}

IconData iconOf(FType t) => switch (t) {
      FType.pdf => Icons.picture_as_pdf,
      FType.image => Icons.image,
      FType.video => Icons.movie,
      FType.audio => Icons.audiotrack,
      FType.office => Icons.description,
      FType.code => Icons.code,
      FType.archive => Icons.folder_zip,
      FType.book => Icons.menu_book,
      FType.apk => Icons.android,
      FType.other => Icons.insert_drive_file,
    };

Color colorOf(FType t) => switch (t) {
      FType.pdf => Colors.red,
      FType.image => Colors.green,
      FType.video => Colors.purple,
      FType.audio => Colors.orange,
      FType.office => Colors.blue,
      FType.code => Colors.teal,
      FType.archive => Colors.brown,
      FType.book => Colors.indigo,
      FType.apk => Colors.lightGreen,
      FType.other => Colors.grey,
    };

class FInfo {
  final String path;
  final int size;
  final DateTime modified;
  late final String name = p.basename(path);
  late final FType type = typeOf(path);
  FInfo(this.path, this.size, this.modified);
}

class IndexedCatalog {
  final Map<String, FInfo> byPath;
  final Map<FType, List<FInfo>> byType;
  final Map<FType, int> counts;
  final Map<String, List<FInfo>> byParent;
  final Map<String, List<String>> subdirsByParent;

  const IndexedCatalog({
    required this.byPath,
    required this.byType,
    required this.counts,
    required this.byParent,
    required this.subdirsByParent,
  });

  static final empty = IndexedCatalog(
    byPath: const {},
    byType: {for (final ft in FType.values) ft: const []},
    counts: {for (final ft in FType.values) ft: 0},
    byParent: const {},
    subdirsByParent: const {},
  );
}

List<FInfo>? _cachedIndexRef;
IndexedCatalog? _cachedCatalog;

IndexedCatalog currentCatalog() {
  final cur = index.value;
  if (cur == null || cur.isEmpty) return IndexedCatalog.empty;
  if (!identical(cur, _cachedIndexRef) || _cachedCatalog == null) {
    final byPath = <String, FInfo>{};
    final byType = <FType, List<FInfo>>{for (final ft in FType.values) ft: <FInfo>[]};
    final byParent = <String, List<FInfo>>{};
    final subdirSets = <String, Set<String>>{};

    for (final f in cur) {
      byPath[f.path] = f;
      byType[f.type]!.add(f);
      final dir = p.dirname(f.path);
      (byParent[dir] ??= <FInfo>[]).add(f);
      // Track immediate child directory names up the tree so folder views render in 0ms
      var child = dir;
      for (var depth = 0; depth < 8; depth++) {
        final parent = p.dirname(child);
        if (parent == child || parent.length < 4) break;
        final set = (subdirSets[parent] ??= <String>{});
        if (!set.add(child)) break;
        child = parent;
      }
    }

    final counts = <FType, int>{
      for (final ft in FType.values) ft: byType[ft]!.length,
    };
    final subdirsByParent = <String, List<String>>{
      for (final e in subdirSets.entries)
        e.key: (e.value.toList()
          ..sort((a, b) => p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()))),
    };

    _cachedIndexRef = cur;
    _cachedCatalog = IndexedCatalog(
      byPath: byPath,
      byType: byType,
      counts: counts,
      byParent: byParent,
      subdirsByParent: subdirsByParent,
    );
  }
  return _cachedCatalog!;
}

Map<String, FInfo> indexMapByPath() => currentCatalog().byPath;

Map<FType, int> indexCountsByType(List<FInfo> files) {
  if (identical(files, index.value)) {
    return currentCatalog().counts;
  }
  final counts = <FType, int>{for (final ft in FType.values) ft: 0};
  for (final f in files) {
    counts[f.type] = (counts[f.type] ?? 0) + 1;
  }
  return counts;
}

/// Resolves paths to FInfo using the O(1) in-memory index first (zero UI-thread statSync I/O).
List<FInfo> resolveIndexedFiles(Iterable<String> paths, {int? limit}) {
  final byPath = indexMapByPath();
  final out = <FInfo>[];
  for (final x in paths) {
    final hit = byPath[x];
    if (hit != null) {
      out.add(hit);
      if (limit != null && out.length >= limit) break;
    }
  }
  return out;
}

List<String>? _lastFavsListRef;
Set<String> _cachedFavsSet = const {};

Set<String> currentFavsSet() {
  final l = AppState.favs.value;
  if (!identical(l, _lastFavsListRef)) {
    _lastFavsListRef = l;
    _cachedFavsSet = l.toSet();
  }
  return _cachedFavsSet;
}

const root = '/storage/emulated/0';
const _filesChCore = MethodChannel('com.viewall/files');

class StorageVol {
  final String path;
  final String label;
  final String kind; // internal | sd | usb
  final bool isPrimary;
  final bool isRemovable;
  final bool readOnly;
  final int totalBytes;
  final int freeBytes;

  const StorageVol({
    required this.path,
    required this.label,
    required this.kind,
    required this.isPrimary,
    required this.isRemovable,
    required this.readOnly,
    required this.totalBytes,
    required this.freeBytes,
  });
}

final storageVolumes = ValueNotifier<List<StorageVol>>([
  const StorageVol(
    path: root,
    label: 'Internal Storage',
    kind: 'internal',
    isPrimary: true,
    isRemovable: false,
    readOnly: false,
    totalBytes: 0,
    freeBytes: 0,
  ),
]);

Future<List<StorageVol>> refreshVolumes() async {
  try {
    final raw = await _filesChCore.invokeMethod<List<dynamic>>('listVolumes');
    if (raw != null && raw.isNotEmpty) {
      final list = <StorageVol>[];
      for (final item in raw) {
        if (item is Map) {
          final pth = (item['path'] as String?) ?? '';
          if (pth.isEmpty) continue;
          list.add(StorageVol(
            path: pth,
            label: (item['label'] as String?) ?? p.basename(pth),
            kind: (item['kind'] as String?) ?? 'sd',
            isPrimary: item['isPrimary'] == true,
            isRemovable: item['isRemovable'] == true,
            readOnly: item['readOnly'] == true,
            totalBytes: (item['totalBytes'] as num?)?.toInt() ?? 0,
            freeBytes: (item['freeBytes'] as num?)?.toInt() ?? 0,
          ));
        }
      }
      if (list.isNotEmpty) {
        storageVolumes.value = list;
        return list;
      }
    }
  } catch (_) {}
  return storageVolumes.value;
}

StorageVol volumeForPath(String path) {
  StorageVol? best;
  for (final v in storageVolumes.value) {
    if (path == v.path || path.startsWith('${v.path}/')) {
      if (best == null || v.path.length > best.path.length) best = v;
    }
  }
  return best ?? storageVolumes.value.first;
}

String volumeRootOf(String path) => volumeForPath(path).path;

bool isVolumeRoot(String path) {
  final norm = path.replaceAll(RegExp(r'/+$'), '');
  for (final v in storageVolumes.value) {
    if (v.path.replaceAll(RegExp(r'/+$'), '') == norm) return true;
  }
  return norm == root;
}

String friendlyVolumeTitle(StorageVol v) {
  if (v.isPrimary || v.kind == 'internal') {
    return tr('ذاكرة الهاتف', 'Internal Storage');
  }
  if (v.kind == 'usb') {
    final clean = v.label.trim();
    final extra = clean.isNotEmpty && clean.toLowerCase() != 'usb' ? ' ($clean)' : '';
    return '${tr('فلاشة USB', 'USB Drive')}$extra';
  }
  final clean = v.label.trim();
  final extra = clean.isNotEmpty && !clean.toLowerCase().contains('sd') ? ' ($clean)' : '';
  return '${tr('بطاقة SD', 'SD Card')}$extra';
}

IconData volumeIcon(StorageVol v) => switch (v.kind) {
      'usb' => Icons.usb_rounded,
      'sd' => Icons.sd_card_rounded,
      _ => Icons.phone_android_rounded,
    };

/// Shared file index across all screens (internal + SD + USB).
final index = ValueNotifier<List<FInfo>?>(null);
final indexRefreshing = ValueNotifier<bool>(false);
Future<void>? _activeIndexLoad;
bool _pendingIndexRescan = false;

bool isHeicPath(String path) {
  final e = p.extension(path).toLowerCase();
  return e == '.heic' || e == '.heif';
}

final _heicDisplayCache = <String, String>{};

int _lastMediaSyncSec = 0;
Timer? _cacheSaveDebounce;

/// Resolves a HEIC/HEIF image to a cached decoded JPEG via native Android ImageDecoder.
/// Returns [path] unchanged for standard formats or when HEIC auto-decode is disabled.
Future<String> resolveHeicDisplayPath(String path, {int? maxDim}) async {
  if (!isHeicPath(path) || !AppState.heicAutoDecode.value) return path;
  final dim = (maxDim ?? AppState.heicMaxDim.value).clamp(640, 4096).toInt();
  final key = '$path::$dim';
  final cached = _heicDisplayCache[key];
  if (cached != null && File(cached).existsSync()) return cached;
  try {
    final decoded = await _filesChCore.invokeMethod<String>('decodeHeicToJpg', {
      'path': path,
      'maxDim': dim,
    });
    if (decoded != null && decoded.isNotEmpty && File(decoded).existsSync()) {
      _heicDisplayCache[key] = decoded;
      return decoded;
    }
  } catch (_) {}
  return path;
}

Future<File> _indexCacheFile() async {
  final sup = await getApplicationSupportDirectory();
  return File(p.join(sup.path, 'va_index_cache_v1.tsv'));
}

Future<void> clearIndexDiskCache() async {
  try {
    final f = await _indexCacheFile();
    if (await f.exists()) await f.delete();
  } catch (_) {}
  _heicDisplayCache.clear();
  _lastMediaSyncSec = 0;
}

List<FInfo> _parseIndexCacheIsolate(String raw) {
  final out = <FInfo>[];
  if (raw.isEmpty) return out;
  final lines = raw.split('\n');
  for (final line in lines) {
    if (line.isEmpty) continue;
    final i1 = line.indexOf('\t');
    if (i1 <= 0) continue;
    final i2 = line.indexOf('\t', i1 + 1);
    if (i2 <= i1) continue;
    final fp = line.substring(0, i1);
    final sz = int.tryParse(line.substring(i1 + 1, i2)) ?? 0;
    final ms = int.tryParse(line.substring(i2 + 1)) ?? 0;
    out.add(FInfo(fp, sz, DateTime.fromMillisecondsSinceEpoch(ms)));
  }
  return out;
}

void _scheduleSaveIndexCache(List<FInfo> files) {
  _cacheSaveDebounce?.cancel();
  _cacheSaveDebounce = Timer(const Duration(milliseconds: 500), () {
    unawaited(_saveIndexCache(files));
  });
}

Future<void> _saveIndexCache(List<FInfo> files) async {
  try {
    final f = await _indexCacheFile();
    await f.parent.create(recursive: true);
    final sb = StringBuffer();
    for (final it in files) {
      if (it.path.contains('\n') || it.path.contains('\t')) continue;
      sb
        ..write(it.path)
        ..write('\t')
        ..write(it.size)
        ..write('\t')
        ..write(it.modified.millisecondsSinceEpoch)
        ..write('\n');
    }
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(sb.toString(), flush: true);
    await tmp.rename(f.path);
  } catch (_) {}
}

/// Immediately hydrates `index` from the last verified disk cache (< 50 ms)
/// so the UI renders instantly on launch before the accurate background scan finishes.
Future<bool> loadIndexFromCacheFirst() async {
  if (!AppState.fastStartupCache.value) return false;
  if (index.value != null) return true;
  try {
    final f = await _indexCacheFile();
    if (!await f.exists()) return false;
    final raw = await f.readAsString();
    if (raw.isEmpty) return false;
    final parsed = await compute(_parseIndexCacheIsolate, raw);
    if (parsed.isNotEmpty && index.value == null) {
      index.value = parsed;
      return true;
    }
  } catch (_) {}
  return false;
}

/// Instantly removes deleted/moved paths from the in-memory index (0 ms UI latency).
void removePathsFromIndex(Iterable<String> removedPaths) {
  final cur = index.value;
  if (cur == null || cur.isEmpty) return;
  final exact = <String>{};
  final prefixes = <String>[];
  for (final rp in removedPaths) {
    final norm = rp.replaceAll(RegExp(r'/+$'), '');
    if (norm.isEmpty) continue;
    exact.add(norm);
    prefixes.add('$norm/');
  }
  final next = cur.where((f) {
    if (exact.contains(f.path)) return false;
    for (final pref in prefixes) {
      if (f.path.startsWith(pref)) return false;
    }
    return true;
  }).toList();
  if (next.length != cur.length) {
    index.value = next;
    _scheduleSaveIndexCache(next);
  }
}

/// Instantly renames a file or directory prefix inside the in-memory index (0 ms UI latency).
void renamePathInIndex(String oldPath, String newPath) {
  final cur = index.value;
  if (cur == null || cur.isEmpty) return;
  final normOld = oldPath.replaceAll(RegExp(r'/+$'), '');
  final normNew = newPath.replaceAll(RegExp(r'/+$'), '');
  if (normOld.isEmpty || normNew.isEmpty || normOld == normNew) return;
  var changed = false;
  final next = <FInfo>[];
  for (final f in cur) {
    if (f.path == normOld) {
      changed = true;
      next.add(FInfo(normNew, f.size, f.modified));
    } else if (f.path.startsWith('$normOld/')) {
      changed = true;
      next.add(FInfo('$normNew${f.path.substring(normOld.length)}', f.size, f.modified));
    } else {
      next.add(f);
    }
  }
  if (changed) {
    index.value = next;
    _scheduleSaveIndexCache(next);
  }
}

List<FInfo> _scanSingleDirFilesIsolate(Map<String, dynamic> args) {
  final dirPath = args['dir'] as String;
  final includeHidden = args['includeHidden'] == true;
  final out = <FInfo>[];
  try {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return out;
    for (final e in dir.listSync(followLinks: false)) {
      if (e is! File) continue;
      final n = p.basename(e.path);
      if (!includeHidden && n.startsWith('.')) continue;
      if (n.endsWith('.tmp') || n.contains('.va_bak_') || n.endsWith('.journal') || n.contains('.va_tmp')) continue;
      try {
        final s = e.statSync();
        out.add(FInfo(e.path, s.size, s.modified));
      } catch (_) {}
    }
  } catch (_) {}
  return out;
}

List<FInfo> _collectPathsIsolate(Map<String, dynamic> args) {
  final paths = (args['paths'] as List).cast<String>();
  final includeHidden = args['includeHidden'] == true;
  final out = <FInfo>[];
  final seen = <String>{};
  void walk(Directory d) {
    try {
      for (final e in d.listSync(followLinks: false)) {
        final n = p.basename(e.path);
        if (!includeHidden && n.startsWith('.')) continue;
        if (n.endsWith('.tmp') || n.contains('.va_bak_') || n.endsWith('.journal') || n.contains('.va_tmp')) continue;
        if (e is Directory) {
          if (_skipNoisyDirs.contains(n.toLowerCase())) continue;
          walk(e);
        } else if (e is File && seen.add(e.path)) {
          try {
            final s = e.statSync();
            out.add(FInfo(e.path, s.size, s.modified));
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
  for (final raw in paths) {
    final norm = raw.replaceAll(RegExp(r'/+$'), '');
    if (norm.isEmpty) continue;
    final t = FileSystemEntity.typeSync(norm, followLinks: false);
    if (t == FileSystemEntityType.directory) {
      walk(Directory(norm));
    } else if (t == FileSystemEntityType.file && seen.add(norm)) {
      try {
        final s = File(norm).statSync();
        out.add(FInfo(norm, s.size, s.modified));
      } catch (_) {}
    }
  }
  return out;
}

/// Scans only a single directory off-thread and patches `index` immediately (<20 ms).
Future<void> refreshDirectoryInIndex(String dirPath) async {
  final norm = dirPath.replaceAll(RegExp(r'/+$'), '');
  if (norm.isEmpty) return;
  final fresh = await compute(_scanSingleDirFilesIsolate, {
    'dir': norm,
    'includeHidden': AppState.showHiddenFiles.value,
  });
  final cur = index.value;
  if (cur == null) return;
  final byPath = <String, FInfo>{};
  for (final f in cur) {
    if (p.dirname(f.path) == norm) continue;
    byPath[f.path] = f;
  }
  for (final f in fresh) {
    byPath[f.path] = f;
  }
  final next = byPath.values.toList();
  index.value = next;
  _scheduleSaveIndexCache(next);
}

/// Merges newly created/extracted files or folders into `index` immediately (<25 ms).
Future<void> upsertPathsInIndex(Iterable<String> paths) async {
  final list = paths.where((e) => e.trim().isNotEmpty).toList();
  if (list.isEmpty) return;
  final fresh = await compute(_collectPathsIsolate, {
    'paths': list,
    'includeHidden': AppState.showHiddenFiles.value,
  });
  if (fresh.isEmpty) return;
  final cur = index.value ?? const <FInfo>[];
  final byPath = <String, FInfo>{for (final f in cur) f.path: f};
  for (final f in fresh) {
    byPath[f.path] = f;
  }
  final next = byPath.values.toList();
  index.value = next;
  _scheduleSaveIndexCache(next);
}

Future<void>? _activeDeltaLoad;

/// Ultra-fast incremental refresh: queries only MediaStore files modified since last sync
/// plus the currently open directory, typically finishing in <150 ms.
Future<void> quickDeltaRefresh({String? activeDir}) async {
  if (_activeDeltaLoad != null) return _activeDeltaLoad!;
  if (index.value == null || _lastMediaSyncSec <= 0) {
    return loadIndex(silent: true);
  }
  final job = () async {
    indexRefreshing.value = true;
    try {
      final sinceSec = (_lastMediaSyncSec - 10).clamp(0, 9999999999).toInt();
      final mediaFuture = _filesChCore
          .invokeMethod<List<dynamic>>('listMediaStoreFiles', {'modifiedAfterSec': sinceSec})
          .catchError((_) => null);
      final dirFuture = (activeDir != null && activeDir.isNotEmpty)
          ? refreshDirectoryInIndex(activeDir)
          : Future<void>.value();

      final raw = await mediaFuture;
      await dirFuture;
      if (raw != null && raw.isNotEmpty) {
        final cur = index.value ?? const <FInfo>[];
        final byPath = <String, FInfo>{for (final f in cur) f.path: f};
        var changed = false;
        for (final item in raw) {
          if (item is Map) {
            final fp = (item['path'] as String?) ?? '';
            if (fp.isEmpty) continue;
            final low = fp.toLowerCase();
            if (low.contains('/.recentlydeleted/') || low.contains('/.viewalltrash/')) continue;
            final sz = (item['size'] as num?)?.toInt() ?? 0;
            final ms = (item['modifiedMs'] as num?)?.toInt() ?? 0;
            final prev = byPath[fp];
            if (prev == null || prev.size != sz || prev.modified.millisecondsSinceEpoch != ms) {
              byPath[fp] = FInfo(fp, sz, DateTime.fromMillisecondsSinceEpoch(ms));
              changed = true;
            }
          }
        }
        if (changed) {
          final next = byPath.values.toList();
          index.value = next;
          _scheduleSaveIndexCache(next);
        }
      }
      _lastMediaSyncSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    } finally {
      indexRefreshing.value = false;
    }
  }();
  _activeDeltaLoad = job;
  try {
    await job;
  } finally {
    _activeDeltaLoad = null;
  }
}

Future<void> loadIndex({bool silent = false}) async {
  if (_activeIndexLoad != null) {
    _pendingIndexRescan = true;
    return _activeIndexLoad!;
  }
  final job = _runLoadIndex(silent: silent);
  _activeIndexLoad = job;
  try {
    await job;
  } finally {
    _activeIndexLoad = null;
    if (_pendingIndexRescan) {
      _pendingIndexRescan = false;
      unawaited(loadIndex(silent: true));
    }
  }
}

Future<void> _runLoadIndex({required bool silent}) async {
  if (index.value == null && AppState.fastStartupCache.value) {
    await loadIndexFromCacheFirst();
  }
  if (!silent && index.value == null) index.value = null;
  indexRefreshing.value = true;
  try {
    final vols = await refreshVolumes();
    final roots = <String>[
      ...vols.map((v) => v.path),
      ...AppState.extraScanDirs.value.where((d) => d.trim().isNotEmpty),
    ];
    if (roots.isEmpty) roots.add(root);

    final scanStartedSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final scanFuture = scanAllVolumesParallel(
      roots: roots,
      includeHidden: AppState.showHiddenFiles.value,
      includeAndroidData: AppState.includeAndroidDataInScan.value,
      workers: AppState.parallelScanWorkers.value,
    );
    final mediaStoreFuture = _filesChCore
        .invokeMethod<List<dynamic>>('listMediaStoreFiles')
        .catchError((_) => null);

    final scanned = await scanFuture;
    final raw = await mediaStoreFuture;
    final seen = <String>{for (final f in scanned) f.path};
    final merged = <FInfo>[...scanned];

    if (raw != null && raw.isNotEmpty) {
      for (final item in raw) {
        if (item is Map) {
          final fp = (item['path'] as String?) ?? '';
          if (fp.isEmpty || !seen.add(fp)) continue;
          final low = fp.toLowerCase();
          if (low.contains('/.recentlydeleted/') || low.contains('/.viewalltrash/')) continue;
          final sz = (item['size'] as num?)?.toInt() ?? 0;
          final ms = (item['modifiedMs'] as num?)?.toInt() ?? 0;
          merged.add(FInfo(fp, sz, DateTime.fromMillisecondsSinceEpoch(ms)));
        }
      }
    }
    _lastMediaSyncSec = scanStartedSec;
    index.value = merged;
    _scheduleSaveIndexCache(merged);
  } finally {
    indexRefreshing.value = false;
  }
}

FInfo infoOf(String path) {
  try {
    final s = File(path).statSync();
    return FInfo(path, s.size, s.modified);
  } catch (_) {
    return FInfo(path, 0, DateTime.fromMillisecondsSinceEpoch(0));
  }
}

/// Top-level so it can run in an isolate via compute().
List<FInfo> scanAll(String dir) => scanAllVolumes([dir]);

const _skipNoisyDirs = <String>{
  '.nomedia',
  '.thumbs',
  '.shared',
  '.stickerthumbs',
  '.links',
  '.trash',
  'cache',
  '.cache',
  'code_cache',
  '.thumbnails',
  '.recentlydeleted',
  '.viewalltrash',
};

List<FInfo> _scanSubtreesIsolate(Map<String, dynamic> cfg) {
  final targets = (cfg['targets'] as List).cast<String>();
  final includeHidden = cfg['includeHidden'] == true;
  final includeAndroidData = cfg['includeAndroidData'] != false;
  final out = <FInfo>[];
  final seen = <String>{};
  final visitedDirs = <String>{};

  void walk(Directory d, String normRoot) {
    if (!visitedDirs.add(d.path)) return;
    final androidDir = '$normRoot/Android';
    final androidMedia = '$androidDir/media';
    final androidData = '$androidDir/data';
    final androidObb = '$androidDir/obb';
    try {
      for (final e in d.listSync(followLinks: false)) {
        final n = p.basename(e.path);
        final lowerN = n.toLowerCase();
        if (!includeHidden && n.startsWith('.')) continue;
        if (n.endsWith('.tmp') ||
            n.contains('.va_bak_') ||
            n.endsWith('.journal') ||
            n.contains('.va_tmp')) {
          continue;
        }
        if (e is Directory) {
          if (_skipNoisyDirs.contains(lowerN)) continue;
          final ep = e.path;
          if (!includeAndroidData) {
            if (ep == androidData || ep == androidObb) continue;
            if (ep.startsWith('$androidDir/') &&
                ep != androidMedia &&
                !ep.startsWith('$androidMedia/')) {
              continue;
            }
          }
          walk(e, normRoot);
        } else if (e is File) {
          if (seen.add(e.path)) {
            try {
              final s = e.statSync();
              out.add(FInfo(e.path, s.size, s.modified));
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  for (final raw in targets) {
    final idx = raw.indexOf('||');
    final normRoot = idx > 0 ? raw.substring(0, idx) : raw;
    final dirPath = idx > 0 ? raw.substring(idx + 2) : raw;
    walk(Directory(dirPath), normRoot);
  }
  return out;
}

/// Parallel multi-isolate scanner across top-level folders of every mounted volume.
Future<List<FInfo>> scanAllVolumesParallel({
  required List<String> roots,
  bool includeHidden = false,
  bool includeAndroidData = true,
  int workers = 4,
}) async {
  final uniqueRoots = <String>[];
  for (final r in roots) {
    final norm = r.replaceAll(RegExp(r'/+$'), '');
    if (norm.isNotEmpty && !uniqueRoots.contains(norm)) uniqueRoots.add(norm);
  }
  final workerCount = workers.clamp(1, 6).toInt();
  if (workerCount <= 1) {
    return compute(scanAllVolumes, uniqueRoots);
  }

  final directFiles = <FInfo>[];
  final subtrees = <String>[];
  for (final normRoot in uniqueRoots) {
    final androidDir = '$normRoot/Android';
    final androidMedia = '$androidDir/media';
    final androidData = '$androidDir/data';
    final androidObb = '$androidDir/obb';
    try {
      for (final e in Directory(normRoot).listSync(followLinks: false)) {
        final n = p.basename(e.path);
        if (!includeHidden && n.startsWith('.')) continue;
        if (n.endsWith('.tmp') || n.contains('.va_bak_') || n.endsWith('.journal') || n.contains('.va_tmp')) continue;
        if (e is File) {
          try {
            final s = e.statSync();
            directFiles.add(FInfo(e.path, s.size, s.modified));
          } catch (_) {}
        } else if (e is Directory) {
          if (_skipNoisyDirs.contains(n.toLowerCase())) continue;
          if (e.path == androidDir) {
            if (Directory(androidMedia).existsSync()) subtrees.add('$normRoot||$androidMedia');
            if (includeAndroidData) {
              if (Directory(androidData).existsSync()) subtrees.add('$normRoot||$androidData');
              if (Directory(androidObb).existsSync()) subtrees.add('$normRoot||$androidObb');
            }
            continue;
          }
          subtrees.add('$normRoot||${e.path}');
        }
      }
    } catch (_) {
      subtrees.add('$normRoot||$normRoot');
    }
  }

  if (subtrees.isEmpty) return directFiles;
  final bucketCount = workerCount.clamp(1, subtrees.length).toInt();
  final buckets = List<List<String>>.generate(bucketCount, (_) => <String>[]);
  for (var i = 0; i < subtrees.length; i++) {
    buckets[i % bucketCount].add(subtrees[i]);
  }

  final results = await Future.wait([
    for (final bucket in buckets)
      Isolate.run(() => _scanSubtreesIsolate({
            'targets': bucket,
            'includeHidden': includeHidden,
            'includeAndroidData': includeAndroidData,
          })),
  ]);

  final seen = <String>{for (final f in directFiles) f.path};
  final merged = <FInfo>[...directFiles];
  for (final chunk in results) {
    for (final f in chunk) {
      if (seen.add(f.path)) merged.add(f);
    }
  }
  return merged;
}

List<FInfo> scanAllVolumes(List<String> roots) {
  return _scanSubtreesIsolate({
    'targets': [
      for (final r in roots) r.replaceAll(RegExp(r'/+$'), ''),
    ].where((e) => e.isNotEmpty).toSet().toList(),
    'includeHidden': false,
    'includeAndroidData': true,
  });
}

// ───────────────────────── Responsive / Tablet Helpers ─────────────────────────

bool isTablet(BuildContext c) => MediaQuery.sizeOf(c).shortestSide >= 600;
bool isWideScreen(BuildContext c) => MediaQuery.sizeOf(c).width >= 720;
int adaptiveCols(double width, {double tileWidth = 128, int min = 2, int max = 8}) =>
    (width / tileWidth).floor().clamp(min, max).toInt();

enum SortBy { name, date, size, type, location }

String locationSortKey(String path) {
  final vol = volumeForPath(path);
  final idx = storageVolumes.value.indexWhere((v) => v.path == vol.path);
  final ord = (idx < 0 ? 99 : idx).toString().padLeft(2, '0');
  return '$ord:${p.dirname(path).toLowerCase()}:${p.basename(path).toLowerCase()}';
}

List<T> sortItems<T>(List<T> l, SortBy s, bool asc, String Function(T) name,
    DateTime Function(T) date, int Function(T) size, FType Function(T) type,
    {String Function(T)? location}) {
  final r = [...l];
  r.sort((a, b) {
    final c = switch (s) {
      SortBy.name => name(a).toLowerCase().compareTo(name(b).toLowerCase()),
      SortBy.date => date(a).compareTo(date(b)),
      SortBy.size => size(a).compareTo(size(b)),
      SortBy.type => type(a).index.compareTo(type(b).index),
      SortBy.location => (location ?? name)(a).toLowerCase().compareTo((location ?? name)(b).toLowerCase()),
    };
    return asc ? c : -c;
  });
  return r;
}

String fmtSize(int b) {
  if (b < 1024) return '$b B';
  if (b < 1048576) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1073741824) return '${(b / 1048576).toStringAsFixed(1)} MB';
  return '${(b / 1073741824).toStringAsFixed(2)} GB';
}

enum PdfSaveMode { ask, same, copy }
enum BarDock { top, bottom, right, left }
enum StylusMode { navigate, selectText, write, highlight, eraser, laser, note }

/// Enables smooth S Pen / stylus / mouse dragging across every scrollable widget in the app.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };
}

const kDefaultFolderColor = Color(0xFFF59E0B);

const kFolderColorPresets = <(Color, String, String)>[
  (Color(0xFFF59E0B), 'كهرماني ذهبي', 'Classic Amber'),
  (Color(0xFF1E88E5), 'أزرق ملكي', 'Royal Blue'),
  (Color(0xFF00ACC1), 'سماوي', 'Sky Cyan'),
  (Color(0xFF2E7D32), 'أخضر زمردي', 'Emerald Green'),
  (Color(0xFF00897B), 'تركواز داكن', 'Deep Teal'),
  (Color(0xFF7B1FA2), 'بنفسجي', 'Vivid Purple'),
  (Color(0xFF3949AB), 'نيلي', 'Indigo'),
  (Color(0xFFD81B60), 'وردي', 'Rose Pink'),
  (Color(0xFFD32F2F), 'أحمر قرمزي', 'Crimson Red'),
  (Color(0xFF546E7A), 'رمادي أزرق', 'Slate Grey'),
];

enum PdfViewLayout { verticalContinuous, horizontalBook, horizontalContinuous, twoPageSpread }

enum PdfReadingTheme { normal, night, sepia, highContrast, eyeGreen }

enum CreateFabStyle { smallPlus, miniPill, regularPlus, extendedPill, hidden }

enum CreateFabShape { circle, roundedSquare, stadium, diamond }

enum CreateFabPosition { end, start, center }

/// App-wide persisted state.
class AppState {
  static const _fileSavePrefix = 'pdfSaveFile:';
  static late SharedPreferences prefs;
  static final theme = ValueNotifier<ThemeMode>(ThemeMode.system);
  static final lang = ValueNotifier<String>('ar');
  static final lock = ValueNotifier<bool>(false);
  static final favs = ValueNotifier<List<String>>([]);
  static final recents = ValueNotifier<List<String>>([]);
  static final sortBy = ValueNotifier<SortBy>(SortBy.date);
  static final asc = ValueNotifier<bool>(false);
  static final pdfSaveMode = ValueNotifier<PdfSaveMode>(PdfSaveMode.ask);
  static final autoSavePdf = ValueNotifier<bool>(true);
  static final vectorPdfSave = ValueNotifier<bool>(true);
  static final pdfViewLayout = ValueNotifier<PdfViewLayout>(PdfViewLayout.verticalContinuous);
  static final pdfReadingTheme = ValueNotifier<PdfReadingTheme>(PdfReadingTheme.normal);
  static final pdfLockHorizontal = ValueNotifier<bool>(false);
  static final pdfTwoPageCover = ValueNotifier<bool>(true);
  static final alwaysAskSaveDir = ValueNotifier<bool>(false);
  static final pinnedSaveDirs = ValueNotifier<List<String>>([]);
  static final recentSaveDirs = ValueNotifier<List<String>>([]);
  static final confirmCommands = ValueNotifier<bool>(false);
  static final scrollbarAlways = ValueNotifier<bool>(false);
  static final filesGridView = ValueNotifier<bool>(false);
  static final showHiddenFiles = ValueNotifier<bool>(false);
  static final fontScale = ValueNotifier<double>(1.0);
  static final thumbSize = ValueNotifier<double>(62.0);
  static final hideThumbYellowBorder = ValueNotifier<bool>(true);
  static final cleanFolderIcon = ValueNotifier<bool>(false);
  static final folderColor = ValueNotifier<Color>(kDefaultFolderColor);
  static final defaultStylusMode = ValueNotifier<StylusMode>(StylusMode.navigate);
  static final stylusPalmRejection = ValueNotifier<bool>(true);
  static final stylusPressure = ValueNotifier<bool>(true);
  static final stylusSideButtonEraser = ValueNotifier<bool>(true);
  static final stylusHoverCursor = ValueNotifier<bool>(true);
  static final categoryByFolder = ValueNotifier<bool>(true);
  static final pdfBarDock = ValueNotifier<BarDock>(BarDock.top);
  static final editBarDock = ValueNotifier<BarDock>(BarDock.bottom);
  static final tapPdfFullscreen = ValueNotifier<bool>(true);
  static final createFabStyle = ValueNotifier<CreateFabStyle>(CreateFabStyle.smallPlus);
  static final createFabShape = ValueNotifier<CreateFabShape>(CreateFabShape.circle);
  static final createFabPosition = ValueNotifier<CreateFabPosition>(CreateFabPosition.end);
  static final officeOpenInEdit = ValueNotifier<bool>(false);
  static final wordPrintLayout = ValueNotifier<bool>(false);
  static final excelDirectionMode = ValueNotifier<int>(0); // 0=auto, 1=rtl, 2=ltr
  static final autoSaveOffice = ValueNotifier<bool>(true);
  static final extraScanDirs = ValueNotifier<List<String>>([]);
  static final preserveScrollOnBack = ValueNotifier<bool>(true);
  static final showQuickJumpButtons = ValueNotifier<bool>(true);
  static final videoNextAfterDelete = ValueNotifier<bool>(true);
  static final videoSeekSeconds = ValueNotifier<int>(10);
  static final videoControlsLtr = ValueNotifier<bool>(true);
  static final useTrashOnDelete = ValueNotifier<bool>(true);
  static final trashRetentionDays = ValueNotifier<int>(30);
  // Navigation & Scrollbar (v2.3)
  static final scrollbarEnabled = ValueNotifier<bool>(true);
  static final scrollbarSide = ValueNotifier<int>(0); // 0=auto, 1=right, 2=left
  static final scrollbarThumbScale = ValueNotifier<double>(1.25);
  static final scrollbarShowBubble = ValueNotifier<bool>(true);
  static final appNavPosition = ValueNotifier<int>(0); // 0=auto, 1=bottom, 2=right, 3=left
  static final quickJumpSide = ValueNotifier<int>(0); // 0=same as scrollbar, 1=right, 2=left
  static final selectionPreviewEnabled = ValueNotifier<bool>(true);
  static final pinScrollOnSelect = ValueNotifier<bool>(true);
  // Performance, Indexing & Full Folder Access (v2.3)
  static final includeAndroidDataInScan = ValueNotifier<bool>(true);
  static final fastStartupCache = ValueNotifier<bool>(true);
  static final autoRefreshOnResume = ValueNotifier<bool>(true);
  static final instantIncrementalRefresh = ValueNotifier<bool>(true);
  static final parallelScanWorkers = ValueNotifier<int>(4);
  static final thumbConcurrency = ValueNotifier<int>(4);
  static final asyncFolderCounts = ValueNotifier<bool>(true);
  // PDF Multi-Tabs (v2.3)
  static final pdfMultiTabsEnabled = ValueNotifier<bool>(true);
  static final pdfRememberOpenTabs = ValueNotifier<bool>(true);
  static final pdfAlwaysShowTabBar = ValueNotifier<bool>(true);
  static final pdfShowOpenTabsBanner = ValueNotifier<bool>(true);
  static final pdfKeepAliveTabs = ValueNotifier<int>(3);
  // Video, HEIC, Office Zoom & Archives (v2.3)
  static final videoDoubleTapSeek = ValueNotifier<bool>(true);
  static final videoFastHardwareSeek = ValueNotifier<bool>(true);
  static final heicAutoDecode = ValueNotifier<bool>(true);
  static final heicMaxDim = ValueNotifier<int>(2560);
  static final excelAllowOverviewZoom = ValueNotifier<bool>(true);
  static final excelAutoFitOnOpen = ValueNotifier<bool>(false);
  static final archiveDefaultExtractMode = ValueNotifier<int>(0); // 0=new folder, 1=ask, 2=here
  static final archiveOpenFolderAfterExtract = ValueNotifier<bool>(true);
  static final archiveAvoidDoubleFolder = ValueNotifier<bool>(true);
  static const defaultEditToolsOrder = <String>[
    'pan', 'select', 'text', 'pen', 'highlight', 'underline', 'strikeout', 'redact',
    'note', 'add_img', 'add_page', 'whiteout', 'eraser', 'shape', 'sign', 'stamp',
  ];
  static const defaultPdfMenuOrder = <String>[
    'annotate', 'save_as', 'spen', 'view_mode', 'tabs_split', 'add_img', 'add_page', 'organize',
    'ocr', 'crop', 'forms', 'ann_summary', 'extract', 'watermark', 'numbers',
    'split', 'compress', 'images', 'lock_pdf', 'unlock', 'redact', 'flatten',
    'print', 'metadata', 'panel', 'night', 'goto', 'bookmark', 'tts', 'fav', 'share', 'tools',
  ];
  static const defaultPdfHubOrder = <String>[
    'new_pdf', 'annotate', 'scanner', 'ocr', 'doc_to_pdf', 'add_img', 'add_page', 'organize',
    'merge', 'split', 'crop', 'compress', 'images', 'from_img', 'forms',
    'watermark', 'numbers', 'extract', 'lock_pdf', 'unlock', 'redact', 'flatten',
    'print', 'metadata',
  ];
  static final editToolsOrder = ValueNotifier<List<String>>([...defaultEditToolsOrder]);
  static final pdfMenuOrder = ValueNotifier<List<String>>([...defaultPdfMenuOrder]);
  static final pdfHubOrder = ValueNotifier<List<String>>([...defaultPdfHubOrder]);
  static final hiddenEditTools = ValueNotifier<Set<String>>({});
  static final hiddenPdfMenuTools = ValueNotifier<Set<String>>({});
  static final hiddenPdfHubTools = ValueNotifier<Set<String>>({});
  static final filePrefsRev = ValueNotifier<int>(0);
  static final fileRev = ValueNotifier<int>(0);
  static final _revs = <String, int>{};

  static List<String> _normalizeOrder(List<String>? saved, List<String> defaults) {
    if (saved == null || saved.isEmpty) return [...defaults];
    final valid = defaults.toSet();
    final out = <String>[];
    for (final id in saved) {
      if (valid.contains(id) && !out.contains(id)) out.add(id);
    }
    for (final id in defaults) {
      if (!out.contains(id)) out.add(id);
    }
    return out;
  }

  static Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    final themeIdx = prefs.getInt('theme') ?? 0;
    theme.value = ThemeMode.values[themeIdx.clamp(0, ThemeMode.values.length - 1)];
    lang.value = prefs.getString('lang') ?? 'ar';
    lock.value = prefs.getBool('lock') ?? false;
    favs.value = prefs.getStringList('favs') ?? [];
    recents.value = prefs.getStringList('recents') ?? [];
    final sortIdx = prefs.getInt('sort') ?? 1;
    sortBy.value = SortBy.values[sortIdx.clamp(0, SortBy.values.length - 1)];
    asc.value = prefs.getBool('asc') ?? false;
    final saveIdx = prefs.getInt('pdfSaveMode') ?? 0;
    pdfSaveMode.value = PdfSaveMode.values[saveIdx.clamp(0, PdfSaveMode.values.length - 1)];
    autoSavePdf.value = prefs.getBool('autoSavePdf') ?? true;
    vectorPdfSave.value = prefs.getBool('vectorPdfSave') ?? true;
    final layIdx = prefs.getInt('pdfViewLayout') ?? 0;
    pdfViewLayout.value = PdfViewLayout.values[layIdx.clamp(0, PdfViewLayout.values.length - 1)];
    final rtIdx = prefs.getInt('pdfReadingTheme') ?? 0;
    pdfReadingTheme.value = PdfReadingTheme.values[rtIdx.clamp(0, PdfReadingTheme.values.length - 1)];
    pdfLockHorizontal.value = prefs.getBool('pdfLockHorizontal') ?? false;
    pdfTwoPageCover.value = prefs.getBool('pdfTwoPageCover') ?? true;
    alwaysAskSaveDir.value = prefs.getBool('alwaysAskSaveDir') ?? false;
    pinnedSaveDirs.value = prefs.getStringList('pinnedSaveDirs') ?? [];
    recentSaveDirs.value = prefs.getStringList('recentSaveDirs') ?? [];
    confirmCommands.value = prefs.getBool('confirmCommands') ?? false;
    scrollbarAlways.value = prefs.getBool('scrollbarAlways') ?? false;
    filesGridView.value = prefs.getBool('filesGridView') ?? false;
    showHiddenFiles.value = prefs.getBool('showHiddenFiles') ?? false;
    fontScale.value = (prefs.getDouble('fontScale') ?? 1.0).clamp(0.80, 1.45);
    thumbSize.value = (prefs.getDouble('thumbSize') ?? 62.0).clamp(44.0, 104.0);
    hideThumbYellowBorder.value = prefs.getBool('hideThumbYellowBorder') ?? true;
    cleanFolderIcon.value = prefs.getBool('cleanFolderIcon') ?? false;
    final fc = prefs.getInt('folderColor');
    folderColor.value = fc != null ? Color(fc) : kDefaultFolderColor;
    final smIdx = prefs.getInt('defaultStylusMode') ?? StylusMode.navigate.index;
    defaultStylusMode.value = StylusMode.values[smIdx.clamp(0, StylusMode.values.length - 1)];
    stylusPalmRejection.value = prefs.getBool('stylusPalmRejection') ?? true;
    stylusPressure.value = prefs.getBool('stylusPressure') ?? true;
    stylusSideButtonEraser.value = prefs.getBool('stylusSideButtonEraser') ?? true;
    stylusHoverCursor.value = prefs.getBool('stylusHoverCursor') ?? true;
    categoryByFolder.value = prefs.getBool('categoryByFolder') ?? true;
    final pDockIdx = prefs.getInt('pdfBarDock') ?? BarDock.top.index;
    pdfBarDock.value = BarDock.values[pDockIdx.clamp(0, BarDock.values.length - 1)];
    final eDockIdx = prefs.getInt('editBarDock') ?? BarDock.bottom.index;
    editBarDock.value = BarDock.values[eDockIdx.clamp(0, BarDock.values.length - 1)];
    tapPdfFullscreen.value = prefs.getBool('tapPdfFullscreen') ?? true;
    final fabStIdx = prefs.getInt('createFabStyle') ?? CreateFabStyle.smallPlus.index;
    createFabStyle.value = CreateFabStyle.values[fabStIdx.clamp(0, CreateFabStyle.values.length - 1)];
    final fabShIdx = prefs.getInt('createFabShape') ?? CreateFabShape.circle.index;
    createFabShape.value = CreateFabShape.values[fabShIdx.clamp(0, CreateFabShape.values.length - 1)];
    final fabPosIdx = prefs.getInt('createFabPosition') ?? CreateFabPosition.end.index;
    createFabPosition.value = CreateFabPosition.values[fabPosIdx.clamp(0, CreateFabPosition.values.length - 1)];
    officeOpenInEdit.value = prefs.getBool('officeOpenInEdit') ?? false;
    wordPrintLayout.value = prefs.getBool('wordPrintLayout') ?? false;
    excelDirectionMode.value = (prefs.getInt('excelDirectionMode') ?? 0).clamp(0, 2);
    autoSaveOffice.value = prefs.getBool('autoSaveOffice') ?? true;
    extraScanDirs.value = prefs.getStringList('extraScanDirs') ?? [];
    preserveScrollOnBack.value = prefs.getBool('preserveScrollOnBack') ?? true;
    showQuickJumpButtons.value = prefs.getBool('showQuickJumpButtons') ?? true;
    videoNextAfterDelete.value = prefs.getBool('videoNextAfterDelete') ?? true;
    videoSeekSeconds.value = (prefs.getInt('videoSeekSeconds') ?? 10).clamp(1, 120);
    videoControlsLtr.value = prefs.getBool('videoControlsLtr') ?? true;
    useTrashOnDelete.value = prefs.getBool('useTrashOnDelete') ?? true;
    trashRetentionDays.value = (prefs.getInt('trashRetentionDays') ?? 30).clamp(0, 365).toInt();
    // Navigation & Scrollbar (v2.3)
    scrollbarEnabled.value = prefs.getBool('scrollbarEnabled') ?? true;
    scrollbarSide.value = (prefs.getInt('scrollbarSide') ?? 0).clamp(0, 2).toInt();
    scrollbarThumbScale.value = (prefs.getDouble('scrollbarThumbScale') ?? 1.25).clamp(0.85, 1.75).toDouble();
    scrollbarShowBubble.value = prefs.getBool('scrollbarShowBubble') ?? true;
    appNavPosition.value = (prefs.getInt('appNavPosition') ?? 0).clamp(0, 3).toInt();
    quickJumpSide.value = (prefs.getInt('quickJumpSide') ?? 0).clamp(0, 2).toInt();
    selectionPreviewEnabled.value = prefs.getBool('selectionPreviewEnabled') ?? true;
    pinScrollOnSelect.value = prefs.getBool('pinScrollOnSelect') ?? true;
    // Performance, Indexing & Full Folder Access (v2.3)
    includeAndroidDataInScan.value = prefs.getBool('includeAndroidDataInScan') ?? true;
    fastStartupCache.value = prefs.getBool('fastStartupCache') ?? true;
    autoRefreshOnResume.value = prefs.getBool('autoRefreshOnResume') ?? true;
    instantIncrementalRefresh.value = prefs.getBool('instantIncrementalRefresh') ?? true;
    parallelScanWorkers.value = (prefs.getInt('parallelScanWorkers') ?? 4).clamp(1, 6).toInt();
    thumbConcurrency.value = (prefs.getInt('thumbConcurrency') ?? 4).clamp(2, 8).toInt();
    asyncFolderCounts.value = prefs.getBool('asyncFolderCounts') ?? true;
    // PDF Multi-Tabs (v2.3)
    pdfMultiTabsEnabled.value = prefs.getBool('pdfMultiTabsEnabled') ?? true;
    pdfRememberOpenTabs.value = prefs.getBool('pdfRememberOpenTabs') ?? true;
    pdfAlwaysShowTabBar.value = prefs.getBool('pdfAlwaysShowTabBar') ?? true;
    pdfShowOpenTabsBanner.value = prefs.getBool('pdfShowOpenTabsBanner') ?? true;
    pdfKeepAliveTabs.value = (prefs.getInt('pdfKeepAliveTabs') ?? 3).clamp(1, 5).toInt();
    // Video, HEIC, Office Zoom & Archives (v2.3)
    videoDoubleTapSeek.value = prefs.getBool('videoDoubleTapSeek') ?? true;
    videoFastHardwareSeek.value = prefs.getBool('videoFastHardwareSeek') ?? true;
    heicAutoDecode.value = prefs.getBool('heicAutoDecode') ?? true;
    heicMaxDim.value = (prefs.getInt('heicMaxDim') ?? 2560).clamp(640, 4096).toInt();
    excelAllowOverviewZoom.value = prefs.getBool('excelAllowOverviewZoom') ?? true;
    excelAutoFitOnOpen.value = prefs.getBool('excelAutoFitOnOpen') ?? false;
    archiveDefaultExtractMode.value = (prefs.getInt('archiveDefaultExtractMode') ?? 0).clamp(0, 2).toInt();
    archiveOpenFolderAfterExtract.value = prefs.getBool('archiveOpenFolderAfterExtract') ?? true;
    archiveAvoidDoubleFolder.value = prefs.getBool('archiveAvoidDoubleFolder') ?? true;

    editToolsOrder.value = _normalizeOrder(prefs.getStringList('editToolsOrder'), defaultEditToolsOrder);
    pdfMenuOrder.value = _normalizeOrder(prefs.getStringList('pdfMenuOrder'), defaultPdfMenuOrder);
    pdfHubOrder.value = _normalizeOrder(prefs.getStringList('pdfHubOrder'), defaultPdfHubOrder);
    hiddenEditTools.value = (prefs.getStringList('hiddenEditTools') ?? const []).toSet();
    hiddenPdfMenuTools.value = (prefs.getStringList('hiddenPdfMenuTools') ?? const []).toSet();
    hiddenPdfHubTools.value = (prefs.getStringList('hiddenPdfHubTools') ?? const []).toSet();

    PdfTabsSession.init();
  }

  // Navigation & Scrollbar mutators (v2.3)
  static void setScrollbarEnabled(bool v) { scrollbarEnabled.value = v; prefs.setBool('scrollbarEnabled', v); }
  static void setScrollbarSide(int v) { final c = v.clamp(0, 2).toInt(); scrollbarSide.value = c; prefs.setInt('scrollbarSide', c); }
  static void setScrollbarThumbScale(double v) { final c = v.clamp(0.85, 1.75).toDouble(); scrollbarThumbScale.value = c; prefs.setDouble('scrollbarThumbScale', c); }
  static void setScrollbarShowBubble(bool v) { scrollbarShowBubble.value = v; prefs.setBool('scrollbarShowBubble', v); }
  static void setAppNavPosition(int v) { final c = v.clamp(0, 3).toInt(); appNavPosition.value = c; prefs.setInt('appNavPosition', c); }
  static void setQuickJumpSide(int v) { final c = v.clamp(0, 2).toInt(); quickJumpSide.value = c; prefs.setInt('quickJumpSide', c); }
  static void setSelectionPreviewEnabled(bool v) { selectionPreviewEnabled.value = v; prefs.setBool('selectionPreviewEnabled', v); }
  static void setPinScrollOnSelect(bool v) { pinScrollOnSelect.value = v; prefs.setBool('pinScrollOnSelect', v); }

  // Performance & Full Folder Access mutators (v2.3)
  static void setIncludeAndroidDataInScan(bool v) { includeAndroidDataInScan.value = v; prefs.setBool('includeAndroidDataInScan', v); }
  static void setFastStartupCache(bool v) { fastStartupCache.value = v; prefs.setBool('fastStartupCache', v); }
  static void setAutoRefreshOnResume(bool v) { autoRefreshOnResume.value = v; prefs.setBool('autoRefreshOnResume', v); }
  static void setInstantIncrementalRefresh(bool v) { instantIncrementalRefresh.value = v; prefs.setBool('instantIncrementalRefresh', v); }
  static void setParallelScanWorkers(int v) { final c = v.clamp(1, 6).toInt(); parallelScanWorkers.value = c; prefs.setInt('parallelScanWorkers', c); }
  static void setThumbConcurrency(int v) { final c = v.clamp(2, 8).toInt(); thumbConcurrency.value = c; prefs.setInt('thumbConcurrency', c); }
  static void setAsyncFolderCounts(bool v) { asyncFolderCounts.value = v; prefs.setBool('asyncFolderCounts', v); }

  // PDF Multi-Tabs mutators (v2.3)
  static void setPdfMultiTabsEnabled(bool v) { pdfMultiTabsEnabled.value = v; prefs.setBool('pdfMultiTabsEnabled', v); }
  static void setPdfRememberOpenTabs(bool v) { pdfRememberOpenTabs.value = v; prefs.setBool('pdfRememberOpenTabs', v); PdfTabsSession.syncRememberPreference(v); }
  static void setPdfAlwaysShowTabBar(bool v) { pdfAlwaysShowTabBar.value = v; prefs.setBool('pdfAlwaysShowTabBar', v); }
  static void setPdfShowOpenTabsBanner(bool v) { pdfShowOpenTabsBanner.value = v; prefs.setBool('pdfShowOpenTabsBanner', v); }
  static void setPdfKeepAliveTabs(int v) { final c = v.clamp(1, 5).toInt(); pdfKeepAliveTabs.value = c; prefs.setInt('pdfKeepAliveTabs', c); }

  // Video, HEIC, Office Zoom & Archives mutators (v2.3)
  static void setVideoDoubleTapSeek(bool v) { videoDoubleTapSeek.value = v; prefs.setBool('videoDoubleTapSeek', v); }
  static void setVideoFastHardwareSeek(bool v) { videoFastHardwareSeek.value = v; prefs.setBool('videoFastHardwareSeek', v); }
  static void setHeicAutoDecode(bool v) { heicAutoDecode.value = v; prefs.setBool('heicAutoDecode', v); }
  static void setHeicMaxDim(int v) { final c = v.clamp(640, 4096).toInt(); heicMaxDim.value = c; prefs.setInt('heicMaxDim', c); _heicDisplayCache.clear(); }
  static void setExcelAllowOverviewZoom(bool v) { excelAllowOverviewZoom.value = v; prefs.setBool('excelAllowOverviewZoom', v); }
  static void setExcelAutoFitOnOpen(bool v) { excelAutoFitOnOpen.value = v; prefs.setBool('excelAutoFitOnOpen', v); }
  static void setArchiveDefaultExtractMode(int v) { final c = v.clamp(0, 2).toInt(); archiveDefaultExtractMode.value = c; prefs.setInt('archiveDefaultExtractMode', c); }
  static void setArchiveOpenFolderAfterExtract(bool v) { archiveOpenFolderAfterExtract.value = v; prefs.setBool('archiveOpenFolderAfterExtract', v); }
  static void setArchiveAvoidDoubleFolder(bool v) { archiveAvoidDoubleFolder.value = v; prefs.setBool('archiveAvoidDoubleFolder', v); }

  /// Resets all preferences back to factory defaults while preserving user data
  /// (favorites, recents, open PDF tabs, and pinned save folders).
  static void resetAllSettingsToDefaults() {
    setTheme(ThemeMode.system);
    setConfirmCommands(false);
    setScrollbarAlways(false);
    setFilesGridView(false);
    setShowHiddenFiles(false);
    resetFontScale();
    resetThumbSize();
    setHideThumbYellowBorder(true);
    setCleanFolderIcon(false);
    resetFolderColor();
    setDefaultStylusMode(StylusMode.navigate);
    setStylusPalmRejection(true);
    setStylusPressure(true);
    setStylusSideButtonEraser(true);
    setStylusHoverCursor(true);
    setCategoryByFolder(true);
    setPdfBarDock(BarDock.top);
    setEditBarDock(BarDock.bottom);
    setTapPdfFullscreen(true);
    resetCreateFab();
    setPdfSaveMode(PdfSaveMode.ask);
    setAutoSavePdf(true);
    setVectorPdfSave(true);
    setPdfViewLayout(PdfViewLayout.verticalContinuous);
    setPdfReadingTheme(PdfReadingTheme.normal);
    setPdfLockHorizontal(false);
    setPdfTwoPageCover(true);
    setAlwaysAskSaveDir(false);
    setOfficeOpenInEdit(false);
    setWordPrintLayout(false);
    setExcelDirectionMode(0);
    setAutoSaveOffice(true);
    setPreserveScrollOnBack(true);
    setShowQuickJumpButtons(true);
    setVideoNextAfterDelete(true);
    setVideoSeekSeconds(10);
    setVideoControlsLtr(true);
    setUseTrashOnDelete(true);
    setTrashRetentionDays(30);
    setScrollbarEnabled(true);
    setScrollbarSide(0);
    setScrollbarThumbScale(1.25);
    setScrollbarShowBubble(true);
    setAppNavPosition(0);
    setQuickJumpSide(0);
    setSelectionPreviewEnabled(true);
    setPinScrollOnSelect(true);
    setIncludeAndroidDataInScan(true);
    setFastStartupCache(true);
    setAutoRefreshOnResume(true);
    setInstantIncrementalRefresh(true);
    setParallelScanWorkers(4);
    setThumbConcurrency(4);
    setAsyncFolderCounts(true);
    setPdfMultiTabsEnabled(true);
    setPdfRememberOpenTabs(true);
    setPdfAlwaysShowTabBar(true);
    setPdfShowOpenTabsBanner(true);
    setPdfKeepAliveTabs(3);
    setVideoDoubleTapSeek(true);
    setVideoFastHardwareSeek(true);
    setHeicAutoDecode(true);
    setHeicMaxDim(2560);
    setExcelAllowOverviewZoom(true);
    setExcelAutoFitOnOpen(false);
    setArchiveDefaultExtractMode(0);
    setArchiveOpenFolderAfterExtract(true);
    setArchiveAvoidDoubleFolder(true);
    resetAllToolOrders();
  }

  static void setTheme(ThemeMode m) {
    theme.value = m;
    prefs.setInt('theme', m.index);
  }

  static void setLang(String l) {
    lang.value = l;
    prefs.setString('lang', l);
  }

  static void setLock(bool v) {
    lock.value = v;
    prefs.setBool('lock', v);
  }

  static void setSort(SortBy s, bool a) {
    sortBy.value = s;
    asc.value = a;
    prefs.setInt('sort', s.index);
    prefs.setBool('asc', a);
  }

  static void setPdfSaveMode(PdfSaveMode m) {
    pdfSaveMode.value = m;
    prefs.setInt('pdfSaveMode', m.index);
  }

  static void setAutoSavePdf(bool v) {
    autoSavePdf.value = v;
    prefs.setBool('autoSavePdf', v);
  }

  static void setConfirmCommands(bool v) {
    confirmCommands.value = v;
    prefs.setBool('confirmCommands', v);
  }

  static void setScrollbarAlways(bool v) {
    scrollbarAlways.value = v;
    prefs.setBool('scrollbarAlways', v);
  }

  static void setFilesGridView(bool v) {
    filesGridView.value = v;
    prefs.setBool('filesGridView', v);
  }

  static void setShowHiddenFiles(bool v) {
    showHiddenFiles.value = v;
    prefs.setBool('showHiddenFiles', v);
  }

  static void setFontScale(double v) {
    final c = v.clamp(0.80, 1.45);
    fontScale.value = c;
    prefs.setDouble('fontScale', c);
  }

  static void resetFontScale() => setFontScale(1.0);

  static void setThumbSize(double v) {
    final c = v.clamp(44.0, 104.0);
    thumbSize.value = c;
    prefs.setDouble('thumbSize', c);
  }

  static void resetThumbSize() => setThumbSize(62.0);

  static void setHideThumbYellowBorder(bool v) {
    hideThumbYellowBorder.value = v;
    prefs.setBool('hideThumbYellowBorder', v);
  }

  static void setCleanFolderIcon(bool v) {
    cleanFolderIcon.value = v;
    prefs.setBool('cleanFolderIcon', v);
  }

  static void setFolderColor(Color c) {
    folderColor.value = c;
    prefs.setInt('folderColor', c.toARGB32());
    if (cleanFolderIcon.value) setCleanFolderIcon(false);
  }

  static void resetFolderColor() => setFolderColor(kDefaultFolderColor);

  static void setDefaultStylusMode(StylusMode m) {
    defaultStylusMode.value = m;
    prefs.setInt('defaultStylusMode', m.index);
  }

  static void setStylusPalmRejection(bool v) {
    stylusPalmRejection.value = v;
    prefs.setBool('stylusPalmRejection', v);
  }

  static void setStylusPressure(bool v) {
    stylusPressure.value = v;
    prefs.setBool('stylusPressure', v);
  }

  static void setStylusSideButtonEraser(bool v) {
    stylusSideButtonEraser.value = v;
    prefs.setBool('stylusSideButtonEraser', v);
  }

  static void setStylusHoverCursor(bool v) {
    stylusHoverCursor.value = v;
    prefs.setBool('stylusHoverCursor', v);
  }

  static void setCategoryByFolder(bool v) {
    categoryByFolder.value = v;
    prefs.setBool('categoryByFolder', v);
  }

  static void setPdfBarDock(BarDock d) {
    pdfBarDock.value = d;
    prefs.setInt('pdfBarDock', d.index);
  }

  static void setEditBarDock(BarDock d) {
    editBarDock.value = d;
    prefs.setInt('editBarDock', d.index);
  }

  static void setTapPdfFullscreen(bool v) {
    tapPdfFullscreen.value = v;
    prefs.setBool('tapPdfFullscreen', v);
  }

  static void setCreateFabStyle(CreateFabStyle s) {
    createFabStyle.value = s;
    prefs.setInt('createFabStyle', s.index);
  }

  static void setCreateFabShape(CreateFabShape s) {
    createFabShape.value = s;
    prefs.setInt('createFabShape', s.index);
  }

  static void setCreateFabPosition(CreateFabPosition pos) {
    createFabPosition.value = pos;
    prefs.setInt('createFabPosition', pos.index);
  }

  static void resetCreateFab() {
    setCreateFabStyle(CreateFabStyle.smallPlus);
    setCreateFabShape(CreateFabShape.circle);
    setCreateFabPosition(CreateFabPosition.end);
  }

  static void setOfficeOpenInEdit(bool v) {
    officeOpenInEdit.value = v;
    prefs.setBool('officeOpenInEdit', v);
  }

  static void setWordPrintLayout(bool v) {
    wordPrintLayout.value = v;
    prefs.setBool('wordPrintLayout', v);
  }

  static void setExcelDirectionMode(int mode) {
    final c = mode.clamp(0, 2);
    excelDirectionMode.value = c;
    prefs.setInt('excelDirectionMode', c);
  }

  static void setAutoSaveOffice(bool v) {
    autoSaveOffice.value = v;
    prefs.setBool('autoSaveOffice', v);
  }

  static void addExtraScanDir(String dir) {
    final norm = dir.replaceAll(RegExp(r'/+$'), '');
    if (norm.isEmpty) return;
    final next = [...extraScanDirs.value];
    if (!next.contains(norm)) {
      next.add(norm);
      extraScanDirs.value = next;
      prefs.setStringList('extraScanDirs', next);
    }
  }

  static void removeExtraScanDir(String dir) {
    final norm = dir.replaceAll(RegExp(r'/+$'), '');
    final next = [...extraScanDirs.value]..remove(norm);
    extraScanDirs.value = next;
    prefs.setStringList('extraScanDirs', next);
  }

  static void setPreserveScrollOnBack(bool v) {
    preserveScrollOnBack.value = v;
    prefs.setBool('preserveScrollOnBack', v);
  }

  static void setShowQuickJumpButtons(bool v) {
    showQuickJumpButtons.value = v;
    prefs.setBool('showQuickJumpButtons', v);
  }

  static void setVideoNextAfterDelete(bool v) {
    videoNextAfterDelete.value = v;
    prefs.setBool('videoNextAfterDelete', v);
  }

  static void setVideoSeekSeconds(int sec) {
    final c = sec.clamp(1, 120);
    videoSeekSeconds.value = c;
    prefs.setInt('videoSeekSeconds', c);
  }

  static void setVideoControlsLtr(bool v) {
    videoControlsLtr.value = v;
    prefs.setBool('videoControlsLtr', v);
  }

  static void setUseTrashOnDelete(bool v) {
    useTrashOnDelete.value = v;
    prefs.setBool('useTrashOnDelete', v);
  }

  static void setTrashRetentionDays(int days) {
    final c = days.clamp(0, 365);
    trashRetentionDays.value = c;
    prefs.setInt('trashRetentionDays', c);
  }

  static void setVectorPdfSave(bool v) {
    vectorPdfSave.value = v;
    prefs.setBool('vectorPdfSave', v);
  }

  static void setPdfViewLayout(PdfViewLayout v) {
    pdfViewLayout.value = v;
    prefs.setInt('pdfViewLayout', v.index);
  }

  static void setPdfReadingTheme(PdfReadingTheme v) {
    pdfReadingTheme.value = v;
    prefs.setInt('pdfReadingTheme', v.index);
  }

  static void setPdfLockHorizontal(bool v) {
    pdfLockHorizontal.value = v;
    prefs.setBool('pdfLockHorizontal', v);
  }

  static void setPdfTwoPageCover(bool v) {
    pdfTwoPageCover.value = v;
    prefs.setBool('pdfTwoPageCover', v);
  }

  static void setAlwaysAskSaveDir(bool v) {
    alwaysAskSaveDir.value = v;
    prefs.setBool('alwaysAskSaveDir', v);
  }

  static void togglePinSaveDir(String dir) {
    final norm = dir.replaceAll(RegExp(r'/+$'), '');
    final next = [...pinnedSaveDirs.value];
    if (next.contains(norm)) {
      next.remove(norm);
    } else {
      next.insert(0, norm);
    }
    pinnedSaveDirs.value = next;
    prefs.setStringList('pinnedSaveDirs', next);
  }

  static void recordRecentSaveDir(String dir) {
    final norm = dir.replaceAll(RegExp(r'/+$'), '');
    final next = [...recentSaveDirs.value]..remove(norm);
    next.insert(0, norm);
    if (next.length > 10) next.removeRange(10, next.length);
    recentSaveDirs.value = next;
    prefs.setStringList('recentSaveDirs', next);
  }

  static void setEditToolsOrder(List<String> ids) {
    final norm = _normalizeOrder(ids, defaultEditToolsOrder);
    editToolsOrder.value = norm;
    prefs.setStringList('editToolsOrder', norm);
  }

  static void toggleHiddenEditTool(String id) {
    final next = {...hiddenEditTools.value};
    if (next.contains(id)) {
      next.remove(id);
    } else {
      final visibleCount = defaultEditToolsOrder.where((x) => !next.contains(x)).length;
      if (visibleCount <= 1) return;
      next.add(id);
    }
    hiddenEditTools.value = next;
    prefs.setStringList('hiddenEditTools', next.toList());
  }

  static void resetEditToolsOrder() {
    editToolsOrder.value = [...defaultEditToolsOrder];
    hiddenEditTools.value = {};
    prefs.remove('editToolsOrder');
    prefs.remove('hiddenEditTools');
  }

  static void setPdfMenuOrder(List<String> ids) {
    final norm = _normalizeOrder(ids, defaultPdfMenuOrder);
    pdfMenuOrder.value = norm;
    prefs.setStringList('pdfMenuOrder', norm);
  }

  static void toggleHiddenPdfMenuTool(String id) {
    final next = {...hiddenPdfMenuTools.value};
    if (next.contains(id)) {
      next.remove(id);
    } else {
      final visibleCount = defaultPdfMenuOrder.where((x) => !next.contains(x)).length;
      if (visibleCount <= 1) return;
      next.add(id);
    }
    hiddenPdfMenuTools.value = next;
    prefs.setStringList('hiddenPdfMenuTools', next.toList());
  }

  static void resetPdfMenuOrder() {
    pdfMenuOrder.value = [...defaultPdfMenuOrder];
    hiddenPdfMenuTools.value = {};
    prefs.remove('pdfMenuOrder');
    prefs.remove('hiddenPdfMenuTools');
  }

  static void setPdfHubOrder(List<String> ids) {
    final norm = _normalizeOrder(ids, defaultPdfHubOrder);
    pdfHubOrder.value = norm;
    prefs.setStringList('pdfHubOrder', norm);
  }

  static void toggleHiddenPdfHubTool(String id) {
    final next = {...hiddenPdfHubTools.value};
    if (next.contains(id)) {
      next.remove(id);
    } else {
      final visibleCount = defaultPdfHubOrder.where((x) => !next.contains(x)).length;
      if (visibleCount <= 1) return;
      next.add(id);
    }
    hiddenPdfHubTools.value = next;
    prefs.setStringList('hiddenPdfHubTools', next.toList());
  }

  static void resetPdfHubOrder() {
    pdfHubOrder.value = [...defaultPdfHubOrder];
    hiddenPdfHubTools.value = {};
    prefs.remove('pdfHubOrder');
    prefs.remove('hiddenPdfHubTools');
  }

  static void resetAllToolOrders() {
    resetEditToolsOrder();
    resetPdfMenuOrder();
    resetPdfHubOrder();
  }

  static PdfSaveMode? getFileSaveMode(String path) {
    final v = prefs.getInt('$_fileSavePrefix$path');
    if (v == null || v < 0 || v >= PdfSaveMode.values.length) return null;
    final m = PdfSaveMode.values[v];
    return m == PdfSaveMode.ask ? null : m;
  }

  static void setFileSaveMode(String path, PdfSaveMode? m) {
    final key = '$_fileSavePrefix$path';
    if (m == null || m == PdfSaveMode.ask) {
      prefs.remove(key);
    } else {
      prefs.setInt(key, m.index);
    }
    filePrefsRev.value++;
  }

  static Map<String, PdfSaveMode> allFileSaveModes() {
    final out = <String, PdfSaveMode>{};
    for (final k in prefs.getKeys()) {
      if (k.startsWith(_fileSavePrefix)) {
        final path = k.substring(_fileSavePrefix.length);
        final m = getFileSaveMode(path);
        if (m != null) out[path] = m;
      }
    }
    return out;
  }

  static void clearAllFileSaveModes() {
    final keys = prefs.getKeys().where((k) => k.startsWith(_fileSavePrefix)).toList();
    for (final k in keys) {
      prefs.remove(k);
    }
    filePrefsRev.value++;
  }

  static int revOf(String path) => _revs[path] ?? 0;

  static void bumpFileRev(String path) {
    _revs[path] = (_revs[path] ?? 0) + 1;
    fileRev.value++;
  }

  static void toggleFav(String path) {
    final l = [...favs.value];
    l.contains(path) ? l.remove(path) : l.insert(0, path);
    favs.value = l;
    prefs.setStringList('favs', l);
  }

  static void addRecent(String path) {
    final l = [...recents.value]..remove(path);
    l.insert(0, path);
    if (l.length > 50) l.removeLast();
    recents.value = l;
    prefs.setStringList('recents', l);
  }

  static int lastPage(String path) => prefs.getInt('pg:$path') ?? 1;
  static void saveLastPage(String path, int n) => prefs.setInt('pg:$path', n);

  static int epubChapter(String path) => prefs.getInt('epubCh:$path') ?? 0;
  static void saveEpubChapter(String path, int ch) => prefs.setInt('epubCh:$path', ch);

  static List<int> epubBookmarks(String path) {
    final raw = prefs.getStringList('epubBm:$path') ?? const [];
    return raw.map(int.tryParse).whereType<int>().toList()..sort();
  }

  static bool toggleEpubBookmark(String path, int ch) {
    final cur = epubBookmarks(path);
    final added = !cur.contains(ch);
    if (added) {
      cur.add(ch);
    } else {
      cur.remove(ch);
    }
    cur.sort();
    prefs.setStringList('epubBm:$path', cur.map((e) => '$e').toList());
    return added;
  }
}

bool get isAr => AppState.lang.value == 'ar';
String tr(String ar, String en) => isAr ? ar : en;

const _s = {
  'ar': {
    'home': 'الرئيسية', 'files': 'الملفات', 'favs': 'المفضلة', 'settings': 'الإعدادات',
    'recent': 'آخر الملفات', 'categories': 'التصنيفات', 'search': 'بحث...',
    'empty': 'لا توجد ملفات', 'theme': 'المظهر', 'system': 'النظام', 'light': 'فاتح',
    'dark': 'داكن', 'language': 'اللغة', 'lock': 'قفل التطبيق (بصمة/PIN)',
    'name': 'الاسم', 'date': 'التاريخ', 'size': 'الحجم', 'type': 'النوع', 'location': 'مكان الملف',
    'asc': 'تصاعدي', 'perm': 'نحتاج صلاحية الوصول لكل الملفات', 'grant': 'منح الصلاحية',
    'unlock': 'افتح القفل', 'soon': 'سيتم دعم هذا النوع في المرحلة القادمة',
    'share': 'مشاركة', 'night': 'وضع ليلي', 'goto': 'اذهب لصفحة', 'page': 'الصفحة',
    'pdf': 'PDF', 'image': 'صور', 'video': 'فيديو', 'audio': 'صوتيات', 'office': 'Office',
    'code': 'نصوص وكود', 'archive': 'مضغوطة', 'book': 'كتب', 'apk': 'APK', 'other': 'ملفات أخرى',
    'rotate': 'تدوير', 'slideshow': 'عرض سلايد', 'ok': 'موافق', 'cancel': 'إلغاء',
  },
  'en': {
    'home': 'Home', 'files': 'Files', 'favs': 'Favorites', 'settings': 'Settings',
    'recent': 'Recent files', 'categories': 'Categories', 'search': 'Search...',
    'empty': 'No files', 'theme': 'Theme', 'system': 'System', 'light': 'Light',
    'dark': 'Dark', 'language': 'Language', 'lock': 'App lock (biometric/PIN)',
    'name': 'Name', 'date': 'Date', 'size': 'Size', 'type': 'Type', 'location': 'Location',
    'asc': 'Ascending', 'perm': 'All-files access permission is required', 'grant': 'Grant',
    'unlock': 'Unlock', 'soon': 'This type will be supported in the next phase',
    'share': 'Share', 'night': 'Night mode', 'goto': 'Go to page', 'page': 'Page',
    'pdf': 'PDF', 'image': 'Images', 'video': 'Video', 'audio': 'Audio', 'office': 'Office',
    'code': 'Text & code', 'archive': 'Archives', 'book': 'Books', 'apk': 'APK', 'other': 'Other files',
    'rotate': 'Rotate', 'slideshow': 'Slideshow', 'ok': 'OK', 'cancel': 'Cancel',
  },
};

String t(String k) => _s[AppState.lang.value]![k] ?? k;

/// Shows a bold floating banner when switching sub-tools or viewer modes.
void notifyCmd(BuildContext c, String msg, {IconData icon = Icons.notifications_active}) {
  if (!c.mounted) return;
  final m = ScaffoldMessenger.of(c);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 1700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      content: Row(children: [
        Icon(icon, color: Colors.amberAccent, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            msg,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
          ),
        ),
      ]),
    ),
  );
}

/// Shows an alert dialog explaining the chosen command before executing it.
Future<bool> confirmCmd(
  BuildContext c, {
  required String title,
  required String desc,
  IconData icon = Icons.info_outline,
  bool force = false,
  bool danger = false,
  String? confirmLabel,
}) async {
  if (!force && !danger && !AppState.confirmCommands.value) return true;
  if (!c.mounted) return false;
  final r = await showDialog<bool>(
    context: c,
    builder: (dc) => AlertDialog(
      icon: Icon(icon, color: danger ? Colors.red : Theme.of(dc).colorScheme.primary, size: 36),
      title: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(desc, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.45)),
      actionsAlignment: MainAxisAlignment.spaceEvenly,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dc, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Colors.red) : null,
          onPressed: () => Navigator.pop(dc, true),
          child: Text(confirmLabel ?? tr('تنفيذ الأمر', 'Continue')),
        ),
      ],
    ),
  );
  return r == true;
}

String typeLabelOf(String path) {
  final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
  return switch (ext) {
    'pdf' => tr('مستند PDF', 'PDF Document'),
    'doc' || 'docx' || 'dotx' || 'odt' => tr('مستند Word', 'Word Document'),
    'xls' || 'xlsx' || 'xltx' || 'ods' || 'tsv' => tr('جدول Excel', 'Excel Spreadsheet'),
    'ppt' || 'pptx' || 'potx' || 'odp' => tr('عرض PowerPoint', 'PowerPoint Presentation'),
    'rtf' => tr('مستند نص منسق RTF', 'Rich Text Document'),
    'jpg' || 'jpeg' => tr('صورة JPEG', 'JPEG Image'),
    'png' => tr('صورة PNG', 'PNG Image'),
    'webp' => tr('صورة WebP', 'WebP Image'),
    'gif' => tr('صورة متحركة GIF', 'GIF Image'),
    'bmp' => tr('صورة BMP', 'BMP Image'),
    'tif' || 'tiff' => tr('صورة TIFF', 'TIFF Image'),
    'heic' || 'heif' => tr('صورة HEIC / HEIF', 'HEIC / HEIF Image'),
    'ico' => tr('أيقونة ICO', 'ICO Icon'),
    'tga' => tr('صورة TGA', 'TGA Image'),
    'mp4' || 'mkv' || 'avi' || 'mov' || 'webm' || '3gp' =>
      '${tr('فيديو', 'Video')} (${ext.toUpperCase()})',
    'mp3' || 'wav' || 'aac' || 'm4a' || 'ogg' || 'flac' =>
      '${tr('ملف صوتي', 'Audio')} (${ext.toUpperCase()})',
    'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'tgz' || 'bz2' || 'tbz2' || 'xz' || 'txz' || 'cbr' || 'cbz' =>
      '${tr('أرشيف مضغوط', 'Archive')} (${ext.toUpperCase()})',
    'epub' => tr('كتاب إلكتروني EPUB', 'EPUB Book'),
    'apk' => tr('تطبيق أندرويد APK', 'Android Package (APK)'),
    'json' => tr('بيانات JSON', 'JSON File'),
    'xml' => tr('ملف XML', 'XML File'),
    'csv' => tr('جدول CSV', 'CSV Spreadsheet'),
    'md' => tr('مستند Markdown', 'Markdown Document'),
    'html' || 'htm' => tr('صفحة ويب HTML', 'HTML Page'),
    'css' => tr('ملف تنسيق CSS', 'CSS Stylesheet'),
    'js' => tr('كود JavaScript', 'JavaScript File'),
    'dart' => tr('كود Dart', 'Dart Source'),
    'txt' => tr('ملف نصي', 'Text File'),
    'log' => tr('ملف سجل LOG', 'Log File'),
    '' => tr('ملف', 'File'),
    _ => '${tr('ملف', 'File')} ${ext.toUpperCase()}',
  };
}

String fmtDateShort(DateTime d) {
  final monthsAr = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
  final monthsEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final ampm = d.hour < 12 ? (isAr ? 'ص' : 'am') : (isAr ? 'م' : 'pm');
  final mm = d.minute.toString().padLeft(2, '0');
  final mon = isAr ? monthsAr[(d.month - 1).clamp(0, 11)] : monthsEn[(d.month - 1).clamp(0, 11)];
  return '${d.day} $mon $h12:$mm $ampm';
}

/// Persists per-screen / per-folder scroll offsets so navigating back restores exact position.
class ScrollPositionRegistry {
  static final _offsets = <String, double>{};

  static void save(String key, double offset) {
    if (key.isEmpty) return;
    _offsets[key] = offset;
    if (_offsets.length > 200) {
      _offsets.remove(_offsets.keys.first);
    }
  }

  static double? read(String key) => _offsets[key];

  static void clear(String key) => _offsets.remove(key);

  static void clearAll() => _offsets.clear();
}

class _ScrollOverlayState {
  final bool showBar;
  final bool showJump;
  final bool showTop;
  final bool showBottom;
  final bool dragging;
  final double ratio; // 0..1
  final double viewportFraction; // 0..1

  const _ScrollOverlayState({
    required this.showBar,
    required this.showJump,
    required this.showTop,
    required this.showBottom,
    required this.dragging,
    required this.ratio,
    required this.viewportFraction,
  });

  static const hidden = _ScrollOverlayState(
    showBar: false,
    showJump: false,
    showTop: false,
    showBottom: false,
    dragging: false,
    ratio: 0,
    viewportFraction: 1,
  );
}

/// Zero-rebuild easy-grab right/left fast-scroll handle with live percentage bubble,
/// scroll-position restoration, and configurable floating Top/Bottom jump buttons.
/// Never calls setState() during scroll so inner ListView/GridView runs at locked 60/120 FPS.
class AppScrollbar extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller) builder;
  final String? storageKey;
  final bool showJumpButtons;

  const AppScrollbar({
    required this.builder,
    this.storageKey,
    this.showJumpButtons = true,
    super.key,
  });

  @override
  State<AppScrollbar> createState() => _AppScrollbarState();
}

class _AppScrollbarState extends State<AppScrollbar> {
  final _ctrl = ScrollController();
  final _overlayState = ValueNotifier<_ScrollOverlayState>(_ScrollOverlayState.hidden);
  bool _scrollingRecently = false;
  bool _dragging = false;
  bool _restoring = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onScroll);
    AppState.scrollbarEnabled.addListener(_syncState);
    AppState.scrollbarAlways.addListener(_syncState);
    AppState.scrollbarSide.addListener(_syncState);
    AppState.scrollbarThumbScale.addListener(_syncState);
    AppState.scrollbarShowBubble.addListener(_syncState);
    AppState.showQuickJumpButtons.addListener(_syncState);
    AppState.quickJumpSide.addListener(_syncState);
    _scheduleRestoreForKey(widget.storageKey);
  }

  @override
  void didUpdateWidget(covariant AppScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.storageKey != oldWidget.storageKey) {
      _scheduleRestoreForKey(widget.storageKey);
    }
  }

  void _syncState() {
    if (!mounted || !_ctrl.hasClients) return;
    final pos = _ctrl.position;
    final maxE = pos.maxScrollExtent;
    final off = pos.pixels.clamp(0.0, maxE < 0 ? 0.0 : maxE).toDouble();
    final vp = pos.viewportDimension;
    final canScroll = maxE > 80;
    if (!canScroll) {
      _overlayState.value = _ScrollOverlayState.hidden;
      return;
    }
    final showVisible = _dragging || AppState.scrollbarAlways.value || _scrollingRecently;
    final showBar = AppState.scrollbarEnabled.value && showVisible;
    final showJump = widget.showJumpButtons && AppState.showQuickJumpButtons.value && maxE > 260 && showVisible;
    final ratio = maxE > 0 ? (off / maxE).clamp(0.0, 1.0).toDouble() : 0.0;
    final total = maxE + vp;
    final frac = total > 0 ? (vp / total).clamp(0.08, 1.0).toDouble() : 1.0;

    _overlayState.value = _ScrollOverlayState(
      showBar: showBar,
      showJump: showJump,
      showTop: off > 160,
      showBottom: off < maxE - 160,
      dragging: _dragging,
      ratio: ratio,
      viewportFraction: frac,
    );
  }

  void _scheduleRestoreForKey(String? key) {
    if (key == null || key.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncState());
      return;
    }
    final saved = AppState.preserveScrollOnBack.value
        ? (ScrollPositionRegistry.read(key) ?? 0.0)
        : 0.0;
    _restoring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_ctrl.hasClients) {
        final target = saved.clamp(0.0, _ctrl.position.maxScrollExtent).toDouble();
        if ((_ctrl.offset - target).abs() > 0.5) {
          _ctrl.jumpTo(target);
        }
      }
      _restoring = false;
      _syncState();
    });
  }

  void _scheduleAutoHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 2100), () {
      if (!_dragging) {
        _scrollingRecently = false;
        _syncState();
      }
    });
  }

  void _onScroll() {
    if (!_ctrl.hasClients) return;
    final pos = _ctrl.position;
    if (!_restoring && widget.storageKey != null) {
      ScrollPositionRegistry.save(widget.storageKey!, pos.pixels);
    }
    if (pos.maxScrollExtent > 80) {
      _scrollingRecently = true;
      if (!_dragging) _scheduleAutoHide();
      _syncState();
    }
  }

  void _jumpToFraction(double localY, double trackH, double thumbH) {
    if (!_ctrl.hasClients) return;
    final usable = (trackH - thumbH).clamp(1.0, trackH).toDouble();
    final frac = ((localY - thumbH / 2) / usable).clamp(0.0, 1.0).toDouble();
    final maxE = _ctrl.position.maxScrollExtent;
    _ctrl.jumpTo(frac * maxE);
  }

  void _jumpTop() {
    if (!_ctrl.hasClients) return;
    _ctrl.animateTo(
      0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _jumpBottom() {
    if (!_ctrl.hasClients) return;
    _ctrl.animateTo(
      _ctrl.position.maxScrollExtent,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    AppState.scrollbarEnabled.removeListener(_syncState);
    AppState.scrollbarAlways.removeListener(_syncState);
    AppState.scrollbarSide.removeListener(_syncState);
    AppState.scrollbarThumbScale.removeListener(_syncState);
    AppState.scrollbarShowBubble.removeListener(_syncState);
    AppState.showQuickJumpButtons.removeListener(_syncState);
    AppState.quickJumpSide.removeListener(_syncState);
    _ctrl.removeListener(_onScroll);
    _ctrl.dispose();
    _overlayState.dispose();
    super.dispose();
  }

  bool _resolveBarOnRight(BuildContext context) {
    final pref = AppState.scrollbarSide.value;
    if (pref == 1) return true;
    if (pref == 2) return false;
    return Directionality.of(context) == TextDirection.ltr;
  }

  bool _resolveJumpOnRight(BuildContext context, bool barOnRight) {
    final pref = AppState.quickJumpSide.value;
    if (pref == 1) return true;
    if (pref == 2) return false;
    return barOnRight;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final content = widget.builder(context, _ctrl);

    Widget jumpBtn(IconData icon, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: Material(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.94),
            elevation: 3,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: cs.primary.withValues(alpha: 0.45), width: 1.2),
                ),
                child: Icon(icon, size: 20, color: cs.primary),
              ),
            ),
          ),
        );

    return Stack(children: [
      content,
      // Easy-grab custom right/left fast-scroll track & pill handle
      ListenableBuilder(
        listenable: Listenable.merge([
          _overlayState,
          AppState.scrollbarEnabled,
          AppState.scrollbarSide,
          AppState.scrollbarThumbScale,
          AppState.scrollbarShowBubble,
          AppState.scrollbarAlways,
        ]),
        builder: (ctx, _) {
          if (!AppState.scrollbarEnabled.value) return const SizedBox.shrink();
          final st = _overlayState.value;
          final barOnRight = _resolveBarOnRight(ctx);
          final scale = AppState.scrollbarThumbScale.value.clamp(0.85, 1.75).toDouble();
          final hitWidth = (38.0 * scale).clamp(32.0, 62.0).toDouble();
          final visualW = ((st.dragging ? 18.0 : 12.5) * scale).clamp(10.0, 28.0).toDouble();
          final alwaysOn = AppState.scrollbarAlways.value;
          final showHandle = alwaysOn || st.showBar || st.dragging;

          return Positioned(
            top: 8,
            bottom: 12,
            right: barOnRight ? 4 : null,
            left: barOnRight ? null : 4,
            width: hitWidth,
            child: LayoutBuilder(builder: (_, box) {
              final trackH = box.maxHeight;
              if (trackH < 80) return const SizedBox.shrink();
              final minThumb = (56.0 * scale.clamp(0.9, 1.3).toDouble()).clamp(50.0, trackH * 0.45).toDouble();
              final thumbH = (trackH * st.viewportFraction).clamp(minThumb, trackH * 0.85).toDouble();
              final usable = (trackH - thumbH).clamp(1.0, trackH).toDouble();
              final thumbTop = st.ratio * usable;
              final pct = (st.ratio * 100).round().clamp(0, 100);

              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapDown: (d) {
                  if (!_ctrl.hasClients || _ctrl.position.maxScrollExtent <= 80) return;
                  HapticFeedback.selectionClick();
                  _dragging = true;
                  _scrollingRecently = true;
                  _hideTimer?.cancel();
                  _jumpToFraction(d.localPosition.dy, trackH, thumbH);
                  _syncState();
                },
                onTapUp: (_) {
                  _dragging = false;
                  _scheduleAutoHide();
                  _syncState();
                },
                onVerticalDragStart: (d) {
                  if (!_ctrl.hasClients || _ctrl.position.maxScrollExtent <= 80) return;
                  HapticFeedback.selectionClick();
                  _dragging = true;
                  _scrollingRecently = true;
                  _hideTimer?.cancel();
                  _jumpToFraction(d.localPosition.dy, trackH, thumbH);
                  _syncState();
                },
                onVerticalDragUpdate: (d) {
                  if (!_dragging) return;
                  _jumpToFraction(d.localPosition.dy, trackH, thumbH);
                },
                onVerticalDragEnd: (_) {
                  _dragging = false;
                  _scheduleAutoHide();
                  _syncState();
                },
                onVerticalDragCancel: () {
                  _dragging = false;
                  _scheduleAutoHide();
                  _syncState();
                },
                child: IgnorePointer(
                  ignoring: !showHandle && !_dragging,
                  child: AnimatedOpacity(
                    opacity: showHandle ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 160),
                    child: Stack(clipBehavior: Clip.none, children: [
                      // Subtle rail track
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: barOnRight ? 3 : null,
                        left: barOnRight ? null : 3,
                        child: Center(
                          child: Container(
                            width: st.dragging ? 6 : 4,
                            height: trackH,
                            decoration: BoxDecoration(
                              color: cs.outlineVariant.withValues(alpha: st.dragging ? 0.55 : 0.30),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                      // Big easy-grab pill handle
                      Positioned(
                        top: thumbTop,
                        right: barOnRight ? 1 : null,
                        left: barOnRight ? null : 1,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          width: visualW,
                          height: thumbH,
                          decoration: BoxDecoration(
                            color: st.dragging
                                ? cs.primary
                                : cs.primary.withValues(alpha: alwaysOn ? 0.80 : 0.72),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.75),
                              width: st.dragging ? 1.5 : 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: st.dragging ? 0.28 : 0.16),
                                blurRadius: st.dragging ? 8 : 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Center(
                            child: Icon(
                              Icons.drag_handle_rounded,
                              size: (visualW * 0.85).clamp(11.0, 18.0).toDouble(),
                              color: Colors.white.withValues(alpha: 0.92),
                            ),
                          ),
                        ),
                      ),
                      // Live percentage bubble while dragging
                      if (st.dragging && AppState.scrollbarShowBubble.value)
                        Positioned(
                          top: (thumbTop + thumbH / 2 - 19).clamp(0.0, trackH - 38).toDouble(),
                          right: barOnRight ? hitWidth + 6 : null,
                          left: barOnRight ? null : hitWidth + 6,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: cs.primary,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.25),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Text(
                                '$pct%',
                                style: TextStyle(
                                  color: cs.onPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              );
            }),
          );
        },
      ),
      if (widget.showJumpButtons)
        ListenableBuilder(
          listenable: Listenable.merge([_overlayState, AppState.scrollbarSide, AppState.quickJumpSide, AppState.scrollbarThumbScale]),
          builder: (ctx, _) {
            final st = _overlayState.value;
            if (!st.showTop && !st.showBottom) return const SizedBox.shrink();
            final barOnRight = _resolveBarOnRight(ctx);
            final jumpOnRight = _resolveJumpOnRight(ctx, barOnRight);
            final sameSide = AppState.scrollbarEnabled.value && (jumpOnRight == barOnRight);
            final edgeOffset = sameSide
                ? (26.0 * AppState.scrollbarThumbScale.value.clamp(0.9, 1.5).toDouble() + 14.0)
                : 14.0;
            return Positioned(
              right: jumpOnRight ? edgeOffset : null,
              left: jumpOnRight ? null : edgeOffset,
              bottom: 94,
              child: IgnorePointer(
                ignoring: !st.showJump,
                child: AnimatedOpacity(
                  opacity: st.showJump ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (st.showTop)
                        jumpBtn(
                          Icons.vertical_align_top_rounded,
                          tr('الذهاب لأعلى القائمة', 'Scroll to top'),
                          _jumpTop,
                        ),
                      if (st.showTop && st.showBottom) const SizedBox(height: 8),
                      if (st.showBottom)
                        jumpBtn(
                          Icons.vertical_align_bottom_rounded,
                          tr('الذهاب لآخر المجلد', 'Scroll to bottom'),
                          _jumpBottom,
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    ]);
  }
}
