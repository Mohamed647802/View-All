# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-23
> **الإصدار الحالي:** `v1.3.0+4` (`ViewAll-v1.3.apk`)
> **الحالة:** تم تطوير منظومة PDF لتعمل بالتعديل المباشر داخل صفحات الملف، والاختيار في البداية (هذا الملف أم نسخة جديدة + حفظ دائماً + تغييره من الإعدادات)، وكشف ملفات العرض فقط مع إنشاء نسخة محلية، وصور مصغّرة معبرة لكل أداة، وشريط تنقل جانبي، وأزرار تراجع/إعادة فعلية في الواجهة، بالإضافة إلى أداة تحويل صيغ الصور خارجاً على الشاشة الرئيسية. جاهز للتجربة العملية على هاتف أندرويد قبل البدء في المرحلة 2A.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `1.3.0+4` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ملفات شامل لجميع الأنواع، مع خصائص وإعدادات مخصصة لكل نوع ملف |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** في كامل التطبيق |
| **مستودع GitHub** | https://github.com/Mohamed647802/View-All (خاص `Private` — الفرع الرئيسي `main` — المالك `Mohamed647802`) |
| **مجلد إصدارات Google Drive** | [View All - Releases & Handoff](https://drive.google.com/drive/folders/11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x) (Folder ID: `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`) |
| **معرّف ملف `HANDOFF.md` على Drive** | [`1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL`](https://docs.google.com/document/d/1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL/edit?usp=drivesdk&ouid=116513029641891143139&rtpof=true&sd=true) (يُحدَّث نفس الملف عبر `gdrive mutate update` بعد كل نسخة) |
| **مجلد حفظ المخرجات داخل الهاتف** | `/storage/emulated/0/View All` (والصور المحوّلة داخل `Converted Images/`) |

### سجل نسخ الـ APK المرفوعة على Google Drive

| النسخة | اسم الملف | Git Commit | الحجم | Drive File ID | رابط التحميل / العرض | الحالة |
| --- | --- | --- | --- | --- | --- | --- |
| `v1.0` (Phase 1) | `ViewAll-phase1.apk` | `07b0019` | `73.3 MB` (`73,315,114` B) | `1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts` | https://drive.google.com/file/d/1fW0N5dNlGhQTLTD_k7aYALX2cQTmLSts/view?usp=drivesdk | مرفوعة على Drive |
| `v1.1` (Phase 1b) | `ViewAll-phase1b.apk` | `0e02eb5` | `78.8 MB` (`78,821,330` B) | `13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd` | https://drive.google.com/file/d/13L5iE3piTsHj9pih4RunhXg0SWj3Wrrd/view?usp=drivesdk | مرفوعة على Drive |
| `v1.2.0+3` | `ViewAll-v1.2.apk` | `522ac79` | `80.6 MB` (`80,637,177` B) | `1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_` | https://drive.google.com/file/d/1JyUuUTcEwsloNWaBjxhtv0i8pZRa1am_/view?usp=drivesdk | مرفوعة على Drive |
| `v1.3.0+4` (الحالية) | `ViewAll-v1.3.apk` | `a714f81` | `82.3 MB` (`82,307,605` B) | `1SfESSy_KR_0iitiOHF6BY_3qszO5t2YD` | https://drive.google.com/file/d/1SfESSy_KR_0iitiOHF6BY_3qszO5t2YD/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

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
| `pdfrx` | `^3.8.2` | عرض PDF، التعديل فوق الصفحات (`pageOverlaysBuilder`)، شريط التمرير (`PdfViewerScrollThumb`)، البحث، الفهرس، الصلاحيات (`permissions`)، استخراج النص، وتجميع/تدوير/حفظ الصفحات |
| `shared_preferences` | `^2.5.6` | حفظ الإعدادات، المفضلة، آخر الملفات، آخر صفحة، العلامات المرجعية، وخيار التعديل |
| `path_provider` | `^2.1.7` | مسارات التخزين |
| `permission_handler` | `^12.0.1` | صلاحية الوصول لكل الملفات (**مثبّتة على `^12.0.1` لأن الإصدار `13.x` يتطلب `compileSdk 37`**) |
| `share_plus` | `^13.3.1` | مشاركة الملفات |
| `local_auth` | `^3.0.4` | قفل التطبيق بالبصمة أو PIN/نمط الجهاز |
| `path` | `^1.9.1` | التعامل مع المسارات والامتدادات |
| `intl` | `^0.20.3` | دعم التنسيقات واللغة |
| `photo_view` | `^0.15.0` | عرض الصور وتكبيرها بسلاسة |
| `image` | `^4.14.0` | معالجة الصور وتحويل الصيغ (`JPG`/`PNG`/`WebP`/`BMP`/`GIF`/`TIFF`/`ICO`/`TGA`) داخل `compute()` isolates |
| `flutter_lints` (dev) | `^6.0.0` | قواعد تحليل الكود |

### الخطوط المضمّنة (`assets/fonts/`)
- `Tajawal-Bold.ttf` (`400`, `500`, `600`, `700`) و`Tajawal-ExtraBold.ttf` (`800`, `900`).

### الصلاحيات والـ Intents (`AndroidManifest.xml` & `MainActivity.kt`)
- `MANAGE_EXTERNAL_STORAGE`, `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, `USE_BIOMETRIC`.
- `<queries>`: `PROCESS_TEXT` و`TTS_SERVICE`.
- `<intent-filter>` لاستقبال ملفات **`application/pdf`** و**`image/*`** عبر `ACTION_VIEW` (`file://` و`content://`) من تطبيقات مثل WhatsApp/Drive/Gmail/Files.
- `MainActivity` (`FlutterFragmentActivity`):
  - قناة **`com.viewall/tts`** للقراءة الصوتية الأصلية (Arabic/English + تقسيم أجزاء `<= 3000` حرفاً + `onDone`).
  - قناة **`com.viewall/intent`** (`consumeInitialIntent` و`onOpenFile`): تنسخ ملفات `content://` إلى `cacheDir/view_only/` مع علم `viewOnly: true`، وتفحص `!File(path).canWrite()` لروابط `file://`.

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

### خريطة الملفات
- **`lib/core.dart`**:
  - التصنيفات `FType` (موسّعة للصور لتشمل `tif`, `tiff`, `ico`, `tga`)، `scanAll()`, `infoOf()`, `index`, `loadIndex()`, `fmtSize()`, `SortBy`, `AppState`, `PdfSaveMode { ask, same, copy }`, `fileRev`, `tr()`, `notifyCmd()`, `confirmCmd()`.
  - **`confirmCommands` معطّل افتراضياً (`false`)** حتى تفتح الأدوات مباشرة بدون نوافذ تأكيد مزعجة (وتبقى التأكيدات للعمليات الحذفة فقط وتنبيه ملفات العرض فقط).
- **`lib/tool_thumbs.dart`** *(جديد في v1.3)*:
  - `ThumbKind` وودجت `ToolThumb` (رسوم توضيحية مصغّرة مرسومة بـ `CustomPainter` معبّرة عن كل أداة وخيار: `sameFile`, `newCopy`, `annotate`, `organize`, `merge`, `split`, `compress`, `pdfToImg`, `imgToPdf`, `imgConvert`, `extractText`, `watermark`, `pageNumbers`, `unlock`, `thumbnails`, `nightMode`, `gotoPage`, `bookmark`, `favorite`, `share`, `tts`).
- **`lib/image_convert.dart`** *(جديد في v1.3)*:
  - `ImageConvertScreen`: تحويل صورة أو دفعة صور بين **`JPG`, `PNG`, `WebP` (Lossy/Lossless), `BMP`, `GIF`, `TIFF`, `ICO` (تحجيم تلقائي `<= 256×256`), `TGA`, `PDF`** مع التحكم في الجودة والمقاس (`100%`/`75%`/`50%`/`25%`)، ومعالجة قناة الشفافية على خلفية بيضاء لـ `JPG`/`PDF`، ومعاينة قبل/بعد وحفظ داخل `/storage/emulated/0/View All/Converted Images/`.
- **`lib/main.dart`**:
  - `ViewAllApp` بـ `navKey` عالمي و`_buildTheme` (خط `Tajawal` Bold/ExtraBold).
  - `_ShellState`: يستمع لقناة `com.viewall/intent` لفتح ملفات PDF والصور القادمة من خارج التطبيق وتمرير `forceViewOnly`.
  - `HomeTab`: قسم بارز **"الأدوات السريعة"** يضم بطاقتين مصوّرتين: **`أدوات PDF الشاملة`** (`PdfToolsScreen`) و**`تحويل صيغ الصور`** (`ImageConvertScreen`).
  - `SettingsTab`: قسم بارز في الأعلى **"خيار التعديل على ملفات PDF"** مع صور مصغّرة (`سؤالي في البداية عند التعديل` / `التعديل في نفس الملف دائماً` / `التعديل في نسخة جديدة دائماً`)، بالإضافة للمظهر واللغة والقفل وتفعيل تنبيهات فتح الأدوات وقواعد الحفظ القديمة إن وُجدت.
- **`lib/viewers.dart`**:
  - `openFile(..., forceViewOnly, startInEditMode)`.
  - `PdfScreen`:
    - **التعديل المباشر متعدد الصفحات** داخل صفحات `PdfViewer` عبر `pageOverlaysBuilder` مع التمرير الطبيعي (إيماءات `onTapUp` و`onScale*` فقط بدون خلط `onPan*`، والتمرير بإصبعين حتى أثناء تفعيل أداة الرسم).
    - **شريط أزرار فعلية رئيسي أسفل الـ AppBar:** **`تعديل` / `قراءة`**، **`تراجع` (`Undo`)**، **`إعادة` (`Redo`)**، **`حفظ`**، و**`أدوات`**.
    - **شريط تنقل جانبي رأسي غير مزعج (`viewerOverlayBuilder`)**: مسار شفاف + `PdfViewerScrollThumb` بعرض `48×30` يعرض `$page/$total` + أزرار دائرية صغيرة شبه شفافة للقفز لأول صفحة (`▲`) وآخر صفحة (`▼`).
    - **قائمة أدوات مصوّرة (`_showVisualToolsSheet`)**: تعرض كل أدوات الـ PDF وخيارات العارض مع `ToolThumb` بجانب كل خيار.
    - **كشف `View-Only`:** شارة `"للعرض فقط"` عند عدم قابلية الكتابة أو قيود الصلاحيات أو ملفات `content://` القادمة من تطبيقات أخرى، وتنبيه يتيح زر **`إنشاء نسخة`** لإنشاء نسخة محلية قابلة للتعديل والتبديل إليها فوراً.
    - **جلسة الحفظ الذكية:** تطلب اختيار **(هذا الملف أم نسخة جديدة + حفظ هذا الخيار دائماً)** في **بداية** التعديل فقط (إن لم يكن محفوظاً بالإعدادات)، وتُحدّث نفس النسخة في الحفظات التالية بدون تكرار ملفات `_edited (1)`.
    - **شريط القراءة الصوتية (TTS)** + بحث داخل النص + لوحة المصغّرات/الفهرس/العلامات + الوضع الليلي.
  - `ImageScreen`: يحتوي الآن على زر **`تحويل`** يفتح `ImageConvertScreen` مباشرة للصورة الحالية.
- **`lib/pdf_tools.dart`**:
  - دوال كشف القراءة فقط وجلسة التعديل: `isPdfViewOnly()`, `promptViewOnlyCreateCopy()`, `resolveUpfrontEditMode()`, `preparePdfEditSession()`, `writePdfToTarget()`.
  - تحديث `unlockPdf`, `compressDialog`, `watermarkPdfDialog`, `pageNumbersDialog` لاستخدام `preparePdfEditSession` من البداية بدون سؤال ثانٍ عند الحفظ.
  - `PdfToolsScreen`: قسم مستقل (اختر الأداة ثم اختر الملف مباشرة بدون نوافذ تأكيد)، كل بطاقة مزوّدة بـ `ToolThumb`، وأداة **`كتابة وتعليق وتوقيع`** تفتح `PdfScreen(file, startInEditMode: true)`.
- **`lib/pdf_editor.dart`**:
  - تم تصدير نموذج المحرر (`AnnType`, `EditTool`, `ShapeKind`, `AnnItem`, `paintAnnotations`, `hitTestAnnotation`, `showTextAnnotationDialog`, `showSignatureDialog`, `showStampPickerSheet`, `bakeAnnotationsToPdf`, `InlineEditBottomPanel`).
  - `InlineEditBottomPanel`: أزرار لمس فعلية معنونة (`تصفح`, `تحديد`, `نص`, `قلم`, `تظليل`, `تغطية`, `ممحاة`, `أشكال`, `توقيع`, `ختم`, `مسح الصفحة`) + شريط فرعي للألوان والسمك والشفافية وتحرير العنصر المحدد.
  - `OrganizeScreen`: يحدد هدف الحفظ في البداية عبر `preparePdfEditSession`، ويعرض أزراراً فعلية لـ **`تراجع`**, **`إعادة`**, **`+ بيضاء`**, **`+ صورة`**, **`حفظ`**.
- **`lib/pdf_convert.dart`**: شبكة صور بـ `cacheWidth: 280`، `PdfToImagesScreen`، و`ImagesToPdfScreen` مع Undo/Redo ومعاينة كاملة.
- **`lib/tts_helper.dart` + `MainActivity.kt`**: عقد `com.viewall/tts`.

### مفاتيح `SharedPreferences`
| المفتاح | النوع | المعنى |
| --- | --- | --- |
| `theme` | `int` | `ThemeMode` (`0` system, `1` light, `2` dark) |
| `lang` | `String` | `'ar'` أو `'en'` (الافتراضي `'ar'`) |
| `lock` | `bool` | تفعيل قفل البصمة/PIN |
| `favs` / `recents` | `List<String>` | المفضلة / آخر 50 ملفاً |
| `sort` / `asc` | `int` / `bool` | معيار واتجاه الفرز |
| `pdfSaveMode` | `int` | **`0` اسألني في البداية**، `1` في نفس الملف دائماً، `2` في نسخة جديدة دائماً |
| `confirmCommands` | `bool` | تأكيد قبل فتح الأدوات (**الافتراضي `false`**) |
| `pdfSaveFile:<path>` | `int` | قواعد سابقة لكل ملف (قابلة للحذف من الإعدادات) |
| `pg:<path>` / `bm:<path>` | `int` / `List<String>` | آخر صفحة / العلامات المرجعية |

---

## 4. سجل ما تم إنجازه بالتفصيل (اللي اتعمل)

- **`v1.0` (`ViewAll-phase1.apk` — commit `07b0019`):** هيكل Flutter، 4 تبويبات، متصفح ملفات وتصنيفات وفرز وبحث، عارض PDF وصور أساسي، قفل ببصمة/PIN.
- **`v1.1` (`ViewAll-phase1b.apk` — commit `0e02eb5`):** بحث داخل نص PDF، علامات مرجعية، مصغّرات وفهرس، ونسخة أولى من أدوات PDF.
- **`v1.2.0+3` (`ViewAll-v1.2.apk` — commit `522ac79`):** خط `Tajawal` Bold/ExtraBold، Undo/Redo، محرر PDF متكامل، منظم صفحات مع صفحة بيضاء وإدراج صور، TTS أصلي، علامة مائية، ترقيم صفحات، استخراج نص، محوّلات PDF↔صور بمصغّرات ومعاينة.
- **`v1.3.0+4` (`ViewAll-v1.3.apk` — commit `a714f81` — الحالية):**
  - إزالة النوافذ المزعجة قبل فتح الأدوات والانتقال إلى **التعديل المباشر داخل صفحات PDF** مع التمرير الطبيعي (`pageOverlaysBuilder`).
  - **سؤال الاختيار في بداية التعديل** (`التعديل في هذا الملف` أم `التعديل في نسخة جديدة`) + خانة **`حفظ هذا الخيار دائماً`** + إمكانية تغييره في **الإعدادات** بالخارج.
  - **كشف ملفات PDF للعرض فقط (`View-Only`)** عبر `ACTION_VIEW` (`com.viewall/intent`) وصلاحيات PDF وفحص قابلية الكتابة، مع تنبيه وزر **`إنشاء نسخة`** محلية قابلة للتعديل.
  - **صور مصغّرة توضيحية (`ToolThumb`)** بجانب جميع خيارات وأدوات PDF، وبطاقات قسم الأدوات، وخيارات التعديل، وقسم الإعدادات.
  - **شريط تنقل جانبي رأسي واضح وغير مزعج** (`PdfViewerScrollThumb` مع عداد الصفحات وأزرار القفز لأول/آخر صفحة).
  - **شريط أزرار فعلية معنونة** على الواجهة الرئيسية للـ PDF (`تعديل`/`قراءة`، **`تراجع`**، **`إعادة`**، **`حفظ`**، **`أدوات`**) وفي `OrganizeScreen` وشريط أدوات الرسم السفلي.
  - **أداة تحويل صيغ الصور (`ImageConvertScreen`)** على الشاشة الرئيسية (`JPG`/`PNG`/`WebP`/`BMP`/`GIF`/`TIFF`/`ICO`/`TGA`/`PDF`) وداخل عارض الصور.
  - الإبقاء على قسم **`أدوات PDF الشاملة`** مستقلاً (اختر الأداة ثم اختر الملف) مع إتاحة نفس الأدوات داخل أي PDF مفتوح.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم رفع الكود (`a714f81`) على GitHub (`main`)، ورفع `ViewAll-v1.3.apk` إلى مجلد Google Drive، وتحديث `HANDOFF.md`.
- **حالة التحقق:** `flutter analyze` نجح بـ **0 أخطاء و0 تحذيرات** (10 ملاحظات `info` فقط لـ deprecations في Flutter 3.50)، و`flutter build apk --release` نجح (`82.3 MB`). **لم يُختبر التطبيق بعد على هاتف أندرويد فعلي أو محاكي.**
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v1.3.apk` على موبايل أندرويد (خصوصاً التعديل المباشر بين الصفحات، التمرير بالشريط الجانبي، وفتح PDF للعرض فقط من تطبيق خارجي، وتحويل صيغ الصور)، ثم البدء في **المرحلة 2A**.

### القيود التقنية المعروفة
1. **تحويل الصفحات المعدّلة إلى صور (Rasterization):** في التعديل المباشر تتحوّل الصفحات *المعدّلة فقط* عند الحفظ إلى JPEG عالي الدقة (الصفحات غير المعدّلة تبقى نصاً متجهياً). العلامة المائية وترقيم الصفحات والضغط تحوّل كل الصفحات إلى صور.
2. **تشفير PDF بكلمة مرور جديدة:** غير مدعوم في `pdfrx` (فك الحماية مدعوم).
3. **تدوير الصور في `ImageScreen`:** للعرض فقط حالياً ولا يحفظ التدوير في الملف (يُستكمل في المرحلة 2A).
4. **مفتاح التوقيع:** توقيع `debug` للاستخدام الشخصي.
5. **توافق `permission_handler`:** مثبّتة على `^12.0.1` لتوافق `compileSdk 36`.
6. **قواعد Flutter 3.50:** `RadioGroup<T>`، `.withValues(alpha: ...)`، `return await` داخل `try/finally`، `cacheWidth` لشبكات الصور، وعدم خلط `onPan*` مع `onScale*` على نفس `GestureDetector`.

---

## 6. خارطة الطريق القادمة بالكامل (اللي هيتعمل)

### المرحلة 2A — محرر الصور المتقدم + OCR + مدير الملفات الكامل
- **الصور:** قص (`Crop`)، فلاتر وتعديلات ألوان وسطوع/تباين، حفظ الصورة المعدّلة أو المدوّرة (نفس الملف أم نسخة جديدة)، وعرض بيانات `EXIF`.
- **OCR:** استخراج النص العربي والإنجليزي من الصور (نسخ أو حفظ `.txt`).
- **مدير الملفات الكامل:** نسخ، نقل، إعادة تسمية، حذف، إنشاء مجلد جديد، تحديد متعدد، وخصائص الملف/المجلد.

### المرحلة 2B — مشغل الفيديو والصوت الشامل
- تحكم بالسرعة، تشغيل في الخلفية، صورة في صورة (`PiP`)، ترجمة `.srt`، إيكوالايزر، قوائم تشغيل، إيماءات (سطوع/صوت/تقديم)، تكرار `A-B`، مؤقت نوم، لقطة شاشة، وقص مقطع.

### المرحلة 3 — عارض ملفات Office (`Word / Excel / PowerPoint`)
- دعم `.doc/.docx`, `.xls/.xlsx`, `.ppt/.pptx` مع **وضعين**: عرض مناسب للموبايل وعرض كأنه كمبيوتر (`Desktop/PC View`).

### المرحلة 4 — المضغوطة، النصوص والكود، الكتب، وملفات APK
- **مضغوطة (`ZIP/RAR/7z/TAR/GZ`):** معاينة المحتويات، فك الضغط، وضغط ملفات جديدة.
- **نصوص وكود (`TXT/JSON/XML/MD/HTML/CSS/JS/Dart/CSV/LOG`):** تلوين الصيغة، تعديل وحفظ، تنسيق JSON، ومعاينة Markdown.
- **كتب (`EPUB`):** فهرس الفصول، حجم الخط، ثيمات القراءة، ملاحظات.
- **`APK`:** عرض معلومات التطبيق والصلاحيات والتثبيت.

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
