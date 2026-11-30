import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the Warsh text is written on screen.
///
/// * [maghribi]: the KFGQPC Warsh edition exactly as published, with its
///   Maghribi dotting (ف with a dot below, ق with one dot above) and
///   Maghribi dabt marks, drawn by the KFGQPC Warsh font.
/// * [mashriqi]: the same Warsh text in the Eastern (Mashriqi) style used by
///   Eastern Warsh mushafs: Naskh letterforms with Eastern dotting, ٱ for
///   hamzat al-wasl, the Eastern sukun ۡ, a small zero on silent letters,
///   Eastern open tanwin, and Arabic-Indic numerals. Drawn with Amiri Quran.
///
/// Only the on-screen text changes. Words, ayah boundaries, recognition,
/// progress and audio stay those of the Warsh source.
enum MushafScript { maghribi, mashriqi }

extension MushafScriptStyle on MushafScript {
  String get fontFamily =>
      this == MushafScript.mashriqi ? 'AmiriQuran' : 'KFGQPCWarsh';

  String get arabicLabel => switch (this) {
        MushafScript.maghribi => 'المغربي',
        MushafScript.mashriqi => 'المشرقي',
      };

  String get description => switch (this) {
        MushafScript.maghribi =>
          'رسم مصحف ورش للمجمع كما صدر: الفاء بنقطة تحت والقاف بنقطة فوق.',
        MushafScript.mashriqi =>
          'نفس نص ورش بالضبط المشرقي: خط نسخ، الفاء والقاف بالنقط المشرقية، '
              'وألف الوصل \u0671، والأرقام المشرقية.',
      };

  /// Amiri Quran draws larger glyphs than the KFGQPC Warsh font at the same
  /// point size; this keeps a fixed 15-line page within its width.
  double get fontScale => this == MushafScript.mashriqi ? .9 : 1;

  /// Extra line height Amiri needs for its stacked marks.
  double get lineHeight => this == MushafScript.mashriqi ? 1.45 : 1.08;

  /// Converts Warsh source text (one word or several words) for display.
  String text(String warshDisplay) =>
      this == MushafScript.mashriqi ? easternWarshText(warshDisplay) : warshDisplay;

  /// Ayah and page numbers: Arabic-Indic digits in an Eastern mushaf.
  String number(int value) =>
      this == MushafScript.mashriqi ? arabicIndicDigits('$value') : '$value';
}

/// The reader's chosen script, shared by every screen that shows Quran text.
class MushafScriptSetting {
  MushafScriptSetting._();

  static const preferenceKey = 'reader.mushaf_script.v1';

  /// Eastern script unless the reader picked one in settings.
  static const defaultScript = MushafScript.mashriqi;
  static final ValueNotifier<MushafScript> notifier =
      ValueNotifier(defaultScript);

  static MushafScript get current => notifier.value;

  static Future<void> load([SharedPreferencesAsync? preferences]) async {
    try {
      final stored =
          await (preferences ?? SharedPreferencesAsync()).getString(preferenceKey);
      notifier.value = MushafScript.values.firstWhere(
        (script) => script.name == stored,
        orElse: () => defaultScript,
      );
    } catch (_) {
      notifier.value = defaultScript;
    }
  }

  static Future<void> select(
    MushafScript script, [
    SharedPreferencesAsync? preferences,
  ]) async {
    notifier.value = script;
    try {
      await (preferences ?? SharedPreferencesAsync())
          .setString(preferenceKey, script.name);
    } catch (_) {
      // The choice still applies for this session.
    }
  }
}

/// Adds the Amiri Quran font licence to the app's licence page.
void registerMushafScriptLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['Amiri Quran font (Eastern script)'],
      await rootBundle.loadString('assets/fonts/AmiriQuran-OFL.txt'),
    );
  });
}

String arabicIndicDigits(String value) => value.replaceAllMapped(
      RegExp('[0-9]'),
      (match) => String.fromCharCode(0x0660 + int.parse(match[0]!)),
    );

final Map<String, String> _easternCache = <String, String>{};

/// Converts KFGQPC Warsh text to Eastern (Mashriqi) dabt, word by word.
///
/// The conversion only reshapes how a word is written; it never adds or
/// removes words. Rules come from an inventory of every mark in the KFGQPC
/// Warsh v10 text (see test/mushaf_script_test.dart).
String easternWarshText(String display) => display.contains(' ')
    ? display.split(' ').map(easternWarshText).join(' ')
    : _easternCache.putIfAbsent(display, () => _easternWord(display));

const _marks = '\u064B-\u065F\u0670\u06D6-\u06ED\u08F0-\u08F2';
final _markPattern = RegExp('[$_marks]');
final _yehBarreeWithHamza =
    RegExp('\u06D2([\u064B-\u0653\u0655-\u065F\u0670]*)\u0654');
final _relativePronoun = RegExp(
  r'^(و|ف|ب|ك|وب|فب)?(الذين|الذي|التي)$',
);
// لِلذِينَ: the preposition lam fused with the article.
final _contractedRelativePronoun = RegExp(r'^(و|ف)?لل(ذين|ذي|تي)$');

const _fatha = '\u064E';
const _damma = '\u064F';
const _shadda = '\u0651';
const _sukun = '\u0652';
const _kasra = '\u0650';
const _highMeem = '\u06e2';
const _smallZero = '\u06df';
const _tashilDot = '\u06ec';
const _maghribiWaslMarks = ['\u06EC', '\u06EA', '\u06DF'];
const _proclitics = 'وفبكل';

String _easternWord(String source) {
  var word = source.replaceAll('\u200F', '');
  // Maghribi script writes a final or medial ya without dots; KFGQPC encodes
  // it as yeh barree (and ۓ with a separate hamza above).
  word = word.replaceAllMapped(
    _yehBarreeWithHamza,
    (match) => 'ئ${match[1]}',
  );
  word = word
      .replaceAll('\u06D3', 'ئ')
      .replaceAll('\u06D2', 'ي');
  // KFGQPC's legacy code points for successive (open) tanwin.
  word = word
      .replaceAll('\u0657', '\u08F0')
      .replaceAll('\u065E', '\u08F1')
      .replaceAll('\u0656', '\u08F2');

  final clusters = _clusters(word);
  if (_isMuqattaat(clusters)) {
    // الٓمٓ, كٓهيعٓصٓ, حمٓ…: Eastern mushafs write the disjointed letters
    // bare, with the madda alone. The vowels and shaddas of the Warsh source
    // would collide with the madda in Naskh.
    return clusters.map(_bareMuqattaatLetter).join();
  }
  final skeleton = clusters.map((cluster) => cluster[0]).join();

  for (var index = 0; index < clusters.length; index++) {
    if (_isWaslAlif(clusters, index)) {
      // Eastern dabt writes hamzat al-wasl as ٱ without a vowel.
      clusters[index] = '\u0671';
    }
  }

  // The Maghribi circle on a hamza (أَ۟ذَا for أَءِذَا) or on a waw with
  // sukun (اَوْ۟نَبِّئُكُم) marks an eased hamza. Drawn on a hamza in Naskh
  // it reads as a sukun, so it becomes the tas-hil dot the source uses for
  // its other eased hamzas.
  for (var index = 0; index < clusters.length; index++) {
    final cluster = clusters[index];
    if (!cluster.contains(_smallZero)) continue;
    if ('أإ'.contains(cluster[0]) || cluster.contains(_sukun)) {
      clusters[index] =
          cluster.replaceAll(_sukun, '').replaceAll(_smallZero, _tashilDot);
    }
  }

  // ٱلَّذِينَ / ٱلَّذِي / ٱلَّتِي: the doubled lam carries a shadda in Eastern
  // mushafs; the Warsh source writes a single bare lam.
  final relative = _relativePronoun.firstMatch(skeleton);
  final contracted = _contractedRelativePronoun.firstMatch(skeleton);
  final doubledLam = relative != null
      ? (relative[1]?.length ?? 0) + 1
      : contracted != null
          ? (contracted[1]?.length ?? 0) + 1
          : -1;
  if (doubledLam > 0 &&
      doubledLam < clusters.length &&
      clusters[doubledLam] == 'ل') {
    clusters[doubledLam] = 'ل$_shadda$_fatha';
  }

  // لِلَّهِ: the lam of the divine name keeps its shadda.
  final divineName = skeleton.lastIndexOf('لله');
  if (divineName >= 0 &&
      divineName + 3 == skeleton.length &&
      clusters[divineName + 1] == 'ل') {
    clusters[divineName + 1] = 'ل$_shadda$_fatha';
  }

  for (var index = 0; index < clusters.length; index++) {
    final cluster = clusters[index];
    if (!cluster.contains(_sukun)) continue;
    final base = cluster[0];
    final previous = index > 0 ? clusters[index - 1] : '';
    final silent = base == 'ا' ||
        (base == 'و' && previous.contains(_damma) && cluster.length == 2);
    // A silent letter takes the small zero; a real sukun the Eastern jazma.
    clusters[index] =
        cluster.replaceAll(_sukun, silent ? '\u06DF' : '\u06E1');
  }

  // Eastern dabt places tanwin al-fath on the letter before its alif seat:
  // رَغَداً -> رَغَدًا, هُدىٗ -> هُدٗى.
  for (var index = 1; index < clusters.length; index++) {
    final cluster = clusters[index];
    if (cluster[0] != 'ا' && cluster[0] != 'ى') continue;
    final tanwin = cluster.contains('\u064B')
        ? '\u064B'
        : cluster.contains('\u08F0')
            ? '\u08F0'
            : null;
    if (tanwin == null) continue;
    clusters[index] = cluster.replaceAll(tanwin, '');
    clusters[index - 1] = clusters[index - 1].replaceAll(_fatha, '') + tanwin;
  }

  for (var index = 0; index < clusters.length; index++) {
    final cluster = clusters[index];
    if (!cluster.contains(_highMeem)) continue;
    if (cluster[0] == 'ا' && index > 0) {
      // Iqlab of tanwin al-fath goes on the letter before the alif, like
      // tanwin itself: أَبَداَۢ -> أَبَدَۢا.
      clusters[index] = cluster.replaceAll(_fatha, '').replaceAll(_highMeem, '');
      clusters[index - 1] =
          '${clusters[index - 1].replaceAll(_fatha, '')}$_fatha$_highMeem';
    } else if (cluster.contains(_kasra)) {
      // ...and iqlab of tanwin al-kasr takes the low meem: جَدِيدِۭ.
      clusters[index] = cluster.replaceAll(_highMeem, '\u06ED');
    }
  }

  // A hamza after a ya or waw that has its own sukun or madda sits on a
  // seat of its own: شَيۡـًٔا, خَطِيٓـَٔتِي. On the ya the marks would pile up.
  for (var index = 0; index < clusters.length; index++) {
    final cluster = clusters[index];
    if (!'يىو'.contains(cluster[0])) continue;
    final hamza = cluster.indexOf('\u0654');
    if (hamza <= 1 ||
        !cluster.substring(1, hamza).contains(RegExp('[\u0652\u0653\u06E1]'))) {
      continue;
    }
    clusters[index] = cluster.substring(0, hamza);
    clusters.insert(index + 1, '\u0640${cluster.substring(hamza)}');
    index++;
  }

  return clusters.join();
}

/// Letters that carry a madda in ordinary words. A madda on any other letter
/// only occurs in the disjointed letters that open 29 surahs.
const _maddaSeats = 'اأإآٱوؤيئىء';

bool _isMuqattaat(List<String> clusters) => clusters.any(
      (cluster) =>
          cluster.contains('\u0653') &&
          !_maddaSeats.contains(cluster[0]) &&
          !cluster.contains(RegExp('[\u0670\u06E5\u06E6]')),
    );

String _bareMuqattaatLetter(String cluster) {
  final base = 'أإ'.contains(cluster[0]) ? 'ا' : cluster[0];
  final kept = cluster.substring(1).runes.where((mark) =>
      mark == 0x0653 || mark == 0x06EA || (mark >= 0x06D6 && mark <= 0x06DC));
  return base + String.fromCharCodes(kept);
}

List<String> _clusters(String word) {
  final clusters = <String>[];
  for (final rune in word.runes) {
    final character = String.fromCharCode(rune);
    if (clusters.isNotEmpty && _markPattern.hasMatch(character)) {
      clusters[clusters.length - 1] += character;
    } else {
      clusters.add(character);
    }
  }
  return clusters;
}

/// Whether the alif at [index] is hamzat al-wasl.
///
/// The Warsh source marks most of them with a Maghribi wasl dot (U+06EC,
/// U+06EA or U+06DF on a word-initial alif). After a one-letter prefix
/// (و ف ب ك ل) the alif is often bare; it is wasl when the next letter
/// carries sukun or shadda, is the bare lam of the article, or is the
/// article lam carrying the transferred vowel of Warsh naql (وَالَارْضِ).
bool _isWaslAlif(List<String> clusters, int index) {
  final cluster = clusters[index];
  if (cluster[0] != 'ا') return false;
  final prefixed = index > 0 &&
      index <= 2 &&
      clusters
          .sublist(0, index)
          .every((prefix) => prefix.length > 1 && _proclitics.contains(prefix[0]));
  if (index != 0 && !prefixed) return false;
  final marks = cluster.substring(1);
  if (_maghribiWaslMarks.any(marks.contains)) return true;
  if (marks.isNotEmpty || index + 1 >= clusters.length) return false;
  final next = clusters[index + 1];
  final nextMarks = next.substring(1);
  if (nextMarks.contains(_sukun) || nextMarks.contains(_shadda)) return true;
  if (next[0] != 'ل') return false;
  if (nextMarks.isEmpty) return true;
  return nextMarks == _fatha &&
      index + 2 < clusters.length &&
      clusters[index + 2][0] == 'ا';
}

@visibleForTesting
void clearEasternWarshCache() => _easternCache.clear();
