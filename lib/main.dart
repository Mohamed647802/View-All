import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'core.dart';
import 'pdf_tools.dart';
import 'viewers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppState.init();
  runApp(const ViewAllApp());
}

class ViewAllApp extends StatelessWidget {
  const ViewAllApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.theme, AppState.lang]),
      builder: (_, __) => MaterialApp(
        title: 'View All',
        debugShowCheckedModeBanner: false,
        themeMode: AppState.theme.value,
        theme: ThemeData(colorSchemeSeed: Colors.blue, useMaterial3: true),
        darkTheme: ThemeData(colorSchemeSeed: Colors.blue, brightness: Brightness.dark, useMaterial3: true),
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
      if (mounted) setState(() => ok = true); // no lock screen configured on device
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

/// Shared file index + browsing location (so Back can go step by step).
final index = ValueNotifier<List<FInfo>?>(null);
final curDir = ValueNotifier<String>(root);
final tabIdx = ValueNotifier<int>(0);
final catFilter = ValueNotifier<FType?>(null);

Future<void> loadIndex() async {
  index.value = null;
  index.value = await compute(scanAll, root);
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  bool granted = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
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
      builder: (_, __) {
        final canStep = tabIdx.value != 0 ||
            (tabIdx.value == 0 && false) ||
            curDir.value != root ||
            catFilter.value != null;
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
            body: IndexedStack(index: tabIdx.value, children: const [HomeTab(), FilesTab(), FavsTab(), SettingsTab()]),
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

FInfo infoOf(String path) {
  try {
    final s = File(path).statSync();
    return FInfo(path, s.size, s.modified);
  } catch (_) {
    return FInfo(path, 0, DateTime.fromMillisecondsSinceEpoch(0));
  }
}

class FileTile extends StatelessWidget {
  final FInfo f;
  final List<FInfo> siblings;
  const FileTile(this.f, this.siblings, {super.key});
  @override
  Widget build(BuildContext context) {
    final ty = f.type;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: colorOf(ty).withValues(alpha: .15),
        child: Icon(iconOf(ty), color: colorOf(ty)),
      ),
      title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${fmtSize(f.size)} • ${f.modified.toString().substring(0, 16)}'),
      trailing: ValueListenableBuilder(
        valueListenable: AppState.favs,
        builder: (_, l, __) => IconButton(
          icon: Icon(l.contains(f.path) ? Icons.star : Icons.star_border),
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
      builder: (_, __) {
        final all = index.value;
        final cats = FType.values.where((e) => e != FType.other).toList();
        final rec = AppState.recents.value.where((x) => File(x).existsSync()).map(infoOf).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('View All'), actions: [
            sortButton(),
            IconButton(tooltip: 'PDF Tools', icon: const Icon(Icons.picture_as_pdf), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PdfToolsScreen()))),
            IconButton(icon: const Icon(Icons.refresh), onPressed: loadIndex),
            IconButton(icon: const Icon(Icons.search), onPressed: () => showSearch(context: context, delegate: Search())),
          ]),
          body: all == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(children: [
                  Padding(padding: const EdgeInsets.all(12), child: Text(t('categories'), style: Theme.of(context).textTheme.titleMedium)),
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
                  Padding(padding: const EdgeInsets.all(12), child: Text(t('recent'), style: Theme.of(context).textTheme.titleMedium)),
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
      builder: (_, __) {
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
                title: Text(p.basename(d.path)),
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
      builder: (_, __) => Scaffold(
        appBar: AppBar(title: Text(t('favs')), actions: [sortButton()]),
        body: FileList(AppState.favs.value.where((x) => File(x).existsSync()).map(infoOf).toList()),
      ),
    );
  }
}

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.theme, AppState.lang, AppState.lock]),
      builder: (_, __) => Scaffold(
        appBar: AppBar(title: Text(t('settings'))),
        body: ListView(children: [
          ListTile(title: Text(t('theme'))),
          RadioGroup<ThemeMode>(
            groupValue: AppState.theme.value,
            onChanged: (v) => AppState.setTheme(v!),
            child: Column(children: [
              RadioListTile(value: ThemeMode.system, title: Text(t('system'))),
              RadioListTile(value: ThemeMode.light, title: Text(t('light'))),
              RadioListTile(value: ThemeMode.dark, title: Text(t('dark'))),
            ]),
          ),
          const Divider(),
          ListTile(title: Text(t('language'))),
          RadioGroup<String>(
            groupValue: AppState.lang.value,
            onChanged: (v) => AppState.setLang(v!),
            child: const Column(children: [
              RadioListTile(value: 'ar', title: Text('العربية')),
              RadioListTile(value: 'en', title: Text('English')),
            ]),
          ),
          const Divider(),
          SwitchListTile(
            title: Text(t('lock')),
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
        ]),
      ),
    );
  }
}
