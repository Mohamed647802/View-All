# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-25
> **الإصدار الحالي:** `v1.5.0+6` (`ViewAll-v1.5.apk`)
> **الحالة:** تمت إضافة **شريط التنقل الجانبي التلقائي** الذي يظهر فقط أثناء التمرير من أعلى لأسفل والعكس ويختفي تلقائياً بعد 1.5 ثانية مع خيار في الإعدادات (`مع الحركة` / `دائم الظهور`)، وبناء **مدير ملفات رسمي كامل** (`حذف`, `نقل`, `نسخ`, `لصق`, `تكرار`, `إعادة تسمية`, `فتح باستخدام تطبيق آخر`, `مشاركة`, `تحديد متعدد`, `ضغط ZIP / فك الضغط`, `معلومات وتفاصيل الملف/المجلد`, `مسار Breadcrumbs`, `شريط المساحة`, `مجلد جديد`, `ملف نصي جديد`, `عرض قائمة/شبكة`, `إظهار المخفية`)، و**صور مصغّرة حقيقية ومخصصة لكل ملف** (`FileThumbnail`)، وتصميم **أيقونة تطبيق جديدة ومميزة** لـ **View All** (Adaptive + Round + Legacy + داخل التطبيق). جاهز للتجربة العملية على هاتف أندرويد.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `1.5.0+6` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ومدير ملفات شامل لجميع الأنواع، مع خصائص وإعدادات مخصصة لكل نوع ملف |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** — أيقونة **View All** المخصصة (4 بطاقات ملفات + شعار V + عدسة عرض زجاجية) |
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
| `v1.4.0+5` | `ViewAll-v1.4.apk` | `6d5f61a` | `87.5 MB` (`87,512,871` B) | `1WsUCnncrJxGgWsNMIeKmMpkx_-kIRlQn` | https://drive.google.com/file/d/1WsUCnncrJxGgWsNMIeKmMpkx_-kIRlQn/view?usp=drivesdk | مرفوعة على Drive |
| `v1.5.0+6` (الحالية) | `ViewAll-v1.5.apk` | `0015923` | `90.2 MB` (`90,174,258` B) | `1Tu7jkIP5a94Oh_LaAzrQgLKiveF11WwG` | https://drive.google.com/file/d/1Tu7jkIP5a94Oh_LaAzrQgLKiveF11WwG/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

> **ملاحظة:** ملفات `.apk` مستبعدة من مستودع GitHub عبر `.gitignore` بسبب حجمها الكبير؛ تُحفظ جميع نسخها في مجلد Google Drive أعلاه، بينما يُحفظ الكود والخطوط والأيقونات ووثيقة `HANDOFF.md` على GitHub.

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
| `pdfrx` | `^3.8.2` | عرض PDF، التعديل فوق الصفحات، شريط التمرير، البحث، الفهرس، الصلاحيات، استخراج النص، وتجميع/تدوير/حفظ الصفحات |
| `shared_preferences` | `^2.5.6` | حفظ الإعدادات، المفضلة، آخر الملفات، آخر صفحة، العلامات المرجعية، خيار التعديل، الحفظ التلقائي، ترتيب الأدوات، ووضع شريط التنقل |
| `path_provider` | `^2.1.7` | مسارات التخزين |
| `permission_handler` | `^12.0.1` | صلاحية الوصول لكل الملفات (**مثبّتة على `^12.0.1` لأن الإصدار `13.x` يتطلب `compileSdk 37`**) |
| `share_plus` | `^13.3.1` | مشاركة الملفات (مفرد ومتعدد) |
| `local_auth` | `^3.0.4` | قفل التطبيق بالبصمة أو PIN/نمط الجهاز |
| `path` | `^1.9.1` | التعامل مع المسارات والامتدادات |
| `intl` | `^0.20.3` | دعم التنسيقات واللغة |
| `photo_view` | `^0.15.0` | عرض الصور وتكبيرها بسلاسة |
| `image` | `^4.14.0` | معالجة الصور وتحويل الصيغ (`JPG`/`PNG`/`WebP`/`BMP`/`GIF`/`TIFF`/`ICO`/`TGA`) وتوليد مصغّرات الصيغ النادرة |
| `archive` | `^4.8.0` | قراءة وفك ضغط وضغط `ZIP`, `TAR`, `GZ` وتحليل `DOCX`/`XLSX`/`PPTX`/`EPUB` |
| `xml` | `^6.6.1` | تحليل ملفات XML داخل `Office` و`EPUB` |
| `html` | `^0.15.7` | استخراج نص فصول الكتب الإلكترونية `EPUB` |
| `flutter_lints` (dev) | `^6.0.0` | قواعد تحليل الكود |

### الأصول والخطوط (`assets/`)
- **`assets/app_icon.png`** *(جديد v1.5)*: أيقونة **View All** المخصصة داخل التطبيق (`256×256`).
- **الأيقونات الأصلية (`android/app/src/main/res/`):** `mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` + `ic_launcher_round.png` + `ic_launcher_foreground.png` + `mipmap-anydpi-v26/ic_launcher.xml` + `ic_launcher_round.xml` + `drawable/ic_launcher_background.xml`.
- **الخطوط المضمّنة (`assets/fonts/`):** `Tajawal` (الواجهة) + `Cairo`, `Amiri`, `Almarai`, `Changa`, `ReemKufi`, `ArefRuqaa`, `IBMPlexSansArabic` (الكتابة على PDF).

### القنوات الأصلية (`MainActivity.kt`)
- **`com.viewall/tts`**: القراءة الصوتية الأصلية.
- **`com.viewall/intent`**: استقبال `ACTION_VIEW` و`ACTION_SEND` مع استنتاج امتداد MIME وحفظ `content://` داخل `cacheDir/incoming/`.
- **`com.viewall/media`**: مشغّل فيديو/صوت أصلي بـ `MediaPlayer` + `TextureRegistry.SurfaceProducer`.
- **`com.viewall/apk`**: فحص (`inspect`) وتثبيت (`install`) حزم APK عبر `FileProvider`.
- **`com.viewall/files`** *(جديد v1.5)*: يعمل على خلفية `Executors.newFixedThreadPool(2)`:
  - `getThumbnail`: توليد وتخزين مصغّرات حقيقية ومؤقتة (`cacheDir/thumbs/`) لـ `pdf` (`PdfRenderer` الصفحة الأولى مع كشف `LOCKED`), `video` (`MediaMetadataRetriever` لقطة من الفيديو), `audio` (غلاف الألبوم المضمّن), `apk` (أيقونة التطبيق).
  - `openWith`: فتح أي ملف عبر تطبيق آخر باستخدام `FileProvider` و`Intent.createChooser`.
  - `mediaInfo`: مدة الفيديو/الصوت، الدقة، الفنان، الألبوم، معدل البت.
  - `storageInfo`: المساحة الكلية والمتاحة عبر `StatFs`.

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

### خريطة الملفات
- **`lib/core.dart`**:
  - التصنيفات `FType`, `scanAll()`, `infoOf()`, `AppState`, `PdfSaveMode`, `autoSavePdf`, ترتيب الأدوات القابل للتخصيص.
  - *(جديد v1.5)*: `scrollbarAlways` (الافتراضي `false` = مع الحركة)، `filesGridView` (`false` قائمة / `true` شبكة)، `showHiddenFiles` (`false`), دوال `typeLabelOf()` و`fmtDateShort()`، وودجت **`AppScrollbar`** (يملك `ScrollController` مستقلاً لكل شاشة لتجنّب تعارض `IndexedStack`).
- **`lib/file_thumbs.dart`** *(جديد v1.5)*:
  - `FolderThumbnail` + `FileThumbnail` (مع طابور تحميل محدود `maxConcurrent = 3` وكاش للذاكرة والقرص وتحديث تلقائي عند تغير الحجم/التاريخ):
    - **صور:** معاينة الصورة الفعلية (`cacheWidth`) مع فك الصيغ النادرة (`tif/tiff/ico/tga`) في `compute()`.
    - **PDF:** معاينة الصفحة الأولى الفعلية على بطاقة بيضاء مع شارة `PDF` (أو قفل إن كانت محمية).
    - **فيديو:** لقطة فعلية من الفيديو + تدرّج داكن + زر تشغيل أبيض `▶`.
    - **صوتيات:** غلاف الألبوم المضمّن أو بطاقة تدرّج أزرق/بنفسجي بأيقونة `♪` (مطابقة لأسلوب مدير الملفات الرسمي).
    - **APK:** أيقونة التطبيق الحقيقية + شارة أندرويد خضراء صغيرة.
    - **EPUB:** غلاف الكتاب الفعلي من الأرشيف أو غلاف كتاب كلاسيكي بعنوان الكتاب.
    - **نصوص وكود (`TXT/JSON/CSV/XML/HTML/MD/DART/JS/CSS`):** قراءة أول الأسطر الفعلية للملف وعرضها مصغّرة داخل بطاقة ملوّنة حسب اللغة/النوع.
    - **Office (`DOCX/XLSX/PPTX/RTF`):** بطاقات مصغّرة مرسومة (`W` أزرق، `X` أخضر بجدول، `P` برتقالي برسم بياني، `RTF` بنفسجي).
    - **أرشيفات (`ZIP/RAR/7Z/TAR/GZ`):** بطاقة سحّاب (`Zipper`) ملوّنة بالصيغة.
    - **ملفات أخرى:** بطاقة مستند تعرض الامتداد الفعلي.
- **`lib/file_manager.dart`** *(جديد v1.5)*:
  - الحافظة `fileClipboard` (`نسخ` / `نقل`)، والإشعار `fileManagerRev` للتحديث الفوري لكل التبويبات.
  - `showFileOrFolderActionsSheet`: فتح، تعديل PDF، تحويل الصورة، فك الضغط هنا، فتح باستخدام تطبيق آخر، مشاركة (أو ضغط ومشاركة للمجلد)، مفضلة، نسخ، نقل (قص)، تكرار، إعادة تسمية، ضغط إلى `ZIP`، فتح موقع الملف، نسخ المسار، معلومات وتفاصيل الملف/المجلد، وحذف نهائي بتأكيد.
  - `pasteClipboardInto`: معالجة تعارض الأسماء (`استبدال` / `الاحتفاظ بالاثنين` / `تخطي` + `تطبيق على الكل`)، ومنع لصق مجلد داخل نفسه.
  - `showEntityInfoDialog`: معلومات كاملة ومعلومات غير متزامنة حسب النوع (إحصاء المجلد، أبعاد الصورة، صفحات وحماية PDF، بيانات الفيديو/الصوت، معلومات APK، وعدد عناصر الأرشيف).
  - `createNewFolderDialog`, `createNewTextFileDialog`, `ClipboardPasteBar`.
- **`lib/main.dart`**:
  - `HomeTab`: عرض أيقونة التطبيق المخصصة في الشريط العلوي + `RefreshIndicator` + `AppScrollbar`.
  - `FileTile`: تصميم رسمي (`FileThumbnail` `48×48` + الاسم عريض + نجمة المفضلة + التاريخ والحجم + قائمة `⋮` للعمليات الكاملة).
  - `FilesTab`: تحوّل إلى `StatefulWidget` متكامل يدعم **التحديد المتعدد** بشريط إجراءات (`نسخ` / `نقل` / `ZIP` / `مشاركة` / `حذف`)، **شريط مسار تفاعلي (`Breadcrumbs`)**، **بطاقة المساحة واختصارات سريعة** (`Download`, `DCIM`, `Pictures`, `Documents`, `View All`)، **عرض قائمة / شبكة 3 أعمدة**، **مجلد جديد / ملف نصي جديد / إظهار المخفية / تحديث**، و**`ClipboardPasteBar`**.
  - `SettingsTab`: قسم **`شريط التنقل الجانبي`** (`مع الحركة (يظهر عند التنقل من فوق لتحت والعكس)` افتراضياً / `دائم الظهور`).
- **`lib/viewers.dart`**:
  - `PdfScreen`: إخفاء تلقائي لشريط التنقل الجانبي والأزرار العلوية/السفلية (`▲`/`▼` و`PdfViewerScrollThumb`) بعد 1.5 ثانية من التوقف عن الحركة، مع ظهور فوري عند التمرير من فوق لتحت أو العكس (واستمرار الظهور الدائم عند تفعيل خيار الإعدادات `scrollbarAlways`). تم الحفاظ على `Positioned` و`PdfViewerScrollThumb` كأبناء مباشرين للـ `Stack` لتفادي أخطاء التخطيط.
- **`lib/other_viewers.dart`**: لف جميع العوارض القابلة للتمرير (`CodeViewerScreen`, `ArchiveViewerScreen`, `OfficeViewerScreen`, `EpubViewerScreen`) بـ **`AppScrollbar`** لاحترام إعداد شريط التنقل.
- باقي الملفات (`lib/pdf_editor.dart`, `lib/pdf_tools.dart`, `lib/pdf_convert.dart`, `lib/image_convert.dart`, `lib/tool_thumbs.dart`, `lib/tts_helper.dart`) كما في `v1.4.0+5`.

### مفاتيح `SharedPreferences`
| المفتاح | النوع | المعنى |
| --- | --- | --- |
| `theme` / `lang` / `lock` | `int` / `String` / `bool` | المظهر / اللغة (`ar` افتراضي) / قفل البصمة/PIN |
| `favs` / `recents` | `List<String>` | المفضلة / آخر 50 ملفاً |
| `sort` / `asc` | `int` / `bool` | معيار واتجاه الفرز |
| `scrollbarAlways` *(جديد v1.5)* | `bool` | `false` يظهر مع الحركة ويختفي تلقائياً (افتراضي) / `true` دائم الظهور |
| `filesGridView` *(جديد v1.5)* | `bool` | عرض الملفات شبكة أم قائمة |
| `showHiddenFiles` *(جديد v1.5)* | `bool` | إظهار/إخفاء الملفات التي تبدأ بنقطة |
| `pdfSaveMode` | `int` | `0` اسألني في البداية، `1` نفس الملف دائماً، `2` نسخة جديدة دائماً |
| `autoSavePdf` | `bool` | الحفظ التلقائي الصامت بعد كل تعديل في PDF (افتراضي `true`) |
| `editToolsOrder` / `pdfMenuOrder` / `pdfHubOrder` | `List<String>` | ترتيب الأدوات المخصص |
| `confirmCommands` | `bool` | تأكيد قبل فتح الأدوات (افتراضي `false`) |
| `pdfSaveFile:<path>` / `pg:<path>` / `bm:<path>` | `int` / `int` / `List<String>` | قواعد قديمة / آخر صفحة / العلامات المرجعية |

---

## 4. سجل ما تم إنجازه بالتفصيل (اللي اتعمل)

- **`v1.0` (`ViewAll-phase1.apk` — commit `07b0019`):** هيكل Flutter، 4 تبويبات، متصفح ملفات وتصنيفات وفرز وبحث، عارض PDF وصور أساسي، قفل ببصمة/PIN.
- **`v1.1` (`ViewAll-phase1b.apk` — commit `0e02eb5`):** بحث داخل نص PDF، علامات مرجعية، مصغّرات وفهرس، ونسخة أولى من أدوات PDF.
- **`v1.2.0+3` (`ViewAll-v1.2.apk` — commit `522ac79`):** خط `Tajawal` Bold/ExtraBold، Undo/Redo، محرر PDF متكامل، منظم صفحات مع صفحة بيضاء وإدراج صور، TTS أصلي، علامة مائية، ترقيم صفحات، استخراج نص، محوّلات PDF↔صور بمصغّرات ومعاينة.
- **`v1.3.0+4` (`ViewAll-v1.3.apk` — commit `a714f81`):** التعديل المباشر متعدد الصفحات، اختيار بداية التعديل، كشف `View-Only` مع زر `إنشاء نسخة`، `ToolThumb`، شريط تمرير جانبي، أزرار فعلية في الواجهة، وأداة تحويل صيغ الصور.
- **`v1.4.0+5` (`ViewAll-v1.4.apk` — commit `6d5f61a`):** `Open With` / `Share` لكل أنواع الملفات، عوارض الفيديو/الصوت/Office/الكود/الأرشيف/EPUB/APK، 8 خطوط عربية/إنجليزية، صف دائم لـ `حجم الخط`، إعادة الضغط للرجوع للتصفح، إعادة ترتيب كل الأدوات، والحفظ التلقائي الصامت للـ PDF.
- **`v1.5.0+6` (`ViewAll-v1.5.apk` — commit `0015923` — الحالية):**
  - **شريط التنقل الجانبي مع الحركة** (إخفاء تلقائي بعد 1.5 ثانية من التوقف في `PdfScreen` وعبر `AppScrollbar` في باقي القوائم والعوارض) + **خيار في الإعدادات** (`مع الحركة` / `دائم الظهور`).
  - **مدير ملفات رسمي كامل** (`lib/file_manager.dart` + `FilesTab` + `com.viewall/files`): حذف، نقل، نسخ، لصق مع حل التعارضات، تكرار، إعادة تسمية، فتح باستخدام تطبيق آخر، مشاركة مفردة ومتعددة، مفضلة، تحديد متعدد، ضغط إلى `ZIP` وفك الضغط هنا، إنشاء مجلد/ملف نصي، إظهار المخفية، شريط `Breadcrumbs`، بطاقة المساحة واختصارات المجلدات، عرض قائمة/شبكة، ومعلومات تفصيلية حسب نوع الملف.
  - **صور مصغّرة حقيقية ومخصصة لكل ملف** (`lib/file_thumbs.dart`): معاينات الصور الفعلية، الصفحة الأولى من كل PDF، لقطة من الفيديو، غلاف الألبوم أو بطاقة الصوتيات، أيقونة APK الفعلية، غلاف EPUB، أول الأسطر الفعلية لملفات النص والكود، بطاقات Office المرسومة (`W`/`X`/`P`/`RTF`)، وأرشيفات `ZIP/RAR/7Z/TAR/GZ`.
  - **أيقونة تطبيق جديدة ومميزة لـ View All** (Adaptive Icon + Round + Legacy + داخل الشاشة الرئيسية) بتصميم 4 بطاقات ملفات ملونة خلف حرف `V` أبيض وعدسة عرض زجاجية زرقاء/سماوية.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم رفع الكود (`0015923`) على GitHub (`main`)، ورفع `ViewAll-v1.5.apk` (`90.2 MB`) إلى Google Drive، وتحديث `HANDOFF.md`.
- **حالة التحقق:** `flutter analyze` نجح بـ **0 أخطاء و0 تحذيرات** (17 ملاحظة `info` فقط لـ deprecations معروفة في Flutter 3.50 لـ `material.dart` و`onReorder`)، و`flutter build apk --release` نجح (`90.2 MB`). **لم يُختبر التطبيق بعد على هاتف أندرويد فعلي أو محاكي.**
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v1.5.apk` على هاتف أندرويد (شكل الأيقونة الجديدة على الشاشة الرئيسية، الصور المصغّرة الفعلية للـ PDF والصور والفيديو وAPK والكود، اختفاء/ظهور شريط التنقل الجانبي مع التمرير وخيار الإعدادات، وجميع عمليات مدير الملفات: نسخ/نقل/لصق/حذف/إعادة تسمية/فتح باستخدام/معلومات/ZIP)، ثم تحديد أولويات التحسينات القادمة.

### القيود التقنية المعروفة
1. **تحويل الصفحات المعدّلة إلى صور (Rasterization):** في التعديل المباشر تتحوّل الصفحات *المعدّلة فقط* عند الحفظ إلى JPEG عالي الدقة.
2. **صيغ الأرشيف `RAR` و`7z`:** للعرض/المشاركة حالياً (فك الضغط المباشر مدعوم لـ `ZIP`, `TAR`, `GZ`).
3. **ملفات Office القديمة (`.doc/.xls/.ppt`):** تُعرض باستخراج النصوص المقروءة فقط مقارنة بدعم XML الكامل لـ `.docx/.xlsx/.pptx`.
4. **بعض كوديكات الفيديو (`.mkv`/AC3):** تعتمد على دعم `MediaPlayer` في نظام أندرويد.
5. **تشفير PDF بكلمة مرور جديدة:** غير مدعوم في `pdfrx` (فك الحماية مدعوم).
6. **تدوير/قص الصور في `ImageScreen`:** للعرض فقط حالياً ولا يحفظ التعديل في الملف.
7. **مفتاح التوقيع:** توقيع `debug` للاستخدام الشخصي.
8. **توافق `permission_handler`:** مثبّتة على `^12.0.1` لتوافق `compileSdk 36`.

---

## 6. خارطة الطريق القادمة (اللي هيتعمل)

- **محرر الصور المتقدم + OCR:** قص (`Crop`)، فلاتر وسطوع/تباين، حفظ التدوير/التعديل، عرض `EXIF`، واستخراج نص عربي/إنجليزي (`OCR`).
- **تحسينات الفيديو والصوت:** `PiP`، ترجمة `.srt`، تشغيل بالخلفية مع إشعار، إيكوالايزر، إيماءات، تكرار `A-B`، وقص مقطع.
- **تحسينات المستندات والأرشيف:** دعم فك ضغط `RAR`/`7z`، تلوين الصيغة للكود، ومعاينة `Markdown`، وتحسين عرض صور `DOCX`/`PPTX`.
- **المزامنة السحابية والتشطيب النهائي:** نسخ احتياطي على Google Drive، `Splash Screen`، `keystore` ثابت، و`--split-per-abi`.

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
