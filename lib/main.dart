import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'core.dart';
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
  const FileTile(this.f, this.siblings, {super.key});
  @override
  Widget build(BuildContext context) {
    final ty = f.type;
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: colorOf(ty).withValues(alpha: .15),
        child: Icon(iconOf(ty), color: colorOf(ty)),
      ),
      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurface)),
      subtitle: Text(
        '${fmtSize(f.size)} • ${f.modified.toString().substring(0, 16)}',
        style: TextStyle(color: cs.onSurfaceVariant),
      ),
      trailing: ValueListenableBuilder<List<String>>(
        valueListenable: AppState.favs,
        builder: (_, l, _) => IconButton(
          icon: Icon(l.contains(f.path) ? Icons.star : Icons.star_border,
              color: l.contains(f.path) ? Colors.amber : null),
          onPressed: () => AppState.toggleFav(f.path),
        ),
      ),
      onTap: () => openFile(context, f, siblings: siblings),
      onLongPress: () => shareFile(f.path),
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
  const FileList(this.files, {super.key});
  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) return Center(child: Text(t('empty')));
    final s = sorted(files);
    return ListView.builder(itemCount: s.length, itemBuilder: (_, i) => FileTile(s[i], s));
  }
}

class HomeTab extends StatelessWidget {
  const HomeTab({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([index, AppState.recents, AppState.lang, AppState.sortBy, AppState.asc]),
      builder: (_, _) {
        final all = index.value;
        final cats = FType.values.where((e) => e != FType.other).toList();
        final rec = AppState.recents.value.where((x) => File(x).existsSync()).map(infoOf).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('View All'), actions: [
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
          ]),
          body: all == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(children: [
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
                  for (final f in rec.take(10)) FileTile(f, rec),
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
    return FileList((index.value ?? []).where((f) => f.name.toLowerCase().contains(q)).toList());
  }
}

class FilesTab extends StatelessWidget {
  const FilesTab({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([curDir, catFilter, index, AppState.lang, AppState.sortBy, AppState.asc]),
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
            body: index.value == null ? const Center(child: CircularProgressIndicator()) : FileList(l),
          );
        }
        final dir = Directory(curDir.value);
        List<FileSystemEntity> ents = [];
        try {
          ents = dir.listSync().where((e) => !p.basename(e.path).startsWith('.')).toList();
        } catch (_) {}
        final folders = ents.whereType<Directory>().toList()
          ..sort((a, b) => p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()));
        final files = sorted(ents.whereType<File>().map((e) => infoOf(e.path)).toList());
        final cs = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(
            title: Text(curDir.value == root ? t('files') : p.basename(curDir.value)),
            leading: curDir.value == root ? null : BackButton(onPressed: () => curDir.value = p.dirname(curDir.value)),
            actions: [sortButton()],
          ),
          body: ListView(children: [
            for (final d in folders)
              ListTile(
                leading: const Icon(Icons.folder, color: Colors.amber, size: 36),
                title: Text(p.basename(d.path), style: TextStyle(color: cs.onSurface)),
                onTap: () => curDir.value = d.path,
              ),
            for (final f in files) FileTile(f, files),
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
      listenable: Listenable.merge([AppState.favs, AppState.lang, AppState.sortBy, AppState.asc]),
      builder: (_, _) => Scaffold(
        appBar: AppBar(title: Text(t('favs')), actions: [sortButton()]),
        body: FileList(AppState.favs.value.where((x) => File(x).existsSync()).map(infoOf).toList()),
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
        AppState.filePrefsRev,
      ]),
      builder: (_, _) {
        final cs = Theme.of(context).colorScheme;
        final savedMap = AppState.allFileSaveModes();
        final savedEntries = savedMap.entries.toList()
          ..sort((a, b) => p.basename(a.key).compareTo(p.basename(b.key)));
        return Scaffold(
          appBar: AppBar(title: Text(t('settings'))),
          body: ListView(children: [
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
        );
      },
    );
  }
}
