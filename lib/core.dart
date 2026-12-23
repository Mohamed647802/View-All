import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

enum FType { pdf, image, video, audio, office, code, archive, book, apk, other }

const _ext = <FType, List<String>>{
  FType.pdf: ['pdf'],
  FType.image: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'],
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

/// App-wide persisted state.
class AppState {
  static late SharedPreferences prefs;
  static final theme = ValueNotifier<ThemeMode>(ThemeMode.system);
  static final lang = ValueNotifier<String>('ar');
  static final lock = ValueNotifier<bool>(false);
  static final favs = ValueNotifier<List<String>>([]);
  static final recents = ValueNotifier<List<String>>([]);
  static final sortBy = ValueNotifier<SortBy>(SortBy.date);
  static final asc = ValueNotifier<bool>(false);

  static Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    theme.value = ThemeMode.values[prefs.getInt('theme') ?? 0];
    lang.value = prefs.getString('lang') ?? 'ar';
    lock.value = prefs.getBool('lock') ?? false;
    favs.value = prefs.getStringList('favs') ?? [];
    recents.value = prefs.getStringList('recents') ?? [];
    sortBy.value = SortBy.values[prefs.getInt('sort') ?? 1];
    asc.value = prefs.getBool('asc') ?? false;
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
