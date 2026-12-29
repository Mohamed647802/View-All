# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-29
> **الإصدار الحالي:** `v1.8.0+9` (`ViewAll-v1.8.apk`)
> **الحالة:** تمت إضافة **منظومة قلم سامسونج تابلت الذكي (`S Pen`)** في PDF وOffice وEPUB والكود والصور وكل قوائم التطبيق (وضع التنقل السلس بدون تحديد نص عشوائي، تحديد النص، الكتابة الحساسة للضغط مع منع راحة اليد، التظليل، الممحاة التلقائية بالزر الجانبي أو قلب القلم، مؤشر الليزر، والملاحظات)، و**حل جذري لمشكلة الحفظ في الملفات الكبيرة** أيًا كان حجمها أو نوعها (حفظ متدفق `saveTo`، استبدال ذري محمي بـ `.va_bak_*` مع التراجع التلقائي، سجل تعديلات لحظي `PdfEditJournal`، فحص المساحة، بديل SD المحمي، وضغط/نسخ متدفق)، و**عرض صورة مجلد حقيقية لكل المجلدات ومجلدات الأقسام (وليس صورة PDF)** مع **منتقي لون المجلد في الإعدادات ونافذة حجم المصغّرات**.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `1.8.0+9` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ومدير ملفات شامل لجميع الأنواع (الهاتف + SD + USB)، مع دعم قلم S Pen وحفظ ذري متدفق للملفات الكبيرة |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** (مع تحجيم مرن `80%..145%`) — أيقونة **View All** (مجلد متعدد أنواع الملفات بدون عين) + لون مجلدات مخصّص |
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
| `v1.5.0+6` | `ViewAll-v1.5.apk` | `0015923` | `90.2 MB` (`90,174,258` B) | `1Tu7jkIP5a94Oh_LaAzrQgLKiveF11WwG` | https://drive.google.com/file/d/1Tu7jkIP5a94Oh_LaAzrQgLKiveF11WwG/view?usp=drivesdk | مرفوعة على Drive |
| `v1.6.0+7` | `ViewAll-v1.6.apk` | `7359f1b` | `91.2 MB` (`91,241,658` B) | `1EFnEqzElPbpVoGZmUOkLjxvDM9CLY30W` | https://drive.google.com/file/d/1EFnEqzElPbpVoGZmUOkLjxvDM9CLY30W/view?usp=drivesdk | مرفوعة على Drive |
| `v1.7.0+8` | `ViewAll-v1.7.apk` | `b543c16` | `91.3 MB` (`91,286,190` B) | `1iNqiuikadTvgw7acSeumFXxmAtkKmiV-` | https://drive.google.com/file/d/1iNqiuikadTvgw7acSeumFXxmAtkKmiV-/view?usp=drivesdk | مرفوعة على Drive |
| `v1.8.0+9` (الحالية) | `ViewAll-v1.8.apk` | `4c810fe` | `92.3 MB` (`92,303,090` B) | `1E0cmgiCblzmC8vgE7ftX_fJKnX88cjim` | https://drive.google.com/file/d/1E0cmgiCblzmC8vgE7ftX_fJKnX88cjim/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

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
- **`com.viewall/files`**: يعمل على خلفية `Executors.newFixedThreadPool(2)`:
  - `getThumbnail`: توليد وتخزين مصغّرات عالية الدقة (`cacheDir/thumbs/`) لـ `pdf` (`240px`), `video` (`240px`), `audio` (`256px`), `apk` (`160px`).
  - `openWith`: فتح أي ملف عبر تطبيق آخر باستخدام `FileProvider` و`Intent.createChooser`.
  - `mediaInfo`: مدة الفيديو/الصوت، الدقة، الفنان، الألبوم، معدل البت.
  - `storageInfo`: المساحة الكلية والمتاحة عبر `StatFs`.
  - `listVolumes` *(جديد v1.6)*: اكتشاف كل وحدات التخزين المركّبة (الداخلية + بطاقات SD + فلاشات USB OTG) عبر `StorageManager.storageVolumes` + `getExternalFilesDirs(null)` + فحص `/storage` و`/mnt/media_rw`، مع نوع الوحدة وصلاحية الكتابة والمساحة.
  - **مستقبل البث التلقائي (`onVolumesChanged` — جديد v1.6):** يستمع لـ `ACTION_MEDIA_MOUNTED/UNMOUNTED/REMOVED/EJECT/BAD_REMOVAL` و`UsbManager.ACTION_USB_DEVICE_ATTACHED/DETACHED` لإعادة فهرسة الملفات فور تركيب/فصل SD أو USB.

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

### خريطة الملفات
- **`lib/safe_save.dart`** *(جديد v1.8)*:
  - محرك الحفظ الآمن والمتدفق لجميع الملفات الكبيرة: `cleanupStaleTempFiles()`, `checkEnoughDiskSpace()`, `streamCopyFile()` (مخزن مؤقت معاد الاستخدام `256 KB` مع التحقق من طول البايتات)، `atomicReplaceFile()` (استبدال ذري محمي بنسخة `.va_bak_*` للتراجع التلقائي + تحويل تلقائي إلى `/storage/emulated/0/View All/` عند حماية بطاقة SD)، `streamSavePdfDocument()` (كتابة `saveTo` على أجزاء `64 KB` + فحص ترويسة `%PDF-` + تحرير المقابض قبل التبديل)، `atomicWriteString()`، و`notifySaveResult()`.
  - **`PdfEditJournal`** و`PdfJournalSnapshot`: سجل تعديلات JSON جانبي لحظي (`< 3 ms`) لحفظ التعديلات والضغوط والملاحظات والصور واستعادتها عند أي انقطاع.
- **`lib/stylus_support.dart`** *(جديد v1.8)*:
  - منظومة قلم سامسونج تابلت الذكي (`S Pen`): `isStylusEvent()`, `isStylusEraserEvent()` (`invertedStylus` / `kSecondaryStylusButton`), `normalizeStylusPressure()`, `AdaptiveStylusText` (يمنع `SelectableText` من اعتراض سحب القلم إلا في وضع التحديد)، `StylusHoverAndLaserPainter` (مؤشر تحويم + أثر ليزر متلاشٍ)، `showStylusSettingsSheet()`, `StylusAdaptiveBar`, `StylusLayerStore` (`StylusLayerStroke`, `StylusLayerNote`, `StylusLayerData`), و`StylusSmartWorkspace` (مع منع راحة اليد عبر `GestureDetector.supportedDevices` وتصدير PNG/PDF).
- **`lib/core.dart`**:
  - `AppScrollBehavior` *(جديد v1.8)* لتفعيل التمرير بسلاسة باللمس والقلم والماوس ولوحة التتبع في كامل التطبيق، و`enum StylusMode` (`navigate`, `selectText`, `write`, `highlight`, `eraser`, `laser`, `note`)، و`kDefaultFolderColor` + `kFolderColorPresets` (10 ألوان)، وإعدادات القلم ولون المجلد في `AppState`.
  - `StorageVol`, `storageVolumes`, `refreshVolumes()`, `volumeForPath()`, `isVolumeRoot()`, `friendlyVolumeTitle()`, `volumeIcon()`, و`scanAllVolumes()` لفهرسة جميع وحدات التخزين (الهاتف + SD + USB).
  - أدوات التجاوب للتابلت: `isTablet()`, `isWideScreen()`, `adaptiveCols()`.
  - `BarDock` (`top`/`bottom`/`right`/`left`) وإعدادات `AppState`: `fontScale`, `thumbSize`, `categoryByFolder`, `pdfBarDock`, `editBarDock`, `tapPdfFullscreen`, ومجموعات `hiddenEditTools` / `hiddenPdfMenuTools` / `hiddenPdfHubTools`.
- **`lib/file_thumbs.dart`**:
  - `_FolderGraphicPainter` *(جديد v1.8)* لرسم أيقونة مجلد ثنائية الدرجة بلون `AppState.folderColor` داخل `FolderThumbnail`، وإعادة تصميم **`CategoryFolderThumbnail`** لعرض صورة مجلد حقيقية ملوّنة + شارة نوع القسم + عداد الملفات بدلاً من معاينة PDF.
  - تحويل `_extractEpubCoverToCache` للبث المتدفق (`InputFileStream` + `OutputFileStream`) وإضافة حد `50 MB` لفك مصغّرات الصور النادرة.
- **`lib/tool_thumbs.dart`**: إضافة مصغّرات `addImage`, `addPage`, `note`, و**`sPen`** *(جديد v1.8)*.
- **`lib/file_manager.dart`**:
  - استخدام `checkEnoughDiskSpace` و`streamCopyFile` في النسخ/النقل بين الهاتف وSD/USB، وضغط `ZIP` متدفق عبر `ZipFileEncoder`.
  - **`تحديد متعدد`** في قائمة كل ملف/مجلد، و**`pickDestinationFolderDialog`**، و**`copyOrMoveDirectToFolder`**، و**`showBatchInfoDialog`**، و**`showBatchActionsSheet`**، وودجت **`MultiSelectActionBar`**.
- **`lib/pdf_editor.dart`**:
  - دعم `pressures` في `AnnItem` و`NoteStroke` مع رسم الخطوط بحساسية ضغط القلم، واستبدال الحفظ الكامل بـ `commitPdfAnnotationsToFile` المتدفق.
  - `AnnType.image`, `AnnType.note`, `EditTool.note`, `EditTool.addImg`, `EditTool.addPage`, `showNoteEditorSheet`, `showAddImageSettingsDialog`, و`InlineEditBottomPanel`.
- **`lib/pdf_tools.dart` & `lib/pdf_convert.dart` & `lib/image_convert.dart`**:
  - استبدال كل استدعاءات `encodePdf()` و`readAsBytesSync()` بـ `streamSavePdfDocument()` و`streamCopyFile()`، وحماية `c.mounted` في `mergePdfs`.
  - `addPageToPdfDialog`, `PdfToolsScreen`, وشبكات `ImageGridPickerScreen` و`PdfToImagesScreen` المتجاوبة للتابلت.
- **`lib/viewers.dart`**:
  - `PdfScreen`: دمج `PdfEditJournal` للاستعادة اللحظية، تحرير عارض PDF قبل الاستبدال الذري (`_swappingFile`), زر `قلم S Pen` في الشريطين الأفقي والعمودي + `'spen'` في قائمة الأدوات، إصلاح `pdfrx` بتغيير `PdfTextSelectionParams` لمنع تحديد النص أثناء السحب بالقلم، شريط عائم لإجراءات التحديد (`نسخ`/`قراءة`/`كملاحظة`)، ومؤشر تحويم وليزر وممحاة بالزر الجانبي ومنع راحة اليد.
  - `ImageScreen`: دعم الرسم بـ `S Pen` وحساسية الضغط والحفظ الذري عبر `atomicReplaceFile` *(جديد v1.8)*.
- **`lib/other_viewers.dart`**:
  - `OfficeViewerScreen` و`EpubViewerScreen`: قراءة ZIP متدفقة + `AdaptiveStylusText` + `StylusSmartWorkspace`.
  - `CodeViewerScreen`: قارئ نوافذ `1.5 MB` للملفات الضخمة + حفظ ذري `atomicWriteString` + `StylusSmartWorkspace`.
- **`lib/main.dart`**:
  - تشغيل `cleanupStaleTempFiles()` في `main()`، وتطبيق `AppScrollBehavior()` على `MaterialApp`، وإضافة `FolderColorSelector` في `showThumbSizeSheet` و`SettingsTab`، وقسم إعدادات قلم سامسونج تابلت (`showStylusSettingsSheet`) في `SettingsTab`.
  - `Shell`, `FileTile`, `SelectableFileList`, `FilesTab` (الهاتف / SD / USB)، وتجميع الأقسام حسب وحدة التخزين والمجلدات.
- باقي الملفات (`lib/tts_helper.dart`) بدون تغيير عن `v1.5.0+6`.

### مفاتيح `SharedPreferences`
| المفتاح | النوع | المعنى |
| --- | --- | --- |
| `theme` / `lang` / `lock` | `int` / `String` / `bool` | المظهر / اللغة (`ar` افتراضي) / قفل البصمة/PIN |
| `favs` / `recents` | `List<String>` | المفضلة / آخر 50 ملفاً |
| `sort` / `asc` | `int` / `bool` | معيار واتجاه الفرز |
| `scrollbarAlways` | `bool` | `false` مع الحركة (افتراضي) / `true` دائم الظهور |
| `filesGridView` / `showHiddenFiles` | `bool` | عرض قائمة/شبكة / إظهار الملفات المخفية |
| `fontScale` | `double` | معامل حجم خط التطبيق (`0.80..1.45`، الافتراضي `1.0`) |
| `thumbSize` | `double` | حجم الصورة المصغّرة بالبكسل (`44..104`، الافتراضي `62`) |
| `categoryByFolder` | `bool` | `true` تجميع الأقسام حسب المجلدات (افتراضي) / `false` مسطّح |
| `pdfBarDock` / `editBarDock` | `int` | موضع الشريطين (`0` فوق، `1` تحت، `2` يمين، `3` يسار) |
| `tapPdfFullscreen` | `bool` | إخفاء/إظهار أشرطة PDF بضغطة عادية (افتراضي `true`) |
| `hiddenEditTools` / `hiddenPdfMenuTools` / `hiddenPdfHubTools` | `List<String>` | الأدوات المخفية من كل لوحة |
| `hideThumbYellowBorder` / `cleanFolderIcon` | `bool` | خيارات المصغّرات من `v1.7` (أُزيلت مفاتيح الإطار الأصفر من الواجهة لصالح منتقي لون المجلد الجديد) |
| `folderColor` *(جديد v1.8)* | `int` | قيمة ARGB للون المجلد المخصّص المختار من الإعدادات |
| `defaultStylusMode` *(جديد v1.8)* | `int` | الوضع الافتراضي لقلم S Pen (`StylusMode.navigate` افتراضياً) |
| `stylusPalmRejection` *(جديد v1.8)* | `bool` | منع لمسة راحة اليد أثناء استخدام القلم (افتراضي `true`) |
| `stylusPressure` *(جديد v1.8)* | `bool` | حساسية ضغط قلم S Pen (افتراضي `true`) |
| `stylusSideButtonEraser` *(جديد v1.8)* | `bool` | تحويل الزر الجانبي أو قلب القلم لممحاة تلقائياً (افتراضي `true`) |
| `stylusHoverCursor` *(جديد v1.8)* | `bool` | إظهار مؤشر التحويم عند تقريب القلم من الشاشة (افتراضي `true`) |
| `pdfSaveMode` / `autoSavePdf` / `confirmCommands` | `int` / `bool` | خيار حفظ PDF / الحفظ التلقائي / تأكيد الأوامر |
| `editToolsOrder` / `pdfMenuOrder` / `pdfHubOrder` | `List<String>` | ترتيب الأدوات المخصص |
| `pdfSaveFile:<path>` / `pg:<path>` / `bm:<path>` | `int` / `int` / `List<String>` | قواعد قديمة / آخر صفحة / العلامات المرجعية |

---

## 4. سجل ما تم إنجازه بالتفصيل (اللي اتعمل)

- **`v1.0` (`ViewAll-phase1.apk` — commit `07b0019`):** هيكل Flutter، 4 تبويبات، متصفح ملفات وتصنيفات وفرز وبحث، عارض PDF وصور أساسي، قفل ببصمة/PIN.
- **`v1.1` (`ViewAll-phase1b.apk` — commit `0e02eb5`):** بحث داخل نص PDF، علامات مرجعية، مصغّرات وفهرس، ونسخة أولى من أدوات PDF.
- **`v1.2.0+3` (`ViewAll-v1.2.apk` — commit `522ac79`):** خط `Tajawal` Bold/ExtraBold، Undo/Redo، محرر PDF متكامل، منظم صفحات مع صفحة بيضاء وإدراج صور، TTS أصلي، علامة مائية، ترقيم صفحات، استخراج نص، محوّلات PDF↔صور بمصغّرات ومعاينة.
- **`v1.3.0+4` (`ViewAll-v1.3.apk` — commit `a714f81`):** التعديل المباشر متعدد الصفحات، اختيار بداية التعديل، كشف `View-Only` مع زر `إنشاء نسخة`، `ToolThumb`، شريط تمرير جانبي، أزرار فعلية في الواجهة، وأداة تحويل صيغ الصور.
- **`v1.4.0+5` (`ViewAll-v1.4.apk` — commit `6d5f61a`):** `Open With` / `Share` لكل أنواع الملفات، عوارض الفيديو/الصوت/Office/الكود/الأرشيف/EPUB/APK، 8 خطوط عربية/إنجليزية، صف دائم لـ `حجم الخط`، إعادة الضغط للرجوع للتصفح، إعادة ترتيب كل الأدوات، والحفظ التلقائي الصامت للـ PDF.
- **`v1.5.0+6` (`ViewAll-v1.5.apk` — commit `0015923`):** شريط التنقل الجانبي التلقائي مع خيار الإعدادات، مدير ملفات رسمي كامل، صور مصغّرة حقيقية لكل نوع ملف، وأيقونة تطبيق مخصصة.
- **`v1.6.0+7` (`ViewAll-v1.6.apk` — commit `7359f1b`):** دعم SD/USB والتحديد المتعدد الكامل، تصميم التابلت، تحجيم الخط (`80%..145%`) والمصغّرات (`44..104 px`)، تجميع الأقسام حسب المجلدات، تحريك أشرطة PDF للجهات الأربع، أداة الملاحظة الغنية (`ملاحظة`)، أداتا `إضافة صورة` و`إضافة صفحة`، إخفاء/إظهار الأدوات مع الترتيب، وملء الشاشة بضغطة على PDF.
- **`v1.7.0+8` (`ViewAll-v1.7.apk` — commit `b543c16`):**
  - **تصفّح كل الأقسام حسب مكان التخزين أولاً:** عند فتح أي قسم تظهر أولاً بطاقات وحدات التخزين التي تحتوي هذا النوع فقط (`ذاكرة الهاتف`، `بطاقة SD`، `USB`) بالإضافة لخيار `كل وحدات التخزين معاً`، ثم المجلدات أو الملفات مع شريط تبديل سريع بين الوحدات.
  - **إصلاح زر الرجوع والتنقل:** توجيه زر الرجوع (`BackButton` و`PopScope`) للخروج من عرض الأقسام مباشرة إلى **شاشة وحدات التخزين والملفات (`FilesTab`)** وإزالة `PopScope` المتداخل وتوحيد إلغاء التحديد المتعدد عبر `activeSelectionClearer`، مع إضافة زر اختصار مباشر (`Icons.sd_storage_rounded`) في شريط الأقسام.
  - **عامل الفرز والفلترة `مكان الملف`:** إضافة `SortBy.location` و`locationSortKey()`، وشرائح فلترة أفقية حسب الوحدة في `SelectableFileList` و`PickScreen` و`ImageGridPickerScreen`، وإظهار اسم الوحدة أسفل كل ملف.
  - **خيارات إزالة الحدود الصفراء حول الصور المصغّرة:** إضافة `hideThumbYellowBorder` (افتراضي `true`) و`cleanFolderIcon` (اختياري) مع معاينة حية.
  - **إعادة تصميم أيقونة التطبيق بدون العين:** مجلد عصري زجاجي تخرج منه بطاقات ملونة لأنواع الملفات (`PDF`، `صور`، `فيديو`، `صوت`، `مستندات`، `كود </ >`، و`ZIP`) في `assets/app_icon.png` وجميع `mipmap-*` و`ic_launcher_background.xml`.
- **`v1.8.0+9` (`ViewAll-v1.8.apk` — commit `4c810fe` — الحالية):**
  - **منظومة قلم سامسونج تابلت الذكي (`S Pen` / Stylus):**
    - دعم شامل للقلم في **PDF وOffice (`DOCX`/`XLSX`/`PPTX`/القديمة) وEPUB والكود والصور** وفي كل قوائم التطبيق عبر `AppScrollBehavior`.
    - إضافة زر **`قلم S Pen`** البارز في شريط PDF الرئيسي (الأفقي والعمودي) وقائمة الأدوات (`'spen'`)، بالإضافة لشريط `StylusAdaptiveBar` ومساحة العمل `StylusSmartWorkspace` بـ 7 أوضاع: **تنقل سلس** (يصلح خلل `pdfrx` في تحويل سحب القلم لتحديد نص عشوائي)، **تحديد النص** مع شريط عائم (`نسخ` / `قراءة` / `كملاحظة`)، **كتابة بالقلم** بحساسية ضغط ومنع راحة اليد، **تظليل**، **ممحاة** (مع الممحاة التلقائية بالزر الجانبي أو قلب القلم)، **مؤشر ليزر** متلاشٍ، و**ملاحظات لاصقة**.
    - إضافة إعدادات القلم في `SettingsTab` ونافذة `showStylusSettingsSheet`.
  - **حل جذري ودائم لمشكلة الحفظ في الملفات الكبيرة (PDF / أرشيف / Office / كود / نقل SD↔USB):**
    - إزالة كل استدعاءات `encodePdf()` و`readAsBytesSync()` من `lib/` بالكامل.
    - حفظ PDF متدفق عبر `streamSavePdfDocument` (`saveTo` بأجزاء `64 KB` إلى ملف مؤقت مع التحقق من `%PDF-` وفحص المساحة مسبقاً)، وتحرير مقابض العارض الحية (`_swappingFile`) قبل الاستبدال الذري المحمي بـ `.va_bak_*` مع التراجع التلقائي والتحويل لمجلد الهاتف إذا كانت بطاقة SD محمية.
    - حفظ تعديلات لحظي (`< 3 ms`) عبر `PdfEditJournal` للاستعادة الآمنة بعد أي انقطاع، ونسخ ملفات متدفق `256 KB` (`streamCopyFile`)، وضغط/فك أرشيف `ZIP/TAR/GZ` متدفق، وقارئ نوافذ `1.5 MB` للملفات النصية/البرمجية الضخمة.
    - حفظ رسم القلم في `ImageScreen` بشكل ذري عبر `atomicReplaceFile`.
  - **صورة مجلد حقيقية + تخصيص لون المجلد:**
    - رسم أيقونة مجلد ثنائية الدرجة (`_FolderGraphicPainter`) لجميع المجلدات ومجلدات الأقسام (`CategoryFolderThumbnail`) مع شارة نوع القسم وعداد الملفات بدلاً من معاينة PDF.
    - إضافة منتقي لون المجلد (`FolderColorSelector` — 10 درجات) في الإعدادات ونافذة حجم المصغّرات مع استبدال خيارات الإطار الأصفر القديمة.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم رفع الكود (`4c810fe`) على GitHub (`main`)، ورفع `ViewAll-v1.8.apk` (`92.3 MB` / `92,303,090` B) إلى Google Drive، وتحديث `HANDOFF.md` و`README.md`.
- **حالة التحقق:** `flutter analyze --no-pub` نجح بـ **0 أخطاء و0 تحذيرات** (19 ملاحظة `info` فقط لـ deprecations معروفة في Flutter 3.50 لـ `material.dart` و`onReorder`)، وتأكدنا عبر `rg` من خلو `lib/` من `encodePdf(` و`readAsBytesSync(` (0 نتائج)، ونجح بناء `flutter build apk --release` (`92.3 MB` في `229.3s`). **لم يُختبر التطبيق بعد على تابلت سامسونج أو جهاز أندرويد فعلي داخل بيئة السحابة.**
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v1.8.apk` عملياً على تابلت سامسونج بالقلم (`S Pen`): اختبار وضع التنقل السلس مقابل تحديد النص والكتابة بحساسية الضغط ومنع راحة اليد والزر الجانبي كممحاة في PDF وOffice وEPUB والكود والصور، وتجربة الحفظ على ملفات PDF/أرشيف كبيرة (`200 MB–2 GB+`)، والتأكد من شكل ولون المجلدات الجديد.

### القيود التقنية المعروفة
1. **تحويل الصفحات المعدّلة إلى صور (Rasterization):** في التعديل المباشر تتحوّل الصفحات *المعدّلة فقط* عند الحفظ إلى JPEG عالي الدقة.
2. **صيغ الأرشيف `RAR` و`7z`:** للعرض/المشاركة حالياً (فك الضغط المباشر مدعوم لـ `ZIP`, `TAR`, `GZ`).
3. **ملفات Office القديمة (`.doc/.xls/.ppt`):** تُعرض باستخراج النصوص المقروءة فقط مقارنة بدعم XML الكامل لـ `.docx/.xlsx/.pptx`.
4. **بعض كوديكات الفيديو (`.mkv`/AC3):** تعتمد على دعم `MediaPlayer` في نظام أندرويد.
5. **تشفير PDF بكلمة مرور جديدة:** غير مدعوم في `pdfrx` (فك الحماية مدعوم).
6. **تدوير/قص الصور في `ImageScreen`:** للعرض فقط حالياً (بينما يُحفظ الرسم بـ `S Pen` ذرياً في الصورة أو كنسخة جديدة).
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
