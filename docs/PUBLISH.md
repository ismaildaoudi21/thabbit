# نشر موقع ثَبِّتْ على GitHub Pages

1. ارفع محتويات مجلد `docs` إلى مستودع GitHub Pages المرتبط بالنطاق `appthabbit.com`، أو اجعل GitHub Pages ينشر من مجلد `/docs` في الفرع الرئيسي.
2. من إعدادات المستودع افتح **Settings → Pages**، ثم اختر **Deploy from a branch** وحدد الفرع والمجلد الصحيحين.
3. تأكد من وجود ملف `CNAME` في جذر المصدر المنشور وأن محتواه هو `appthabbit.com`.
4. انتظر اكتمال عملية النشر ثم اختبر الروابط أدناه في نافذة خاصة.
5. بعد نشر نسخة iPhone، ضع رابطها الكامل في `app/config.js` ضمن قيمة `appStore`. سيتحول زر Apple تلقائيًا من «قريبًا» إلى رابط تنزيل فعّال.

الروابط المتوقعة بعد النشر:

- صفحة التطبيق: `https://appthabbit.com/app/`
- سياسة الخصوصية: `https://appthabbit.com/privacy-policy/`
- المصادر والشكر والتراخيص: `https://appthabbit.com/credits/`
