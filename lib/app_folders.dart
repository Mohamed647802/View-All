import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'core.dart';
import 'file_manager.dart';
import 'main.dart';

/// Describes a logical app folder grouping (e.g., WhatsApp, Telegram, Downloads).
class AppFolderDef {
  final String id;
  final String titleAr;
  final String titleEn;
  final Color color;
  final IconData icon;
  final bool pinned;
  final String? packageHint;

  const AppFolderDef({
    required this.id,
    required this.titleAr,
    required this.titleEn,
    required this.color,
    required this.icon,
    this.pinned = false,
    this.packageHint,
  });

  String get title => tr(titleAr, titleEn);
}

class AppSourceMatch {
  final AppFolderDef def;
  final String subBucket;
  const AppSourceMatch(this.def, this.subBucket);
}

class AppFolderBucket {
  final AppFolderDef def;
  final List<FInfo> files;
  AppFolderBucket(this.def, this.files);

  int get totalBytes => files.fold<int>(0, (acc, f) => acc + f.size);
}

class FriendlyFolderInfo {
  final String title;
  final String? badge;
  final Color? color;
  final IconData? icon;
  const FriendlyFolderInfo({required this.title, this.badge, this.color, this.icon});
}

const kPresetAppFolders = <String, AppFolderDef>{
  'whatsapp': AppFolderDef(
    id: 'whatsapp',
    titleAr: 'واتساب',
    titleEn: 'WhatsApp',
    color: Color(0xFF25D366),
    icon: Icons.chat_bubble_rounded,
    pinned: true,
    packageHint: 'com.whatsapp',
  ),
  'whatsapp_business': AppFolderDef(
    id: 'whatsapp_business',
    titleAr: 'واتساب للأعمال',
    titleEn: 'WA Business',
    color: Color(0xFF00897B),
    icon: Icons.storefront_rounded,
    packageHint: 'com.whatsapp.w4b',
  ),
  'telegram': AppFolderDef(
    id: 'telegram',
    titleAr: 'تيليجرام',
    titleEn: 'Telegram',
    color: Color(0xFF0088CC),
    icon: Icons.send_rounded,
    pinned: true,
    packageHint: 'org.telegram.messenger',
  ),
  'facebook_messenger': AppFolderDef(
    id: 'facebook_messenger',
    titleAr: 'فيسبوك وماسنجر',
    titleEn: 'Messenger & FB',
    color: Color(0xFF1877F2),
    icon: Icons.forum_rounded,
  ),
  'instagram': AppFolderDef(
    id: 'instagram',
    titleAr: 'إنستجرام',
    titleEn: 'Instagram',
    color: Color(0xFFE1306C),
    icon: Icons.camera_enhance_rounded,
  ),
  'tiktok': AppFolderDef(
    id: 'tiktok',
    titleAr: 'تيك توك',
    titleEn: 'TikTok',
    color: Color(0xFF1E293B),
    icon: Icons.music_video_rounded,
  ),
  'snapchat': AppFolderDef(
    id: 'snapchat',
    titleAr: 'سناب شات',
    titleEn: 'Snapchat',
    color: Color(0xFFD97706),
    icon: Icons.bolt_rounded,
  ),
  'downloads': AppFolderDef(
    id: 'downloads',
    titleAr: 'التحميلات',
    titleEn: 'Downloads',
    color: Color(0xFF2563EB),
    icon: Icons.download_rounded,
    pinned: true,
  ),
  'bluetooth_share': AppFolderDef(
    id: 'bluetooth_share',
    titleAr: 'البلوتوث والمشاركة',
    titleEn: 'Bluetooth & Share',
    color: Color(0xFF4F46E5),
    icon: Icons.bluetooth_rounded,
  ),
  'camera_screenshots': AppFolderDef(
    id: 'camera_screenshots',
    titleAr: 'الكاميرا ولقطات الشاشة',
    titleEn: 'Camera & Captures',
    color: Color(0xFF7C3AED),
    icon: Icons.photo_camera_rounded,
  ),
  'office_scanners': AppFolderDef(
    id: 'office_scanners',
    titleAr: 'المستندات والماسح',
    titleEn: 'Docs & Scanners',
    color: Color(0xFF0D9488),
    icon: Icons.document_scanner_rounded,
  ),
};

const _knownPackages = <String, (String ar, String en, Color color, IconData icon)>{
  'com.viber.voip': ('فايبر', 'Viber', Color(0xFF7360F2), Icons.call_rounded),
  'org.thoughtcrime.securesms': ('سيجنال', 'Signal', Color(0xFF3A76F0), Icons.security_rounded),
  'com.discord': ('ديسكورد', 'Discord', Color(0xFF5865F2), Icons.headset_mic_rounded),
  'com.twitter.android': ('إكس (تويتر)', 'X (Twitter)', Color(0xFF0F172A), Icons.tag_rounded),
  'com.x.android': ('إكس (تويتر)', 'X (Twitter)', Color(0xFF0F172A), Icons.tag_rounded),
  'com.imo.android.imoim': ('إيمو', 'IMO', Color(0xFF0284C7), Icons.videocam_rounded),
  'jp.naver.line.android': ('لاين', 'LINE', Color(0xFF06C755), Icons.chat_rounded),
  'com.reddit.frontpage': ('ريديت', 'Reddit', Color(0xFFFF4500), Icons.forum_outlined),
  'com.pinterest': ('بينترست', 'Pinterest', Color(0xFFE60023), Icons.push_pin_rounded),
  'com.linkedin.android': ('لينكدإن', 'LinkedIn', Color(0xFF0A66C2), Icons.work_rounded),
  'com.intsig.camscanner': ('كام سكانر', 'CamScanner', Color(0xFF14B8A6), Icons.document_scanner_rounded),
  'com.adobe.scan.android': ('أدوبي سكان', 'Adobe Scan', Color(0xFFDC2626), Icons.document_scanner_rounded),
  'com.microsoft.office.officehubrow': ('أوفيس', 'Microsoft Office', Color(0xFFD83B01), Icons.description_rounded),
  'com.google.android.apps.docs': ('جوجل درايف', 'Google Drive', Color(0xFF1A73E8), Icons.add_to_drive_rounded),
  'cn.wps.moffice_eng': ('WPS Office', 'WPS Office', Color(0xFFE11D48), Icons.description_outlined),
};

const _dynamicColors = <Color>[
  Color(0xFF0284C7),
  Color(0xFF7C3AED),
  Color(0xFF059669),
  Color(0xFFD97706),
  Color(0xFFDB2777),
  Color(0xFF4F46E5),
  Color(0xFF0D9488),
  Color(0xFFEA580C),
];

String _subBucketForWhatsApp(String low) {
  if (low.contains('voice notes')) return tr('الرسائل الصوتية', 'Voice Notes');
  if (low.contains('sent')) return tr('المرسلة', 'Sent');
  if (low.contains('documents')) return tr('المستندات', 'Documents');
  if (low.contains('images')) return tr('الصور', 'Images');
  if (low.contains('video')) return tr('الفيديو', 'Video');
  if (low.contains('audio')) return tr('الصوتيات', 'Audio');
  if (low.contains('animated gifs') || low.contains('stickers')) {
    return tr('متحركة وملصقات', 'GIFs & Stickers');
  }
  if (low.contains('statuses')) return tr('الحالات', 'Statuses');
  return tr('ملفات أخرى', 'Other');
}

String _subBucketForTelegram(String low) {
  if (low.contains('telegram documents') || low.contains('/download/telegram')) {
    return tr('المستندات والتحميلات', 'Documents');
  }
  if (low.contains('telegram images') || low.contains('/pictures/telegram') || low.contains('/dcim/telegram')) {
    return tr('الصور', 'Images');
  }
  if (low.contains('telegram video') || low.contains('/movies/telegram')) {
    return tr('الفيديو', 'Video');
  }
  if (low.contains('telegram audio') || low.contains('/music/telegram')) {
    return tr('الصوتيات', 'Audio');
  }
  if (low.contains('/documents/telegram')) {
    return tr('المستندات', 'Documents');
  }
  return tr('ملفات أخرى', 'Other');
}

String _prettifyPkgOrDir(String raw) {
  final parts = raw.split('.').where((s) => s.isNotEmpty).toList();
  String pick = parts.isNotEmpty ? parts.last : raw;
  const generic = {'android', 'app', 'apps', 'mobile', 'client', 'messenger', 'lite', 'free', 'pro', 'main'};
  if (parts.length >= 2 && generic.contains(pick.toLowerCase())) {
    pick = parts[parts.length - 2];
  }
  final words = pick.replaceAll(RegExp(r'[_-]+'), ' ').trim().split(' ');
  return words.map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
}

/// Classifies any absolute file/folder path into its branded App Folder source if recognized.
AppSourceMatch? classifyAppSource(String path) {
  final norm = path.replaceAll('\\', '/');
  final low = norm.toLowerCase();

  // 1. WhatsApp Business MUST be checked before WhatsApp
  if (low.contains('/android/media/com.whatsapp.w4b/') ||
      (low.contains('/android/media/com.whatsapp.w4b') && low.endsWith('com.whatsapp.w4b')) ||
      low.contains('/whatsapp business/') ||
      low.endsWith('/whatsapp business')) {
    return AppSourceMatch(kPresetAppFolders['whatsapp_business']!, _subBucketForWhatsApp(low));
  }

  // 2. WhatsApp
  if (low.contains('/android/media/com.whatsapp/') ||
      low.endsWith('/android/media/com.whatsapp') ||
      low.contains('/whatsapp/') ||
      low.endsWith('/whatsapp')) {
    return AppSourceMatch(kPresetAppFolders['whatsapp']!, _subBucketForWhatsApp(low));
  }

  // 3. Telegram (official + popular clients)
  if (low.contains('/android/media/org.telegram.') ||
      low.contains('/android/media/org.thunderdog.challegram') ||
      low.contains('/android/media/tw.nekomimi.nekogram') ||
      low.contains('/telegram/') ||
      low.endsWith('/telegram')) {
    return AppSourceMatch(kPresetAppFolders['telegram']!, _subBucketForTelegram(low));
  }

  // 4. Facebook & Messenger
  if (low.contains('/android/media/com.facebook.') ||
      low.contains('/pictures/messenger/') ||
      low.contains('/pictures/facebook/') ||
      low.contains('/movies/messenger/') ||
      low.contains('/movies/facebook/') ||
      low.contains('/download/facebook/') ||
      low.endsWith('/messenger') ||
      low.endsWith('/facebook')) {
    final sub = low.contains('messenger') ? tr('ماسنجر', 'Messenger') : tr('فيسبوك', 'Facebook');
    return AppSourceMatch(kPresetAppFolders['facebook_messenger']!, sub);
  }

  // 5. Instagram
  if (low.contains('/android/media/com.instagram.') ||
      low.contains('/pictures/instagram/') ||
      low.contains('/movies/instagram/') ||
      low.contains('/dcim/instagram/') ||
      low.endsWith('/instagram')) {
    return AppSourceMatch(kPresetAppFolders['instagram']!, tr('وسائط إنستجرام', 'Media'));
  }

  // 6. TikTok
  if (low.contains('/android/media/com.zhiliaoapp.musically') ||
      low.contains('/android/media/com.ss.android.ugc.') ||
      low.contains('/movies/tiktok/') ||
      low.contains('/pictures/tiktok/') ||
      low.endsWith('/tiktok')) {
    return AppSourceMatch(kPresetAppFolders['tiktok']!, tr('فيديوهات وصور', 'Media'));
  }

  // 7. Snapchat
  if (low.contains('/android/media/com.snapchat.android') ||
      low.contains('/pictures/snapchat/') ||
      low.contains('/movies/snapchat/') ||
      low.endsWith('/snapchat')) {
    return AppSourceMatch(kPresetAppFolders['snapchat']!, tr('وسائط سناب', 'Media'));
  }

  // 8. Bluetooth & Share tools
  if (low.contains('/bluetooth/') ||
      low.contains('/quick share/') ||
      low.contains('/nearby share/') ||
      low.contains('/shareit/') ||
      low.contains('/xender/') ||
      low.endsWith('/bluetooth') ||
      low.endsWith('/quick share')) {
    final sub = low.contains('quick share') || low.contains('nearby share')
        ? tr('المشاركة السريعة', 'Quick Share')
        : low.contains('shareit')
            ? 'SHAREit'
            : low.contains('xender')
                ? 'Xender'
                : tr('بلوتوث', 'Bluetooth');
    return AppSourceMatch(kPresetAppFolders['bluetooth_share']!, sub);
  }

  // 9. Camera & Screenshots
  if (low.contains('/dcim/camera/') ||
      low.contains('/dcim/screenshots/') ||
      low.contains('/pictures/screenshots/') ||
      low.contains('/dcim/screenrecorder/') ||
      low.contains('/movies/screen recordings/') ||
      low.endsWith('/dcim/camera') ||
      low.endsWith('/screenshots')) {
    final sub = low.contains('screenshot')
        ? tr('لقطات الشاشة', 'Screenshots')
        : low.contains('screenrecord') || low.contains('screen recording')
            ? tr('تسجيل الشاشة', 'Screen Recordings')
            : tr('الكاميرا', 'Camera');
    return AppSourceMatch(kPresetAppFolders['camera_screenshots']!, sub);
  }

  // 10. Dynamic auto-discovery for any other app inside /Android/media/<pkg>/
  final mediaMatch = RegExp(r'/android/media/([^/]+)', caseSensitive: false).firstMatch(norm);
  if (mediaMatch != null) {
    final pkg = mediaMatch.group(1)!;
    final lowPkg = pkg.toLowerCase();
    final known = _knownPackages[lowPkg];
    final colorIdx = lowPkg.hashCode.abs() % _dynamicColors.length;
    final def = AppFolderDef(
      id: 'pkg:$lowPkg',
      titleAr: known?.$1 ?? _prettifyPkgOrDir(pkg),
      titleEn: known?.$2 ?? _prettifyPkgOrDir(pkg),
      color: known?.$3 ?? _dynamicColors[colorIdx],
      icon: known?.$4 ?? Icons.apps_rounded,
      packageHint: pkg,
    );
    final parentName = p.basename(p.dirname(norm));
    return AppSourceMatch(def, parentName == pkg ? tr('الملفات', 'Files') : parentName);
  }

  // 11. Office & Scanners
  if (low.contains('/view all/') ||
      low.contains('/documents/') ||
      low.contains('/camscanner/') ||
      low.contains('/adobe/') ||
      low.contains('/wps/') ||
      low.endsWith('/view all') ||
      low.endsWith('/documents')) {
    final sub = low.contains('/view all')
        ? 'View All'
        : low.contains('/camscanner')
            ? 'CamScanner'
            : low.contains('/wps')
                ? 'WPS'
                : tr('المستندات', 'Documents');
    return AppSourceMatch(kPresetAppFolders['office_scanners']!, sub);
  }

  // 12. Downloads (checked after app-specific Download/Telegram etc.)
  if (low.contains('/download/') ||
      low.contains('/downloads/') ||
      low.endsWith('/download') ||
      low.endsWith('/downloads')) {
    return AppSourceMatch(kPresetAppFolders['downloads']!, tr('التحميلات', 'Downloads'));
  }

  // 13. Other app subfolders inside Pictures/<App> or Movies/<App>
  final mediaSubMatch = RegExp(r'/(?:pictures|movies|dcim)/([^/]+)/', caseSensitive: false).firstMatch(norm);
  if (mediaSubMatch != null) {
    final subDir = mediaSubMatch.group(1)!;
    final lowSub = subDir.toLowerCase();
    if (!{'camera', 'screenshots', 'thumbnails', '.thumbnails', 'screenrecorder', 'restored', 'raw'}.contains(lowSub)) {
      final colorIdx = lowSub.hashCode.abs() % _dynamicColors.length;
      final def = AppFolderDef(
        id: 'appdir:$lowSub',
        titleAr: subDir,
        titleEn: subDir,
        color: _dynamicColors[colorIdx],
        icon: Icons.folder_special_rounded,
      );
      return AppSourceMatch(def, subDir);
    }
  }

  return null;
}

List<FInfo>? _gfaCacheFiles;
int _gfaCacheLen = -1;
bool _gfaCachePinned = true;
String _gfaCacheLang = '';
List<AppFolderBucket>? _gfaCacheResult;

/// Groups scanned files into ordered AppFolderBuckets (pinned apps first, then by count).
/// Memoized by list identity + length + lang for O(1) UI rebuilds.
List<AppFolderBucket> groupFilesByApp(List<FInfo> files, {bool includeEmptyPinned = true}) {
  final curLang = AppState.lang.value;
  if (_gfaCacheResult != null &&
      identical(files, _gfaCacheFiles) &&
      files.length == _gfaCacheLen &&
      includeEmptyPinned == _gfaCachePinned &&
      curLang == _gfaCacheLang) {
    return _gfaCacheResult!;
  }
  final map = <String, List<FInfo>>{};
  final defs = <String, AppFolderDef>{};
  for (final f in files) {
    final match = classifyAppSource(f.path);
    if (match == null) continue;
    defs.putIfAbsent(match.def.id, () => match.def);
    map.putIfAbsent(match.def.id, () => []).add(f);
  }
  if (includeEmptyPinned) {
    for (final def in kPresetAppFolders.values) {
      if (def.pinned) {
        defs.putIfAbsent(def.id, () => def);
        map.putIfAbsent(def.id, () => []);
      }
    }
  }
  const orderPinned = [
    'whatsapp',
    'whatsapp_business',
    'telegram',
    'facebook_messenger',
    'instagram',
    'tiktok',
    'snapchat',
    'downloads',
    'bluetooth_share',
    'camera_screenshots',
    'office_scanners',
  ];
  final buckets = [for (final e in map.entries) AppFolderBucket(defs[e.key]!, e.value)];
  buckets.sort((a, b) {
    final ai = orderPinned.indexOf(a.def.id);
    final bi = orderPinned.indexOf(b.def.id);
    if (a.files.isNotEmpty != b.files.isNotEmpty) {
      return a.files.isNotEmpty ? -1 : 1;
    }
    if (ai >= 0 && bi >= 0) return ai.compareTo(bi);
    if (ai >= 0) return -1;
    if (bi >= 0) return 1;
    return b.files.length.compareTo(a.files.length);
  });
  _gfaCacheFiles = files;
  _gfaCacheLen = files.length;
  _gfaCachePinned = includeEmptyPinned;
  _gfaCacheLang = curLang;
  _gfaCacheResult = buckets;
  return buckets;
}

/// Returns friendly display title and branded badge for cryptic app folder paths.
FriendlyFolderInfo friendlyFolderDisplay(String dirPath) {
  final m = classifyAppSource('$dirPath/');
  if (m != null && dirPath.toLowerCase().contains('/android/media/')) {
    return FriendlyFolderInfo(
      title: '${m.def.title} • ${m.subBucket}',
      badge: m.def.title,
      color: m.def.color,
      icon: m.def.icon,
    );
  }
  if (m != null && (m.def.id == 'whatsapp' || m.def.id == 'whatsapp_business' || m.def.id == 'telegram')) {
    return FriendlyFolderInfo(
      title: '${m.def.title} • ${m.subBucket}',
      badge: m.def.title,
      color: m.def.color,
      icon: m.def.icon,
    );
  }
  return FriendlyFolderInfo(title: p.basename(dirPath));
}

/// Returns the first existing primary path for a preset app folder, if any.
String? primaryPathForApp(AppFolderDef def) {
  final vols = storageVolumes.value;
  for (final v in vols) {
    if (def.packageHint != null) {
      final cand = p.join(v.path, 'Android', 'media', def.packageHint!);
      if (Directory(cand).existsSync()) return cand;
    }
    if (def.id == 'whatsapp') {
      final cand = p.join(v.path, 'WhatsApp');
      if (Directory(cand).existsSync()) return cand;
    } else if (def.id == 'telegram') {
      for (final rel in ['Telegram', p.join('Download', 'Telegram')]) {
        final cand = p.join(v.path, rel);
        if (Directory(cand).existsSync()) return cand;
      }
    } else if (def.id == 'downloads') {
      final cand = p.join(v.path, 'Download');
      if (Directory(cand).existsSync()) return cand;
    }
  }
  return null;
}

// ───────────────────────── Visual Branded Folder Thumbnail ─────────────────────────

class AppFolderThumbnail extends StatelessWidget {
  final AppFolderDef def;
  final int count;
  final double size;
  const AppFolderThumbnail({required this.def, required this.count, this.size = 54, super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [def.color.withValues(alpha: 0.9), def.color.withValues(alpha: 0.72)],
            ),
            borderRadius: BorderRadius.circular((size * 0.24).clamp(10, 18)),
            boxShadow: [
              BoxShadow(
                color: def.color.withValues(alpha: 0.28),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Icon(def.icon, color: Colors.white, size: size * 0.50),
        ),
        Positioned(
          bottom: -2,
          right: -2,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: def.color, width: 1.4),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: (size * 0.19).clamp(9.5, 11.5),
                color: def.color,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

// ───────────────────────── Helper: Link Extra App Folder ─────────────────────────

Future<void> addCustomAppFolderDialog(BuildContext context) async {
  const ch = MethodChannel('com.viewall/files');
  final mode = await showModalBottomSheet<String>(
    context: context,
    builder: (b) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Icon(Icons.create_new_folder_rounded, color: Colors.blue),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('ربط مجلد تطبيق إضافي', 'Link extra app folder'), style: const TextStyle(fontSize: 16))),
          ]),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.folder_open_rounded, color: Colors.blue),
          title: Text(tr('اختيار مجلد من ذاكرة الهاتف / SD', 'Pick folder from storage / SD')),
          onTap: () => Navigator.pop(b, 'internal'),
        ),
        ListTile(
          leading: const Icon(Icons.security_rounded, color: Colors.teal),
          title: Text(tr('منتقي النظام (SAF) للمجلدات الخاصة', 'System folder picker (SAF)')),
          onTap: () => Navigator.pop(b, 'saf'),
        ),
        if (AppState.extraScanDirs.value.isNotEmpty) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(tr('المجلدات المضافة يدوياً:', 'Linked folders:'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ),
          ),
          for (final d in AppState.extraScanDirs.value)
            ListTile(
              dense: true,
              leading: const Icon(Icons.folder_rounded, size: 19),
              title: Text(p.basename(d), maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(d, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5)),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red, size: 19),
                onPressed: () {
                  AppState.removeExtraScanDir(d);
                  loadIndex(silent: true);
                  Navigator.pop(b);
                },
              ),
            ),
        ],
      ]),
    ),
  );
  if (mode == null || !context.mounted) return;
  String? picked;
  if (mode == 'internal') {
    picked = await pickDestinationFolderDialog(context);
  } else {
    try {
      picked = await ch.invokeMethod<String>('pickSafFolderCopy');
    } catch (_) {}
  }
  if (picked != null && picked.isNotEmpty && context.mounted) {
    AppState.addExtraScanDir(picked);
    await loadIndex();
    if (context.mounted) {
      notifyCmd(context, tr('تم ربط المجلد وفحص ملفاته بنجاح', 'Folder linked & indexed'), icon: Icons.check_circle);
    }
  }
}

// ───────────────────────── Home / Files / Category Strips ─────────────────────────

class HomeAppFoldersSection extends StatelessWidget {
  final List<FInfo> allFiles;
  const HomeAppFoldersSection(this.allFiles, {super.key});

  @override
  Widget build(BuildContext context) {
    final buckets = groupFilesByApp(allFiles, includeEmptyPinned: true);
    if (buckets.isEmpty) return const SizedBox.shrink();
    final preview = buckets.take(10).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
        child: Row(children: [
          Expanded(
            child: Text(
              tr('مجلدات التطبيقات (واتساب • تيليجرام • وغيرها)', 'App Folders (WhatsApp • Telegram • More)'),
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllAppFoldersScreen())),
            child: Text(tr('عرض الكل', 'See all')),
          ),
        ]),
      ),
      SizedBox(
        height: 112,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          itemCount: preview.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final b = preview[i];
            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AppFolderViewerScreen(def: b.def)),
              ),
              child: Container(
                width: 96,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: b.def.color.withValues(alpha: 0.35)),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  AppFolderThumbnail(def: b.def, count: b.files.length, size: 48),
                  const SizedBox(height: 6),
                  Text(
                    b.def.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  Text(
                    b.files.isEmpty ? tr('فارغ', 'Empty') : fmtSize(b.totalBytes),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 9.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class FilesAppShortcutsStrip extends StatelessWidget {
  final List<FInfo> allFiles;
  const FilesAppShortcutsStrip(this.allFiles, {super.key});

  @override
  Widget build(BuildContext context) {
    final buckets = groupFilesByApp(allFiles, includeEmptyPinned: true).take(10).toList();
    if (buckets.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: buckets.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          if (i == buckets.length) {
            return ActionChip(
              avatar: const Icon(Icons.apps_rounded, size: 16),
              label: Text(tr('كل التطبيقات', 'All apps'), style: const TextStyle(fontSize: 11.5)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AllAppFoldersScreen())),
            );
          }
          final b = buckets[i];
          return ActionChip(
            avatar: Icon(b.def.icon, size: 15, color: b.def.color),
            label: Text('${b.def.title} (${b.files.length})', style: const TextStyle(fontSize: 11.5)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => AppFolderViewerScreen(def: b.def)),
            ),
          );
        },
      ),
    );
  }
}

class CategoryAppFoldersStrip extends StatelessWidget {
  final List<FInfo> categoryFiles;
  final FType category;
  const CategoryAppFoldersStrip({required this.categoryFiles, required this.category, super.key});

  @override
  Widget build(BuildContext context) {
    final buckets = groupFilesByApp(categoryFiles, includeEmptyPinned: false);
    if (buckets.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: buckets.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final b = buckets[i];
          return ActionChip(
            avatar: Icon(b.def.icon, size: 16, color: b.def.color),
            label: Text('${b.def.title} (${b.files.length})', style: const TextStyle(fontSize: 11.5)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => AppFolderViewerScreen(def: b.def, initialType: category)),
            ),
          );
        },
      ),
    );
  }
}

// ───────────────────────── All App Folders Screen ─────────────────────────

class AllAppFoldersScreen extends StatelessWidget {
  const AllAppFoldersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([index, AppState.lang, AppState.extraScanDirs]),
      builder: (_, _) {
        final all = index.value;
        final buckets = all == null ? <AppFolderBucket>[] : groupFilesByApp(all, includeEmptyPinned: true);
        final wide = isWideScreen(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(tr('مجلدات التطبيقات والمصادر', 'App Folders & Sources')),
            actions: [
              IconButton(
                tooltip: tr('ربط مجلد تطبيق إضافي', 'Link extra app folder'),
                icon: const Icon(Icons.add_link_rounded),
                onPressed: () => addCustomAppFolderDialog(context),
              ),
              IconButton(
                tooltip: tr('تحديث', 'Refresh'),
                icon: const Icon(Icons.refresh),
                onPressed: () => loadIndex(),
              ),
            ],
          ),
          body: all == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: loadIndex,
                  child: AppScrollbar(
                    builder: (_, sc) {
                      if (wide) {
                        return GridView.builder(
                          controller: sc,
                          padding: const EdgeInsets.all(12),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisExtent: 92,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                          itemCount: buckets.length,
                          itemBuilder: (_, i) => _AppBucketCard(buckets[i]),
                        );
                      }
                      return ListView.separated(
                        controller: sc,
                        padding: const EdgeInsets.all(12),
                        itemCount: buckets.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _AppBucketCard(buckets[i]),
                      );
                    },
                  ),
                ),
        );
      },
    );
  }
}

class _AppBucketCard extends StatelessWidget {
  final AppFolderBucket bucket;
  const _AppBucketCard(this.bucket);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = bucket;
    final typeCounts = <FType, int>{};
    for (final f in b.files) {
      typeCounts[f.type] = (typeCounts[f.type] ?? 0) + 1;
    }
    final topTypes = typeCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final summary = topTypes.take(3).map((e) => '${t(e.key.name)} ${e.value}').join(' • ');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => AppFolderViewerScreen(def: b.def)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            AppFolderThumbnail(def: b.def, count: b.files.length, size: 54),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(b.def.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5)),
                const SizedBox(height: 2),
                Text(
                  b.files.isEmpty
                      ? tr('لا توجد ملفات مكتشفة بعد — اضغط لإدارة المسار', 'No files discovered yet — tap to inspect')
                      : '${fmtSize(b.totalBytes)}${summary.isNotEmpty ? ' • $summary' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
              ]),
            ),
            const Icon(Icons.chevron_left, color: Colors.grey),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Single App Folder Viewer Screen ─────────────────────────

class AppFolderViewerScreen extends StatefulWidget {
  final AppFolderDef def;
  final FType? initialType;
  const AppFolderViewerScreen({required this.def, this.initialType, super.key});

  @override
  State<AppFolderViewerScreen> createState() => _AppFolderViewerScreenState();
}

class _AppFolderViewerScreenState extends State<AppFolderViewerScreen> {
  late FType? _typeFilter = widget.initialType;
  String? _subFilter;
  String _query = '';
  bool _searching = false;
  int _selectTrigger = 0;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([index, AppState.lang, AppState.sortBy, AppState.asc, AppState.filesGridView, fileManagerRev]),
      builder: (_, _) {
        final all = index.value ?? const <FInfo>[];
        final matched = <(FInfo file, String sub)>[];
        for (final f in all) {
          final m = classifyAppSource(f.path);
          if (m != null && m.def.id == widget.def.id) {
            matched.add((f, m.subBucket));
          }
        }
        final typeCounts = <FType, int>{};
        final subCounts = <String, int>{};
        for (final it in matched) {
          typeCounts[it.$1.type] = (typeCounts[it.$1.type] ?? 0) + 1;
          subCounts[it.$2] = (subCounts[it.$2] ?? 0) + 1;
        }
        final q = _query.trim().toLowerCase();
        final filtered = matched.where((it) {
          if (_typeFilter != null && it.$1.type != _typeFilter) return false;
          if (_subFilter != null && it.$2 != _subFilter) return false;
          if (q.isNotEmpty && !it.$1.name.toLowerCase().contains(q)) return false;
          return true;
        }).map((it) => it.$1).toList();

        final availableTypes = FType.values.where((ft) => (typeCounts[ft] ?? 0) > 0).toList();
        final subKeys = subCounts.keys.toList()..sort();
        final rawPath = primaryPathForApp(widget.def);
        final isGrid = AppState.filesGridView.value;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: widget.def.color.withValues(alpha: 0.14),
            title: _searching
                ? TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                    onChanged: (v) => setState(() => _query = v),
                  )
                : Row(children: [
                    Icon(widget.def.icon, color: widget.def.color, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${widget.def.title} (${matched.length})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ]),
            leading: _searching
                ? IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() {
                      _searching = false;
                      _query = '';
                      _searchCtrl.clear();
                    }),
                  )
                : null,
            actions: [
              IconButton(
                tooltip: t('search'),
                icon: const Icon(Icons.search),
                onPressed: () => setState(() => _searching = !_searching),
              ),
              IconButton(
                tooltip: tr('تحديد متعدد', 'Multi-select'),
                icon: const Icon(Icons.checklist_rtl_rounded),
                onPressed: () => setState(() => _selectTrigger++),
              ),
              IconButton(
                tooltip: isGrid ? tr('عرض قائمة', 'List view') : tr('عرض شبكة', 'Grid view'),
                icon: Icon(isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded),
                onPressed: () => AppState.setFilesGridView(!isGrid),
              ),
              sortButton(),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'open_dir' && rawPath != null) {
                    clearCategoryFilters();
                    curDir.value = rawPath;
                    tabIdx.value = 1;
                    Navigator.popUntil(context, (r) => r.isFirst);
                  } else if (v == 'link') {
                    addCustomAppFolderDialog(context);
                  } else if (v == 'refresh') {
                    loadIndex();
                  } else if (v == 'thumb') {
                    showThumbSizeSheet(context);
                  }
                },
                itemBuilder: (_) => [
                  if (rawPath != null)
                    PopupMenuItem(value: 'open_dir', child: Text(tr('فتح المجلد الفعلي', 'Open raw folder'))),
                  PopupMenuItem(value: 'link', child: Text(tr('ربط مجلد إضافي لهذا التطبيق', 'Link extra folder'))),
                  PopupMenuItem(value: 'thumb', child: Text(tr('حجم الصور المصغّرة', 'Thumbnail size'))),
                  PopupMenuItem(value: 'refresh', child: Text(tr('تحديث الفهرس', 'Refresh scan'))),
                ],
              ),
            ],
          ),
          body: Column(children: [
            if (availableTypes.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 4, left: 2),
                      child: ChoiceChip(
                        label: Text('${tr('الكل', 'All')} (${matched.length})', style: const TextStyle(fontSize: 12)),
                        selected: _typeFilter == null,
                        onSelected: (_) => setState(() => _typeFilter = null),
                      ),
                    ),
                    for (final ft in availableTypes)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          avatar: Icon(iconOf(ft), size: 15, color: colorOf(ft)),
                          label: Text('${t(ft.name)} (${typeCounts[ft]})', style: const TextStyle(fontSize: 12)),
                          selected: _typeFilter == ft,
                          onSelected: (_) => setState(() => _typeFilter = ft),
                        ),
                      ),
                  ],
                ),
              ),
            if (subKeys.length > 1)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 4, left: 2),
                      child: FilterChip(
                        label: Text(tr('كل الأقسام', 'All sections'), style: const TextStyle(fontSize: 11.5)),
                        selected: _subFilter == null,
                        onSelected: (_) => setState(() => _subFilter = null),
                      ),
                    ),
                    for (final sk in subKeys)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: FilterChip(
                          label: Text('$sk (${subCounts[sk]})', style: const TextStyle(fontSize: 11.5)),
                          selected: _subFilter == sk,
                          onSelected: (_) => setState(() => _subFilter = _subFilter == sk ? null : sk),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: matched.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          AppFolderThumbnail(def: widget.def, count: 0, size: 72),
                          const SizedBox(height: 14),
                          Text(
                            tr('لم يتم العثور على ملفات لـ ${widget.def.title} في المسارات القياسية أو Android/media.',
                                'No files found for ${widget.def.title} in standard paths or Android/media.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                          const SizedBox(height: 14),
                          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                            FilledButton.icon(
                              icon: const Icon(Icons.refresh),
                              label: Text(tr('إعادة الفحص', 'Rescan')),
                              onPressed: () => loadIndex(),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.add_link_rounded),
                              label: Text(tr('ربط مجلد مخصص', 'Link custom folder')),
                              onPressed: () => addCustomAppFolderDialog(context),
                            ),
                          ]),
                        ]),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: loadIndex,
                      child: SelectableFileList(
                        filtered,
                        showOpenLocation: true,
                        showVolumeFilter: true,
                        externalSelectTrigger: _selectTrigger,
                      ),
                    ),
            ),
          ]),
        );
      },
    );
  }
}
