import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'core.dart';

class PdfOpenTab {
  final String path;
  final bool pinned;
  final int lastPage;
  final int totalPages;
  final int openedAtMs;

  const PdfOpenTab({
    required this.path,
    this.pinned = false,
    this.lastPage = 1,
    this.totalPages = 0,
    required this.openedAtMs,
  });

  String get name => p.basename(path);

  PdfOpenTab copyWith({
    String? path,
    bool? pinned,
    int? lastPage,
    int? totalPages,
    int? openedAtMs,
  }) =>
      PdfOpenTab(
        path: path ?? this.path,
        pinned: pinned ?? this.pinned,
        lastPage: lastPage ?? this.lastPage,
        totalPages: totalPages ?? this.totalPages,
        openedAtMs: openedAtMs ?? this.openedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'path': path,
        'pinned': pinned,
        'lastPage': lastPage,
        'totalPages': totalPages,
        'openedAtMs': openedAtMs,
      };

  static PdfOpenTab? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final fp = (raw['path'] as String?) ?? '';
    if (fp.isEmpty) return null;
    return PdfOpenTab(
      path: fp,
      pinned: raw['pinned'] == true,
      lastPage: ((raw['lastPage'] as num?)?.toInt() ?? 1).clamp(1, 999999).toInt(),
      totalPages: ((raw['totalPages'] as num?)?.toInt() ?? 0).clamp(0, 999999).toInt(),
      openedAtMs: (raw['openedAtMs'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Global persisted multi-tab session for PDFs.
/// Closing/leaving the PDF screen NEVER closes tabs unless the user explicitly taps X.
class PdfTabsSession {
  static const _tabsKey = 'va_open_pdf_tabs_v1';
  static const _activeKey = 'va_active_pdf_tab_v1';
  static const _closedKey = 'va_closed_pdf_tabs_v1';

  static final tabs = ValueNotifier<List<PdfOpenTab>>([]);
  static final activePath = ValueNotifier<String?>(null);
  static final recentlyClosed = ValueNotifier<List<PdfOpenTab>>([]);
  static Timer? _saveDebounce;

  static void init() {
    if (!AppState.pdfRememberOpenTabs.value) {
      tabs.value = [];
      activePath.value = null;
      recentlyClosed.value = [];
      return;
    }
    try {
      final raw = AppState.prefs.getString(_tabsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final loaded = <PdfOpenTab>[];
          final seen = <String>{};
          for (final item in decoded) {
            final tab = PdfOpenTab.fromJson(item);
            if (tab == null) continue;
            if (!seen.add(tab.path)) continue;
            if (File(tab.path).existsSync()) {
              loaded.add(tab);
            }
          }
          loaded.sort((a, b) {
            if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
            return 0;
          });
          tabs.value = loaded;
        }
      }
      final act = AppState.prefs.getString(_activeKey);
      if (act != null && tabs.value.any((t) => p.equals(t.path, act))) {
        activePath.value = act;
      } else if (tabs.value.isNotEmpty) {
        activePath.value = tabs.value.first.path;
      }

      final closedRaw = AppState.prefs.getString(_closedKey);
      if (closedRaw != null && closedRaw.isNotEmpty) {
        final decoded = jsonDecode(closedRaw);
        if (decoded is List) {
          final closed = <PdfOpenTab>[];
          for (final item in decoded) {
            final tab = PdfOpenTab.fromJson(item);
            if (tab != null && File(tab.path).existsSync()) {
              closed.add(tab);
            }
          }
          recentlyClosed.value = closed.take(15).toList();
        }
      }
    } catch (_) {}
  }

  static void _persistNow() {
    _saveDebounce?.cancel();
    if (!AppState.pdfRememberOpenTabs.value) {
      AppState.prefs.remove(_tabsKey);
      AppState.prefs.remove(_activeKey);
      AppState.prefs.remove(_closedKey);
      return;
    }
    try {
      AppState.prefs.setString(_tabsKey, jsonEncode(tabs.value.map((e) => e.toJson()).toList()));
      final act = activePath.value;
      if (act == null || act.isEmpty) {
        AppState.prefs.remove(_activeKey);
      } else {
        AppState.prefs.setString(_activeKey, act);
      }
      AppState.prefs.setString(
        _closedKey,
        jsonEncode(recentlyClosed.value.take(15).map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  static void _schedulePersist() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 350), _persistNow);
  }

  static void syncRememberPreference(bool remember) {
    if (!remember) {
      AppState.prefs.remove(_tabsKey);
      AppState.prefs.remove(_activeKey);
      AppState.prefs.remove(_closedKey);
    } else {
      _persistNow();
    }
  }

  static void openOrActivate(String path, {bool replaceActive = false}) {
    final norm = path.trim();
    if (norm.isEmpty) return;

    if (!AppState.pdfMultiTabsEnabled.value) {
      final single = PdfOpenTab(
        path: norm,
        lastPage: AppState.lastPage(norm),
        openedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      tabs.value = [single];
      activePath.value = norm;
      _persistNow();
      return;
    }

    final list = [...tabs.value];
    final existingIdx = list.indexWhere((t) => p.equals(t.path, norm));
    if (existingIdx >= 0) {
      activePath.value = list[existingIdx].path;
      _persistNow();
      return;
    }

    final newTab = PdfOpenTab(
      path: norm,
      lastPage: AppState.lastPage(norm),
      openedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    if (replaceActive && activePath.value != null) {
      final actIdx = list.indexWhere((t) => p.equals(t.path, activePath.value!));
      if (actIdx >= 0 && !list[actIdx].pinned) {
        list[actIdx] = newTab;
      } else {
        list.add(newTab);
      }
    } else {
      list.add(newTab);
    }
    tabs.value = list;
    activePath.value = norm;
    _persistNow();
  }

  static void updatePageInfo(String path, {required int page, int? totalPages}) {
    final list = [...tabs.value];
    final idx = list.indexWhere((t) => p.equals(t.path, path));
    if (idx < 0) return;
    final cur = list[idx];
    final nextTotal = totalPages ?? cur.totalPages;
    if (cur.lastPage == page && cur.totalPages == nextTotal) return;
    list[idx] = cur.copyWith(lastPage: page, totalPages: nextTotal);
    tabs.value = list;
    _schedulePersist();
  }

  static void updatePath(String oldPath, String newPath) {
    if (p.equals(oldPath, newPath)) return;
    final list = [...tabs.value];
    final idx = list.indexWhere((t) => p.equals(t.path, oldPath));
    if (idx < 0) return;
    // Remove duplicate if target already exists as another tab
    list.removeWhere((t) => p.equals(t.path, newPath) && !p.equals(t.path, oldPath));
    final refreshedIdx = list.indexWhere((t) => p.equals(t.path, oldPath));
    if (refreshedIdx >= 0) {
      list[refreshedIdx] = list[refreshedIdx].copyWith(path: newPath);
    }
    tabs.value = list;
    if (activePath.value != null && p.equals(activePath.value!, oldPath)) {
      activePath.value = newPath;
    }
    _persistNow();
  }

  static int closeTab(String path) {
    final list = [...tabs.value];
    final idx = list.indexWhere((t) => p.equals(t.path, path));
    if (idx < 0) return list.length;
    final removed = list.removeAt(idx);
    final closed = [
      removed.copyWith(pinned: false),
      ...recentlyClosed.value.where((t) => !p.equals(t.path, removed.path)),
    ];
    recentlyClosed.value = closed.take(15).toList();
    tabs.value = list;
    if (activePath.value != null && p.equals(activePath.value!, path)) {
      if (list.isEmpty) {
        activePath.value = null;
      } else {
        final nextIdx = idx.clamp(0, list.length - 1).toInt();
        activePath.value = list[nextIdx].path;
      }
    }
    _persistNow();
    return list.length;
  }

  static void closeOthers(String keepPath) {
    final kept = <PdfOpenTab>[];
    final closedAdd = <PdfOpenTab>[];
    for (final t in tabs.value) {
      if (t.pinned || p.equals(t.path, keepPath)) {
        kept.add(t);
      } else {
        closedAdd.add(t.copyWith(pinned: false));
      }
    }
    if (closedAdd.isNotEmpty) {
      final mergedClosed = <PdfOpenTab>[...closedAdd];
      for (final old in recentlyClosed.value) {
        if (!mergedClosed.any((c) => p.equals(c.path, old.path))) mergedClosed.add(old);
      }
      recentlyClosed.value = mergedClosed.take(15).toList();
    }
    tabs.value = kept;
    if (kept.isEmpty) {
      activePath.value = null;
    } else if (activePath.value == null || !kept.any((t) => p.equals(t.path, activePath.value!))) {
      activePath.value = kept.first.path;
    }
    _persistNow();
  }

  static void closeAll({bool includePinned = false}) {
    final kept = <PdfOpenTab>[];
    final closedAdd = <PdfOpenTab>[];
    for (final t in tabs.value) {
      if (!includePinned && t.pinned) {
        kept.add(t);
      } else {
        closedAdd.add(t.copyWith(pinned: false));
      }
    }
    if (closedAdd.isNotEmpty) {
      final mergedClosed = <PdfOpenTab>[...closedAdd];
      for (final old in recentlyClosed.value) {
        if (!mergedClosed.any((c) => p.equals(c.path, old.path))) mergedClosed.add(old);
      }
      recentlyClosed.value = mergedClosed.take(15).toList();
    }
    tabs.value = kept;
    activePath.value = kept.isEmpty ? null : kept.first.path;
    _persistNow();
  }

  static PdfOpenTab? reopenLastClosed() {
    final closed = [...recentlyClosed.value];
    while (closed.isNotEmpty) {
      final candidate = closed.removeAt(0);
      if (File(candidate.path).existsSync()) {
        recentlyClosed.value = closed;
        openOrActivate(candidate.path);
        return candidate;
      }
    }
    recentlyClosed.value = closed;
    _persistNow();
    return null;
  }

  static void togglePin(String path) {
    final list = [...tabs.value];
    final idx = list.indexWhere((t) => p.equals(t.path, path));
    if (idx < 0) return;
    final toggled = list.removeAt(idx);
    final updated = toggled.copyWith(pinned: !toggled.pinned);
    if (updated.pinned) {
      final insertAt = list.lastIndexWhere((t) => t.pinned) + 1;
      list.insert(insertAt, updated);
    } else {
      final firstUnpinned = list.indexWhere((t) => !t.pinned);
      list.insert(firstUnpinned < 0 ? list.length : firstUnpinned, updated);
    }
    tabs.value = list;
    _persistNow();
  }

  static void reorder(int oldIndex, int newIndex) {
    final list = [...tabs.value];
    if (oldIndex < 0 || oldIndex >= list.length) return;
    var target = newIndex;
    if (target > oldIndex) target--;
    target = target.clamp(0, list.length - 1).toInt();
    final item = list.removeAt(oldIndex);
    list.insert(target, item);
    // Keep pinned tabs grouped at the start
    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return 0;
    });
    tabs.value = list;
    _persistNow();
  }

  static void pruneMissing() {
    final list = tabs.value.where((t) => File(t.path).existsSync()).toList();
    if (list.length == tabs.value.length) return;
    tabs.value = list;
    if (activePath.value != null && !list.any((t) => p.equals(t.path, activePath.value!))) {
      activePath.value = list.isEmpty ? null : list.first.path;
    }
    _persistNow();
  }
}
