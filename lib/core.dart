import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

enum FType { pdf, image, video, audio, office, code, archive, book, apk, other }

const _ext = <FType, List<String>>{
  FType.pdf: ['pdf'],
  FType.image: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'tif', 'tiff', 'ico', 'tga'],
  FType.video: ['mp4', 'mkv', 'avi', 'mov', 'webm', '3gp'],
  FType.audio: ['mp3', 'wav', 'aac', 'm4a', 'ogg', 'flac'],
  FType.office: ['doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx'],
  FType.code: ['txt', 'json', 'xml', 'md', 'html', 'css', 'js', 'dart', 'csv', 'log'],
  FType.archive: ['zip', 'rar', '7z', 'tar', 'gz'],
  FType.book: ['epub'],
  FType.apk: ['apk'],
};

FType typeOf(String path) {
  final e = p.extension(path).replaceFirst('.', '').toLowerCase();
  for (final en in _ext.entries) {
    if (en.value.contains(e)) return en.key;
  }
  return FType.other;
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
  FInfo(this.path, this.size, this.modified);
  String get name => p.basename(path);
  FType get type => typeOf(path);
}

const root = '/storage/emulated/0';

/// Shared file index across all screens.
final index = ValueNotifier<List<FInfo>?>(null);

Future<void> loadIndex() async {
  index.value = null;
  index.value = await compute(scanAll, root);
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
List<FInfo> scanAll(String dir) {
  final out = <FInfo>[];
  void walk(Directory d) {
    try {
      for (final e in d.listSync(followLinks: false)) {
        final n = p.basename(e.path);
        if (n.startsWith('.')) continue;
        if (e is Directory) {
          if (e.path == '$root/Android') continue;
          walk(e);
        } else if (e is File && typeOf(e.path) != FType.other) {
          final s = e.statSync();
          out.add(FInfo(e.path, s.size, s.modified));
        }
      }
    } catch (_) {}
  }

  walk(Directory(dir));
  return out;
}

enum SortBy { name, date, size, type }

List<T> sortItems<T>(List<T> l, SortBy s, bool asc, String Function(T) name,
    DateTime Function(T) date, int Function(T) size, FType Function(T) type) {
  final r = [...l];
  r.sort((a, b) {
    final c = switch (s) {
      SortBy.name => name(a).toLowerCase().compareTo(name(b).toLowerCase()),
      SortBy.date => date(a).compareTo(date(b)),
      SortBy.size => size(a).compareTo(size(b)),
      SortBy.type => type(a).index.compareTo(type(b).index),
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
  static final confirmCommands = ValueNotifier<bool>(false);
  static final scrollbarAlways = ValueNotifier<bool>(false);
  static final filesGridView = ValueNotifier<bool>(false);
  static final showHiddenFiles = ValueNotifier<bool>(false);
  static const defaultEditToolsOrder = <String>[
    'pan', 'select', 'text', 'pen', 'highlight', 'whiteout', 'eraser', 'shape', 'sign', 'stamp',
  ];
  static const defaultPdfMenuOrder = <String>[
    'annotate', 'organize', 'extract', 'watermark', 'numbers', 'split',
    'compress', 'images', 'unlock', 'panel', 'night', 'goto', 'bookmark',
    'tts', 'fav', 'share', 'tools',
  ];
  static const defaultPdfHubOrder = <String>[
    'annotate', 'organize', 'merge', 'split', 'compress', 'images',
    'from_img', 'watermark', 'numbers', 'extract', 'unlock',
  ];
  static final editToolsOrder = ValueNotifier<List<String>>([...defaultEditToolsOrder]);
  static final pdfMenuOrder = ValueNotifier<List<String>>([...defaultPdfMenuOrder]);
  static final pdfHubOrder = ValueNotifier<List<String>>([...defaultPdfHubOrder]);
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
    confirmCommands.value = prefs.getBool('confirmCommands') ?? false;
    scrollbarAlways.value = prefs.getBool('scrollbarAlways') ?? false;
    filesGridView.value = prefs.getBool('filesGridView') ?? false;
    showHiddenFiles.value = prefs.getBool('showHiddenFiles') ?? false;
    editToolsOrder.value = _normalizeOrder(prefs.getStringList('editToolsOrder'), defaultEditToolsOrder);
    pdfMenuOrder.value = _normalizeOrder(prefs.getStringList('pdfMenuOrder'), defaultPdfMenuOrder);
    pdfHubOrder.value = _normalizeOrder(prefs.getStringList('pdfHubOrder'), defaultPdfHubOrder);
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

  static void setEditToolsOrder(List<String> ids) {
    final norm = _normalizeOrder(ids, defaultEditToolsOrder);
    editToolsOrder.value = norm;
    prefs.setStringList('editToolsOrder', norm);
  }

  static void resetEditToolsOrder() {
    editToolsOrder.value = [...defaultEditToolsOrder];
    prefs.remove('editToolsOrder');
  }

  static void setPdfMenuOrder(List<String> ids) {
    final norm = _normalizeOrder(ids, defaultPdfMenuOrder);
    pdfMenuOrder.value = norm;
    prefs.setStringList('pdfMenuOrder', norm);
  }

  static void resetPdfMenuOrder() {
    pdfMenuOrder.value = [...defaultPdfMenuOrder];
    prefs.remove('pdfMenuOrder');
  }

  static void setPdfHubOrder(List<String> ids) {
    final norm = _normalizeOrder(ids, defaultPdfHubOrder);
    pdfHubOrder.value = norm;
    prefs.setStringList('pdfHubOrder', norm);
  }

  static void resetPdfHubOrder() {
    pdfHubOrder.value = [...defaultPdfHubOrder];
    prefs.remove('pdfHubOrder');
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
}

bool get isAr => AppState.lang.value == 'ar';
String tr(String ar, String en) => isAr ? ar : en;

const _s = {
  'ar': {
    'home': 'الرئيسية', 'files': 'الملفات', 'favs': 'المفضلة', 'settings': 'الإعدادات',
    'recent': 'آخر الملفات', 'categories': 'التصنيفات', 'search': 'بحث...',
    'empty': 'لا توجد ملفات', 'theme': 'المظهر', 'system': 'النظام', 'light': 'فاتح',
    'dark': 'داكن', 'language': 'اللغة', 'lock': 'قفل التطبيق (بصمة/PIN)',
    'name': 'الاسم', 'date': 'التاريخ', 'size': 'الحجم', 'type': 'النوع',
    'asc': 'تصاعدي', 'perm': 'نحتاج صلاحية الوصول لكل الملفات', 'grant': 'منح الصلاحية',
    'unlock': 'افتح القفل', 'soon': 'سيتم دعم هذا النوع في المرحلة القادمة',
    'share': 'مشاركة', 'night': 'وضع ليلي', 'goto': 'اذهب لصفحة', 'page': 'الصفحة',
    'pdf': 'PDF', 'image': 'صور', 'video': 'فيديو', 'audio': 'صوتيات', 'office': 'Office',
    'code': 'نصوص وكود', 'archive': 'مضغوطة', 'book': 'كتب', 'apk': 'APK', 'other': 'أخرى',
    'rotate': 'تدوير', 'slideshow': 'عرض سلايد', 'ok': 'موافق', 'cancel': 'إلغاء',
  },
  'en': {
    'home': 'Home', 'files': 'Files', 'favs': 'Favorites', 'settings': 'Settings',
    'recent': 'Recent files', 'categories': 'Categories', 'search': 'Search...',
    'empty': 'No files', 'theme': 'Theme', 'system': 'System', 'light': 'Light',
    'dark': 'Dark', 'language': 'Language', 'lock': 'App lock (biometric/PIN)',
    'name': 'Name', 'date': 'Date', 'size': 'Size', 'type': 'Type',
    'asc': 'Ascending', 'perm': 'All-files access permission is required', 'grant': 'Grant',
    'unlock': 'Unlock', 'soon': 'This type will be supported in the next phase',
    'share': 'Share', 'night': 'Night mode', 'goto': 'Go to page', 'page': 'Page',
    'pdf': 'PDF', 'image': 'Images', 'video': 'Video', 'audio': 'Audio', 'office': 'Office',
    'code': 'Text & code', 'archive': 'Archives', 'book': 'Books', 'apk': 'APK', 'other': 'Other',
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
    'doc' || 'docx' => tr('مستند Word', 'Word Document'),
    'xls' || 'xlsx' => tr('جدول Excel', 'Excel Spreadsheet'),
    'ppt' || 'pptx' => tr('عرض PowerPoint', 'PowerPoint Presentation'),
    'rtf' => tr('مستند نص منسق RTF', 'Rich Text Document'),
    'jpg' || 'jpeg' => tr('صورة JPEG', 'JPEG Image'),
    'png' => tr('صورة PNG', 'PNG Image'),
    'webp' => tr('صورة WebP', 'WebP Image'),
    'gif' => tr('صورة متحركة GIF', 'GIF Image'),
    'bmp' => tr('صورة BMP', 'BMP Image'),
    'tif' || 'tiff' => tr('صورة TIFF', 'TIFF Image'),
    'ico' => tr('أيقونة ICO', 'ICO Icon'),
    'tga' => tr('صورة TGA', 'TGA Image'),
    'mp4' || 'mkv' || 'avi' || 'mov' || 'webm' || '3gp' =>
      '${tr('فيديو', 'Video')} (${ext.toUpperCase()})',
    'mp3' || 'wav' || 'aac' || 'm4a' || 'ogg' || 'flac' =>
      '${tr('ملف صوتي', 'Audio')} (${ext.toUpperCase()})',
    'zip' || 'rar' || '7z' || 'tar' || 'gz' =>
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

/// Reusable scrollbar with its own ScrollController (safe inside IndexedStack)
/// honoring AppState.scrollbarAlways (auto-hide on scroll vs always visible).
class AppScrollbar extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller) builder;
  const AppScrollbar({required this.builder, super.key});

  @override
  State<AppScrollbar> createState() => _AppScrollbarState();
}

class _AppScrollbarState extends State<AppScrollbar> {
  final _ctrl = ScrollController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppState.scrollbarAlways,
      builder: (_, always, _) => Scrollbar(
        controller: _ctrl,
        interactive: true,
        thickness: 6,
        radius: const Radius.circular(8),
        thumbVisibility: always,
        trackVisibility: always,
        child: widget.builder(context, _ctrl),
      ),
    );
  }
}

