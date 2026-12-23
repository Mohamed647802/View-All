# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-23
> **الإصدار الحالي:** `v1.4.0+5` (`ViewAll-v1.4.apk`)
> **الحالة:** تم دعم الظهور في خيارات **فتح باستخدام (`Open With`) والمشاركة (`Share`)** لجميع أنواع الملفات مع فتح كل نوع داخل عارضه الأصلي داخل التطبيق (`PDF`, صور, فيديو, صوت, `Office`, نصوص وكود, أرشيفات, `EPUB`, `APK`)، وإضافة **8 خطوط عربية/إنجليزية مضمّنة** لاختيار الخط عند الكتابة على PDF، وتحكم واضح في **حجم الخط (`حجم الخط`)** للقلم والألوان والتظليل والأشكال، وميزة **إعادة الضغط على الأداة للرجوع للتصفح**، و**إعادة ترتيب جميع الأدوات** (شريط التعديل، قائمة PDF، وقسم أدوات PDF الشاملة) مع الحفظ الدائم، وميزة **الحفظ التلقائي الصامت بعد كل تعديل في PDF** بدون وميض مع الاحتفاظ بخطوات التراجع/الإعادة. جاهز للتجربة العملية على هاتف أندرويد.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `1.4.0+5` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ملفات شامل لجميع الأنواع، مع خصائص وإعدادات مخصصة لكل نوع ملف |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** في كامل التطبيق |
| **مستودع GitHub** | https://github.com/Mohamed647802/View-All (خاص `Private` — الفرع الرئيسي `main` — المالك `Mohamed647802`) |
| **مجلد إصدارات Google Drive** | [View All - Releases & Handoff](https://drive.google.com/drive/folders/11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x) (Folder ID: `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`) |
| **معرّف ملف `HANDOFF.md` على Drive** | [`1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL`](https://docs.google.com/document/d/1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL/edit?usp=drivesdk&ouid=116513029641891143139&rtpof=true&sd=true) (يُحدَّث نفس الملف عبر `gdrive mutate update` بعد كل نسخة) |
| **مجلد حفظ المخرجات داخل الهاتف** | `/storage/emulated/0/View All` (والصور المحوّلة داخل `Converted Images/`، والأرشيفات المفكوكة داخل `Extracted/`) |

### سجل نسخ الـ APK المرفوعة على Google Drive

| النسخة | اسم الملف | Git Commit | الحجم | Drive File ID | رابط التحميل / العرض | الحالة |
| --- | --- | --- | --- | --- | --- | --- |
| `v1.0` (Phase 1) | `ViewAll-phase1.apk` | `07b0019` | `73.3 MB` (`73,315,114` B) | `1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts` | https://drive.google.com/file/d/1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts/view?usp=drivesdk | مرفوعة على Drive |
| `v1.1` (Phase 1b) | `ViewAll-phase1b.apk` | `0e02eb5` | `78.8 MB` (`78,821,330` B) | `13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd` | https://drive.google.com/file/d/13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd/view?usp=drivesdk | مرفوعة على Drive |
| `v1.2.0+3` | `ViewAll-v1.2.apk` | `522ac79` | `80.6 MB` (`80,637,177` B) | `1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_` | https://drive.google.com/file/d/1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_/view?usp=drivesdk | مرفوعة على Drive |
| `v1.3.0+4` | `ViewAll-v1.3.apk` | `a714f81` | `82.3 MB` (`82,307,605` B) | `1SfESSy_KR_0iitiOHF6BY_3qszO5t2YD` | https://drive.google.com/file/d/1SfESSy_KR_0iitiOHF6BY_3qszO5t2YD/view?usp=drivesdk | مرفوعة على Drive |
| `v1.4.0+5` (الحالية) | `ViewAll-v1.4.apk` | `6d5f61a` | `87.5 MB` (`87,512,871` B) | `1WsUCnncrJxGgWsNMIeKmMpkx_-kIRlQn` | https://drive.google.com/file/d/1WsUCnncrJxGgWsNMIeKmMpkx_-kIRlQn/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

> **ملاحظة:** ملفات `.apk` مستبعدة من مستودع GitHub عبر `.gitignore` بسبب حجمها الكبير؛ تُحفظ جميع نسخها في مجلد Google Drive أعلاه، بينما يُحفظ الكود والخطوط ووثيقة `HANDOFF.md` على GitHub.

---

## 2. بيئة التطوير والحزم المثبتة (Toolchain & Dependencies)

### البيئة الأساسية
- **Flutter:** `3.50.0` (channel `stable`)
- **Dart SDK:** `^3.14.0`
- **Java:** OpenJDK `21` (`21.0.13.0.3`)
- **Android SDK:** `/opt/android-sdk` — Platforms: `android-34`, `android-35`, `android-36` — CMake: `3.22.1`
- **Android Gradle (`android/app/build.gradle.kts`):** `compileSdk`, `minSdk`, `targetSdk` مرتبطة بـ `flutter.*` — `JVM_17` — توقيع `release` بمفتاح `debug` حالياً للاستخدام الشخصي.
- **المسار المحلي للمشروع:** `/home/antigravity/view_all`

### الحزم في `pubspec.yaml`

| الحزمة | الإصدار | الغرض |
| --- | --- | --- |
| `material_ui` | `^1.1.0` | مكونات Material UI المضافة من قالب Flutter 3.50 |
| `cupertino_icons` | `^1.0.8` | أيقونات Cupertino |
| `pdfrx` | `^3.8.2` | عرض PDF، التعديل فوق الصفحات (`pageOverlaysBuilder`)، شريط التمرير (`PdfViewerScrollThumb`)، البحث، الفهرس، الصلاحيات، استخراج النص، وتجميع/تدوير/حفظ الصفحات |
| `shared_preferences` | `^2.5.6` | حفظ الإعدادات، المفضلة، آخر الملفات، آخر صفحة، العلامات المرجعية، خيار التعديل، الحفظ التلقائي، وترتيب الأدوات |
| `path_provider` | `^2.1.7` | مسارات التخزين |
| `permission_handler` | `^12.0.1` | صلاحية الوصول لكل الملفات (**مثبّتة على `^12.0.1` لأن الإصدار `13.x` يتطلب `compileSdk 37`**) |
| `share_plus` | `^13.3.1` | مشاركة الملفات |
| `local_auth` | `^3.0.4` | قفل التطبيق بالبصمة أو PIN/نمط الجهاز |
| `path` | `^1.9.1` | التعامل مع المسارات والامتدادات |
| `intl` | `^0.20.3` | دعم التنسيقات واللغة |
| `photo_view` | `^0.15.0` | عرض الصور وتكبيرها بسلاسة |
| `image` | `^4.14.0` | معالجة الصور وتحويل الصيغ (`JPG`/`PNG`/`WebP`/`BMP`/`GIF`/`TIFF`/`ICO`/`TGA`) داخل `compute()` isolates |
| `archive` *(جديد v1.4)* | `^4.8.0` | قراءة وفك ضغط `ZIP`, `TAR`, `GZ` وتحليل بنية `DOCX`/`XLSX`/`PPTX`/`EPUB` |
| `xml` *(جديد v1.4)* | `^6.6.1` | تحليل ملفات XML داخل مستندات `Office` (`DOCX`/`XLSX`/`PPTX`) و`EPUB` (`container.xml` / `.opf`) |
| `html` *(جديد v1.4)* | `^0.15.7` | استخراج نص فصول الكتب الإلكترونية `EPUB` |
| `flutter_lints` (dev) | `^6.0.0` | قواعد تحليل الكود |

### الخطوط المضمّنة (`assets/fonts/`)
- **الواجهة الرئيسية:** `Tajawal-Bold.ttf` (`400`–`700`) و`Tajawal-ExtraBold.ttf` (`800`–`900`).
- **خطوط الكتابة على PDF *(جديد v1.4)*:**
  - `Tajawal` (تجوال)
  - `Cairo.ttf` (القاهرة — Variable font)
  - `Amiri-Regular.ttf` / `Amiri-Bold.ttf` (الأميري — نسخ)
  - `Almarai-Bold.ttf` (المراعي)
  - `Changa.ttf` (شانجا — Variable font)
  - `ReemKufi.ttf` (ريم كوفي — Variable font)
  - `ArefRuqaa-Bold.ttf` (عارف رقعة)
  - `IBMPlexSansArabic-Bold.ttf` (IBM بلكس)
  - بالإضافة لخطّي النظام `serif` و`monospace`.

### الصلاحيات والـ Intents والقنوات الأصلية (`AndroidManifest.xml`, `file_paths.xml`, `MainActivity.kt`)
- **الصلاحيات:** `MANAGE_EXTERNAL_STORAGE`, `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `USE_BIOMETRIC`, `REQUEST_INSTALL_PACKAGES` *(جديد v1.4)*.
- **وضع التشغيل:** `android:launchMode="singleTask"` (تمت إزالة `taskAffinity=""` لتحسين دمج التطبيق داخل قوائم `Open With` / WhatsApp).
- **`FileProvider`:** مسجّل باسم `${applicationId}.fileprovider` مع `@xml/file_paths` لتثبيت ملفات `.apk` بدون تعارض مع `ShareFileProvider`.
- **Intent Filters (`ACTION_VIEW` + `ACTION_SEND`):**
  - PDF (`application/pdf`), صور (`image/*`), فيديو (`video/*`), صوت (`audio/*`), Office (`doc/docx/xls/xlsx/ppt/pptx/rtf`), نصوص وكود (`text/*`, `json`, `xml`, `js`, `yaml`, `sql`, `csv`, `markdown`), أرشيفات (`zip`, `rar`, `7z`, `tar`, `gz`), كتب (`application/epub+zip`), حزم (`application/vnd.android.package-archive`)، وفلتر `application/octet-stream` مع `pathPattern` لامتدادات الملفات الشائعة.
- **قنوات `MainActivity` (`FlutterFragmentActivity`):**
  - **`com.viewall/tts`**: القراءة الصوتية الأصلية (Arabic/English + تقسيم أجزاء + `onDone`).
  - **`com.viewall/intent`** *(مُحدّثة v1.4)*: تعالج `ACTION_VIEW` و`ACTION_SEND` (`EXTRA_STREAM` + fallback `clipData`)، تستنتج الامتداد من `MimeTypeMap` + خريطة MIME صريحة للملفات بدون امتداد (مثل ملفات WhatsApp)، تنسخ `content://` إلى `cacheDir/incoming/` مع علم `viewOnly: true`، وتفحص `!File(path).canWrite()` لـ `file://`.
  - **`com.viewall/media`** *(جديد v1.4)*: مشغّل فيديو/صوت أصلي بـ `MediaPlayer` + `TextureRegistry.SurfaceProducer` (`open`, `play`, `pause`, `seek`, `speed`, `loop`, `position`, `dispose`) بدون أي حزمة فيديو إضافية.
  - **`com.viewall/apk`** *(جديد v1.4)*: فحص بيانات وأيقونة وأذونات حزمة APK (`inspect`) وتشغيل مثبّت النظام عبر `FileProvider` (`install`).

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

### خريطة الملفات
- **`lib/core.dart`**: التصنيفات `FType`, `scanAll()`, `infoOf()`, `AppState`, `PdfSaveMode`, بالإضافة في v1.4 إلى `autoSavePdf` (الافتراضي `true`), `editToolsOrder`, `pdfMenuOrder`, `pdfHubOrder` مع دوال `_normalizeOrder()` وإعادة الضبط `resetAllToolOrders()`.
- **`lib/other_viewers.dart`** *(جديد في v1.4)*:
  - `MediaViewerScreen`: مشغّل فيديو (`Texture` + `AspectRatio` + إظهار/إخفاء التحكم) ومشغّل صوت ببطاقة أنيقة، مع تقديم/تأخير `10s`، سرعة (`0.5x`–`2x`)، تكرار، ومشاركة.
  - `CodeViewerScreen`: عارض ومحرر نصوص وكود (`UTF-8`/fallback `latin1`) مع بحث بعداد مطابقات، تكبير/تصغير الخط، أرقام الأسطر، تنسيق `JSON`، عرض جدول `CSV`، تعديل وحفظ (مباشر أو نسخة جديدة للـ cache)، نسخ الكل، ومشاركة.
  - `ArchiveViewerScreen`: عرض محتويات `ZIP`/`TAR`/`GZ` داخل `compute()`، الضغط على عنصر لفتحه مؤقتاً، وفك الضغط الكامل إلى `/storage/emulated/0/View All/Extracted/<name>/`، مع رسالة توضيحية وخيار مشاركة لـ `RAR`/`7z`.
  - `OfficeViewerScreen`: عرض `.docx` (فقرات وعناوين وجداول مع تبديل **موبايل / صفحة A4 كمبيوتر**)، `.xlsx` (تبويبات أوراق وجداول قابلة للتمرير)، `.pptx` (بطاقات شرائح مع تبديل **موبايل / 16:9 كمبيوتر**)، واستخراج النصوص المقروءة للملفات القديمة `.doc/.xls/.ppt/.rtf`.
  - `EpubViewerScreen`: قراءة فصول `EPUB` من `container.xml` → `.opf` spine → `html` مع قائمة فصول، حجم الخط، وأنماط القراءة (فاتح / سيبيا / ليلي).
  - `ApkViewerScreen`: أيقونة واسم وحزمة وإصدار وحجم وSDK والأذونات المطلوبة + زر **`تثبيت التطبيق (APK)`**.
- **`lib/pdf_editor.dart`**:
  - `kPdfFonts` (8 خطوط عربية/إنجليزية + `serif` + `monospace`) وحقل `fontFamily` داخل `AnnItem` ومستخدم في `showTextAnnotationDialog` وشريط التحديد السريع و`paintAnnotations`.
  - `bakeAnnotationsSilent()`: يخبز التعديلات بصمت من نسخة أساسية نظيفة (`_basePdfPath`) بدون إظهار مؤشر تحميل مزعج أو إعادة تحميل `PdfViewer` (`bumpRev: false`)؛ وعند التراجع عن جميع التعديلات يعيد الملف للنسخة الأساسية النظيفة!
  - `InlineEditBottomPanel`:
    - لوحة من **صفّين** للقلم والتظليل والأشكال بحيث يكون صف **`حجم الخط`** ظاهراً دائماً (نقطة معاينة حيّة + `-` + `Slider` + `+` + رقم الحجم + اختصارات `رفيع`/`متوسط`/`عريض`).
    - شريط فرعي مباشر لأداتي **`توقيع`** (`رسم توقيع جديد` + ألوان + تعليمات الوضع باللمس) و**`ختم`** (اختصارات جاهزة + `+ مخصص`).
    - **إعادة الضغط على الأداة النشطة** تعيد تلقائياً إلى وضع **`تصفح` (`EditTool.pan`)** لجميع الأدوات بما فيها التوقيع والختم.
    - **شريط أدوات قابل لإعادة الترتيب أفقياً** (`ReorderableListView.builder`) + زر **`⇄ ترتيب`** لفتح شاشة ترتيب رأسية مع زر `استعادة`.
- **`lib/viewers.dart`**:
  - `openFile()` توجّه كل أنواع الملفات (`pdf`, `image`, `video`, `audio`, `office`, `code`, `other`, `archive`, `book`, `apk`) إلى عارضها المناسب.
  - `PdfScreen`:
    - جلسة حفظ تلقائي صامتة في الخلفية بـ debounce `650ms` من `_basePdfPath` مع تسلسل آمن (`_autoSaving` + `_autoSaveQueued`) بدون مسح `_undoStack`/`_redoStack` وبزر تبديل **`حفظ تلقائي ✓`** في الشريط الرئيسي.
    - تفريغ الحفظ التلقائي ورفع `fileRev` عند الخروج من الشاشة أو قبل أدوات الصفحات الخارجية والمشاركة.
    - إصلاح تداخل الكروت فوق ترويسة قائمة **`أدوات وخيارات PDF`** باستخدام `ClipRect` + تحويل القائمة إلى `ReorderableListView.builder` محفوظة عبر `AppState.pdfMenuOrder` مع زر `استعادة`.
- **`lib/pdf_tools.dart`**:
  - دعم `/cache/incoming/` داخل `isPdfViewOnly()`, إضافة معامل `{bool bumpRev = true}` في `writePdfToTarget()`.
  - `PdfToolsScreen`: يعرض الأدوات وفق `AppState.pdfHubOrder` مع زر `Icons.swap_vert` لترتيب البطاقات وإعادة الضبط.
- **`lib/main.dart`**:
  - إصلاح استقبال ملفات `Open With` / `Share` عند بدء التشغيل البارد (فتح ملفات `/cache/incoming/` حتى قبل إنهاء فحص صلاحية التخزين، وإعادة المحاولة عبر `addPostFrameCallback` حتى يكون `navKey.currentState` جاهزاً).
  - `SettingsTab`: إضافة مفتاح **`الحفظ التلقائي بعد كل تعديل في PDF`** وزر **`استعادة ترتيب الأدوات الافتراضي`**.
- **`lib/tool_thumbs.dart`**, **`lib/image_convert.dart`**, **`lib/pdf_convert.dart`**, **`lib/tts_helper.dart`**: محفوظة كما في v1.3 مع تكامل كامل.

### مفاتيح `SharedPreferences`
| المفتاح | النوع | المعنى |
| --- | --- | --- |
| `theme` / `lang` / `lock` | `int` / `String` / `bool` | المظهر / اللغة (`ar` افتراضي) / قفل البصمة/PIN |
| `favs` / `recents` | `List<String>` | المفضلة / آخر 50 ملفاً |
| `sort` / `asc` | `int` / `bool` | معيار واتجاه الفرز |
| `pdfSaveMode` | `int` | `0` اسألني في البداية، `1` نفس الملف دائماً، `2` نسخة جديدة دائماً |
| `autoSavePdf` *(جديد v1.4)* | `bool` | الحفظ التلقائي الصامت بعد كل تعديل في PDF (الافتراضي `true`) |
| `editToolsOrder` *(جديد v1.4)* | `List<String>` | ترتيب أزرار شريط أدوات التعديل السفلي |
| `pdfMenuOrder` *(جديد v1.4)* | `List<String>` | ترتيب عناصر قائمة `أدوات وخيارات PDF` |
| `pdfHubOrder` *(جديد v1.4)* | `List<String>` | ترتيب بطاقات قسم `أدوات PDF الشاملة` |
| `confirmCommands` | `bool` | تأكيد قبل فتح الأدوات (الافتراضي `false`) |
| `pdfSaveFile:<path>` | `int` | قواعد سابقة لكل ملف (قابلة للحذف من الإعدادات) |
| `pg:<path>` / `bm:<path>` | `int` / `List<String>` | آخر صفحة / العلامات المرجعية |

---

## 4. سجل ما تم إنجازه بالتفصيل (اللي اتعمل)

- **`v1.0` (`ViewAll-phase1.apk` — commit `07b0019`):** هيكل Flutter، 4 تبويبات، متصفح ملفات وتصنيفات وفرز وبحث، عارض PDF وصور أساسي، قفل ببصمة/PIN.
- **`v1.1` (`ViewAll-phase1b.apk` — commit `0e02eb5`):** بحث داخل نص PDF، علامات مرجعية، مصغّرات وفهرس، ونسخة أولى من أدوات PDF.
- **`v1.2.0+3` (`ViewAll-v1.2.apk` — commit `522ac79`):** خط `Tajawal` Bold/ExtraBold، Undo/Redo، محرر PDF متكامل، منظم صفحات مع صفحة بيضاء وإدراج صور، TTS أصلي، علامة مائية، ترقيم صفحات، استخراج نص، محوّلات PDF↔صور بمصغّرات ومعاينة.
- **`v1.3.0+4` (`ViewAll-v1.3.apk` — commit `a714f81`):** التعديل المباشر متعدد الصفحات، اختيار بداية التعديل (`هذا الملف` / `نسخة جديدة` + حفظ دائماً)، كشف `View-Only` مع زر `إنشاء نسخة`، صور مصغّرة `ToolThumb`، شريط تمرير جانبي، أزرار فعلية في الواجهة، وأداة تحويل صيغ الصور.
- **`v1.4.0+5` (`ViewAll-v1.4.apk` — commit `6d5f61a` — الحالية):**
  - دعم **فتح جميع أنواع الملفات** من WhatsApp وTelegram ومدير الملفات (`ACTION_VIEW` + `ACTION_SEND` + `octet-stream` حسب الامتداد + استنتاج امتداد MIME + `singleTask` + إصلاح الفتح البارد في `main.dart`).
  - بناء **عوارض فعلية لجميع أنواع الملفات المتبقية** (`lib/other_viewers.dart`): فيديو/صوت أصلي (`MediaPlayer` + `SurfaceProducer`), نصوص وكود (`JSON`/`CSV`/تعديل/بحث), أرشيفات (`ZIP`/`TAR`/`GZ`), `Office` (`DOCX`/`XLSX`/`PPTX` بوضعَي موبايل وكمبيوتر), كتب `EPUB`, وفحص/تثبيت `APK`.
  - إضافة **8 خطوط عربية/إنجليزية مضمّنة** لاختيار نوع الخط داخل نافذة الكتابة وشريط التحديد السريع على PDF (كل شريحة تُعرض بخطّها الفعلي).
  - إضافة **صف دائم لـ `حجم الخط`** مع معاينة حيّة وأزرار `-`/`Slider`/`+` واختصارات (`رفيع`/`متوسط`/`عريض`) للقلم والتظليل والأشكال.
  - تفعيل **الضغط مرة أخرى على الأداة النشطة للرجوع لوضع `تصفح`** (يشمل `توقيع` و`ختم` مع شريط فرعي مباشر لكل منهما).
  - جعل **جميع قوائم وأشرطة الأدوات قابلة لإعادة الترتيب** وحفظ الترتيب دائماً (شريط التعديل، قائمة `أدوات وخيارات PDF` مع إصلاح تداخل الكروت بـ `ClipRect`، وشبكة `أدوات PDF الشاملة`) + زر `استعادة`.
  - إضافة **الحفظ التلقائي الصامت بعد كل تعديل في PDF** بدون إعادة تحميل أو مسح سجل التراجع/الإعادة، مع زر تبديل `حفظ تلقائي ✓` بالشريط الرئيسي ومفتاح في الإعدادات.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم رفع الكود (`6d5f61a`) على GitHub (`main`)، ورفع `ViewAll-v1.4.apk` (`87.5 MB`) إلى Google Drive، وتحديث `HANDOFF.md`.
- **حالة التحقق:** `flutter analyze` نجح بـ **0 أخطاء و0 تحذيرات** (15 ملاحظة `info` فقط لـ deprecations معروفة في Flutter 3.50 لـ `material.dart` و`onReorder`)، و`flutter build apk --release` نجح (`87.5 MB`). **لم يُختبر التطبيق بعد على هاتف أندرويد فعلي أو محاكي.**
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v1.4.apk` عملياً على هاتف أندرويد (خصوصاً فتح PDF وباقي الملفات من واتساب، الخطوط وحجم القلم، إعادة ترتيب الأدوات، الحفظ التلقائي مع التراجع/الإعادة، وتشغيل الفيديو/الصوت وملفات Office وZIP وEPUB وAPK)، ثم رصد أي ملاحظات للبدء في التحسينات المتقدمة (**المرحلة 2A**).

### القيود التقنية المعروفة
1. **تحويل الصفحات المعدّلة إلى صور (Rasterization):** في التعديل المباشر تتحوّل الصفحات *المعدّلة فقط* عند الحفظ إلى JPEG عالي الدقة (الصفحات غير المعدّلة تبقى متجهية).
2. **صيغ الأرشيف `RAR` و`7z`:** للعرض/المشاركة حالياً (فك الضغط المباشر مدعوم لـ `ZIP`, `TAR`, `GZ`).
3. **ملفات Office القديمة (`.doc/.xls/.ppt`):** تُعرض باستخراج النصوص المقروءة فقط مقارنة بدعم XML الكامل لـ `.docx/.xlsx/.pptx`.
4. **بعض كوديكات الفيديو (`.mkv`/AC3):** تعتمد على دعم `MediaPlayer` في نظام أندرويد.
5. **تشفير PDF بكلمة مرور جديدة:** غير مدعوم في `pdfrx` (فك الحماية مدعوم).
6. **تدوير الصور في `ImageScreen`:** للعرض فقط حالياً ولا يحفظ التدوير في الملف.
7. **مفتاح التوقيع:** توقيع `debug` للاستخدام الشخصي.
8. **توافق `permission_handler`:** مثبّتة على `^12.0.1` لتوافق `compileSdk 36`.

---

## 6. خارطة الطريق القادمة (اللي هيتعمل)

### تحسينات متقدمة للصور ومدير الملفات (المرحلة 2A)
- قص (`Crop`)، فلاتر وسطوع/تباين، حفظ الصورة المعدّلة أو المدوّرة، وعرض `EXIF`.
- `OCR` عربي وإنجليزي من الصور (نسخ أو حفظ `.txt`).
- مدير ملفات متكامل: نسخ، نقل، إعادة تسمية، حذف، مجلد جديد، تحديد متعدد، وخصائص.

### تحسينات الميديا والمستندات (المراحل 2B–4 المتقدمة)
- فيديو/صوت: `PiP`، ترجمة `.srt`، تشغيل بالخلفية مع إشعار، إيكوالايزر، إيماءات، تكرار `A-B`، وقص مقطع.
- مضغوطة: دعم فك ضغط `RAR`/`7z` وضغط ملفات جديدة.
- كود: تلوين الصيغة (`Syntax Highlighting`) ومعاينة `Markdown` منسّق.
- Office: تحسين عرض الصور والتنسيقات داخل `DOCX`/`PPTX`.

### المرحلة 5 — المزامنة السحابية والتشطيب النهائي
- مزامنة ونسخ احتياطي عبر Google Drive، أيقونة مخصصة، `Splash Screen`، `keystore` ثابت، وتفعيل `--split-per-abi`.

---

## 7. بروتوكول التسليم الإلزامي بعد كل نسخة (Mandatory Post-Release Checklist)

1. رفع رقم النسخة في `pubspec.yaml`.
2. تشغيل `flutter analyze` (`0 errors`, `0 warnings`) ثم `flutter build apk --release` ونسخه إلى `/home/antigravity/ViewAll-vX.Y.apk`.
3. رفع ملف APK الجديد إلى مجلد Google Drive الرسمي `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`.
4. تحديث `HANDOFF.md` بالنسخة الجديدة، Commit hash، Drive ID/Link، ما تم، وما وقفنا عنده.
5. تحديث `HANDOFF.md` داخل Drive بنفس المعرّف:
   ```bash
   gdrive mutate update 1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL /home/antigravity/view_all/HANDOFF.md
   ```
6. عمل `git add -A && git commit && git push origin main` والتأكد من تطابق `HEAD` مع `origin/main`.
7. إبلاغ المستخدم بالروابط وحالة التحقق والاختبار الفعلي.
