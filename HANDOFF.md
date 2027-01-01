# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-30
> **الإصدار الحالي:** `v2.0.0+11` (`ViewAll-v2.0.apk`)
> **الحالة:** اكتمل إصدار **`v2.0.0+11`** بالمزايا الثلاث الرئيسية المطلوبة: (1) **زر الإنشاء السريع المدمج (`+` صغير افتراضياً)** مع إمكانية تخصيص الحجم والنمط والشكل والمكان في الإعدادات مع معاينة مباشرة وزر استعادة، وإخفاء تلقائي أثناء التحديد المتعدد وهامش تمرير سفلي `80px` يمنع تغطية المحتوى، (2) **حزمة Office الكاملة بمستوى تطبيقات Word وExcel وPowerPoint** (`lib/office_parsers.dart`, `lib/excel_suite.dart`, `lib/word_ppt_suite.dart`) مع فتح وتحرير متدفق وسلس للملفات الكبيرة (`VirtualSpreadsheetViewport` + `ListView.builder` + صيغ حية `SUM/AVERAGE` + شرائح `16:9` وملاحظات متحدث وعرض تقديمي بليزر/حبر حي)، وتحسينات أداء وذاكرة عبر باقي العوارض (`CSV`/`Code`/`HTML`/`EPUB`/`Image`)، (3) **اكتشاف ذكي لملفات التطبيقات ومجلدات خاصة مخصّصة** (`lib/app_folders.dart` — واتساب، واتساب للأعمال، تيليجرام، فيسبوك/ماسنجر، إنستجرام، تيك توك، سناب شات، التحميلات، البلوتوث، الكاميرا، الماسح) مع إصلاح استبعاد `/Android/media`، وفحص `MediaStore` التكميلي، وربط مجلدات `SAF` مخصّصة من الإعدادات.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `2.0.0+11` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ومدير ومنشئ ملفات شامل لجميع الأنواع (الهاتف + SD + USB + SAF + `/Android/media` لتطبيقات المراسلة)، مع حزمة PDF احترافية، حزمة Office كاملة (Word/Excel/PowerPoint)، دعم قلم S Pen وحفظ ذري متدفق |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** (مع تحجيم مرن `80%..145%`) — أيقونة **View All** (مجلد متعدد أنواع الملفات بدون عين) + لون مجلدات مخصّص + زر `+` إنشاء مدمج قابل للتخصيص |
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
| `v2.0.0+11` (الحالية) | `ViewAll-v2.0.apk` | `d67c1f6` | `133.8 MB` (`133,840,291` B) | `11StNrYfnG8bLKcsI7UVKaA4lONQ3301J` | https://drive.google.com/file/d/11StNrYfnG8bLKcsI7UVKaA4lONQ3301J/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

> **ملاحظة:** ملفات `.apk` مستبعدة من مستودع GitHub عبر `.gitignore` بسبب حجمها الكبير؛ تُحفظ جميع نسخها في مجلد Google Drive أعلاه، بينما يُحفظ الكود والخطوط ونماذج OCR والأيقونات ووثيقة `HANDOFF.md` على GitHub.

---

## 2. بيئة التطوير والحزم المثبتة (Toolchain & Dependencies)

### البيئة الأساسية
- **Flutter:** `3.50.0` (channel `stable`)
- **Dart SDK:** `^3.14.0`
- **Java:** OpenJDK `21` (`21.0.13.0.3`)
- **Android SDK:** `/opt/android-sdk` — Platforms: `android-34`, `android-35`, `android-36` — CMake: `3.22.1`
- **Android Gradle (`android/app/build.gradle.kts`):** `compileSdk`, `minSdk`, `targetSdk` مرتبطة بـ `flutter.*` — `JVM_17` — مرآة Google GCS Maven Central (`https://maven-central.storage-download.googleapis.com/maven2/`) في `android/build.gradle.kts` لتفادي قيود `429` — قواعد R8 في `android/app/proguard-rules.pro` (بما فيها `-dontwarn com.gemalto.jp2.JP2Decoder` و`JP2Encoder`).
- **المسار المحلي للمشروع:** `/home/antigravity/view_all`

### الحزم في `pubspec.yaml`

| الحزمة | الإصدار | الغرض |
| --- | --- | --- |
| `material_ui` | `^1.1.0` | مكونات Material UI المضافة من قالب Flutter 3.50 |
| `cupertino_icons` | `^1.0.8` | أيقونات Cupertino |
| `pdfrx` | `^3.8.2` | عرض PDF، أوضاع العرض/الورق، الروابط التفاعلية، التعديل فوق الصفحات، البحث، الفهرس، واستخراج النص |
| `pdf` *(جديد v1.9)* | `^3.14.0` | توليد ملفات PDF متجهية عربية/إنجليزية (تحويل Office/Code/CSV/MD/HTML/EPUB، إنشاء PDF فارغ/مسطر/مربعات/منقّط، وملخص التعليقات) |
| `flutter_tesseract_ocr` *(جديد v1.9)* | `^0.4.32` | التعرف الضوئي أوفلاين (`Tesseract 4` مع `psm: 3`) لاستخراج النص العربي/الإنجليزي وطبقة `HOCR` القابلة للبحث |
| `shared_preferences` | `^2.5.6` | حفظ الإعدادات، المفضلة، آخر الملفات، آخر صفحة/فصل، العلامات المرجعية، المجلدات المثبّتة والحديثة، وترتيب الأدوات |
| `path_provider` | `^2.1.7` | مسارات التخزين |
| `permission_handler` | `^12.0.1` | صلاحية الوصول لكل الملفات (**مثبّتة على `^12.0.1` لأن الإصدار `13.x` يتطلب `compileSdk 37`**) |
| `share_plus` | `^13.3.1` | مشاركة الملفات (مفرد ومتعدد) |
| `local_auth` | `^3.0.4` | قفل التطبيق بالبصمة أو PIN/نمط الجهاز |
| `path` | `^1.9.1` | التعامل مع المسارات والامتدادات |
| `intl` | `^0.20.3` | دعم التنسيقات واللغة |
| `photo_view` | `^0.15.0` | عرض الصور وتكبيرها بسلاسة |
| `image` | `^4.14.0` | معالجة الصور وتحويل الصيغ وتعديلات التدوير/القلب/القص/الحجم وفلاتر الماسح الضوئي |
| `archive` | `^4.8.0` | قراءة وفك ضغط وضغط `ZIP`, `TAR`, `GZ` وبناء/قراءة `DOCX`/`XLSX`/`PPTX`/`EPUB` |
| `xml` *(ترقية v1.9)* | `^7.0.1` | تحليل ملفات XML داخل `Office` و`EPUB` (مطلوب لـ `pdf ^3.14.0`) |
| `html` | `^0.15.7` | استخراج نص فصول الكتب الإلكترونية `EPUB` و`HTML` وتحليل `HOCR` |
| **`com.tom-roush:pdfbox-android`** *(أندرويد أصلي v1.9)* | `2.0.27.0` | المحرك المتجهي `PdfProEngine.kt`: طبقة `__viewall_layer_v2.json`، التسطيح، تشفير `AES-256`، `AcroForms`، Metadata، قص الهوامش، OCR، والطمس الأمني |
| `flutter_lints` (dev) | `^6.0.0` | قواعد تحليل الكود |

### الأصول والخطوط (`assets/`)
- **`assets/app_icon.png`**: أيقونة **View All** المخصصة داخل التطبيق (`256×256`).
- **`assets/tessdata/`** *(جديد v1.9)*: نماذج OCR الأوفلاين (`ara.traineddata` `1.43 MB`، `eng.traineddata` `4.11 MB`) + `assets/tessdata_config.json`.
- **الأيقونات الأصلية (`android/app/src/main/res/`):** `mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` + `ic_launcher_round.png` + `ic_launcher_foreground.png` + `mipmap-anydpi-v26/ic_launcher.xml` + `ic_launcher_round.xml` + `drawable/ic_launcher_background.xml`.
- **الخطوط المضمّنة (`assets/fonts/`):** `Tajawal` (الواجهة + PDF عريض) + `Cairo` (PDF عادي), `Amiri`, `Almarai`, `Changa`, `ReemKufi`, `ArefRuqaa`, `IBMPlexSansArabic`.

### القنوات الأصلية (`MainActivity.kt` & `PdfProEngine.kt`)
- **`com.viewall/pdf_pro`** *(جديد v1.9)*: `loadEmbeddedLayer`, `saveVectorAnnotations`, `flattenPdf`, `encryptPdf`, `getMetadata`, `setMetadata`, `getFormFields`, `fillFormFields`, `cropPages`, `resetCrop`, `embedOcrSearchableLayer`, `applyTrueRedaction`, `printPdf` (`PrintManager`), `openExternalUri`, و`captureCameraPhoto` (عبر `FileProvider`).
- **`com.viewall/tts`**: القراءة الصوتية الأصلية.
- **`com.viewall/intent`**: استقبال `ACTION_VIEW` و`ACTION_SEND` (**بما فيها `*/*` لأي نوع ملف مخصّص** مع الحفاظ على الامتداد الأصلي للملفات الواردة).
- **`com.viewall/media`**: مشغّل فيديو/صوت أصلي + `volume` (كتم/تشغيل) *(جديد v1.9)* + `captureFrame` (التقاط صورة من أي لحظة بالفيديو) *(جديد v1.9)*.
- **`com.viewall/apk`**: فحص (`inspect`) وتثبيت (`install`) حزم APK عبر `FileProvider`.
- **`com.viewall/files`**: `getThumbnail`, `openWith`, `mediaInfo`, `storageInfo`, `listVolumes`, `saveViaSystemPicker` (`ACTION_CREATE_DOCUMENT` / SAF), **`listMediaStoreFiles`** *(جديد v2.0)*، **`pickVisualImage`** *(جديد v2.0)*، **`pickSafFolderCopy`** *(جديد v2.0 — `ACTION_OPEN_DOCUMENT_TREE`)*، ومستقبل البث التلقائي `onVolumesChanged`.

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

### خريطة الملفات الجديدة والمحدّثة في `v2.0.0+11`
- **`lib/app_folders.dart`** *(جديد v2.0)*: تعريف `kPresetAppFolders` (11 مجلداً مصنّفاً تشمل واتساب، واتساب للأعمال، تيليجرام، فيسبوك/ماسنجر، إنستجرام، تيك توك، سناب شات، التحميلات، البلوتوث، الكاميرا، والماسح) + اكتشاف ديناميكي لـ `/Android/media/<pkg>`، أيقونات ومصغّرات `AppFolderThumbnail`، أسماء ودّية `friendlyFolderDisplay`، حوار ربط مجلدات SAF `addCustomAppFolderDialog`، وواجهات `HomeAppFoldersSection`، `FilesAppShortcutsStrip`، `CategoryAppFoldersStrip`، `AllAppFoldersScreen`، و`AppFolderViewerScreen`.
- **`lib/office_parsers.dart`** *(جديد v2.0)*: محلّل Office متدفق غير حاجب (`parseRichOfficeFile({'path': ...})`) عبر `xml_events.dart` (يستخدم `.value` المتوافق مع `xml 7.x`) يدعم `XLSX`/`XLTX`/`ODS` (حتى `100k` صف)، `CSV`/`TSV` بكشف الفاصل تلقائياً، `DOCX`/`DOTX`/`ODT` مع استخراج الصور، `RTF` عربي (`\uN` + Windows-1256)، و`PPTX`/`POTX`/`ODP` مع الصور وملاحظات المتحدث + محرك صيغ `ExcelFormulaEngine` + بنّاءات حفظ غير متزامنة `buildRichXlsxBytes` / `buildRichDocxBytes` / `buildRichPptxBytes` (`0` استدعاءات `readAsBytesSync(`).
- **`lib/excel_suite.dart`** *(جديد v2.0)*: `VirtualSpreadsheetViewport` (تمرير فائق السرعة بـ `itemExtent` ثابت ومزامنة أفقية وتجميد العناوين والصف/العمود الأول) + `ExcelSuiteScreen` (قوالب بصيغ حية `SUM`/`AVERAGE`، شريط تبويبات `Home`/`Formulas`/`Data & View`، مربع الاسم و`fx`، تصفية تلقائية، فرز، أوراق متعددة، Undo/Redo، شريط إحصائيات، حفظ تلقائي، وتصدير PDF).
- **`lib/word_ppt_suite.dart`** *(جديد v2.0)*: `WordSuiteScreen` (محرر Word كسول بـ `ListView.builder`، خطوط وتنسيقات B/I/U/S وألوان وتظليل وأنماط عناوين ومحاذاة وجداول وصور أصلية وفواصل صفحات وتخطيط طباعة A4 ورأس/تذييل ومخطط مستند وبحث واستبدال وإحصائيات و4 سمات ورق وS Pen وTTS) + `PowerPointSuiteScreen` و`PresentationPlayerScreen` (لوحة `16:9`، شريط مصغّرات، 6 سمات، ملاحظات متحدث، مؤشر ليزر وحبر حي ومؤقت وتقديم تلقائي).
- **`android/app/src/main/AndroidManifest.xml` & `MainActivity.kt`**: إضافة أنواع `dotx`/`xltx`/`potx`/`odt`/`ods`/`odp`/`tsv` لمرشحات `ACTION_VIEW`/`ACTION_SEND`/`octet-stream` و`knownExtensions`/`extensionForMime`/`mimeForExtension`، مع تنفيذ `listMediaStoreFiles`، `launchPickVisualImage` (`reqPickImage = 9044`)، و`launchPickSafTree` + `resolveTreeDirPath` (`reqPickSafTree = 9045`).
- **`lib/core.dart`**: إضافة امتدادات Office/OpenDocument الجديدة، إصلاح `scanAllVolumes` لاجتياز `/Android/media` فقط (مع تخطي `Android/data` و`Android/obb` ومجلدات الكاش والمصغّرات)، دمج `extraScanDirs` و`listMediaStoreFiles` داخل `loadIndex`، وإضافة `CreateFabStyle`/`CreateFabShape`/`CreateFabPosition` وحقول ومفاتيح Office وCreate FAB.
- **`lib/viewers.dart` & `lib/office_studio.dart` & `lib/other_viewers.dart`**: توجيه `FType.office` و`showCreateNewHubSheet` و`openTableEditorFromFile` نحو الحزمة الجديدة (`ExcelSuiteScreen`/`WordSuiteScreen`/`PowerPointSuiteScreen`)، إضافة زر `HD` واستخدام `ResizeImage.resizeIfNeeded(2560)` في `ImageScreen`، تخزين مؤقت لـ `CodeViewerScreen` + عرض `CSV` بـ `VirtualSpreadsheetViewport` + معاينة HTML كسولة + شريط قفز `%` للملفات الضخمة، محوّل `parseOfficeFilePublic` فوق `parseRichOfficeFile`، وعرض فقرات `EPUB` بـ `ListView.builder`.
- **`lib/main.dart`**: ويدجت `AppCreateFab` المدمج الافتراضي (`smallPlus`، يختفي تلقائياً أثناء التحديد المتعدد أو عند اختيار `hidden`) مع هامش سفلي `80px` في كل القوائم والشبكات، ودمج أقسام مجلدات التطبيقات وأسمائها الودّية، وإضافة 3 أقسام إعدادات جديدة (`زر الإنشاء السريع (+)` بمعاينة مباشرة وزر استعادة، `إعدادات ملفات Office`، و`مجلدات التطبيقات`).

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
| `createFabStyle` *(جديد v2.0)* | `int` | نمط/حجم زر الإنشاء (`0=smallPlus` افتراضي، `1=miniPill`، `2=regularPlus`، `3=extendedPill`، `4=hidden`) |
| `createFabShape` *(جديد v2.0)* | `int` | شكل زر الإنشاء (`0=circle` افتراضي، `1=roundedSquare`، `2=stadium`، `3=diamond`) |
| `createFabPosition` *(جديد v2.0)* | `int` | موضع زر الإنشاء (`0=end` افتراضي، `1=start`، `2=center`) |
| `officeOpenInEdit` *(جديد v2.0)* | `bool` | فتح ملفات Office في وضع التعديل مباشرة (افتراضي `false`) |
| `wordPrintLayout` *(جديد v2.0)* | `bool` | تخطيط طباعة A4 افتراضياً في Word (افتراضي `false`) |
| `excelDirectionMode` *(جديد v2.0)* | `int` | اتجاه أوراق Excel (`0=تلقائي`، `1=RTL`، `2=LTR`) |
| `autoSaveOffice` *(جديد v2.0)* | `bool` | الحفظ التلقائي لملفات Office (افتراضي `true`) |
| `extraScanDirs` *(جديد v2.0)* | `List<String>` | المجلدات الإضافية المربوطة عبر SAF أو الإدخال اليدوي |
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
- **`v1.9.0+10` (`ViewAll-v1.9.apk` — commit `76030fd`):**
  - حزمة PDF الاحترافية الكاملة (المحاور الـ 5)، متصفح الحفظ الشامل (`lib/universal_save.dart`)، استوديو إنشاء `OOXML`/`PDF`/`ZIP` (`lib/office_studio.dart`)، وأساسيات كل قسم وعارض + عارض `UniversalFileViewerScreen` لملفات `FType.other`.
- **`v2.0.0+11` (`ViewAll-v2.0.apk` — commit `d67c1f6` — الحالية):**
  1. **زر الإنشاء السريع المدمج (`AppCreateFab`):**
     - استبدال الزر الممتد الكبير بزر **`+` صغير افتراضياً** مع إخفاء تلقائي أثناء التحديد المتعدد، وإضافة هامش سفلي `80px` لكل قوائم وشبكات الملفات والأقسام لمنع تغطية أي عنصر أسفل الشاشة.
     - قسم كامل في الإعدادات (`زر الإنشاء السريع (+)`) مع **معاينة مباشرة** وزر `افتراضي` لتخصيص النمط/الحجم (`smallPlus`, `miniPill`, `regularPlus`, `extendedPill`, `hidden`)، الشكل (`circle`, `roundedSquare`, `stadium`, `diamond`)، والمكان (`end`, `start`, `center`).
  2. **حزمة Office الكاملة وأداء سلس للملفات الكبيرة:**
     - `lib/office_parsers.dart`: محلّل متدفق عبر `xml_events.dart` (حتى `100k` صف في `XLSX`/`XLTX`/`ODS`، `CSV`/`TSV` بكشف الفاصل تلقائياً، `DOCX`/`DOTX`/`ODT` مع الصور، `RTF` عربي، `PPTX`/`POTX`/`ODP` مع الصور والملاحظات)، وبنّاءات حفظ غير متزامنة خالية تماماً من `readAsBytesSync(`.
     - `lib/excel_suite.dart`: `VirtualSpreadsheetViewport` + `ExcelSuiteScreen` (صيغ حية، شريط تبويبات، `fx` ومربع الاسم، تصفية وفرز، أوراق متعددة، Undo/Redo، حفظ تلقائي، وتصدير PDF).
     - `lib/word_ppt_suite.dart`: `WordSuiteScreen` (قائمة فقرات كسولة، تنسيقات Word الكاملة، جداول، صور أصلية، فواصل صفحات، تخطيط طباعة A4، رأس/تذييل، مخطط مستند، بحث واستبدال، 4 سمات ورق، S Pen، وTTS) + `PowerPointSuiteScreen` و`PresentationPlayerScreen` (`16:9`، 6 سمات، ملاحظات متحدث، ليزر وحبر حي، ومؤقت وتقديم تلقائي).
     - تحسينات الأداء في باقي العوارض: تخزين مؤقت لـ `CodeViewerScreen` + جدول `CSV` بـ `VirtualSpreadsheetViewport` + معاينة HTML كسولة + شريط قفز `%` للملفات الضخمة، فقرات `EPUB` كسولة بـ `ListView.builder`، ووضع توفير الذاكرة (`ResizeImage` + زر `HD`) في `ImageScreen`.
  3. **اكتشاف ذكي لملفات التطبيقات ومجلدات خاصة (`lib/app_folders.dart`):**
     - إصلاح استبعاد `/Android/media` داخل `scanAllVolumes` (مع الاستمرار في تخطي `Android/data` و`Android/obb` ومجلدات الكاش والمصغّرات)، وإضافة `listMediaStoreFiles` التكميلي وربط مجلدات `SAF` عبر `pickSafFolderCopy` (`ACTION_OPEN_DOCUMENT_TREE`).
     - إظهار مجلدات مخصّصة بأيقونات وأسماء واضحة لـ **واتساب**، **واتساب للأعمال**، **تيليجرام**، **فيسبوك/ماسنجر**، **إنستجرام**، **تيك توك**، **سناب شات**، **التحميلات**، **البلوتوث**، **الكاميرا**، و**الماسح** في الرئيسية وتبويب الملفات وداخل الأقسام وشاشة `AllAppFoldersScreen`.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم حفظ ورفع كود **`v2.0.0+11`** (source commit **`d67c1f6`**) على GitHub (`main`)، وبناء ورفع **`ViewAll-v2.0.apk`** (`133.8 MB` / `133,840,291` B — Drive ID: `11StNrYfnG8bLKcsI7UVKaA4lONQ3301J`) إلى Google Drive، وتحديث `HANDOFF.md` (محلياً وفي Drive بنفس المعرّف `1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL`) و`README.md`.
- **حالة التحقق:** `rg -n "readAsBytesSync\(" lib/` أظهر **`0` نتائج**، و`flutter analyze --no-pub` نجح بـ **`0 errors` و`0 warnings`** (`126` ملاحظة `info` فقط لـ deprecations معروفة في Flutter 3.50 و`xml 7.x`)، وبناء `flutter build apk --release` نجح تماماً (`133.8 MB` في `269.7s`). **تنبيه مهم:** تم التحقق داخل بيئة السحابة فقط (تحليل ثابت + بناء APK)، **ولم يُختبر التطبيق بعد عملياً على هاتف أندرويد أو تابلت سامسونج فعلي.**
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v2.0.apk` على الجهاز الفعلي للتأكد من (1) ظهور مجلدات واتساب وتيليجرام من `/Android/media` و`MediaStore`، (2) سلاسة فتح وتحرير ملفات Word/Excel/PowerPoint الكبيرة، و(3) مناسبة حجم ومكان زر `+` المدمج، ثم استكمال المزايا المتقدمة للأقسام الأخرى حسب أولوية المستخدم.

### القيود التقنية المعروفة
1. **صيغ الأرشيف `RAR` و`7z`:** للعرض/المشاركة/الحفظ فقط حالياً (فك الضغط المباشر مدعوم لـ `ZIP`, `TAR`, `GZ` بالإضافة لفتح محتوى `APK`/`EPUB`/`DOCX`/`XLSX`/`PPTX`).
2. **ملفات Office القديمة (`.doc/.xls/.ppt`):** تُعرض باستخراج النصوص المقروءة (`UTF-16LE` يدعم العربية) مقارنة بدعم التحرير والحفظ الكامل لـ `.docx/.xlsx/.pptx`.
3. **بعض كوديكات الفيديو (`.mkv`/AC3):** تعتمد على دعم `MediaPlayer` في نظام أندرويد.
4. **مفتاح التوقيع:** توقيع `debug` للاستخدام الشخصي.
5. **حجم APK (`133.8 MB`):** بسبب تضمين مكتبة `Tesseract 4` الأصلية ونماذج `ara`/`eng` و`PDFBox-Android`؛ يمكن تقليصه لاحقاً عبر `--split-per-abi`.
6. **توافق `permission_handler`:** مثبّتة على `^12.0.1` لتوافق `compileSdk 36`.
7. **إعدادات `Android/media` في بعض إصدارات أندرويد/MIUI/OneUI:** عند منع النظام قراءة مجلد تطبيق محدد مباشرة، يمكن ربطه يدوياً من الإعدادات عبر زر `إضافة أو إدارة مجلد تطبيق مخصّص` (`SAF ACTION_OPEN_DOCUMENT_TREE`).

---

## 6. خارطة الطريق القادمة (اللي هيتعمل)

- **خصائص متقدمة لقسم الصور:** فلاتر ألوان وسطوع/تباين/تشبّع، رسم حر/نصوص وملصقات متقدمة، عرض بيانات `EXIF`، وقص تفاعلي بالسحب، بالإضافة لـ OCR مباشر على الصور.
- **خصائص متقدمة لقسم الفيديو والصوت:** `PiP`، ترجمة `.srt`/`.vtt`، تشغيل بالخلفية مع إشعار تحكم، إيكوالايزر، إيماءات السطوع والصوت، تكرار `A-B`، وقص مقطع.
- **خصائص متقدمة لقسم Office والجداول:** صيغ حسابية متقدمة في `TableEditorScreen` (`=SUM`, `=AVG`)، تلوين خلايا وأحجام خطوط، وتحسين عرض الصور المدمجة داخل `DOCX`/`PPTX`.
- **خصائص متقدمة لقسم الكود والأرشيف:** تلوين الصيغة (`Syntax Highlighting`) للغات البرمجة، دعم فك ضغط `RAR`/`7z`، ومعاينة `Markdown` أغنى.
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

---

## تحديث الإصدار `v2.1.0+12` (`ViewAll-v2.1.apk` — 2027-01-01)
- دعم HEIC/HEIF، حفظ موضع التصفح، تسريع الإقلاع بالكاش والفحص المتوازي، تطوير مشغل الفيديو (LTR افتراضي + دبل تاب 10 ثواني + التالي بعد الحذف)، تثبيت المكان ومعاينة الملف أثناء التحديد، المحذوفة مؤخراً، وأزرار القفز لأعلى/أسفل.

---

## تحديث الإصدار `v2.2.0+13` (`ViewAll-v2.2.apk` — 2027-01-01)
- **إصلاح جذري لبطء وتقطيع تصفح القوائم (60/120 FPS):** إلغاء `setState()` من `AppScrollbar` أثناء التمرير واستبداله بـ `ValueNotifier` معزول لأزرار القفز.
- **إلغاء القراءة المتزامنة من القرص أثناء السكرول:** استبدال `d.listSync()` في صفوف المجلدات بكاش عدّ غير متزامن (`_AsyncFolderCountCache`)، واستخدام `indexMapByPath()` (O(1)) في فتح المجلدات والشبكات وآخر الملفات والمفضلة.
- **تسريع شامل للفرز والتصنيفات والمصغّرات:** خريطة هاش O(1) للامتدادات وتخزين `name`/`type` في `FInfo`، كاش لـ `groupFilesByApp` و`SelectableFileList`، طابور مصغّرات بأولوية العناصر الظاهرة (LIFO) و4 خيوط، وعزل `RepaintBoundary` مع `cacheExtent: 600`.
