import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'core.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'image_convert.dart';
import 'pdf_tools.dart';
import 'tool_thumbs.dart';
import 'viewers.dart';

final navKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppState.init();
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
      listenable: Listenable.merge([AppState.theme, AppState.lang]),
      builder: (_, _) => MaterialApp(
        navigatorKey: navKey,
        title: 'View All',
        debugShowCheckedModeBanner: false,
        themeMode: AppState.theme.value,
        theme: _buildTheme(Brightness.light),
        darkTheme: _buildTheme(Brightness.dark),
        builder: (c, w) => Directionality(
          textDirection: AppState.lang.value == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          child: w!,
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

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  static const _intentCh = MethodChannel('com.viewall/intent');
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
    if (s == AppLifecycleState.resumed && !granted) _check();
  }

  Future<void> _check() async {
    var g = await Permission.manageExternalStorage.isGranted;
    if (!g) g = await Permission.storage.isGranted;
    if (g && !granted) loadIndex();
    if (mounted) setState(() => granted = g);
    if (g && _pendingIncoming != null && mounted) {
      final p = _pendingIncoming!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openIncoming(p);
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
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.folder_open, size: 72),
            const SizedBox(height: 12),
            Text(t('perm')),
            const SizedBox(height: 12),
            FilledButton(onPressed: _ask, child: Text(t('grant'))),
          ]),
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([tabIdx, curDir, AppState.lang, catFilter]),
      builder: (_, _) {
        final canStep = tabIdx.value != 0 || curDir.value != root || catFilter.value != null;
        return PopScope(
          canPop: !canStep,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (tabIdx.value == 1 && curDir.value != root) {
              curDir.value = p.dirname(curDir.value);
            } else if (catFilter.value != null) {
              catFilter.value = null;
              if (tabIdx.value == 1) tabIdx.value = 0;
            } else {
              tabIdx.value = 0;
              curDir.value = root;
            }
          },
          child: Scaffold(
            body: IndexedStack(
              index: tabIdx.value,
              children: const [HomeTab(), FilesTab(), FavsTab(), SettingsTab()],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: tabIdx.value,
              onDestinationSelected: (i) => tabIdx.value = i,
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

class FileTile extends StatelessWidget {
  final FInfo f;
  final List<FInfo> siblings;
  final bool selected;
  final bool selectionMode;
  final bool showOpenLocation;
  final VoidCallback? onSelectToggle;
  final VoidCallback? onLongPressSelect;

  const FileTile(
    this.f,
    this.siblings, {
    this.selected = false,
    this.selectionMode = false,
    this.showOpenLocation = false,
    this.onSelectToggle,
    this.onLongPressSelect,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      selected: selected,
      selectedTileColor: cs.primaryContainer.withValues(alpha: 0.45),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      leading: SizedBox(
        width: 48,
        height: 48,
        child: Stack(children: [
          FileThumbnail(f, size: 48, radius: 10),
          if (selectionMode)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: selected ? cs.primary.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: selected ? cs.primary : Colors.white70, width: 2),
                ),
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      selected ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: selected ? Colors.white : Colors.white70,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
      title: Row(children: [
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
          builder: (_, l, _) => l.contains(f.path)
              ? const Padding(
                  padding: EdgeInsets.only(right: 4, left: 4),
                  child: Icon(Icons.star_rounded, color: Colors.amber, size: 16),
                )
              : const SizedBox.shrink(),
        ),
      ]),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(children: [
          Expanded(
            child: Text(
              fmtDateShort(f.modified),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
            ),
          ),
          Text(
            fmtSize(f.size),
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
          ),
        ]),
      ),
      trailing: selectionMode
          ? null
          : IconButton(
              icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
              onPressed: () => showFileOrFolderActionsSheet(
                context,
                File(f.path),
                siblings: siblings,
                showOpenLocation: showOpenLocation,
              ),
            ),
      onTap: selectionMode
          ? onSelectToggle
          : () => openFile(context, f, siblings: siblings),
      onLongPress: onLongPressSelect ??
          () => showFileOrFolderActionsSheet(
                context,
                File(f.path),
                siblings: siblings,
                showOpenLocation: showOpenLocation,
              ),
    );
  }
}

List<FInfo> sorted(List<FInfo> l) => sortItems<FInfo>(
    l, AppState.sortBy.value, AppState.asc.value, (x) => x.name, (x) => x.modified, (x) => x.size, (x) => x.type);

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

class FileList extends StatelessWidget {
  final List<FInfo> files;
  final bool showOpenLocation;
  const FileList(this.files, {this.showOpenLocation = true, super.key});
  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return Center(child: Text(t('empty')));
    final s = sorted(files);
    return AppScrollbar(
      builder: (_, sc) => ListView.builder(
        controller: sc,
        itemCount: s.length,
        itemBuilder: (_, i) => FileTile(s[i], s, showOpenLocation: showOpenLocation),
      ),
    );
  }
}

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([index, AppState.recents, AppState.lang, AppState.sortBy, AppState.asc, fileManagerRev]),
      builder: (_, _) {
        final all = index.value;
        final cats = FType.values.where((e) => e != FType.other).toList();
        final rec = AppState.recents.value.where((x) => File(x).existsSync()).map(infoOf).toList();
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
                  notifyCmd(context, tr('جاري تحديث قائمة الملفات...', 'Refreshing files...'), icon: Icons.refresh);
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
              : RefreshIndicator(
                  onRefresh: loadIndex,
                  child: AppScrollbar(
                    builder: (_, sc) => ListView(
                      controller: sc,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          child: Text(tr('الأدوات السريعة', 'Quick tools'), style: Theme.of(context).textTheme.titleMedium),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(children: [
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
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(t('categories'), style: Theme.of(context).textTheme.titleMedium),
                        ),
                        GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          children: [
                            for (final c in cats)
                              Card(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () {
                                    catFilter.value = c;
                                    tabIdx.value = 1;
                                  },
                                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Icon(iconOf(c), color: colorOf(c), size: 32),
                                    const SizedBox(height: 4),
                                    Text(t(c.name)),
                                    Text('${all.where((f) => f.type == c).length}', style: Theme.of(context).textTheme.bodySmall),
                                  ]),
                                ),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(t('recent'), style: Theme.of(context).textTheme.titleMedium),
                        ),
                        if (rec.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(t('empty'))),
                        for (final f in rec.take(12)) FileTile(f, rec, showOpenLocation: true),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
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
    return FileList((index.value ?? []).where((f) => f.name.toLowerCase().contains(q)).toList(), showOpenLocation: true);
  }
}

class FilesTab extends StatefulWidget {
  const FilesTab({super.key});
  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  final Set<String> _selected = {};
  Map<String, int>? _storage;
  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _loadStorage();
    fileManagerRev.addListener(_onManagerRev);
  }

  @override
  void dispose() {
    fileManagerRev.removeListener(_onManagerRev);
    super.dispose();
  }

  void _onManagerRev() {
    _loadStorage();
    if (mounted) {
      _selected.removeWhere((x) => !File(x).existsSync() && !Directory(x).existsSync());
      setState(() {});
    }
  }

  Future<void> _loadStorage() async {
    final st = await fetchStorageInfo(root);
    if (mounted && st != null) setState(() => _storage = st);
  }

  void _toggleSelect(String path) {
    setState(() {
      if (!_selected.remove(path)) _selected.add(path);
    });
  }

  Widget _buildBreadcrumbs(BuildContext context, String path) {
    final cs = Theme.of(context).colorScheme;
    final segments = <(String, String)>[];
    var cur = path;
    if (cur == root || !cur.startsWith(root)) {
      segments.add((tr('التخزين الداخلي', 'Internal Storage'), root));
    } else {
      final rel = cur.substring(root.length).split('/').where((s) => s.isNotEmpty).toList();
      var acc = root;
      segments.add((tr('التخزين الداخلي', 'Internal Storage'), root));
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
    final st = _storage;
    final shortcuts = <(String, String, IconData)>[
      ('Download', p.join(root, 'Download'), Icons.download_rounded),
      ('DCIM', p.join(root, 'DCIM'), Icons.camera_alt_rounded),
      ('Pictures', p.join(root, 'Pictures'), Icons.photo_library_rounded),
      ('Documents', p.join(root, 'Documents'), Icons.description_rounded),
      ('View All', p.join(root, 'View All'), Icons.auto_awesome_rounded),
    ].where((e) => Directory(e.$2).existsSync()).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (st != null && (st['totalBytes'] ?? 0) > 0) ...[
        () {
          final total = st['totalBytes']!;
          final free = st['freeBytes'] ?? 0;
          final used = (total - free).clamp(0, total);
          final ratio = used / total;
          return Container(
            margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(Icons.sd_storage_rounded, color: cs.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('التخزين الداخلي', 'Internal Storage'), style: const TextStyle(fontSize: 13.5))),
                Text(
                  '${fmtSize(free)} ${tr('متاح', 'free')}',
                  style: TextStyle(fontSize: 12, color: cs.primary),
                ),
              ]),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0),
                  minHeight: 7,
                  backgroundColor: cs.outlineVariant.withValues(alpha: 0.4),
                  color: ratio > 0.9 ? Colors.red : cs.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${fmtSize(used)} / ${fmtSize(total)}',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ]),
          );
        }(),
      ],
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
    ]);
  }

  Widget _buildMultiSelectBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final paths = _selected.toList();
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _batchBtn(Icons.copy_rounded, tr('نسخ', 'Copy'), () {
              fileClipboard.value = FileClipState(paths: paths, isMove: false);
              setState(_selected.clear);
              notifyCmd(context, tr('اختر المجلد ثم اضغط "لصق هنا"', 'Navigate and tap Paste'), icon: Icons.copy);
            }),
            _batchBtn(Icons.drive_file_move_rounded, tr('نقل', 'Move'), () {
              fileClipboard.value = FileClipState(paths: paths, isMove: true);
              setState(_selected.clear);
              notifyCmd(context, tr('اختر المجلد ثم اضغط "لصق هنا"', 'Navigate and tap Paste'), icon: Icons.drive_file_move);
            }),
            _batchBtn(Icons.folder_zip_outlined, 'ZIP', () async {
              await compressEntitiesToZip(context, paths, destDir: curDir.value);
              if (mounted) setState(_selected.clear);
            }),
            _batchBtn(Icons.share_rounded, t('share'), () {
              sharePaths(paths);
              setState(_selected.clear);
            }),
            _batchBtn(Icons.delete_forever_rounded, tr('حذف', 'Delete'), () async {
              final ok = await deleteEntities(context, paths);
              if (ok && mounted) setState(_selected.clear);
            }, color: Colors.red),
          ]),
        ),
      ),
    );
  }

  Widget _batchBtn(IconData icon, String label, VoidCallback onTap, {Color? color}) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: color)),
          ]),
        ),
      );

  Widget _buildFolderTile(BuildContext context, Directory d) {
    final cs = Theme.of(context).colorScheme;
    final sel = _selected.contains(d.path);
    int? count;
    try {
      count = d.listSync(followLinks: false).length;
    } catch (_) {}
    return ListTile(
      selected: sel,
      selectedTileColor: cs.primaryContainer.withValues(alpha: 0.45),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      leading: SizedBox(
        width: 48,
        height: 48,
        child: Stack(children: [
          const FolderThumbnail(size: 48, radius: 10),
          if (_selecting)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: sel ? cs.primary.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: sel ? cs.primary : Colors.white70, width: 2),
                ),
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked, color: Colors.white, size: 18),
                  ),
                ),
              ),
            ),
        ]),
      ),
      title: Text(p.basename(d.path), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurface, fontSize: 14.5)),
      subtitle: Text(
        count != null ? '$count ${tr('عنصر', 'items')}' : tr('مجلد', 'Folder'),
        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
      ),
      trailing: _selecting
          ? null
          : IconButton(
              icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
              onPressed: () => showFileOrFolderActionsSheet(context, d),
            ),
      onTap: _selecting ? () => _toggleSelect(d.path) : () => curDir.value = d.path,
      onLongPress: () => _toggleSelect(d.path),
    );
  }

  Widget _buildGridItem(BuildContext context, FileSystemEntity entity, List<FInfo> files) {
    final cs = Theme.of(context).colorScheme;
    final isDir = entity is Directory;
    final path = entity.path;
    final sel = _selected.contains(path);
    final fInfo = isDir ? null : infoOf(path);
    return Card(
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
                      ? const FolderThumbnail(size: 62, radius: 12)
                      : FileThumbnail(fInfo!, size: 68, radius: 12),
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
          if (_selecting)
            Positioned(
              top: 4,
              right: 4,
              child: Icon(
                sel ? Icons.check_circle : Icons.radio_button_unchecked,
                color: sel ? cs.primary : Colors.grey,
                size: 20,
              ),
            )
          else
            Positioned(
              top: 0,
              left: 0,
              child: SizedBox(
                width: 28,
                height: 28,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_vert, size: 17, color: cs.onSurfaceVariant),
                  onPressed: () => showFileOrFolderActionsSheet(context, entity, siblings: files),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        curDir,
        catFilter,
        index,
        AppState.lang,
        AppState.sortBy,
        AppState.asc,
        AppState.filesGridView,
        AppState.showHiddenFiles,
        fileManagerRev,
      ]),
      builder: (_, _) {
        final cat = catFilter.value;
        if (cat != null) {
          final l = (index.value ?? []).where((f) => f.type == cat).toList();
          return Scaffold(
            appBar: AppBar(
              title: Text(t(cat.name)),
              leading: BackButton(onPressed: () => catFilter.value = null),
              actions: [sortButton()],
            ),
            body: index.value == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(onRefresh: loadIndex, child: FileList(l, showOpenLocation: true)),
          );
        }

        final dir = Directory(curDir.value);
        List<FileSystemEntity> ents = [];
        try {
          ents = dir.listSync(followLinks: false).where((e) {
            if (AppState.showHiddenFiles.value) return true;
            return !p.basename(e.path).startsWith('.');
          }).toList();
        } catch (_) {}

        final folders = ents.whereType<Directory>().toList()
          ..sort((a, b) => p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()));
        final files = sorted(ents.whereType<File>().map((e) => infoOf(e.path)).toList());
        final allPaths = <String>[
          for (final d in folders) d.path,
          for (final f in files) f.path,
        ];
        final isGrid = AppState.filesGridView.value;

        return PopScope(
          canPop: !_selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _selecting) setState(_selected.clear);
          },
          child: Scaffold(
            appBar: _selecting
                ? AppBar(
                    leading: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(_selected.clear),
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
                        },
                      ),
                    ],
                  )
                : AppBar(
                    title: Text(curDir.value == root ? t('files') : p.basename(curDir.value), overflow: TextOverflow.ellipsis),
                    leading: curDir.value == root ? null : BackButton(onPressed: () => curDir.value = p.dirname(curDir.value)),
                    actions: [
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
                            case 'new_txt':
                              createNewTextFileDialog(context, curDir.value);
                            case 'hidden':
                              AppState.setShowHiddenFiles(!AppState.showHiddenFiles.value);
                            case 'refresh':
                              bumpFileManager();
                            case 'info':
                              showEntityInfoDialog(context, curDir.value);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'new_txt', child: Text(tr('ملف نصي جديد', 'New text file'))),
                          CheckedPopupMenuItem(
                            value: 'hidden',
                            checked: AppState.showHiddenFiles.value,
                            child: Text(tr('إظهار الملفات المخفية', 'Show hidden files')),
                          ),
                          PopupMenuItem(value: 'refresh', child: Text(tr('تحديث', 'Refresh'))),
                          PopupMenuItem(value: 'info', child: Text(tr('معلومات المجلد', 'Folder info'))),
                        ],
                      ),
                    ],
                  ),
            body: Column(children: [
              _buildBreadcrumbs(context, curDir.value),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async => bumpFileManager(),
                  child: (folders.isEmpty && files.isEmpty && curDir.value != root)
                      ? ListView(children: [
                          const SizedBox(height: 120),
                          Center(child: Text(t('empty'))),
                        ])
                      : AppScrollbar(
                          builder: (_, sc) {
                            if (isGrid) {
                              final allEnts = <FileSystemEntity>[
                                ...folders,
                                for (final f in files) File(f.path),
                              ];
                              return CustomScrollView(
                                controller: sc,
                                slivers: [
                                  if (curDir.value == root)
                                    SliverToBoxAdapter(child: _buildStorageAndShortcuts(context)),
                                  SliverPadding(
                                    padding: const EdgeInsets.all(10),
                                    sliver: SliverGrid(
                                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 3,
                                        childAspectRatio: 0.78,
                                        crossAxisSpacing: 8,
                                        mainAxisSpacing: 8,
                                      ),
                                      delegate: SliverChildBuilderDelegate(
                                        (_, i) => _buildGridItem(context, allEnts[i], files),
                                        childCount: allEnts.length,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }
                            return ListView(
                              controller: sc,
                              children: [
                                if (curDir.value == root) _buildStorageAndShortcuts(context),
                                for (final d in folders) _buildFolderTile(context, d),
                                for (final f in files)
                                  FileTile(
                                    f,
                                    files,
                                    selected: _selected.contains(f.path),
                                    selectionMode: _selecting,
                                    onSelectToggle: () => _toggleSelect(f.path),
                                    onLongPressSelect: () => _toggleSelect(f.path),
                                  ),
                                const SizedBox(height: 20),
                              ],
                            );
                          },
                        ),
                ),
              ),
              if (_selecting)
                _buildMultiSelectBar(context)
              else
                ClipboardPasteBar(currentDir: curDir.value),
            ]),
          ),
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
        body: FileList(
          AppState.favs.value.where((x) => File(x).existsSync()).map(infoOf).toList(),
          showOpenLocation: true,
        ),
      ),
    );
  }
}

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  String _modeLabel(PdfSaveMode m) => switch (m) {
        PdfSaveMode.ask => tr('سؤالي في البداية عند التعديل (هذا الملف أم نسخة جديدة)', 'Ask at start of editing'),
        PdfSaveMode.same => tr('التعديل في نفس الملف دائماً', 'Always edit the same PDF'),
        PdfSaveMode.copy => tr('التعديل في نسخة جديدة دائماً', 'Always edit in a new copy'),
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppState.theme,
        AppState.lang,
        AppState.lock,
        AppState.confirmCommands,
        AppState.pdfSaveMode,
        AppState.autoSavePdf,
        AppState.scrollbarAlways,
        AppState.filePrefsRev,
      ]),
      builder: (_, _) {
        final cs = Theme.of(context).colorScheme;
        final savedMap = AppState.allFileSaveModes();
        final savedEntries = savedMap.entries.toList()
          ..sort((a, b) => p.basename(a.key).compareTo(p.basename(b.key)));
        return Scaffold(
          appBar: AppBar(title: Text(t('settings'))),
          body: AppScrollbar(
            builder: (_, sc) => ListView(controller: sc, children: [
              ListTile(
                leading: Icon(Icons.edit_document, color: cs.primary),
                title: Text(tr('خيار التعديل على ملفات PDF', 'PDF editing choice'), style: TextStyle(color: cs.primary)),
              ),
              RadioGroup<PdfSaveMode>(
                groupValue: AppState.pdfSaveMode.value,
                onChanged: (v) {
                  if (v == null) return;
                  AppState.setPdfSaveMode(v);
                  notifyCmd(context, _modeLabel(v), icon: Icons.save_as);
                },
                child: Column(children: [
                  RadioListTile<PdfSaveMode>(
                    value: PdfSaveMode.ask,
                    secondary: const ToolThumb(ThumbKind.thumbnails, size: 34),
                    title: Text(_modeLabel(PdfSaveMode.ask), style: TextStyle(color: cs.onSurface)),
                  ),
                  RadioListTile<PdfSaveMode>(
                    value: PdfSaveMode.same,
                    secondary: const ToolThumb(ThumbKind.sameFile, size: 34),
                    title: Text(_modeLabel(PdfSaveMode.same), style: TextStyle(color: cs.onSurface)),
                  ),
                  RadioListTile<PdfSaveMode>(
                    value: PdfSaveMode.copy,
                    secondary: const ToolThumb(ThumbKind.newCopy, size: 34),
                    title: Text(_modeLabel(PdfSaveMode.copy), style: TextStyle(color: cs.onSurface)),
                  ),
                ]),
              ),
              SwitchListTile(
                secondary: Icon(Icons.cloud_done, color: cs.primary),
                title: Text(
                  tr('الحفظ التلقائي بعد كل تعديل في PDF', 'Auto-save after every PDF edit'),
                  style: TextStyle(color: cs.onSurface),
                ),
                subtitle: Text(
                  tr('يحفظ تعديلاتك في الخلفية بدون إعادة تحميل الصفحة مع الاحتفاظ بالتراجع/الإعادة',
                      'Saves silently in background while preserving Undo/Redo'),
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
                value: AppState.autoSavePdf.value,
                onChanged: (v) {
                  AppState.setAutoSavePdf(v);
                  notifyCmd(
                    context,
                    v ? tr('تم تفعيل الحفظ التلقائي', 'Auto-save enabled') : tr('تم إيقاف الحفظ التلقائي', 'Auto-save disabled'),
                    icon: v ? Icons.cloud_done : Icons.cloud_off,
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.restore, color: cs.primary),
                title: Text(tr('استعادة ترتيب الأدوات الافتراضي', 'Reset custom tool orders'), style: TextStyle(color: cs.onSurface)),
                subtitle: Text(
                  tr('يعيد ترتيب شريط التعديل وقائمة PDF وأدوات PDF الشاملة للوضع الأصلي',
                      'Restores toolbar, PDF menu, and hub tool order'),
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
                onTap: () {
                  AppState.resetAllToolOrders();
                  notifyCmd(context, tr('تمت استعادة الترتيب الافتراضي للأدوات', 'Tool orders reset'), icon: Icons.restore);
                },
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.swap_vert_circle_outlined, color: cs.primary),
                title: Text(tr('شريط التنقل الجانبي', 'Side navigation scrollbar'), style: TextStyle(color: cs.primary)),
              ),
              RadioGroup<bool>(
                groupValue: AppState.scrollbarAlways.value,
                onChanged: (v) {
                  if (v == null) return;
                  AppState.setScrollbarAlways(v);
                  notifyCmd(
                    context,
                    v
                        ? tr('شريط التنقل أصبح دائماً', 'Scrollbar set to always visible')
                        : tr('شريط التنقل يظهر فقط مع الحركة والتمرير', 'Scrollbar set to auto-hide'),
                    icon: Icons.swap_vert,
                  );
                },
                child: Column(children: [
                  RadioListTile<bool>(
                    value: false,
                    title: Text(
                      tr('مع الحركة (يظهر عند التنقل من فوق لتحت والعكس)', 'On scroll (auto-hide)'),
                      style: TextStyle(color: cs.onSurface),
                    ),
                  ),
                  RadioListTile<bool>(
                    value: true,
                    title: Text(
                      tr('دائم الظهور', 'Always visible'),
                      style: TextStyle(color: cs.onSurface),
                    ),
                  ),
                ]),
              ),
              const Divider(),
              ListTile(title: Text(t('theme'), style: TextStyle(color: cs.primary))),
              RadioGroup<ThemeMode>(
                groupValue: AppState.theme.value,
                onChanged: (v) => AppState.setTheme(v!),
                child: Column(children: [
                  RadioListTile(value: ThemeMode.system, title: Text(t('system'), style: TextStyle(color: cs.onSurface))),
                  RadioListTile(value: ThemeMode.light, title: Text(t('light'), style: TextStyle(color: cs.onSurface))),
                  RadioListTile(value: ThemeMode.dark, title: Text(t('dark'), style: TextStyle(color: cs.onSurface))),
                ]),
              ),
              const Divider(),
              ListTile(title: Text(t('language'), style: TextStyle(color: cs.primary))),
              RadioGroup<String>(
                groupValue: AppState.lang.value,
                onChanged: (v) => AppState.setLang(v!),
                child: Column(children: [
                  RadioListTile(value: 'ar', title: Text('العربية', style: TextStyle(color: cs.onSurface))),
                  RadioListTile(value: 'en', title: Text('English', style: TextStyle(color: cs.onSurface))),
                ]),
              ),
              const Divider(),
              SwitchListTile(
                title: Text(t('lock'), style: TextStyle(color: cs.onSurface)),
                value: AppState.lock.value,
                onChanged: (v) async {
                  if (v) {
                    try {
                      if (!await LocalAuthentication().authenticate(localizedReason: 'View All')) return;
                    } catch (_) {
                      return;
                    }
                  }
                  AppState.setLock(v);
                },
              ),
              SwitchListTile(
                title: Text(tr('تنبيه وتأكيد قبل فتح الأدوات', 'Confirm before opening tools'), style: TextStyle(color: cs.onSurface)),
                subtitle: Text(
                  tr('معطّل افتراضياً حتى تفتح الأدوات مباشرة بدون نوافذ مزعجة', 'Off by default for direct access'),
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
                value: AppState.confirmCommands.value,
                onChanged: (v) => AppState.setConfirmCommands(v),
              ),
              if (savedEntries.isNotEmpty) ...[
                const Divider(),
                ListTile(
                  leading: Icon(Icons.rule_folder, color: cs.primary),
                  title: Text(
                    tr('اختيارات الحفظ السابقة لكل ملف (${savedEntries.length})', 'Legacy per-file rules (${savedEntries.length})'),
                    style: TextStyle(color: cs.primary),
                  ),
                ),
                for (final e in savedEntries)
                  ListTile(
                    leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
                    title: Text(p.basename(e.key), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurface)),
                    subtitle: Text(_modeLabel(e.value), style: TextStyle(color: cs.onSurfaceVariant)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      onPressed: () => AppState.setFileSaveMode(e.key, null),
                    ),
                  ),
              ],
              const SizedBox(height: 24),
            ]),
          ),
        );
      },
    );
  }
}
