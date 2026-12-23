# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-23
> **الإصدار الحالي:** `v1.2.0+3` (`ViewAll-v1.2.apk`)
> **الحالة:** اكتملت المرحلة الأولى (متصفح الملفات + عارض الصور الأساسي + منظومة PDF الكاملة). جاهز للتجربة العملية على هاتف أندرويد قبل البدء في المرحلة 2A.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `1.2.0+3` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ملفات شامل لجميع الأنواع، مع خصائص وإعدادات مخصصة لكل نوع ملف |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** في كامل التطبيق |
| **مستودع GitHub** | https://github.com/Mohamed647802/View-All (خاص `Private` — الفرع الرئيسي `main` — المالك `Mohamed647802`) |
| **مجلد إصدارات Google Drive** | [View All - Releases & Handoff](https://drive.google.com/drive/folders/11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x) (Folder ID: `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`) |
| **معرّف ملف `HANDOFF.md` على Drive** | [`1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL`](https://drive.google.com/file/d/1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL/view?usp=drivesdk) (يُحدَّث نفس الملف عبر `gdrive mutate update` بعد كل نسخة) |
| **مجلد حفظ المخرجات داخل الهاتف** | `/storage/emulated/0/View All` |

### سجل نسخ الـ APK المرفوعة على Google Drive

| النسخة | اسم الملف | Git Commit | الحجم | Drive File ID | رابط التحميل / العرض | الحالة |
| --- | --- | --- | --- | --- | --- | --- |
| `v1.0` (Phase 1) | `ViewAll-phase1.apk` | `07b0019` | `73.3 MB` (`73,315,114` B) | `1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts` | https://drive.google.com/file/d/1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts/view?usp=drivesdk | مرفوعة على Drive |
| `v1.1` (Phase 1b) | `ViewAll-phase1b.apk` | `0e02eb5` | `78.8 MB` (`78,821,330` B) | `13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd` | https://drive.google.com/file/d/13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd/view?usp=drivesdk | مرفوعة على Drive |
| `v1.2.0+3` (الحالية) | `ViewAll-v1.2.apk` | `522ac79` | `80.6 MB` (`80,637,177` B) | `1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_` | https://drive.google.com/file/d/1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

> **ملاحظة:** ملفات `.apk` مستبعدة من مستودع GitHub عبر `.gitignore` بسبب حجمها الكبير؛ تُحفظ جميع نسخها في مجلد Google Drive أعلاه، بينما يُحفظ الكود والخطوط ووثيقة `HANDOFF.md` على GitHub.

---

## 2. بيئة التطوير والحزم المثبتة (Toolchain & Dependencies)

### البيئة الأساسية
- **Flutter:** `3.50.0` (channel `stable`)
- **Dart SDK:** `^3.14.0`
- **Java:** OpenJDK `21` (`21.0.13.0.3`)
- **Android SDK:** `/opt/android-sdk` — Platforms: `android-34`, `android-35`, `android-36` — CMake: `3.22.1`
- **Android Gradle (`android/app/build.gradle.kts`):** `compileSdk`, `minSdk`, `targetSdk` مرتبطة بـ `flutter.*` — `JVM_17` — توقيع `release` بمفتاح `debug` حالياً للاستخدام الشخصي.
- **المسار المحلي للمشروع (داخل بيئة البناء):** `/home/antigravity/view_all`

### الحزم في `pubspec.yaml`

| الحزمة | الإصدار | الغرض |
| --- | --- | --- |
| `material_ui` | `^1.1.0` | مكونات Material UI المضافة من قالب Flutter 3.50 |
| `cupertino_icons` | `^1.0.8` | أيقونات Cupertino |
| `pdfrx` | `^3.8.2` | عرض PDF، البحث، الفهرس، استخراج النص، وتجميع/تدوير/حفظ الصفحات (PDFium) |
| `shared_preferences` | `^2.5.6` | حفظ الإعدادات، المفضلة، آخر الملفات، آخر صفحة، العلامات المرجعية، وقواعد الحفظ لكل ملف |
| `path_provider` | `^2.1.7` | مسارات التخزين |
| `permission_handler` | `^12.0.1` | صلاحية الوصول لكل الملفات (**مثبّتة على `^12.0.1` لأن الإصدار `13.x` يتطلب `compileSdk 37` وغير متوفر حالياً**) |
| `share_plus` | `^13.3.1` | مشاركة الملفات |
| `local_auth` | `^3.0.4` | قفل التطبيق بالبصمة أو PIN/نمط الجهاز |
| `path` | `^1.9.1` | التعامل مع المسارات والامتدادات |
| `intl` | `^0.20.3` | دعم التنسيقات واللغة |
| `photo_view` | `^0.15.0` | عرض الصور وتكبيرها بسلاسة |
| `image` | `^4.14.0` | معالجة الصور وتحويلها وتدويرها وضغطها داخل `compute()` isolates |
| `flutter_lints` (dev) | `^6.0.0` | قواعد تحليل الكود |

### الخطوط المضمّنة (`assets/fonts/`)
- `Tajawal-Bold.ttf` — مسجّل للأوزان `400`, `500`, `600`, `700` (والوزن الافتراضي)
- `Tajawal-ExtraBold.ttf` — مسجّل للأوزان `800`, `900`
- `Tajawal-Medium.ttf` — متوفر داخل المجلد (غير مسجّل حالياً لإبقاء التطبيق كله Bold)

### الصلاحيات وإعدادات Android (`AndroidManifest.xml` & `MainActivity.kt`)
- `android.permission.MANAGE_EXTERNAL_STORAGE` (صلاحية إدارة كل الملفات للوصول الكامل للمجلدات)
- `android.permission.READ_EXTERNAL_STORAGE`
- `android.permission.WRITE_EXTERNAL_STORAGE`
- `android.permission.USE_BIOMETRIC`
- `<queries>` يتضمن `android.intent.action.PROCESS_TEXT` و`android.intent.action.TTS_SERVICE` (ضروري على Android 11–16 لتشغيل القراءة الصوتية)
- `MainActivity` ترث من `FlutterFragmentActivity` (مطلوب لمكتبة `local_auth`) وتنفّذ `TextToSpeech.OnInitListener`.

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

### خريطة الملفات
- **`lib/core.dart`**:
  - التصنيفات `FType` (`pdf`, `image`, `video`, `audio`, `office`, `code`, `archive`, `book`, `apk`, `other`)، الأيقونات، الألوان، `typeOf()`, `scanAll()` (يتجاهل المجلدات المخفية و`Android` ويعمل في `compute()` isolate)، `infoOf()`, `fmtSize()`, `SortBy` و`sortItems()`.
  - الفهرس المشترك `index` ودالة `loadIndex()`.
  - `enum PdfSaveMode { ask, same, copy }`.
  - كلاس `AppState`: حفظ واسترجاع كل الإعدادات، المفضلة، آخر الملفات، آخر صفحة، وقواعد الحفظ لكل ملف، بالإضافة إلى متعقب إصدارات الملفات `fileRev` / `revOf()` / `bumpFileRev()` لإجبار `PdfViewer` على إعادة التحميل الفوري عند الحفظ في نفس الملف.
  - الترجمة `t()` و`tr(ar, en)` و`isAr`.
  - تنبيهات الأوامر: `notifyCmd()` (تنبيه عائم فوري عند تبديل الأدوات/الأوضاع) و`confirmCmd()` (حوار شرح وتأكيد قبل تنفيذ الأوامر).
- **`lib/main.dart`**:
  - `ViewAllApp` و`_buildTheme(Brightness)` (تطبيق `Tajawal` Bold/ExtraBold على `TextTheme`, `AppBarTheme`, `NavigationBarThemeData`, الأزرار، `ListTileThemeData`, `DialogThemeData`, `SnackBarThemeData`, `ChipThemeData`, `InputDecorationTheme`).
  - `LockGate`: بوابة القفل بالبصمة/PIN.
  - `Shell`: التحقق من صلاحية `MANAGE_EXTERNAL_STORAGE`، شريط التنقل السفلي بـ 4 تبويبات (`HomeTab`, `FilesTab`, `FavsTab`, `SettingsTab`)، و`PopScope` لزر الرجوع خطوة بخطوة (مجلد ← تصنيف ← الرئيسية).
  - `Search`: بحث في أسماء الملفات.
  - `SettingsTab`: المظهر، اللغة، قفل التطبيق، تفعيل/إيقاف تنبيهات الأوامر، السلوك الافتراضي لحفظ تعديلات PDF، وقائمة إدارة/تعديل/مسح قواعد الحفظ المحفوظة لكل ملف.
- **`lib/viewers.dart`**:
  - `openFile()` و`shareFile()`.
  - `PdfScreen`: عارض PDF بمفتاح مراجعة `PdfDocumentRefKey(path, [rev])` يعيد تحميل الملف فوراً بعد التعديل في نفس الملف، بحث داخل النص (`PdfTextSearcher`) مع تمييز النتائج والتنقل، علامات مرجعية، لوحة جانبية (مصغّرات / فهرس / علامات مرجعية)، وضع قراءة ليلي (`ColorFiltered`)، الذهاب لصفحة، زر تعديل سريع يفتح `AnnotateScreen` على الصفحة الحالية، شريط قراءة صوتية عائم (TTS) مع انتقال تلقائي للصفحة التالية وتحكم بالسرعة، وقائمة كاملة لكل أدوات PDF.
  - `ImageScreen`: عرض الصور بالسحب، تكبير بـ `PhotoView`، عرض سلايد تلقائي (كل 3 ثوانٍ)، تدوير للعرض فقط 90°، ومشاركة.
- **`lib/pdf_tools.dart`**:
  - دوال مساعدة: `outDirPath()`, `uniquePath()`, `saveBytes()`, `askText()`, `pwProvider()`, `openDoc()`, `busy()`, `savedSnack()`, `parseRanges()`, `renderPage()`, `jpegPage()`.
  - نظام الحفظ الموحّد: `PdfSaveTarget`, `choosePdfSaveDestination()` (يسأل أو يطبق القاعدة المحفوظة للملف/العامة)، و`writePdfToTarget()` (حفظ ذرّي بملف مؤقت ثم `rename` مع fallback للكتابة المباشرة أو لمجلد `View All` ثم استدعاء `AppState.bumpFileRev()`).
  - عمليات PDF: `mergePdfs`, `splitPdf`, `unlockPdf`, `compressPdf`, `watermarkPdfDialog` (علامة مائية مائلة/أعلى/أسفل مع لون وشفافية), `pageNumbersDialog` (ترقيم `1 / N` أو `1` في الأسفل وسط/يمين/يسار), `extractTextDialog` (الصفحة الحالية أو كل الصفحات مع نسخ للحافظة أو حفظ `.txt`).
  - `PickScreen`: يفتح `ImageGridPickerScreen` عند اختيار صور، ويعرض معاينة سريعة بالعين لملفات PDF.
  - `PdfToolsScreen`: مركز يضم **11 أداة PDF**، كل أداة تعرض `confirmCmd()` قبل فتحها.
- **`lib/pdf_editor.dart`**:
  - `AnnotateScreen`: محرر PDF غني مع Undo/Redo متعدد الخطوات (حتى 60 لقطة)، `PopScope` لتأكيد الخروج عند وجود تعديلات غير محفوظة، `InteractiveViewer` + عداد لمسات `Listener` للتكبير بإصبعين حتى `5x` بدون نقاط حبر عشوائية.
    - الأدوات (10): `select` (تحديد/نقل/تعديل نص/تحجيم/لون/تكرار/حذف)، `text` (نص عربي/إنجليزي بـ `Tajawal` مع حجم، B/I/U، محاذاة، لون وخلفية للتغطية فوق نص قديم)، `pen` (11 لوناً + سمك + شفافية)، `highlight` (5 ألوان + خيار خط مستقيم + سمك)، `whiteout` (تغطية بيضاء أو ملوّنة)، `eraser` (ممحاة عناصر)، `shape` (مربع/دائرة/خط/سهم مع خيار التعبئة)، `sign` (رسم توقيع ملون وحفظه مؤقتاً في الجلسة وتحريكه وتحجيمه)، `stamp` (أختام جاهزة بالعربي والتاريخ أو مخصصة)، `pan` (تحريك وتكبير).
    - تنقل بين الصفحات مع شبكة قفز سريعة توضح الصفحات المعدّلة، وزر مسح تعديلات الصفحة (قابل للتراجع).
    - عند الحفظ: تُحوَّل الصفحات المعدّلة فقط إلى JPEG عالي الدقة وتبقى الصفحات غير المعدّلة نصاً أصلياً متجهياً داخل الـ PDF.
  - `OrganizeScreen`: إعادة ترتيب بالسحب، تدوير يمين/يسار، تكرار، حذف (مع تأكيد)، إضافة صفحة A4 بيضاء، إدراج صور كصفحات PDF، معاينة كاملة لكل صفحة، Undo/Redo، وحفظ عبر نظام الحفظ الموحّد.
- **`lib/pdf_convert.dart`**:
  - `showImagePreview()` و`showPdfPagePreview()` (معاينة كاملة قابلة للتكبير مع زر تحديد/إلغاء تحديد حي).
  - `ImageGridPickerScreen`: شبكة صور 3 أعمدة (`cacheWidth: 280` لتجنب امتلاء الذاكرة)، بحث، تصفية حسب المجلد، شارات ترتيب التحديد، معاينة بالعين أو الضغط المطوّل، وشريط مصغّرات أسفل الشاشة.
  - `PdfToImagesScreen`: شبكة مصغّرات 2 عمود لصفحات PDF، تحديد الكل / إلغاء / نطاق، اختيار `PNG`/`JPG` ودقة `1.5x`/`2.0x`/`3.0x`، معاينة مكبّرة، تحويل الصفحات المحددة فقط، وخيار معاينة الصور الناتجة فوراً في `ImageScreen`.
  - `ImagesToPdfScreen`: منتقي صور تلقائي عند الفتح، مساحة عمل بصور مصغّرة مع ترتيب بالسحب وتدوير وحذف وإضافة صور ومعاينة كاملة، Undo/Redo، اسم الملف الناتج، مقاس الصفحة (`أصلي` / `A4 كامل` / `A4 هوامش`)، الجودة (`عالية` / `متوسطة`)، وخيار فتح ملف PDF الناتج فوراً.
- **`lib/tts_helper.dart` + `android/app/src/main/kotlin/com/viewall/view_all/MainActivity.kt`**:
  - عقد `MethodChannel('com.viewall/tts')`:
    - `speak({text, lang, rate})`: يكتشف العربية (`[\u0600-\u06FF]`) تلقائياً، ينتظر تهيئة `TextToSpeech` إن لم تكتمل، يقسّم النص إلى أجزاء `<= 3000` حرفاً (`QUEUE_FLUSH` للأول و`QUEUE_ADD` للباقي)، ويرسل `onDone` على الخيط الرئيسي فقط عند انتهاء الجزء الأخير مطابقاً للـ `speakSeq`.
    - `stop()`: يوقف القراءة ويبطل الـ callback المعلّق.
    - `TtsController.cycleRate()`: يدور بين السرعات `[0.75, 1.0, 1.25, 1.5, 2.0]`.

### مفاتيح `SharedPreferences`
| المفتاح | النوع | المعنى |
| --- | --- | --- |
| `theme` | `int` | مؤشر `ThemeMode` (`0` system, `1` light, `2` dark) |
| `lang` | `String` | `'ar'` أو `'en'` (الافتراضي `'ar'`) |
| `lock` | `bool` | تفعيل قفل البصمة/PIN |
| `favs` | `List<String>` | مسارات الملفات المفضلة |
| `recents` | `List<String>` | آخر 50 ملفاً تم فتحها |
| `sort` | `int` | مؤشر `SortBy` (`0` name, `1` date, `2` size, `3` type) |
| `asc` | `bool` | ترتيب تصاعدي (`true`) أو تنازلي (`false`) |
| `pdfSaveMode` | `int` | مؤشر `PdfSaveMode` الافتراضي (`0` ask, `1` same, `2` copy) |
| `confirmCommands` | `bool` | عرض تنبيه وتأكيد قبل تنفيذ الأوامر (الافتراضي `true`) |
| `pdfSaveFile:<path>` | `int` | قاعدة الحفظ المحفوظة لملف PDF محدد (`1` same, `2` copy) |
| `pg:<path>` | `int` | آخر صفحة مفتوحة في ملف PDF |
| `bm:<path>` | `List<String>` | أرقام الصفحات ذات العلامات المرجعية في ملف PDF |

---

## 4. سجل ما تم إنجازه بالتفصيل (اللي اتعمل)

- **`v1.0` (`ViewAll-phase1.apk` — commit `07b0019`):**
  - إنشاء مشروع Flutter بواجهة عربي/إنجليزي، مظهر فاتح/داكن/نظام، قفل بالبصمة/PIN، صلاحية الوصول الكامل للملفات.
  - 4 تبويبات سفلية (الرئيسية / الملفات / المفضلة / الإعدادات)، تصنيفات تلقائية لكل أنواع الملفات، تصفح المجلدات، فرز (الاسم/التاريخ/الحجم/النوع + تصاعدي/تنازلي)، بحث في الأسماء، وزر رجوع الهاتف خطوة بخطوة.
  - عارض PDF أساسي (حفظ آخر صفحة، وضع ليلي، الذهاب لصفحة، كلمة مرور، مشاركة) وعارض صور أساسي (سحب، تكبير، تدوير للعرض، عرض سلايد، مشاركة).
- **`v1.1` (`ViewAll-phase1b.apk` — commit `0e02eb5`):**
  - البحث داخل نص PDF، علامات مرجعية، لوحة مصغّرات وفهرس.
  - النسخة الأولى من أدوات PDF (دمج، تقسيم، ترتيب، تعليق وتوقيع مبدئي، ضغط، تحويل PDF↔صور، فك الحماية).
- **`v1.2.0+3` (`ViewAll-v1.2.apk` — commit `522ac79` — الحالية):**
  - تطبيق خط **`Tajawal` Bold / ExtraBold** بالكامل في الوضعين الفاتح والداكن.
  - **Undo / Redo** خطوة بخطوة في المحرر، ومنظم الصفحات، ومحول الصور إلى PDF.
  - نظام **الحفظ في نفس الملف أم إنشاء ملف جديد** مع خانة حفظ الاختيار لهذا الملف + قسم إدارة قواعد الحفظ في الإعدادات + إعادة تحميل ذرّية فورية في العارض.
  - ترقية شاملة لمحرر PDF (`AnnotateScreen`): نصوص عربية/إنجليزية منسّقة مع خلفية، أشكال، ممحاة عناصر، تغطية بيضاء، أختام، توقيع ملون قابل للتحريك والتحجيم، وتكبير بإصبعين حتى `5x`.
  - ترقية منظم الصفحات (`OrganizeScreen`): تدوير يمين/يسار، تكرار، إضافة صفحة بيضاء A4، إدراج صور كصفحات PDF، معاينة كاملة للصفحة.
  - إضافة **القراءة الصوتية (TTS)** الأصلية على أندرويد، و**العلامة المائية**، و**ترقيم الصفحات**، و**استخراج/نسخ النص** (أو حفظه `.txt`).
  - ترقية محوّلات **PDF ← صور** و**صور ← PDF** بشبكات مصغّرات ومعاينة كاملة وتصفية مجلدات واختيار صفحات محددة.
  - إضافة **تنبيه وتأكيد قبل تنفيذ الأوامر** (`confirmCmd`) و**تنبيهات عائمة فورية** (`notifyCmd`) عند التبديل بين الأدوات والأوضاع.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- الكود مرفوع ومتزامن على GitHub (`main`)، وجميع نسخ APK (`v1.0`, `v1.1`, `v1.2.0+3`) مرفوعة في مجلد Google Drive، ووثيقة `HANDOFF.md` مرفوعة ومحدّثة.
- **حالة التحقق:** `flutter analyze` نجح بـ **0 أخطاء و0 تحذيرات** (8 ملاحظات `info` فقط لـ deprecations في Flutter 3.50)، وبناء `flutter build apk --release` نجح (`80.6 MB`). **لم يُختبر التطبيق بعد على هاتف أندرويد فعلي أو محاكي.**
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v1.2.apk` على موبايل أندرويد لتسجيل أي ملاحظات/أخطاء، ثم البدء في **المرحلة 2A**.

### القيود التقنية المعروفة
1. **تحويل الصفحات المعدّلة إلى صور (Rasterization):** في `AnnotateScreen` تتحوّل الصفحات *المعدّلة فقط* إلى صور JPEG عالية الدقة (بينما تبقى الصفحات غير المعدّلة نصاً متجهياً أصلياً). في العلامة المائية وترقيم الصفحات والضغط تتحوّل جميع الصفحات إلى صور فيفقد النص القابل للتحديد والنسخ فيها.
2. **تشفير PDF بكلمة مرور جديدة:** غير مدعوم في مكتبة `pdfrx` (فك الحماية مدعوم ويعمل).
3. **تدوير الصور في `ImageScreen`:** للعرض فقط حالياً ولا يحفظ التدوير في الملف (يُستكمل في المرحلة 2A).
4. **مفتاح التوقيع:** نسخة الـ `release` موقّعة بمفتاح `debug` حالياً (مناسب للاستخدام الشخصي، لكن يجب إنشاء keystore ثابت قبل أي نشر عام).
5. **أداة `attach_project_resource`:** حدها الأقصى `8 MB`، لذا تُرفع ملفات الـ APK على Google Drive وليس كمرفق مشروع مباشر.
6. **توافق `permission_handler`:** لا تُرقّي `permission_handler` إلى `^13.x` إلا بعد تثبيت `android-37` (`compileSdk 37`).
7. **إرشادات الكود في Flutter 3.50:** استخدم `RadioGroup<T>` مع `RadioListTile<T>`، واستخدم `.withValues(alpha: ...)` بدلاً من `.withOpacity(...)`، و`return await` داخل `try/finally`، و`cacheWidth` عند عرض الصور في الشبكات لتجنب `OOM`.

---

## 6. خارطة الطريق القادمة بالكامل (اللي هيتعمل)

### المرحلة 2A — محرر الصور المتقدم + OCR + مدير الملفات الكامل
- **الصور:** قص (`Crop`)، فلاتر وتعديلات ألوان وسطوع/تباين، حفظ الصورة المعدّلة أو المدوّرة (مع خيار نفس الملف أم ملف جديد)، وعرض بيانات `EXIF`.
- **OCR:** استخراج النص العربي والإنجليزي من الصور (مع نسخ النص أو حفظه `.txt`).
- **مدير الملفات الكامل:** نسخ، نقل، إعادة تسمية، حذف، إنشاء مجلد جديد، تحديد متعدد، وعرض خصائص الملف/المجلد (مع تنبيهات التأكيد `confirmCmd` ومراعاة `PopScope`).

### المرحلة 2B — مشغل الفيديو والصوت الشامل
- التحكم بالسرعة، التشغيل في الخلفية، وضع صورة في صورة (`PiP`).
- دعم ملفات الترجمة `.srt`.
- إيكوالايزر ومؤشرات الصوت، وقوائم التشغيل (`Playlists`).
- تحكم بالإيماءات (سطوع / صوت / تقديم وتأخير).
- تكرار مقطع `A-B`، مؤقت نوم (`Sleep Timer`)، لقطة شاشة من الفيديو، وقص مقطع فيديو.

### المرحلة 3 — عارض ملفات Office (`Word / Excel / PowerPoint`)
- دعم `.doc/.docx`, `.xls/.xlsx`, `.ppt/.pptx`.
- **وضعان إلزاميان للعرض:**
  1. **عرض مناسب للموبايل** (Responsive Mobile View).
  2. **عرض كأنه كمبيوتر** (Desktop/PC Layout View) مع تكبير وتمرير أفقي/رأسي.

### المرحلة 4 — المضغوطة، النصوص والكود، الكتب، وملفات APK
- **ملفات مضغوطة (`ZIP / RAR / 7z / TAR / GZ`):** معاينة المحتويات، فك الضغط، وضغط ملفات/مجلدات جديدة.
- **نصوص وكود (`TXT / JSON / XML / MD / HTML / CSS / JS / Dart / CSV / LOG`):** تلوين الصيغة (Syntax Highlighting)، تعديل وحفظ، تنسيق JSON، ومعاينة Markdown.
- **كتب إلكترونية (`EPUB`):** فهرس الفصول، حجم الخط، ثيمات القراءة، ملاحظات وعلامات مرجعية.
- **ملفات `APK`:** عرض معلومات التطبيق والصلاحيات، مع زر تثبيت.

### المرحلة 5 — المزامنة السحابية والتشطيب النهائي
- مزامنة ونسخ احتياطي سحابي عبر Google Drive.
- تصميم أيقونة مخصصة للتطبيق وشاشة بداية (`Splash Screen`).
- إنشاء keystore ثابت لتوقيع الـ APK وتفعيل `--split-per-abi` لتقليل حجم ملف التثبيت.

---

## 7. بروتوكول التسليم الإلزامي بعد كل نسخة (Mandatory Post-Release Checklist)

> بعد إكمال أي نسخة جديدة من تطبيق **View All**، يجب تنفيذ الخطوات التالية بالترتيب بدون تخطي:

1. **رفع رقم النسخة** في `pubspec.yaml` (مثل `1.3.0+4`).
2. **التحليل والبناء:**
   ```bash
   cd /home/antigravity/view_all
   flutter analyze
   flutter build apk --release
   cp build/app/outputs/flutter-apk/app-release.apk /home/antigravity/ViewAll-vX.Y.apk
   ```
   (التأكد من `0 errors` و`0 warnings`، ومن نجاح بناء الـ APK).
3. **رفع نسخة APK الجديدة إلى Google Drive** داخل المجلد `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`:
   ```bash
   gdrive mutate upload /home/antigravity/ViewAll-vX.Y.apk --parent 11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x --json
   ```
   وجلب رابطها عبر `gdrive readonly url <NEW_APK_ID>`.
4. **تحديث ملف `HANDOFF.md`:**
   - تحديث الإصدار الحالي والتاريخ و`git commit` ورابط/ID النسخة الجديدة في جدول نسخ APK.
   - إضافة كل الميزات والتعديلات المنفّذة تحت قسم **"سجل ما تم إنجازه"**.
   - تحديث قسم **"النقطة الحالية والقيود"** وخارطة الطريق المتبقية.
5. **تحديث `HANDOFF.md` في نفس مكانه على Google Drive** (مع الحفاظ على نفس المعرّف والرابط):
   ```bash
   gdrive mutate update 1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL /home/antigravity/view_all/HANDOFF.md
   ```
6. **رفع الكود و`HANDOFF.md` إلى GitHub:**
   ```bash
   cd /home/antigravity/view_all
   git add -A
   git commit -m "vX.Y: <وصف التغييرات>"
   git push origin main
   git status -s && git ls-remote origin HEAD
   ```
7. **إبلاغ المستخدم** بروابط GitHub وGoogle Drive للنسخة الجديدة و`HANDOFF.md`، وتوضيح هل تم الاختبار على جهاز فعلي أم اكتُفي بالتحليل والبناء.
