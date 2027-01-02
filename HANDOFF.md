# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2027-01-02
> **الإصدار الحالي:** `v2.3.0+14` (`ViewAll-v2.3.apk`)
> **الحالة:** اكتمل إصدار **`v2.3.0+14`** بجميع المتطلبات الجديدة: (1) **مركز الإعدادات المبوّب والبحث السريع (`lib/settings_hub.dart` — 6 تبويبات)** مع تحكم منفصل في كل ميزة من `v2.1` و`v2.2` و`v2.3`، (2) **الوصول الكامل لمجلدات `Android/data` و`Android/obb` عبر جميع الصلاحيات وSAF (`lib/saf_data_access.dart`)** مدمجاً مباشرة في متصفح الملفات والإعدادات، (3) **تبويبات PDF متعددة ودائمة (`lib/pdf_tabs_session.dart` + `PdfWorkspaceScreen`)** تحفظ كل ملفات PDF المفتوحة عند الخروج بالرجوع مع شريط استئناف سريع وإغلاق فردي وتثبيت وتقسيم شاشة وإعادة فتح المغلق، (4) **محرك الأرشيف الاحترافي الأصلي (`ArchiveEngine.kt` + `lib/archive_suite.dart`)** بضغطة واحدة لفك الضغط إلى مجلد جديد، ودعم `ZIP (AES-256)` و`7z` و`RAR4` (ورسالة واضحة لـ `RAR5`) و`TAR/GZ/BZ2/XZ` واختبار السلامة والإنشاء المتقدم، (5) **تسريع مشغّل الفيديو والبيانات والتصفح** (عزل مؤقت التقدم `_posNotifier` عن `Texture`، نقل `MediaPlayer` لخيط خلفي `mediaExecutor`، `SEEK_CLOSEST_SYNC`، تحميل المجلدات في Isolate غير حاجب، وفحص تفاضلي `quickDeltaRefresh` + `IndexedCatalog`)، (6) **شريط تمرير سهل السحب مع خيار يمين/يسار** واختيار مكان شريط التنقل الرئيسي (`أسفل` / `جانبي يمين` / `جانبي يسار`)، و(7) **تصغير كامل لملفات Office وخصوصاً Excel حتى `15%`** مع أزرار `الجدول ككل` و`كل الأعمدة` وPinch-to-Zoom وشبكة معاينة صفحات Word وفرز شرائح PowerPoint.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `2.3.0+14` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ومدير ومنشئ ملفات شامل لجميع الأنواع (الهاتف + SD + USB + SAF + `Android/data` و`Android/obb` و`Android/media`)، مع حزمة PDF بتبويبات متعددة دائمة، حزمة Office كاملة، محرك أرشيف أصلي، دعم قلم S Pen وحفظ ذري متدفق |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** (مع تحجيم مرن `80%..145%`) — أيقونة **View All** + لون مجلدات مخصّص + زر `+` إنشاء مدمج + مركز إعدادات مبوّب من 6 تبويبات مع بحث |
| **مستودع GitHub** | https://github.com/Mohamed647802/View-All (خاص `Private` — الفرع الرئيسي `main` — المالك `Mohamed647802`) |
| **مجلد إصدارات Google Drive** | [View All - Releases & Handoff](https://drive.google.com/drive/folders/11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x) (Folder ID: `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`) |
| **معرّف ملف `HANDOFF.md` على Drive** | [`1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL`](https://docs.google.com/document/d/1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL/edit?usp=drivesdk&ouid=116513029641891143139&rtpof=true&sd=true) (يُحدَّث نفس الملف عبر `gdrive mutate update` بعد كل نسخة) |
| **مجلد حفظ المخرجات داخل الهاتف** | `/storage/emulated/0/View All` (مع اختيار أي مجلد آخر أو SD/USB/SAF عبر `pickSaveLocationDialog`) |

### سجل نسخ الـ APK المرفوعة على Google Drive

| النسخة | اسم الملف | Git Commit | الحجم | Drive File ID | رابط التحميل / العرض | الحالة |
| --- | --- | --- | --- | --- | --- | --- |
| `v1.0` (Phase 1) | `ViewAll-phase1.apk` | `07b0019` | `73.3 MB` (`73,315,114` B) | `1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts` | https://drive.google.com/file/d/1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts/view?usp=drivesdk | مرفوعة على Drive |
| `v1.1` (Phase 1b) | `ViewAll-phase1b.apk` | `0e02eb5` | `78.8 MB` (`78,821,330` B) | `13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd` | https://drive.google.com/file/d/13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd/view?usp=drivesdk | مرفوعة على Drive |
| `v1.2.0+3` | `ViewAll-v1.2.apk` | `522ac79` | `80.6 MB` (`80,637,177` B) | `1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_` | https://drive.google.com/file/d/1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_/view?usp=drivesdk | مرفوعة على Drive |
| `v1.3.0+4` | `ViewAll-v1.3.apk` | `a714f81` | `82.3 MB` (`82,307,605` B) | `1SfESSy_KR_0iitiOHF6BY_3qszO5t2YD` | https://drive.google.com/file/d/1SfESSy_KR_0iitiOHF6BY_3qszO5t2YD/view?usp=drivesdk | مرفوعة على Drive |
| `v1.4.0+5` | `ViewAll-v1.4.apk` | `6d5f61a` | `87.5 MB` (`87,512,871` B) | `1WsUCnncrJxGgWsNMIeKmMpkx_-kIRlQn` | https://drive.google.com/file/d/1WsUCnncrJxGgWsNMIeKmMpkx_-kIRlQn/view?usp=drivesdk | مرفوعة على Drive |
| `v1.5.0+6` | `ViewAll-v1.5.apk` | `0015923` | `90.2 MB` (`90,174,258` B) | `1Tu7jkIP5a94Oh_LaAzrQgLKiveF11WwG` | https://drive.google.com/file/d/1Tu7jkIP5a94Oh_LaAzrQgLKiveF11WwG/view?usp=drivesdk | مرفوعة على Drive |
| `v1.6.0+7` | `ViewAll-v1.6.apk` | `7359f1b` | `91.2 MB` (`91,241,658` B) | `1EFnEqzElPbpVoGZmUOkLjxvDM9CLY30W` | https://drive.google.com/file/d/1EFnEqzElPbpVoGZmUOkLjxvDM9CLY30W/view?usp=drivesdk | مرفوعة على Drive |
| `v1.7.0+8` | `ViewAll-v1.7.apk` | `b543c16` | `91.3 MB` (`91,286,190` B) | `1iNqiuikadTvgw7acSeumFXxmAtkKmiV-` | https://drive.google.com/file/d/1iNqiuikadTvgw7acSeumFXxmAtkKmiV-/view?usp=drivesdk | مرفوعة على Drive |
| `v1.8.0+9` | `ViewAll-v1.8.apk` | `4c810fe` | `92.3 MB` (`92,303,090` B) | `1E0cmgiCblzmC8vgE7ftX_fJKnX88cjim` | https://drive.google.com/file/d/1E0cmgiCblzmC8vgE7ftX_fJKnX88cjim/view?usp=drivesdk | مرفوعة على Drive |
| `v1.9.0+10` | `ViewAll-v1.9.apk` | `76030fd` | `132.3 MB` (`132,296,327` B) | `1Gn-dpw3gC79nDc2ZYTdNA376pbWg6xbM` | https://drive.google.com/file/d/1Gn-dpw3gC79nDc2ZYTdNA376pbWg6xbM/view?usp=drivesdk | مرفوعة على Drive |
| `v2.0.0+11` | `ViewAll-v2.0.apk` | `d67c1f6` | `133.8 MB` (`133,840,291` B) | `11StNrYfnG8bLKcsI7UVKaA4lONQ3301J` | https://drive.google.com/file/d/11StNrYfnG8bLKcsI7UVKaA4lONQ3301J/view?usp=drivesdk | مرفوعة على Drive |
| `v2.1.0+12` | `ViewAll-v2.1.apk` | `284facb` | `134.1 MB` (`134,087,503` B) | `1nOgwe5dUc5vkaax8HBkyAk-u6FfM3-Up` | https://drive.google.com/file/d/1nOgwe5dUc5vkaax8HBkyAk-u6FfM3-Up/view?usp=drivesdk | مرفوعة على Drive |
| `v2.2.0+13` | `ViewAll-v2.2.apk` | `d378653` | `134.1 MB` (`134,103,887` B) | `1OpByUExO600eMhuJwMtAlsVPBzG7y7_7` | https://drive.google.com/file/d/1OpByUExO600eMhuJwMtAlsVPBzG7y7_7/view?usp=drivesdk | مرفوعة على Drive |
| `v2.3.0+14` (الحالية) | `ViewAll-v2.3.apk` | `3fb4617` | `135.8 MB` (`135,794,969` B) | `1TCbQg-UnKYNRreTYFtsiiDK1Iche2pVq` | https://drive.google.com/file/d/1TCbQg-UnKYNRreTYFtsiiDK1Iche2pVq/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

> **ملاحظة:** ملفات `.apk` مستبعدة من مستودع GitHub عبر `.gitignore` بسبب حجمها الكبير؛ تُحفظ جميع نسخها في مجلد Google Drive أعلاه، بينما يُحفظ الكود والخطوط ونماذج OCR والأيقونات ووثيقة `HANDOFF.md` على GitHub.

---

## 2. بيئة التطوير والحزم المثبتة (Toolchain & Dependencies)

### البيئة الأساسية
- **Flutter:** `3.50.0` (channel `stable`)
- **Dart SDK:** `^3.14.0`
- **Java:** OpenJDK `21` (`21.0.13.0.3`)
- **Android SDK:** `/opt/android-sdk` — Platforms: `android-34`, `android-35`, `android-36` — CMake: `3.22.1`
- **Android Gradle (`android/app/build.gradle.kts`):** `compileSdk` = `36` (`flutter.compileSdkVersion`), **`minSdk = maxOf(flutter.minSdkVersion, 26)`**, `targetSdk` مرتبطة بـ `flutter.*` — `JVM_17` — مرآة Google GCS Maven Central (`https://maven-central.storage-download.googleapis.com/maven2/`) — قواعد R8 في `android/app/proguard-rules.pro` (شاملة `zip4j`, `commons-compress`, `xz`, `brotli`, `junrar`, `slf4j`, `java.beans`, `JP2`).
- **مكتبات الأرشيف الأصلية (Gradle `v2.3`):** `net.lingala.zip4j:zip4j:2.11.5`, `org.apache.commons:commons-compress:1.26.1`, `org.tukaani:xz:1.9`, `org.brotli:dec:0.1.2`, `com.github.junrar:junrar:7.5.5`.
- **المسار المحلي للمشروع:** `/home/antigravity/view_all`

### الحزم في `pubspec.yaml`

| الحزمة | الإصدار | الغرض |
| --- | --- | --- |
| `material_ui` | `^1.1.0` | مكونات Material UI المضافة من قالب Flutter 3.50 |
| `cupertino_icons` | `^1.0.8` | أيقونات Cupertino |
| `pdfrx` | `^3.8.2` | عرض PDF، أوضاع العرض/الورق، الروابط التفاعلية، التعديل فوق الصفحات، البحث، الفهرس، واستخراج النص |
| `pdf` *(جديد v1.9)* | `^3.14.0` | توليد ملفات PDF متجهية عربية/إنجليزية (تحويل Office/Code/CSV/MD/HTML/EPUB، إنشاء PDF فارغ/مسطر/مربعات/منقّط، وملخص التعليقات) |
| `flutter_tesseract_ocr` *(جديد v1.9)* | `^0.4.32` | التعرف الضوئي أوفلاين (`Tesseract 4` مع `psm: 3`) لاستخراج النص العربي/الإنجليزي وطبقة `HOCR` القابلة للبحث |
| `shared_preferences` | `^2.5.6` | حفظ الإعدادات، المفضلة، آخر الملفات، تبويبات PDF المفتوحة، آخر صفحة/فصل، العلامات المرجعية، المجلدات المثبّتة والحديثة، وترتيب الأدوات |
| `path_provider` | `^2.1.7` | مسارات التخزين |
| `permission_handler` | `^12.0.1` | صلاحية الوصول لكل الملفات (**مثبّتة على `^12.0.1` لأن الإصدار `13.x` يتطلب `compileSdk 37`**) |
| `share_plus` | `^13.3.1` | مشاركة الملفات (مفرد ومتعدد) |
| `local_auth` | `^3.0.4` | قفل التطبيق بالبصمة أو PIN/نمط الجهاز |
| `path` | `^1.9.1` | التعامل مع المسارات والامتدادات |
| `intl` | `^0.20.3` | دعم التنسيقات واللغة |
| `photo_view` | `^0.15.0` | عرض الصور وتكبيرها بسلاسة |
| `image` | `^4.14.0` | معالجة الصور وتحويل الصيغ وتعديلات التدوير/القلب/القص/الحجم وفلاتر الماسح الضوئي |
| `archive` | `^4.8.0` | بناء/قراءة `DOCX`/`XLSX`/`PPTX`/`EPUB` |
| `xml` *(ترقية v1.9)* | `^7.0.1` | تحليل ملفات XML داخل `Office` و`EPUB` (مطلوب لـ `pdf ^3.14.0`) |
| `html` | `^0.15.7` | استخراج نص فصول الكتب الإلكترونية `EPUB` و`HTML` وتحليل `HOCR` |
| **`com.tom-roush:pdfbox-android`** *(أندرويد أصلي v1.9)* | `2.0.27.0` | المحرك المتجهي `PdfProEngine.kt`: طبقة `__viewall_layer_v2.json`، التسطيح، تشفير `AES-256`، `AcroForms`، Metadata، قص الهوامش، OCR، والطمس الأمني |
| **`zip4j` + `commons-compress` + `xz` + `brotli` + `junrar`** *(أندرويد أصلي v2.3)* | انظر أعلاه | المحرك الأصلي للأرشيف `ArchiveEngine.kt` (`ZIP AES-256`, `7z`, `RAR4`, `TAR/GZ/BZ2/XZ`, اختبار السلامة، وإنشاء أرشيف متقدم) |
| `flutter_lints` (dev) | `^6.0.0` | قواعد تحليل الكود |

### الأصول والخطوط (`assets/`)
- **`assets/app_icon.png`**: أيقونة **View All** المخصصة داخل التطبيق (`256×256`).
- **`assets/tessdata/`** *(جديد v1.9)*: نماذج OCR الأوفلاين (`ara.traineddata` `1.43 MB`، `eng.traineddata` `4.11 MB`) + `assets/tessdata_config.json`.
- **الأيقونات الأصلية (`android/app/src/main/res/`):** `mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` + `ic_launcher_round.png` + `ic_launcher_foreground.png` + `mipmap-anydpi-v26/ic_launcher.xml` + `ic_launcher_round.xml` + `drawable/ic_launcher_background.xml`.
- **الخطوط المضمّنة (`assets/fonts/`):** `Tajawal` (الواجهة + PDF عريض) + `Cairo` (PDF عادي), `Amiri`, `Almarai`, `Changa`, `ReemKufi`, `ArefRuqaa`, `IBMPlexSansArabic`.

### القنوات الأصلية (`MainActivity.kt`, `PdfProEngine.kt`, `ArchiveEngine.kt`)
- **`com.viewall/archive`** *(جديد v2.3 — `ArchiveEngine.kt`)*: `inspectArchive`, `extractArchive`, `extractSingleToTemp`, `testArchive`, `createArchive`, `cancelArchiveJob`, وبث التقدم `onProgress`.
- **`com.viewall/pdf_pro`** *(v1.9)*: `loadEmbeddedLayer`, `saveVectorAnnotations`, `flattenPdf`, `encryptPdf`, `getMetadata`, `setMetadata`, `getFormFields`, `fillFormFields`, `cropPages`, `resetCrop`, `embedOcrSearchableLayer`, `applyTrueRedaction`, `printPdf` (`PrintManager`), `openExternalUri`, و`captureCameraPhoto`.
- **`com.viewall/tts`**: القراءة الصوتية الأصلية.
- **`com.viewall/intent`**: استقبال `ACTION_VIEW` و`ACTION_SEND` (بما فيها `*/*`).
- **`com.viewall/media`**: مشغّل فيديو/صوت أصلي على خيط خلفي `mediaExecutor` مع دعم `fast` seek (`SEEK_CLOSEST_SYNC` / `SEEK_CLOSEST` على API 26+) + `volume` + `captureFrame`.
- **`com.viewall/apk`**: فحص (`inspect`) وتثبيت (`install`) حزم APK عبر `FileProvider`.
- **`com.viewall/files`**: `getThumbnail`, `openWith`, `mediaInfo`, `storageInfo`, `listVolumes`, `saveViaSystemPicker`, `listMediaStoreFiles` (مع دعم `modifiedAfterSec` للتحديث التفاضلي Delta), `pickVisualImage`, `pickSafFolderCopy`, **`decodeHeicToJpg`**, ومجموعة **`Android/data` & SAF** *(جديد v2.3)*: `getFullAccessStatus`, `listAndroidDataTargets`, `requestSafTreeForPath`, `openSystemDocumentsUi`, `listPersistedSafTrees`, `releaseSafTree`, `listSafChildren`, `materializeSafDocument`, `safCreateFolder`, `safDeleteDocument`, `safRenameDocument`, `safCopyToLocal`, `safUploadFromLocal`.

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

#### خريطة الملفات الجديدة والمحدّثة في `v2.3.0+14`
- **`android/app/src/main/kotlin/com/viewall/view_all/ArchiveEngine.kt`** *(جديد v2.3)*: محرك الأرشيف الأصلي (`com.viewall/archive`) مع دعم `ZIP (AES-256/ZipCrypto)`، `7z`، `RAR4` (مع خطأ منظّم `RAR5_OR_ENCRYPTED`)، `TAR`/`TGZ`/`TBZ2`/`TXZ`/`GZ`/`BZ2`/`XZ`، حماية Zip-Slip، سياسات التعارض، ومنع المجلد المزدوج.
- **`lib/archive_suite.dart`** *(جديد v2.3)*: `ProArchiveViewerScreen` بمسارات breadcrumbs، بحث، فرز، تحديد متعدد، فك ضغط بضغطة واحدة إلى مجلد جديد، حوار فك ضغط مخصّص، اختبار سلامة الأرشيف، وحوار إنشاء أرشيف متقدم (`showCreateArchiveDialog`).
- **`lib/pdf_tabs_session.dart`** *(جديد v2.3)*: مدير جلسات تبويبات PDF الدائم (`PdfTabsSession` — حفظ في `SharedPreferences` بمفاتيح `va_open_pdf_tabs_v1` / `va_active_pdf_tab_v1` / `va_closed_pdf_tabs_v1` مع التثبيت، إعادة الترتيب، وإعادة فتح المغلق).
- **`lib/saf_data_access.dart`** *(جديد v2.3)*: `FullAccessStatus`, `PersistedSafTree`, `AndroidDataTarget`, `SafTreeBrowserScreen`, `AndroidDataHubView` (مضمّنة داخل تبويب الملفات عند فتح مجلد مقيّد)، و`AndroidDataExplorerScreen`.
- **`lib/settings_hub.dart`** *(جديد v2.3)*: `TabbedSettingsView` — مركز إعدادات من **6 تبويبات** مع شريط بحث فوري عبر جميع الإعدادات وتحكم منفصل في كل ميزة من `v2.1` و`v2.2` و`v2.3`.
- **`lib/viewers.dart`**: `PdfWorkspaceScreen` (LRU keep-alive `IndexedStack` + شريط تبويبات مع `✕` وتثبيت وتقسيم شاشة وإعادة فتح المغلق + حفظ كل التبويبات المفتوحة عند الخروج بالرجوع) و`OpenPdfTabsBanner`.
- **`lib/core.dart`**: `IndexedCatalog` (`currentCatalog()` بـ O(1))، `quickDeltaRefresh` (`modifiedAfterSec`)، `scanAllVolumesParallel`، `clearIndexDiskCache`، مقبض `AppScrollbar` السهل مع اختيار الجهة (`يمين` / `يسار` / `تلقائي`) والحجم وفقاعة `%`، ومفاتيح `AppState` الجديدة مع `resetAllSettingsToDefaults()`.
- **`lib/excel_suite.dart` & `lib/word_ppt_suite.dart`**: تصغير `Excel` حتى `15%` + `Fit Whole Sheet` / `Fit All Columns` + Pinch-to-Zoom + شرائح نسب، تصغير `Word` (`25%..250%`) + شبكة صفحات مصغّرة، وشبكة فرز وتكبير شرائح `PowerPoint` (`30%..200%`).
- **`lib/other_viewers.dart`**: عزل مؤقت تقدم الفيديو `_posNotifier` لمنع إعادة بناء `Texture` كل 300ms + `fast` seek + تفويض `ArchiveViewerScreen` إلى `ProArchiveViewerScreen`.
- **`lib/main.dart`**: استبدال `SettingsTab` بـ `TabbedSettingsView`، تحديث تفاضلي تلقائي عند العودة للتطبيق (`WidgetsBindingObserver`)، اختيار مكان شريط التنقل الرئيسي (`أسفل` / `جانبي يمين` / `جانبي يسار`)، `_listDirRawIsolate` غير الحاجب، اختصارات `Android/data` و`Android/obb` و`Android/media`، `OpenPdfTabsBanner`، وربط `selectionPreviewEnabled` و`pinScrollOnSelect` و`asyncFolderCounts`.

### خريطة الملفات الجديدة والمحدّثة في `v2.0.0+11`
- **`lib/app_folders.dart`** *(جديد v2.0)*: تعريف `kPresetAppFolders` (11 مجلداً مصنّفاً تشمل واتساب، واتساب للأعمال، تيليجرام، فيسبوك/ماسنجر، إنستجرام، تيك توك، سناب شات، التحميلات، البلوتوث، الكاميرا، والماسح) + اكتشاف ديناميكي لـ `/Android/media/<pkg>`، أيقونات ومصغّرات `AppFolderThumbnail`، أسماء ودّية `friendlyFolderDisplay`، حوار ربط مجلدات SAF `addCustomAppFolderDialog`، وواجهات `HomeAppFoldersSection`، `FilesAppShortcutsStrip`، `CategoryAppFoldersStrip`، `AllAppFoldersScreen`، و`AppFolderViewerScreen`.
- **`lib/office_parsers.dart`** *(جديد v2.0)*: محلّل Office متدفق غير حاجب (`parseRichOfficeFile({'path': ...})`) عبر `xml_events.dart` (يستخدم `.value` المتوافق مع `xml 7.x`) يدعم `XLSX`/`XLTX`/`ODS` (حتى `100k` صف)، `CSV`/`TSV` بكشف الفاصل تلقائياً، `DOCX`/`DOTX`/`ODT` مع استخراج الصور، `RTF` عربي (`\uN` + Windows-1256)، و`PPTX`/`POTX`/`ODP` مع الصور وملاحظات المتحدث + محرك صيغ `ExcelFormulaEngine` + بنّاءات حفظ غير متزامنة `buildRichXlsxBytes` / `buildRichDocxBytes` / `buildRichPptxBytes` (`0` استدعاءات `readAsBytesSync(`).
- **`lib/excel_suite.dart`** *(جديد v2.0)*: `VirtualSpreadsheetViewport` (تمرير فائق السرعة بـ `itemExtent` ثابت ومزامنة أفقية وتجميد العناوين والصف/العمود الأول) + `ExcelSuiteScreen` (قوالب بصيغ حية `SUM`/`AVERAGE`، شريط تبويبات `Home`/`Formulas`/`Data & View`، مربع الاسم و`fx`، تصفية تلقائية، فرز، أوراق متعددة، Undo/Redo، شريط إحصائيات، حفظ تلقائي، وتصدير PDF).
- **`lib/word_ppt_suite.dart`** *(جديد v2.0)*: `WordSuiteScreen` (محرر Word كسول بـ `ListView.builder`، خطوط وتنسيقات B/I/U/S وألوان وتظليل وأنماط عناوين ومحاذاة وجداول وصور أصلية وفواصل صفحات وتخطيط طباعة A4 ورأس/تذييل ومخطط مستند وبحث واستبدال وإحصائيات و4 سمات ورق وS Pen وTTS) + `PowerPointSuiteScreen` و`PresentationPlayerScreen` (لوحة `16:9`، شريط مصغّرات، 6 سمات، ملاحظات متحدث، مؤشر ليزر وحبر حي ومؤقت وتقديم تلقائي).
- **`android/app/src/main/AndroidManifest.xml` & `MainActivity.kt`**: إضافة `QUERY_ALL_PACKAGES` *(v2.3)*، وأنواع `dotx`/`xltx`/`potx`/`odt`/`ods`/`odp`/`tsv` لمرشحات `ACTION_VIEW`/`ACTION_SEND`/`octet-stream`، مع تنفيذ `listMediaStoreFiles` (بما فيها `modifiedAfterSec`)، `launchPickVisualImage`، `launchPickSafTree`، ومجموعة SAF/`Android/data` الكاملة (`reqGrantSafTree = 9046`)، و`mediaExecutor`/`ioExecutor`.
- **`lib/trash_manager.dart`** *(جديد v2.1)*: سلة المحذوفات المؤقتة (`RecentlyDeletedScreen`) مع الاستعادة والحذف النهائي ومدة الاحتفاظ.

### خريطة الملفات الأساسية السابقة (`v1.9.0+10` وما قبلها)
- **`android/app/src/main/kotlin/com/viewall/view_all/PdfProEngine.kt`**: المحرك الأصلي لـ `PDFBox-Android` (ذاكرة مدعومة بالقرص `setupTempFileOnly`) لتشغيل الحفظ المتجهي (`__viewall_layer_v2.json`), التسطيح, تشفير `AES-256`, `AcroForms`, Metadata, قص الهوامش, طبقة البحث `OCR`, الطمس الأمني الحقيقي, والطباعة المباشرة عبر `PrintManager`.
- **`lib/universal_save.dart`**: متصفح حفظ الملفات الشامل (`pickSaveLocationDialog` + `_SaveAsExplorerSheet`) مع دعم الهاتف/SD/USB/SAF، إنشاء/تسمية/تثبيت/حذف المجلدات الفارغة، البحث، معاينة الملفات، وحل التعارضات + `IncomingExternalFileBanner` و`ViewerQuickSaveButton` و`ViewerEssentialsPopupMenu`.
- **`lib/office_studio.dart`**: منشئ `OOXML` الأصلي، `createBlankPdfDialog` (فارغ/مسطر/مربعات/منقّط)، `UniversalFileViewerScreen` (لملفات `FType.other` بفحص magic + نص/HEX بصفحات `4 KB`)، و`showCreateNewHubSheet`.
- **`lib/pdf_pro_tools.dart`**, **`lib/pdf_ocr_scanner.dart`**, **`lib/doc_to_pdf.dart`**, **`lib/safe_save.dart`**, **`lib/stylus_support.dart`**, **`lib/tool_thumbs.dart`**, **`lib/pdf_editor.dart`**, **`lib/pdf_tools.dart`**, **`lib/file_manager.dart`**.

### مفاتيح `SharedPreferences`
| المفتاح | النوع | المعنى |
| --- | --- | --- |
| `theme` / `lang` / `lock` | `int` / `String` / `bool` | المظهر / اللغة (`ar` افتراضي) / قفل البصمة/PIN |
| `favs` / `recents` | `List<String>` | المفضلة / آخر 50 ملفاً |
| `sort` / `asc` | `int` / `bool` | معيار واتجاه الفرز |
| `scrollbarAlways` | `bool` | `false` مع الحركة (افتراضي) / `true` دائم الظهور |
| `filesGridView` / `showHiddenFiles` | `bool` | عرض قائمة/شبكة / إظهار الملفات المخفية |
| `fontScale` / `thumbSize` | `double` | معامل الخط (`0.80..1.45`) / حجم المصغّرة (`44..104 px`) |
| `hideThumbYellowBorder` / `cleanFolderIcon` | `bool` | إخفاء الإطار الأصفر / أيقونة مجلد بسيطة |
| `categoryByFolder` | `bool` | `true` تجميع الأقسام حسب المجلدات (افتراضي) / `false` مسطّح |
| `pdfBarDock` / `editBarDock` | `int` | موضع الشريطين (`0` فوق، `1` تحت، `2` يمين، `3` يسار) |
| `tapPdfFullscreen` | `bool` | إخفاء/إظهار أشرطة PDF بضغطة عادية (افتراضي `true`) |
| `hiddenEditTools` / `hiddenPdfMenuTools` / `hiddenPdfHubTools` | `List<String>` | الأدوات المخفية من كل لوحة |
| `folderColor` | `int` | قيمة ARGB للون المجلد المخصّص |
| `defaultStylusMode` / `stylusPalmRejection` / `stylusPressure` / `stylusSideButtonEraser` / `stylusHoverCursor` | `int` / `bool` | إعدادات قلم S Pen |
| `vectorPdfSave` | `bool` | الحفظ المتجهي غير المدمّر القابل لإعادة التحرير (افتراضي `true`) |
| `pdfViewLayout` / `pdfReadingTheme` | `int` | وضع عرض صفحات PDF وفلتر ورق القراءة |
| `pdfLockHorizontal` / `pdfTwoPageCover` | `bool` | قفل التمرير الأفقي / غلاف منفرد في وضع الصفحتين |
| `alwaysAskSaveDir` / `pinnedSaveDirs` / `recentSaveDirs` | `bool` / `List<String>` | إعدادات ومجلدات الحفظ الشامل |
| `epubCh:<path>` / `epubBm:<path>` | `int` / `List<String>` | آخر فصل مقروء والعلامات المرجعية للكتب `EPUB` |
| `createFabStyle` / `createFabShape` / `createFabPosition` *(v2.0)* | `int` | نمط وشكل وموضع زر الإنشاء السريع (`+`) |
| `officeOpenInEdit` / `wordPrintLayout` / `excelDirectionMode` / `autoSaveOffice` *(v2.0)* | `bool` / `int` | إعدادات حزمة Office |
| `extraScanDirs` *(v2.0)* | `List<String>` | المجلدات الإضافية المربوطة عبر SAF أو الإدخال اليدوي |
| `preserveScrollOnBack` / `showQuickJumpButtons` *(v2.1)* | `bool` | حفظ موضع التمرير / أزرار القفز لأعلى وآخر القائمة |
| `videoControlsLtr` / `videoNextAfterDelete` / `videoSeekSeconds` *(v2.1)* | `bool` / `int` | إعدادات مشغّل الفيديو |
| `useTrashOnDelete` / `trashRetentionDays` *(v2.1)* | `bool` / `int` | سلة المحذوفة مؤخراً ومدة الاحتفاظ |
| `scrollbarEnabled` / `scrollbarSide` / `scrollbarThumbScale` / `scrollbarShowBubble` *(جديد v2.3)* | `bool` / `int` / `double` | تحكم كامل في شريط التمرير السهل (يمين / يسار / حجم / فقاعة `%`) |
| `appNavPosition` / `quickJumpSide` *(جديد v2.3)* | `int` | مكان شريط التنقل الرئيسي (`0=تلقائي`, `1=أسفل`, `2=يمين`, `3=يسار`) وأزرار القفز |
| `selectionPreviewEnabled` / `pinScrollOnSelect` *(جديد v2.3)* | `bool` | زر المعاينة وتثبيت التمرير أثناء التحديد المتعدد |
| `includeAndroidDataInScan` / `fastStartupCache` / `autoRefreshOnResume` / `instantIncrementalRefresh` / `asyncFolderCounts` *(جديد v2.3)* | `bool` | نطاق `Android/data` وتحكم الكاش والتحديث التفاضلي |
| `parallelScanWorkers` / `thumbConcurrency` *(جديد v2.3)* | `int` | توازي الفحص (`1..6`) والمصغّرات (`2..8`) |
| `pdfMultiTabsEnabled` / `pdfRememberOpenTabs` / `pdfAlwaysShowTabBar` / `pdfShowOpenTabsBanner` / `pdfKeepAliveTabs` *(جديد v2.3)* | `bool` / `int` | تبويبات PDF المتعددة الدائمة |
| `va_open_pdf_tabs_v1` / `va_active_pdf_tab_v1` / `va_closed_pdf_tabs_v1` *(جديد v2.3)* | `String` | الجلسة المحفوظة لتبويبات PDF المفتوحة والمغلقة حديثاً |
| `videoDoubleTapSeek` / `videoFastHardwareSeek` *(جديد v2.3)* | `bool` | القفز بالضغط مرتين والتقديم السريع `SEEK_CLOSEST_SYNC` |
| `heicAutoDecode` / `heicMaxDim` *(جديد v2.3)* | `bool` / `int` | فك ترميز صور HEIC/HEIF والدقة القصوى (`1600`/`2560`/`4096`) |
| `excelAllowOverviewZoom` / `excelAutoFitOnOpen` *(جديد v2.3)* | `bool` | تصغير Excel حتى `15%` واحتواء الأعمدة تلقائياً عند الفتح |
| `archiveDefaultExtractMode` / `archiveOpenFolderAfterExtract` / `archiveAvoidDoubleFolder` *(جديد v2.3)* | `int` / `bool` | سلوك فك ضغط الأرشيف الافتراضي |
| `pdfSaveMode` / `autoSavePdf` / `confirmCommands` | `int` / `bool` | خيار حفظ PDF / الحفظ التلقائي / تأكيد الأوامر |
| `editToolsOrder` / `pdfMenuOrder` / `pdfHubOrder` | `List<String>` | ترتيب الأدوات المخصص |
| `pdfSaveFile:<path>` / `pg:<path>` / `bm:<path>` | `int` / `int` / `List<String>` | قواعد الملف / آخر صفحة / العلامات المرجعية |

---

## 4. سجل ما تم إنجازه بالتفصيل (اللي اتعمل)

- **`v1.0` (`ViewAll-phase1.apk` — commit `07b0019`):** هيكل Flutter، 4 تبويبات، متصفح ملفات وتصنيفات وفرز وبحث، عارض PDF وصور أساسي، قفل ببصمة/PIN.
- **`v1.1` (`ViewAll-phase1b.apk` — commit `0e02eb5`):** بحث داخل نص PDF، علامات مرجعية، مصغّرات وفهرس، ونسخة أولى من أدوات PDF.
- **`v1.2.0+3` (`ViewAll-v1.2.apk` — commit `522ac79`):** خط `Tajawal` Bold/ExtraBold، Undo/Redo، محرر PDF متكامل، منظم صفحات مع صفحة بيضاء وإدراج صور، TTS أصلي، علامة مائية، ترقيم صفحات، استخراج نص، محوّلات PDF↔صور بمصغّرات ومعاينة.
- **`v1.3.0+4` (`ViewAll-v1.3.apk` — commit `a714f81`):** التعديل المباشر متعدد الصفحات، اختيار بداية التعديل، كشف `View-Only` مع زر `إنشاء نسخة`، `ToolThumb`، شريط تمرير جانبي، أزرار فعلية في الواجهة، وأداة تحويل صيغ الصور.
- **`v1.4.0+5` (`ViewAll-v1.4.apk` — commit `6d5f61a`):** `Open With` / `Share` لكل أنواع الملفات، عوارض الفيديو/الصوت/Office/الكود/الأرشيف/EPUB/APK، 8 خطوط عربية/إنجليزية، صف دائم لـ `حجم الخط`، إعادة الضغط للرجوع للتصفح، إعادة ترتيب كل الأدوات، والحفظ التلقائي الصامت للـ PDF.
- **`v1.5.0+6` (`ViewAll-v1.5.apk` — commit `0015923`):** شريط التنقل الجانبي التلقائي مع خيار الإعدادات، مدير ملفات رسمي كامل، صور مصغّرة حقيقية لكل نوع ملف، وأيقونة تطبيق مخصصة.
- **`v1.6.0+7` (`ViewAll-v1.6.apk` — commit `7359f1b`):** دعم SD/USB والتحديد المتعدد الكامل، تصميم التابلت، تحجيم الخط (`80%..145%`) والمصغّرات (`44..104 px`)، تجميع الأقسام حسب المجلدات، تحريك أشرطة PDF للجهات الأربع، أداة الملاحظة الغنية (`ملاحظة`)، أداتا `إضافة صورة` و`إضافة صفحة`، إخفاء/إظهار الأدوات مع الترتيب، وملء الشاشة بضغطة على PDF.
- **`v1.7.0+8` (`ViewAll-v1.7.apk` — commit `b543c16`):** تصفّح كل الأقسام حسب مكان التخزين أولاً، إصلاح زر الرجوع والتنقل، عامل الفرز والفلترة `مكان الملف`، خيارات المصغّرات، وإعادة تصميم أيقونة التطبيق بدون العين.
- **`v1.8.0+9` (`ViewAll-v1.8.apk` — commit `4c810fe`):** منظومة قلم سامسونج تابلت الذكي (`S Pen`)، الحل الجذري لمشكلة الحفظ في الملفات الكبيرة (حفظ متدفق واستبدال ذري و`PdfEditJournal`)، وصورة المجلد الحقيقية مع منتقي لون المجلد.
- **`v1.9.0+10` (`ViewAll-v1.9.apk` — commit `76030fd`):** حزمة PDF الاحترافية الكاملة (المحاور الـ 5)، متصفح الحفظ الشامل (`lib/universal_save.dart`)، استوديو إنشاء `OOXML`/`PDF`/`ZIP` (`lib/office_studio.dart`)، وأساسيات كل قسم وعارض + عارض `UniversalFileViewerScreen` لملفات `FType.other`.
- **`v2.0.0+11` (`ViewAll-v2.0.apk` — commit `d67c1f6`):** زر الإنشاء السريع المدمج (`AppCreateFab`)، حزمة Office الكاملة المتدفقة (`office_parsers.dart`/`excel_suite.dart`/`word_ppt_suite.dart`)، واكتشاف مجلدات التطبيقات (`app_folders.dart`).
- **`v2.1.0+12` (`ViewAll-v2.1.apk` — commit `284facb`):** دعم HEIC/HEIF، حفظ موضع التصفح، تسريع الإقلاع بالكاش والفحص المتوازي، تطوير مشغل الفيديو (LTR افتراضي + دبل تاب 10 ثواني + التالي بعد الحذف)، تثبيت المكان ومعاينة الملف أثناء التحديد، المحذوفة مؤخراً (`lib/trash_manager.dart`)، وأزرار القفز لأعلى/أسفل.
- **`v2.2.0+13` (`ViewAll-v2.2.apk` — commit `d378653`):** إصلاح جذري لبطء وتقطيع تصفح القوائم (60/120 FPS)، إلغاء `setState()` من `AppScrollbar`، كاش عدّ غير متزامن (`_AsyncFolderCountCache`)، خرائط هاش O(1)، طابور مصغّرات LIFO، وعزل `RepaintBoundary`.
- **`v2.3.0+14` (`ViewAll-v2.3.apk` — commit `3fb4617` — الحالية):**
  1. **مركز الإعدادات المبوّب والبحث (`lib/settings_hub.dart`):** 6 تبويبات مرتّبة مع شريط بحث فوري وتحكم مستقل في كل خاصية من `v2.1` و`v2.2` و`v2.3` واستعادة الإعدادات الافتراضية.
  2. **الوصول الكامل ومجلدات `Android/data` و`Android/obb` (`lib/saf_data_access.dart`):** `QUERY_ALL_PACKAGES`، جسر SAF كامل (قراءة/فتح/إنشاء مجلد/تسمية/حذف/نسخ/استيراد)، `AndroidDataHubView` مدمج داخل الملفات، واختصارات `Android/data` و`Android/obb` و`Android/media`.
  3. **تبويبات PDF متعددة ودائمة (`lib/pdf_tabs_session.dart` + `PdfWorkspaceScreen`):** حفظ التبويبات المفتوحة عند الخروج بالرجوع، إغلاق فردي `✕`، تثبيت، إعادة ترتيب، تقسيم شاشة، إعادة فتح المغلق، وشريط `OpenPdfTabsBanner`.
  4. **محرك الأرشيف الاحترافي الأصلي (`ArchiveEngine.kt` + `lib/archive_suite.dart`):** `ZIP (AES-256)`، `7z`، `RAR4`، `TAR`/`GZ`/`BZ2`/`XZ`، فك ضغط بضغطة واحدة إلى مجلد جديد، اختبار سلامة الأرشيف، إنشاء أرشيف متقدم، ومؤشر تقدم حي مع إلغاء.
  5. **تسريع الفيديو والتصفح والبيانات:** عزل `_posNotifier` لمنع إعادة بناء `Texture`، نقل `MediaPlayer` لـ `mediaExecutor`، `SEEK_CLOSEST_SYNC`، تحميل المجلدات في Isolate غير حاجب (`_listDirRawIsolate`)، `IndexedCatalog` بـ O(1)، وتحديث تفاضلي `quickDeltaRefresh` تلقائياً عند العودة للتطبيق.
  6. **شريط تمرير سهل السحب وخيارات التنقل:** مقبض عريض سهل السحب بفقاعة `%` وخيار `يمين / يسار / تلقائي`، ووضع شريط التنقل الرئيسي للتطبيق (`أسفل` / `جانبي يمين` / `جانبي يسار`).
  7. **تصغير كامل لملفات Office وخصوصاً Excel:** `Excel` حتى `15%` مع `الجدول ككل` و`كل الأعمدة` وPinch-to-Zoom، `Word` (`25%..250%` + شبكة صفحات)، و`PowerPoint` (`30%..200%` + فرز شرائح).

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم حفظ ورفع كود **`v2.3.0+14`** (source commit **`3fb4617`**) على GitHub (`main`)، وبناء ورفع **`ViewAll-v2.3.apk`** (`135.8 MB` / `135,794,969` B — Drive ID: `1TCbQg-UnKYNRreTYFtsiiDK1Iche2pVq`) إلى Google Drive، وتحديث `HANDOFF.md` (محلياً وفي Drive بنفس المعرّف `1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL`) و`README.md`.
- **حالة التحقق:** `rg -n "readAsBytesSync\(" lib/` أظهر **`0` نتائج**، و`flutter analyze --no-pub` نجح بـ **`0 errors` و`0 warnings`** (ملاحظات `info` فقط لـ deprecations معروفة في Flutter 3.47+ و`xml`)، وبناء `flutter build apk --release` نجح من أول محاولة (`135.8 MB` في `496.8s`). **تنبيه مهم:** تم التحقق داخل بيئة السحابة فقط (تحليل ثابت + بناء APK)، **ولم يُختبر التطبيق بعد عملياً على هاتف أندرويد أو تابلت سامسونج فعلي.**
- **ملاحظة بخصوص الفيديو:** لم يصل أي ملف فيديو مرفق في مساحة العمل لفحص كوديك بعينه، لكن تم إصلاح الأسباب الجذرية لبطء مشغل الفيديو وتحديث البيانات داخل التطبيق (عزل مؤقت التقدم، `mediaExecutor`، `SEEK_CLOSEST_SYNC`، و`_listDirRawIsolate`).
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v2.3.apk` على الجهاز الفعلي لاختبار (1) `pdfrx` مع عدة تبويبات PDF مفتوحة في `IndexedStack`، (2) ربط `Android/data` بـ SAF، (3) فك ضغط `ZIP/7z/RAR4` إلى مجلد جديد، (4) سحب شريط التمرير السريع وخيارات يمين/يسار، و(5) تصغير جداول Excel الكبيرة، مع إرسال أي فيديو يظهر فيه بطء إن لزم.

### القيود التقنية المعروفة
1. **صيغ الأرشيف `RAR5` / المشفّرة بـ RAR5:** مكتبة `junrar:7.5.5` تدعم `RAR4` فقط؛ عند فتح ملف `RAR5` يعرض التطبيق رسالة واضحة مع زر `فتح باستخدام تطبيق آخر`. أما `ZIP (AES-256)` و`7z` و`RAR4` و`TAR/GZ/BZ2/XZ` فمدعومة أصلياً.
2. **ملفات Office القديمة (`.doc/.xls/.ppt`):** تُعرض باستخراج النصوص المقروءة (`UTF-16LE` يدعم العربية) مقارنة بدعم التحرير والحفظ الكامل لـ `.docx/.xlsx/.pptx`.
3. **بعض كوديكات الفيديو (`.mkv`/AC3):** تعتمد على دعم `MediaPlayer` في نظام أندرويد.
4. **مفتاح التوقيع:** توقيع `debug` للاستخدام الشخصي.
5. **حجم APK (`135.8 MB`):** بسبب تضمين `Tesseract 4` ونماذج `ara`/`eng` و`PDFBox-Android` ومكتبات الأرشيف الأصلية؛ يمكن تقليصه لاحقاً عبر `--split-per-abi`.
6. **توافق `permission_handler`:** مثبّتة على `^12.0.1` لتوافق `compileSdk 36`، وتم رفع `minSdk` إلى `26` (Android 8.0+) لدعم `SEEK_CLOSEST_SYNC` ومكتبات الأرشيف الحديثة.
7. **قيود `Android/data` و`Android/obb` في Android 13/14+:** قد يمنع النظام بعض المجلدات الجذرية مباشرة؛ يوفّر التطبيق مسار `SAF` لكل مجلد تطبيق وفتح مدير ملفات النظام `DocumentsUI`.

---

## 6. خارطة الطريق القادمة (اللي هيتعمل)

- **خصائص متقدمة لقسم الصور:** فلاتر ألوان وسطوع/تباين/تشبّع، رسم حر/نصوص وملصقات متقدمة، عرض بيانات `EXIF`، وقص تفاعلي بالسحب، بالإضافة لـ OCR مباشر على الصور.
- **خصائص متقدمة لقسم الفيديو والصوت:** `PiP`، ترجمة `.srt`/`.vtt`، تشغيل بالخلفية مع إشعار تحكم، إيكوالايزر، إيماءات السطوع والصوت، تكرار `A-B`، وقص مقطع. (أو الترقية إلى `Media3/ExoPlayer` إذا لزم لدعم `MKV`/`AC3`).
- **خصائص متقدمة لقسم Office والجداول:** صيغ حسابية متقدمة في `TableEditorScreen` (`=SUM`, `=AVG`)، تلوين خلايا وأحجام خطوط، وتحسين عرض الصور المدمجة داخل `DOCX`/`PPTX`.
- **خصائص متقدمة لقسم الكود والأرشيف:** تلوين الصيغة (`Syntax Highlighting`) للغات البرمجة، ومعاينة `Markdown` أغنى.
- **المزامنة السحابية والتشطيب النهائي:** نسخ احتياطي على Google Drive، `Splash Screen`، `keystore` ثابت، و`--split-per-abi`.

---

## 7. بروتوكول التسليم الإلزامي بعد كل نسخة (Mandatory Post-Release Checklist)

1. رفع رقم النسخة في `pubspec.yaml`.
2. تشغيل `flutter analyze --no-pub` (`0 errors`, `0 warnings`) ثم `flutter build apk --release` ونسخه إلى `/home/antigravity/ViewAll-vX.Y.apk`.
3. رفع ملف APK الجديد إلى مجلد Google Drive الرسمي `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`.
4. تحديث `HANDOFF.md` بالنسخة الجديدة، Commit hash، Drive ID/Link، ما تم، وما وقفنا عنده.
5. تحديث `HANDOFF.md` داخل Drive بنفس المعرّف:
   ```bash
   gdrive mutate update 1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL /home/antigravity/view_all/HANDOFF.md
   ```
6. عمل `git add -A && git commit && git push origin main` والتأكد من تطابق `HEAD` مع `origin/main`.
7. إبلاغ المستخدم بالروابط وحالة التحقق والاختبار الفعلي.
