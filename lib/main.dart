import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'app_folders.dart';
import 'core.dart';
import 'excel_suite.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'image_convert.dart';
import 'office_studio.dart';
import 'pdf_ocr_scanner.dart';
import 'pdf_tools.dart';
import 'saf_data_access.dart';
import 'safe_save.dart';
import 'settings_hub.dart';
import 'tool_thumbs.dart';
import 'trash_manager.dart';
import 'viewers.dart';
import 'word_ppt_suite.dart';

Map<String, dynamic> _listDirRawIsolate(Map<String, dynamic> args) {
  final dirPath = args['dir'] as String;
  final showHidden = args['showHidden'] == true;
  final dirs = <String>[];
  final files = <List<dynamic>>[];
  var restricted = false;
  try {
    final dir = Directory(dirPath);
    for (final e in dir.listSync(followLinks: false)) {
      final name = p.basename(e.path);
      if (!showHidden && name.startsWith('.')) continue;
      if (e is Directory) {
        dirs.add(e.path);
      } else if (e is File) {
        try {
          final st = e.statSync();
          files.add([e.path, st.size, st.modified.millisecondsSinceEpoch]);
        } catch (_) {
          files.add([e.path, 0, 0]);
        }
      }
    }
    dirs.sort((a, b) => p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()));
  } catch (_) {
    final norm = dirPath.replaceAll('\\', '/').toLowerCase();
    if (norm.endsWith('/android/data') ||
        norm.contains('/android/data/') ||
        norm.endsWith('/android/obb') ||
        norm.contains('/android/obb/')) {
      restricted = true;
    }
  }
  return {'restricted': restricted, 'dirs': dirs, 'files': files};
}

final navKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppState.init();
  await loadIndexFromCacheFirst();
  TrashManager.instance.init();
  cleanupStaleTempFiles();
  runApp(const ViewAllApp());
}

ThemeData _buildTheme(Brightness brightness) {
  final base = ThemeData(
    colorSchemeSeed: Colors.blue,
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'Tajawal',
  );
  final tt = base.textTheme.apply(fontFamily: 'Tajawal');
  TextStyle? b(TextStyle? s, [FontWeight w = FontWeight.w700]) =>
      s?.copyWith(fontFamily: 'Tajawal', fontWeight: w);

  return base.copyWith(
    textTheme: tt.copyWith(
      displayLarge: b(tt.displayLarge, FontWeight.w900),
      displayMedium: b(tt.displayMedium, FontWeight.w900),
      displaySmall: b(tt.displaySmall, FontWeight.w800),
      headlineLarge: b(tt.headlineLarge, FontWeight.w800),
      headlineMedium: b(tt.headlineMedium, FontWeight.w800),
      headlineSmall: b(tt.headlineSmall, FontWeight.w800),
      titleLarge: b(tt.titleLarge, FontWeight.w800),
      titleMedium: b(tt.titleMedium, FontWeight.w800),
      titleSmall: b(tt.titleSmall, FontWeight.w700),
      bodyLarge: b(tt.bodyLarge, FontWeight.w700),
      bodyMedium: b(tt.bodyMedium, FontWeight.w700),
      bodySmall: b(tt.bodySmall, FontWeight.w700),
      labelLarge: b(tt.labelLarge, FontWeight.w800),
      labelMedium: b(tt.labelMedium, FontWeight.w700),
      labelSmall: b(tt.labelSmall, FontWeight.w700),
    ),
    appBarTheme: AppBarTheme(
      titleTextStyle: TextStyle(
        fontFamily: 'Tajawal',
        fontWeight: FontWeight.w800,
        fontSize: 19,
        color: base.colorScheme.onSurface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800, fontSize: 12),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      selectedLabelTextStyle: TextStyle(
        fontFamily: 'Tajawal',
        fontWeight: FontWeight.w800,
        fontSize: 12,
        color: base.colorScheme.primary,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: 'Tajawal',
        fontWeight: FontWeight.w700,
        fontSize: 11.5,
        color: base.colorScheme.onSurfaceVariant,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800, fontSize: 13.5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800, fontSize: 14),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800, fontSize: 14),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800, fontSize: 15),
      subtitleTextStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, fontSize: 12.5),
    ),
    dialogTheme: DialogThemeData(
      titleTextStyle: TextStyle(
        fontFamily: 'Tajawal',
        fontWeight: FontWeight.w800,
        fontSize: 18.5,
        color: base.colorScheme.onSurface,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'Tajawal',
        fontWeight: FontWeight.w700,
        fontSize: 14.5,
        color: base.colorScheme.onSurface,
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      contentTextStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w800, fontSize: 13.5),
    ),
    chipTheme: base.chipTheme.copyWith(
      labelStyle: TextStyle(
        fontFamily: 'Tajawal',
        fontWeight: FontWeight.w800,
        fontSize: 12.5,
        color: base.colorScheme.onSurface,
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      labelStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700),
      hintStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700),
    ),
  );
}

class ViewAllApp extends StatelessWidget {
  const ViewAllApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.theme, AppState.lang, AppState.fontScale]),
      builder: (_, _) => MaterialApp(
        navigatorKey: navKey,
        title: 'View All',
        debugShowCheckedModeBanner: false,
        themeMode: AppState.theme.value,
        scrollBehavior: const AppScrollBehavior(),
        theme: _buildTheme(Brightness.light),
        darkTheme: _buildTheme(Brightness.dark),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(
            textScaler: TextScaler.linear(AppState.fontScale.value),
          ),
          child: Directionality(
            textDirection: AppState.lang.value == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: w!,
          ),
        ),
        home: const LockGate(),
      ),
    );
  }
}

class LockGate extends StatefulWidget {
  const LockGate({super.key});
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  bool ok = !AppState.lock.value;
  @override
  void initState() {
    super.initState();
    if (!ok) _auth();
  }

  Future<void> _auth() async {
    try {
      final r = await LocalAuthentication().authenticate(localizedReason: 'View All');
      if (r && mounted) setState(() => ok = true);
    } catch (_) {
      if (mounted) setState(() => ok = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ok) return const Shell();
    return Scaffold(
      body: Center(
        child: FilledButton.icon(onPressed: _auth, icon: const Icon(Icons.lock), label: Text(t('unlock'))),
      ),
    );
  }
}

final curDir = ValueNotifier<String>(root);
final tabIdx = ValueNotifier<int>(0);
final catFilter = ValueNotifier<FType?>(null);
final catVolumeFilter = ValueNotifier<String?>(null); // null = storage choices, '__ALL__' = all volumes, else vol.path
final catFolderFilter = ValueNotifier<String?>(null);
final activeSelectionClearer = ValueNotifier<VoidCallback?>(null);

void clearCategoryFilters() {
  catFolderFilter.value = null;
  catVolumeFilter.value = null;
  catFilter.value = null;
}

void stepBackFromCategory() {
  if (catFolderFilter.value != null) {
    catFolderFilter.value = null;
    return;
  }
  if (catVolumeFilter.value != null) {
    final vp = catVolumeFilter.value!;
    if (vp != '__ALL__' && Directory(vp).existsSync()) {
      curDir.value = vp;
    }
    catVolumeFilter.value = null;
    return;
  }
  clearCategoryFilters();
  curDir.value = volumeRootOf(curDir.value);
  tabIdx.value = 1;
}

class FolderColorSelector extends StatelessWidget {
  final bool showPreview;
  const FolderColorSelector({this.showPreview = false, super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.folderColor, AppState.cleanFolderIcon, AppState.thumbSize]),
      builder: (_, _) {
        final cur = AppState.folderColor.value;
        final sz = AppState.thumbSize.value;
        final rad = (sz * 0.2).clamp(8.0, 18.0);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.palette_rounded, color: cs.primary, size: 21),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('لون المجلدات', 'Folder color'), style: TextStyle(color: cs.primary, fontSize: 14.5)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.restore, size: 17),
              label: Text(tr('اللون الأصلي', 'Reset')),
              onPressed: () {
                AppState.resetFolderColor();
                notifyCmd(context, tr('تمت استعادة لون المجلدات الأصلي', 'Folder color reset'), icon: Icons.folder_rounded);
              },
            ),
          ]),
          if (showPreview) ...[
            const SizedBox(height: 6),
            Center(
              child: Wrap(spacing: 16, runSpacing: 8, alignment: WrapAlignment.center, children: [
                FolderThumbnail(size: sz, radius: rad),
                CategoryFolderThumbnail(leadFile: infoOf('/__preview__.pdf'), count: 12, size: sz, radius: rad),
              ]),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              for (final preset in kFolderColorPresets)
                Tooltip(
                  message: isAr ? preset.$2 : preset.$3,
                  child: GestureDetector(
                    onTap: () {
                      AppState.setFolderColor(preset.$1);
                      notifyCmd(
                        context,
                        tr('تم تغيير لون المجلدات إلى ${preset.$2}', 'Folder color set to ${preset.$3}'),
                        icon: Icons.folder_rounded,
                      );
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: preset.$1,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: cur.toARGB32() == preset.$1.toARGB32() ? cs.onSurface : Colors.white,
                          width: cur.toARGB32() == preset.$1.toARGB32() ? 3 : 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(color: preset.$1.withValues(alpha: 0.35), blurRadius: 4, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: cur.toARGB32() == preset.$1.toARGB32()
                          ? const Icon(Icons.check, color: Colors.white, size: 19)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('نمط مجلد هادئ شفاف', 'Minimal tinted folder style')),
            value: AppState.cleanFolderIcon.value,
            onChanged: AppState.setCleanFolderIcon,
          ),
        ]);
      },
    );
  }
}

Future<void> showThumbSizeSheet(BuildContext context) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (b) => SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          AppState.thumbSize,
          AppState.folderColor,
          AppState.cleanFolderIcon,
        ]),
        builder: (_, _) {
          final sz = AppState.thumbSize.value;
          final rad = (sz * 0.2).clamp(8.0, 18.0);
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.photo_size_select_large, color: Colors.blue),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('حجم الصور المصغّرة ولون المجلدات', 'Thumbnail size & folder color'), style: const TextStyle(fontSize: 16))),
                TextButton.icon(
                  icon: const Icon(Icons.restore, size: 17),
                  label: Text(tr('الأصلي', 'Reset')),
                  onPressed: AppState.resetThumbSize,
                ),
              ]),
              const SizedBox(height: 10),
              Center(
                child: Wrap(spacing: 14, runSpacing: 8, alignment: WrapAlignment.center, children: [
                  CategoryFolderThumbnail(leadFile: infoOf('/__preview__.pdf'), count: 12, size: sz, radius: rad),
                  FolderThumbnail(size: sz, radius: rad),
                  FileThumbnail(infoOf('/__preview__.pdf'), size: sz, radius: rad),
                ]),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Text('${sz.round()} px'),
                Expanded(
                  child: Slider(
                    min: 44,
                    max: 104,
                    divisions: 12,
                    value: sz.clamp(44.0, 104.0),
                    onChanged: AppState.setThumbSize,
                  ),
                ),
              ]),
              Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                for (final pr in [
                  (tr('صغير', 'Small'), 48.0),
                  (tr('متوسط', 'Medium'), 62.0),
                  (tr('كبير', 'Large'), 78.0),
                  (tr('كبير جداً', 'X-Large'), 96.0),
                ])
                  ChoiceChip(
                    label: Text(pr.$1),
                    selected: (sz - pr.$2).abs() < 4,
                    onSelected: (_) => AppState.setThumbSize(pr.$2),
                  ),
              ]),
              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 8),
              const FolderColorSelector(),
            ]),
          );
        },
      ),
    ),
  );
}

ShapeBorder _fabShapeBorder(CreateFabShape shape) => switch (shape) {
      CreateFabShape.circle => const CircleBorder(),
      CreateFabShape.roundedSquare => RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      CreateFabShape.stadium => const StadiumBorder(),
      CreateFabShape.diamond => BeveledRectangleBorder(borderRadius: BorderRadius.circular(18)),
    };

FloatingActionButtonLocation appCreateFabLocation() => switch (AppState.createFabPosition.value) {
      CreateFabPosition.end => FloatingActionButtonLocation.endFloat,
      CreateFabPosition.start => FloatingActionButtonLocation.startFloat,
      CreateFabPosition.center => FloatingActionButtonLocation.centerFloat,
    };

class AppCreateFab extends StatelessWidget {
  final String heroTag;
  final VoidCallback onPressed;
  final bool forceHide;

  const AppCreateFab({
    super.key,
    required this.heroTag,
    required this.onPressed,
    this.forceHide = false,
  });

  @override
  Widget build(BuildContext context) {
    if (forceHide) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppState.createFabStyle,
        AppState.createFabShape,
        AppState.lang,
        activeSelectionClearer,
      ]),
      builder: (_, _) {
        if (activeSelectionClearer.value != null) return const SizedBox.shrink();
        final style = AppState.createFabStyle.value;
        if (style == CreateFabStyle.hidden) return const SizedBox.shrink();
        final shape = _fabShapeBorder(AppState.createFabShape.value);
        final tip = tr('إنشاء جديد', 'Create new');
        return switch (style) {
          CreateFabStyle.smallPlus => FloatingActionButton.small(
              heroTag: heroTag,
              tooltip: tip,
              shape: shape,
              onPressed: onPressed,
              child: const Icon(Icons.add_rounded, size: 22),
            ),
          CreateFabStyle.miniPill => SizedBox(
              height: 40,
              child: FloatingActionButton.extended(
                heroTag: heroTag,
                tooltip: tip,
                shape: shape,
                extendedPadding: const EdgeInsets.symmetric(horizontal: 12),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(tr('إنشاء', 'New'), style: const TextStyle(fontSize: 12)),
                onPressed: onPressed,
              ),
            ),
          CreateFabStyle.regularPlus => FloatingActionButton(
              heroTag: heroTag,
              tooltip: tip,
              shape: shape,
              onPressed: onPressed,
              child: const Icon(Icons.add_rounded, size: 26),
            ),
          CreateFabStyle.extendedPill => FloatingActionButton.extended(
              heroTag: heroTag,
              tooltip: tip,
              shape: shape,
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('إنشاء', 'Create')),
              onPressed: onPressed,
            ),
          CreateFabStyle.hidden => const SizedBox.shrink(),
        };
      },
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  static const _intentCh = MethodChannel('com.viewall/intent');
  static const _filesCh = MethodChannel('com.viewall/files');
  bool granted = false;
  Map<dynamic, dynamic>? _pendingIncoming;
  bool _openingPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _intentCh.setMethodCallHandler((call) async {
      if (call.method == 'onOpenFile' && call.arguments is Map) {
        _openIncoming(Map<dynamic, dynamic>.from(call.arguments as Map));
      }
    });
    _filesCh.setMethodCallHandler((call) async {
      if (call.method == 'onVolumesChanged' && granted) {
        final prevCount = storageVolumes.value.length;
        await refreshVolumes();
        await loadIndex(silent: true);
        if (!Directory(curDir.value).existsSync()) {
          curDir.value = storageVolumes.value.first.path;
        }
        final nextCount = storageVolumes.value.length;
        final ctx = navKey.currentContext;
        if (ctx != null && ctx.mounted && nextCount != prevCount) {
          notifyCmd(
            ctx,
            nextCount > prevCount
                ? tr('تم التعرف على وحدة تخزين خارجية جديدة (SD/USB)', 'New external storage detected (SD/USB)')
                : tr('تم فصل وحدة تخزين خارجية', 'External storage removed'),
            icon: Icons.usb_rounded,
          );
        }
      }
    });
    _check();
    _consumeInitialIntent();
  }

  Future<void> _consumeInitialIntent() async {
    try {
      final res = await _intentCh.invokeMethod<dynamic>('consumeInitialIntent');
      if (res is Map) {
        _openIncoming(Map<dynamic, dynamic>.from(res));
      }
    } catch (_) {}
  }

  void _openIncoming(Map<dynamic, dynamic> data) {
    final path = data['path'] as String?;
    final vo = data['viewOnly'] == true;
    if (path == null || path.isEmpty) return;

    final inCache = path.contains('/cache/incoming/') || path.contains('/cache/view_only/');
    if (!inCache && !granted) {
      _pendingIncoming = data;
      return;
    }

    final ctx = navKey.currentContext;
    if (ctx != null && ctx.mounted && navKey.currentState != null) {
      _pendingIncoming = null;
      _openingPending = false;
      openFile(ctx, infoOf(path), forceViewOnly: vo);
      return;
    }

    _pendingIncoming = data;
    if (!_openingPending) {
      _openingPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openingPending = false;
        final pending = _pendingIncoming;
        if (pending != null && mounted) {
          _openIncoming(pending);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      if (!granted) {
        _check();
      } else if (AppState.autoRefreshOnResume.value) {
        unawaited(quickDeltaRefresh(activeDir: curDir.value));
      }
    }
  }

  Future<void> _check() async {
    var g = await Permission.manageExternalStorage.isGranted;
    if (!g) g = await Permission.storage.isGranted;
    if (g && !granted) loadIndex();
    if (mounted) setState(() => granted = g);
    if (g && _pendingIncoming != null && mounted) {
      final pData = _pendingIncoming!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openIncoming(pData);
      });
    }
  }

  Future<void> _ask() async {
    final r = await Permission.manageExternalStorage.request();
    if (!r.isGranted) await Permission.storage.request();
    _check();
  }

  @override
  Widget build(BuildContext context) {
    if (!granted) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.folder_open, size: 72),
              const SizedBox(height: 12),
              Text(t('perm'), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _ask, child: Text(t('grant'))),
            ]),
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        tabIdx,
        curDir,
        AppState.lang,
        AppState.appNavPosition,
        catFilter,
        catVolumeFilter,
        catFolderFilter,
        activeSelectionClearer,
        storageVolumes,
      ]),
      builder: (_, _) {
        final atVolRoot = isVolumeRoot(curDir.value);
        final hasActiveSel = activeSelectionClearer.value != null;
        final canStep = hasActiveSel ||
            tabIdx.value != 0 ||
            !atVolRoot ||
            catFilter.value != null ||
            catVolumeFilter.value != null ||
            catFolderFilter.value != null;
        final wide = isWideScreen(context);
        final navPos = AppState.appNavPosition.value; // 0=auto, 1=bottom, 2=right rail, 3=left rail
        final useRail = navPos == 2 || navPos == 3 || (navPos == 0 && wide);
        final bodyStack = const IndexedStack(
          children: [HomeTab(), FilesTab(), FavsTab(), SettingsTab()],
        );
        void onSelectTab(int i) {
          activeSelectionClearer.value?.call();
          if (i == 1 && catFilter.value != null) {
            clearCategoryFilters();
            curDir.value = volumeRootOf(curDir.value);
          }
          tabIdx.value = i;
        }
        final stackWidget = IndexedStack(
          index: tabIdx.value,
          children: bodyStack.children,
        );
        final railWidget = NavigationRail(
          selectedIndex: tabIdx.value,
          onDestinationSelected: onSelectTab,
          labelType: NavigationRailLabelType.all,
          leading: Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/app_icon.png', width: 38, height: 38),
            ),
          ),
          destinations: [
            NavigationRailDestination(icon: const Icon(Icons.home), label: Text(t('home'))),
            NavigationRailDestination(icon: const Icon(Icons.folder), label: Text(t('files'))),
            NavigationRailDestination(icon: const Icon(Icons.star), label: Text(t('favs'))),
            NavigationRailDestination(icon: const Icon(Icons.settings), label: Text(t('settings'))),
          ],
        );

        Widget buildRailScaffold() {
          if (navPos == 2) {
            return Scaffold(
              body: SafeArea(
                child: Row(
                  textDirection: TextDirection.ltr,
                  children: [
                    Expanded(child: stackWidget),
                    const VerticalDivider(width: 1),
                    railWidget,
                  ],
                ),
              ),
            );
          }
          if (navPos == 3) {
            return Scaffold(
              body: SafeArea(
                child: Row(
                  textDirection: TextDirection.ltr,
                  children: [
                    railWidget,
                    const VerticalDivider(width: 1),
                    Expanded(child: stackWidget),
                  ],
                ),
              ),
            );
          }
          return Scaffold(
            body: SafeArea(
              child: Row(children: [
                railWidget,
                const VerticalDivider(width: 1),
                Expanded(child: stackWidget),
              ]),
            ),
          );
        }

        return PopScope(
          canPop: !canStep,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            final clearer = activeSelectionClearer.value;
            if (clearer != null) {
              clearer();
              return;
            }
            if (catFilter.value != null) {
              stepBackFromCategory();
            } else if (tabIdx.value == 1 && !atVolRoot) {
              curDir.value = p.dirname(curDir.value);
            } else {
              tabIdx.value = 0;
            }
          },
          child: useRail
              ? buildRailScaffold()
              : Scaffold(
                  body: stackWidget,
                  bottomNavigationBar: NavigationBar(
                    selectedIndex: tabIdx.value,
                    onDestinationSelected: onSelectTab,
                    destinations: [
                      NavigationDestination(icon: const Icon(Icons.home), label: t('home')),
                      NavigationDestination(icon: const Icon(Icons.folder), label: t('files')),
                      NavigationDestination(icon: const Icon(Icons.star), label: t('favs')),
                      NavigationDestination(icon: const Icon(Icons.settings), label: t('settings')),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// Official-style file row with TRUE dynamic thumbnail size (not capped by ListTile).
class FileTile extends StatelessWidget {
  final FInfo f;
  final List<FInfo> siblings;
  final bool selected;
  final bool selectionMode;
  final bool showOpenLocation;
  final String? subtitleExtra;
  final VoidCallback? onSelectToggle;
  final VoidCallback? onLongPressSelect;
  final VoidCallback? onStartSelect;

  const FileTile(
    this.f,
    this.siblings, {
    this.selected = false,
    this.selectionMode = false,
    this.showOpenLocation = false,
    this.subtitleExtra,
    this.onSelectToggle,
    this.onLongPressSelect,
    this.onStartSelect,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.thumbSize, AppState.selectionPreviewEnabled]),
      builder: (_, _) {
        final thumbSz = AppState.thumbSize.value;
        final rad = (thumbSz * 0.19).clamp(8.0, 16.0);
        return RepaintBoundary(
          child: Material(
            color: selected ? cs.primaryContainer.withValues(alpha: 0.48) : Colors.transparent,
          child: InkWell(
            onTap: selectionMode ? onSelectToggle : () => openFile(context, f, siblings: siblings),
            onLongPress: onLongPressSelect ??
                () => showFileOrFolderActionsSheet(
                      context,
                      File(f.path),
                      siblings: siblings,
                      showOpenLocation: showOpenLocation,
                      onStartSelect: onStartSelect,
                    ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                SizedBox(
                  width: thumbSz,
                  height: thumbSz,
                  child: Stack(children: [
                    FileThumbnail(f, size: thumbSz, radius: rad),
                    if (selectionMode)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: selected ? cs.primary.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(rad),
                            border: Border.all(color: selected ? cs.primary : Colors.white70, width: 2.2),
                          ),
                          child: Align(
                            alignment: Alignment.topRight,
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                                color: selected ? Colors.white : Colors.white70,
                                size: (thumbSz * 0.34).clamp(18.0, 26.0),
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
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(
                            f.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: cs.onSurface, fontSize: 14.5, height: 1.25),
                          ),
                        ),
                        ValueListenableBuilder<List<String>>(
                          valueListenable: AppState.favs,
                          builder: (_, _, _) => currentFavsSet().contains(f.path)
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 4),
                                  child: Icon(Icons.star_rounded, color: Colors.amber, size: 17),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ]),
                      const SizedBox(height: 3),
                      Row(children: [
                        Expanded(
                          child: Text(
                            subtitleExtra ?? fmtDateShort(f.modified),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          fmtSize(f.size),
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                        ),
                      ]),
                    ],
                  ),
                ),
                if (selectionMode)
                  (AppState.selectionPreviewEnabled.value
                      ? IconButton(
                          tooltip: tr('فتح / معاينة مع إبقاء التحديد', 'Preview (keep selection)'),
                          icon: Icon(Icons.visibility_rounded, color: cs.primary),
                          onPressed: () => openFile(context, f, siblings: siblings),
                        )
                      : const SizedBox.shrink())
                else
                  IconButton(
                    icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
                    onPressed: () => showFileOrFolderActionsSheet(
                      context,
                      File(f.path),
                      siblings: siblings,
                      showOpenLocation: showOpenLocation,
                      onStartSelect: onStartSelect,
                    ),
                  ),
              ]),
            ),
          ),
          ),
        );
      },
    );
  }
}

List<FInfo> sorted(List<FInfo> l) => sortItems<FInfo>(
    l, AppState.sortBy.value, AppState.asc.value, (x) => x.name, (x) => x.modified, (x) => x.size, (x) => x.type,
    location: (x) => locationSortKey(x.path));

Widget sortButton() => ListenableBuilder(
      listenable: Listenable.merge([AppState.sortBy, AppState.asc, AppState.lang]),
      builder: (c, _) => PopupMenuButton<String>(
        icon: const Icon(Icons.sort),
        onSelected: (v) {
          if (v == 'asc') {
            AppState.setSort(AppState.sortBy.value, !AppState.asc.value);
          } else {
            AppState.setSort(SortBy.values.byName(v), AppState.asc.value);
          }
        },
        itemBuilder: (_) => [
          for (final s in SortBy.values)
            CheckedPopupMenuItem(value: s.name, checked: AppState.sortBy.value == s, child: Text(t(s.name))),
          const PopupMenuDivider(),
          CheckedPopupMenuItem(value: 'asc', checked: AppState.asc.value, child: Text(t('asc'))),
        ],
      ),
    );

/// Universal multi-selectable file list/grid used in Categories, Favorites, Search, and Home.
class SelectableFileList extends StatefulWidget {
  final List<FInfo> files;
  final bool showOpenLocation;
  final bool showVolumeFilter;
  final bool showTopSelectHeader;
  final bool allowGrid;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final Widget? topBanner;
  final ValueChanged<bool>? onSelectionModeChanged;
  final int externalSelectTrigger;
  final String? scrollStorageKey;

  const SelectableFileList(
    this.files, {
    this.showOpenLocation = true,
    this.showVolumeFilter = true,
    this.showTopSelectHeader = true,
    this.allowGrid = true,
    this.shrinkWrap = false,
    this.physics,
    this.topBanner,
    this.onSelectionModeChanged,
    this.externalSelectTrigger = 0,
    this.scrollStorageKey,
    super.key,
  });

  @override
  State<SelectableFileList> createState() => _SelectableFileListState();
}

class _SelectableFileListState extends State<SelectableFileList> {
  final Set<String> _selected = {};
  bool _manualSelecting = false;
  String? _volFilter;
  bool get _selecting => _manualSelecting || _selected.isNotEmpty;

  // Memoized volume counts + sorted file list so selection toggles never re-sort thousands of items
  List<FInfo>? _lastFilesRef;
  int _lastFilesLen = -1;
  int _lastVolsLen = -1;
  String? _lastVolFilterUsed;
  SortBy? _lastSortBy;
  bool? _lastAsc;
  Map<String, int> _cachedVolCounts = const {};
  List<FInfo> _cachedSorted = const [];

  @override
  void dispose() {
    if (activeSelectionClearer.value == _clear) {
      activeSelectionClearer.value = null;
    }
    super.dispose();
  }

  void _syncClearer() {
    if (_selecting) {
      activeSelectionClearer.value = _clear;
    } else if (activeSelectionClearer.value == _clear) {
      activeSelectionClearer.value = null;
    }
  }

  @override
  void didUpdateWidget(covariant SelectableFileList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.externalSelectTrigger != oldWidget.externalSelectTrigger) {
      _toggleSelectionMode();
    }
    if (_selected.isNotEmpty) {
      final valid = widget.files.map((e) => e.path).toSet();
      _selected.removeWhere((x) => !valid.contains(x));
    }
    if (!_selecting && activeSelectionClearer.value == _clear) {
      activeSelectionClearer.value = null;
    }
  }

  void _toggleSelectionMode() {
    setState(() {
      if (_selecting) {
        _manualSelecting = false;
        _selected.clear();
      } else {
        _manualSelecting = true;
      }
    });
    _syncClearer();
    widget.onSelectionModeChanged?.call(_selecting);
  }

  void _toggle(String path) {
    setState(() {
      if (!_selected.remove(path)) _selected.add(path);
      if (_selected.isEmpty) _manualSelecting = false;
    });
    _syncClearer();
    widget.onSelectionModeChanged?.call(_selecting);
  }

  void _clear() {
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _manualSelecting = false;
    });
    _syncClearer();
    widget.onSelectionModeChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.files.isEmpty) return Center(child: Text(t('empty')));
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([
        AppState.filesGridView,
        AppState.thumbSize,
        AppState.selectionPreviewEnabled,
        AppState.pinScrollOnSelect,
        storageVolumes,
      ]),
      builder: (_, _) {
        final curSort = AppState.sortBy.value;
        final curAsc = AppState.asc.value;
        final curVolsLen = storageVolumes.value.length;
        if (!identical(widget.files, _lastFilesRef) ||
            widget.files.length != _lastFilesLen ||
            curVolsLen != _lastVolsLen) {
          final vc = <String, int>{};
          for (final f in widget.files) {
            final vp = volumeForPath(f.path).path;
            vc[vp] = (vc[vp] ?? 0) + 1;
          }
          _cachedVolCounts = vc;
          _lastFilesRef = widget.files;
          _lastFilesLen = widget.files.length;
          _lastVolsLen = curVolsLen;
          _lastSortBy = null;
        }
        final volCounts = _cachedVolCounts;
        final activeVols = storageVolumes.value.where((v) => (volCounts[v.path] ?? 0) > 0).toList();
        final activeVolFilter = (_volFilter != null && volCounts.containsKey(_volFilter)) ? _volFilter : null;
        if (_lastSortBy != curSort || _lastAsc != curAsc || _lastVolFilterUsed != activeVolFilter) {
          final scoped = activeVolFilter == null
              ? widget.files
              : widget.files.where((f) => volumeForPath(f.path).path == activeVolFilter).toList();
          _cachedSorted = sorted(scoped);
          _lastSortBy = curSort;
          _lastAsc = curAsc;
          _lastVolFilterUsed = activeVolFilter;
        }
        final s = _cachedSorted;
        final showVolChips = widget.showVolumeFilter && (storageVolumes.value.length > 1 || volCounts.length > 1) && activeVols.isNotEmpty;

        final isGrid = widget.allowGrid && AppState.filesGridView.value && !widget.shrinkWrap;
        final thumbSz = AppState.thumbSize.value;

        String? subOf(FInfo f) => widget.showOpenLocation
            ? '${friendlyVolumeTitle(volumeForPath(f.path))} • ${fmtDateShort(f.modified)}'
            : null;

        Widget volumeFilterBar() {
          if (!showVolChips) return const SizedBox.shrink();
          return SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 4, left: 2),
                  child: ChoiceChip(
                    label: Text('${tr('الكل', 'All')} (${widget.files.length})'),
                    selected: activeVolFilter == null,
                    onSelected: (_) => setState(() => _volFilter = null),
                  ),
                ),
                for (final v in activeVols)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      avatar: Icon(volumeIcon(v), size: 16),
                      label: Text('${friendlyVolumeTitle(v)} (${volCounts[v.path]})'),
                      selected: activeVolFilter == v.path,
                      onSelected: (_) => setState(() => _volFilter = v.path),
                    ),
                  ),
              ],
            ),
          );
        }

        Widget headerBar() {
          if (_selecting) {
            final allSel = s.isNotEmpty && _selected.length == s.length;
            return Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.7),
                border: Border(bottom: BorderSide(color: cs.outlineVariant)),
              ),
              child: Row(children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: _clear,
                ),
                Expanded(
                  child: Text(
                    '${_selected.length} ${tr('محدد', 'selected')}',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  icon: Icon(allSel ? Icons.deselect : Icons.select_all, size: 18),
                  label: Text(allSel ? tr('إلغاء الكل', 'None') : tr('الكل', 'All')),
                  onPressed: () {
                    setState(() {
                      if (allSel) {
                        _selected.clear();
                      } else {
                        _selected
                          ..clear()
                          ..addAll(s.map((e) => e.path));
                      }
                    });
                    _syncClearer();
                  },
                ),
              ]),
            );
          }
          if (!widget.showTopSelectHeader) return const SizedBox.shrink();
          return SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${s.length} ${tr('ملف', 'file(s)')}',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  icon: const Icon(Icons.checklist_rtl_rounded, size: 18),
                  label: Text(tr('تحديد', 'Select'), style: const TextStyle(fontSize: 12.5)),
                  onPressed: _toggleSelectionMode,
                ),
              ]),
            ),
          );
        }

        if (widget.shrinkWrap) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            volumeFilterBar(),
            if (_selecting || widget.showTopSelectHeader) headerBar(),
            if (isWideScreen(context))
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: (thumbSz + 24).clamp(74, 140),
                ),
                itemCount: s.length,
                itemBuilder: (_, i) {
                  final f = s[i];
                  return FileTile(
                    f,
                    s,
                    selected: _selected.contains(f.path),
                    selectionMode: _selecting,
                    showOpenLocation: widget.showOpenLocation,
                    subtitleExtra: subOf(f),
                    onSelectToggle: () => _toggle(f.path),
                    onLongPressSelect: () => _toggle(f.path),
                    onStartSelect: () => _toggle(f.path),
                  );
                },
              )
            else
              for (final f in s)
                FileTile(
                  f,
                  s,
                  selected: _selected.contains(f.path),
                  selectionMode: _selecting,
                  showOpenLocation: widget.showOpenLocation,
                  subtitleExtra: subOf(f),
                  onSelectToggle: () => _toggle(f.path),
                  onLongPressSelect: () => _toggle(f.path),
                  onStartSelect: () => _toggle(f.path),
                ),
            if (_selecting)
              MultiSelectActionBar(paths: _selected.toList(), onClearSelection: _clear),
          ]);
        }

        return Column(children: [
          ?widget.topBanner,
          volumeFilterBar(),
          headerBar(),
          Expanded(
            child: s.isEmpty
                ? Center(child: Text(t('empty')))
                : AppScrollbar(
                    storageKey: widget.scrollStorageKey,
                    builder: (_, sc) {
                      if (isGrid) {
                        final cols = adaptiveCols(
                          MediaQuery.sizeOf(context).width - (isWideScreen(context) ? 90 : 0),
                          tileWidth: (thumbSz + 58).clamp(108, 175),
                          min: 2,
                          max: 7,
                        );
                        return GridView.builder(
                          key: AppState.pinScrollOnSelect.value
                              ? PageStorageKey<String>('sel_grid_${widget.scrollStorageKey ?? identityHashCode(this)}')
                              : null,
                          controller: sc,
                          cacheExtent: 600,
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 80),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            childAspectRatio: 0.78,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                          itemCount: s.length,
                          itemBuilder: (_, i) {
                            final f = s[i];
                            final sel = _selected.contains(f.path);
                            final gThumb = (thumbSz * 1.15).clamp(54.0, 128.0);
                            return Card(
                              margin: EdgeInsets.zero,
                              color: sel ? cs.primaryContainer : null,
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: _selecting ? () => _toggle(f.path) : () => openFile(context, f, siblings: s),
                                onLongPress: () => _toggle(f.path),
                                child: Stack(children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
                                    child: Column(children: [
                                      Expanded(child: Center(child: FileThumbnail(f, size: gThumb, radius: 12))),
                                      const SizedBox(height: 5),
                                      Text(
                                        f.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 11.5, height: 1.15),
                                      ),
                                      Text(
                                        fmtSize(f.size),
                                        style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                                      ),
                                    ]),
                                  ),
                                  if (_selecting) ...[
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: Icon(
                                        sel ? Icons.check_circle : Icons.radio_button_unchecked,
                                        color: sel ? cs.primary : Colors.grey,
                                        size: 22,
                                      ),
                                    ),
                                    if (AppState.selectionPreviewEnabled.value)
                                      Positioned(
                                        top: 2,
                                        left: 2,
                                        child: Material(
                                          color: Colors.black54,
                                          shape: const CircleBorder(),
                                          child: InkWell(
                                            customBorder: const CircleBorder(),
                                            onTap: () => openFile(context, f, siblings: s),
                                            child: const Padding(
                                              padding: EdgeInsets.all(5),
                                              child: Icon(Icons.visibility_rounded, size: 15, color: Colors.white),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ] else
                                    Positioned(
                                      top: 0,
                                      left: 0,
                                      child: SizedBox(
                                        width: 28,
                                        height: 28,
                                        child: IconButton(
                                          padding: EdgeInsets.zero,
                                          icon: Icon(Icons.more_vert, size: 17, color: cs.onSurfaceVariant),
                                          onPressed: () => showFileOrFolderActionsSheet(
                                            context,
                                            File(f.path),
                                            siblings: s,
                                            showOpenLocation: widget.showOpenLocation,
                                            onStartSelect: () => _toggle(f.path),
                                          ),
                                        ),
                                      ),
                                    ),
                                ]),
                              ),
                            );
                          },
                        );
                      }
                      return ListView.builder(
                        key: AppState.pinScrollOnSelect.value
                            ? PageStorageKey<String>('sel_list_${widget.scrollStorageKey ?? identityHashCode(this)}')
                            : null,
                        controller: sc,
                        cacheExtent: 600,
                        padding: const EdgeInsets.only(bottom: 80),
                        physics: widget.physics,
                        itemCount: s.length,
                        itemBuilder: (_, i) {
                          final f = s[i];
                          return FileTile(
                            f,
                            s,
                            selected: _selected.contains(f.path),
                            selectionMode: _selecting,
                            showOpenLocation: widget.showOpenLocation,
                            subtitleExtra: subOf(f),
                            onSelectToggle: () => _toggle(f.path),
                            onLongPressSelect: () => _toggle(f.path),
                            onStartSelect: () => _toggle(f.path),
                          );
                        },
                      );
                    },
                  ),
          ),
          if (_selecting)
            MultiSelectActionBar(paths: _selected.toList(), onClearSelection: _clear),
        ]);
      },
    );
  }
}

class FileList extends StatelessWidget {
  final List<FInfo> files;
  final bool showOpenLocation;
  const FileList(this.files, {this.showOpenLocation = true, super.key});
  @override
  Widget build(BuildContext context) =>
      SelectableFileList(files, showOpenLocation: showOpenLocation);
}

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        index,
        AppState.recents,
        AppState.lang,
        AppState.sortBy,
        AppState.asc,
        storageVolumes,
        fileManagerRev,
      ]),
      builder: (_, _) {
        final all = index.value;
        final cats = FType.values.toList();
        final catCounts = all == null ? const <FType, int>{} : indexCountsByType(all);
        final rec = resolveIndexedFiles(AppState.recents.value, limit: 16);
        final vols = storageVolumes.value;
        final extVols = vols.where((v) => !v.isPrimary).toList();
        final contentW = MediaQuery.sizeOf(context).width - (isWideScreen(context) ? 90 : 0);
        final catCols = adaptiveCols(contentW, tileWidth: 112, min: 3, max: 6);
        return Scaffold(
          appBar: AppBar(
            title: Row(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset('assets/app_icon.png', width: 30, height: 30),
              ),
              const SizedBox(width: 10),
              const Text('View All'),
            ]),
            actions: [
              sortButton(),
              IconButton(
                tooltip: tr('تحديث', 'Refresh'),
                icon: const Icon(Icons.refresh),
                onPressed: () {
                  loadIndex();
                  notifyCmd(context, tr('جاري تحديث الملفات ووحدات التخزين...', 'Refreshing files & drives...'), icon: Icons.refresh);
                },
              ),
              IconButton(
                tooltip: t('search'),
                icon: const Icon(Icons.search),
                onPressed: () => showSearch(context: context, delegate: Search()),
              ),
            ],
          ),
          body: all == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  ValueListenableBuilder<bool>(
                    valueListenable: indexRefreshing,
                    builder: (_, refreshing, _) => refreshing
                        ? const LinearProgressIndicator(minHeight: 2.5)
                        : const SizedBox.shrink(),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: loadIndex,
                      child: AppScrollbar(
                        storageKey: 'home_tab',
                        builder: (_, sc) => ListView(
                      controller: sc,
                      cacheExtent: 600,
                      children: [
                        if (extVols.isNotEmpty)
                          SizedBox(
                            height: 46,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                              itemCount: extVols.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 8),
                              itemBuilder: (_, i) {
                                final v = extVols[i];
                                return ActionChip(
                                  avatar: Icon(volumeIcon(v), size: 17, color: Colors.blue),
                                  label: Text(friendlyVolumeTitle(v), style: const TextStyle(fontSize: 12)),
                                  onPressed: () {
                                    clearCategoryFilters();
                                    curDir.value = v.path;
                                    tabIdx.value = 1;
                                  },
                                );
                              },
                            ),
                          ),
                        const OpenPdfTabsBanner(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          child: Text(tr('الأدوات السريعة', 'Quick tools'), style: Theme.of(context).textTheme.titleMedium),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Column(children: [
                            Row(children: [
                              Expanded(
                                child: Card(
                                  elevation: 2,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PdfToolsScreen())),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                                      child: Row(children: [
                                        const ToolThumb(ThumbKind.annotate, size: 46),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            tr('أدوات PDF\nالشاملة', 'PDF Tools\nHub'),
                                            style: const TextStyle(fontSize: 13.5),
                                          ),
                                        ),
                                      ]),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Card(
                                  elevation: 2,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImageConvertScreen())),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                                      child: Row(children: [
                                        const ToolThumb(ThumbKind.imgConvert, size: 46),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            tr('تحويل صيغ\nالصور', 'Image\nConverter'),
                                            style: const TextStyle(fontSize: 13.5),
                                          ),
                                        ),
                                      ]),
                                    ),
                                  ),
                                ),
                              ),
                            ]),
                            const SizedBox(height: 6),
                            Card(
                              elevation: 2,
                              color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.55),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => showCreateNewHubSheet(context),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                                  child: Row(children: [
                                    const ToolThumb(ThumbKind.saveAs, size: 44),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(tr('إنشاء ملف / جدول جديد (واختيار مكان الحفظ)', 'Create File / Table (Choose Save Folder)'),
                                            style: const TextStyle(fontSize: 13.5)),
                                        Text(tr('جدول Excel/CSV • مستند Word • شرائح • PDF • مجلد • ZIP', 'XLSX/CSV • DOCX • PPTX • PDF • Folder • ZIP'),
                                            style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                      ]),
                                    ),
                                    const Icon(Icons.add_circle_rounded, color: Colors.blue),
                                  ]),
                                ),
                              ),
                            ),
                          ]),
                        ),
                        ValueListenableBuilder<List<TrashItem>>(
                          valueListenable: TrashManager.instance.items,
                          builder: (_, trashItems, _) => Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                            child: Card(
                              elevation: 1.5,
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                dense: true,
                                leading: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: Colors.red.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Icon(Icons.auto_delete_rounded, color: Colors.red),
                                ),
                                title: Text(tr('المحذوفة مؤخراً', 'Recently Deleted')),
                                subtitle: Text(
                                  trashItems.isEmpty
                                      ? tr('لا توجد عناصر محذوفة حالياً', 'No deleted items')
                                      : '${trashItems.length} ${tr('عنصر', 'items')} • ${fmtSize(TrashManager.instance.totalBytes)}',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                trailing: const Icon(Icons.chevron_left),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const RecentlyDeletedScreen()),
                                ),
                              ),
                            ),
                          ),
                        ),
                        HomeAppFoldersSection(all),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(t('categories'), style: Theme.of(context).textTheme.titleMedium),
                        ),
                        GridView.count(
                          crossAxisCount: catCols,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.96,
                          children: [
                            for (final c in cats)
                              Card(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    clearCategoryFilters();
                                    catFilter.value = c;
                                    tabIdx.value = 1;
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(6),
                                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                      Icon(iconOf(c), color: colorOf(c), size: 30),
                                      const SizedBox(height: 4),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(t(c.name), maxLines: 1),
                                        ),
                                      ),
                                      Text(
                                        '${catCounts[c] ?? 0}',
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ]),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
                          child: Text(t('recent'), style: Theme.of(context).textTheme.titleMedium),
                        ),
                        if (rec.isEmpty)
                          Padding(padding: const EdgeInsets.all(12), child: Text(t('empty')))
                        else
                          SelectableFileList(
                            rec.take(16).toList(),
                            shrinkWrap: true,
                            allowGrid: false,
                            showOpenLocation: true,
                          ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
                  ),
                ]),
        );
      },
    );
  }
}

class Search extends SearchDelegate<void> {
  @override
  String get searchFieldLabel => t('search');
  @override
  List<Widget> buildActions(BuildContext c) => [IconButton(icon: const Icon(Icons.clear), onPressed: () => query = '')];
  @override
  Widget buildLeading(BuildContext c) => IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => close(c, null));
  @override
  Widget buildResults(BuildContext c) => _res();
  @override
  Widget buildSuggestions(BuildContext c) => _res();
  Widget _res() {
    final q = query.toLowerCase();
    if (q.isEmpty) return const SizedBox();
    return SelectableFileList(
      (index.value ?? []).where((f) => f.name.toLowerCase().contains(q)).toList(),
      showOpenLocation: true,
    );
  }
}

/// Non-blocking async folder item counter cache so scrolling through directories
/// never runs synchronous Directory.listSync() on the main UI thread.
class _AsyncFolderCountCache {
  final _notifiers = <String, ValueNotifier<int?>>{};
  final _queued = <String>{};
  final _queue = <String>[];
  int _inFlight = 0;
  int _rev = -1;

  void syncRev(int rev) {
    if (_rev == rev) return;
    _rev = rev;
    _queue.clear();
    _queued.clear();
    for (final vn in _notifiers.values) {
      vn.value = null;
    }
  }

  ValueNotifier<int?> notifierFor(String dirPath) {
    final vn = _notifiers.putIfAbsent(dirPath, () => ValueNotifier<int?>(null));
    if (vn.value == null && _queued.add(dirPath)) {
      _queue.add(dirPath);
      _drain();
    }
    return vn;
  }

  void _drain() {
    while (_inFlight < 3 && _queue.isNotEmpty) {
      final path = _queue.removeAt(0);
      final snapRev = _rev;
      _inFlight++;
      Directory(path)
          .list(followLinks: false)
          .length
          .then((len) {
            if (_rev == snapRev) {
              _notifiers[path]?.value = len;
            }
          })
          .catchError((_) {})
          .whenComplete(() {
            _inFlight--;
            _drain();
          });
    }
  }

  void dispose() {
    _queue.clear();
    _queued.clear();
    for (final vn in _notifiers.values) {
      vn.dispose();
    }
    _notifiers.clear();
  }
}

class FilesTab extends StatefulWidget {
  const FilesTab({super.key});
  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  final Set<String> _selected = {};
  final Set<String> _catFolderSel = {};
  int _catSelectTrigger = 0;
  bool _manualSelecting = false;
  bool _manualCatFolderSelecting = false;
  bool get _selecting => _manualSelecting || _selected.isNotEmpty;
  bool get _catFolderSelecting => _manualCatFolderSelecting || _catFolderSel.isNotEmpty;

  final _folderCounts = _AsyncFolderCountCache();

  // Cached directory listing hydrated instantly from currentCatalog() and reconciled off-thread.
  String? _cachedDirKey;
  List<Directory> _cachedFolders = const [];
  List<FInfo> _cachedFiles = const [];
  bool _dirLoading = false;
  bool _dirRestricted = false;

  void _ensureDirCache(String dirPath) {
    final showHidden = AppState.showHiddenFiles.value;
    final key = '$dirPath|${fileManagerRev.value}|$showHidden|${AppState.sortBy.value.index}|${AppState.asc.value}';
    if (_cachedDirKey == key) return;
    _cachedDirKey = key;

    final normDir = dirPath.replaceAll(RegExp(r'/+$'), '');
    final catalog = currentCatalog();
    final catDirs = (catalog.subdirsByParent[normDir] ?? const <String>[])
        .where((dp) => showHidden || !p.basename(dp).startsWith('.'))
        .toList()
      ..sort((a, b) => p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()));
    final catFiles = (catalog.byParent[normDir] ?? const <FInfo>[])
        .where((f) => showHidden || !f.name.startsWith('.'))
        .toList();
    _cachedFolders = catDirs.map((dp) => Directory(dp)).toList();
    _cachedFiles = sorted(catFiles);
    _dirLoading = true;
    _dirRestricted = false;

    unawaited(_loadDirAsync(dirPath, key, showHidden));
  }

  Future<void> _loadDirAsync(String dirPath, String key, bool showHidden) async {
    final res = await compute(_listDirRawIsolate, {'dir': dirPath, 'showHidden': showHidden});
    if (!mounted || _cachedDirKey != key) return;
    final byPath = currentCatalog().byPath;
    final rawDirs = (res['dirs'] as List<dynamic>? ?? const []).cast<String>();
    final rawFiles = (res['files'] as List<dynamic>? ?? const []);
    final files = <FInfo>[];
    for (final item in rawFiles) {
      final row = item as List<dynamic>;
      final fp = row[0] as String;
      final existing = byPath[fp];
      if (existing != null) {
        files.add(existing);
      } else {
        files.add(FInfo(
          fp,
          (row[1] as num).toInt(),
          DateTime.fromMillisecondsSinceEpoch((row[2] as num).toInt()),
        ));
      }
    }
    setState(() {
      _cachedFolders = rawDirs.map((dp) => Directory(dp)).toList();
      _cachedFiles = sorted(files);
      _dirRestricted = res['restricted'] == true;
      _dirLoading = false;
    });
  }

  @override
  void initState() {
    super.initState();
    refreshVolumes();
    fileManagerRev.addListener(_onManagerRev);
  }

  @override
  void dispose() {
    _folderCounts.dispose();
    fileManagerRev.removeListener(_onManagerRev);
    if (activeSelectionClearer.value == _clearAllSelection) {
      activeSelectionClearer.value = null;
    }
    super.dispose();
  }

  void _syncSelClearer() {
    if (_selecting || _catFolderSelecting) {
      activeSelectionClearer.value = _clearAllSelection;
    } else if (activeSelectionClearer.value == _clearAllSelection) {
      activeSelectionClearer.value = null;
    }
  }

  void _clearAllSelection() {
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _manualSelecting = false;
      _catFolderSel.clear();
      _manualCatFolderSelecting = false;
    });
    _syncSelClearer();
  }

  void _onManagerRev() {
    refreshVolumes();
    if (mounted) {
      _selected.removeWhere((x) => !File(x).existsSync() && !Directory(x).existsSync());
      _catFolderSel.removeWhere((x) => !Directory(x).existsSync());
      _syncSelClearer();
      setState(() {});
    }
  }

  void _toggleSelect(String path) {
    setState(() {
      if (!_selected.remove(path)) _selected.add(path);
      if (_selected.isEmpty) _manualSelecting = false;
    });
    _syncSelClearer();
  }

  void _toggleCatFolderSel(String dirPath) {
    setState(() {
      if (!_catFolderSel.remove(dirPath)) _catFolderSel.add(dirPath);
      if (_catFolderSel.isEmpty) _manualCatFolderSelecting = false;
    });
    _syncSelClearer();
  }

  Widget _buildBreadcrumbs(BuildContext context, String path) {
    final cs = Theme.of(context).colorScheme;
    final vol = volumeForPath(path);
    final vRoot = vol.path;
    final segments = <(String, String)>[];
    segments.add((friendlyVolumeTitle(vol), vRoot));
    if (path != vRoot && path.startsWith(vRoot)) {
      final rel = path.substring(vRoot.length).split('/').where((s) => s.isNotEmpty).toList();
      var acc = vRoot;
      for (final seg in rel) {
        acc = p.join(acc, seg);
        segments.add((seg, acc));
      }
    }
    return Container(
      height: 40,
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6))),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: segments.length,
        separatorBuilder: (_, _) => Icon(Icons.chevron_left, size: 16, color: cs.onSurfaceVariant),
        itemBuilder: (_, i) {
          final isLast = i == segments.length - 1;
          return Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: isLast ? null : () => curDir.value = segments[i].$2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  segments[i].$1,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isLast ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: isLast ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStorageAndShortcuts(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final vols = storageVolumes.value;
    final activeVol = volumeForPath(curDir.value);
    final shortcuts = <(String, String, IconData)>[
      ('Download', p.join(activeVol.path, 'Download'), Icons.download_rounded),
      ('DCIM', p.join(activeVol.path, 'DCIM'), Icons.camera_alt_rounded),
      ('Pictures', p.join(activeVol.path, 'Pictures'), Icons.photo_library_rounded),
      ('Documents', p.join(activeVol.path, 'Documents'), Icons.description_rounded),
      ('View All', p.join(activeVol.path, 'View All'), Icons.auto_awesome_rounded),
      ('Android/media', p.join(activeVol.path, 'Android', 'media'), Icons.perm_media_rounded),
      ('Android/data', p.join(activeVol.path, 'Android', 'data'), Icons.folder_special_rounded),
      ('Android/obb', p.join(activeVol.path, 'Android', 'obb'), Icons.videogame_asset_outlined),
    ].where((e) => e.$1.startsWith('Android/') ? Directory(p.join(activeVol.path, 'Android')).existsSync() : Directory(e.$2).existsSync()).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 2),
        child: Row(children: [
          Expanded(
            child: Text(
              '${tr('وحدات التخزين المتاحة', 'Storage volumes')} (${vols.length})',
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            icon: const Icon(Icons.usb_rounded, size: 17),
            label: Text(tr('فحص SD/USB', 'Scan drives'), style: const TextStyle(fontSize: 12)),
            onPressed: () async {
              await loadIndex(silent: true);
              if (context.mounted) {
                notifyCmd(
                  context,
                  tr('تم العثور على ${storageVolumes.value.length} وحدة تخزين',
                      'Found ${storageVolumes.value.length} storage volume(s)'),
                  icon: Icons.sd_storage_rounded,
                );
              }
            },
          ),
        ]),
      ),
      SizedBox(
        height: 106,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          itemCount: vols.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final v = vols[i];
            final isActive = v.path == activeVol.path;
            final total = v.totalBytes;
            final free = v.freeBytes;
            final used = total > 0 ? (total - free).clamp(0, total) : 0;
            final ratio = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => curDir.value = v.path,
              child: Container(
                width: vols.length == 1 ? (MediaQuery.sizeOf(context).width - 24).clamp(240, 520) : 230,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: isActive
                      ? cs.primaryContainer.withValues(alpha: 0.58)
                      : cs.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isActive ? cs.primary : cs.outlineVariant.withValues(alpha: 0.5),
                    width: isActive ? 2 : 1,
                  ),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Row(children: [
                    Icon(volumeIcon(v), color: isActive ? cs.primary : cs.onSurfaceVariant, size: 20),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        friendlyVolumeTitle(v),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    if (v.readOnly)
                      const Icon(Icons.lock_outline, size: 14, color: Colors.amber),
                  ]),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      backgroundColor: cs.outlineVariant.withValues(alpha: 0.4),
                      color: ratio > 0.9 ? Colors.red : cs.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(
                      child: Text(
                        total > 0 ? '${fmtSize(used)} / ${fmtSize(total)}' : v.path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
                      ),
                    ),
                    if (total > 0)
                      Text(
                        '${fmtSize(free)} ${tr('متاح', 'free')}',
                        style: TextStyle(fontSize: 10.5, color: cs.primary),
                      ),
                  ]),
                ]),
              ),
            );
          },
        ),
      ),
      if (shortcuts.isNotEmpty)
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: shortcuts.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => ActionChip(
              avatar: Icon(shortcuts[i].$3, size: 16, color: cs.primary),
              label: Text(shortcuts[i].$1, style: const TextStyle(fontSize: 12)),
              onPressed: () => curDir.value = shortcuts[i].$2,
            ),
          ),
        ),
      FilesAppShortcutsStrip(index.value ?? const []),
      ValueListenableBuilder<List<TrashItem>>(
        valueListenable: TrashManager.instance.items,
        builder: (_, trashItems, _) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            ActionChip(
              avatar: const Icon(Icons.auto_delete_rounded, size: 16, color: Colors.red),
              label: Text(
                '${tr('المحذوفة مؤخراً', 'Recently Deleted')} (${trashItems.length})',
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const RecentlyDeletedScreen()),
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.folder_special_rounded, size: 16, color: Colors.blue),
              label: Text(
                tr('بيانات التطبيقات (Android/data)', 'Android/data Explorer'),
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AndroidDataExplorerScreen(initialKind: 'data')),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _buildFolderTile(BuildContext context, Directory d, double thumbSz) {
    final cs = Theme.of(context).colorScheme;
    final sel = _selected.contains(d.path);
    final friendly = friendlyFolderDisplay(d.path);
    final appMatch = classifyAppSource('${d.path}/');
    final useAppBadge = appMatch != null && friendly.badge != null;
    final countVN = AppState.asyncFolderCounts.value ? _folderCounts.notifierFor(d.path) : null;
    final rad = (thumbSz * 0.19).clamp(8.0, 16.0);
    return RepaintBoundary(
      child: Material(
        color: sel ? cs.primaryContainer.withValues(alpha: 0.48) : Colors.transparent,
        child: InkWell(
          onTap: _selecting ? () => _toggleSelect(d.path) : () => curDir.value = d.path,
          onLongPress: () => _toggleSelect(d.path),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(children: [
              SizedBox(
                width: thumbSz,
                height: thumbSz,
                child: Stack(children: [
                  useAppBadge
                      ? (countVN != null
                          ? ValueListenableBuilder<int?>(
                              valueListenable: countVN,
                              builder: (_, cnt, _) => AppFolderThumbnail(def: appMatch.def, count: cnt ?? 0, size: thumbSz),
                            )
                          : AppFolderThumbnail(def: appMatch.def, count: 0, size: thumbSz))
                      : FolderThumbnail(size: thumbSz, radius: rad),
                    if (_selecting)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: sel ? cs.primary.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(rad),
                            border: Border.all(color: sel ? cs.primary : Colors.white70, width: 2.2),
                          ),
                          child: Align(
                            alignment: Alignment.topRight,
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                sel ? Icons.check_circle : Icons.radio_button_unchecked,
                                color: Colors.white,
                                size: (thumbSz * 0.34).clamp(18.0, 26.0),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(
                      friendly.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: cs.onSurface, fontSize: 14.5),
                    ),
                    const SizedBox(height: 2),
                    countVN != null
                        ? ValueListenableBuilder<int?>(
                            valueListenable: countVN,
                            builder: (_, cnt, _) => Text(
                              cnt != null ? '$cnt ${tr('عنصر', 'items')}' : tr('مجلد', 'Folder'),
                              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                            ),
                          )
                        : Text(
                            tr('مجلد', 'Folder'),
                            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                          ),
                  ]),
                ),
                if (!_selecting)
                  IconButton(
                    icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
                    onPressed: () => showFileOrFolderActionsSheet(
                      context,
                      d,
                      onStartSelect: () => _toggleSelect(d.path),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );
  }

  Widget _buildGridItem(BuildContext context, FileSystemEntity entity, List<FInfo> files, double thumbSz, {FInfo? preInfo}) {
    final cs = Theme.of(context).colorScheme;
    final isDir = entity is Directory;
    final path = entity.path;
    final sel = _selected.contains(path);
    final fInfo = isDir ? null : (preInfo ?? infoOf(path));
    final gSize = (thumbSz * 1.12).clamp(52.0, 128.0);
    return RepaintBoundary(
      child: Card(
      margin: EdgeInsets.zero,
      color: sel ? cs.primaryContainer : null,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _selecting
            ? () => _toggleSelect(path)
            : () {
                if (isDir) {
                  curDir.value = path;
                } else {
                  openFile(context, fInfo!, siblings: files);
                }
              },
        onLongPress: () => _toggleSelect(path),
        child: Stack(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
            child: Column(children: [
              Expanded(
                child: Center(
                  child: isDir
                      ? FolderThumbnail(size: gSize, radius: 12)
                      : FileThumbnail(fInfo!, size: gSize, radius: 12),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                p.basename(path),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11.5, height: 1.15),
              ),
              if (!isDir)
                Text(
                  fmtSize(fInfo!.size),
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
            ]),
          ),
          if (_selecting) ...[
            Positioned(
              top: 4,
              right: 4,
              child: Icon(
                sel ? Icons.check_circle : Icons.radio_button_unchecked,
                color: sel ? cs.primary : Colors.grey,
                size: 22,
              ),
            ),
            if (!isDir && fInfo != null && AppState.selectionPreviewEnabled.value)
              Positioned(
                top: 2,
                left: 2,
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => openFile(context, fInfo, siblings: files),
                    child: const Padding(
                      padding: EdgeInsets.all(5),
                      child: Icon(Icons.visibility_rounded, size: 15, color: Colors.white),
                    ),
                  ),
                ),
              ),
          ] else
            Positioned(
              top: 0,
              left: 0,
              child: SizedBox(
                width: 28,
                height: 28,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_vert, size: 17, color: cs.onSurfaceVariant),
                  onPressed: () => showFileOrFolderActionsSheet(
                    context,
                    entity,
                    siblings: files,
                    onStartSelect: () => _toggleSelect(path),
                  ),
                ),
              ),
            ),
        ]),
      ),
      ),
    );
  }

  Widget _buildCategoryEssentialsStrip(BuildContext context, FType cat, String dir) {
    final chips = <(IconData, String, VoidCallback)>[
      switch (cat) {
        FType.pdf => (Icons.note_add_outlined, tr('PDF جديد', 'New PDF'), () => createBlankPdfDialog(context, initialDir: dir)),
        FType.office => (Icons.table_chart_outlined, tr('جدول جديد', 'New Table'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => ExcelSuiteScreen(initialDir: dir, startInEdit: true)))),
        FType.image => (Icons.transform, tr('تحويل صيغ', 'Convert'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ImageConvertScreen()))),
        FType.code => (Icons.table_chart_outlined, tr('جدول CSV', 'New CSV'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => ExcelSuiteScreen(initialDir: dir, preferCsv: true, startInEdit: true)))),
        FType.archive => (Icons.folder_zip_outlined, tr('إنشاء ZIP', 'New ZIP'), () => showCreateNewHubSheet(context, initialDir: dir, category: cat)),
        _ => (Icons.add_circle_outline, tr('إنشاء جديد', 'Create'), () => showCreateNewHubSheet(context, initialDir: dir, category: cat)),
      },
      if (cat == FType.pdf) ...[
        (Icons.document_scanner_rounded, tr('مسح كاميرا', 'Scan'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DocumentScannerScreen()))),
        (Icons.handyman_outlined, tr('أدوات PDF', 'PDF Hub'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PdfToolsScreen()))),
      ],
      if (cat == FType.office) ...[
        (Icons.description_outlined, tr('مستند Word', 'New Word'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => WordSuiteScreen(initialDir: dir, startInEdit: true)))),
        (Icons.slideshow_outlined, tr('عرض شرائح', 'New Slides'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => PowerPointSuiteScreen(initialDir: dir, startInEdit: true)))),
      ],
      if (cat == FType.image)
        (Icons.picture_as_pdf_outlined, tr('صور إلى PDF', 'Images→PDF'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PdfToolsScreen()))),
      if (cat == FType.code)
        (Icons.note_add_outlined, tr('ملف نصي/كود', 'New Text'), () => showCreateNewHubSheet(context, initialDir: dir, category: cat)),
    ];

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => ActionChip(
          avatar: Icon(chips[i].$1, size: 16, color: colorOf(cat)),
          label: Text(chips[i].$2, style: const TextStyle(fontSize: 12)),
          onPressed: chips[i].$3,
        ),
      ),
    );
  }

  Widget _buildCategoryView(BuildContext context, FType cat) {
    final cs = Theme.of(context).colorScheme;
    final allOfCat = currentCatalog().byType[cat] ?? const <FInfo>[];
    final byFolder = AppState.categoryByFolder.value;
    final activeVolRaw = catVolumeFilter.value;
    final activeFolder = catFolderFilter.value;
    final isGrid = AppState.filesGridView.value;
    final thumbSz = AppState.thumbSize.value;

    // Group matching files by storage volume (only volumes that actually contain this file type)
    final volMap = <String, List<FInfo>>{};
    final volByPath = <String, StorageVol>{};
    for (final v in storageVolumes.value) {
      volByPath[v.path] = v;
    }
    for (final f in allOfCat) {
      final v = volumeForPath(f.path);
      volByPath.putIfAbsent(v.path, () => v);
      volMap.putIfAbsent(v.path, () => []).add(f);
    }
    final volEntries = <(StorageVol vol, List<FInfo> files, int folderCount, int totalBytes)>[];
    final orderedPaths = <String>[
      for (final v in storageVolumes.value)
        if (volMap.containsKey(v.path)) v.path,
      for (final k in volMap.keys)
        if (!storageVolumes.value.any((v) => v.path == k)) k,
    ];
    for (final vp in orderedPaths) {
      final files = volMap[vp]!;
      final folders = files.map((f) => p.dirname(f.path)).toSet().length;
      final bytes = files.fold<int>(0, (acc, f) => acc + f.size);
      volEntries.add((volByPath[vp]!, files, folders, bytes));
    }

    final jumpToStorageBtn = IconButton(
      tooltip: tr('فتح شاشة وحدات التخزين والملفات', 'Go to Files storage screen'),
      icon: const Icon(Icons.sd_storage_rounded),
      onPressed: () {
        _clearAllSelection();
        clearCategoryFilters();
        curDir.value = volumeRootOf(curDir.value);
        tabIdx.value = 1;
      },
    );

    // Stage 1: Primary Storage Location Selection (Phone / SD / USB)
    final effectiveVol = (activeVolRaw != null && activeVolRaw != '__ALL__' && !volMap.containsKey(activeVolRaw))
        ? null
        : activeVolRaw;
    if (effectiveVol == null) {
      if (_catFolderSel.isNotEmpty || _manualCatFolderSelecting) {
        _catFolderSel.clear();
        _manualCatFolderSelecting = false;
      }
      final wide = isWideScreen(context);
      return Scaffold(
        floatingActionButtonLocation: appCreateFabLocation(),
        floatingActionButton: AppCreateFab(
          heroTag: 'cat_fab_1',
          onPressed: () => showCreateNewHubSheet(context, initialDir: curDir.value, category: cat),
        ),
        appBar: AppBar(
          title: Text('${t(cat.name)} — ${tr('أماكن التخزين', 'Storage locations')}', overflow: TextOverflow.ellipsis),
          leading: BackButton(onPressed: stepBackFromCategory),
          actions: [
            IconButton(
              tooltip: tr('فحص وتحديث SD/USB', 'Scan & refresh drives'),
              icon: const Icon(Icons.refresh),
              onPressed: () {
                loadIndex();
                notifyCmd(context, tr('جاري فحص وحدات التخزين...', 'Scanning storage drives...'), icon: Icons.sd_storage_rounded);
              },
            ),
            IconButton(
              tooltip: t('search'),
              icon: const Icon(Icons.search),
              onPressed: () => showSearch(context: context, delegate: Search()),
            ),
          ],
        ),
        body: Column(children: [
          _buildCategoryEssentialsStrip(context, cat, curDir.value),
          if (cat == FType.pdf) const OpenPdfTabsBanner(),
          CategoryAppFoldersStrip(categoryFiles: allOfCat, category: cat),
          Expanded(
            child: index.value == null
                ? const Center(child: CircularProgressIndicator())
                : volEntries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(iconOf(cat), size: 56, color: colorOf(cat).withValues(alpha: 0.6)),
                        const SizedBox(height: 12),
                        Text(tr('لا توجد ملفات ${t(cat.name)} في أي وحدة تخزين', 'No ${t(cat.name)} files found on any drive')),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.usb_rounded),
                          label: Text(tr('فحص SD/USB', 'Scan SD/USB')),
                          onPressed: () => loadIndex(),
                        ),
                      ]),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: loadIndex,
                    child: AppScrollbar(
                      storageKey: 'cat_stage1_${cat.name}',
                      builder: (_, sc) {
                        Widget buildVolCard(StorageVol vol, List<FInfo> files, int folderCount, int totalBytes) {
                          final total = vol.totalBytes;
                          final free = vol.freeBytes;
                          final used = total > 0 ? (total - free).clamp(0, total) : 0;
                          final ratio = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
                          return Card(
                            elevation: 1.5,
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                _clearAllSelection();
                                curDir.value = vol.path;
                                catFolderFilter.value = null;
                                catVolumeFilter.value = vol.path;
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                                  Row(children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        color: colorOf(cat).withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(volumeIcon(vol), color: colorOf(cat), size: 28),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Row(children: [
                                          Expanded(
                                            child: Text(
                                              friendlyVolumeTitle(vol),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 16),
                                            ),
                                          ),
                                          if (vol.readOnly)
                                            const Icon(Icons.lock_outline, size: 15, color: Colors.amber),
                                        ]),
                                        const SizedBox(height: 3),
                                        Text(
                                          '$folderCount ${tr('مجلد', 'folder(s)')} • ${fmtSize(totalBytes)}',
                                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                        ),
                                      ]),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: colorOf(cat),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        '${files.length} ${t(cat.name)}',
                                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.chevron_left, color: Colors.grey),
                                  ]),
                                  if (total > 0) ...[
                                    const SizedBox(height: 10),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: ratio,
                                        minHeight: 6,
                                        backgroundColor: cs.outlineVariant.withValues(alpha: 0.4),
                                        color: ratio > 0.9 ? Colors.red : cs.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(children: [
                                      Expanded(
                                        child: Text(
                                          '${fmtSize(used)} / ${fmtSize(total)}',
                                          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                                        ),
                                      ),
                                      Text(
                                        '${fmtSize(free)} ${tr('متاح', 'free')}',
                                        style: TextStyle(fontSize: 11, color: cs.primary),
                                      ),
                                    ]),
                                  ],
                                ]),
                              ),
                            ),
                          );
                        }

                        final totalFoldersAll = allOfCat.map((f) => p.dirname(f.path)).toSet().length;
                        final totalBytesAll = allOfCat.fold<int>(0, (acc, f) => acc + f.size);
                        final allCard = Card(
                          color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              _clearAllSelection();
                              catFolderFilter.value = null;
                              catVolumeFilter.value = '__ALL__';
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(Icons.layers_rounded, color: cs.primary, size: 26),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(tr('كل وحدات التخزين معاً', 'All storage locations'), style: const TextStyle(fontSize: 15)),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${volEntries.length} ${tr('وحدات', 'drives')} • $totalFoldersAll ${tr('مجلد', 'folder(s)')} • ${fmtSize(totalBytesAll)}',
                                      style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                                    ),
                                  ]),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: cs.primary,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${allOfCat.length}',
                                    style: TextStyle(color: cs.onPrimary, fontSize: 12, fontWeight: FontWeight.w800),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(Icons.chevron_left, color: Colors.grey),
                              ]),
                            ),
                          ),
                        );

                        return ListView(
                          controller: sc,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                              child: Text(
                                tr('اختر مكان التخزين لعرض مجلدات وملفات ${t(cat.name)}:',
                                    'Choose a storage location to view ${t(cat.name)} folders & files:'),
                                style: TextStyle(fontSize: 13.5, color: cs.onSurfaceVariant),
                              ),
                            ),
                            if (wide && volEntries.length > 1)
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  mainAxisExtent: 142,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                ),
                                itemCount: volEntries.length,
                                itemBuilder: (_, i) {
                                  final e = volEntries[i];
                                  return buildVolCard(e.$1, e.$2, e.$3, e.$4);
                                },
                              )
                            else
                              for (final e in volEntries) ...[
                                buildVolCard(e.$1, e.$2, e.$3, e.$4),
                                const SizedBox(height: 8),
                              ],
                            if (volEntries.length > 1) ...[
                              const SizedBox(height: 6),
                              allCard,
                            ],
                          ],
                        );
                      },
                    ),
                  ),
          ),
        ]),
      );
    }

    final scopedFiles = effectiveVol == '__ALL__'
        ? allOfCat
        : allOfCat.where((f) => volumeForPath(f.path).path == effectiveVol).toList();
    final volTitle = effectiveVol == '__ALL__'
        ? tr('كل الوحدات', 'All drives')
        : friendlyVolumeTitle(volByPath[effectiveVol] ?? volumeForPath(effectiveVol));

    Widget? volumeSwitchBar() {
      if (volEntries.length <= 1) return null;
      return SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          children: [
            for (final e in volEntries)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  avatar: Icon(volumeIcon(e.$1), size: 16),
                  label: Text('${friendlyVolumeTitle(e.$1)} (${e.$2.length})'),
                  selected: effectiveVol == e.$1.path,
                  onSelected: (_) {
                    _clearAllSelection();
                    curDir.value = e.$1.path;
                    catFolderFilter.value = null;
                    catVolumeFilter.value = e.$1.path;
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                avatar: const Icon(Icons.layers_rounded, size: 16),
                label: Text('${tr('الكل', 'All')} (${allOfCat.length})'),
                selected: effectiveVol == '__ALL__',
                onSelected: (_) {
                  _clearAllSelection();
                  catFolderFilter.value = null;
                  catVolumeFilter.value = '__ALL__';
                },
              ),
            ),
          ],
        ),
      );
    }

    // Stage 3 (Folder drill-in) OR Stage 2 Flat mode
    if (!byFolder || activeFolder != null) {
      final list = activeFolder != null
          ? allOfCat.where((f) => p.dirname(f.path) == activeFolder).toList()
          : scopedFiles;
      final titleText = activeFolder != null
          ? friendlyFolderDisplay(activeFolder).title
          : '${t(cat.name)} • $volTitle';
      final topBanner = activeFolder != null
          ? Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: cs.surfaceContainerLow,
              child: Row(children: [
                Icon(volumeIcon(volumeForPath(activeFolder)), size: 15, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${friendlyVolumeTitle(volumeForPath(activeFolder))} • $activeFolder',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                ),
              ]),
            )
          : volumeSwitchBar();
      return Scaffold(
        floatingActionButtonLocation: appCreateFabLocation(),
        floatingActionButton: AppCreateFab(
          heroTag: 'cat_fab_3',
          onPressed: () => showCreateNewHubSheet(context, initialDir: activeFolder ?? curDir.value, category: cat),
        ),
        appBar: AppBar(
          title: Text(titleText, overflow: TextOverflow.ellipsis),
          leading: BackButton(onPressed: stepBackFromCategory),
          actions: [
            jumpToStorageBtn,
            IconButton(
              tooltip: tr('تحديد متعدد', 'Multi-select'),
              icon: const Icon(Icons.checklist_rtl_rounded),
              onPressed: () => setState(() => _catSelectTrigger++),
            ),
            IconButton(
              tooltip: byFolder ? tr('عرض كل الملفات مباشرة', 'Flat list') : tr('عرض حسب المجلدات', 'Group by folder'),
              icon: Icon(byFolder ? Icons.view_list_rounded : Icons.folder_copy_outlined),
              onPressed: () {
                catFolderFilter.value = null;
                AppState.setCategoryByFolder(!byFolder);
              },
            ),
            IconButton(
              tooltip: tr('حجم المصغّرات', 'Thumbnail size'),
              icon: const Icon(Icons.photo_size_select_large),
              onPressed: () => showThumbSizeSheet(context),
            ),
            IconButton(
              tooltip: isGrid ? tr('عرض قائمة', 'List view') : tr('عرض شبكة', 'Grid view'),
              icon: Icon(isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded),
              onPressed: () => AppState.setFilesGridView(!isGrid),
            ),
            sortButton(),
          ],
        ),
        body: Column(children: [
          _buildCategoryEssentialsStrip(context, cat, activeFolder ?? curDir.value),
          if (cat == FType.pdf) const OpenPdfTabsBanner(),
          Expanded(
            child: index.value == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: loadIndex,
                    child: SelectableFileList(
                      list,
                      showOpenLocation: true,
                      showVolumeFilter: false,
                      externalSelectTrigger: _catSelectTrigger,
                      topBanner: topBanner,
                      scrollStorageKey: 'cat_stage3_${cat.name}_${activeFolder ?? effectiveVol}',
                    ),
                  ),
          ),
        ]),
      );
    }

    // Stage 2: Grouped-by-Folder Category View inside chosen Storage Volume
    final grouped = <String, List<FInfo>>{};
    for (final f in scopedFiles) {
      final d = p.dirname(f.path);
      grouped.putIfAbsent(d, () => []).add(f);
    }
    final folderEntries = grouped.entries.toList()
      ..sort((a, b) {
        final ca = switch (AppState.sortBy.value) {
          SortBy.name => p.basename(a.key).toLowerCase().compareTo(p.basename(b.key).toLowerCase()),
          SortBy.size => a.value.fold<int>(0, (x, e) => x + e.size).compareTo(b.value.fold<int>(0, (x, e) => x + e.size)),
          SortBy.location => locationSortKey(a.key).compareTo(locationSortKey(b.key)),
          _ => a.value.map((e) => e.modified).reduce((x, y) => x.isAfter(y) ? x : y)
              .compareTo(b.value.map((e) => e.modified).reduce((x, y) => x.isAfter(y) ? x : y)),
        };
        return AppState.asc.value ? ca : -ca;
      });

    final selectedFilePaths = <String>[
      for (final d in _catFolderSel)
        for (final f in (grouped[d] ?? const <FInfo>[])) f.path,
    ];
    final switchBar = volumeSwitchBar();

    return Scaffold(
      floatingActionButtonLocation: appCreateFabLocation(),
      floatingActionButton: AppCreateFab(
        heroTag: 'cat_fab_2',
        forceHide: _catFolderSelecting,
        onPressed: () => showCreateNewHubSheet(context, initialDir: activeFolder ?? curDir.value, category: cat),
      ),
      appBar: _catFolderSelecting
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _clearAllSelection,
              ),
              title: Text('${_catFolderSel.length} ${tr('مجلد محدد', 'folder(s)')} (${selectedFilePaths.length})'),
              actions: [
                TextButton.icon(
                  icon: Icon(_catFolderSel.length == folderEntries.length ? Icons.deselect : Icons.select_all),
                  label: Text(_catFolderSel.length == folderEntries.length ? tr('إلغاء', 'None') : tr('الكل', 'All')),
                  onPressed: () {
                    setState(() {
                      if (_catFolderSel.length == folderEntries.length) {
                        _catFolderSel.clear();
                      } else {
                        _catFolderSel
                          ..clear()
                          ..addAll(folderEntries.map((e) => e.key));
                      }
                    });
                    _syncSelClearer();
                  },
                ),
              ],
            )
          : AppBar(
              title: Text('${t(cat.name)} • $volTitle', overflow: TextOverflow.ellipsis),
              leading: BackButton(onPressed: stepBackFromCategory),
              actions: [
                jumpToStorageBtn,
                IconButton(
                  tooltip: tr('تحديد مجلدات', 'Select folders'),
                  icon: const Icon(Icons.checklist_rtl_rounded),
                  onPressed: () {
                    setState(() => _manualCatFolderSelecting = true);
                    _syncSelClearer();
                  },
                ),
                IconButton(
                  tooltip: tr('عرض كل الملفات مباشرة', 'Show all files flat'),
                  icon: const Icon(Icons.view_list_rounded),
                  onPressed: () => AppState.setCategoryByFolder(false),
                ),
                IconButton(
                  tooltip: tr('حجم المصغّرات', 'Thumbnail size'),
                  icon: const Icon(Icons.photo_size_select_large),
                  onPressed: () => showThumbSizeSheet(context),
                ),
                IconButton(
                  tooltip: isGrid ? tr('عرض قائمة', 'List view') : tr('عرض شبكة', 'Grid view'),
                  icon: Icon(isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded),
                  onPressed: () => AppState.setFilesGridView(!isGrid),
                ),
                sortButton(),
              ],
            ),
      body: index.value == null
          ? const Center(child: CircularProgressIndicator())
          : folderEntries.isEmpty
              ? Center(child: Text(t('empty')))
              : Column(children: [
                  _buildCategoryEssentialsStrip(context, cat, activeFolder ?? curDir.value),
                  if (cat == FType.pdf) const OpenPdfTabsBanner(),
                  CategoryAppFoldersStrip(categoryFiles: scopedFiles, category: cat),
                  ?switchBar,
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: loadIndex,
                      child: AppScrollbar(
                        storageKey: 'cat_stage2_${cat.name}_$effectiveVol',
                        builder: (_, sc) {
                          if (isGrid) {
                            final cols = adaptiveCols(
                              MediaQuery.sizeOf(context).width - (isWideScreen(context) ? 90 : 0),
                              tileWidth: (thumbSz + 68).clamp(118, 185),
                              min: 2,
                              max: 6,
                            );
                            return GridView.builder(
                              controller: sc,
                              cacheExtent: 600,
                              padding: const EdgeInsets.fromLTRB(10, 10, 10, 80),
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                childAspectRatio: 0.78,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                              ),
                              itemCount: folderEntries.length,
                              itemBuilder: (_, i) {
                                final e = folderEntries[i];
                                final vol = volumeForPath(e.key);
                                final lead = sorted(e.value).first;
                                final sel = _catFolderSel.contains(e.key);
                                final friendly = friendlyFolderDisplay(e.key);
                                return Card(
                                  margin: EdgeInsets.zero,
                                  color: sel ? cs.primaryContainer : null,
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: _catFolderSelecting
                                        ? () => _toggleCatFolderSel(e.key)
                                        : () => catFolderFilter.value = e.key,
                                    onLongPress: () => _toggleCatFolderSel(e.key),
                                    child: Stack(children: [
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
                                        child: Column(children: [
                                          Expanded(
                                            child: Center(
                                              child: CategoryFolderThumbnail(
                                                leadFile: lead,
                                                count: e.value.length,
                                                size: (thumbSz * 1.15).clamp(56, 126),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            friendly.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(fontSize: 12.5),
                                          ),
                                          Text(
                                            '${friendlyVolumeTitle(vol)} • ${e.value.length}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                                          ),
                                        ]),
                                      ),
                                      if (_catFolderSelecting)
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: Icon(
                                            sel ? Icons.check_circle : Icons.radio_button_unchecked,
                                            color: sel ? cs.primary : Colors.grey,
                                            size: 22,
                                          ),
                                        ),
                                    ]),
                                  ),
                                );
                              },
                            );
                          }
                          return ListView.builder(
                            controller: sc,
                            cacheExtent: 600,
                            padding: const EdgeInsets.only(bottom: 80),
                            itemCount: folderEntries.length,
                            itemBuilder: (_, i) {
                              final e = folderEntries[i];
                              final dirPath = e.key;
                              final filesInDir = e.value;
                              final lead = sorted(filesInDir).first;
                              final vol = volumeForPath(dirPath);
                              final friendly = friendlyFolderDisplay(dirPath);
                              final totalBytes = filesInDir.fold<int>(0, (acc, x) => acc + x.size);
                              final relParent = dirPath.startsWith(vol.path)
                                  ? dirPath.substring(vol.path.length).replaceFirst(RegExp(r'^/'), '')
                                  : dirPath;
                              final sel = _catFolderSel.contains(dirPath);
                              return Material(
                                color: sel ? cs.primaryContainer.withValues(alpha: 0.48) : Colors.transparent,
                                child: InkWell(
                                  onTap: _catFolderSelecting
                                      ? () => _toggleCatFolderSel(dirPath)
                                      : () => catFolderFilter.value = dirPath,
                                  onLongPress: () => _toggleCatFolderSel(dirPath),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    child: Row(children: [
                                      Stack(children: [
                                        CategoryFolderThumbnail(leadFile: lead, count: filesInDir.length, size: thumbSz),
                                        if (_catFolderSelecting)
                                          Positioned.fill(
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: sel ? cs.primary.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.14),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: sel ? cs.primary : Colors.white70, width: 2),
                                              ),
                                              child: Align(
                                                alignment: Alignment.topRight,
                                                child: Padding(
                                                  padding: const EdgeInsets.all(2),
                                                  child: Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked, color: Colors.white, size: 20),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ]),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                          Text(
                                            friendly.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 15),
                                          ),
                                          const SizedBox(height: 2),
                                          Row(children: [
                                            Icon(volumeIcon(vol), size: 13, color: cs.primary),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                relParent.isEmpty ? friendlyVolumeTitle(vol) : '${friendlyVolumeTitle(vol)} / $relParent',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                                              ),
                                            ),
                                          ]),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${filesInDir.length} ${t(cat.name)} • ${fmtSize(totalBytes)}',
                                            style: TextStyle(fontSize: 11.5, color: cs.primary),
                                          ),
                                        ]),
                                      ),
                                      if (!_catFolderSelecting)
                                        const Icon(Icons.chevron_left, color: Colors.grey),
                                    ]),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
                  if (_catFolderSelecting)
                    MultiSelectActionBar(
                      paths: selectedFilePaths,
                      onClearSelection: _clearAllSelection,
                    ),
                ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        curDir,
        catFilter,
        catVolumeFilter,
        catFolderFilter,
        index,
        storageVolumes,
        AppState.lang,
        AppState.sortBy,
        AppState.asc,
        AppState.filesGridView,
        AppState.showHiddenFiles,
        AppState.thumbSize,
        AppState.categoryByFolder,
        AppState.createFabPosition,
        AppState.asyncFolderCounts,
        AppState.selectionPreviewEnabled,
        AppState.pinScrollOnSelect,
        fileManagerRev,
      ]),
      builder: (_, _) {
        final cat = catFilter.value;
        if (cat != null) {
          return _buildCategoryView(context, cat);
        }

        final atVolRoot = isVolumeRoot(curDir.value);
        final isRestricted = isAndroidRestrictedDir(curDir.value);
        _folderCounts.syncRev(fileManagerRev.value);
        _ensureDirCache(curDir.value);
        final folders = _cachedFolders;
        final files = _cachedFiles;
        final allPaths = <String>[
          for (final d in folders) d.path,
          for (final f in files) f.path,
        ];
        final isGrid = AppState.filesGridView.value;
        final thumbSz = AppState.thumbSize.value;

        return Scaffold(
          floatingActionButtonLocation: appCreateFabLocation(),
          floatingActionButton: AppCreateFab(
            heroTag: 'files_fab',
            forceHide: _selecting,
            onPressed: () => showCreateNewHubSheet(context, initialDir: curDir.value),
          ),
          appBar: _selecting
              ? AppBar(
                  leading: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _clearAllSelection,
                  ),
                  title: Text('${_selected.length} ${tr('محدد', 'selected')}'),
                  actions: [
                    TextButton.icon(
                      icon: Icon(_selected.length == allPaths.length ? Icons.deselect : Icons.select_all),
                      label: Text(_selected.length == allPaths.length ? tr('إلغاء الكل', 'None') : tr('الكل', 'All')),
                      onPressed: () {
                        setState(() {
                          if (_selected.length == allPaths.length) {
                            _selected.clear();
                          } else {
                            _selected
                              ..clear()
                              ..addAll(allPaths);
                          }
                        });
                        _syncSelClearer();
                      },
                    ),
                  ],
                )
              : AppBar(
                  title: Text(
                    atVolRoot ? friendlyVolumeTitle(volumeForPath(curDir.value)) : p.basename(curDir.value),
                    overflow: TextOverflow.ellipsis,
                  ),
                  leading: atVolRoot ? null : BackButton(onPressed: () => curDir.value = p.dirname(curDir.value)),
                  actions: [
                    if (isRestricted)
                      IconButton(
                        tooltip: tr('فتح صلاحيات Android/data و SAF', 'Open Android/data SAF access'),
                        icon: const Icon(Icons.lock_open_rounded),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AndroidDataExplorerScreen(
                              initialKind: curDir.value.toLowerCase().contains('/obb') ? 'obb' : 'data',
                            ),
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: tr('تحديد متعدد', 'Multi-select'),
                      icon: const Icon(Icons.checklist_rtl_rounded),
                      onPressed: () {
                        setState(() => _manualSelecting = true);
                        _syncSelClearer();
                      },
                    ),
                      IconButton(
                        tooltip: tr('مجلد جديد', 'New folder'),
                        icon: const Icon(Icons.create_new_folder_outlined),
                        onPressed: () => createNewFolderDialog(context, curDir.value),
                      ),
                      IconButton(
                        tooltip: isGrid ? tr('عرض قائمة', 'List view') : tr('عرض شبكة', 'Grid view'),
                        icon: Icon(isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded),
                        onPressed: () => AppState.setFilesGridView(!isGrid),
                      ),
                      sortButton(),
                      PopupMenuButton<String>(
                        onSelected: (v) {
                          switch (v) {
                            case 'thumb_size':
                              showThumbSizeSheet(context);
                            case 'new_txt':
                              createNewTextFileDialog(context, curDir.value);
                            case 'hidden':
                              AppState.setShowHiddenFiles(!AppState.showHiddenFiles.value);
                            case 'refresh':
                              bumpFileManager(targetDir: curDir.value);
                            case 'trash':
                              Navigator.push(context, MaterialPageRoute(builder: (_) => const RecentlyDeletedScreen()));
                            case 'info':
                              showEntityInfoDialog(context, curDir.value);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'trash', child: Text(tr('المحذوفة مؤخراً', 'Recently Deleted'))),
                          PopupMenuItem(value: 'thumb_size', child: Text(tr('حجم الصور المصغّرة', 'Thumbnail size'))),
                          PopupMenuItem(value: 'new_txt', child: Text(tr('ملف نصي جديد', 'New text file'))),
                          CheckedPopupMenuItem(
                            value: 'hidden',
                            checked: AppState.showHiddenFiles.value,
                            child: Text(tr('إظهار الملفات المخفية', 'Show hidden files')),
                          ),
                          PopupMenuItem(value: 'refresh', child: Text(tr('تحديث وفحص SD/USB', 'Refresh & scan drives'))),
                          PopupMenuItem(value: 'info', child: Text(tr('معلومات المجلد', 'Folder info'))),
                        ],
                      ),
                    ],
                  ),
            body: Column(children: [
              _buildBreadcrumbs(context, curDir.value),
              if (_dirLoading) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: (isRestricted && (_dirRestricted || (folders.isEmpty && files.isEmpty)) && !_dirLoading)
                    ? AndroidDataHubView(
                        key: ValueKey('saf_hub_${curDir.value.toLowerCase().contains('/obb') ? 'obb' : 'data'}'),
                        initialKind: curDir.value.toLowerCase().contains('/obb') ? 'obb' : 'data',
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          await quickDeltaRefresh(activeDir: curDir.value);
                          bumpFileManager(targetDir: curDir.value);
                        },
                        child: (folders.isEmpty && files.isEmpty && !atVolRoot)
                            ? ListView(children: [
                                const SizedBox(height: 120),
                                Center(child: _dirLoading ? const CircularProgressIndicator() : Text(t('empty'))),
                              ])
                            : AppScrollbar(
                                storageKey: 'files_dir:${curDir.value}',
                                builder: (_, sc) {
                                  if (isGrid) {
                                    final cols = adaptiveCols(
                                      MediaQuery.sizeOf(context).width - (isWideScreen(context) ? 90 : 0),
                                      tileWidth: (thumbSz + 58).clamp(108, 175),
                                      min: 2,
                                      max: 7,
                                    );
                                    final totalGrid = folders.length + files.length;
                                    return CustomScrollView(
                                      key: AppState.pinScrollOnSelect.value
                                          ? PageStorageKey<String>('files_grid_${curDir.value}')
                                          : null,
                                      controller: sc,
                                      cacheExtent: 600,
                                      slivers: [
                                        if (atVolRoot)
                                          SliverToBoxAdapter(child: _buildStorageAndShortcuts(context)),
                                        SliverPadding(
                                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 80),
                                          sliver: SliverGrid(
                                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: cols,
                                              childAspectRatio: 0.78,
                                              crossAxisSpacing: 8,
                                              mainAxisSpacing: 8,
                                            ),
                                            delegate: SliverChildBuilderDelegate(
                                              (_, i) {
                                                if (i < folders.length) {
                                                  return _buildGridItem(context, folders[i], files, thumbSz);
                                                }
                                                final fi = files[i - folders.length];
                                                return _buildGridItem(context, File(fi.path), files, thumbSz, preInfo: fi);
                                              },
                                              childCount: totalGrid,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  }
                                  final headerOff = atVolRoot ? 1 : 0;
                                  final totalCount = headerOff + folders.length + files.length + 1;
                                  return ListView.builder(
                                    key: AppState.pinScrollOnSelect.value
                                        ? PageStorageKey<String>('files_list_${curDir.value}')
                                        : null,
                                    controller: sc,
                                    cacheExtent: 600,
                                    itemCount: totalCount,
                                    itemBuilder: (_, idx) {
                                      if (atVolRoot && idx == 0) {
                                        return _buildStorageAndShortcuts(context);
                                      }
                                      final rel = idx - headerOff;
                                      if (rel < folders.length) {
                                        return _buildFolderTile(context, folders[rel], thumbSz);
                                      }
                                      final fIdx = rel - folders.length;
                                      if (fIdx < files.length) {
                                        final f = files[fIdx];
                                        return FileTile(
                                          f,
                                          files,
                                          selected: _selected.contains(f.path),
                                          selectionMode: _selecting,
                                          onSelectToggle: () => _toggleSelect(f.path),
                                          onLongPressSelect: () => _toggleSelect(f.path),
                                          onStartSelect: () => _toggleSelect(f.path),
                                        );
                                      }
                                      return const SizedBox(height: 80);
                                    },
                                  );
                                },
                              ),
                      ),
              ),
              if (_selecting)
                MultiSelectActionBar(
                  paths: _selected.toList(),
                  currentDir: curDir.value,
                  onClearSelection: _clearAllSelection,
                )
              else
                ClipboardPasteBar(currentDir: curDir.value),
            ]),
          );
      },
    );
  }
}

class FavsTab extends StatelessWidget {
  const FavsTab({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.favs, AppState.lang, AppState.sortBy, AppState.asc, fileManagerRev]),
      builder: (_, _) => Scaffold(
        appBar: AppBar(title: Text(t('favs')), actions: [sortButton()]),
        body: SelectableFileList(
          resolveIndexedFiles(AppState.favs.value),
          showOpenLocation: true,
          scrollStorageKey: 'favs_tab',
        ),
      ),
    );
  }
}

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context) => const TabbedSettingsView();
}
