# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-30
> **الإصدار الحالي:** `v1.9.0+10` (`ViewAll-v1.9.apk`)
> **الحالة:** اكتملت **حزمة PDF الاحترافية الكاملة (المحاور الـ 5)** (طبقة تعديلات متجهية قابلة لإعادة التحرير مع تظليل/تسطير/شطب النص + OCR عربي/إنجليزي أوفلاين وماسح مستندات بالكاميرا + أوضاع قراءة وتبويبات وتقسيم شاشة وقص هوامش وملخص تعليقات + نماذج `AcroForms` وتشفير `AES-256` وطباعة مباشرة وطمس أمني حقيقي + تحويل باقي الصيغ لـ PDF وروابط تفاعلية وبيانات وصفية)، بالإضافة إلى **متصفح الحفظ الشامل لأي ملف في أي مكان تختاره (`lib/universal_save.dart`)** مع إنشاء مجلدات وSAF، و**استوديو إنشاء وتعديل الجداول والمستندات (`lib/office_studio.dart` — XLSX/CSV، DOCX، PPTX، PDF فارغ/مسطر/مربعات، وZIP)**، و**استكمال أساسيات التعامل مع كل قسم وعارض** (بما فيها ملفات `Other` غير المصنّفة عبر عارض Hex/نص ذكي).

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `1.9.0+10` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ومدير ومنشئ ملفات شامل لجميع الأنواع (الهاتف + SD + USB + SAF)، مع حزمة PDF احترافية، استوديو جداول/مستندات، ودعم قلم S Pen وحفظ ذري متدفق |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** (مع تحجيم مرن `80%..145%`) — أيقونة **View All** (مجلد متعدد أنواع الملفات بدون عين) + لون مجلدات مخصّص |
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
| `v1.9.0+10` (الحالية) | `ViewAll-v1.9.apk` | `76030fd` | `132.3 MB` (`132,296,327` B) | `1Gn-dpw3gC79nDc2ZYTdNA376pbWg6xbM` | https://drive.google.com/file/d/1Gn-dpw3gC79nDc2ZYTdNA376pbWg6xbM/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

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
- **`com.viewall/files`**: `getThumbnail`, `openWith`, `mediaInfo`, `storageInfo`, `listVolumes`, **`saveViaSystemPicker`** *(جديد v1.9 — `ACTION_CREATE_DOCUMENT` / SAF)*، ومستقبل البث التلقائي `onVolumesChanged`.

---

## 3. الهيكل المعماري وخريطة الملفات والتخزين المحلي

### خريطة الملفات الجديدة والمحدّثة في `v1.9.0+10`
- **`android/app/src/main/kotlin/com/viewall/view_all/PdfProEngine.kt`** *(جديد v1.9)*: المحرك الأصلي لـ `PDFBox-Android` (ذاكرة مدعومة بالقرص `setupTempFileOnly`) لتشغيل الحفظ المتجهي (`__viewall_layer_v2.json`), التسطيح, تشفير `AES-256`, `AcroForms`, Metadata, قص الهوامش, طبقة البحث `OCR`, الطمس الأمني الحقيقي, والطباعة المباشرة عبر `PrintManager`.
- **`lib/universal_save.dart`** *(جديد v1.9)*: متصفح حفظ الملفات الشامل (`pickSaveLocationDialog` + `_SaveAsExplorerSheet`) مع دعم الهاتف/SD/USB/SAF، إنشاء/تسمية/تثبيت/حذف المجلدات الفارغة، البحث، معاينة الملفات، وحل التعارضات + `IncomingExternalFileBanner` و`ViewerQuickSaveButton` و`ViewerEssentialsPopupMenu`.
- **`lib/office_studio.dart`** *(جديد v1.9)*: منشئ ومحرّر `OOXML` القياسي (`buildXlsxBytes`, `buildDocxBytes`, `buildPptxBytes`, CSV RFC-4180)، `TableEditorScreen`، `DocxEditorScreen`، `PptxEditorScreen` + `PptxSlideshowScreen`، `createBlankPdfDialog` (فارغ/مسطر/مربعات/منقّط)، `UniversalFileViewerScreen` (لملفات `FType.other` بفحص magic + نص/HEX بصفحات `4 KB`)، و`showCreateNewHubSheet`.
- **`lib/pdf_pro_tools.dart`** *(جديد v1.9)*: `PdfProChannel`، أوضاع القراءة وألوان الورق (`showReadingModeSheet`)، قص الهوامش بالاكتشاف التلقائي، نماذج `AcroForms` التفاعلية، `lockPdfDialog` (`AES-256`)، `printPdfDialog`، `flattenPdfDialog`، `showPdfMetadataDialog`، `executeTrueRedaction`، و`AnnotationsSummaryTab`.
- **`lib/pdf_ocr_scanner.dart`** *(جديد v1.9)*: `PdfOcrScreen` (استخراج نص عربي/إنجليزي أوفلاين + HOCR Searchable PDF) و`DocumentScannerScreen` (كاميرا/معرض + قص تلقائي + فلاتر + OCR اختياري + حفظ عبر `pickSaveLocationDialog`).
- **`lib/doc_to_pdf.dart`** *(جديد v1.9)*: محوّل شامل (`Office`/`Code`/`CSV`/`MD`/`HTML`/`EPUB` → PDF عربي/إنجليزي متجهي) + `exportAnnotationsSummaryPdf` مع زر `اختيار المكان...`.
- **`lib/safe_save.dart`**: محرك الحفظ الآمن والمتدفق لجميع الملفات الكبيرة + دعم تسلسل `quads` في `PdfEditJournal`.
- **`lib/stylus_support.dart`**: منظومة قلم سامسونج تابلت الذكي (`S Pen`).
- **`lib/core.dart`**: توسيع امتدادات الملفات وفهرسة `FType.other` مع تخطي الملفات المؤقتة، وإعدادات PDF Pro (`vectorPdfSave`, `pdfViewLayout`, `pdfReadingTheme`, `pdfLockHorizontal`, `pdfTwoPageCover`)، وإعدادات الحفظ (`alwaysAskSaveDir`, `pinnedSaveDirs`, `recentSaveDirs`)، وذاكرة فصل/علامات `EPUB`، وإضافة `'save_as'` لقائمة PDF و`'new_pdf'` لأدوات PDF الشاملة.
- **`lib/tool_thumbs.dart`**: إضافة 15 مصغّرة جديدة (`ocr`, `scanner`, `docToPdf`, `cropMargins`, `forms`, `lockPdf`, `redact`, `flatten`, `printPdf`, `metadata`, `viewMode`, `splitView`, `annSummary`, `saveAs`, `newPdf`).
- **`lib/pdf_editor.dart`**: أنواع `underline`/`strikeout`/`redact` و`quads` ومسار الحفظ المتجهي غير المدمّر (`clearExistingVectorLayer`).
- **`lib/pdf_tools.dart`**: تنبيه OCR داخل `extractTextDialog`، إضافة `new_pdf` و10 أدوات احترافية جديدة في `PdfToolsScreen`، و`allowedTypes` في `PickScreen`/`pick`.
- **`lib/file_manager.dart`**: إضافة `حفظ نسخة في مكان تختاره...` و`تعديل الجدول` و`تعديل Word/PPTX` في قائمة الإجراءات + اختصارات الوصول السريع والمجلدات المثبّتة في `pickDestinationFolderDialog`.
- **`lib/other_viewers.dart`**: ترقية كل العوارض الـ 6 (`MediaViewerScreen`, `CodeViewerScreen`, `ArchiveViewerScreen`, `OfficeViewerScreen`, `EpubViewerScreen`, `ApkViewerScreen`) بأساسيات كل نوع وتكامل `universal_save.dart` و`office_studio.dart`، وتصدير `parseOfficeFilePublic`.
- **`lib/viewers.dart`**: دمج الطبقة المتجهية، `AcroForms`، الطمس الأمني، شريط التظليل/التسطير/الشطب/الطمس للنص المحدد، الروابط التفاعلية، أوضاع القراءة، التبويبات و`Split View`، تبويب ملخص التعليقات، شريط حفظ PDF الخارجي و`'save_as'`، وتوجيه `FType.other` لـ `UniversalFileViewerScreen`، وإضافة تعديل/قص/قلب/حجم الصور وحفظها في `ImageScreen`.
- **`lib/main.dart`**: إظهار كل التصنيفات الـ 10 + بطاقة `إنشاء ملف / جدول جديد` في `HomeTab`، شريط أساسيات القسم + زر `+ إنشاء` العائم في `FilesTab`، ومفتاح `اختيار مكان الحفظ دائماً عند التصدير` في `SettingsTab`.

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
| `vectorPdfSave` *(جديد v1.9)* | `bool` | الحفظ المتجهي غير المدمّر القابل لإعادة التحرير (افتراضي `true`) |
| `pdfViewLayout` *(جديد v1.9)* | `int` | وضع عرض صفحات PDF (`verticalContinuous`, `horizontalBook`, `horizontalContinuous`, `twoPageSpread`) |
| `pdfReadingTheme` *(جديد v1.9)* | `int` | فلتر ورق القراءة (`normal`, `night`, `sepia`, `highContrast`, `eyeGreen`) |
| `pdfLockHorizontal` / `pdfTwoPageCover` *(جديد v1.9)* | `bool` | قفل التمرير الأفقي / غلاف منفرد في وضع الصفحتين |
| `alwaysAskSaveDir` *(جديد v1.9)* | `bool` | سؤال المستخدم عن مكان الحفظ دائماً عند التصدير والتحويل |
| `pinnedSaveDirs` / `recentSaveDirs` *(جديد v1.9)* | `List<String>` | المجلدات المثبّتة وآخر 10 مجلدات حفظ |
| `epubCh:<path>` / `epubBm:<path>` *(جديد v1.9)* | `int` / `List<String>` | آخر فصل مقروء والعلامات المرجعية للكتب `EPUB` |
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
- **`v1.9.0+10` (`ViewAll-v1.9.apk` — commit `76030fd` — الحالية):**
  - **حزمة PDF الاحترافية الكاملة (المحاور الـ 5):**
    1. حفظ متجهي غير مدمّر عبر `PdfProEngine.kt` (`__viewall_layer_v2.json` المضمّنة لإعادة تحرير التعديلات عبر الجلسات)، تسطيح 1-ضغطة (`Flatten`)، وتظليل/تسطير/شطب مربوط بالنص.
    2. OCR عربي/إنجليزي أوفلاين (`Tesseract 4` مع `ara+eng`) + `HOCR` Searchable PDF + ماسح مستندات بالكاميرا → PDF بفلاتر Magic/B&W/Grayscale وقص تلقائي.
    3. أوضاع قراءة متقدمة (عمودي مستمر، تقليب كتاب، أفقي مستمر، صفحتان متجاورتان للتابلت)، 5 ألوان ورق، قفل أفقي، تبويبات متعددة وتقسيم شاشة لملفَين (`Split View`)، قص الهوامش التلقائي، وتبويب ملخص التعليقات وتصديره.
    4. نماذج `AcroForms` التفاعلية، تشفير `AES-256` بكلمة مرور وصلاحيات، طباعة مباشرة عبر `PrintManager`، وطمس أمني حقيقي (`True Redaction`) يزيل البيانات نهائياً من الملف.
    5. محوّل `Office`/`Code`/`CSV`/`MD`/`HTML`/`EPUB` → PDF عربي/إنجليزي، الروابط التفاعلية الداخلية والخارجية، ومحرر البيانات الوصفية (`Metadata`).
  - **حفظ أي ملف مهما كان نوعه في أي مكان تختاره (`lib/universal_save.dart`):**
    - متصفح اختيار المكان عبر الهاتف/SD/USB + منتقي النظام (`SAF ACTION_CREATE_DOCUMENT`)، إنشاء مجلدات جديدة والدخول الفوري إليها، تثبيت المجلدات والمجلدات الحديثة، البحث، معاينة الملفات الموجودة، تعديل الاسم والامتداد، وحل التعارضات (`استبدال` / `حفظ باسم تلقائي` / `إلغاء`).
    - قبول أي نوع ملف عبر `ACTION_VIEW` و`ACTION_SEND` (`*/*`) مع الحفاظ على الامتداد الأصلي، وشريط حفظ دائم أعلى الملفات الخارجية المؤقتة، وإعداد `اختيار مكان الحفظ دائماً عند التصدير`.
  - **استوديو إنشاء وتعديل الجداول والمستندات (`lib/office_studio.dart`):**
    - إنشاء وتعديل جداول `XLSX` و`CSV` (قوالب، أوراق متعددة، فرز، إحصائيات Sum/Avg/Min/Max، صف إجمالي، بحث، وتصدير PDF).
    - إنشاء وتعديل مستندات `DOCX` (عناوين وفقرات وجداول مدمجة ودعم RTL)، عروض `PPTX` مع وضع العرض ملء الشاشة، ملفات `PDF` جديدة (فارغة/مسطرة/مربعات/منقّطة)، ملفات نصية/كود، وأرشيفات `ZIP`.
  - **أساسيات التعامل مع كل قسم وعارض:**
    - ترقية `MediaViewerScreen` (سابق/تالي/قائمة تشغيل، كتم، تدوير شاشة، Fit/Cover، التقاط صورة من الفيديو)، `CodeViewerScreen` (بحث واستبدال، التفاف، معاينة MD/HTML، تعديل CSV كجدول، TTS، إحصائيات)، `ArchiveViewerScreen` (بحث، فك لمجلد تختاره أو استخراج ملف مفرد)، `OfficeViewerScreen` (بحث، تعديل مباشر، إحصائيات خلية وتصدير CSV، عرض شرائح، TTS)، `EpubViewerScreen` (تذكّر الفصل، علامات مرجعية، بحث شامل، TTS)، `ApkViewerScreen` (حفظ باسم منسّق، تصفح المحتويات)، و`ImageScreen` (تدوير/قلب/قص/تغيير الحجم وحفظ).
    - فهرسة `FType.other` وعارض `UniversalFileViewerScreen` (فحص magic signature، فتح كنص أو عرض HEX بصفحات `4 KB`، حفظ في أي مكان/مشاركة/ضغط/فتح بتطبيق آخر).
    - شريط أساسيات القسم + زر `+ إنشاء` العائم في `FilesTab`، وبطاقة `إنشاء ملف / جدول جديد` في `HomeTab`.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم رفع الكود (`76030fd`) على GitHub (`main`)، ورفع `ViewAll-v1.9.apk` (`132.3 MB` / `132,296,327` B) إلى Google Drive، وتحديث `HANDOFF.md` و`README.md`.
- **حالة التحقق:** `flutter analyze --no-pub` نجح بـ **`0 errors` و`0 warnings`** (`67` ملاحظة `info` فقط لـ deprecations معروفة في Flutter 3.50 و`xml 7.0.1`)، وخلو `lib/` من `encodePdf(` و`readAsBytesSync(` (`0` نتائج)، وبناء `flutter build apk --release` نجح تماماً (`132.3 MB` في `137.2s`). **لم يُختبر التطبيق بعد على تابلت سامسونج أو جهاز أندرويد فعلي داخل بيئة السحابة.**
- **الخطوة التالية المباشرة:** بعد تجربة `ViewAll-v1.9.apk` عملياً على الجهاز الفعلي، أصبحت **أساسيات كل قسم جاهزة** بحيث ننتقل مباشرة لتوسيع الخصائص المتخصصة لكل قسم حسب أولوية المستخدم (الصور المتقدمة، الفيديو/الصوت، الأرشيف `RAR`/`7z`، محرر الكود، إلخ).

### القيود التقنية المعروفة
1. **صيغ الأرشيف `RAR` و`7z`:** للعرض/المشاركة/الحفظ فقط حالياً (فك الضغط المباشر مدعوم لـ `ZIP`, `TAR`, `GZ` بالإضافة لفتح محتوى `APK`/`EPUB`/`DOCX`/`XLSX`/`PPTX`).
2. **ملفات Office القديمة (`.doc/.xls/.ppt`):** تُعرض باستخراج النصوص المقروءة فقط مقارنة بدعم XML الكامل والتحرير لـ `.docx/.xlsx/.pptx`.
3. **بعض كوديكات الفيديو (`.mkv`/AC3):** تعتمد على دعم `MediaPlayer` في نظام أندرويد.
4. **مفتاح التوقيع:** توقيع `debug` للاستخدام الشخصي.
5. **حجم APK (`132.3 MB`):** بسبب تضمين مكتبة `Tesseract 4` الأصلية ونماذج `ara`/`eng` و`PDFBox-Android`؛ يمكن تقليصه لاحقاً عبر `--split-per-abi`.
6. **توافق `permission_handler`:** مثبّتة على `^12.0.1` لتوافق `compileSdk 36`.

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
