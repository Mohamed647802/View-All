import 'dart:async';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'app_folders.dart';
import 'core.dart';
import 'file_thumbs.dart';
import 'main.dart';
import 'pdf_tabs_session.dart';
import 'saf_data_access.dart';
import 'stylus_support.dart';
import 'tool_thumbs.dart';
import 'trash_manager.dart';
import 'viewers.dart';

ShapeBorder _hubFabShapeBorder(CreateFabShape shape) => switch (shape) {
      CreateFabShape.circle => const CircleBorder(),
      CreateFabShape.roundedSquare => RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      CreateFabShape.stadium => const StadiumBorder(),
      CreateFabShape.diamond => BeveledRectangleBorder(borderRadius: BorderRadius.circular(18)),
    };

class _SettingsSection {
  final String title;
  final String keywords;
  final Widget child;
  const _SettingsSection({required this.title, required this.keywords, required this.child});

  bool matches(String q) {
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) || keywords.toLowerCase().contains(q);
  }
}

/// 6-tab searchable Settings Hub grouping all View All preferences cleanly.
class TabbedSettingsView extends StatefulWidget {
  const TabbedSettingsView({super.key});

  @override
  State<TabbedSettingsView> createState() => _TabbedSettingsViewState();
}

class _TabbedSettingsViewState extends State<TabbedSettingsView> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  FullAccessStatus? _accessStatus;
  List<PersistedSafTree> _safTrees = const [];
  bool _loadingAccess = false;

  @override
  void initState() {
    super.initState();
    _refreshAccessState();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshAccessState() async {
    if (!mounted) return;
    setState(() => _loadingAccess = true);
    final st = await FullAccessStatus.fetch();
    final trees = await PersistedSafTree.listAll();
    if (!mounted) return;
    setState(() {
      _accessStatus = st;
      _safTrees = trees;
      _loadingAccess = false;
    });
  }

  String _saveModeLabel(PdfSaveMode m) => switch (m) {
        PdfSaveMode.ask => tr('سؤالي في البداية عند التعديل (هذا الملف أم نسخة جديدة)', 'Ask at start of editing'),
        PdfSaveMode.same => tr('التعديل في نفس الملف دائماً', 'Always edit the same PDF'),
        PdfSaveMode.copy => tr('التعديل في نسخة جديدة دائماً', 'Always edit in a new copy'),
      };

  Widget _card(BuildContext context, {required Widget child}) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _sectionHeader(BuildContext context, IconData icon, String title, {Widget? trailing, Color? iconColor}) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, color: iconColor ?? cs.primary),
      title: Text(title, style: TextStyle(color: iconColor ?? cs.primary, fontSize: 14.5)),
      trailing: trailing,
    );
  }

  Widget _dockSelector(BuildContext context, String label, BarDock value, ValueChanged<BarDock> onChanged) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in [
              (BarDock.top, Icons.border_top_rounded, tr('فوق', 'Top')),
              (BarDock.bottom, Icons.border_bottom_rounded, tr('تحت', 'Bottom')),
              (BarDock.right, Icons.border_right_rounded, tr('اليمين', 'Right')),
              (BarDock.left, Icons.border_left_rounded, tr('اليسار', 'Left')),
            ])
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(d.$2, size: 16),
                label: Text(d.$3, style: const TextStyle(fontSize: 12)),
                selected: value == d.$1,
                onSelected: (_) => onChanged(d.$1),
              ),
          ]),
        ]),
      );

  Widget _buildTabScroll(String keyName, List<_SettingsSection> sections) => AppScrollbar(
        storageKey: 'settings_$keyName',
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.only(top: 6, bottom: 28),
          children: [for (final s in sections) s.child],
        ),
      );

  // ── TAB 1: General & Appearance ──
  List<_SettingsSection> _generalSections(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fScale = AppState.fontScale.value;
    final tSize = AppState.thumbSize.value;
    return [
      _SettingsSection(
        title: tr('المظهر واللغة والأمان', 'Theme, Language & Security'),
        keywords: 'theme dark light system language arabic english لغة مظهر داكن فاتح قفل بصمة lock confirm تنبيه تأكيد',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.palette_outlined, tr('المظهر والسمة', 'Theme')),
            RadioGroup<ThemeMode>(
              groupValue: AppState.theme.value,
              onChanged: (v) {
                if (v != null) AppState.setTheme(v);
              },
              child: Column(children: [
                RadioListTile(value: ThemeMode.system, title: Text(t('system'))),
                RadioListTile(value: ThemeMode.light, title: Text(t('light'))),
                RadioListTile(value: ThemeMode.dark, title: Text(t('dark'))),
              ]),
            ),
            const Divider(height: 1),
            _sectionHeader(context, Icons.translate_rounded, t('language')),
            RadioGroup<String>(
              groupValue: AppState.lang.value,
              onChanged: (v) {
                if (v != null) AppState.setLang(v);
              },
              child: const Column(children: [
                RadioListTile(value: 'ar', title: Text('العربية')),
                RadioListTile(value: 'en', title: Text('English')),
              ]),
            ),
            const Divider(height: 1),
            SwitchListTile(
              secondary: Icon(Icons.fingerprint_rounded, color: cs.primary),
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
            SwitchListTile(
              secondary: Icon(Icons.help_outline_rounded, color: cs.primary),
              title: Text(tr('تنبيه وتأكيد قبل فتح الأدوات', 'Confirm before opening tools')),
              subtitle: Text(
                tr('معطّل افتراضياً حتى تفتح الأدوات مباشرة بدون نوافذ مزعجة', 'Off by default for direct access'),
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
              ),
              value: AppState.confirmCommands.value,
              onChanged: AppState.setConfirmCommands,
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('حجم خط التطبيق', 'App font size'),
        keywords: 'font size text scale خط حجم تكبير تصغير',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(
              context,
              Icons.format_size_rounded,
              tr('حجم خط التطبيق', 'App font size'),
              trailing: TextButton.icon(
                icon: const Icon(Icons.restore, size: 17),
                label: Text(tr('الأصلي', 'Reset')),
                onPressed: () {
                  AppState.resetFontScale();
                  notifyCmd(context, tr('تمت استعادة حجم الخط الأصلي (100%)', 'Font size reset to 100%'), icon: Icons.format_size);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => AppState.setFontScale(fScale - 0.05)),
                  Expanded(
                    child: Slider(
                      min: 0.80,
                      max: 1.45,
                      divisions: 13,
                      value: fScale.clamp(0.80, 1.45).toDouble(),
                      onChanged: AppState.setFontScale,
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => AppState.setFontScale(fScale + 0.05)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(8)),
                    child: Text('${(fScale * 100).round()}%'),
                  ),
                ]),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(10)),
                  child: Text(tr('معاينة: هذا شكل خط تطبيق View All بالحجم الحالي', 'Preview: View All text at current scale'), textAlign: TextAlign.center),
                ),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('الصور المصغّرة ولون المجلدات', 'Thumbnails & Folder Color'),
        keywords: 'thumbnail size folder color yellow border clean icon مصغرات مجلد لون اصفر إطار',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(
              context,
              Icons.photo_size_select_large,
              tr('حجم الصور المصغّرة للملفات', 'File thumbnail size'),
              trailing: TextButton.icon(
                icon: const Icon(Icons.restore, size: 17),
                label: Text(tr('الأصلي', 'Reset')),
                onPressed: AppState.resetThumbSize,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(children: [
                Wrap(spacing: 14, runSpacing: 8, alignment: WrapAlignment.center, children: [
                  CategoryFolderThumbnail(leadFile: infoOf('/__preview__.pdf'), count: 12, size: tSize, radius: (tSize * 0.2).clamp(8.0, 18.0).toDouble()),
                  FolderThumbnail(size: tSize, radius: (tSize * 0.2).clamp(8.0, 18.0).toDouble()),
                  FileThumbnail(infoOf('/__preview__.pdf'), size: tSize, radius: (tSize * 0.2).clamp(8.0, 18.0).toDouble()),
                ]),
                Row(children: [
                  IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => AppState.setThumbSize(tSize - 5)),
                  Expanded(
                    child: Slider(
                      min: 44,
                      max: 104,
                      divisions: 12,
                      value: tSize.clamp(44.0, 104.0).toDouble(),
                      onChanged: AppState.setThumbSize,
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => AppState.setThumbSize(tSize + 5)),
                  Text('${tSize.round()} px'),
                ]),
              ]),
            ),
            SwitchListTile(
              secondary: Icon(Icons.border_clear_rounded, color: cs.primary),
              title: Text(tr('إخفاء الإطار الأصفر حول المصغرات', 'Hide yellow border on thumbnails')),
              value: AppState.hideThumbYellowBorder.value,
              onChanged: AppState.setHideThumbYellowBorder,
            ),
            SwitchListTile(
              secondary: Icon(Icons.folder_outlined, color: cs.primary),
              title: Text(tr('أيقونة مجلد بسيطة (مسطحة)', 'Clean flat folder icon')),
              value: AppState.cleanFolderIcon.value,
              onChanged: AppState.setCleanFolderIcon,
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: FolderColorSelector(showPreview: true),
            ),
          ]),
        ),
      ),
    ];
  }

  // ── TAB 2: Navigation & Browsing ──
  List<_SettingsSection> _navigationSections(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sbScale = AppState.scrollbarThumbScale.value;
    return [
      _SettingsSection(
        title: tr('شريط التمرير السهل (يمين / يسار)', 'Easy-Grab Side Scrollbar'),
        keywords: 'scrollbar side right left thumb bubble تمرير شريط التنقل يمين يسار حجم فقاعة',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.swap_vert_circle_outlined, tr('شريط التمرير السريع السهل', 'Easy-Grab Fast Scrollbar')),
            SwitchListTile(
              title: Text(tr('تفعيل شريط التمرير السريع', 'Enable fast scrollbar')),
              value: AppState.scrollbarEnabled.value,
              onChanged: AppState.setScrollbarEnabled,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('مكان شريط التمرير:', 'Scrollbar side:'), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final opt in [
                    (0, tr('تلقائي حسب اللغة', 'Auto')),
                    (1, tr('يمين الشاشة دائماً', 'Always Right')),
                    (2, tr('يسار الشاشة دائماً', 'Always Left')),
                  ])
                    ChoiceChip(
                      label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                      selected: AppState.scrollbarSide.value == opt.$1,
                      onSelected: (_) => AppState.setScrollbarSide(opt.$1),
                    ),
                ]),
              ]),
            ),
            RadioGroup<bool>(
              groupValue: AppState.scrollbarAlways.value,
              onChanged: (v) {
                if (v != null) AppState.setScrollbarAlways(v);
              },
              child: Column(children: [
                RadioListTile<bool>(value: false, title: Text(tr('يظهر مع التمرير (تلقائي)', 'On scroll (auto-hide)'))),
                RadioListTile<bool>(value: true, title: Text(tr('دائم الظهور لسهولة السحب', 'Always visible for easy grab'))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(children: [
                Expanded(child: Text('${tr('حجم وعرض المقبض', 'Handle size')}: ${(sbScale * 100).round()}%', style: const TextStyle(fontSize: 12.5))),
                SizedBox(
                  width: 150,
                  child: Slider(
                    min: 0.85,
                    max: 1.75,
                    divisions: 9,
                    value: sbScale.clamp(0.85, 1.75).toDouble(),
                    onChanged: AppState.setScrollbarThumbScale,
                  ),
                ),
              ]),
            ),
            SwitchListTile(
              title: Text(tr('إظهار فقاعة النسبة المئوية (%) أثناء السحب', 'Show % bubble while dragging')),
              value: AppState.scrollbarShowBubble.value,
              onChanged: AppState.setScrollbarShowBubble,
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('مكان شريط التنقل الرئيسي وأزرار القفز', 'Main Navigation Bar & Quick Jump'),
        keywords: 'navigation bar rail bottom right left quick jump top bottom تنقل شريط اسفل يمين يسار قفز',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.view_sidebar_outlined, tr('مكان شريط التنقل الرئيسي للتطبيق', 'Main Navigation Bar Position')),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final opt in [
                  (0, Icons.devices_rounded, tr('تلقائي', 'Auto')),
                  (1, Icons.border_bottom_rounded, tr('أسفل الشاشة', 'Bottom')),
                  (2, Icons.border_right_rounded, tr('جانبي يمين', 'Right Rail')),
                  (3, Icons.border_left_rounded, tr('جانبي يسار', 'Left Rail')),
                ])
                  ChoiceChip(
                    avatar: Icon(opt.$2, size: 16),
                    label: Text(opt.$3, style: const TextStyle(fontSize: 12)),
                    selected: AppState.appNavPosition.value == opt.$1,
                    onSelected: (_) => AppState.setAppNavPosition(opt.$1),
                  ),
              ]),
            ),
            const Divider(height: 1),
            SwitchListTile(
              secondary: Icon(Icons.unfold_more_double_rounded, color: cs.primary),
              title: Text(tr('إظهار أزرار القفز لأعلى وآخر القائمة', 'Show scroll-to-top & bottom buttons')),
              value: AppState.showQuickJumpButtons.value,
              onChanged: AppState.setShowQuickJumpButtons,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('جهة أزرار القفز:', 'Quick jump buttons side:'), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final opt in [
                    (0, tr('نفس جهة التمرير', 'Same as scrollbar')),
                    (1, tr('يمين', 'Right')),
                    (2, tr('يسار', 'Left')),
                  ])
                    ChoiceChip(
                      label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                      selected: AppState.quickJumpSide.value == opt.$1,
                      onSelected: (_) => AppState.setQuickJumpSide(opt.$1),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('التصفح والتحديد المتعدد وتصنيف المجلدات', 'Browsing, Multi-Select & Categories'),
        keywords: 'scroll back position restore select preview pin category folder رجوع موضع تحديد معاينة تصنيف مجلدات',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(
              context,
              Icons.history_rounded,
              tr('ذاكرة التمرير والتحديد المتعدد', 'Scroll Memory & Multi-Select'),
              trailing: TextButton(
                onPressed: () {
                  ScrollPositionRegistry.clearAll();
                  notifyCmd(context, tr('تم مسح مواضع التمرير المحفوظة', 'Saved scroll positions cleared'), icon: Icons.cleaning_services_outlined);
                },
                child: Text(tr('مسح المواضع', 'Clear')),
              ),
            ),
            SwitchListTile(
              title: Text(tr('تذكّر مكان التصفح عند الرجوع للخلف', 'Restore scroll position on Back')),
              value: AppState.preserveScrollOnBack.value,
              onChanged: (v) {
                AppState.setPreserveScrollOnBack(v);
                if (!v) ScrollPositionRegistry.clearAll();
              },
            ),
            SwitchListTile(
              title: Text(tr('تثبيت التمرير أثناء التحديد المتعدد', 'Pin scroll position while selecting')),
              value: AppState.pinScrollOnSelect.value,
              onChanged: AppState.setPinScrollOnSelect,
            ),
            SwitchListTile(
              title: Text(tr('زر المعاينة (العين) داخل وضع التحديد', 'Preview eye button in multi-select')),
              value: AppState.selectionPreviewEnabled.value,
              onChanged: AppState.setSelectionPreviewEnabled,
            ),
            const Divider(height: 1),
            _sectionHeader(context, Icons.folder_copy_outlined, tr('ترتيب أقسام الملفات', 'Category file layout')),
            RadioGroup<bool>(
              groupValue: AppState.categoryByFolder.value,
              onChanged: (v) {
                if (v != null) AppState.setCategoryByFolder(v);
              },
              child: Column(children: [
                RadioListTile<bool>(value: true, title: Text(tr('حسب المجلدات الموجودة فيها (افتراضي)', 'Grouped by containing folder (default)'))),
                RadioListTile<bool>(value: false, title: Text(tr('عرض كل الملفات مباشرة', 'Show all files flat'))),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('زر الإنشاء السريع (+)', 'Quick Create button (+)'),
        keywords: 'fab create button plus shape position size زر انشاء زائد شكل حجم مكان',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(
              context,
              Icons.add_circle_outline_rounded,
              tr('زر الإنشاء السريع (+)', 'Quick Create button (+)'),
              trailing: TextButton.icon(
                icon: const Icon(Icons.restore, size: 17),
                label: Text(tr('افتراضي', 'Reset')),
                onPressed: () {
                  AppState.resetCreateFab();
                  notifyCmd(context, tr('تمت استعادة زر (+) الصغير الافتراضي', 'Create button reset to compact +'), icon: Icons.add_rounded);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)),
                  child: Align(
                    alignment: switch (AppState.createFabPosition.value) {
                      CreateFabPosition.end => AlignmentDirectional.centerEnd,
                      CreateFabPosition.start => AlignmentDirectional.centerStart,
                      CreateFabPosition.center => Alignment.center,
                    },
                    child: switch (AppState.createFabStyle.value) {
                      CreateFabStyle.hidden => Text(tr('الزر مخفي — يمكنك الإنشاء من الشريط العلوي', 'Hidden — create from top bars'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                      CreateFabStyle.smallPlus => Material(color: cs.primaryContainer, shape: _hubFabShapeBorder(AppState.createFabShape.value), elevation: 2, child: SizedBox(width: 40, height: 40, child: Icon(Icons.add_rounded, size: 22, color: cs.onPrimaryContainer))),
                      CreateFabStyle.miniPill => Material(color: cs.primaryContainer, shape: _hubFabShapeBorder(AppState.createFabShape.value), elevation: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_rounded, size: 18, color: cs.onPrimaryContainer), const SizedBox(width: 4), Text(tr('إنشاء', 'New'), style: TextStyle(fontSize: 12, color: cs.onPrimaryContainer))]))),
                      CreateFabStyle.regularPlus => Material(color: cs.primaryContainer, shape: _hubFabShapeBorder(AppState.createFabShape.value), elevation: 3, child: SizedBox(width: 52, height: 52, child: Icon(Icons.add_rounded, size: 26, color: cs.onPrimaryContainer))),
                      CreateFabStyle.extendedPill => Material(color: cs.primaryContainer, shape: _hubFabShapeBorder(AppState.createFabShape.value), elevation: 3, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_rounded, size: 22, color: cs.onPrimaryContainer), const SizedBox(width: 6), Text(tr('إنشاء', 'Create'), style: TextStyle(fontSize: 14, color: cs.onPrimaryContainer))]))),
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final item in [
                    (CreateFabStyle.smallPlus, tr('+ صغير', 'Small +')),
                    (CreateFabStyle.miniPill, tr('كبسولة صغيرة', 'Mini pill')),
                    (CreateFabStyle.regularPlus, tr('+ عادي', 'Regular +')),
                    (CreateFabStyle.extendedPill, tr('زر ممتد', 'Extended')),
                    (CreateFabStyle.hidden, tr('إخفاء', 'Hidden')),
                  ])
                    ChoiceChip(label: Text(item.$2, style: const TextStyle(fontSize: 12)), selected: AppState.createFabStyle.value == item.$1, onSelected: (_) => AppState.setCreateFabStyle(item.$1)),
                ]),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final item in [
                    (CreateFabShape.circle, tr('دائري', 'Circle')),
                    (CreateFabShape.roundedSquare, tr('مربع ناعم', 'Rounded')),
                    (CreateFabShape.stadium, tr('بيضاوي', 'Stadium')),
                    (CreateFabShape.diamond, tr('ماسي', 'Diamond')),
                  ])
                    ChoiceChip(label: Text(item.$2, style: const TextStyle(fontSize: 12)), selected: AppState.createFabShape.value == item.$1, onSelected: (_) => AppState.setCreateFabShape(item.$1)),
                ]),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final item in [
                    (CreateFabPosition.end, tr('الجانب المعتاد', 'End')),
                    (CreateFabPosition.start, tr('الجانب المقابل', 'Start')),
                    (CreateFabPosition.center, tr('الوسط', 'Center')),
                  ])
                    ChoiceChip(label: Text(item.$2, style: const TextStyle(fontSize: 12)), selected: AppState.createFabPosition.value == item.$1, onSelected: (_) => AppState.setCreateFabPosition(item.$1)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('الحذف والمحذوفة مؤخراً', 'Deletion & Recently Deleted'),
        keywords: 'trash delete recycle bin retention days حذف سلة مهملات محذوفة مؤخرا استعادة',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.auto_delete_rounded, tr('الحذف والمحذوفة مؤخراً', 'Deletion & Recently Deleted'), iconColor: Colors.red),
            RadioGroup<bool>(
              groupValue: AppState.useTrashOnDelete.value,
              onChanged: (v) {
                if (v != null) AppState.setUseTrashOnDelete(v);
              },
              child: Column(children: [
                RadioListTile<bool>(value: true, title: Text(tr('نقل إلى "المحذوفة مؤخراً" (افتراضي)', 'Move to "Recently Deleted" (default)'))),
                RadioListTile<bool>(value: false, title: Text(tr('حذف نهائي فوري من الجهاز', 'Delete permanently immediately'))),
              ]),
            ),
            if (AppState.useTrashOnDelete.value)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final opt in [
                    (7, tr('7 أيام', '7 days')),
                    (15, tr('15 يوماً', '15 days')),
                    (30, tr('30 يوماً', '30 days')),
                    (60, tr('60 يوماً', '60 days')),
                    (0, tr('يدوي', 'Manual')),
                  ])
                    ChoiceChip(label: Text(opt.$2, style: const TextStyle(fontSize: 12)), selected: AppState.trashRetentionDays.value == opt.$1, onSelected: (_) => AppState.setTrashRetentionDays(opt.$1)),
                ]),
              ),
            ListTile(
              leading: const Icon(Icons.delete_sweep_rounded, color: Colors.red),
              title: Text('${tr('فتح المحذوفة مؤخراً', 'Open Recently Deleted')} (${TrashManager.instance.items.value.length})'),
              subtitle: Text(fmtSize(TrashManager.instance.totalBytes), style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              trailing: TextButton(
                onPressed: TrashManager.instance.items.value.isEmpty
                    ? null
                    : () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (dc) => AlertDialog(
                            title: Text(tr('إفراغ المحذوفة مؤخراً؟', 'Empty Recently Deleted?')),
                            content: Text(tr('سيتم حذف جميع العناصر نهائياً.', 'All trashed items will be permanently removed.')),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
                              FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(tr('إفراغ', 'Empty'))),
                            ],
                          ),
                        );
                        if (ok == true && context.mounted) {
                          final n = await TrashManager.instance.emptyTrash();
                          if (context.mounted) notifyCmd(context, '${tr('تم إفراغ', 'Emptied')} $n', icon: Icons.delete_forever);
                        }
                      },
                child: Text(tr('إفراغ', 'Empty'), style: const TextStyle(color: Colors.red)),
              ),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecentlyDeletedScreen())),
            ),
          ]),
        ),
      ),
    ];
  }

  // ── TAB 3: Performance, Permissions & Android/data ──
  List<_SettingsSection> _accessAndSpeedSections(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final st = _accessStatus;
    return [
      _SettingsSection(
        title: tr('الوصول الكامل و Android/data و Android/obb', 'Full Storage Access & Android/data'),
        keywords: 'android data obb saf permission storage all files صلاحيات وصول مجلدات النظام',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(
              context,
              Icons.admin_panel_settings_rounded,
              tr('الوصول الكامل ومجلدات Android/data', 'Full Folder Access & Android/data'),
              trailing: IconButton(
                tooltip: tr('تحديث الحالة', 'Refresh status'),
                icon: _loadingAccess ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh),
                onPressed: _refreshAccessState,
              ),
            ),
            if (st != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(st.allFilesGranted ? Icons.check_circle : Icons.error_outline, size: 16, color: st.allFilesGranted ? Colors.green : Colors.red),
                    label: Text(st.allFilesGranted ? tr('كل الملفات: مفعّل', 'All Files: Granted') : tr('كل الملفات: غير مفعّل', 'All Files: Denied'), style: const TextStyle(fontSize: 11.5)),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.android_rounded, size: 16),
                    label: Text('SDK ${st.sdkInt}', style: const TextStyle(fontSize: 11.5)),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.vpn_key_rounded, size: 16, color: Colors.blue),
                    label: Text('${tr('صلاحيات SAF', 'SAF Trees')}: ${st.persistedTreesCount}', style: const TextStyle(fontSize: 11.5)),
                  ),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                if (!(st?.allFilesGranted ?? false))
                  FilledButton.icon(
                    icon: const Icon(Icons.lock_open_rounded, size: 17),
                    label: Text(tr('منح إذن كل الملفات', 'Grant All Files')),
                    onPressed: () async {
                      await Permission.manageExternalStorage.request();
                      await _refreshAccessState();
                    },
                  ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.folder_special_rounded, size: 17),
                  label: const Text('Android/data'),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AndroidDataExplorerScreen(initialKind: 'data'))),
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.videogame_asset_outlined, size: 17),
                  label: const Text('Android/obb'),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AndroidDataExplorerScreen(initialKind: 'obb'))),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.key_rounded, size: 16),
                  label: Text(tr('ربط Android/data بـ SAF', 'Grant Android/data SAF')),
                  onPressed: () async {
                    await requestSafTreeForPath('Android/data');
                    await _refreshAccessState();
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.key_rounded, size: 16),
                  label: Text(tr('ربط Android/obb بـ SAF', 'Grant Android/obb SAF')),
                  onPressed: () async {
                    await requestSafTreeForPath('Android/obb');
                    await _refreshAccessState();
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: Text(tr('مدير ملفات النظام (DocumentsUI)', 'System DocumentsUI')),
                  onPressed: () => openSystemDocumentsUi('Android/data'),
                ),
              ]),
            ),
            if (_safTrees.isNotEmpty) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                child: Text(tr('مجلدات SAF المرتبطة:', 'Persisted SAF Trees:'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
              for (final tree in _safTrees)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.folder_shared_rounded, color: Colors.blue),
                  title: Text(tree.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${tree.canRead ? 'R' : '-'}${tree.canWrite ? 'W' : '-'}', style: const TextStyle(fontSize: 11)),
                  trailing: IconButton(
                    icon: const Icon(Icons.link_off_rounded, color: Colors.red, size: 20),
                    onPressed: () async {
                      await PersistedSafTree.release(tree.treeUri);
                      await _refreshAccessState();
                    },
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => SafTreeBrowserScreen(treeUri: tree.treeUri, title: tree.displayLabel)),
                  ),
                ),
            ],
            const SizedBox(height: 4),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('نطاق الفحص ومجلدات التطبيقات', 'Scan Scope & App Folders'),
        keywords: 'hidden files whatsapp telegram app folders scan android data مخفية واتساب تيليجرام',
        child: _card(
          context,
          child: Column(children: [
            _sectionHeader(context, Icons.forum_outlined, tr('نطاق الفحص ومجلدات التطبيقات', 'Scan Scope & App Folders')),
            SwitchListTile(
              title: Text(tr('تضمين Android/data في الفحص الشامل', 'Include Android/data in full scan')),
              value: AppState.includeAndroidDataInScan.value,
              onChanged: AppState.setIncludeAndroidDataInScan,
            ),
            SwitchListTile(
              title: Text(tr('إظهار الملفات والمجلدات المخفية', 'Show hidden files & folders')),
              value: AppState.showHiddenFiles.value,
              onChanged: AppState.setShowHiddenFiles,
            ),
            ListTile(
              leading: const Icon(Icons.folder_special_rounded, color: Colors.green),
              title: Text(tr('تصفّح كل مجلدات التطبيقات (واتساب، تيليجرام...)', 'Browse all app folders')),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllAppFoldersScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined, color: Colors.blue),
              title: Text(tr('إضافة أو إدارة مجلد تطبيق مخصّص', 'Link custom app folder')),
              subtitle: AppState.extraScanDirs.value.isNotEmpty
                  ? Text('${AppState.extraScanDirs.value.length} ${tr('مجلد مربوط', 'linked')}', style: TextStyle(fontSize: 11.5, color: cs.primary))
                  : null,
              trailing: const Icon(Icons.chevron_left),
              onTap: () => addCustomAppFolderDialog(context),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('السرعة والأداء وتحديث البيانات', 'Performance, Cache & Delta Refresh'),
        keywords: 'speed fast cache refresh delta workers parallel thumbnails async سرعة اداء كاش تحديث فهرس',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.speed_rounded, tr('السرعة وتحديث البيانات', 'Performance & Data Refresh')),
            SwitchListTile(
              title: Text(tr('تشغيل فوري من كاش الفهرس', 'Fast startup from index cache')),
              value: AppState.fastStartupCache.value,
              onChanged: AppState.setFastStartupCache,
            ),
            SwitchListTile(
              title: Text(tr('تحديث تفاضلي تلقائي عند العودة للتطبيق', 'Auto delta refresh on app resume')),
              value: AppState.autoRefreshOnResume.value,
              onChanged: AppState.setAutoRefreshOnResume,
            ),
            SwitchListTile(
              title: Text(tr('تحديث فوري جزئي بعد النسخ/الإنشاء/فك الضغط', 'Instant incremental refresh after ops')),
              value: AppState.instantIncrementalRefresh.value,
              onChanged: AppState.setInstantIncrementalRefresh,
            ),
            SwitchListTile(
              title: Text(tr('حساب عدد عناصر المجلدات في الخلفية', 'Async non-blocking folder counts')),
              value: AppState.asyncFolderCounts.value,
              onChanged: AppState.setAsyncFolderCounts,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('خيوط الفحص المتوازية', 'Parallel scan workers')}: ${AppState.parallelScanWorkers.value}', style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 4),
                Wrap(spacing: 6, children: [
                  for (final w in [1, 2, 4, 6])
                    ChoiceChip(
                      label: Text('$w'),
                      selected: AppState.parallelScanWorkers.value == w,
                      onSelected: (_) => AppState.setParallelScanWorkers(w),
                    ),
                ]),
                const SizedBox(height: 8),
                Text('${tr('توازي إنشاء المصغرات', 'Thumbnail concurrency')}: ${AppState.thumbConcurrency.value}', style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 4),
                Wrap(spacing: 6, children: [
                  for (final w in [2, 4, 6, 8])
                    ChoiceChip(
                      label: Text('$w'),
                      selected: AppState.thumbConcurrency.value == w,
                      onSelected: (_) => AppState.setThumbConcurrency(w),
                    ),
                ]),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                FilledButton.icon(
                  icon: indexRefreshing.value
                      ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.bolt_rounded, size: 17),
                  label: Text(tr('تحديث سريع الآن (Delta)', 'Quick Delta Refresh')),
                  onPressed: indexRefreshing.value
                      ? null
                      : () async {
                          await quickDeltaRefresh(activeDir: curDir.value);
                          if (context.mounted) notifyCmd(context, tr('تم تحديث البيانات بسرعة', 'Quick delta refresh done'), icon: Icons.bolt_rounded);
                        },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.cleaning_services_rounded, size: 17),
                  label: Text(tr('مسح الكاش وإعادة الفهرسة الكاملة', 'Rebuild Full Index')),
                  onPressed: indexRefreshing.value
                      ? null
                      : () async {
                          await clearIndexDiskCache();
                          await loadIndex();
                          if (context.mounted) notifyCmd(context, tr('تمت إعادة بناء الفهرس بالكامل', 'Full index rebuilt'), icon: Icons.check_circle);
                        },
                ),
              ]),
            ),
          ]),
        ),
      ),
    ];
  }

  // ── TAB 4: PDF & Samsung S Pen ──
  List<_SettingsSection> _pdfAndStylusSections(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final openTabs = PdfTabsSession.tabs.value;
    final savedEntries = AppState.allFileSaveModes().entries.toList()..sort((a, b) => p.basename(a.key).compareTo(p.basename(b.key)));
    return [
      _SettingsSection(
        title: tr('تبويبات PDF المتعددة والدائمة', 'Persistent Multi-Tab PDF'),
        keywords: 'pdf tabs multi tab remember open keep alive banner تبويب تبويبات حفظ مفتوحة',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.tab_rounded, tr('تبويبات PDF المتعددة (${openTabs.length})', 'Multi-Tab PDF Workspace (${openTabs.length})')),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                if (openTabs.isNotEmpty)
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.open_in_browser_rounded, size: 16),
                    label: Text(tr('العودة للتبويبات المفتوحة', 'Open Active Tabs')),
                    onPressed: () {
                      final active = PdfTabsSession.activePath.value ?? openTabs.first.path;
                      Navigator.push(context, MaterialPageRoute(builder: (_) => PdfWorkspaceScreen(initialFile: infoOf(active))));
                    },
                  ),
                if (PdfTabsSession.recentlyClosed.value.isNotEmpty)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.restore_page_rounded, size: 16),
                    label: Text(tr('إعادة فتح آخر تبويب مغلق', 'Reopen Closed')),
                    onPressed: () {
                      final reopened = PdfTabsSession.reopenLastClosed();
                      if (reopened != null) {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => PdfWorkspaceScreen(initialFile: infoOf(reopened.path))));
                      }
                    },
                  ),
                if (openTabs.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.close_rounded, color: Colors.red, size: 16),
                    label: Text(tr('إغلاق الكل', 'Close all'), style: const TextStyle(color: Colors.red)),
                    onPressed: () => PdfTabsSession.closeAll(includePinned: true),
                  ),
              ]),
            ),
            SwitchListTile(
              title: Text(tr('تفعيل التبويبات المتعددة لملفات PDF', 'Enable PDF multi-tabs')),
              value: AppState.pdfMultiTabsEnabled.value,
              onChanged: AppState.setPdfMultiTabsEnabled,
            ),
            SwitchListTile(
              title: Text(tr('حفظ التبويبات المفتوحة تلقائياً عند الخروج', 'Remember open PDF tabs on exit')),
              value: AppState.pdfRememberOpenTabs.value,
              onChanged: AppState.setPdfRememberOpenTabs,
            ),
            SwitchListTile(
              title: Text(tr('إظهار شريط التبويبات دائماً', 'Always show PDF tab bar')),
              value: AppState.pdfAlwaysShowTabBar.value,
              onChanged: AppState.setPdfAlwaysShowTabBar,
            ),
            SwitchListTile(
              title: Text(tr('إظهار شريط "التبويبات المفتوحة" في الرئيسية وPDF', 'Show Open Tabs banner on Home & PDF')),
              value: AppState.pdfShowOpenTabsBanner.value,
              onChanged: AppState.setPdfShowOpenTabsBanner,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('عدد التبويبات المحفوظة في الذاكرة الحية', 'Keep-alive tabs in memory')}: ${AppState.pdfKeepAliveTabs.value}', style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [
                  for (final k in [1, 2, 3, 4, 5])
                    ChoiceChip(label: Text('$k'), selected: AppState.pdfKeepAliveTabs.value == k, onSelected: (_) => AppState.setPdfKeepAliveTabs(k)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('قراءة وتعديل وحفظ PDF', 'PDF Reading, Docking & Save'),
        keywords: 'pdf layout theme save auto vector fullscreen dock bar قراءة تخطيط حفظ تلقائي فيكتور',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.picture_as_pdf_rounded, tr('خيارات العرض والتعديل والحفظ في PDF', 'PDF Reading & Save Rules'), iconColor: Colors.red),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final item in [
                  (PdfViewLayout.verticalContinuous, tr('رأسي متصل', 'Vertical')),
                  (PdfViewLayout.horizontalBook, tr('صفحات أفقية', 'Book')),
                  (PdfViewLayout.horizontalContinuous, tr('أفقي متصل', 'Horizontal')),
                  (PdfViewLayout.twoPageSpread, tr('صفحتان معاً', '2-Page')),
                ])
                  ChoiceChip(label: Text(item.$2, style: const TextStyle(fontSize: 11.5)), selected: AppState.pdfViewLayout.value == item.$1, onSelected: (_) => AppState.setPdfViewLayout(item.$1)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final item in [
                  (PdfReadingTheme.normal, tr('عادي', 'Normal')),
                  (PdfReadingTheme.night, tr('ليلي', 'Night')),
                  (PdfReadingTheme.sepia, tr('دافئ', 'Sepia')),
                  (PdfReadingTheme.highContrast, tr('تباين عالي', 'Contrast')),
                  (PdfReadingTheme.eyeGreen, tr('مريح للعين', 'Eye Green')),
                ])
                  ChoiceChip(label: Text(item.$2, style: const TextStyle(fontSize: 11.5)), selected: AppState.pdfReadingTheme.value == item.$1, onSelected: (_) => AppState.setPdfReadingTheme(item.$1)),
              ]),
            ),
            SwitchListTile(title: Text(tr('غلاف مفرد في وضع الصفحتين', 'Single cover page in 2-page view')), value: AppState.pdfTwoPageCover.value, onChanged: AppState.setPdfTwoPageCover),
            SwitchListTile(title: Text(tr('قفل التمرير الأفقي أثناء القراءة', 'Lock horizontal pan')), value: AppState.pdfLockHorizontal.value, onChanged: AppState.setPdfLockHorizontal),
            SwitchListTile(title: Text(tr('إخفاء وإظهار الأشرطة بضغطة على PDF', 'Tap PDF to toggle fullscreen')), value: AppState.tapPdfFullscreen.value, onChanged: AppState.setTapPdfFullscreen),
            _dockSelector(context, tr('مكان شريط التحكم الرئيسي في PDF', 'PDF main bar position'), AppState.pdfBarDock.value, AppState.setPdfBarDock),
            _dockSelector(context, tr('مكان شريط أدوات التعديل في PDF', 'PDF edit bar position'), AppState.editBarDock.value, AppState.setEditBarDock),
            const Divider(height: 1),
            RadioGroup<PdfSaveMode>(
              groupValue: AppState.pdfSaveMode.value,
              onChanged: (v) {
                if (v != null) AppState.setPdfSaveMode(v);
              },
              child: Column(children: [
                RadioListTile<PdfSaveMode>(value: PdfSaveMode.ask, secondary: const ToolThumb(ThumbKind.thumbnails, size: 32), title: Text(_saveModeLabel(PdfSaveMode.ask))),
                RadioListTile<PdfSaveMode>(value: PdfSaveMode.same, secondary: const ToolThumb(ThumbKind.sameFile, size: 32), title: Text(_saveModeLabel(PdfSaveMode.same))),
                RadioListTile<PdfSaveMode>(value: PdfSaveMode.copy, secondary: const ToolThumb(ThumbKind.newCopy, size: 32), title: Text(_saveModeLabel(PdfSaveMode.copy))),
              ]),
            ),
            SwitchListTile(title: Text(tr('الحفظ التلقائي بعد كل تعديل في PDF', 'Auto-save after PDF edits')), value: AppState.autoSavePdf.value, onChanged: AppState.setAutoSavePdf),
            SwitchListTile(title: Text(tr('حفظ الرسومات بصيغة فيكتور حادة (Vector)', 'Vector PDF saving')), value: AppState.vectorPdfSave.value, onChanged: AppState.setVectorPdfSave),
            SwitchListTile(title: Text(tr('اختيار مكان الحفظ دائماً عند التصدير', 'Always choose folder on export')), value: AppState.alwaysAskSaveDir.value, onChanged: AppState.setAlwaysAskSaveDir),
            ListTile(
              leading: Icon(Icons.restore, color: cs.primary),
              title: Text(tr('استعادة ترتيب وإظهار جميع أدوات PDF', 'Reset PDF tool order & visibility')),
              onTap: () {
                AppState.resetAllToolOrders();
                notifyCmd(context, tr('تمت استعادة وإظهار جميع الأدوات', 'All tools restored'), icon: Icons.restore);
              },
            ),
            if (savedEntries.isNotEmpty) ...[
              const Divider(height: 1),
              for (final e in savedEntries)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
                  title: Text(p.basename(e.key), maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_saveModeLabel(e.value), style: const TextStyle(fontSize: 11)),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => AppState.setFileSaveMode(e.key, null)),
                ),
            ],
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('قلم سامسونج S Pen', 'Samsung S Pen & Stylus'),
        keywords: 'stylus s pen samsung pressure palm hover eraser قلم سامسونج ضغط راحة اليد ممحاة',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(
              context,
              Icons.draw_rounded,
              tr('إعدادات قلم سامسونج S Pen', 'Samsung S Pen & Stylus'),
              trailing: TextButton(onPressed: () => showStylusSettingsSheet(context), child: Text(tr('تفاصيل', 'More'))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in StylusMode.values)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(stylusModeIcon(m), size: 16),
                    label: Text(stylusModeLabel(m), style: const TextStyle(fontSize: 11.5)),
                    selected: AppState.defaultStylusMode.value == m,
                    onSelected: (_) => AppState.setDefaultStylusMode(m),
                  ),
              ]),
            ),
            SwitchListTile(title: Text(tr('رفض راحة اليد (القلم يكتب والإصبع يتنقل)', 'Palm rejection')), value: AppState.stylusPalmRejection.value, onChanged: AppState.setStylusPalmRejection),
            SwitchListTile(title: Text(tr('حساسية ضغط قلم S Pen', 'Pressure sensitivity')), value: AppState.stylusPressure.value, onChanged: AppState.setStylusPressure),
            SwitchListTile(title: Text(tr('زر القلم الجانبي للمسح الفوري', 'Side-button instant eraser')), value: AppState.stylusSideButtonEraser.value, onChanged: AppState.setStylusSideButtonEraser),
            SwitchListTile(title: Text(tr('مؤشر القلم العائم (Hover)', 'Hover cursor preview')), value: AppState.stylusHoverCursor.value, onChanged: AppState.setStylusHoverCursor),
          ]),
        ),
      ),
    ];
  }

  // ── TAB 5: Media, Office & Archives ──
  List<_SettingsSection> _mediaOfficeArchiveSections(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return [
      _SettingsSection(
        title: tr('مشغّل الفيديو', 'Video Player'),
        keywords: 'video seek double tap hardware ltr next delete فيديو تقديم ترجيع تسريع',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.video_settings_rounded, tr('إعدادات مشغّل الفيديو', 'Video Player Settings')),
            SwitchListTile(title: Text(tr('اتجاه أدوات الفيديو قياسي (إنجليزي LTR)', 'Standard LTR video controls')), value: AppState.videoControlsLtr.value, onChanged: AppState.setVideoControlsLtr),
            SwitchListTile(title: Text(tr('التقديم والرجوع بالضغط مرتين', 'Double-tap seek')), value: AppState.videoDoubleTapSeek.value, onChanged: AppState.setVideoDoubleTapSeek),
            SwitchListTile(title: Text(tr('تمرير سريع بمفتاح الإطار (Fast Hardware Seek)', 'Fast keyframe hardware seek')), value: AppState.videoFastHardwareSeek.value, onChanged: AppState.setVideoFastHardwareSeek),
            SwitchListTile(title: Text(tr('الانتقال للفيديو التالي بعد الحذف', 'Play next video after delete')), value: AppState.videoNextAfterDelete.value, onChanged: AppState.setVideoNextAfterDelete),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('مدة القفز بالضغط مرتين', 'Seek step')}: ${AppState.videoSeekSeconds.value} ${tr('ثانية', 'sec')}', style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final sec in [5, 10, 15, 20, 30])
                    ChoiceChip(label: Text('$sec ${tr('ث', 's')}'), selected: AppState.videoSeekSeconds.value == sec, onSelected: (_) => AppState.setVideoSeekSeconds(sec)),
                ]),
                Slider(min: 1, max: 60, divisions: 59, value: AppState.videoSeekSeconds.value.clamp(1, 60).toDouble(), onChanged: (v) => AppState.setVideoSeekSeconds(v.round())),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('صور HEIC / HEIF', 'HEIC / HEIF Images'),
        keywords: 'heic heif image decode resolution صور دقة',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.photo_library_outlined, tr('دعم صور HEIC / HEIF', 'HEIC / HEIF Support')),
            SwitchListTile(title: Text(tr('فك ترميز HEIC/HEIF تلقائياً للعرض السريع', 'Auto-decode HEIC/HEIF')), value: AppState.heicAutoDecode.value, onChanged: AppState.setHeicAutoDecode),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(spacing: 6, children: [
                for (final dim in [1600, 2560, 4096])
                  ChoiceChip(label: Text('$dim px'), selected: AppState.heicMaxDim.value == dim, onSelected: (_) => AppState.setHeicMaxDim(dim)),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('ملفات Office و Excel (تصغير كامل)', 'Office & Excel Overview Zoom'),
        keywords: 'office word excel powerpoint zoom fit overview اوفس اكسل وورد باوربوينت تصغير',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.work_outline_rounded, tr('إعدادات ملفات Office و Excel', 'Office & Excel Settings')),
            SwitchListTile(
              title: Text(tr('السماح بتصغير Excel حتى 15% لرؤية الجدول ككل', 'Allow Excel zoom-out to 15% overview')),
              value: AppState.excelAllowOverviewZoom.value,
              onChanged: AppState.setExcelAllowOverviewZoom,
            ),
            SwitchListTile(
              title: Text(tr('احتواء كل الأعمدة تلقائياً عند فتح Excel', 'Auto-fit all columns on open')),
              value: AppState.excelAutoFitOnOpen.value,
              onChanged: AppState.setExcelAutoFitOnOpen,
            ),
            SwitchListTile(title: Text(tr('فتح ملفات Office في وضع التعديل مباشرة', 'Open Office in edit mode')), value: AppState.officeOpenInEdit.value, onChanged: AppState.setOfficeOpenInEdit),
            SwitchListTile(title: Text(tr('تخطيط الطباعة A4 افتراضياً في Word', 'Default A4 print layout in Word')), value: AppState.wordPrintLayout.value, onChanged: AppState.setWordPrintLayout),
            SwitchListTile(title: Text(tr('الحفظ التلقائي لملفات Office', 'Auto-save Office documents')), value: AppState.autoSaveOffice.value, onChanged: AppState.setAutoSaveOffice),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('اتجاه أوراق Excel الافتراضي', 'Default Excel direction'), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [
                  for (final item in [(0, tr('تلقائي', 'Auto')), (1, 'RTL'), (2, 'LTR')])
                    ChoiceChip(label: Text(item.$2), selected: AppState.excelDirectionMode.value == item.$1, onSelected: (_) => AppState.setExcelDirectionMode(item.$1)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('ضغط وفك ضغط الأرشيف', 'Archives & Extraction'),
        keywords: 'archive zip rar 7z tar extract double folder ضغط فك ارشيف',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.folder_zip_outlined, tr('إعدادات فك ضغط الملفات والأرشيف', 'Archive Extraction Settings')),
            RadioGroup<int>(
              groupValue: AppState.archiveDefaultExtractMode.value,
              onChanged: (v) {
                if (v != null) AppState.setArchiveDefaultExtractMode(v);
              },
              child: Column(children: [
                RadioListTile<int>(value: 0, title: Text(tr('فك إلى مجلد جديد باسم الأرشيف بضغطة واحدة', 'Extract to new folder (1-tap)'))),
                RadioListTile<int>(value: 1, title: Text(tr('سؤالي عن مكان الفك دائماً', 'Always ask extract destination'))),
                RadioListTile<int>(value: 2, title: Text(tr('فك ذكي في نفس المجلد', 'Smart extract here'))),
              ]),
            ),
            SwitchListTile(title: Text(tr('فتح المجلد تلقائياً بعد فك الضغط', 'Open folder after extraction')), value: AppState.archiveOpenFolderAfterExtract.value, onChanged: AppState.setArchiveOpenFolderAfterExtract),
            SwitchListTile(title: Text(tr('تجنب إنشاء مجلد مزدوج داخل مجلد', 'Avoid double nested folders')), value: AppState.archiveAvoidDoubleFolder.value, onChanged: AppState.setArchiveAvoidDoubleFolder),
          ]),
        ),
      ),
    ];
  }

  // ── TAB 6: Data & About ──
  List<_SettingsSection> _dataAndAboutSections(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final indexedCount = index.value?.length ?? 0;
    return [
      _SettingsSection(
        title: tr('إحصائيات البيانات الحية', 'Live Diagnostics'),
        keywords: 'stats diagnostics index storage favorites recents about version احصائيات بيانات حول اصدار',
        child: _card(
          context,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sectionHeader(context, Icons.analytics_outlined, tr('حالة التطبيق والبيانات الحية', 'Live App Diagnostics')),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                Chip(avatar: const Icon(Icons.insert_drive_file_outlined, size: 16), label: Text('${tr('الملفات المفهرسة', 'Indexed')}: $indexedCount')),
                Chip(avatar: const Icon(Icons.sd_storage_rounded, size: 16), label: Text('${tr('وحدات التخزين', 'Drives')}: ${storageVolumes.value.length}')),
                Chip(avatar: const Icon(Icons.star_rounded, size: 16, color: Colors.amber), label: Text('${tr('المفضلة', 'Favs')}: ${AppState.favs.value.length}')),
                Chip(avatar: const Icon(Icons.history_rounded, size: 16), label: Text('${tr('الأخيرة', 'Recents')}: ${AppState.recents.value.length}')),
                Chip(avatar: const Icon(Icons.tab_rounded, size: 16, color: Colors.red), label: Text('${tr('تبويبات PDF', 'PDF Tabs')}: ${PdfTabsSession.tabs.value.length}')),
                Chip(avatar: const Icon(Icons.delete_outline, size: 16), label: Text('${tr('المحذوفة', 'Trash')}: ${TrashManager.instance.items.value.length} (${fmtSize(TrashManager.instance.totalBytes)})')),
              ]),
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('إعادة الضبط والصيانة', 'Reset & Maintenance'),
        keywords: 'reset factory defaults clear tools scroll استعادة افتراضي ضبط',
        child: _card(
          context,
          child: Column(children: [
            _sectionHeader(context, Icons.restore_rounded, tr('إعادة الضبط', 'Reset Actions')),
            ListTile(
              leading: Icon(Icons.vertical_align_center_rounded, color: cs.primary),
              title: Text(tr('مسح مواضع التمرير المحفوظة', 'Clear saved scroll positions')),
              onTap: () {
                ScrollPositionRegistry.clearAll();
                notifyCmd(context, tr('تم مسح مواضع التمرير', 'Scroll positions cleared'), icon: Icons.check);
              },
            ),
            ListTile(
              leading: Icon(Icons.build_circle_outlined, color: cs.primary),
              title: Text(tr('استعادة ترتيب أدوات PDF', 'Reset PDF tool orders')),
              onTap: () {
                AppState.resetAllToolOrders();
                notifyCmd(context, tr('تمت استعادة ترتيب الأدوات', 'PDF tool orders restored'), icon: Icons.restore);
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_backup_restore_rounded, color: Colors.red),
              title: Text(tr('استعادة جميع الإعدادات للوضع الافتراضي', 'Reset ALL settings to defaults'), style: const TextStyle(color: Colors.red)),
              subtitle: Text(tr('لا يمسح المفضلة أو التبويبات المفتوحة أو ملفاتك', 'Preserves favorites, open PDF tabs, and files'), style: const TextStyle(fontSize: 11.5)),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (dc) => AlertDialog(
                    title: Text(tr('استعادة الإعدادات الافتراضية؟', 'Reset all settings?')),
                    content: Text(tr('سيتم إعادة جميع خيارات التطبيق للوضع الافتراضي.', 'All app preferences will return to defaults.')),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
                      FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(tr('استعادة', 'Reset'))),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  AppState.resetAllSettingsToDefaults();
                  notifyCmd(context, tr('تمت استعادة جميع الإعدادات للوضع الافتراضي', 'All settings reset'), icon: Icons.check_circle);
                }
              },
            ),
          ]),
        ),
      ),
      _SettingsSection(
        title: tr('حول تطبيق View All', 'About View All'),
        keywords: 'about version view all حول اصدار',
        child: _card(
          context,
          child: ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/app_icon.png', width: 42, height: 42),
            ),
            title: const Text('View All  v2.3.0+14'),
            subtitle: Text(
              tr('مستكشف ومحرر شامل لملفات PDF والأوفيس والأرشيف والوسائط ومجلدات النظام', 'All-in-one PDF, Office, Archive, Media & Android/data workspace'),
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppState.theme,
        AppState.lang,
        AppState.lock,
        AppState.confirmCommands,
        AppState.fontScale,
        AppState.thumbSize,
        AppState.hideThumbYellowBorder,
        AppState.cleanFolderIcon,
        AppState.folderColor,
        AppState.scrollbarEnabled,
        AppState.scrollbarSide,
        AppState.scrollbarAlways,
        AppState.scrollbarThumbScale,
        AppState.scrollbarShowBubble,
        AppState.appNavPosition,
        AppState.showQuickJumpButtons,
        AppState.quickJumpSide,
        AppState.preserveScrollOnBack,
        AppState.pinScrollOnSelect,
        AppState.selectionPreviewEnabled,
        AppState.categoryByFolder,
        AppState.createFabStyle,
        AppState.createFabShape,
        AppState.createFabPosition,
        AppState.useTrashOnDelete,
        AppState.trashRetentionDays,
        AppState.includeAndroidDataInScan,
        AppState.showHiddenFiles,
        AppState.extraScanDirs,
        AppState.fastStartupCache,
        AppState.autoRefreshOnResume,
        AppState.instantIncrementalRefresh,
        AppState.parallelScanWorkers,
        AppState.thumbConcurrency,
        AppState.asyncFolderCounts,
        AppState.pdfMultiTabsEnabled,
        AppState.pdfRememberOpenTabs,
        AppState.pdfAlwaysShowTabBar,
        AppState.pdfShowOpenTabsBanner,
        AppState.pdfKeepAliveTabs,
        AppState.pdfViewLayout,
        AppState.pdfReadingTheme,
        AppState.pdfTwoPageCover,
        AppState.pdfLockHorizontal,
        AppState.tapPdfFullscreen,
        AppState.pdfBarDock,
        AppState.editBarDock,
        AppState.pdfSaveMode,
        AppState.autoSavePdf,
        AppState.vectorPdfSave,
        AppState.alwaysAskSaveDir,
        AppState.defaultStylusMode,
        AppState.stylusPalmRejection,
        AppState.stylusPressure,
        AppState.stylusSideButtonEraser,
        AppState.stylusHoverCursor,
        AppState.videoControlsLtr,
        AppState.videoDoubleTapSeek,
        AppState.videoSeekSeconds,
        AppState.videoNextAfterDelete,
        AppState.videoFastHardwareSeek,
        AppState.heicAutoDecode,
        AppState.heicMaxDim,
        AppState.excelAllowOverviewZoom,
        AppState.excelAutoFitOnOpen,
        AppState.officeOpenInEdit,
        AppState.wordPrintLayout,
        AppState.autoSaveOffice,
        AppState.excelDirectionMode,
        AppState.archiveDefaultExtractMode,
        AppState.archiveOpenFolderAfterExtract,
        AppState.archiveAvoidDoubleFolder,
        AppState.filePrefsRev,
        PdfTabsSession.tabs,
        PdfTabsSession.recentlyClosed,
        TrashManager.instance.items,
        index,
        indexRefreshing,
        storageVolumes,
      ]),
      builder: (_, _) {
        final q = _query.trim().toLowerCase();
        final tab1 = _generalSections(context);
        final tab2 = _navigationSections(context);
        final tab3 = _accessAndSpeedSections(context);
        final tab4 = _pdfAndStylusSections(context);
        final tab5 = _mediaOfficeArchiveSections(context);
        final tab6 = _dataAndAboutSections(context);
        final all = [...tab1, ...tab2, ...tab3, ...tab4, ...tab5, ...tab6];
        final filtered = q.isEmpty ? const <_SettingsSection>[] : all.where((s) => s.matches(q)).toList();

        return DefaultTabController(
          length: 6,
          child: Scaffold(
            appBar: AppBar(
              title: Text(t('settings')),
              bottom: PreferredSize(
                preferredSize: Size.fromHeight(q.isEmpty ? 102 : 56),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: tr('ابحث في جميع الإعدادات...', 'Search all settings...'),
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
                                },
                              )
                            : null,
                        isDense: true,
                        filled: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  if (q.isEmpty)
                    TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      tabs: [
                        Tab(icon: const Icon(Icons.palette_outlined, size: 18), text: tr('عام والمظهر', 'General')),
                        Tab(icon: const Icon(Icons.swap_vert_rounded, size: 18), text: tr('التنقل والتصفح', 'Navigation')),
                        Tab(icon: const Icon(Icons.speed_rounded, size: 18), text: tr('الأداء و Android/data', 'Access & Speed')),
                        Tab(icon: const Icon(Icons.picture_as_pdf_rounded, size: 18), text: tr('PDF والقلم', 'PDF & S Pen')),
                        Tab(icon: const Icon(Icons.widgets_outlined, size: 18), text: tr('الوسائط والأوفيس', 'Media & Office')),
                        Tab(icon: const Icon(Icons.info_outline_rounded, size: 18), text: tr('البيانات وحول', 'Data & About')),
                      ],
                    ),
                ]),
              ),
            ),
            body: q.isNotEmpty
                ? (filtered.isEmpty
                    ? Center(child: Text(tr('لا توجد إعدادات مطابقة لبحثك', 'No matching settings found')))
                    : AppScrollbar(
                        storageKey: 'settings_search',
                        builder: (_, sc) => ListView(
                          controller: sc,
                          padding: const EdgeInsets.only(top: 6, bottom: 28),
                          children: [for (final s in filtered) s.child],
                        ),
                      ))
                : TabBarView(children: [
                    _buildTabScroll('general', tab1),
                    _buildTabScroll('navigation', tab2),
                    _buildTabScroll('access_speed', tab3),
                    _buildTabScroll('pdf_stylus', tab4),
                    _buildTabScroll('media_office', tab5),
                    _buildTabScroll('data_about', tab6),
                  ]),
          ),
        );
      },
    );
  }
}
