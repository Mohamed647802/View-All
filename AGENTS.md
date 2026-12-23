# View All — قواعد العمل والتسليم الإلزامية

1. **اقرأ `HANDOFF.md` أولاً** قبل أي تعديل أو تخطيط جديد للتعرف على الإصدار الحالي، خريطة الملفات، القيود التقنية، ونقطة التوقف.
2. **بعد كل نسخة جديدة تُبنى للتطبيق (إلزامي):**
   - ارفع رقم الإصدار في `pubspec.yaml`.
   - تأكد من نجاح `flutter analyze` (`0 errors`, `0 warnings`) و`flutter build apk --release`.
   - انسخ ملف الـ APK إلى `/home/antigravity/ViewAll-vX.Y.apk` وارفعه إلى مجلد Google Drive الرسمي:
     - Folder Name: `View All - Releases & Handoff`
     - Folder ID: `11VmNKttzfXqFMvNYdJAYI27fnbmIXQ5x`
   - حدّث `HANDOFF.md` بالكامل بما تم إنجازه، وما وقفنا عنده، والقيود الجديدة، وخارطة الطريق، ورابط/معرّف النسخة الجديدة على Google Drive.
   - حدّث ملف `HANDOFF.md` داخل مجلد Google Drive بنفس المعرّف (`HANDOFF_FILE_ID`: `1tJ_C99orC8yCTeUm3zP6OIvf_XXrssyL`) عبر `gdrive mutate update`.
   - ارفع جميع التعديلات (بما فيها `HANDOFF.md`) إلى GitHub على فرع `main` (`https://github.com/Mohamed647802/View-All`) وتحقق من تطابق `HEAD` مع `origin/main`.
3. **ثوابت تقنية:**
   - لا تُرقّي `permission_handler` إلى `^13.x` بدون `compileSdk 37`.
   - حافظ على خط `Tajawal` العريض (`Bold` / `ExtraBold`) وتنبيهات الأوامر (`confirmCmd` / `notifyCmd`).
   - استخدم `RadioGroup<T>`، `.withValues(alpha: ...)`، `return await` داخل `try/finally`، و`cacheWidth` مع `Image.file` في الشبكات.
   - لا ترفع ملفات `.apk` إلى GitHub (تبقى في `.gitignore` وتُرفع إلى Google Drive فقط).
