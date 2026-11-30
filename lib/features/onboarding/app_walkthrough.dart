import 'package:flutter/material.dart';

const walkthroughHiddenKey = 'onboarding.hide_walkthrough.v2';

/// Returning true is the user's explicit choice to hide future launch guides.
class AppWalkthrough extends StatefulWidget {
  const AppWalkthrough({super.key, this.initiallyHidden = false});

  final bool initiallyHidden;

  @override
  State<AppWalkthrough> createState() => _AppWalkthroughState();
}

class _AppWalkthroughState extends State<AppWalkthrough> {
  final _controller = PageController();
  int _page = 0;
  late bool _hide = widget.initiallyHidden;

  static const _steps = <({IconData icon, String title, String body})>[
    (
      icon: Icons.menu_book_rounded,
      title: 'مرحبًا بك في ثبت',
      body:
          'رفيقك لمراجعة القرآن برواية ورش عن نافع. يظهر المصحف بالرسم المشرقي، '
          'ويمكنك اختيار الرسم المغاربي بنقط القاف والفاء المغاربية من '
          'الأدوات > الإعدادات > رسم المصحف. النص نفسه في الرسمين.'
    ),
    (
      icon: Icons.explore_outlined,
      title: 'التنقل والقراءة',
      body:
          'اسحب يمينًا أو يسارًا لتغيير الصفحة. اضغط اسم السورة لاختيار سورة، '
          'أو رقم الصفحة للانتقال إلى صفحة أو حزب أو ثمن أو ربع أو نصف. '
          'زر «الأدوات» أعلى الشاشة يجمع كل الميزات: الاختبارات وتقدمك وسجل الأخطاء '
          'والبحث والاستماع والتذكير والإعدادات، ومنه تفعّل القراءة المريحة والوضع الداكن.'
    ),
    (
      icon: Icons.mic_none_rounded,
      title: 'التسميع ومكان البداية',
      body:
          'اختر موضع البداية من الأدوات > الإعدادات، ثم اضغط ابدأ التسميع واسمح بالميكروفون. '
          'تظهر الكلمات عند التعرف عليها وتبقى بلونها الطبيعي لتسهيل القراءة. '
          'زر الإيقاف المؤقت يوقف الميكروفون، وزر المتابعة يستأنف التسميع.'
    ),
    (
      icon: Icons.visibility_off_outlined,
      title: 'اختبر حفظك',
      body:
          'اضغط إخفاء لإخفاء الكلمات، ثم اقرأ لتظهر الكلمات التي تعرف عليها التطبيق. '
          'يمكنك طلب تلميح للكلمة الحالية أو للآية. اضغط إظهار للعودة إلى القراءة العادية. '
          'عند التعرف على نهاية الصفحة ينتقل التسميع إلى التالية، حتى إن بقيت كلمات لم تسمّعها. '
          'يُحفظ تقدم الكلمات التي تعرّف عليها فقط.'
    ),
    (
      icon: Icons.vibration_rounded,
      title: 'التوقف والأخطاء المحتملة',
      body: 'إذا توقفت المتابعة، أعد الكلمة نفسها أو ابدأ قبلها بقليل. '
          'قد يحتاج النموذج إلى سياق إضافي. تظهر الإشارة الحمراء بعد تكرر عدم التطابق، '
          'ويعمل تنبيه الاهتزاز إذا كان مفعّلًا. يمكنك تجربته وتعطيله من الإعدادات. '
          'تجد الأخطاء المؤكدة في الأدوات > سجل الأخطاء: اضغط أي خطأ لتنتقل إليه في المصحف. '
          'التطبيق مساعد للمراجعة ولا يغني عن المعلّم ولا يحكم على التجويد.'
    ),
    (
      icon: Icons.track_changes_rounded,
      title: 'خطط المراجعة وتحديات الحفظ',
      body:
          'زر «اختبار» أسفل الشاشة يفتح الاختبار القصير وخطة المراجعة. في الخطة اختر حزب البداية والنهاية، وعدد الاختبارات اليومية '
          'ومستوى المساعدة: سهل أو متوسط أو صعب. الاختبار بمقدار ثمن، '
          'ويتابع عبر الصفحات عند الحاجة. في النهاية ترى النتيجة والأخطاء والتلميحات.'
    ),
    (
      icon: Icons.insights_outlined,
      title: 'تقدمك وسجل المراجعة',
      body:
          'في الأدوات > تقدمي ترى سلسلة أيامك وأفضل سلسلة، وثلاثة تحديات صغيرة تتجدد كل يوم، '
          'والآيات التي سمّعتها كل يوم، وجلساتك واختباراتك بنطاق آياتها، '
          'ونسبة المراجعة لكل سورة وسجل الأخطاء. يمكنك إعادة تقدم صفحة أو سورة '
          'أو مجموعة صفحات أو أحزاب لتراجعها من جديد. إعادة الجلسة وحدها لا تحذف تقدمك.'
    ),
    (
      icon: Icons.hearing_outlined,
      title: 'التفسير والاستماع دون اتصال',
      body:
          'اضغط كلمة أو رقم آية، ثم اختر التفسير أو الاستماع، أو افتح الأدوات > الاستماع. التفسير الميسر يعمل دون إنترنت '
          'ويمكن تكبيره والانتقال إلى الآية السابقة أو التالية. اختر أحد قراء ورش الثلاثة؛ '
          'يُحفظ اختيارك تلقائيًا. زر تحميل السورة كاملة يحتاج إلى الإنترنت مرة واحدة، '
          'ثم يصبح الاستماع دون اتصال. اختر من آية إلى آية أو السورة كاملة، وفعّل تكرار المقطع إن شئت. '
          'عند التشغيل تظهر صفحة المصحف وتُظلل الآية المسموعة وتنتقل الصفحة تلقائيًا. '
          'يمكن إيقاف الصوت مؤقتًا أو تكراره من أسفل الصفحة، والعودة للتلاوة بعد تصفح صفحة أخرى. '
          'في التفسير والاستماع، اسحب لليمين أو اضغط السهم الأيسر للتالي، '
          'ولليسار أو السهم الأيمن للسابق، كتقليب صفحات المصحف. '
          'أثناء الاستماع، تنقلك التمريرة إلى صفحة كاملة عند رفع الإصبع. '
          'يمكن إلغاء التحميل أو حذف تسجيل السورة. يتوقف الميكروفون عند فتح الشاشة، '
          'وتظل أدوات التفسير والاستماع خارج اختبارات الحفظ.'
    ),
    (
      icon: Icons.search_rounded,
      title: 'البحث بالكتابة',
      body:
          'افتح البحث من الأدوات واكتب كلمات متتابعة من الآية، ثم اختر الموضع المطابق. '
          'قد تتكرر العبارة في أكثر من سورة. البحث محلي بالكتابة فقط؛ '
          'لا يشغّل الميكروفون. للتفسير اضغط كلمات المصحف مباشرة.'
    ),
    (
      icon: Icons.notifications_active_outlined,
      title: 'تذكير المراجعة',
      body: 'من الأدوات > التذكير اختر الأوقات (حتى ثلاثة في اليوم) والأيام، '
          'وستصلك في كل مرة رسالة لطيفة مختلفة. يمكنك إيقاف تذكيرات اليوم بعد أول مراجعة. '
          'التذكيرات محلية على هاتفك، ولا يُرسل أي شيء إلى خادم.'
    ),
    (
      icon: Icons.privacy_tip_outlined,
      title: 'خصوصيتك ودليل الاستخدام',
      body:
          'لا يبدأ الميكروفون إلا بطلبك، ويعالج صوتك على الجهاز دون حفظه أو إرساله. '
          'تقدمك وإعداداتك محفوظة على هذا الجهاز. سياسة الخصوصية والمصادر في الإعدادات. '
          'يمكنك فتح هذا الدليل في أي وقت من الأدوات > الدليل حتى بعد اختيار عدم إظهاره مجددًا. '
          'إذا تعذّر التسميع على Android، افتح معلومات التشخيص في إعدادات التطبيق؛ '
          'يمكنك نسخ التقرير للدعم، دون الصوت أو نص التلاوة ودون إرسال تلقائي.'
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          key: const Key('app-walkthrough'),
          appBar: AppBar(
            title: const Text('دليل استخدام ثبت'),
            automaticallyImplyLeading: false,
            actions: [
              TextButton(
                key: const Key('close-walkthrough'),
                onPressed: () => Navigator.pop(context, _hide),
                child: const Text('إغلاق'),
              )
            ],
          ),
          body: SafeArea(
              child: Column(children: [
            Expanded(
                child: PageView.builder(
              controller: _controller,
              itemCount: _steps.length,
              onPageChanged: (value) => setState(() => _page = value),
              itemBuilder: (context, index) {
                final step = _steps[index];
                return SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  child: Column(children: [
                    Icon(step.icon,
                        size: 72, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 24),
                    Text(step.title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 20),
                    Text(step.body,
                        textAlign: TextAlign.start,
                        style: const TextStyle(fontSize: 18, height: 1.8)),
                  ]),
                );
              },
            )),
            Text('${_page + 1} / ${_steps.length}',
                key: const Key('walkthrough-page-count')),
            CheckboxListTile(
              key: const Key('never-show-walkthrough'),
              title: const Text('عدم إظهار الدليل عند فتح التطبيق مجددًا'),
              value: _hide,
              onChanged: (value) => setState(() => _hide = value ?? false),
            ),
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Row(children: [
                  if (_page > 0)
                    TextButton(
                        onPressed: () => _controller.previousPage(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut),
                        child: const Text('السابق')),
                  const Spacer(),
                  FilledButton(
                    key: const Key('next-walkthrough'),
                    onPressed: () {
                      if (_page == _steps.length - 1) {
                        Navigator.pop(context, _hide);
                      } else {
                        _controller.nextPage(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut);
                      }
                    },
                    child: Text(_page == _steps.length - 1
                        ? 'ابدأ المراجعة'
                        : 'التالي'),
                  ),
                ])),
          ])),
        ),
      );
}
