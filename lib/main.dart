import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'core/audio/audio_capture.dart';
import 'core/audio/audio_frame.dart';
import 'core/audio/record_audio_capture.dart';
import 'core/audio/voice_cue.dart';
import 'core/progress/daily_goals.dart';
import 'core/progress/mini_test.dart';
import 'core/progress/user_progress.dart';
import 'core/quran/mushaf_script.dart';
import 'core/quran/warsh_quran.dart';
import 'core/quran/warsh_navigation.dart';
import 'core/quran/ayah_resources.dart';
import 'core/recognition/onnx_recitation_recognizer.dart';
import 'core/recognition/recitation_progress_tracker.dart';
import 'core/recognition/recitation_recognizer.dart';
import 'core/recognition/recognition_diagnostics.dart';
import 'core/recognition/rolling_audio_buffer.dart';
import 'core/recognition/tajwid_context.dart';
import 'core/reminders/revision_reminders.dart';
import 'features/onboarding/app_walkthrough.dart';
import 'features/progress/daily_goals_cards.dart';
import 'features/reminders/reminder_planner_screen.dart';
import 'features/reader/quran_search_screen.dart';
import 'features/reader/ayah_details_screen.dart';

part 'features/reader/reader_tools.dart';

const _brandName = 'ثَبِّتْ';
const _brandLogoAsset = 'assets/branding/thabbit_app_icon.png';
const _privacyPolicyUrl = 'https://appthabbit.com/privacy-policy/';
const _creditsUrl = 'https://appthabbit.com/credits/';
const _darkModePreferenceKey = 'appearance.dark_mode.v1';
const _mistakeVibrationChannel = MethodChannel('thabbit/device_feedback');
const _externalLinksChannel = MethodChannel('thabbit/external_links');

void main() {
  registerAyahResourceLicenses();
  registerMushafScriptLicenses();
  runApp(const HifdhApp());
}

class HifdhApp extends StatefulWidget {
  const HifdhApp({
    super.key,
    this.audioCapture,
    this.recognizer,
    this.reminderScheduler,
    this.random,
  });

  final AudioCapture? audioCapture;
  final RecitationRecognizer? recognizer;
  final ReminderScheduler? reminderScheduler;

  /// Source of the random plan starts and mini-test rounds (tests pin it).
  final math.Random? random;

  @override
  State<HifdhApp> createState() => _HifdhAppState();
}

class _HifdhAppState extends State<HifdhApp> {
  ThemeMode _themeMode = ThemeMode.light;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreThemeMode());
    unawaited(MushafScriptSetting.load());
  }

  Future<void> _restoreThemeMode() async {
    try {
      final isDark =
          await SharedPreferencesAsync().getBool(_darkModePreferenceKey);
      if (mounted && isDark != null) {
        setState(() => _themeMode = isDark ? ThemeMode.dark : ThemeMode.light);
      }
    } catch (_) {
      // Keep the default light theme if local preferences are unavailable.
    }
  }

  Future<void> _saveThemeMode(bool isDark) async {
    try {
      await SharedPreferencesAsync().setBool(_darkModePreferenceKey, isDark);
    } catch (_) {
      // Theme switching still works for this session without persistence.
    }
  }

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF173A32);
    const cream = Color(0xFFF8F4EB);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ثبت • ورش عن نافع',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: ink,
          brightness: Brightness.light,
          surface: cream,
        ),
        scaffoldBackgroundColor: cream,
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF63D7A0),
          brightness: Brightness.dark,
          surface: const Color(0xFF151A18),
        ),
        scaffoldBackgroundColor: const Color(0xFF101412),
        useMaterial3: true,
      ),
      themeMode: _themeMode,
      home: RecitationScreen(
        audioCapture: widget.audioCapture,
        recognizer: widget.recognizer,
        reminderScheduler: widget.reminderScheduler,
        random: widget.random,
        isDarkMode: _themeMode == ThemeMode.dark,
        onDarkModeChanged: (enabled) {
          setState(
            () => _themeMode = enabled ? ThemeMode.dark : ThemeMode.light,
          );
          unawaited(_saveThemeMode(enabled));
        },
      ),
    );
  }
}

class _PrivacyPolicyScreen extends StatelessWidget {
  const _PrivacyPolicyScreen();

  Future<void> _openWebsite(BuildContext context) async {
    try {
      final opened = await _externalLinksChannel.invokeMethod<bool>(
        'openPrivacyPolicy',
      );
      if (opened != true) throw PlatformException(code: 'not-opened');
    } on MissingPluginException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'يمكنك نسخ الرابط الظاهر أدناه وفتحه في المتصفح.',
            textDirection: TextDirection.rtl,
          ),
        ),
      );
    } on PlatformException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذّر فتح المتصفح. يمكنك نسخ الرابط الظاهر أدناه.',
            textDirection: TextDirection.rtl,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('سياسة الخصوصية')),
        body: SafeArea(
          child: ListView(
            key: const Key('privacy-policy-screen'),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              const Center(child: _ThabbitBrandTitle()),
              const SizedBox(height: 8),
              Text(
                'آخر تحديث: 8 نونبر 2026',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              const _PrivacySection(
                title: 'الميكروفون والصوت',
                icon: Icons.mic_none_rounded,
                body: 'يستخدم ثَبِّتْ الميكروفون فقط بعد ضغطك على بدء '
                    'التسميع. يعالج الصوت على جهازك بنموذج ONNX مدمج '
                    'لمتابعة موضع التلاوة. لا يسجل التطبيق صوتك في '
                    'ملف، ولا يرسله إلى خادم أو طرف آخر. يحتفظ فقط بنافذة '
                    'صوتية مؤقتة قصيرة في الذاكرة أثناء التسميع ثم '
                    'يستبدلها تلقائيًا.',
              ),
              const _PrivacySection(
                title: 'البيانات المحفوظة محليًا',
                icon: Icons.phone_android_rounded,
                body: 'يحفظ التطبيق على جهازك فقط: موضع الصفحة، تقدم '
                    'المراجعة والاختبارات، الأخطاء والتلميحات، مدة '
                    'الجلسات، وإعدادات القراءة والقارئ المفضل، ومعلومات تقنية '
                    'عن مرحلة التسميع عند حدوث عطل دون الصوت أو نص التلاوة. '
                    'يمكنك عرض معلومات التشخيص ونسخها من الإعدادات؛ لا تُرسل تلقائيًا. '
                    'تُحفظ تسجيلات القراء التي تطلب تحميلها في مساحة التطبيق الخاصة. لا يوجد حساب مستخدم، '
                    'ولا إعلانات، ولا تتبع تحليلي، ولا مشاركة لهذه '
                    'البيانات مع أي طرف آخر.',
              ),
              const _PrivacySection(
                title: 'الاستماع والمصادر الخارجية الاختيارية',
                icon: Icons.headphones_rounded,
                body: 'التفسير الميسر والبحث بالكتابة يعملان دون إنترنت. '
                    'يتصل التطبيق بـ EveryAyah فقط عندما تطلب تحميل سورة كاملة '
                    'بصوت القارئ الذي تختاره. يتلقى المصدر عنوان اتصالك وطلب '
                    'السورة والقارئ ويطبق سياسته. يمكن إلغاء التحميل وإعادته لاحقًا. '
                    'الاستماع، واختيار مقطع من آية إلى آية، وتكراره تعمل محليًا '
                    'بعد تحميل السورة. لا يوجد بث مباشر، ولا يبدأ اتصال عند فتح '
                    'التطبيق أو التفسير أو البحث أو تشغيل تسجيل محفوظ. '
                    'لا يُرسل صوت الميكروفون أو تقدمك أو أخطاؤك.',
              ),
              const _PrivacySection(
                title: 'الاهتزاز',
                icon: Icons.vibration_rounded,
                body: 'يستخدم إذن الاهتزاز فقط لتنبيهك عند تأكيد خطأ '
                    'محتمل. يمكنك تعطيله من إعدادات القراءة.',
              ),
              const _PrivacySection(
                title: 'تذكير المراجعة',
                icon: Icons.notifications_none_rounded,
                body: 'لا يطلب التطبيق إذن الإشعارات إلا إذا فعّلت تذكير '
                    'المراجعة. تُجدول التذكيرات محليًا على جهازك في الأوقات '
                    'والأيام التي تختارها، ولا يُرسل أي شيء إلى خادم. '
                    'يمكنك إيقافها من الإعدادات في أي وقت.',
              ),
              const _PrivacySection(
                title: 'الاحتفاظ والحذف',
                icon: Icons.delete_outline_rounded,
                body: 'تبقى بيانات التقدم على الجهاز حتى تعيد ضبطها. '
                    'يمكنك حذف تقدم الصفحة أو السورة وسجل الأخطاء '
                    'من داخل التطبيق. يمكنك حذف تسجيل السورة المحمّل من تبويب الاستماع '
                    'عند اختيار القارئ نفسه. لحذف كل البيانات، امسح بيانات '
                    'التطبيق من إعدادات Android أو أزل التطبيق. نسخ '
                    'احتياطي سحابي لهذه البيانات معطّل.',
              ),
              const _PrivacySection(
                title: 'الأمان والحدود',
                icon: Icons.security_rounded,
                body: 'يعمل التطبيق دون إنترنت، وتحمي Android بياناته '
                    'داخل مساحة التطبيق. ثَبِّتْ أداة مساعدة تجريبية، '
                    'وليس مرجعًا معتمدًا لتصحيح القرآن. ينبغي مراجعة '
                    'النتائج مع شيخ أو حافظ متقن لرواية ورش عن نافع.',
              ),
              const _PrivacySection(
                title: 'الجهة المسؤولة والتواصل',
                icon: Icons.contact_support_outlined,
                body: 'يدير التطبيق ID Digitals. يمكن إرسال استفسار '
                    'خصوصية عبر البريد appthabbit@gmail.com.',
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const Key('open-privacy-policy-website'),
                onPressed: () => _openWebsite(context),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('فتح السياسة على الويب'),
              ),
              const SizedBox(height: 10),
              const SelectableText(
                _privacyPolicyUrl,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreditsScreen extends StatelessWidget {
  const _CreditsScreen();

  Future<void> _openWebsite(BuildContext context) async {
    try {
      final opened = await _externalLinksChannel.invokeMethod<bool>(
        'openCredits',
      );
      if (opened != true) throw PlatformException(code: 'not-opened');
    } on MissingPluginException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'يمكنك نسخ الرابط الظاهر أدناه وفتحه في المتصفح.',
            textDirection: TextDirection.rtl,
          ),
        ),
      );
    } on PlatformException {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذّر فتح المتصفح. يمكنك نسخ الرابط الظاهر أدناه.',
            textDirection: TextDirection.rtl,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('حول ثَبِّتْ والمصادر')),
        body: SafeArea(
          child: ListView(
            key: const Key('credits-screen'),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              const Center(child: _ThabbitBrandTitle()),
              const SizedBox(height: 8),
              Text(
                'المصادر، الشكر، التراخيص وحدود الاستخدام',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              Card.filled(
                color: colors.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'بيان مهم: توثيق مصدر أو ترخيص لا يعني اعتماد التطبيق '
                    'أو تزكيته من تلك الجهة. ثَبِّتْ أداة مساعدة تجريبية لا '
                    'تغني عن الشيخ أو المعلّم، ولا تقيّم أحكام التجويد.',
                    key: const Key('credits-no-endorsement'),
                    style: TextStyle(
                      height: 1.6,
                      fontWeight: FontWeight.w700,
                      color: colors.onErrorContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const _PrivacySection(
                title: 'التطوير والملكية',
                icon: Icons.info_outline_rounded,
                body: 'تطوير وإدارة ID Digitals. الاسم '
                    'والشعار والشفرة الأصلية للتطبيق ليست برمجيات مفتوحة '
                    'المصدر ما لم يذكر خلاف ذلك. حقوق المكونات الخارجية '
                    'تبقى لأصحابها وفق تراخيصها وشروطها.',
              ),
              const _PrivacySection(
                title: 'نص القرآن والخط',
                icon: Icons.menu_book_rounded,
                body: 'يعرض التطبيق بيانات مصحف ورش Unicode الإصدار 0.10 '
                    'والخط المطابق، المنسوبة إلى مجمع الملك فهد لطباعة '
                    'المصحف الشريف، عبر مرآة بيانات المطور thetruetruth. '
                    'تتضمن الحزمة 114 سورة و6214 آية. هذا الإسناد لا يعني '
                    'أن المجمع اعتمد التطبيق أو راجعه. يعرض خيار الرسم '
                    'المشرقي النص نفسه بخط Amiri Quran (رخصة SIL Open '
                    'Font License 1.1) بعد تحويل الضبط المغاربي إلى '
                    'المشرقي على الجهاز.',
              ),
              const _PrivacySection(
                title: 'الأحزاب والأثمان والتنقل',
                icon: Icons.explore_outlined,
                body: 'استُخدمت بيانات quran-center/quran-meta الإصدار '
                    '6.0.17 بترخيص MIT، ثم رُبطت ببيانات المصحف داخل '
                    'التطبيق. تحتاج الحدود الخاصة برواية ورش إلى مراجعة '
                    'متخصص مؤهل، ولا تمثل حكمًا دينيًا معتمدًا.',
              ),
              const _PrivacySection(
                title: 'التعرّف الصوتي المحلي',
                icon: Icons.graphic_eq_rounded,
                body: 'النموذج التجريبي مشتق من '
                    'mohammed/fastconformer-quran-ar المرخص CC BY 4.0، '
                    'ودُرّب وصُدّر بأدوات NVIDIA NeMo، ويعمل محليًا بواسطة '
                    'ONNX Runtime وflutter_onnxruntime. يقيس مطابقة نصية '
                    'تقريبية فقط ولا يصحح المخارج أو الصفات أو التجويد.',
              ),
              const _PrivacySection(
                title: 'مواد التجربة الصوتية',
                icon: Icons.record_voice_over_outlined,
                body: 'استُخدمت في مراحل التدريب والتحقق والاختبار تسجيلات '
                    'منسوبة إلى عبد الباسط عبد الصمد، وإبراهيم الدوسري، '
                    'وياسين الجزائري، مفهرسة عبر EveryAyah/Alfurqan. لا '
                    'تُضمّن التسجيلات الخام في التطبيق، ولا يعني ذكر القراء '
                    'مشاركتهم أو اعتمادهم له. توثيق المصدر وحده لا يثبت إذن '
                    'إعادة الاستخدام؛ راجع صفحة الويب لبيان الحقوق الكامل.',
              ),
              const _PrivacySection(
                title: 'البرمجيات مفتوحة المصدر',
                icon: Icons.code_rounded,
                body: 'يستخدم التطبيق Flutter وDart وONNX Runtime وحزم '
                    'flutter_onnxruntime وrecord وshared_preferences '
                    'وwakelock_plus ومكونات انتقالية أخرى. تعرض الصفحة '
                    'التالية نصوص تراخيص الحزم المضمّنة كما يولدها Flutter.',
              ),
              OutlinedButton.icon(
                key: const Key('open-source-licenses'),
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: _brandName,
                  applicationIcon: const Padding(
                    padding: EdgeInsets.all(8),
                    child: _ThabbitLogo(size: 58),
                  ),
                  applicationLegalese:
                      'حقوق المكونات الخارجية لأصحابها وفق تراخيصها.',
                ),
                icon: const Icon(Icons.description_outlined),
                label: const Text('تراخيص البرمجيات مفتوحة المصدر'),
              ),
              const _PrivacySection(
                title: 'التفسير الميسر والاستماع الاختياري',
                icon: Icons.headphones_outlined,
                body: 'التفسير الميسر من مجمع الملك فهد، عبر Tanzil.net، '
                    'ومحافظ على نص المصدر. شروط Tanzil للتفاسير والترجمات '
                    'تسمح بالاستخدام غير التجاري وتتطلب إذن الناشر لغير ذلك. '
                    'تسجيلات السور الاختيارية من EveryAyah.com. '
                    'خريطة اختلاف عدّ الآيات مشتقة من Quranpedia بترخيص MIT. '
                    'قد يشمل التفسير أو التسجيل مقطعًا أوسع عند اختلاف حدود الآيات؛ '
                    'يُوضح ذلك قبل التشغيل. لا يغني الربط الآلي عن مراجعة متخصص.',
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('open-credits-website'),
                onPressed: () => _openWebsite(context),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('فتح التفاصيل والمصادر على الويب'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const _PrivacyPolicyScreen(),
                  ),
                ),
                icon: const Icon(Icons.privacy_tip_outlined),
                label: const Text('سياسة الخصوصية'),
              ),
              const SizedBox(height: 10),
              const SelectableText(
                _creditsUrl,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacySection extends StatelessWidget {
  const _PrivacySection({
    required this.title,
    required this.icon,
    required this.body,
  });

  final String title;
  final IconData icon;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(body, style: const TextStyle(height: 1.65)),
          ],
        ),
      );
}

class _ThabbitLogo extends StatelessWidget {
  const _ThabbitLogo({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'شعار $_brandName',
        image: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .22),
          child: Image.asset(
            _brandLogoAsset,
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
          ),
        ),
      );
}

class _ThabbitBrandTitle extends StatelessWidget {
  const _ThabbitBrandTitle({this.logoSize = 34, this.fontSize = 20});

  final double logoSize;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _ThabbitLogo(size: logoSize),
          const SizedBox(width: 9),
          Text(
            _brandName,
            textDirection: TextDirection.rtl,
            style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800),
          ),
        ],
      );
}

enum SessionState { ready, listening, paused }

class _RecitationPage {
  const _RecitationPage({
    required this.label,
    required this.sections,
    required this.words,
  });

  final String label;
  final List<_RecitationPageSection> sections;
  final List<QuranWord> words;

  QuranSurah get primarySurah => sections.first.surah;
  int get firstAyah => sections.first.ayahs.first.number;
  int get lastAyah => sections.last.ayahs.last.number;
  int get juz => sections.first.ayahs.first.juz;

  bool containsSurah(int surahNumber) =>
      sections.any((section) => section.surah.number == surahNumber);
}

class _RecitationPageSection {
  const _RecitationPageSection({
    required this.surah,
    required this.ayahs,
    required this.words,
    required this.wordOffset,
  });

  final QuranSurah surah;
  final List<QuranAyah> ayahs;
  final List<QuranWord> words;
  final int wordOffset;
}

class _MushafWordLine {
  const _MushafWordLine(this.wordIndices);

  final List<int> wordIndices;
}

class _MushafSectionLayout {
  const _MushafSectionLayout({
    required this.section,
    required this.lines,
  });

  final _RecitationPageSection section;
  final List<_MushafWordLine> lines;
}

class _MushafNavigationTarget {
  const _MushafNavigationTarget(this.pageLabel, {this.surah, this.ayah});

  final String pageLabel;
  final int? surah;
  final int? ayah;
}

class _MemorizationChallenge {
  const _MemorizationChallenge({
    required this.difficulty,
    required this.startLabel,
    required this.endLabel,
    required this.pageRanges,
    required this.targetWordCount,
    required this.promptPageIndex,
    required this.promptWordIndices,
    this.plan,
    this.thumunId,
    this.miniRound,
  });

  /// The revision plan and eighth of a plan test; null in a mini test.
  final RevisionPlan? plan;
  final int? thumunId;

  /// Which round of the running mini test this is; null in a plan test.
  final int? miniRound;
  final MemorizationDifficulty difficulty;
  final String startLabel;
  final String endLabel;
  final Map<int, ({int start, int end})> pageRanges;
  final int targetWordCount;
  final int promptPageIndex;
  final List<int> promptWordIndices;

  ({int start, int end})? rangeForPage(int pageIndex) => pageRanges[pageIndex];

  int? promptOrdinal(int pageIndex, int wordIndex) {
    if (pageIndex != promptPageIndex) return null;
    final ordinal = promptWordIndices.indexOf(wordIndex);
    return ordinal < 0 ? null : ordinal;
  }
}

/// A mini test in progress: its rounds and how each one went.
class _MiniTestRun {
  _MiniTestRun({required this.setup, required this.rounds});

  final MiniTestSetup setup;
  final List<MiniTestRound> rounds;
  final List<MiniTestRoundResult> results = [];
  int combo = 0;
  int bestCombo = 0;
  int points = 0;

  /// The round being recited (or the next one, between rounds).
  int get roundIndex => results.length;
  bool get finished => results.length >= rounds.length;
}

class RecitationScreen extends StatefulWidget {
  const RecitationScreen({
    super.key,
    this.audioCapture,
    this.recognizer,
    this.reminderScheduler,
    this.random,
    this.isDarkMode = false,
    this.onDarkModeChanged,
  });

  final AudioCapture? audioCapture;
  final RecitationRecognizer? recognizer;
  final ReminderScheduler? reminderScheduler;
  final math.Random? random;
  final bool isDarkMode;
  final ValueChanged<bool>? onDarkModeChanged;

  @override
  State<RecitationScreen> createState() => _RecitationScreenState();
}

class _RecitationScreenState extends State<RecitationScreen>
    with WidgetsBindingObserver {
  void _updateReader(VoidCallback update) => setState(update);
  static const _recognitionIntervalFrames = 10;
  static const _savedPageKey = 'reader.last_page_index';
  static const _mistakeVibrationKey = 'reader.mistake_vibration.v1';
  WarshQuranPack? _quran;
  WarshNavigationPack? _navigation;
  Map<String, WarshNavigationPosition> _hizbBoundariesByAyah = const {};
  int _selectedSurahIndex = 0;
  int _selectedPageIndex = 0;
  List<_RecitationPage> _pages = const [];
  List<QuranWord> _words = const [];
  bool _hideVerses = false;
  bool _revealTargetWord = false;
  bool _revealTargetAyah = false;
  SessionState _state = SessionState.ready;
  int _current = 0;
  Set<int> _acceptedWordIndices = const {};
  Set<int> _errorWordIndices = const {};
  late final AudioCapture _audioCapture;
  late final RecitationRecognizer _recognizer;
  final RollingAudioBuffer _recognitionBuffer = RollingAudioBuffer();
  RecitationProgressTracker? _progressTracker;
  StreamSubscription<AudioFrame>? _audioSubscription;
  bool _busy = false;
  bool _recognizerReady = false;
  bool _inferenceBusy = false;
  final ValueNotifier<double> _microphoneLevel = ValueNotifier(0);
  int _capturedFrames = 0;
  int _levelUpdateCounter = 0;
  String? _captureError;
  String? _lastTranscript;
  Duration? _lastInferenceTime;
  late final PageController _pageController;
  int _pageGeneration = 0;
  SharedPreferencesAsync? _preferences;
  UserProgressSnapshot _userProgress = UserProgressSnapshot.empty;
  Future<void> _progressWrite = Future<void>.value();
  DateTime? _activeSessionStartedAt;
  Set<String> _sessionMistakeKeys = <String>{};
  Set<String> _sessionAcceptedWordIds = <String>{};
  int _sessionHintsUsed = 0;
  _MemorizationChallenge? _challenge;
  bool _challengeCompleting = false;
  int? _challengePageTransitionTarget;
  _MiniTestRun? _miniTest;
  MiniTestSetup? _lastMiniTestSetup;
  _MiniRoundIntro? _roundIntro;
  Timer? _roundIntroTimer;
  final VoiceCue _voiceCue = const VoiceCue();
  late final math.Random _random = widget.random ?? math.Random();
  int? _alreadyAppliedPageTransitionTarget;
  bool _revisionPageCompleting = false;
  bool _firstUseHelpScheduled = false;
  bool _vibrateOnMistake = true;
  bool _recoveringAudio = false;
  int _streamRecoveries = 0;
  int _lastInferenceFrame = 0;
  int _lastProgressFrame = 0;
  bool _comfortableReading = false;
  double _readerScale = 1;
  final Map<String, List<_MushafSectionLayout>> _layoutCache = {};
  late final ReminderScheduler _reminders;
  String? _celebration;
  Timer? _celebrationTimer;
  static const _streakBadgeSeenKey = 'progress.streak_badge_seen.v1';
  String? _streakBadgeSeen;
  final Map<String, double> _wordWidthCache = {};
  Timer? _warmTimer;
  String? _warmedFor;
  MushafScript get _script => MushafScriptSetting.current;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController();
    _audioCapture = widget.audioCapture ?? RecordAudioCapture();
    _recognizer = widget.recognizer ?? OnnxRecitationRecognizer();
    _audioSubscription = _audioCapture.frames.listen(
      _onAudioFrame,
      onError: (Object error, [StackTrace? stackTrace]) =>
          unawaited(_recoverAudioStream(error, stackTrace)),
    );
    _reminders = widget.reminderScheduler ??
        (kIsWeb
            ? const NoopReminderScheduler()
            : LocalNotificationReminderScheduler());
    MushafScriptSetting.notifier.addListener(_onScriptChanged);
    unawaited(_restoreStreakBadge());
    _loadQuran();
    unawaited(_restoreReaderAppearance());
  }

  void _onScriptChanged() {
    _layoutCache.clear();
    _warmedFor = null;
    if (mounted) setState(() {});
  }

  String _streakBadgeToken(int streak) => '${dayKey(DateTime.now())}:$streak';

  /// The streak shown on the progress button, until the user has seen it.
  /// It returns the next day, or when the streak grows.
  int? get _unseenStreak {
    final streak = _userProgress.streak();
    if (streak <= 0 || _streakBadgeSeen == _streakBadgeToken(streak)) {
      return null;
    }
    return streak;
  }

  Future<void> _restoreStreakBadge() async {
    try {
      final seen = await (_preferences ??= SharedPreferencesAsync())
          .getString(_streakBadgeSeenKey);
      if (mounted && seen != null) setState(() => _streakBadgeSeen = seen);
    } catch (_) {}
  }

  void _markStreakBadgeSeen() {
    final streak = _userProgress.streak();
    if (streak <= 0) return;
    final token = _streakBadgeToken(streak);
    if (_streakBadgeSeen == token) return;
    setState(() => _streakBadgeSeen = token);
    unawaited(() async {
      try {
        await (_preferences ??= SharedPreferencesAsync())
            .setString(_streakBadgeSeenKey, token);
      } catch (_) {}
    }());
  }

  /// Lays out the pages beside the current one once the reader has been
  /// still for a moment, one page per timer tick, so a swipe never has to
  /// measure 150 words before it can show the next page.
  void _warmNeighbourLayouts(int pageIndex, double availableWidth) {
    final token = '${_script.name}:$pageIndex:$availableWidth';
    if (_warmedFor == token) return;
    _warmedFor = token;
    _warmTimer?.cancel();
    final pending = [
      for (final neighbour in [pageIndex + 1, pageIndex - 1])
        if (neighbour >= 0 && neighbour < _pages.length) neighbour,
    ];
    void warmNext() {
      if (!mounted || pending.isEmpty || _warmedFor != token) return;
      final neighbour = pending.removeAt(0);
      if (neighbour < _pages.length) {
        final page = _pages[neighbour];
        final fontSize = _mushafFontSize(page, neighbour);
        if (neighbour < 2) {
          _openingMushafLayout(page,
              fontSize: fontSize, availableWidth: availableWidth);
        } else {
          _fixedMushafLayout(page,
              fontSize: fontSize, availableWidth: availableWidth);
        }
      }
      if (pending.isNotEmpty) {
        _warmTimer = Timer(const Duration(milliseconds: 120), warmNext);
      }
    }

    _warmTimer = Timer(const Duration(milliseconds: 350), warmNext);
  }

  bool get _revisedToday =>
      _userProgress.activeDays.contains(dayKey(DateTime.now()));

  /// Re-applies the saved reminder plan. Nothing touches the notification
  /// system until the user has turned reminders on.
  Future<void> _syncReminders() async {
    try {
      final plan =
          await ReminderStore(_preferences ??= SharedPreferencesAsync()).load();
      if (!plan.enabled) return;
      await _reminders.apply(plan, revisedToday: _revisedToday);
    } catch (_) {
      // Reminders are optional.
    }
  }

  void _celebrate(String message) {
    _celebrationTimer?.cancel();
    setState(() => _celebration = message);
    unawaited(HapticFeedback.lightImpact());
    _celebrationTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _celebration = null);
    });
  }

  Future<void> _showReminderPlanner() async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => ReminderPlannerScreen(
        scheduler: _reminders,
        store: ReminderStore(_preferences ??= SharedPreferencesAsync()),
        revisedToday: _revisedToday,
      ),
    ));
  }

  QuranSurah? get _selectedSurah => _quran?.surahs[_selectedSurahIndex];

  _RecitationPage? get _selectedPage =>
      _pages.isEmpty ? null : _pages[_selectedPageIndex];

  WarshNavigationPosition? get _selectedHizbPosition {
    final quran = _quran;
    final navigation = _navigation;
    final page = _selectedPage;
    if (quran == null || navigation == null || page == null) return null;
    final firstSection = page.sections.first;
    final ayahId = quran.surahs
            .take(firstSection.surah.number - 1)
            .fold<int>(0, (total, surah) => total + surah.ayahCount) +
        firstSection.ayahs.first.number;
    return navigation.atAyahId(ayahId);
  }

  List<_RecitationPage> _buildPages(WarshQuranPack quran) {
    final pages = <_RecitationPage>[];
    var label = '';
    var pageWords = <QuranWord>[];
    var sections = <_RecitationPageSection>[];
    QuranSurah? sectionSurah;
    var sectionAyahs = <QuranAyah>[];

    void finishSection() {
      if (sectionSurah == null || sectionAyahs.isEmpty) return;
      final offset = pageWords.length;
      final words = List<QuranWord>.unmodifiable(
        sectionAyahs.expand((ayah) => ayah.words),
      );
      pageWords.addAll(words);
      sections.add(
        _RecitationPageSection(
          surah: sectionSurah!,
          ayahs: List.unmodifiable(sectionAyahs),
          words: words,
          wordOffset: offset,
        ),
      );
      sectionAyahs = <QuranAyah>[];
    }

    void finishPage() {
      finishSection();
      if (sections.isEmpty) return;
      pages.add(
        _RecitationPage(
          label: label,
          sections: List.unmodifiable(sections),
          words: List.unmodifiable(pageWords),
        ),
      );
      sections = <_RecitationPageSection>[];
      pageWords = <QuranWord>[];
      sectionSurah = null;
    }

    for (final surah in quran.surahs) {
      for (final ayah in surah.ayahs) {
        final ayahPage = canonicalWarshPageLabel(ayah.page);
        if (label.isNotEmpty && ayahPage != label) finishPage();
        label = ayahPage;
        if (sectionSurah?.number != surah.number) {
          finishSection();
          sectionSurah = surah;
        }
        sectionAyahs.add(ayah);
      }
    }
    finishPage();
    return List.unmodifiable(pages);
  }

  Future<void> _loadQuran() async {
    final quranFuture = WarshQuranPack.loadAsset();
    final navigationFuture = WarshNavigationPack.loadAsset();
    final savedPageFuture = _readSavedPage();
    final progressFuture = _readProgress();
    final mistakeVibrationFuture = _readMistakeVibration();
    final quran = await quranFuture;
    final navigation = await navigationFuture;
    final pages = _buildPages(quran);
    final savedPage = await savedPageFuture;
    final userProgress = await progressFuture;
    final vibrateOnMistake = await mistakeVibrationFuture;
    final pageIndex = savedPage.clamp(0, pages.length - 1);
    final selectedPage = pages[pageIndex];
    final words = selectedPage.words;
    final tajwidAnalysis = TajwidPageAnalysis.analyze(words);
    final revisedIndices = _revisedIndicesForWords(words, userProgress);
    if (mounted) {
      setState(() {
        _quran = quran;
        _navigation = navigation;
        _hizbBoundariesByAyah = {
          for (final position in navigation.positions)
            '${position.surah}:${position.ayah}': position,
        };
        _pages = pages;
        _selectedPageIndex = pageIndex;
        _selectedSurahIndex = selectedPage.primarySurah.number - 1;
        _words = words;
        _userProgress = userProgress;
        _vibrateOnMistake = vibrateOnMistake;
        _current = _initialCursor(words.length, revisedIndices);
        _acceptedWordIndices = revisedIndices;
        _errorWordIndices = const {};
        _progressTracker = RecitationProgressTracker(
          words.map((word) => word.recognitionNormalized),
          boundaryRules: tajwidAnalysis.boundaryRules,
          initiallyAcceptedWordIndices: revisedIndices,
          startWordIndex: _initialCursor(words.length, revisedIndices),
        );
      });
      if (pageIndex != 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _jumpPageControllerAfterApplyingPage(pageIndex);
        });
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_maybeShowFirstUseHelp());
      });
      unawaited(_syncReminders());
    }
  }

  Future<void> _maybeShowFirstUseHelp() async {
    if (_firstUseHelpScheduled) return;
    _firstUseHelpScheduled = true;

    var alreadyShown = false;
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      alreadyShown = await preferences.getBool(walkthroughHiddenKey) ?? false;
    } catch (_) {
      // The guidance can still be shown when preference storage is absent.
    }
    if (!mounted || alreadyShown) return;

    await _showWalkthrough();
  }

  Future<void> _showWalkthrough() async {
    if (_state == SessionState.listening) await _pauseCapture();
    if (!mounted) return;
    final preferences = _preferences ??= SharedPreferencesAsync();
    var hidden = false;
    try {
      hidden = await preferences.getBool(walkthroughHiddenKey) ?? false;
    } catch (_) {}
    if (!mounted) return;
    final hide = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (_) => AppWalkthrough(initiallyHidden: hidden),
    ));
    if (hide != null) {
      try {
        await preferences.setBool(walkthroughHiddenKey, hide);
      } catch (_) {}
    }
  }

  Future<int> _readSavedPage() async {
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      return await preferences.getInt(_savedPageKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<UserProgressSnapshot> _readProgress() async {
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      return await UserProgressStore(preferences).load();
    } catch (_) {
      return UserProgressSnapshot.empty;
    }
  }

  Future<bool> _readMistakeVibration() async {
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      return await preferences.getBool(_mistakeVibrationKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> _setMistakeVibration(bool enabled) async {
    if (mounted) setState(() => _vibrateOnMistake = enabled);
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      await preferences.setBool(_mistakeVibrationKey, enabled);
    } catch (_) {
      // Haptic feedback remains usable for this session without persistence.
    }
  }

  Future<void> _persistProgress() {
    return _progressWrite = _progressWrite.then((_) async {
      try {
        final preferences = _preferences ??= SharedPreferencesAsync();
        await UserProgressStore(preferences).save(_userProgress);
      } catch (_) {
        // Learning sessions remain usable when preference storage is absent.
      }
    });
  }

  Set<int> _revisedIndicesForWords(
    List<QuranWord> words, [
    UserProgressSnapshot? snapshot,
  ]) {
    final revised = (snapshot ?? _userProgress).revisedWordIds;
    return Set.unmodifiable({
      for (var index = 0; index < words.length; index++)
        if (revised.contains(words[index].id)) index,
    });
  }

  int _initialCursor(int wordCount, Set<int> accepted) {
    if (wordCount <= 0) return 0;
    return Iterable<int>.generate(wordCount).firstWhere(
      (index) => !accepted.contains(index),
      orElse: () => wordCount - 1,
    );
  }

  Future<void> _savePage(int pageIndex) async {
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      await preferences.setInt(_savedPageKey, pageIndex);
    } catch (_) {
      // The reader remains usable if platform preference storage is absent.
    }
  }

  Future<void> _changePage(
    int pageIndex, {
    int? preferredSurahIndex,
    bool preserveChallenge = false,
  }) async {
    if (_quran == null || pageIndex < 0 || pageIndex >= _pages.length) return;
    if (!mounted) return;
    // Page navigation is not an implicit test cancellation. An active test is
    // kept until the user explicitly cancels it or completes its final page.
    final keepChallenge = preserveChallenge || _challenge != null;
    final wasListening = _state == SessionState.listening;
    if (!keepChallenge) {
      await _recordActiveSession(completed: false);
    }
    _pageGeneration++;
    final selectedPage = _pages[pageIndex];
    final words = selectedPage.words;
    final tajwidAnalysis = TajwidPageAnalysis.analyze(words);
    final selectedSurahIndex = preferredSurahIndex != null &&
            selectedPage.containsSurah(preferredSurahIndex + 1)
        ? preferredSurahIndex
        : selectedPage.primarySurah.number - 1;
    final challengeRange =
        keepChallenge ? _challenge?.rangeForPage(pageIndex) : null;
    final revisedIndices = keepChallenge
        ? Set<int>.unmodifiable({
            for (var index = 0; index < words.length; index++)
              if (_sessionAcceptedWordIds.contains(words[index].id) &&
                  challengeRange != null &&
                  index >= challengeRange.start &&
                  index < challengeRange.end)
                index,
          })
        : _revisedIndicesForWords(words);
    setState(() {
      _selectedSurahIndex = selectedSurahIndex;
      _selectedPageIndex = pageIndex;
      _words = words;
      _state = wasListening ? SessionState.listening : _state;
      _current =
          challengeRange?.start ?? _initialCursor(words.length, revisedIndices);
      _acceptedWordIndices = revisedIndices;
      _errorWordIndices = const {};
      _revealTargetWord = false;
      _revealTargetAyah = false;
      if (!keepChallenge) {
        _challenge = null;
        _challengeCompleting = false;
        _activeSessionStartedAt = wasListening ? DateTime.now() : null;
        _sessionMistakeKeys = <String>{};
        _sessionAcceptedWordIds = <String>{};
        _sessionHintsUsed = 0;
      }
      _capturedFrames = 0;
      _lastInferenceFrame = 0;
      _lastProgressFrame = 0;
      _levelUpdateCounter = 0;
      _captureError = null;
      _lastTranscript = null;
      _lastInferenceTime = null;
      _progressTracker = RecitationProgressTracker(
        words.map((word) => word.recognitionNormalized),
        boundaryRules: tajwidAnalysis.boundaryRules,
        initiallyAcceptedWordIndices: revisedIndices,
        startWordIndex: _current,
      );
    });
    _recognitionBuffer.reset();
    unawaited(_savePage(pageIndex));
  }

  void _jumpPageControllerAfterApplyingPage(int pageIndex) {
    if (!_pageController.hasClients) return;
    final visiblePage = _pageController.page?.round();
    if (visiblePage == pageIndex) {
      _alreadyAppliedPageTransitionTarget = null;
      return;
    }
    // `_changePage` has already installed the words and tracker. Mark this
    // controller jump so onPageChanged does not install the same page a
    // second time while microphone startup is beginning.
    _alreadyAppliedPageTransitionTarget = pageIndex;
    _pageController.jumpToPage(pageIndex);
  }

  Future<void> _showSurahPicker() async {
    final quran = _quran;
    if (quran == null || _busy) return;
    final selected = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => FractionallySizedBox(
        heightFactor: .84,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              child: Text(
                'اختر السورة',
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                itemCount: quran.surahs.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final surah = quran.surahs[index];
                  return ListTile(
                    key: Key('surah-option-${surah.number}'),
                    selected: index == _selectedSurahIndex,
                    leading: CircleAvatar(
                      backgroundColor:
                          Theme.of(context).colorScheme.secondaryContainer,
                      foregroundColor:
                          Theme.of(context).colorScheme.onSecondaryContainer,
                      child: Text(_arabicNumber(surah.number)),
                    ),
                    title: Text(
                      'سورة ${surah.nameArabic}',
                      textDirection: TextDirection.rtl,
                    ),
                    subtitle: Text(
                      '${_arabicNumber(surah.ayahCount)} آيات • ${surah.nameEnglish}',
                      textDirection: TextDirection.rtl,
                    ),
                    trailing: index == _selectedSurahIndex
                        ? Icon(
                            Icons.check_circle_rounded,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                    onTap: () => Navigator.pop(context, index),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      final pageIndex = _pages.indexWhere(
        (page) => page.containsSurah(selected + 1),
      );
      if (pageIndex >= 0) {
        await _changePage(pageIndex, preferredSurahIndex: selected);
        _jumpPageControllerAfterApplyingPage(pageIndex);
        final start = _words.indexWhere((word) => word.surah == selected + 1);
        if (start >= 0 && _challenge == null) await _setRecitationStart(start);
      }
    }
  }

  Future<void> _jumpToPageLabel(String pageLabel) async {
    final canonicalLabel = canonicalWarshPageLabel(pageLabel);
    final pageIndex = _pages.indexWhere(
      (page) => page.label == canonicalLabel,
    );
    if (pageIndex < 0) return;
    await _changePage(pageIndex);
    _jumpPageControllerAfterApplyingPage(pageIndex);
  }

  Future<void> _showMushafNavigation() async {
    final quran = _quran;
    final navigation = _navigation;
    final selectedPage = _selectedPage;
    if (quran == null || navigation == null || selectedPage == null || _busy) {
      return;
    }

    final currentPosition = _selectedHizbPosition ?? navigation.positions.first;
    final pageController = TextEditingController(text: selectedPage.label);
    var selectedHizb = currentPosition.hizb;
    var selectedPosition = currentPosition.positionInHizb;
    String? pageError;

    final target = await showModalBottomSheet<_MushafNavigationTarget>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (modalContext) => StatefulBuilder(
        builder: (context, setModalState) {
          final hizbTarget = navigation.position(
            selectedHizb,
            selectedPosition,
          );
          final targetSurah = quran.surahs[hizbTarget.surah - 1];
          return Directionality(
            textDirection: TextDirection.rtl,
            child: FractionallySizedBox(
              heightFactor: .86,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                child: ListView(
                  key: const Key('mushaf-navigation-scroll'),
                  children: [
                    const Text(
                      'الانتقال في المصحف',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'الصفحة',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('page-jump-field'),
                            controller: pageController,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            textInputAction: TextInputAction.go,
                            decoration: InputDecoration(
                              labelText: 'رقم الصفحة من 1 إلى 604',
                              errorText: pageError,
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            onSubmitted: (_) {
                              final page = int.tryParse(pageController.text);
                              if (page == null || page < 1 || page > 604) {
                                setModalState(
                                  () => pageError = 'أدخل رقم صفحة صحيحًا',
                                );
                                return;
                              }
                              Navigator.pop(
                                modalContext,
                                _MushafNavigationTarget('$page'),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: FilledButton(
                            key: const Key('page-jump-submit'),
                            onPressed: () {
                              final page = int.tryParse(pageController.text);
                              if (page == null || page < 1 || page > 604) {
                                setModalState(
                                  () => pageError = 'أدخل رقم صفحة صحيحًا',
                                );
                                return;
                              }
                              Navigator.pop(
                                modalContext,
                                _MushafNavigationTarget('$page'),
                              );
                            },
                            child: const Text('انتقال'),
                          ),
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Divider(height: 1),
                    ),
                    Text(
                      'الحزب وتقسيماته',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    DropdownButtonFormField<int>(
                      key: const Key('hizb-selector'),
                      initialValue: selectedHizb,
                      decoration: const InputDecoration(
                        labelText: 'الحزب',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        for (var hizb = 1; hizb <= 60; hizb++)
                          DropdownMenuItem(
                            value: hizb,
                            child: Text('الحزب ${_arabicNumber(hizb)}'),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setModalState(() => selectedHizb = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (var position = 0; position < 8; position++)
                          ChoiceChip(
                            key: Key('hizb-position-$position'),
                            label: Text(_hizbPositionLabel(position)),
                            selected: selectedPosition == position,
                            onSelected: (_) => setModalState(
                              () => selectedPosition = position,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'سورة ${targetSurah.nameArabic} • الآية ${_arabicNumber(hizbTarget.ayah)} • الصفحة ${_arabicNumberText(canonicalWarshPageLabel(hizbTarget.page))}',
                      key: const Key('hizb-target-preview'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const Key('hizb-jump-submit'),
                      onPressed: () => Navigator.pop(
                        modalContext,
                        _MushafNavigationTarget(
                          canonicalWarshPageLabel(hizbTarget.page),
                          surah: hizbTarget.surah,
                          ayah: hizbTarget.ayah,
                        ),
                      ),
                      icon: const Icon(Icons.menu_book_rounded),
                      label: Text(
                        'الانتقال إلى ${_hizbPositionLabel(selectedPosition)}',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (target != null && mounted) {
      await _jumpToPageLabel(target.pageLabel);
      if (mounted && target.surah != null && _challenge == null) {
        final index = _words.indexWhere(
            (word) => word.surah == target.surah && word.ayah == target.ayah);
        if (index >= 0) await _setRecitationStart(index);
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
    pageController.dispose();
  }

  int _acceptedChallengeWords(_MemorizationChallenge challenge) {
    return math.min(
      challenge.targetWordCount,
      _sessionAcceptedWordIds.length,
    );
  }

  Future<RevisionSessionRecord?> _recordActiveSession({
    required bool completed,
  }) async {
    final startedAt = _activeSessionStartedAt;
    final page = _selectedPage;
    final surah = _selectedSurah;
    if (startedAt == null || page == null || surah == null) return null;
    final challenge = _challenge;
    final accepted = challenge == null
        ? _sessionAcceptedWordIds.length
        : _acceptedChallengeWords(challenge);
    final mistakes = _sessionMistakeKeys.length;
    final now = DateTime.now();
    final record = RevisionSessionRecord(
      id: '${now.microsecondsSinceEpoch}',
      startedAt: startedAt,
      durationSeconds: math.max(1, now.difference(startedAt).inSeconds).toInt(),
      surahNumber: surah.number,
      surahName: surah.nameArabic,
      pageNumber: int.tryParse(page.label) ?? _selectedPageIndex + 1,
      kind: challenge == null
          ? RevisionSessionKind.reading
          : RevisionSessionKind.memorization,
      difficulty: challenge?.difficulty,
      thumunId: challenge?.thumunId,
      targetWords: challenge?.targetWordCount ?? _words.length,
      acceptedWords: accepted,
      mistakeCount: mistakes,
      hintsUsed: _sessionHintsUsed,
      completed: completed,
    );
    _activeSessionStartedAt = null;
    _sessionMistakeKeys = <String>{};
    _sessionAcceptedWordIds = <String>{};
    _sessionHintsUsed = 0;
    final before = _userProgress;
    if (mounted) {
      setState(() => _userProgress = _userProgress.add(record));
    } else {
      _userProgress = _userProgress.add(record);
    }
    await _persistProgress();
    final message = celebrationAfterSession(before, _userProgress);
    if (message != null && mounted) _celebrate(message);
    if (!before.activeDays.contains(dayKey(DateTime.now()))) {
      // First revision today: quiet the rest of today's reminders.
      unawaited(_syncReminders());
    }
    return record;
  }

  Future<void> _showProgressDashboard() async {
    final quran = _quran;
    if (quran == null) return;
    _markStreakBadgeSeen();
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: .82,
        child: _ProgressDashboard(
          progress: _userProgress,
          quran: quran,
          onResetSurah: _resetSurahRevision,
          onClearMistakes: _clearMistakes,
        ),
      ),
    );
  }

  Future<UserProgressSnapshot> _resetSurahRevision(int surahNumber) async {
    final quran = _quran;
    if (quran == null || surahNumber < 1 || surahNumber > quran.surahs.length) {
      return _userProgress;
    }
    final wordIds = quran.surahs[surahNumber - 1].ayahs
        .expand((ayah) => ayah.words)
        .map((word) => word.id);
    final updated = _userProgress.resetRevisedWords(wordIds);
    if (identical(updated, _userProgress)) return _userProgress;

    if (_challenge == null) {
      final revisedIndices = _revisedIndicesForWords(_words, updated);
      final tajwidAnalysis = TajwidPageAnalysis.analyze(_words);
      _pageGeneration++;
      setState(() {
        _userProgress = updated;
        _acceptedWordIndices = revisedIndices;
        _errorWordIndices = const {};
        _current = _initialCursor(_words.length, revisedIndices);
        _progressTracker = RecitationProgressTracker(
          _words.map((word) => word.recognitionNormalized),
          boundaryRules: tajwidAnalysis.boundaryRules,
          initiallyAcceptedWordIndices: revisedIndices,
          startWordIndex: _current,
        );
      });
      _recognitionBuffer.reset();
    } else {
      setState(() => _userProgress = updated);
    }
    await _persistProgress();
    return _userProgress;
  }

  Future<UserProgressSnapshot> _clearMistakes() async {
    final updated = _userProgress.clearMistakes();
    if (identical(updated, _userProgress)) return _userProgress;
    if (mounted) {
      setState(() => _userProgress = updated);
    } else {
      _userProgress = updated;
    }
    await _persistProgress();
    return _userProgress;
  }

  Future<void> _startMemorizationChallenge({bool miniTest = false}) async {
    final quran = _quran;
    final navigation = _navigation;
    if (_words.isEmpty || _busy || quran == null || navigation == null) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _RevisionPlanBuilder(
        initialPlan: _userProgress.activePlan,
        initialMiniTest: miniTest,
        initialMiniTestSetup: _lastMiniTestSetup,
      ),
    );
    if (choice == null || !mounted) return;

    if (_state == SessionState.listening) {
      await _pauseCapture();
    } else {
      await _recordActiveSession(completed: false);
    }
    if (!mounted) return;

    if (choice is MiniTestSetup) {
      await _startMiniTest(choice);
      return;
    }
    final plan = choice as RevisionPlan;
    _miniTest = null;
    final previousPlan = _userProgress.activePlan;
    var effectivePlan = previousPlan != null &&
            hasSameRevisionPlanConfiguration(previousPlan, plan)
        ? previousPlan
        : plan;
    // A plan starts at a random eighth of its range (plans saved before this
    // get one too), then moves on in order from there.
    if (effectivePlan.startThumunId == null) {
      effectivePlan = effectivePlan.withRandomStart(_random);
    }
    setState(() => _userProgress = _userProgress.withPlan(effectivePlan));
    await _persistProgress();

    final selectedThumunId = nextRevisionThumunId(
      plan: effectivePlan,
      sessions: _userProgress.sessions,
    );
    final startBoundary = navigation.positions[selectedThumunId - 1];
    final endBoundary = startBoundary.id < navigation.positions.length
        ? navigation.positions[startBoundary.id]
        : null;
    final startLabel =
        '${quran.surahs[startBoundary.surah - 1].nameArabic} ${startBoundary.ayah}';
    final endLabel = endBoundary == null
        ? 'آخر القرآن'
        : '${quran.surahs[endBoundary.surah - 1].nameArabic} ${endBoundary.ayah}';
    await _launchChallenge(
      startAyahId: startBoundary.startAyahId,
      endAyahId: endBoundary?.startAyahId ?? quran.ayahCount + 1,
      difficulty: effectivePlan.difficulty,
      plan: effectivePlan,
      thumunId: startBoundary.id,
      startLabel: startLabel,
      endLabel: endLabel,
      announcement:
          'اختبار ثمن ${_arabicNumber(startBoundary.id)}: من $startLabel إلى $endLabel',
    );
  }

  /// Hides the text from [startAyahId] up to (not including) [endAyahId],
  /// opens its first page, shows the opening words and starts listening.
  Future<bool> _launchChallenge({
    required int startAyahId,
    required int endAyahId,
    required MemorizationDifficulty difficulty,
    required String startLabel,
    required String endLabel,
    String? announcement,
    RevisionPlan? plan,
    int? thumunId,
    int? miniRound,
  }) async {
    final quran = _quran;
    if (quran == null) return false;
    final surahOffsets = <int>[0];
    for (final surah in quran.surahs) {
      surahOffsets.add(surahOffsets.last + surah.ayahCount);
    }

    int globalAyahId(QuranWord word) {
      final surahNumber = word.surah ?? 1;
      final ayahNumber = word.ayah ?? 1;
      return surahOffsets[surahNumber - 1] + ayahNumber;
    }

    final pageRanges = <int, ({int start, int end})>{};
    var targetWordCount = 0;
    for (var pageIndex = 0; pageIndex < _pages.length; pageIndex++) {
      final words = _pages[pageIndex].words;
      var start = -1;
      var end = -1;
      for (var wordIndex = 0; wordIndex < words.length; wordIndex++) {
        final ayahId = globalAyahId(words[wordIndex]);
        if (ayahId >= startAyahId && ayahId < endAyahId) {
          if (start < 0) start = wordIndex;
          end = wordIndex + 1;
        }
      }
      if (start >= 0) {
        pageRanges[pageIndex] = (start: start, end: end);
        targetWordCount += end - start;
      }
    }
    if (pageRanges.isEmpty || targetWordCount == 0) return false;
    final firstPageIndex = pageRanges.keys.first;
    await _changePage(firstPageIndex);
    if (_pageController.hasClients) {
      _challengePageTransitionTarget = firstPageIndex;
      _jumpPageControllerAfterApplyingPage(firstPageIndex);
    }
    if (!mounted) return false;

    final firstRange = pageRanges[firstPageIndex]!;
    final firstPageWords = _pages[firstPageIndex].words;
    final startingWord = firstPageWords[firstRange.start];
    final promptWordIndices = <int>[];
    for (var index = firstRange.start;
        index < firstRange.end && promptWordIndices.length < 3;
        index++) {
      final word = firstPageWords[index];
      if (word.surah != startingWord.surah || word.ayah != startingWord.ayah) {
        break;
      }
      promptWordIndices.add(index);
    }
    final challenge = _MemorizationChallenge(
      plan: plan,
      thumunId: thumunId,
      miniRound: miniRound,
      difficulty: difficulty,
      startLabel: startLabel,
      endLabel: endLabel,
      pageRanges: Map.unmodifiable(pageRanges),
      targetWordCount: targetWordCount,
      promptPageIndex: firstPageIndex,
      promptWordIndices: List.unmodifiable(promptWordIndices),
    );
    setState(() {
      _challenge = challenge;
      _challengeCompleting = false;
      _state = SessionState.ready;
      _hideVerses = true;
      _revealTargetWord = false;
      _revealTargetAyah = false;
      _current = firstRange.start;
      _acceptedWordIndices = const {};
      _errorWordIndices = const {};
      _sessionMistakeKeys = <String>{};
      _sessionAcceptedWordIds = <String>{};
      _sessionHintsUsed = 0;
      _lastTranscript = null;
      _captureError = null;
    });
    _progressTracker = RecitationProgressTracker(
      _words.map((word) => word.recognitionNormalized),
      boundaryRules: TajwidPageAnalysis.analyze(_words).boundaryRules,
      startWordIndex: firstRange.start,
    );
    _recognitionBuffer.reset();
    if (announcement != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(announcement, textDirection: TextDirection.rtl),
        ),
      );
    }
    await _startCapture();
    return true;
  }

  /// Plans the rounds of a mini test over the chosen hizbs and starts the
  /// first one.
  Future<void> _startMiniTest(MiniTestSetup setup) async {
    final quran = _quran;
    final navigation = _navigation;
    if (quran == null || navigation == null) return;
    _lastMiniTestSetup = setup;
    final positions = navigation.positions;
    final firstThumun = (setup.startHizb - 1) * 8;
    final afterLastThumun = setup.endHizb * 8;
    final startAyahId = positions[firstThumun].startAyahId;
    final endAyahId = afterLastThumun < positions.length
        ? positions[afterLastThumun].startAyahId
        : quran.ayahCount + 1;
    final ayahs = <MiniTestAyah>[];
    var globalId = 0;
    for (final surah in quran.surahs) {
      for (final ayah in surah.ayahs) {
        globalId++;
        if (globalId >= startAyahId && globalId < endAyahId) {
          ayahs.add(MiniTestAyah(
            globalId: globalId,
            surah: surah.number,
            ayah: ayah.number,
            wordCount: ayah.words.length,
            surahAyahCount: surah.ayahCount,
          ));
        }
      }
    }
    final rounds = planMiniTestRounds(
      ayahs: ayahs,
      rounds: setup.rounds,
      random: _random,
    );
    if (rounds.isEmpty) return;
    _miniTest = _MiniTestRun(setup: setup, rounds: rounds);
    if (setup.speakHasbuk) unawaited(_voiceCue.prepare());
    await _startMiniTestRound();
  }

  Future<void> _startMiniTestRound() async {
    final run = _miniTest;
    final quran = _quran;
    if (run == null || quran == null || run.finished) return;
    final round = run.rounds[run.roundIndex];
    final surahName = quran.surahs[round.surah - 1].nameArabic;
    final launched = await _launchChallenge(
      startAyahId: round.startAyahId,
      endAyahId: round.endAyahId + 1,
      difficulty: run.setup.difficulty,
      miniRound: run.roundIndex,
      startLabel: '$surahName ${_arabicNumber(round.firstAyah)}',
      endLabel: '$surahName ${_arabicNumber(round.lastAyah)}',
    );
    if (!mounted || !identical(_miniTest, run)) return;
    if (!launched) {
      setState(() => _miniTest = null);
      return;
    }
    _roundIntroTimer?.cancel();
    setState(() => _roundIntro = _MiniRoundIntro(
          index: run.roundIndex,
          total: run.rounds.length,
          results: List.of(run.results),
          surahName: surahName,
          round: round,
        ));
    _roundIntroTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted) setState(() => _roundIntro = null);
    });
  }

  /// The teacher's «حسبك»: the round ends, its points are shown and the
  /// next round waits for the reader.
  Future<void> _completeMiniTestRound(RevisionSessionRecord record) async {
    final run = _miniTest;
    if (run == null || run.finished) return;
    final spoken = run.setup.speakHasbuk
        ? Future<bool>.delayed(
            const Duration(milliseconds: 250),
            () => _voiceCue.speak(
              VoiceCue.hasbuk,
              voiceId: run.setup.voiceId,
            ),
          )
        : null;
    unawaited(HapticFeedback.mediumImpact());
    final round = run.rounds[run.roundIndex];
    final result = MiniTestRoundResult(
      ayahs: round.ayahCount,
      words: record.targetWords,
      mistakes: record.mistakeCount,
      hints: record.hintsUsed,
    );
    run.combo = result.flawless ? run.combo + 1 : 0;
    run.bestCombo = math.max(run.bestCombo, run.combo);
    final gained = miniTestRoundPoints(result, combo: run.combo);
    run.points += gained;
    run.results.add(result);
    _roundIntroTimer?.cancel();
    setState(() {
      _challenge = null;
      _challengeCompleting = false;
      _roundIntro = null;
      _hideVerses = false;
      _revealTargetWord = false;
      _revealTargetAyah = false;
    });
    String? nextLabel;
    if (!run.finished) {
      final next = run.rounds[run.roundIndex];
      nextLabel =
          'سورة ${_quran!.surahs[next.surah - 1].nameArabic} • ${_arabicNumber(next.firstAyah)}–${_arabicNumber(next.lastAyah)}';
    }
    final keepGoing = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _MiniRoundDialog(
        run: run,
        result: result,
        gained: gained,
        spoken: spoken,
        nextLabel: nextLabel,
        onAddVoice: () => unawaited(_voiceCue.openVoiceSettings()),
      ),
    );
    if (!mounted || !identical(_miniTest, run)) return;
    if (keepGoing == true && !run.finished) {
      await _startMiniTestRound();
    } else {
      await _finishMiniTest(run);
    }
  }

  Future<void> _finishMiniTest(_MiniTestRun run) async {
    setState(() => _miniTest = null);
    if (run.results.isEmpty) return;
    final store = MiniTestStatsStore();
    final before = await store.load();
    final after = before.addTest(
      points: run.points,
      flawless: run.results.where((result) => result.flawless).length,
    );
    await store.save(after);
    if (!mounted) return;
    final again = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _MiniTestResultDialog(run: run, before: before, after: after),
    );
    if (again == true && mounted) {
      await _startMemorizationChallenge(miniTest: true);
    }
  }

  String _challengeBannerText(_MemorizationChallenge challenge) {
    final words =
        '${_arabicNumber(_acceptedChallengeWords(challenge))}/${_arabicNumber(challenge.targetWordCount)} كلمة';
    final run = _miniTest;
    final round = challenge.miniRound;
    if (round == null || run == null) {
      return 'اختبار ثمن ${_arabicNumber(challenge.thumunId ?? 0)} • ${challenge.difficulty.arabicLabel} • $words';
    }
    return 'اختبار قصير • الجولة ${_arabicNumber(round + 1)}/${_arabicNumber(run.rounds.length)} • ${challenge.startLabel}–${_arabicNumber(run.rounds[round].lastAyah)} • $words • ${_arabicNumber(run.points)} نقطة';
  }

  Future<void> _completeMemorizationChallenge() async {
    final challenge = _challenge;
    if (challenge == null || _activeSessionStartedAt == null) return;
    final record = await _pauseCapture(completed: true);
    if (!mounted || record == null) return;
    if (challenge.miniRound != null) {
      await _completeMiniTestRound(record);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('challenge-result-dialog'),
        title: const Text('أحسنت، اكتمل التحدي'),
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _ThabbitLogo(size: 48),
              const SizedBox(height: 8),
              Text(
                '${_arabicNumber(record.score)}٪',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontSize: 42,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${_arabicNumber(record.acceptedWords)} كلمة • ${_arabicNumber(record.mistakeCount)} مواضع أُعيدت • ${_arabicNumber(record.hintsUsed)} تلميحات',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'هذه نتيجة متابعة للحفظ وليست تقييماً للتجويد أو المخارج.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('تم'),
          ),
        ],
      ),
    );
    if (mounted) {
      setState(() {
        _challenge = null;
        _challengeCompleting = false;
        _hideVerses = false;
        _revealTargetWord = false;
        _revealTargetAyah = false;
      });
    }
  }

  Future<void> _cancelMemorizationChallenge() async {
    if (_state == SessionState.listening) {
      await _pauseCapture(completed: false);
    } else {
      await _recordActiveSession(completed: false);
    }
    if (!mounted) return;
    setState(() {
      _challenge = null;
      _challengeCompleting = false;
      _miniTest = null;
      _roundIntro = null;
      _hideVerses = false;
      _revealTargetWord = false;
      _revealTargetAyah = false;
    });
  }

  Future<void> _toggleSession() async {
    if (_state == SessionState.listening) {
      await _pauseCapture();
      return;
    }
    await _startCapture();
  }

  Future<void> _startCapture() async {
    setState(() {
      _busy = true;
      _captureError = null;
    });
    var stage = 'model-init';
    try {
      if (!_recognizerReady) {
        await _recognizer.initialize();
        _recognizerReady = true;
      }
      stage = 'microphone-start';
      _pageGeneration++;
      _capturedFrames = 0;
      _lastInferenceFrame = 0;
      _lastProgressFrame = 0;
      _recognitionBuffer.reset();
      _streamRecoveries = 0;
      await _startMicrophoneWithRecovery();
      if (!mounted) {
        await _audioCapture.stop();
        return;
      }
      setState(() {
        _state = SessionState.listening;
        _activeSessionStartedAt ??= DateTime.now();
      });
      unawaited(_setScreenAwake(true));
    } catch (error, stackTrace) {
      _onAudioError(error, stage: stage, stackTrace: stackTrace);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startMicrophoneWithRecovery() async {
    const maxAttempts = 3;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        await _audioCapture.start();
        return;
      } on MicrophonePermissionDenied {
        rethrow;
      } catch (error, stackTrace) {
        if (attempt == maxAttempts - 1) {
          Error.throwWithStackTrace(error, stackTrace);
        }
        // Android devices can expose different AudioRecord routes for the
        // handset microphone. RecordAudioCapture replaces the failed native
        // recorder and advances MIC -> VOICE_RECOGNITION -> DEFAULT, while
        // other AudioCapture implementations still receive safe retries.
        try {
          await _audioCapture.stop();
        } catch (_) {
          // The final attempt will surface a stable device error.
        }
        await Future<void>.delayed(
          Duration(milliseconds: 180 + (attempt * 120)),
        );
      }
    }
  }

  Future<void> _recoverAudioStream(Object error, StackTrace? stackTrace) async {
    if (!mounted || _state != SessionState.listening) return;
    if (_recoveringAudio || _streamRecoveries >= 2) {
      _onAudioError(error, stage: 'audio-stream', stackTrace: stackTrace);
      unawaited(_audioCapture.stop());
      return;
    }
    _recoveringAudio = true;
    _streamRecoveries++;
    final generation = ++_pageGeneration;
    _recognitionBuffer.reset();
    try {
      await _audioCapture.stop();
      if (!mounted ||
          _state != SessionState.listening ||
          generation != _pageGeneration) {
        return;
      }
      await _startMicrophoneWithRecovery();
      if (!mounted ||
          _state != SessionState.listening ||
          generation != _pageGeneration) {
        await _audioCapture.stop();
        return;
      }
      _capturedFrames = 0;
      _lastInferenceFrame = 0;
      _lastProgressFrame = 0;
    } catch (recoveryError, recoveryStack) {
      if (mounted && generation == _pageGeneration) {
        _onAudioError(recoveryError,
            stage: 'audio-stream-recovery', stackTrace: recoveryStack);
      }
    } finally {
      _recoveringAudio = false;
    }
  }

  Future<RevisionSessionRecord?> _pauseCapture({
    bool completed = false,
  }) async {
    RevisionSessionRecord? record;
    _pageGeneration++;
    setState(() => _busy = true);
    try {
      await _audioCapture.stop();
      if (mounted) {
        setState(() {
          _state = SessionState.paused;
          _microphoneLevel.value = 0;
        });
        _recognitionBuffer.reset();
        unawaited(_setScreenAwake(false));
      }
      record = await _recordActiveSession(completed: completed);
    } catch (error, stackTrace) {
      _onAudioError(
        error,
        stage: 'microphone-stop',
        stackTrace: stackTrace,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return record;
  }

  Future<void> _reset() async {
    await _recordActiveSession(completed: false);
    setState(() => _busy = true);
    try {
      await _audioCapture.stop();
    } catch (error, stackTrace) {
      _onAudioError(
        error,
        stage: 'microphone-reset',
        stackTrace: stackTrace,
      );
    }
    if (!mounted) return;
    final revisedIndices = _revisedIndicesForWords(_words);
    final tajwidAnalysis = TajwidPageAnalysis.analyze(_words);
    _pageGeneration++;
    setState(() {
      _state = SessionState.ready;
      _current = _initialCursor(_words.length, revisedIndices);
      _acceptedWordIndices = revisedIndices;
      _errorWordIndices = const {};
      _revealTargetWord = false;
      _revealTargetAyah = false;
      _microphoneLevel.value = 0;
      _capturedFrames = 0;
      _lastInferenceFrame = 0;
      _lastProgressFrame = 0;
      _levelUpdateCounter = 0;
      _captureError = null;
      _lastTranscript = null;
      _lastInferenceTime = null;
      _busy = false;
      _progressTracker = RecitationProgressTracker(
        _words.map((word) => word.recognitionNormalized),
        boundaryRules: tajwidAnalysis.boundaryRules,
        initiallyAcceptedWordIndices: revisedIndices,
        startWordIndex: _current,
      );
    });
    _recognitionBuffer.reset();
    unawaited(_setScreenAwake(false));
  }

  Future<void> _confirmResetCurrentPageRevision() async {
    if (_words.isEmpty || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          key: const Key('reset-current-page-dialog'),
          title: const Text('إعادة تقدم الصفحة الحالية؟'),
          content: const Text(
            'سيُحذف تقدم هذه الصفحة فقط. سيبقى تقدم بقية السورة '
            'والصفحات محفوظًا.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              key: const Key('confirm-reset-current-page'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('إعادة الصفحة'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await _resetCurrentPageRevision();
    }
  }

  Future<void> _resetCurrentPageRevision() async {
    if (_words.isEmpty || _busy) return;
    await _recordActiveSession(completed: false);
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await _audioCapture.stop();
    } catch (error, stackTrace) {
      _onAudioError(
        error,
        stage: 'microphone-page-reset',
        stackTrace: stackTrace,
      );
    }
    if (!mounted) return;

    final pageWordIds = _words.map((word) => word.id).toSet();
    final updated = _userProgress.resetRevisedWords(pageWordIds);
    final challengeRange = _challenge?.rangeForPage(_selectedPageIndex);
    final revisedIndices = _challenge == null
        ? _revisedIndicesForWords(_words, updated)
        : const <int>{};
    final tajwidAnalysis = TajwidPageAnalysis.analyze(_words);
    final cursor =
        challengeRange?.start ?? _initialCursor(_words.length, revisedIndices);
    _pageGeneration++;
    setState(() {
      _userProgress = updated;
      _state = SessionState.ready;
      _current = cursor;
      _acceptedWordIndices = revisedIndices;
      _errorWordIndices = const {};
      _revealTargetWord = false;
      _revealTargetAyah = false;
      _microphoneLevel.value = 0;
      _capturedFrames = 0;
      _lastInferenceFrame = 0;
      _lastProgressFrame = 0;
      _levelUpdateCounter = 0;
      _captureError = null;
      _lastTranscript = null;
      _lastInferenceTime = null;
      _challengeCompleting = false;
      _revisionPageCompleting = false;
      _busy = false;
      _progressTracker = RecitationProgressTracker(
        _words.map((word) => word.recognitionNormalized),
        boundaryRules: tajwidAnalysis.boundaryRules,
        initiallyAcceptedWordIndices: revisedIndices,
        startWordIndex: _current,
      );
    });
    _recognitionBuffer.reset();
    await _persistProgress();
    unawaited(_setScreenAwake(false));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'أعيد تقدم الصفحة الحالية فقط. احتفظنا بتقدم بقية السورة.',
          textDirection: TextDirection.rtl,
        ),
      ),
    );
  }

  void _onAudioFrame(AudioFrame frame) {
    if (!mounted || _state != SessionState.listening) return;
    _capturedFrames++;
    try {
      _recognitionBuffer.add(frame);
    } catch (error, stackTrace) {
      _onAudioError(error, stage: 'audio-buffer', stackTrace: stackTrace);
      return;
    }
    if (_capturedFrames % _recognitionIntervalFrames == 0) {
      unawaited(_recognizeWindow());
    }
    _levelUpdateCounter++;
    if (_levelUpdateCounter < 3) return;
    _levelUpdateCounter = 0;
    final visualLevel = (frame.normalizedRms * 8).clamp(0.0, 1.0);
    _microphoneLevel.value = visualLevel;
  }

  Future<void> _recognizeWindow() async {
    if (_inferenceBusy || _state != SessionState.listening) return;
    // Short windows reduce CPU work during fluent recitation. Keep the full
    // six-second context available when progress stalls.
    final waveform = _recognitionBuffer.snapshot(
      maximumSamples: _capturedFrames - _lastProgressFrame < 75 ? 48000 : 96000,
    );
    if (waveform == null) return;
    final generation = _pageGeneration;
    final tracker = _progressTracker;
    _inferenceBusy = true;
    final submittedFrame = _capturedFrames;
    _lastInferenceFrame = submittedFrame;
    var stage = 'model-run';
    try {
      final result = await _recognizer.transcribe(waveform);
      if (!mounted ||
          _state != SessionState.listening ||
          generation != _pageGeneration ||
          tracker != _progressTracker) {
        return;
      }
      stage = 'page-tracking';
      final tracking = tracker?.track(result.transcript,
          allowPageEndRelocation: _challenge == null);
      var challengeCompleted = false;
      var revisionPageCompleted = false;
      var progressChanged = false;
      var shouldVibrate = false;
      int? nextChallengePage;
      stage = 'ui-update';
      setState(() {
        final previousCurrent = _current;
        final previousAccepted = _acceptedWordIndices;
        final previousErrors = _errorWordIndices;
        final activeWordIndex = tracking?.activeWordIndex;
        if (activeWordIndex != null && _words.isNotEmpty) {
          _current = activeWordIndex.clamp(0, _words.length - 1);
        }
        if (_current != previousCurrent) {
          _revealTargetWord = false;
          _revealTargetAyah = false;
        }
        _acceptedWordIndices = tracking?.acceptedWordIndices ?? const {};
        if (_acceptedWordIndices.length > previousAccepted.length) {
          _lastProgressFrame = _capturedFrames;
        }
        _errorWordIndices = tracking?.errorWordIndices ?? const {};
        final challengeRange = _challenge?.rangeForPage(_selectedPageIndex);
        final newlyAcceptedIndices = _acceptedWordIndices
            .where((index) => !previousAccepted.contains(index))
            .where(
              (index) =>
                  challengeRange == null ||
                  (index >= challengeRange.start && index < challengeRange.end),
            )
            .toList(growable: false);
        _sessionAcceptedWordIds.addAll(
          newlyAcceptedIndices.map((index) => _words[index].id),
        );
        final updatedProgress = _userProgress.markRevisedWords(
          _acceptedWordIndices.map((index) => _words[index].id),
        );
        if (!identical(updatedProgress, _userProgress)) {
          _userProgress = updatedProgress;
          progressChanged = true;
        }
        final newlyConfirmedErrors = _errorWordIndices
            .where((index) => !previousErrors.contains(index))
            .where((index) => index >= 0 && index < _words.length)
            .toList(growable: false);
        if (newlyConfirmedErrors.isNotEmpty) {
          final pageNumber = int.tryParse(_selectedPage?.label ?? '') ??
              _selectedPageIndex + 1;
          for (final index in newlyConfirmedErrors) {
            final word = _words[index];
            final surahNumber = word.surah ?? _selectedSurah?.number;
            final ayahNumber = word.ayah;
            if (surahNumber == null || ayahNumber == null) continue;
            _userProgress = _userProgress.recordMistake(
              wordId: word.id,
              surahNumber: surahNumber,
              ayahNumber: ayahNumber,
              wordPosition: word.position,
              pageNumber: pageNumber,
              wordDisplay: word.display,
            );
            progressChanged = true;
          }
          shouldVibrate = _vibrateOnMistake;
        }
        _sessionMistakeKeys.addAll(
          _errorWordIndices.map((index) => '$_selectedPageIndex:$index'),
        );
        _lastTranscript = result.transcript;
        _lastInferenceTime = result.inferenceTime;
        final challenge = _challenge;
        final range = challengeRange;
        if (shouldAdvanceRevisionPage(
          reachedPageEnd: tracking?.reachedPageEnd ?? false,
          challengeActive: challenge != null,
          transitionPending: _revisionPageCompleting,
        )) {
          revisionPageCompleted = true;
          _revisionPageCompleting = true;
        }
        if (challenge != null && range != null && !_challengeCompleting) {
          final acceptedOnPage = _acceptedWordIndices
              .where((index) => index >= range.start && index < range.end)
              .length;
          final acceptedSomethingOnThisPage = newlyAcceptedIndices.any(
            (index) => index >= range.start && index < range.end,
          );
          if (acceptedSomethingOnThisPage &&
              acceptedOnPage >= range.end - range.start) {
            final pages = challenge.pageRanges.keys.toList()..sort();
            final currentPagePosition = pages.indexOf(_selectedPageIndex);
            if (currentPagePosition >= 0 &&
                currentPagePosition < pages.length - 1) {
              nextChallengePage = pages[currentPagePosition + 1];
              _challengeCompleting = true;
            } else {
              challengeCompleted = true;
              _challengeCompleting = true;
            }
          }
        }
      });
      if (progressChanged) unawaited(_persistProgress());
      if (shouldVibrate) unawaited(_vibrateForMistake());
      final challengePage = nextChallengePage;
      if (challengePage != null) {
        unawaited(_advanceMemorizationChallenge(challengePage));
      } else if (challengeCompleted) {
        unawaited(_completeMemorizationChallenge());
      } else if (revisionPageCompleted) {
        unawaited(_advanceRevisionPage());
      }
    } catch (error, stackTrace) {
      if (mounted &&
          generation == _pageGeneration &&
          _state == SessionState.listening) {
        _onAudioError(error, stage: stage, stackTrace: stackTrace);
        unawaited(_audioCapture.stop());
      }
    } finally {
      _inferenceBusy = false;
      // Consume the newest audio immediately after a slower inference finishes;
      // never queue stale windows or wait for another periodic boundary.
      if (mounted &&
          _state == SessionState.listening &&
          _capturedFrames - _lastInferenceFrame >= _recognitionIntervalFrames) {
        scheduleMicrotask(_recognizeWindow);
      }
    }
  }

  Future<void> _advanceMemorizationChallenge(int nextPageIndex) async {
    final challenge = _challenge;
    final currentRange = challenge?.rangeForPage(_selectedPageIndex);
    if (challenge == null || currentRange == null) return;
    setState(() => _challengePageTransitionTarget = nextPageIndex);
    if (_pageController.hasClients) {
      await _pageController.animateToPage(
        nextPageIndex,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    } else {
      await _changePage(nextPageIndex, preserveChallenge: true);
    }
    if (mounted) setState(() => _challengeCompleting = false);
  }

  Future<void> _vibrateForMistake() async {
    try {
      await _mistakeVibrationChannel.invokeMethod<void>('vibrateMistake');
    } on MissingPluginException {
      try {
        await HapticFeedback.vibrate();
      } catch (_) {}
    } on PlatformException {
      try {
        await HapticFeedback.vibrate();
      } catch (_) {}
    }
  }

  Future<void> _advanceRevisionPage() async {
    try {
      final fullyRevised = _acceptedWordIndices.length == _words.length;
      final nextPageIndex = _selectedPageIndex + 1;
      if (nextPageIndex >= _pages.length) {
        await _pauseCapture(completed: fullyRevised);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                fullyRevised
                    ? 'أحسنت، اكتملت مراجعة آخر صفحة.'
                    : 'وصلت إلى نهاية المصحف.',
                textDirection: TextDirection.rtl,
              ),
            ),
          );
        }
        return;
      }

      await _recordActiveSession(completed: fullyRevised);
      await _changePage(nextPageIndex);
      if (!mounted) return;
      if (_pageController.hasClients) {
        _alreadyAppliedPageTransitionTarget = nextPageIndex;
        await _pageController.animateToPage(
          nextPageIndex,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOut,
        );
      }
    } finally {
      if (mounted) setState(() => _revisionPageCompleting = false);
    }
  }

  void _onAudioError(
    Object error, {
    required String stage,
    StackTrace? stackTrace,
  }) {
    if (!mounted) return;
    debugPrint(
      'Recitation error [$stage] (${error.runtimeType}): $error\n'
      '${stackTrace ?? StackTrace.current}',
    );
    final message = switch (error) {
      MicrophonePermissionDenied() =>
        'يلزم السماح باستخدام الميكروفون من إعدادات الجهاز.',
      RecognitionUnavailable(code: 'recognition-memory') =>
        'لا توجد ذاكرة كافية لتشغيل التسميع. أغلق التطبيقات الأخرى ثم حاول مجددًا. '
            'يمكنك عرض معلومات التشخيص من الإعدادات.',
      RecognitionUnavailable() =>
        'تعذّر تشغيل نموذج التعرّف المحلي. حاول مرة أخرى.\n'
            'رمز التشخيص: ${_errorDiagnostic(error, stage)}',
      _ => 'تعذّر تشغيل الميكروفون. حاول مرة أخرى.\n'
          'رمز التشخيص: ${_errorDiagnostic(error, stage)}',
    };
    setState(() {
      _state = SessionState.ready;
      _microphoneLevel.value = 0;
      _captureError = message;
      if (error is RecognitionUnavailable) _recognizerReady = false;
    });
    _recognitionBuffer.reset();
    unawaited(_recordActiveSession(completed: false));
    unawaited(_setScreenAwake(false));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message, textDirection: TextDirection.rtl)),
    );
  }

  String _errorDiagnostic(Object error, String stage) {
    final detail = switch (error) {
      PlatformException() =>
        '${error.code}${error.message == null ? '' : ' / ${error.message}'}',
      MicrophoneUnavailable() => error.message,
      _ => error.toString(),
    };
    final raw = '$stage / $detail';
    final compact = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    return compact.length <= 150 ? compact : '${compact.substring(0, 147)}...';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_state == SessionState.listening &&
        state != AppLifecycleState.resumed) {
      setState(() {
        _state = SessionState.paused;
        _microphoneLevel.value = 0;
      });
      unawaited(_audioCapture.stop());
      _recognitionBuffer.reset();
      unawaited(_recordActiveSession(completed: false));
      unawaited(_setScreenAwake(false));
    }
  }

  Future<void> _setScreenAwake(bool enabled) async {
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (_) {
      // Some test/desktop hosts do not expose a wakelock implementation.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MushafScriptSetting.notifier.removeListener(_onScriptChanged);
    _celebrationTimer?.cancel();
    _roundIntroTimer?.cancel();
    _warmTimer?.cancel();
    _pageController.dispose();
    unawaited(_audioSubscription?.cancel());
    unawaited(_audioCapture.dispose());
    unawaited(_recognizer.dispose());
    unawaited(_setScreenAwake(false));
    _microphoneLevel.dispose();
    super.dispose();
  }

  Future<void> _showRecognitionDiagnostics() async {
    final report = await RecognitionDiagnostics.read();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('recognition-diagnostics-dialog'),
        scrollable: true,
        title: const Text('معلومات التشخيص'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'معلومات تقنية عن الجهاز والتسميع، دون تسجيل صوتي أو نص التلاوة. '
              'لا تُرسل تلقائيًا. يمكنك نسخها وإرسالها للدعم إذا رغبت.',
              textDirection: TextDirection.rtl,
            ),
            const SizedBox(height: 12),
            SelectableText(
              report,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إغلاق'),
          ),
          TextButton.icon(
            key: const Key('copy-recognition-diagnostics'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (!mounted || !dialogContext.mounted) return;
              Navigator.pop(dialogContext);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('نُسخت معلومات التشخيص')),
              );
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text('نسخ'),
          ),
        ],
      ),
    );
  }

  Future<void> _showReaderSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (modalContext) => StatefulBuilder(
        builder: (context, setModalState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(
              key: const Key('reader-settings-scroll'),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _ThabbitBrandTitle(logoSize: 40, fontSize: 22),
                  const SizedBox(height: 4),
                  Text(
                    'إعدادات القراءة',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    key: const Key('walkthrough-setting'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.help_outline_rounded),
                    title: const Text('دليل استخدام التطبيق'),
                    subtitle: const Text('شرح جميع الميزات وطريقة التسميع'),
                    onTap: () {
                      Navigator.pop(modalContext);
                      unawaited(_showWalkthrough());
                    },
                  ),
                  ListTile(
                    key: const Key('revision-reminders-setting'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: const Text('تذكير المراجعة'),
                    subtitle: const Text('اختر أوقات التذكير وأيامه'),
                    onTap: () {
                      Navigator.pop(modalContext);
                      unawaited(_showReminderPlanner());
                    },
                  ),
                  ListTile(
                    key: const Key('recitation-start-setting'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.my_location_rounded),
                    title: const Text('اختيار موضع بدء التسميع'),
                    subtitle: const Text('من بداية الصفحة أو من آية تختارها'),
                    onTap: () {
                      Navigator.pop(modalContext);
                      unawaited(_showRecitationStart());
                    },
                  ),
                  SwitchListTile(
                    key: const Key('comfortable-reading-toggle'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('قراءة مريحة مع التمرير'),
                    subtitle: const Text('نفس نص ورش بحجم أكبر'),
                    value: _comfortableReading,
                    onChanged: (value) {
                      setState(() => _comfortableReading = value);
                      setModalState(() {});
                      unawaited(_saveReaderAppearance());
                    },
                  ),
                  if (_comfortableReading) ...[
                    const Text('حجم خط القراءة'),
                    Slider(
                      key: const Key('reader-font-scale'),
                      value: _readerScale,
                      min: .85,
                      max: 1.6,
                      divisions: 15,
                      label: '${(_readerScale * 100).round()}٪',
                      onChanged: (value) {
                        setState(() => _readerScale = value);
                        setModalState(() {});
                      },
                      onChangeEnd: (_) => unawaited(_saveReaderAppearance()),
                    ),
                  ],
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'رسم المصحف',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<MushafScript>(
                          key: const Key('mushaf-script-setting'),
                          showSelectedIcon: false,
                          segments: [
                            for (final script in MushafScript.values)
                              ButtonSegment(
                                value: script,
                                label: Text(script.arabicLabel),
                              ),
                          ],
                          selected: {_script},
                          onSelectionChanged: (selection) {
                            unawaited(
                              MushafScriptSetting.select(selection.first),
                            );
                            setModalState(() {});
                          },
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _script.description,
                          key: const Key('mushaf-script-description'),
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_quran case final quran?)
                          Container(
                            key: const Key('mushaf-script-preview'),
                            margin: const EdgeInsets.only(top: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              _script.text(quran.basmalaWords
                                  .map((word) => word.display)
                                  .join(' ')),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: _script.fontFamily,
                                fontSize: 22 * _script.fontScale,
                                height: _script == MushafScript.mashriqi
                                    ? 1.9
                                    : 1.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    key: const Key('dark-mode-toggle'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('الوضع الداكن'),
                    secondary: Icon(
                      widget.isDarkMode
                          ? Icons.dark_mode_rounded
                          : Icons.light_mode_rounded,
                    ),
                    value: widget.isDarkMode,
                    onChanged: (enabled) {
                      widget.onDarkModeChanged?.call(enabled);
                      setModalState(() {});
                    },
                  ),
                  SwitchListTile(
                    key: const Key('mistake-vibration-toggle'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('الاهتزاز عند الخطأ'),
                    subtitle: const Text(
                      'يهتز الهاتف مرة واحدة بعد تأكيد عدم تطابق الكلمة',
                    ),
                    secondary: const Icon(Icons.vibration_rounded),
                    value: _vibrateOnMistake,
                    onChanged: (enabled) {
                      unawaited(_setMistakeVibration(enabled));
                      setModalState(() {});
                    },
                  ),
                  TextButton.icon(
                    key: const Key('test-mistake-vibration'),
                    onPressed: _vibrateForMistake,
                    icon: const Icon(Icons.vibration_rounded),
                    label: const Text('تجربة تنبيه الاهتزاز'),
                  ),
                  ListTile(
                    key: const Key('bulk-reset-setting'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.restart_alt_rounded),
                    title: const Text('إعادة تقدم مجموعة صفحات أو أحزاب'),
                    onTap: () {
                      Navigator.pop(modalContext);
                      unawaited(_showBulkReset());
                    },
                  ),
                  ListTile(
                    key: const Key('quran-search-setting'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.search_rounded),
                    title: const Text('البحث عن آية بالكتابة'),
                    onTap: () {
                      Navigator.pop(modalContext);
                      unawaited(_showQuranSearch());
                    },
                  ),
                  ListTile(
                    key: const Key('privacy-policy-setting'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: const Text('سياسة الخصوصية'),
                    subtitle: const Text(
                      'كيفية استخدام الميكروفون وحفظ التقدم والأخطاء',
                    ),
                    onTap: () {
                      Navigator.pop(modalContext);
                      unawaited(
                        Navigator.of(this.context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => const _PrivacyPolicyScreen(),
                          ),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    key: const Key('credits-setting'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.info_outline_rounded),
                    title: const Text('حول ثَبِّتْ والمصادر'),
                    subtitle: const Text(
                      'مصادر النص والخط والنموذج والشكر والتراخيص',
                    ),
                    onTap: () {
                      Navigator.pop(modalContext);
                      unawaited(
                        Navigator.of(this.context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => const _CreditsScreen(),
                          ),
                        ),
                      );
                    },
                  ),
                  if (Theme.of(context).platform == TargetPlatform.android)
                    ListTile(
                      key: const Key('recognition-diagnostics-setting'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.bug_report_outlined),
                      title: const Text('معلومات التشخيص'),
                      subtitle: const Text(
                          'للمساعدة عند تعذّر التسميع أو إغلاق التطبيق'),
                      onTap: () {
                        Navigator.pop(modalContext);
                        unawaited(_showRecognitionDiagnostics());
                      },
                    ),
                  const Divider(),
                  ListTile(
                    key: const Key('reset-current-page-progress'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.restart_alt_rounded),
                    title: const Text('إعادة تقدم الصفحة الحالية'),
                    subtitle: const Text('لا يحذف تقدم بقية السورة'),
                    onTap: _busy
                        ? null
                        : () {
                            Navigator.pop(modalContext);
                            unawaited(_confirmResetCurrentPageRevision());
                          },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.refresh_rounded),
                    title: const Text('إعادة جلسة التسميع دون حذف التقدم'),
                    onTap: _busy
                        ? null
                        : () {
                            Navigator.pop(modalContext);
                            unawaited(_reset());
                          },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  double _mushafFontSize(_RecitationPage page, int pageIndex) {
    // Al-Fatiha and the opening of Al-Baqarah are set large, like a printed
    // mushaf; their layout scales down if a phone is too short.
    if (pageIndex < 2) return 28;
    if (page.words.length > 150) return 15.25;
    if (page.words.length > 135) return 16;
    if (page.words.length > 110) return 16.75;
    if (page.words.length > 85) return 17.5;
    return 18.5;
  }

  double _mushafWordWidth(
    QuranWord word, {
    required bool showAyah,
    required double fontSize,
  }) {
    if (_wordWidthCache.length > 20000) _wordWidthCache.clear();
    return _wordWidthCache['${_script.name}|$fontSize|$showAyah|${word.id}'] ??=
        _measureMushafWord(word, showAyah: showAyah, fontSize: fontSize);
  }

  double _measureMushafWord(
    QuranWord word, {
    required bool showAyah,
    required double fontSize,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: _script.text(word.display),
        style: TextStyle(
          fontFamily: _script.fontFamily,
          fontSize: fontSize * _script.fontScale,
          height: 1.35,
        ),
      ),
      textDirection: TextDirection.rtl,
      textScaler: TextScaler.noScaling,
    )..layout();
    final glyphWidth = painter.width;
    painter.dispose();
    final boundary = word.position == 0
        ? _hizbBoundariesByAyah['${word.surah}:${word.ayah}']
        : null;
    final boundaryWidth = boundary == null ? 0.0 : fontSize * .78 + 2;
    if (!showAyah || word.ayah == null) {
      return glyphWidth + boundaryWidth + 1;
    }
    final markerSize = (fontSize * .92).clamp(18.0, 22.0);
    final markerDiameter = word.ayah! >= 100 ? markerSize + 8 : markerSize;
    // The Eastern rosette is drawn 4 px wider than the Maghribi circle.
    final rosetteExtra = _script == MushafScript.mashriqi ? 4.0 : 0.0;
    return glyphWidth + boundaryWidth + markerDiameter + 4 + rosetteExtra;
  }

  List<_MushafWordLine> _balanceMushafLines(
    List<int> wordIndices,
    List<double> wordWidths,
    int requestedLineCount,
    double availableWidth,
  ) {
    if (wordIndices.isEmpty) return const [];
    final lineCount = math.min(requestedLineCount, wordIndices.length);
    if (lineCount <= 1) {
      return [_MushafWordLine(List.unmodifiable(wordIndices))];
    }

    const minimumGap = 3.0;
    final prefixWidths = List<double>.filled(wordWidths.length + 1, 0);
    for (var index = 0; index < wordWidths.length; index++) {
      prefixWidths[index + 1] = prefixWidths[index] + wordWidths[index];
    }
    final targetWidth =
        (prefixWidths.last + minimumGap * (wordWidths.length - lineCount)) /
            lineCount;
    final scores = List.generate(
      lineCount + 1,
      (_) => List<double>.filled(wordWidths.length + 1, double.infinity),
    );
    final previous = List.generate(
      lineCount + 1,
      (_) => List<int>.filled(wordWidths.length + 1, -1),
    );
    scores[0][0] = 0;

    for (var usedLines = 1; usedLines <= lineCount; usedLines++) {
      final maximumEnd = wordWidths.length - (lineCount - usedLines);
      for (var end = usedLines; end <= maximumEnd; end++) {
        final minimumStart = usedLines - 1;
        for (var start = minimumStart; start < end; start++) {
          final priorScore = scores[usedLines - 1][start];
          if (!priorScore.isFinite) continue;
          final wordCount = end - start;
          final width = prefixWidths[end] -
              prefixWidths[start] +
              minimumGap * math.max(0, wordCount - 1);
          final deviation = width - targetWidth;
          final overflow = math.max(0.0, width - availableWidth);
          final score =
              priorScore + deviation * deviation + overflow * overflow * 80;
          if (score < scores[usedLines][end]) {
            scores[usedLines][end] = score;
            previous[usedLines][end] = start;
          }
        }
      }
    }

    final reversed = <_MushafWordLine>[];
    var end = wordWidths.length;
    for (var usedLines = lineCount; usedLines > 0; usedLines--) {
      final start = previous[usedLines][end];
      if (start < 0) break;
      reversed.add(
        _MushafWordLine(
          List<int>.unmodifiable(wordIndices.sublist(start, end)),
        ),
      );
      end = start;
    }
    if (reversed.length != lineCount || end != 0) {
      return [_MushafWordLine(List.unmodifiable(wordIndices))];
    }
    return List.unmodifiable(reversed.reversed);
  }

  List<_MushafSectionLayout> _fixedMushafLayout(
    _RecitationPage page, {
    required double fontSize,
    required double availableWidth,
  }) {
    final cacheKey = '${_script.name}:${page.label}:$fontSize:$availableWidth';
    final cached = _layoutCache[cacheKey];
    if (cached != null) return cached;
    const physicalLineCount = 15;
    final reservedHeadingLines = page.sections.fold<int>(0, (total, section) {
      if (section.ayahs.first.number != 1) return total;
      return total + 1 + (section.surah.hasBasmala ? 1 : 0);
    });
    final wordLineBudget = math.max(
      page.sections.length,
      physicalLineCount - reservedHeadingLines,
    );
    final sectionWidths = <List<double>>[];
    final sectionTotals = <double>[];
    for (final section in page.sections) {
      final widths = <double>[];
      for (var localIndex = 0;
          localIndex < section.words.length;
          localIndex++) {
        final index = section.wordOffset + localIndex;
        final word = page.words[index];
        final showAyah = index == page.words.length - 1 ||
            word.surah != page.words[index + 1].surah ||
            word.ayah != page.words[index + 1].ayah;
        widths.add(
          _mushafWordWidth(
            word,
            showAyah: showAyah,
            fontSize: fontSize,
          ),
        );
      }
      sectionWidths.add(widths);
      sectionTotals.add(widths.fold<double>(0, (sum, width) => sum + width));
    }

    final allocations = List<int>.filled(page.sections.length, 1);
    var allocated = allocations.length;
    while (allocated < wordLineBudget) {
      var bestSection = -1;
      var greatestCurrentLoad = -1.0;
      for (var index = 0; index < page.sections.length; index++) {
        if (allocations[index] >= page.sections[index].words.length) continue;
        final currentLoad = sectionTotals[index] / allocations[index];
        if (currentLoad > greatestCurrentLoad) {
          greatestCurrentLoad = currentLoad;
          bestSection = index;
        }
      }
      if (bestSection < 0) break;
      allocations[bestSection]++;
      allocated++;
    }

    final result = [
      for (var sectionIndex = 0;
          sectionIndex < page.sections.length;
          sectionIndex++)
        _MushafSectionLayout(
          section: page.sections[sectionIndex],
          lines: _balanceMushafLines(
            [
              for (var localIndex = 0;
                  localIndex < page.sections[sectionIndex].words.length;
                  localIndex++)
                page.sections[sectionIndex].wordOffset + localIndex,
            ],
            sectionWidths[sectionIndex],
            allocations[sectionIndex],
            availableWidth,
          ),
        ),
    ];
    if (_layoutCache.length >= 16) {
      _layoutCache.remove(_layoutCache.keys.first);
    }
    return _layoutCache[cacheKey] = result;
  }

  bool _endsAyah(_RecitationPage page, int index) {
    final word = page.words[index];
    return index == page.words.length - 1 ||
        word.surah != page.words[index + 1].surah ||
        word.ayah != page.words[index + 1].ayah;
  }

  /// Balanced, justified lines for the two opening pages.
  List<_MushafSectionLayout> _openingMushafLayout(
    _RecitationPage page, {
    required double fontSize,
    required double availableWidth,
  }) {
    final cacheKey =
        'opening:${_script.name}:${page.label}:$fontSize:$availableWidth';
    final cached = _layoutCache[cacheKey];
    if (cached != null) return cached;
    final result = <_MushafSectionLayout>[];
    for (final section in page.sections) {
      final indices = [
        for (var local = 0; local < section.words.length; local++)
          section.wordOffset + local,
      ];
      final widths = [
        for (final index in indices)
          _mushafWordWidth(
            page.words[index],
            showAyah: _endsAyah(page, index),
            fontSize: fontSize,
          ),
      ];
      final total = widths.fold<double>(0, (sum, width) => sum + width) +
          3.0 * math.max(0, widths.length - 1);
      final lineCount = math.max(1, (total / (availableWidth * .9)).ceil());
      result.add(_MushafSectionLayout(
        section: section,
        lines: _balanceMushafLines(indices, widths, lineCount, availableWidth),
      ));
    }
    if (_layoutCache.length >= 16) {
      _layoutCache.remove(_layoutCache.keys.first);
    }
    return _layoutCache[cacheKey] = List.unmodifiable(result);
  }

  Widget _buildMushafPage(
    BuildContext context,
    _RecitationPage page,
    int pageIndex, {
    Set<String>? listeningAyahs,
  }) {
    final isPlayback = listeningAyahs != null;
    final comfortableReading = _comfortableReading && !isPlayback;
    final isActive = !isPlayback && pageIndex == _selectedPageIndex;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final usesOpeningPageLayout = pageIndex < 2 || comfortableReading;
    final isOpeningPage = pageIndex < 2 && !comfortableReading;
    final fontSize = comfortableReading
        ? 24 * _readerScale
        : _mushafFontSize(page, pageIndex);
    final pageColor =
        isDark ? const Color(0xFF101412) : const Color(0xFFFFFEFA);
    final textColor =
        isDark ? const Color(0xFFF2F0E8) : const Color(0xFF151515);
    final mutedColor =
        isDark ? const Color(0xFFAAB4AF) : const Color(0xFF69756F);
    final dividerColor =
        isDark ? const Color(0xFF313834) : const Color(0xFFE3DAC9);
    final surahNames = page.sections
        .map((section) => section.surah.nameArabic)
        .toSet()
        .join(' • ');

    final layout = LayoutBuilder(
      builder: (context, constraints) {
        const horizontalPagePadding = 16.0;
        const pagePadding = EdgeInsets.fromLTRB(
          horizontalPagePadding,
          10,
          horizontalPagePadding,
          8,
        );
        final contentWidth =
            math.max(1.0, constraints.maxWidth - horizontalPagePadding * 2);
        final contentHeight = math.max(
          1.0,
          constraints.maxHeight - pagePadding.vertical,
        );

        Widget wordWidget(int index) {
          final word = page.words[index];
          final showAyah = index == page.words.length - 1 ||
              word.surah != page.words[index + 1].surah ||
              word.ayah != page.words[index + 1].ayah;
          final targetWord =
              isActive && _words.isNotEmpty && _current < _words.length
                  ? _words[_current]
                  : null;
          final manuallyRevealed = isActive &&
              ((_revealTargetWord && index == _current) ||
                  (_revealTargetAyah &&
                      targetWord != null &&
                      word.surah == targetWord.surah &&
                      word.ayah == targetWord.ayah));
          final promptOrdinal = _challenge?.promptOrdinal(pageIndex, index);
          final hizbBoundary = word.position == 0
              ? _hizbBoundariesByAyah['${word.surah}:${word.ayah}']
              : null;
          return GestureDetector(
            key: Key('open-ayah-${word.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: isPlayback ? null : () => _showAyahDetails(word),
            child: _WordChip(
              word: word,
              script: _script,
              active: isActive && index == _current,
              passed: isActive && _acceptedWordIndices.contains(index),
              error: isActive && _errorWordIndices.contains(index),
              hidden: !isPlayback &&
                  _hideVerses &&
                  promptOrdinal == null &&
                  (!isActive ||
                      (!_acceptedWordIndices.contains(index) &&
                          !manuallyRevealed)),
              showAyah: showAyah,
              fontSize: fontSize,
              challengePromptOrdinal: promptOrdinal,
              hizbBoundary: hizbBoundary,
              listening:
                  listeningAyahs?.contains('${word.surah}:${word.ayah}') ??
                      false,
            ),
          );
        }

        Widget surahHeading(_RecitationPageSection section) =>
            _script == MushafScript.mashriqi
                ? _EasternSurahBanner(
                    name: section.surah.nameArabic,
                    order: _script.number(section.surah.number),
                    ayahCount: _script.number(section.surah.ayahCount),
                    isDark: isDark,
                  )
                : Row(
                    children: [
                      Expanded(child: Divider(color: dividerColor)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'سُورَةُ ${section.surah.nameArabic}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'KFGQPCWarsh',
                            color: textColor,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Expanded(child: Divider(color: dividerColor)),
                    ],
                  );

        Widget basmala(_RecitationPageSection section) => Text(
              _script.text(
                  _quran!.basmalaWords.map((word) => word.display).join(' ')),
              key: Key('basmala-${page.label}-${section.surah.number}'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: _script.fontFamily,
                color: textColor,
                fontSize: fontSize * _script.fontScale,
                height: _script == MushafScript.mashriqi ? 1.5 : 1.2,
                backgroundColor:
                    listeningAyahs?.contains('${section.surah.number}:0') ==
                            true
                        ? (isDark
                            ? const Color(0xFF66511B)
                            : const Color(0xFFF8E6AB))
                        : null,
              ),
            );

        final fixedLayouts = usesOpeningPageLayout
            ? const <_MushafSectionLayout>[]
            : _fixedMushafLayout(
                page,
                fontSize: fontSize,
                availableWidth: contentWidth,
              );
        if (isActive && !comfortableReading) {
          _warmNeighbourLayouts(pageIndex, contentWidth);
        }

        // Each line gets its own layer: a highlight during recitation then
        // repaints one line instead of the whole page.
        Widget mushafLine(
          _RecitationPageSection section,
          int lineIndex,
          _MushafWordLine line,
        ) =>
            RepaintBoundary(
              child: SizedBox(
                width: contentWidth,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: contentWidth),
                    child: Row(
                      key: Key(
                        'mushaf-line-${page.label}-${section.surah.number}-$lineIndex',
                      ),
                      textDirection: TextDirection.rtl,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final index in line.wordIndices) wordWidget(index),
                      ],
                    ),
                  ),
                ),
              ),
            );

        final fixedLines = <Widget>[];
        for (final layout in fixedLayouts) {
          final section = layout.section;
          if (section.ayahs.first.number == 1) {
            fixedLines.add(surahHeading(section));
            if (section.surah.hasBasmala) fixedLines.add(basmala(section));
          }
          for (var lineIndex = 0;
              lineIndex < layout.lines.length;
              lineIndex++) {
            fixedLines
                .add(mushafLine(section, lineIndex, layout.lines[lineIndex]));
          }
        }

        final openingSections = <Widget>[];
        if (isOpeningPage) {
          // Generous spacing as in a printed mushaf, so marks never crowd
          // the line above.
          final gap = fontSize * (_script == MushafScript.mashriqi ? .95 : .75);
          for (final layout in _openingMushafLayout(
            page,
            fontSize: fontSize,
            availableWidth: contentWidth,
          )) {
            final section = layout.section;
            if (section.ayahs.first.number == 1) {
              openingSections
                ..add(surahHeading(section))
                ..add(SizedBox(height: gap * .9));
              if (section.surah.hasBasmala) {
                openingSections
                  ..add(basmala(section))
                  ..add(SizedBox(height: gap));
              }
            }
            for (var lineIndex = 0;
                lineIndex < layout.lines.length;
                lineIndex++) {
              if (lineIndex > 0) openingSections.add(SizedBox(height: gap));
              openingSections
                  .add(mushafLine(section, lineIndex, layout.lines[lineIndex]));
            }
          }
        } else if (usesOpeningPageLayout) {
          for (final section in page.sections) {
            if (section.ayahs.first.number == 1) {
              openingSections.add(surahHeading(section));
              if (section.surah.hasBasmala) {
                openingSections.add(basmala(section));
              }
            }
            openingSections.add(
              Wrap(
                key: Key(
                  'page-word-wrap-${page.label}-${section.surah.number}',
                ),
                alignment: WrapAlignment.center,
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (var localIndex = 0;
                      localIndex < section.words.length;
                      localIndex++)
                    wordWidget(section.wordOffset + localIndex),
                ],
              ),
            );
          }
        }

        final openingBody = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: openingSections,
        );
        final pageBody = comfortableReading
            ? SingleChildScrollView(
                key: Key('comfortable-page-${page.label}'), child: openingBody)
            : isOpeningPage
                ? Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: contentWidth,
                        child: Column(
                          key: Key('opening-lines-${page.label}'),
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: openingSections,
                        ),
                      ),
                    ),
                  )
                // The lines spread over the page; on a short screen (or with
                // a test's banner and hint buttons) the page scales down
                // instead of overflowing.
                : LayoutBuilder(
                    builder: (context, box) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: contentWidth,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight:
                                box.maxHeight.isFinite ? box.maxHeight : 0,
                          ),
                          child: Column(
                            key: Key('fixed-mushaf-lines-${page.label}'),
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: fixedLines,
                          ),
                        ),
                      ),
                    ),
                  );

        final content = SizedBox(
          width: contentWidth,
          height: contentHeight,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'سورة $surahNames',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: mutedColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      'الجزء ${_script.number(page.juz)}',
                      style: TextStyle(color: mutedColor, fontSize: 10),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Expanded(child: pageBody),
                const SizedBox(height: 4),
                Text(
                  _script.number(int.parse(page.label)),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: mutedColor, fontSize: 10),
                ),
              ],
            ),
          ),
        );

        return Container(
          key: Key('mushaf-page-${page.label}'),
          color: pageColor,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.noScaling,
            ),
            child: Padding(
              key: Key('mushaf-page-padding-${page.label}'),
              padding: pagePadding,
              child: content,
            ),
          ),
        );
      },
    );
    return _script == MushafScript.mashriqi
        ? _EasternPageFrame(
            isDark: isDark,
            pageColor: pageColor,
            child: layout,
          )
        : layout;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surah = _selectedSurah;
    final page = _selectedPage;
    final hizbPosition = _selectedHizbPosition;
    final challenge = _challenge;
    final progress = challenge == null
        ? (_words.isEmpty ? 0.0 : _acceptedWordIndices.length / _words.length)
        : _acceptedChallengeWords(challenge) / challenge.targetWordCount;
    final surface = isDark ? const Color(0xFF171C1A) : const Color(0xFFF8F4EB);
    final pageSurface =
        isDark ? const Color(0xFF101412) : const Color(0xFFFFFEFA);
    final border = isDark ? const Color(0xFF2B332F) : const Color(0xFFE2DBCF);
    final primary = isDark ? const Color(0xFF58D79F) : const Color(0xFF173A32);
    final primaryForeground = isDark ? const Color(0xFF071710) : Colors.white;
    final muted = isDark ? const Color(0xFFAAB4AF) : const Color(0xFF68736D);

    return Scaffold(
      backgroundColor: pageSurface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Container(
                  key: const Key('reader-header'),
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: surface,
                    border: Border(bottom: BorderSide(color: border)),
                  ),
                  child: Row(
                    children: [
                      const Padding(
                        padding: EdgeInsetsDirectional.only(start: 4, end: 2),
                        child: _ThabbitLogo(
                          key: Key('reader-brand-logo'),
                          size: 32,
                        ),
                      ),
                      IconButton(
                        key: const Key('reader-settings'),
                        tooltip: 'إعدادات القراءة',
                        onPressed: _showReaderSettings,
                        icon: const Icon(Icons.settings_outlined),
                        color: muted,
                      ),
                      IconButton(
                        key: const Key('progress-dashboard-button'),
                        tooltip: 'تقدمي',
                        onPressed: _showProgressDashboard,
                        icon: Badge(
                          key: const Key('streak-badge'),
                          isLabelVisible: _unseenStreak != null,
                          backgroundColor: const Color(0xFFE0782E),
                          label: Text('${_unseenStreak ?? ''}'),
                          child: const Icon(Icons.insights_outlined),
                        ),
                        color: muted,
                      ),
                      Expanded(
                        child: TextButton.icon(
                          key: const Key('surah-selector'),
                          onPressed: surah == null ? null : _showSurahPicker,
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                          ),
                          label: Text(
                            surah == null
                                ? 'جارٍ تحميل القرآن…'
                                : 'سورة ${surah.nameArabic}',
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.rtl,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: primary,
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 96,
                        child: TextButton(
                          key: const Key('page-navigation-button'),
                          onPressed: page == null || _navigation == null
                              ? null
                              : _showMushafNavigation,
                          style: TextButton.styleFrom(
                            foregroundColor: muted,
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            minimumSize: const Size(0, 46),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                page == null
                                    ? '—'
                                    : 'صفحة ${_arabicNumberText(page.label)}',
                                key: const Key('page-label'),
                                textAlign: TextAlign.center,
                                textDirection: TextDirection.rtl,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (hizbPosition != null)
                                Text(
                                  'حزب ${_arabicNumber(hizbPosition.hizb)} • ${_hizbPositionShortLabel(hizbPosition.positionInHizb)}',
                                  key: const Key('hizb-position-label'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textDirection: TextDirection.rtl,
                                  style: const TextStyle(fontSize: 7.5),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _pages.isEmpty
                            ? Center(
                                child:
                                    CircularProgressIndicator(color: primary),
                              )
                            : PageView.builder(
                                key: const Key('quran-page-view'),
                                controller: _pageController,
                                reverse: true,
                                itemCount: _pages.length,
                                onPageChanged: (index) {
                                  final pageWasAlreadyApplied =
                                      _alreadyAppliedPageTransitionTarget ==
                                          index;
                                  _alreadyAppliedPageTransitionTarget = null;
                                  final preserveChallenge =
                                      _challengePageTransitionTarget == index;
                                  _challengePageTransitionTarget = null;
                                  if (pageWasAlreadyApplied) return;
                                  unawaited(
                                    _changePage(
                                      index,
                                      preserveChallenge: preserveChallenge,
                                    ),
                                  );
                                },
                                itemBuilder: (context, index) =>
                                    _buildMushafPage(
                                        context, _pages[index], index),
                              ),
                      ),
                      Positioned(
                        top: 18,
                        left: 22,
                        right: 22,
                        child: IgnorePointer(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 380),
                            switchInCurve: Curves.easeOutBack,
                            switchOutCurve: Curves.easeIn,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: ScaleTransition(
                                scale: Tween(begin: .85, end: 1.0)
                                    .animate(animation),
                                child: child,
                              ),
                            ),
                            child: _roundIntro == null
                                ? const SizedBox.shrink()
                                : _MiniRoundIntroCard(
                                    key: ValueKey(_roundIntro!.index),
                                    intro: _roundIntro!,
                                  ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        left: 16,
                        right: 16,
                        child: IgnorePointer(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 250),
                            child: _celebration == null
                                ? const SizedBox.shrink()
                                : _CelebrationBanner(
                                    key: ValueKey(_celebration),
                                    message: _celebration!,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  key: const Key('persistent-bottom-panel'),
                  padding: const EdgeInsets.fromLTRB(10, 5, 10, 9),
                  decoration: BoxDecoration(
                    color: surface,
                    border: Border(top: BorderSide(color: border)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          key: const Key('page-progress'),
                          value: progress,
                          minHeight: 2,
                          backgroundColor:
                              isDark ? const Color(0xFF2B322F) : border,
                          color: primary,
                        ),
                      ),
                      if (challenge != null) ...[
                        const SizedBox(height: 3),
                        Row(
                          key: const Key('active-challenge-banner'),
                          children: [
                            IconButton(
                              key: const Key('cancel-memorization-challenge'),
                              tooltip: 'إنهاء التحدي',
                              onPressed: _cancelMemorizationChallenge,
                              visualDensity: VisualDensity.compact,
                              iconSize: 17,
                              icon: const Icon(Icons.close_rounded),
                            ),
                            if (_miniTest case final run?
                                when challenge.miniRound != null)
                              _MiniRoundDots(
                                total: run.rounds.length,
                                results: run.results,
                                size: 13,
                              ),
                            Expanded(
                              child: Text(
                                _challengeBannerText(challenge),
                                textAlign: TextAlign.center,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  color: primary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 5),
                      ValueListenableBuilder<double>(
                        valueListenable: _microphoneLevel,
                        builder: (context, level, _) => _MicrophoneStatusCard(
                          isListening: _state == SessionState.listening,
                          isRecognizing: _inferenceBusy,
                          level: level,
                          capturedFrames: _capturedFrames,
                          error: _captureError,
                          transcript: _lastTranscript,
                          inferenceTime: _lastInferenceTime,
                          hasRecitationMistake: _errorWordIndices.isNotEmpty,
                        ),
                      ),
                      const SizedBox(height: 5),
                      if (_hideVerses &&
                          challenge?.difficulty !=
                              MemorizationDifficulty.difficult) ...[
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const Key('reveal-target-word'),
                                onPressed: _words.isEmpty || _busy
                                    ? null
                                    : () => setState(() {
                                          _sessionHintsUsed++;
                                          _revealTargetWord = true;
                                          _revealTargetAyah = false;
                                        }),
                                icon: const Icon(Icons.text_fields_rounded),
                                label: const Text('إظهار الكلمة'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: primary,
                                  side: BorderSide(color: border),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ),
                            if (challenge?.difficulty !=
                                MemorizationDifficulty.medium) ...[
                              const SizedBox(width: 7),
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key('reveal-target-ayah'),
                                  onPressed: _words.isEmpty || _busy
                                      ? null
                                      : () => setState(() {
                                            _sessionHintsUsed++;
                                            _revealTargetWord = false;
                                            _revealTargetAyah = true;
                                          }),
                                  icon: const Icon(Icons.menu_book_rounded),
                                  label: const Text('إظهار الآية'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: primary,
                                    side: BorderSide(color: border),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 5),
                      ],
                      Row(
                        children: [
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: IconButton.filledTonal(
                              key: const Key('memorization-challenge-button'),
                              tooltip: 'اختبار الحفظ',
                              onPressed: _words.isEmpty || _busy
                                  ? null
                                  : _startMemorizationChallenge,
                              icon: const Icon(Icons.track_changes_rounded),
                              color: primary,
                            ),
                          ),
                          const SizedBox(width: 7),
                          SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              key: const Key('hide-verses-toggle'),
                              onPressed: _busy
                                  ? null
                                  : () => setState(
                                        () {
                                          _hideVerses = !_hideVerses;
                                          _revealTargetWord = false;
                                          _revealTargetAyah = false;
                                        },
                                      ),
                              icon: Icon(
                                _hideVerses
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
                                size: 19,
                              ),
                              label: Text(
                                _hideVerses ? 'إظهار' : 'إخفاء',
                                textDirection: TextDirection.rtl,
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: primary,
                                side: BorderSide(color: border),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(24),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SizedBox(
                              height: 48,
                              child: FilledButton.icon(
                                key: const Key('session-control'),
                                onPressed: _words.isEmpty || _busy
                                    ? null
                                    : _toggleSession,
                                style: FilledButton.styleFrom(
                                  backgroundColor: primary,
                                  foregroundColor: primaryForeground,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                ),
                                icon: Icon(
                                  _state == SessionState.listening
                                      ? Icons.pause_rounded
                                      : Icons.mic_rounded,
                                ),
                                label: Text(
                                  _state == SessionState.listening
                                      ? 'إيقاف مؤقت'
                                      : _state == SessionState.paused
                                          ? 'متابعة التسميع'
                                          : 'ابدأ التسميع',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _arabicNumber(int value) => _arabicNumberText('$value');

String _hizbPositionLabel(int position) => switch (position) {
      0 => 'بداية الحزب',
      1 => 'الثمن الأول',
      2 => 'الربع',
      3 => 'الثمن الثالث',
      4 => 'النصف',
      5 => 'الثمن الخامس',
      6 => 'ثلاثة أرباع الحزب',
      7 => 'الثمن السابع',
      _ => throw RangeError.range(position, 0, 7),
    };

String _hizbPositionShortLabel(int position) => switch (position) {
      0 => 'البداية',
      1 => 'الثمن',
      2 => 'الربع',
      3 => '3/8',
      4 => 'النصف',
      5 => '5/8',
      6 => '3/4',
      7 => '7/8',
      _ => throw RangeError.range(position, 0, 7),
    };

String _mushafBoundarySemanticLabel(WarshNavigationPosition boundary) => boundary
            .positionInHizb ==
        0
    ? 'بداية الحزب ${_arabicNumber(boundary.hizb)}'
    : '${_hizbPositionLabel(boundary.positionInHizb)} من الحزب ${_arabicNumber(boundary.hizb)}';

String _arabicNumberText(String value) => value;

class _MicrophoneStatusCard extends StatelessWidget {
  const _MicrophoneStatusCard({
    required this.isListening,
    required this.isRecognizing,
    required this.level,
    required this.capturedFrames,
    required this.error,
    required this.transcript,
    required this.inferenceTime,
    required this.hasRecitationMistake,
  });

  final bool isListening;
  final bool isRecognizing;
  final double level;
  final int capturedFrames;
  final String? error;
  final String? transcript;
  final Duration? inferenceTime;
  final bool hasRecitationMistake;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasError = error != null;
    final isMistake = hasRecitationMistake;
    final color = hasError || isMistake
        ? (isDark ? const Color(0xFFFF9388) : const Color(0xFF9B3D35))
        : isListening
            ? (isDark ? const Color(0xFF69DDAA) : const Color(0xFF256A54))
            : (isDark ? const Color(0xFFBCC6C1) : const Color(0xFF6F705D));
    final background = hasError || isMistake
        ? (isDark ? const Color(0xFF402321) : const Color(0xFFFBEAE7))
        : Colors.transparent;
    final recognized = transcript?.trim();
    final message = error ??
        (isMistake
            ? recognized != null && recognized.isNotEmpty
                ? 'خطأ محتمل. أعد الكلمة. سمع النموذج: «$recognized»'
                : 'خطأ محتمل قرب الكلمة المحددة. أعدها بوضوح.'
            : isListening
                ? isRecognizing
                    ? 'جارٍ تحليل التلاوة محليًا…'
                    : recognized != null && recognized.isNotEmpty
                        ? 'سمع النموذج: «$recognized»'
                        : 'الميكروفون يعمل — ابدأ من أي موضع'
                : 'اضغط ابدأ، ثم ابدأ من أي موضع في الصفحة');

    return Container(
      key: const Key('microphone-status-card'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  hasError
                      ? Icons.mic_off_rounded
                      : isMistake
                          ? Icons.error_outline_rounded
                          : isListening
                              ? Icons.graphic_eq_rounded
                              : Icons.mic_none_rounded,
                  size: 18,
                  color: color,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    message,
                    maxLines: hasError || isMistake ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 11, height: 1.25),
                  ),
                ),
                if (isListening) ...[
                  const SizedBox(width: 7),
                  SizedBox(
                    width: 48,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: level.clamp(0.0, 1.0),
                            minHeight: 3,
                            backgroundColor:
                                isDark ? const Color(0xFF303735) : Colors.white,
                            color: color,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          inferenceTime == null
                              ? '${(capturedFrames * 20 / 1000).toStringAsFixed(1)} ث'
                              : '${inferenceTime!.inMilliseconds} ms',
                          style: TextStyle(color: color, fontSize: 8),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RevisionPlanBuilder extends StatefulWidget {
  const _RevisionPlanBuilder({
    this.initialPlan,
    this.initialMiniTest = false,
    this.initialMiniTestSetup,
  });

  final RevisionPlan? initialPlan;
  final bool initialMiniTest;
  final MiniTestSetup? initialMiniTestSetup;

  @override
  State<_RevisionPlanBuilder> createState() => _RevisionPlanBuilderState();
}

class _RevisionPlanBuilderState extends State<_RevisionPlanBuilder> {
  late int _startHizb;
  late int _endHizb;
  late int _dailySessions;
  late MemorizationDifficulty _difficulty;
  late bool _miniTest;
  late int _rounds;
  late bool _speakHasbuk;
  bool? _voiceWorks;
  List<VoiceOption> _voices = const [];
  String? _voiceId;
  static const _voicePreferenceKey = 'mini_test.voice.v1';

  /// The phone's Arabic voices, without those it marks as female.
  Future<void> _loadVoices() async {
    String? saved;
    try {
      saved = await SharedPreferencesAsync().getString(_voicePreferenceKey);
    } catch (_) {}
    final voices = await const VoiceCue().voices();
    if (!mounted) return;
    setState(() {
      _voices = voices.where((voice) => !voice.isFemale).toList();
      _voiceId = _voices.any((voice) => voice.id == saved) ? saved : null;
    });
  }

  Future<void> _chooseVoice(String? voiceId) async {
    setState(() => _voiceId = voiceId);
    try {
      final preferences = SharedPreferencesAsync();
      if (voiceId == null) {
        await preferences.remove(_voicePreferenceKey);
      } else {
        await preferences.setString(_voicePreferenceKey, voiceId);
      }
    } catch (_) {}
    final works =
        await const VoiceCue().speak(VoiceCue.hasbuk, voiceId: voiceId);
    if (mounted) setState(() => _voiceWorks = works);
  }

  @override
  void initState() {
    super.initState();
    final plan = widget.initialPlan;
    _startHizb = plan?.startHizb ?? 1;
    _endHizb = plan?.endHizb ?? 1;
    _dailySessions = plan?.dailySessions ?? 1;
    _difficulty = plan?.difficulty ?? MemorizationDifficulty.medium;
    _miniTest = widget.initialMiniTest;
    unawaited(_loadVoices());
    final mini = widget.initialMiniTestSetup;
    _rounds = mini?.rounds ?? 3;
    _speakHasbuk = mini?.speakHasbuk ?? true;
    if (mini != null && _miniTest) {
      _startHizb = mini.startHizb;
      _endHizb = mini.endHizb;
      _difficulty = mini.difficulty;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: _ThabbitBrandTitle(logoSize: 38, fontSize: 21),
              ),
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                key: const Key('test-kind'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.menu_book_rounded),
                    label: Text('ثمن كامل', key: Key('test-kind-plan')),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.bolt_rounded),
                    label: Text('اختبار قصير', key: Key('test-kind-mini')),
                  ),
                ],
                selected: {_miniTest},
                onSelectionChanged: (selection) =>
                    setState(() => _miniTest = selection.first),
              ),
              const SizedBox(height: 10),
              Text(
                _miniTest ? 'اختبار قصير' : 'خطة المراجعة',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                _miniTest
                    ? 'من 3 إلى 5 جولات. في كل جولة تتلو من حفظك من 3 إلى 7 آيات متتالية من موضع عشوائي، والمواضع تتقدم من أول النطاق إلى آخره. في نهاية كل جولة تسمع «حسبك» وتجمع النقاط.'
                    : 'اختر نطاق الأحزاب. يبدأ أول اختبار من ثمن عشوائي فيه، ثم تتابع الأثمان بالترتيب، وبعد آخرها تعود إلى أوله.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: const Key('revision-start-hizb'),
                      initialValue: _startHizb,
                      decoration: const InputDecoration(
                        labelText: 'من الحزب',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (var hizb = 1; hizb <= 60; hizb++)
                          DropdownMenuItem(
                            value: hizb,
                            child: Text(_arabicNumber(hizb)),
                          ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _startHizb = value;
                          if (_endHizb < value) _endHizb = value;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: KeyedSubtree(
                      key: ValueKey('revision-end-for-$_startHizb'),
                      child: DropdownButtonFormField<int>(
                        key: const Key('revision-end-hizb'),
                        initialValue: _endHizb,
                        decoration: const InputDecoration(
                          labelText: 'إلى الحزب',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (var hizb = _startHizb; hizb <= 60; hizb++)
                            DropdownMenuItem(
                              value: hizb,
                              child: Text(_arabicNumber(hizb)),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _endHizb = value);
                        },
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('مستوى المساعدة',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              Wrap(
                spacing: 7,
                children: [
                  for (final difficulty in MemorizationDifficulty.values)
                    ChoiceChip(
                      key: Key('difficulty-${difficulty.name}'),
                      label: Text(difficulty.arabicLabel),
                      selected: _difficulty == difficulty,
                      onSelected: (_) =>
                          setState(() => _difficulty = difficulty),
                    ),
                ],
              ),
              Text(
                switch (_difficulty) {
                  MemorizationDifficulty.easy =>
                    'يمكن طلب الكلمة التالية أو الآية التالية.',
                  MemorizationDifficulty.medium =>
                    'يمكن طلب الكلمة التالية فقط.',
                  MemorizationDifficulty.difficult =>
                    'دون تلميحات أثناء الاختبار.',
                },
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 14),
              if (_miniTest) ...[
                const Text('عدد الجولات',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 7,
                  children: [
                    for (final count in const [3, 4, 5])
                      ChoiceChip(
                        key: Key('mini-rounds-$count'),
                        label: Text('${_arabicNumber(count)} جولات'),
                        selected: _rounds == count,
                        onSelected: (_) => setState(() => _rounds = count),
                      ),
                  ],
                ),
                SwitchListTile(
                  key: const Key('mini-voice'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('صوت «حسبك» في نهاية الجولة'),
                  subtitle: const Text('بالصوت العربي المدمج في الهاتف'),
                  value: _speakHasbuk,
                  onChanged: (value) => setState(() => _speakHasbuk = value),
                ),
                if (_speakHasbuk)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const Key('mini-voice-test'),
                      onPressed: () async {
                        final works = await const VoiceCue()
                            .speak(VoiceCue.hasbuk, voiceId: _voiceId);
                        if (mounted) setState(() => _voiceWorks = works);
                      },
                      icon: const Icon(Icons.volume_up_rounded),
                      label: const Text('تجربة الصوت'),
                    ),
                  ),
                if (_speakHasbuk && _voices.length > 1) ...[
                  const Text(
                    'الصوت',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      ChoiceChip(
                        key: const Key('voice-auto'),
                        avatar: const Icon(Icons.man_rounded, size: 18),
                        label: const Text('تلقائي (رجل)'),
                        selected: _voiceId == null,
                        onSelected: (_) => unawaited(_chooseVoice(null)),
                      ),
                      for (final (index, voice) in _voices.indexed)
                        ChoiceChip(
                          key: Key('voice-${voice.id}'),
                          avatar: Icon(
                            voice.isMale
                                ? Icons.man_rounded
                                : Icons.record_voice_over_rounded,
                            size: 18,
                          ),
                          label: Text(
                            voice.isMale
                                ? 'رجل ${_arabicNumber(index + 1)}'
                                : 'صوت ${_arabicNumber(index + 1)}',
                          ),
                          selected: _voiceId == voice.id,
                          onSelected: (_) => unawaited(_chooseVoice(voice.id)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'اضغط على صوت لتسمعه، واختر صوت الرجل الذي يعجبك.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                if (_speakHasbuk && _voiceWorks == false)
                  _VoiceMissingNote(
                    onAddVoice: () => unawaited(
                      const VoiceCue().openVoiceSettings(),
                    ),
                  ),
              ] else ...[
                const Text('الهدف اليومي',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 7,
                  children: [
                    for (final count in const [1, 2, 3])
                      ChoiceChip(
                        key: Key('daily-session-$count'),
                        label: Text('${_arabicNumber(count)} اختبار'),
                        selected: _dailySessions == count,
                        onSelected: (_) =>
                            setState(() => _dailySessions = count),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              if (_miniTest)
                FilledButton.icon(
                  key: const Key('start-mini-test'),
                  onPressed: () => Navigator.pop(
                    context,
                    MiniTestSetup(
                      startHizb: _startHizb,
                      endHizb: _endHizb,
                      difficulty: _difficulty,
                      rounds: _rounds,
                      speakHasbuk: _speakHasbuk,
                      voiceId: _voiceId,
                    ),
                  ),
                  icon: const Icon(Icons.bolt_rounded),
                  label: const Text('ابدأ الاختبار القصير'),
                )
              else
                FilledButton.icon(
                  key: const Key('save-revision-plan'),
                  onPressed: () => Navigator.pop(
                    context,
                    RevisionPlan(
                      startHizb: _startHizb,
                      endHizb: _endHizb,
                      difficulty: _difficulty,
                      dailySessions: _dailySessions,
                      createdAt: DateTime.now(),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('حفظ الخطة وبدء الاختبار'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressDashboard extends StatefulWidget {
  const _ProgressDashboard({
    required this.progress,
    required this.quran,
    required this.onResetSurah,
    required this.onClearMistakes,
  });

  final UserProgressSnapshot progress;
  final WarshQuranPack quran;
  final Future<UserProgressSnapshot> Function(int surahNumber) onResetSurah;
  final Future<UserProgressSnapshot> Function() onClearMistakes;

  @override
  State<_ProgressDashboard> createState() => _ProgressDashboardState();
}

class _ProgressDashboardState extends State<_ProgressDashboard> {
  late UserProgressSnapshot _progress = widget.progress;

  UserProgressSnapshot get progress => _progress;
  WarshQuranPack get quran => widget.quran;
  Future<UserProgressSnapshot> Function(int surahNumber) get onResetSurah =>
      widget.onResetSurah;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activity = progress.lastSevenDays();
    final maxActivity = math.max(
      1,
      activity.fold<int>(
          0, (largest, value) => value > largest ? value : largest),
    );
    final minutes = (progress.totalSeconds / 60).round();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: ListView(
          key: const Key('progress-dashboard-list'),
          children: [
            const Center(
              child: _ThabbitBrandTitle(logoSize: 40, fontSize: 22),
            ),
            const SizedBox(height: 8),
            const Text(
              'تقدمي',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'كل البيانات محفوظة على هذا الجهاز فقط.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 14),
            StreakCard(streak: streakSummary(progress)),
            const SizedBox(height: 12),
            DailyChallengesCard(challenges: dailyChallengesFor(progress)),
            const SizedBox(height: 12),
            if (progress.activePlan case final plan?) ...[
              Card(
                key: const Key('active-revision-plan-card'),
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.route_outlined),
                  title: Text(
                    'من الحزب ${_arabicNumber(plan.startHizb)} إلى ${_arabicNumber(plan.endHizb)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'اختبار ثمن • ${plan.difficulty.arabicLabel} • هدف اليوم ${_arabicNumber(progress.completedToday())}/${_arabicNumber(plan.dailySessions)}',
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Card(
              key: const Key('surah-revision-progress-button'),
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: const Text(
                  'تقدم مراجعة السور',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'تابع نسبة ما راجعته في كل سورة • ${_arabicNumber(progress.revisedWordIds.length)}/${_arabicNumber(quran.wordCount)} كلمة',
                ),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => _SurahRevisionProgressPage(
                      quran: quran,
                      progress: progress,
                      onResetSurah: onResetSurah,
                    ),
                  ),
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = (constraints.maxWidth - 10) / 2;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _ProgressMetric(
                      width: width,
                      icon: Icons.local_fire_department_outlined,
                      value: _arabicNumber(progress.streak()),
                      label: 'أيام متتالية',
                    ),
                    _ProgressMetric(
                      width: width,
                      icon: Icons.timer_outlined,
                      value: _arabicNumber(minutes),
                      label: 'دقائق مراجعة',
                    ),
                    _ProgressMetric(
                      width: width,
                      icon: Icons.text_fields_rounded,
                      value: _arabicNumber(progress.totalAcceptedWords),
                      label: 'كلمات تمت متابعتها',
                    ),
                    _ProgressMetric(
                      width: width,
                      icon: Icons.workspace_premium_outlined,
                      value: _arabicNumber(progress.completedChallenges),
                      label: 'اختبارات مكتملة',
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            Text(
              'نشاط آخر 7 أيام',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              key: const Key('weekly-progress-chart'),
              height: 82,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var index = 0; index < activity.length; index++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              activity[index] == 0
                                  ? ''
                                  : _arabicNumber(activity[index]),
                              style: const TextStyle(fontSize: 8),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              height: math
                                  .max(
                                    4.0,
                                    50.0 * activity[index] / maxActivity,
                                  )
                                  .toDouble(),
                              decoration: BoxDecoration(
                                color: activity[index] == 0
                                    ? theme.colorScheme.surfaceContainerHighest
                                    : theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              index == 6 ? 'اليوم' : '${index - 6}',
                              style: const TextStyle(fontSize: 8),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              key: const Key('mistakes-log-button'),
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: const Text(
                  'سجل أخطاء التسميع',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: progress.mistakes.isEmpty
                    ? const Text('لا توجد أخطاء مؤكدة محفوظة بعد')
                    : Text(
                        '${_arabicNumber(progress.totalMistakeOccurrences)} خطأ في ${_arabicNumber(progress.mistakes.length)} موضع',
                      ),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () async {
                  final updated = await Navigator.of(context).push(
                    MaterialPageRoute<UserProgressSnapshot>(
                      builder: (context) => _MistakeHistoryPage(
                        quran: quran,
                        mistakes: progress.mistakes,
                        onClearMistakes: widget.onClearMistakes,
                      ),
                    ),
                  );
                  if (updated != null && mounted) {
                    setState(() => _progress = updated);
                  }
                },
              ),
            ),
            Text(
              'آخر الجلسات',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            if (progress.sessions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  'ابدأ القراءة أو اختبار الحفظ لتظهر إحصاءاتك هنا.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              ListView.separated(
                key: const Key('recent-progress-sessions'),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: math.min(20, progress.sessions.length),
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final session = progress.sessions[index];
                  final title = session.kind == RevisionSessionKind.memorization
                      ? 'اختبار ${session.difficulty!.arabicLabel} • سورة ${session.surahName}'
                      : 'مراجعة • سورة ${session.surahName}';
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      child: Text(
                        session.kind == RevisionSessionKind.memorization
                            ? '${_arabicNumber(session.score)}٪'
                            : _arabicNumber(session.acceptedWords),
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                    title: Text(title),
                    subtitle: Text(
                      'صفحة ${_arabicNumber(session.pageNumber)} • ${_arabicNumber((session.durationSeconds / 60).ceil())} د • ${_arabicNumber(session.mistakeCount)} إعادة',
                      style: const TextStyle(fontSize: 10),
                    ),
                    trailing: session.completed
                        ? Icon(
                            Icons.check_circle_rounded,
                            color: theme.colorScheme.primary,
                          )
                        : const Icon(Icons.pause_circle_outline_rounded),
                  );
                },
              ),
            const SizedBox(height: 4),
            Text(
              'النتائج مؤشرات للمراجعة مبنية على مطابقة النص، وليست حكماً على التجويد.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 9,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MistakeHistoryPage extends StatelessWidget {
  const _MistakeHistoryPage({
    required this.quran,
    required this.mistakes,
    required this.onClearMistakes,
  });

  final WarshQuranPack quran;
  final List<RecitationMistakeRecord> mistakes;
  final Future<UserProgressSnapshot> Function() onClearMistakes;

  Future<void> _confirmClear(BuildContext context) async {
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مسح سجل الأخطاء؟'),
        content: const Text(
          'سيُحذف سجل الأخطاء فقط. لن يتأثر تقدم المراجعة أو سجل الجلسات.',
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const Key('confirm-reset-mistakes'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (shouldClear != true || !context.mounted) return;
    final updated = await onClearMistakes();
    if (context.mounted) Navigator.pop(context, updated);
  }

  String _surahName(int surahNumber) {
    if (surahNumber < 1 || surahNumber > quran.surahs.length) {
      return _arabicNumber(surahNumber);
    }
    return quran.surahs[surahNumber - 1].nameArabic;
  }

  String _dateLabel(DateTime timestamp) {
    final local = timestamp.toLocal();
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} '
        '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل أخطاء التسميع'),
          actions: [
            if (mistakes.isNotEmpty)
              IconButton(
                key: const Key('reset-mistakes-button'),
                tooltip: 'مسح سجل الأخطاء',
                onPressed: () => _confirmClear(context),
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
          ],
        ),
        body: mistakes.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'لا توجد أخطاء مؤكدة محفوظة بعد.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView.separated(
                key: const Key('mistakes-history-list'),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
                itemCount: mistakes.length + 1,
                separatorBuilder: (_, index) =>
                    index == 0 ? const SizedBox(height: 8) : const Divider(),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Text(
                      'تُحفظ محلياً مواضع عدم تطابق النص بعد تأكيدها. هذه النتائج أداة للمراجعة وليست حكماً على التجويد.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    );
                  }
                  final mistake = mistakes[index - 1];
                  return ListTile(
                    key: Key('mistake-${mistake.wordId}'),
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      child: Text(_arabicNumber(mistake.count)),
                    ),
                    title: Text(
                      MushafScriptSetting.current.text(mistake.wordDisplay),
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: MushafScriptSetting.current.fontFamily,
                        fontSize: 23 * MushafScriptSetting.current.fontScale,
                      ),
                    ),
                    subtitle: Text(
                      'سورة ${_surahName(mistake.surahNumber)} • الآية ${_arabicNumber(mistake.ayahNumber)} • الصفحة ${_arabicNumber(mistake.pageNumber)}\n'
                      'آخر مرة: ${_dateLabel(mistake.lastOccurredAt)}',
                    ),
                    trailing: Text(
                      '${_arabicNumber(mistake.count)}×',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _SurahRevisionProgressPage extends StatefulWidget {
  const _SurahRevisionProgressPage({
    required this.quran,
    required this.progress,
    required this.onResetSurah,
  });

  final WarshQuranPack quran;
  final UserProgressSnapshot progress;
  final Future<UserProgressSnapshot> Function(int surahNumber) onResetSurah;

  @override
  State<_SurahRevisionProgressPage> createState() =>
      _SurahRevisionProgressPageState();
}

class _SurahRevisionProgressPageState
    extends State<_SurahRevisionProgressPage> {
  late UserProgressSnapshot _progress = widget.progress;

  int _revisedWords(QuranSurah surah) => surah.ayahs
      .expand((ayah) => ayah.words)
      .where((word) => _progress.revisedWordIds.contains(word.id))
      .length;

  Future<void> _confirmReset(QuranSurah surah) async {
    final shouldReset = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('إعادة تقدم سورة ${surah.nameArabic}؟'),
        content: const Text(
          'سيُمسح تقدم كلمات هذه السورة فقط. لن يُحذف سجل جلسات المراجعة.',
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: Key('confirm-reset-surah-${surah.number}'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('إعادة'),
          ),
        ],
      ),
    );
    if (shouldReset != true) return;
    final updated = await widget.onResetSurah(surah.number);
    if (mounted) setState(() => _progress = updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ThabbitLogo(size: 30),
              SizedBox(width: 8),
              Text('تقدم مراجعة السور'),
            ],
          ),
        ),
        body: ListView.separated(
          key: const Key('surah-revision-progress-list'),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          itemCount: widget.quran.surahs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (context, index) {
            final surah = widget.quran.surahs[index];
            final totalWords = surah.ayahs.fold<int>(
              0,
              (total, ayah) => total + ayah.words.length,
            );
            final revisedWords = _revisedWords(surah);
            final completion =
                totalWords == 0 ? 0.0 : revisedWords / totalWords;
            final percentage = (completion * 100).round();
            return Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 8, 9),
                child: Column(
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 17,
                          backgroundColor: theme.colorScheme.secondaryContainer,
                          child: Text(
                            _arabicNumber(surah.number),
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'سورة ${surah.nameArabic}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                revisedWords == 0
                                    ? 'لم تبدأ مراجعتها بعد'
                                    : 'تمت مراجعة ${_arabicNumber(percentage)}٪ • ${_arabicNumber(revisedWords)}/${_arabicNumber(totalWords)} كلمة',
                                key: Key(
                                  'surah-revision-label-${surah.number}',
                                ),
                                style: TextStyle(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: Key('reset-surah-progress-${surah.number}'),
                          tooltip: 'إعادة تقدم السورة',
                          onPressed: revisedWords == 0
                              ? null
                              : () => _confirmReset(surah),
                          icon: const Icon(Icons.restart_alt_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        key: Key(
                          'surah-revision-progress-${surah.number}',
                        ),
                        value: completion,
                        minHeight: 5,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ProgressMetric extends StatelessWidget {
  const _ProgressMetric({
    required this.width,
    required this.icon,
    required this.value,
    required this.label,
  });

  final double width;
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: width,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(label, style: const TextStyle(fontSize: 9)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WordChip extends StatelessWidget {
  const _WordChip({
    required this.word,
    this.script = MushafScript.maghribi,
    required this.active,
    required this.passed,
    required this.error,
    required this.hidden,
    required this.showAyah,
    this.fontSize = 25,
    this.challengePromptOrdinal,
    this.hizbBoundary,
    this.listening = false,
  });

  final QuranWord word;
  final MushafScript script;
  final bool active;
  final bool passed;
  final bool error;
  final bool hidden;
  final bool showAyah;
  final double fontSize;
  final int? challengePromptOrdinal;
  final WarshNavigationPosition? hizbBoundary;
  final bool listening;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final markerSize = (fontSize * .92).clamp(18.0, 22.0);
    final markerDiameter =
        (word.ayah ?? 0) >= 100 ? markerSize + 8 : markerSize;
    return AnimatedContainer(
      key: Key(
        listening
            ? 'listening-word-${word.id}'
            : challengePromptOrdinal == null
                ? '${error ? 'error' : hidden ? 'hidden' : 'visible'}-word-${word.id}'
                : 'challenge-prompt-$challengePromptOrdinal',
      ),
      duration: Duration.zero,
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: .5),
      decoration: BoxDecoration(
        color: listening
            ? (isDark ? const Color(0xFF66511B) : const Color(0xFFF8E6AB))
            : error
                ? (isDark ? const Color(0xFF4A2422) : const Color(0xFFF8DCD8))
                : hidden
                    ? Colors.transparent
                    : active && !passed
                        ? (isDark
                            ? const Color(0xFF66511B)
                            : const Color(0xFFE9C979))
                        : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: error
            ? Border.all(
                color:
                    isDark ? const Color(0xFFFF9388) : const Color(0xFFB34B42),
                width: 1.2,
              )
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hizbBoundary case final boundary?) ...[
            Semantics(
              label: _mushafBoundarySemanticLabel(boundary),
              child: Text(
                '۞',
                key: Key('mushaf-boundary-${boundary.id}'),
                style: TextStyle(
                  fontFamily: script.fontFamily,
                  color: isDark
                      ? const Color(0xFFD6C68F)
                      : const Color(0xFF876D2D),
                  fontSize: fontSize * .72,
                  height: 1,
                ),
              ),
            ),
            const SizedBox(width: 2),
          ],
          ExcludeSemantics(
            excluding: hidden,
            child: Text(
              script.text(word.display),
              style: TextStyle(
                fontFamily: script.fontFamily,
                fontSize: fontSize * script.fontScale,
                height: script.lineHeight,
                fontWeight: FontWeight.w400,
                color: hidden
                    ? Colors.transparent
                    : error
                        ? (isDark
                            ? const Color(0xFFFF9388)
                            : const Color(0xFF9B3D35))
                        : (isDark
                            ? const Color(0xFFF2F0E8)
                            : const Color(0xFF151515)),
              ),
            ),
          ),
          if (showAyah &&
              word.ayah != null &&
              script == MushafScript.mashriqi) ...[
            const SizedBox(width: 3),
            _AyahRosette(
              key: Key('ayah-marker-${word.surah}-${word.ayah}'),
              number: script.number(word.ayah!),
              size: markerDiameter + 4,
              isDark: isDark,
            ),
          ] else if (showAyah && word.ayah != null) ...[
            const SizedBox(width: 3),
            Container(
              key: Key('ayah-marker-${word.surah}-${word.ayah}'),
              width: markerDiameter,
              height: markerDiameter,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? const Color(0xFFBDA76A)
                      : const Color(0xFFB7984D),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _arabicNumber(word.ayah!),
                    maxLines: 1,
                    style: TextStyle(
                      color: isDark
                          ? const Color(0xFFD6C68F)
                          : const Color(0xFF876D2D),
                      fontSize: 9,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A short encouraging line shown over the page after a session.
class _CelebrationBanner extends StatelessWidget {
  const _CelebrationBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        key: const Key('celebration-banner'),
        elevation: 4,
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.celebration_rounded, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _easternGold = Color(0xFFB08A3E);
const _easternGoldDark = Color(0xFFCDAE6A);
const _easternGreen = Color(0xFF1F5A47);

/// Double gilded border of an Eastern printed mushaf page.
class _EasternPageFrame extends StatelessWidget {
  const _EasternPageFrame({
    required this.isDark,
    required this.pageColor,
    required this.child,
  });

  final bool isDark;
  final Color pageColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gold = isDark ? _easternGoldDark : _easternGold;
    return ColoredBox(
      key: const Key('eastern-page-frame'),
      color: pageColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
        child: CustomPaint(
          foregroundPainter: _PageFramePainter(gold),
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _PageFramePainter extends CustomPainter {
  const _PageFramePainter(this.gold);

  final Color gold;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    final inner = Paint()
      ..color = gold.withValues(alpha: .7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8;
    final rect = Offset.zero & size;
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(1.2), const Radius.circular(5)),
        outer);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(4.5), const Radius.circular(3)),
        inner);
    final fill = Paint()..color = gold;
    for (final corner in [
      rect.topLeft + const Offset(4.5, 4.5),
      rect.topRight + const Offset(-4.5, 4.5),
      rect.bottomLeft + const Offset(4.5, -4.5),
      rect.bottomRight + const Offset(-4.5, -4.5),
    ]) {
      canvas.drawPath(_star(corner, 4.2, 2), fill);
    }
  }

  @override
  bool shouldRepaint(_PageFramePainter oldDelegate) => oldDelegate.gold != gold;
}

/// An eight-pointed star (two overlapping squares), the classic ayah rosette.
Path _star(Offset center, double outerRadius, double innerRadius) {
  final path = Path();
  for (var point = 0; point < 16; point++) {
    final radius = point.isEven ? outerRadius : innerRadius;
    final angle = -math.pi / 2 + point * math.pi / 8;
    final offset =
        center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
    point == 0
        ? path.moveTo(offset.dx, offset.dy)
        : path.lineTo(offset.dx, offset.dy);
  }
  return path..close();
}

/// End-of-ayah ornament with Arabic-Indic numerals, as in Eastern mushafs.
class _AyahRosette extends StatelessWidget {
  const _AyahRosette({
    super.key,
    required this.number,
    required this.size,
    required this.isDark,
  });

  final String number;
  final double size;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final gold = isDark ? _easternGoldDark : _easternGold;
    return Semantics(
      label: number,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RosettePainter(
            gold,
            number: number,
            ink: isDark ? const Color(0xFFE6D29C) : _easternGreen,
          ),
        ),
      ),
    );
  }
}

class _RosettePainter extends CustomPainter {
  const _RosettePainter(this.gold, {this.number, this.ink});

  final Color gold;
  final String? number;
  final Color? ink;

  /// Amiri's Arabic-Indic digits are drawn with their ink centred 0.228 em
  /// above the baseline (measured from the font), far from the middle of
  /// its tall line box. Centring that ink, not the line box, puts every
  /// number in the middle of the rosette.
  static const _digitInkAboveBaseline = .228;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawPath(
      _star(center, radius, radius * .8),
      Paint()
        ..color = gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.drawCircle(
      center,
      radius * .62,
      Paint()
        ..color = gold.withValues(alpha: .85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8,
    );
    final text = number;
    if (text == null || text.isEmpty) return;
    final fontSize = radius * (text.length >= 3 ? .78 : .92);
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'AmiriQuran',
          color: ink,
          fontSize: fontSize,
        ),
      ),
      textDirection: TextDirection.rtl,
      maxLines: 1,
    )..layout();
    final baseline =
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    painter.paint(
      canvas,
      Offset(
        center.dx - painter.width / 2,
        center.dy - baseline + _digitInkAboveBaseline * fontSize,
      ),
    );
    painter.dispose();
  }

  @override
  bool shouldRepaint(_RosettePainter oldDelegate) =>
      oldDelegate.gold != gold ||
      oldDelegate.number != number ||
      oldDelegate.ink != ink;
}

/// Ornamented surah title cartouche of an Eastern mushaf: the surah's order
/// on the right, its ayah count on the left.
class _EasternSurahBanner extends StatelessWidget {
  const _EasternSurahBanner({
    required this.name,
    required this.order,
    required this.ayahCount,
    required this.isDark,
  });

  final String name;
  final String order;
  final String ayahCount;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final gold = isDark ? _easternGoldDark : _easternGold;
    final ink = isDark ? const Color(0xFFF2F0E8) : _easternGreen;
    Widget medallion(String label, String value) => Container(
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: gold.withValues(alpha: isDark ? .22 : .16),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: gold, width: .9),
          ),
          child: Text(
            '$label $value',
            textAlign: TextAlign.center,
            // The platform font keeps this small label vertically centred.
            style: TextStyle(
              color: ink,
              fontSize: 10,
              height: 1,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
    return Container(
      key: Key('eastern-surah-banner-$name'),
      height: 32,
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: gold.withValues(alpha: isDark ? .16 : .12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: gold, width: 1.2),
      ),
      child: Row(
        children: [
          medallion('ترتيبها', order),
          Expanded(
            child: Text(
              'سُورَةُ $name',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'AmiriQuran',
                color: ink,
                fontSize: 15,
                height: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          medallion('آياتها', ayahCount),
        ],
      ),
    );
  }
}

/// Rounds of a mini test: a star for a flawless round, a tick for a
/// finished one, a ring for those still to come.
class _MiniRoundDots extends StatelessWidget {
  const _MiniRoundDots({
    required this.total,
    required this.results,
    this.size = 22,
    this.onDark = false,
  });

  final int total;
  final List<MiniTestRoundResult> results;
  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = onDark ? Colors.white : scheme.primary;
    final todo = onDark ? Colors.white54 : scheme.outline;
    return Row(
      key: const Key('mini-round-dots'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var index = 0; index < total; index++)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: size / 8),
            child: index < results.length
                ? Icon(
                    results[index].flawless
                        ? Icons.star_rounded
                        : Icons.check_circle_rounded,
                    size: size,
                    color: results[index].flawless ? _cardGold : done,
                  )
                : Icon(Icons.circle_outlined, size: size, color: todo),
          ),
      ],
    );
  }
}

/// «آية», «آيتان», «3 آيات»… as Arabic counts them.
String _ayahCountLabel(int count) => switch (count) {
      1 => 'آية واحدة',
      2 => 'آيتان',
      >= 3 && <= 10 => '${_arabicNumber(count)} آيات',
      _ => '${_arabicNumber(count)} آية',
    };

const _cardGold = Color(0xFFE2B85A);
const _cardGreenDeep = Color(0xFF123F33);
const _cardGreen = Color(0xFF2E7D5B);
const _cardOrange = Color(0xFFE0782E);

/// What the round intro card shows.
class _MiniRoundIntro {
  const _MiniRoundIntro({
    required this.index,
    required this.total,
    required this.results,
    required this.surahName,
    required this.round,
  });

  final int index;
  final int total;
  final List<MiniTestRoundResult> results;
  final String surahName;
  final MiniTestRound round;
}

/// The card that rises at the start of a round: where to recite from.
class _MiniRoundIntroCard extends StatelessWidget {
  const _MiniRoundIntroCard({super.key, required this.intro});

  final _MiniRoundIntro intro;

  @override
  Widget build(BuildContext context) {
    final round = intro.round;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: _GameCard(
        key: const Key('mini-round-intro'),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [_cardGreen, _cardGreenDeep],
        ),
        borderColor: _cardGold,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'الجولة ${_arabicNumber(intro.index + 1)} من ${_arabicNumber(intro.total)}',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                _MiniRoundDots(
                  total: intro.total,
                  results: intro.results,
                  size: 15,
                  onDark: true,
                ),
              ],
            ),
            Text(
              'سُورَةُ ${intro.surahName}',
              style: const TextStyle(
                fontFamily: 'AmiriQuran',
                color: Colors.white,
                fontSize: 26,
                height: 1.75,
              ),
            ),
            Text(
              'من الآية ${_arabicNumber(round.firstAyah)} إلى ${_arabicNumber(round.lastAyah)} • ${_ayahCountLabel(round.ayahCount)}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.mic_rounded, color: _cardGold, size: 17),
                SizedBox(width: 5),
                Text(
                  'اقرأ من حفظك حتى تسمع «حسبك»',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A rounded card with a soft shadow.
class _GameCard extends StatelessWidget {
  const _GameCard({
    super.key,
    required this.child,
    this.color,
    this.gradient,
    this.borderColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  });

  final Widget child;
  final Color? color;
  final Gradient? gradient;
  final Color? borderColor;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null
            ? color ?? Theme.of(context).colorScheme.surfaceContainerHigh
            : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(22),
        border: borderColor == null
            ? null
            : Border.all(color: borderColor!, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .14),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// A small card with an icon, a big value and a label.
class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final Widget value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return _GameCard(
      color: Color.alphaBlend(color.withValues(alpha: .13), surface),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 4),
          DefaultTextStyle.merge(
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
            textAlign: TextAlign.center,
            child: value,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

/// Counts up to [value] as the card appears.
class _CountUp extends StatelessWidget {
  const _CountUp(this.value, {this.prefix = '', this.suffix = ''});

  final int value;
  final String prefix;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: 0, end: value),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, shown, _) => Text(
        '$prefix${_arabicNumber(shown)}$suffix',
        textDirection: TextDirection.ltr,
      ),
    );
  }
}

/// Cards that rise into place one after another.
class _StaggeredCards extends StatefulWidget {
  const _StaggeredCards({required this.children});

  final List<Widget> children;

  @override
  State<_StaggeredCards> createState() => _StaggeredCardsState();
}

class _StaggeredCardsState extends State<_StaggeredCards>
    with SingleTickerProviderStateMixin {
  static const _each = 460;
  static const _step = 150;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds: _each + _step * math.max(0, widget.children.length - 1),
    ),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _controller.duration!.inMilliseconds;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < widget.children.length; index++)
          _rise(index, total),
      ],
    );
  }

  Widget _rise(int index, int total) {
    final start = _step * index / total;
    final end = math.min(1.0, start + _each / total);
    final rise = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, end, curve: Curves.easeOutBack),
    );
    final fade = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, end, curve: Curves.easeOut),
    );
    return FadeTransition(
      opacity: fade,
      child: AnimatedBuilder(
        animation: rise,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, 36 * (1 - rise.value)),
          child: Transform.scale(scale: .9 + .1 * rise.value, child: child),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: widget.children[index],
        ),
      ),
    );
  }
}

/// A short burst of falling confetti in the app's colours.
class _Confetti extends StatefulWidget {
  const _Confetti();

  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..forward();
  late final List<_ConfettiPiece> _pieces = () {
    final random = math.Random(7);
    const colors = [
      _cardGold,
      _cardGreen,
      _cardOrange,
      Color(0xFF8FD3B6),
      Color(0xFFF4E6C1),
    ];
    return [
      for (var index = 0; index < 46; index++)
        _ConfettiPiece(
          x: random.nextDouble(),
          delay: random.nextDouble() * .35,
          speed: .75 + random.nextDouble() * .6,
          drift: (random.nextDouble() - .5) * .25,
          size: 5 + random.nextDouble() * 6,
          spin: (random.nextDouble() - .5) * 14,
          color: colors[index % colors.length],
        ),
    ];
  }();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ConfettiPainter(_controller, _pieces),
      ),
    );
  }
}

class _ConfettiPiece {
  const _ConfettiPiece({
    required this.x,
    required this.delay,
    required this.speed,
    required this.drift,
    required this.size,
    required this.spin,
    required this.color,
  });

  final double x;
  final double delay;
  final double speed;
  final double drift;
  final double size;
  final double spin;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.animation, this.pieces) : super(repaint: animation);

  final Animation<double> animation;
  final List<_ConfettiPiece> pieces;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value;
    if (progress <= 0 || progress >= 1) return;
    for (final piece in pieces) {
      final t = ((progress - piece.delay) / (1 - piece.delay)).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final opacity = t > .7 ? (1 - t) / .3 : 1.0;
      final dx =
          (piece.x + piece.drift * math.sin(t * math.pi * 2)) * size.width;
      final dy = (-0.05 + t * piece.speed) * size.height;
      canvas
        ..save()
        ..translate(dx, dy)
        ..rotate(piece.spin * t);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: piece.size,
            height: piece.size * .55,
          ),
          const Radius.circular(1.5),
        ),
        Paint()..color = piece.color.withValues(alpha: opacity),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) => false;
}

/// Shown when the phone cannot speak «حسبك».
class _VoiceMissingNote extends StatelessWidget {
  const _VoiceMissingNote({required this.onAddVoice});

  final VoidCallback onAddVoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _GameCard(
      key: const Key('voice-missing'),
      color: Color.alphaBlend(
        _cardOrange.withValues(alpha: .12),
        scheme.surface,
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Row(
            children: [
              Icon(Icons.volume_off_rounded, color: _cardOrange, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'لم يُنطق «حسبك»: لا يوجد في هاتفك صوت عربي للنطق. '
                  'أضف الصوت العربي من «تحويل النص إلى كلام» ثم جرّب مجدداً.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const Key('add-arabic-voice'),
              onPressed: onAddVoice,
              child: const Text('إضافة صوت عربي'),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniRoundDialog extends StatelessWidget {
  const _MiniRoundDialog({
    required this.run,
    required this.result,
    required this.gained,
    required this.spoken,
    required this.nextLabel,
    required this.onAddVoice,
  });

  final _MiniTestRun run;
  final MiniTestRoundResult result;
  final int gained;
  final Future<bool>? spoken;
  final String? nextLabel;
  final VoidCallback onAddVoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = run.finished;
    return Dialog(
      key: const Key('mini-round-result'),
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Stack(
        children: [
          Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(
              child: _StaggeredCards(
                children: [
                  _GameCard(
                    gradient: const LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [_cardGreen, _cardGreenDeep],
                    ),
                    borderColor: _cardGold,
                    child: Column(
                      children: [
                        const Text(
                          VoiceCue.hasbuk,
                          style: TextStyle(
                            fontFamily: 'AmiriQuran',
                            color: Colors.white,
                            fontSize: 46,
                            height: 1.65,
                          ),
                        ),
                        Text(
                          result.flawless
                              ? 'أحسنت، جولة بلا خطأ'
                              : 'انتهت الجولة ${_arabicNumber(run.results.length)} من ${_arabicNumber(run.rounds.length)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _StatCard(
                            icon: Icons.bolt_rounded,
                            value: _CountUp(gained, prefix: '+'),
                            label: 'نقطة',
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: result.flawless
                              ? const _StatCard(
                                  icon: Icons.verified_rounded,
                                  value: Text('100٪'),
                                  label: 'بلا خطأ',
                                  color: _cardGreen,
                                )
                              : _StatCard(
                                  icon: Icons.replay_rounded,
                                  value: Text(
                                    _arabicNumber(
                                        result.mistakes + result.hints),
                                  ),
                                  label:
                                      '${_arabicNumber(result.mistakes)} إعادة • ${_arabicNumber(result.hints)} تلميح',
                                  color: _cardOrange,
                                ),
                        ),
                        if (run.combo >= 2) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: _StatCard(
                              icon: Icons.local_fire_department_rounded,
                              value: Text('×${_arabicNumber(run.combo)}'),
                              label: 'سلسلة',
                              color: _cardOrange,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _GameCard(
                    child: Column(
                      children: [
                        _MiniRoundDots(
                          total: run.rounds.length,
                          results: run.results,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'المجموع ${_arabicNumber(run.points)} نقطة',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (nextLabel != null)
                          Text(
                            'الجولة التالية: $nextLabel',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (spoken != null)
                    FutureBuilder<bool>(
                      future: spoken,
                      builder: (context, snapshot) => snapshot.data == false
                          ? _VoiceMissingNote(onAddVoice: onAddVoice)
                          : const SizedBox.shrink(),
                    ),
                  Row(
                    children: [
                      if (!last) ...[
                        Expanded(
                          child: OutlinedButton(
                            key: const Key('mini-stop'),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: scheme.surface,
                              minimumSize: const Size.fromHeight(48),
                            ),
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('إنهاء'),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          key: Key(
                              last ? 'mini-show-result' : 'mini-next-round'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: () => Navigator.pop(context, true),
                          icon: Icon(
                            last
                                ? Icons.emoji_events_rounded
                                : Icons.arrow_back_rounded,
                          ),
                          label: Text(last ? 'عرض النتيجة' : 'الجولة التالية'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (result.flawless) const Positioned.fill(child: _Confetti()),
        ],
      ),
    );
  }
}

class _MiniTestResultDialog extends StatelessWidget {
  const _MiniTestResultDialog({
    required this.run,
    required this.before,
    required this.after,
  });

  final _MiniTestRun run;
  final MiniTestStats before;
  final MiniTestStats after;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stars = miniTestStars(run.results);
    final accuracy = miniTestAccuracy(run.results);
    final newBest = before.testsCompleted > 0 && run.points > before.bestScore;
    final rank = after.rank;
    final promoted = !identical(rank, before.rank);
    final next = MiniTestRank.after(rank);
    final flawless = run.results.where((result) => result.flawless).length;
    Widget pair(Widget first, Widget second) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: first),
              const SizedBox(width: 10),
              Expanded(child: second),
            ],
          ),
        );
    return Dialog(
      key: const Key('mini-test-result'),
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Stack(
        children: [
          Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(
              child: _StaggeredCards(
                children: [
                  _GameCard(
                    gradient: const LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [_cardGreen, _cardGreenDeep],
                    ),
                    borderColor: _cardGold,
                    child: Column(
                      children: [
                        Row(
                          key: Key('mini-stars-$stars'),
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var index = 0; index < 3; index++)
                              TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: 1),
                                duration:
                                    Duration(milliseconds: 600 + 280 * index),
                                curve: Curves.elasticOut,
                                builder: (context, value, child) =>
                                    Transform.scale(scale: value, child: child),
                                child: Icon(
                                  Icons.star_rounded,
                                  size: index == 1 ? 58 : 46,
                                  color: index < stars
                                      ? _cardGold
                                      : Colors.white24,
                                ),
                              ),
                          ],
                        ),
                        Text(
                          switch (stars) {
                            3 => 'ممتاز! حفظ متين',
                            2 => 'جيد جداً',
                            _ => 'واصل المراجعة، الحفظ يثبت بالتكرار',
                          },
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        DefaultTextStyle.merge(
                          style: const TextStyle(
                            color: _cardGold,
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                          ),
                          child: _CountUp(run.points, suffix: ' نقطة'),
                        ),
                      ],
                    ),
                  ),
                  pair(
                    _StatCard(
                      icon: Icons.track_changes_rounded,
                      value: Text('${_arabicNumber(accuracy)}٪'),
                      label: 'دقة الحفظ',
                      color: scheme.primary,
                    ),
                    _StatCard(
                      icon: Icons.flag_rounded,
                      value: Text(
                        '${_arabicNumber(run.results.length)}/${_arabicNumber(run.rounds.length)}',
                        textDirection: TextDirection.ltr,
                      ),
                      label: 'جولات',
                      color: _cardGreen,
                    ),
                  ),
                  pair(
                    _StatCard(
                      icon: Icons.local_fire_department_rounded,
                      value: Text('×${_arabicNumber(run.bestCombo)}'),
                      label: 'أطول سلسلة',
                      color: _cardOrange,
                    ),
                    _StatCard(
                      icon: Icons.star_rounded,
                      value: Text(_arabicNumber(flawless)),
                      label: 'جولات بلا خطأ',
                      color: const Color(0xFFB08A3E),
                    ),
                  ),
                  _GameCard(
                    child: Column(
                      children: [
                        if (newBest || promoted)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              alignment: WrapAlignment.center,
                              children: [
                                if (newBest)
                                  const _MiniBadge(
                                    icon: Icons.emoji_events_rounded,
                                    label: 'رقم قياسي جديد',
                                    color: Color(0xFFB08A3E),
                                  ),
                                if (promoted)
                                  _MiniBadge(
                                    icon: Icons.military_tech_rounded,
                                    label: 'ترقية!',
                                    color: scheme.primary,
                                  ),
                              ],
                            ),
                          ),
                        Row(
                          children: [
                            const Icon(
                              Icons.military_tech_rounded,
                              color: Color(0xFFB08A3E),
                              size: 30,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'لقبك: ${rank.title}',
                                key: const Key('mini-rank'),
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              '${_arabicNumber(after.totalPoints)} نقطة',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        if (next != null) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: ((before.totalPoints - rank.minPoints) /
                                        (next.minPoints - rank.minPoints))
                                    .clamp(0.0, 1.0),
                                end: (after.totalPoints - rank.minPoints) /
                                    (next.minPoints - rank.minPoints),
                              ),
                              duration: const Duration(milliseconds: 1100),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) =>
                                  LinearProgressIndicator(
                                value: value,
                                minHeight: 8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_arabicNumber(next.minPoints - after.totalPoints)} نقطة إلى «${next.title}»',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          'هذه نتيجة متابعة للحفظ وليست تقييماً للتجويد أو المخارج.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('mini-again'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: scheme.surface,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: () => Navigator.pop(context, true),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('اختبار جديد'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          key: const Key('mini-done'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('تم'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (stars == 3 || promoted) const Positioned.fill(child: _Confetti()),
        ],
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: .5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
