# View All — وثيقة التسليم والمتابعة الشاملة (Project Handoff)

> **آخر تحديث:** 2026-12-26
> **الإصدار الحالي:** `v1.6.0+7` (`ViewAll-v1.6.apk`)
> **الحالة:** تمت إضافة **دعم بطاقات SD وفلاشات USB OTG بالكامل** مع الكشف التلقائي عند التركيب/الفصل (`StorageManager` + `BroadcastReceiver`)، و**التحديد المتعدد الصريح** وإجراءات الدُفعات الكاملة في كل الأقسام (`نسخ`/`نقل مباشر`/`دمج PDF`/`صور→PDF`/`ZIP`/`مفضلة`/`مشاركة`/`حذف`/`معلومات`)، و**تصميم متجاوب للتابلت** (`NavigationRail` + شبكات ديناميكية)، و**التحكم في حجم خط التطبيق** مع زر استعادة، و**تكبير والتحكم في حجم الصور المصغّرة للملفات** (`44..104 px` والافتراضي `62 px`)، و**تجميع كل قسم ملفات حسب المجلدات افتراضياً** مع خيار العودة للعرض المسطّح، و**تحريك أشرطة PDF للأعلى/الأسفل/اليمين/اليسار**، و**أداة الملاحظة الغنية (`ملاحظة`)** التي تدعم النص وإضافة صور والرسم بالقلم، و**أداتَي `إضافة صورة` و`إضافة صفحة`** بمختلف إعداداتهما داخل التعديل وأدوات وخيارات PDF والأدوات الشاملة، و**إظهار/إخفاء الأدوات داخل شاشات الترتيب**، و**خيار إخفاء/إظهار الأشرطة بضغطة على PDF (ملء الشاشة)**.

---

## 1. بطاقة تعريف المشروع والروابط الرسمية (Project Identity & Official Links)

| البند | القيمة |
| --- | --- |
| **اسم التطبيق** | **View All** |
| **Package ID / Namespace** | `com.viewall.view_all` |
| **الإصدار الحالي (`pubspec.yaml`)** | `1.6.0+7` |
| **الاستخدام** | نسخة شخصية (بدون إعلانات / بدون خطط مدفوعة) |
| **فكرة التطبيق** | عارض ومحرر ومدير ملفات شامل لجميع الأنواع (الهاتف + SD + USB)، مع خصائص وإعدادات مخصصة لكل نوع ملف |
| **اللغة والاتجاه** | عربي (`RTL`) وإنجليزي (`LTR`) — قابل للتبديل الفوري من الإعدادات |
| **الهوية البصرية** | Material 3 — اللون الأساسي أزرق (`Colors.blue`) — مظهر فاتح / داكن / النظام — خط **`Tajawal` Bold / ExtraBold** (مع تحجيم مرن `80%..145%`) — أيقونة **View All** المخصصة |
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
| `v1.6.0+7` (الحالية) | `ViewAll-v1.6.apk` | `7359f1b` | `91.2 MB` (`91,241,658` B) | `1EFnEqzElPbpVoGZmUOkLjxvDM9CLY30W` | https://drive.google.com/file/d/1EFnEqzElPbpVoGZmUOkLjxvDM9CLY30W/view?usp=drivesdk | مرفوعة على Drive (الأحدث) |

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
- **`lib/core.dart`**:
  - `StorageVol`, `storageVolumes`, `refreshVolumes()`, `volumeForPath()`, `isVolumeRoot()`, `friendlyVolumeTitle()`, `volumeIcon()`, و`scanAllVolumes()` لفهرسة جميع وحدات التخزين (الهاتف + SD + USB).
  - أدوات التجاوب للتابلت: `isTablet()`, `isWideScreen()`, `adaptiveCols()`.
  - `BarDock` (`top`/`bottom`/`right`/`left`) وإعدادات `AppState`: `fontScale`, `thumbSize`, `categoryByFolder`, `pdfBarDock`, `editBarDock`, `tapPdfFullscreen`, ومجموعات `hiddenEditTools` / `hiddenPdfMenuTools` / `hiddenPdfHubTools`.
- **`lib/file_thumbs.dart`**: `FolderThumbnail`, `FileThumbnail` (حد `cacheWidth` مرفوع إلى `480` وفك الصيغ النادرة `256px`)، و**`CategoryFolderThumbnail`** *(جديد v1.6)* لعرض معاينة أول ملف + شارة العدد على كل مجلد داخل الأقسام.
- **`lib/tool_thumbs.dart`**: إضافة مصغّرات `addImage`, `addPage`, `note`.
- **`lib/file_manager.dart`**:
  - إضافة **`تحديد متعدد`** في قائمة كل ملف/مجلد، و**`pickDestinationFolderDialog`** (متصفح مجلدات متعدد الوحدات الهاتف/SD/USB)، و**`copyOrMoveDirectToFolder`**، و**`showBatchInfoDialog`**، و**`showBatchActionsSheet`**، وودجت **`MultiSelectActionBar`** الموحّد.
- **`lib/pdf_editor.dart`**:
  - إضافة `AnnType.image`, `AnnType.note`, `EditTool.note`, `EditTool.addImg`, `EditTool.addPage`, `NoteStroke`, `PdfNoteData`, و`AnnImageCache` (محمّل مسبقاً داخل الحافظتين العادية والصامتة).
  - **`showNoteEditorSheet`**: محرر ملاحظة متكامل (عنوان، لون البطاقة، عرض كبطاقة أو دبوس، نص، إضافة صور مع معاينة وحذف، ولوحة رسم بقلم بألوان وأحجام وتراجع ومسح).
  - **`showAddImageSettingsDialog`**: معاينة حية وإعدادات الحجم، التدوير، الشفافية، الحواف الدائرية، الإطار، ومكان الإدراج.
  - **`InlineEditBottomPanel`**: يدعم الوضع الأفقي والعمودي (`BarDock`), زر `مكان`, إخفاء/إظهار الأدوات داخل **`ترتيب وإظهار/إخفاء أدوات التعديل`**، وشريط سياق مخصّص للملاحظة والصورة.
- **`lib/pdf_tools.dart`**:
  - **`addPageToPdfDialog`**: إضافة صفحات (بيضاء / مسطّرة / مربعات / منقّطة / من صورة)، مقاس (`نفس الحالي` / `A4` / `Letter` / `A3` / `A5`)، اتجاه (`طولي` / `عرضي`)، لون الورقة، عدد `1..20`، ومكان الإدراج (`قبل`/`بعد`/`البداية`/`النهاية`).
  - `PdfToolsScreen`: إضافة `add_img` و`add_page`، دعم `hiddenPdfHubTools` ومفاتيح إظهار/إخفاء داخل شاشة الترتيب، وشبكة متجاوبة للتابلت.
- **`lib/viewers.dart`**:
  - `PdfScreen`: وضع **ملء الشاشة بضغطة واحدة** (`onGeneralTap` + `SystemUiMode.immersiveSticky` مع استعادة `edgeToEdge` في `dispose()`)، تحريك الشريط الرئيسي وشريط التعديل للجهات الأربع (`Row(textDirection: TextDirection.ltr)` لضبط اليمين واليسار الفعليين في الواجهة العربية)، زر **`ترتيب وإخفاء`** في **`أدوات وخيارات PDF`** مع `add_img` و`add_page`، فتح الملاحظة بالضغط عليها، وشبكة مصغّرات متجاوبة للتابلت.
- **`lib/pdf_convert.dart`**: شبكات `ImageGridPickerScreen` و`PdfToImagesScreen` متجاوبة عبر `adaptiveCols`.
- **`lib/main.dart`**:
  - `ViewAllApp`: تحجيم خط التطبيق حياً عبر `TextScaler.linear(AppState.fontScale.value)`.
  - `Shell`: استماع `onVolumesChanged`، دعم `NavigationRail` على التابلت (`width >= 720`)، و`PopScope` لـ `isVolumeRoot` و`catFolderFilter`.
  - `FileTile` مخصّص (بدون قيد `56px` الخاص بـ `ListTile`) يعرض الصور المصغّرة بالحجم الفعلي `thumbSize`.
  - `SelectableFileList` موحّد (الأقسام، المفضلة، البحث، آخر الملفات) مع زر تحديد صريح وشريط `MultiSelectActionBar`.
  - تجميع كل قسم ملفات حسب المجلدات (`catFolderFilter` + `AppState.categoryByFolder`) مع تحديد متعدد للمجلدات وخيار التبديل للعرض المسطّح.
  - `FilesTab`: بطاقات لكل وحدات التخزين (الهاتف / SD / USB) مع شريط مساحة وزر `فحص SD/USB`.
  - `SettingsTab`: التحكم بحجم الخط، حجم الصور المصغّرة، تجميع الأقسام، ملء الشاشة بضغطة على PDF، ومكان الأشرطة.
- باقي الملفات (`lib/other_viewers.dart`, `lib/image_convert.dart`, `lib/tts_helper.dart`) كما في `v1.5.0+6`.

### مفاتيح `SharedPreferences`
| المفتاح | النوع | المعنى |
| --- | --- | --- |
| `theme` / `lang` / `lock` | `int` / `String` / `bool` | المظهر / اللغة (`ar` افتراضي) / قفل البصمة/PIN |
| `favs` / `recents` | `List<String>` | المفضلة / آخر 50 ملفاً |
| `sort` / `asc` | `int` / `bool` | معيار واتجاه الفرز |
| `scrollbarAlways` | `bool` | `false` مع الحركة (افتراضي) / `true` دائم الظهور |
| `filesGridView` / `showHiddenFiles` | `bool` | عرض قائمة/شبكة / إظهار الملفات المخفية |
| `fontScale` *(جديد v1.6)* | `double` | معامل حجم خط التطبيق (`0.80..1.45`، الافتراضي `1.0`) |
| `thumbSize` *(جديد v1.6)* | `double` | حجم الصورة المصغّرة بالبكسل (`44..104`، الافتراضي `62`) |
| `categoryByFolder` *(جديد v1.6)* | `bool` | `true` تجميع الأقسام حسب المجلدات (افتراضي) / `false` مسطّح |
| `pdfBarDock` / `editBarDock` *(جديد v1.6)* | `int` | موضع الشريطين (`0` فوق، `1` تحت، `2` يمين، `3` يسار) |
| `tapPdfFullscreen` *(جديد v1.6)* | `bool` | إخفاء/إظهار أشرطة PDF بضغطة عادية (افتراضي `true`) |
| `hiddenEditTools` / `hiddenPdfMenuTools` / `hiddenPdfHubTools` *(جديد v1.6)* | `List<String>` | الأدوات المخفية من كل لوحة |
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
- **`v1.6.0+7` (`ViewAll-v1.6.apk` — commit `7359f1b` — الحالية):**
  - دعم **بطاقات SD وفلاشات USB OTG** بالكامل مع اكتشاف تلقائي عند التركيب/الفصل وفهرسة شاملة وبطاقات مساحة وتنقل سريع بين وحدات التخزين.
  - **التحديد المتعدد الصريح** وإجراءات الدُفعات الكاملة في كل الأقسام (المتصفح، الأقسام، داخل المجلدات، المفضلة، البحث، آخر الملفات) بما يشمل النقل/النسخ المباشر عبر متصفح مجلدات متعدد الوحدات.
  - **تصميم متجاوب للتابلت** (`NavigationRail` وشبكات بأعمدة ديناميكية).
  - **تحجيم خط التطبيق** (`80%..145%`) مع معاينة وزر استعادة للحجم الأصلي، و**تكبير/تحجيم الصور المصغّرة للملفات** (`44..104 px`، الافتراضي `62 px`) بدقة عالية.
  - **تجميع كل قسم ملفات حسب المجلدات افتراضياً** مع `CategoryFolderThumbnail` وتحديد المجلدات وخيار العودة للعرض المسطّح من الإعدادات أو شريط القسم.
  - **تحريك شريط التحكم الرئيسي وشريط أدوات التعديل في PDF** بين **الأعلى / الأسفل / اليمين / اليسار**.
  - **أداة الملاحظة الغنية (`ملاحظة`)** في PDF (نص + إضافة صور + رسم بالقلم + وضع البطاقة أو أيقونة الدبوس) مع دمجها في الحفظ التلقائي واليدوي.
  - **أداتا `إضافة صورة` و`إضافة صفحة`** بمختلف إعداداتهما داخل شريط التعديل وقائمة `أدوات وخيارات PDF` وأدوات PDF الشاملة.
  - **إظهار/إخفاء الأدوات** مدمجاً مع الترتيب ومحفوظاً في جميع قوائم PDF (مع إصلاح فهرس السحب عند الإخفاء).
  - **خيار في الإعدادات لوضع ملء الشاشة بضغطة واحدة على PDF** لإخفاء/إظهار جميع الأشرطة والخيارات.

---

## 5. النقطة الحالية والقيود التقنية المعروفة (اللي وقفنا عنده)

### نقطة التوقف الحالية
- تم رفع الكود (`7359f1b`) على GitHub (`main`)، ورفع `ViewAll-v1.6.apk` (`91.2 MB` / `91,241,658` B) إلى Google Drive، وتحديث `HANDOFF.md` و`README.md`.
- **حالة التحقق:** `flutter analyze` نجح بـ **0 أخطاء و0 تحذيرات** (17 ملاحظة `info` فقط لـ deprecations معروفة في Flutter 3.50 لـ `material.dart` و`onReorder`)، و`flutter build apk --release` نجح (`91.2 MB`). **لم يُختبر التطبيق بعد على هاتف/تابلت أندرويد فعلي أو محاكي.**
- **الخطوة التالية المباشرة:** تجربة `ViewAll-v1.6.apk` عملياً على جهاز أندرويد (اكتشاف SD/USB عند التوصيل، التحديد المتعدد في كل الأقسام، التابلت، حجم الخط والصور المصغّرة، تجميع الأقسام بالمجلدات، تحريك الأشرطة يمين/يسار/أعلى/أسفل، أداة الملاحظة بالصور والقلم، إضافة صورة وصفحة، إخفاء/إظهار الأدوات، ووضع ملء الشاشة بضغطة على PDF).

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
