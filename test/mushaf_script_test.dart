import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/quran/mushaf_script.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_quran.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Shadda and a short vowel may be stored in either order; both render the
/// same. Normalise to shadda-first, as the KFGQPC source stores them.
String _marksOrder(String value) => value.replaceAllMapped(
    RegExp('([\u064E\u064F\u0650])\u0651'), (m) => '\u0651${m[1]}');

String _eastern(String value) => _marksOrder(easternWarshText(value));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Eastern script is the default until the reader picks one', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await MushafScriptSetting.load();
    expect(MushafScriptSetting.current, MushafScript.mashriqi);

    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData(
            {MushafScriptSetting.preferenceKey: 'maghribi'});
    await MushafScriptSetting.load();
    expect(MushafScriptSetting.current, MushafScript.maghribi);
    MushafScriptSetting.notifier.value = MushafScriptSetting.defaultScript;
  });

  test('Maghribi script leaves the KFGQPC text untouched', () {
    expect(MushafScript.maghribi.text('اِ۬لْحَمْدُ'), 'اِ۬لْحَمْدُ');
    expect(MushafScript.maghribi.fontFamily, 'KFGQPCWarsh');
    expect(MushafScript.maghribi.number(12), '12');
  });

  test('basmala and Al-Fatiha read as in an Eastern mushaf', () {
    expect(_eastern('بِسْمِ اِ۬للَّهِ اِ۬لرَّحْمَٰنِ اِ۬لرَّحِيمِ'),
        _marksOrder('بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ'));
    expect(_eastern('اِ۬لْحَمْدُ لِلهِ رَبِّ اِ۬لْعَٰلَمِينَ'),
        _marksOrder('ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ'));
    expect(_eastern('اُ۪هْدِنَا'), _marksOrder('ٱهۡدِنَا'));
    expect(_eastern('اَ۬لْمُسْتَقِيمَ'), _marksOrder('ٱلۡمُسۡتَقِيمَ'));
  });

  test('hamzat al-wasl after a one-letter prefix becomes ٱ', () {
    expect(_eastern('بِالْغَيْبِ'), _marksOrder('بِٱلۡغَيۡبِ'));
    expect(_eastern('فَاتَّقُواْ'), _marksOrder('فَٱتَّقُوا۟'));
    expect(_eastern('وَادْعُواْ'), _marksOrder('وَٱدۡعُوا۟'));
    expect(_eastern('وَالَارْضِ'), _marksOrder('وَٱلَارۡضِ')); // Warsh naql
    expect(_eastern('بِاللَّهِ'), _marksOrder('بِٱللَّهِ'));
    // Real long alifs are not wasl.
    expect(_eastern('كَانُواْ'), _marksOrder('كَانُوا۟'));
    expect(_eastern('وَلَا'), _marksOrder('وَلَا'));
    expect(_eastern('فَالِقُ'), _marksOrder('فَالِقُ'));
  });

  test('relative pronouns and the divine name keep their shadda', () {
    expect(_eastern('اَ۬لذِينَ'), _marksOrder('ٱلَّذِينَ'));
    expect(_eastern('وَالذِينَ'), _marksOrder('وَٱلَّذِينَ'));
    expect(_eastern('اَ۬لذِے'), _marksOrder('ٱلَّذِي'));
    expect(_eastern('وَلِلهِ'), _marksOrder('وَلِلَّهِ'));
  });

  test('Maghribi letter forms and marks map to Eastern ones', () {
    expect(_eastern('فِے'), _marksOrder('فِي'));
    expect(_eastern('يَسْتَهْزِۓُ'), _marksOrder('يَسۡتَهۡزِئُ'));
    expect(_eastern('أُوْلَٰٓئِكَ'), _marksOrder('أُو۟لَٰٓئِكَ'));
    expect(_eastern('رَغَداً'), _marksOrder('رَغَدًا'));
    expect(_eastern('هُدىٗ'), _marksOrder('هُد\u08F0ى'));
    expect(_eastern('غِشَٰوَةٞۖ'), _marksOrder('غِشَٰوَة\u08F1ۖ'));
    expect(_eastern('ظُلُمَٰتٖ'), _marksOrder('ظُلُمَٰت\u08F2'));
  });

  test('Eastern digits and font', () {
    expect(MushafScript.mashriqi.number(286), '٢٨٦');
    expect(MushafScript.mashriqi.fontFamily, 'AmiriQuran');
  });

  test('the whole Warsh text converts word for word', () async {
    final quran = await WarshQuranPack.loadAsset();
    final words = quran.surahs
        .expand((surah) => surah.ayahs)
        .expand((ayah) => ayah.words)
        .toList();
    expect(words, hasLength(77427));
    final leftovers = RegExp('[\u06D2\u065E\u0656\u0657\u0652\u06EC\u200F]');
    var wasl = 0;
    for (final word in words) {
      final eastern = easternWarshText(word.display);
      expect(eastern.contains(' '), isFalse, reason: word.id);
      expect(eastern, isNotEmpty, reason: word.id);
      // 06EC survives only as the tas-hil/ibdal mark on a non-alif letter.
      final remaining = leftovers.allMatches(eastern).map((m) => m[0]).toSet();
      expect(remaining.difference({'۬'}), isEmpty,
          reason: '${word.id} ${word.display} -> $eastern');
      if (eastern.contains('ٱ')) wasl++;
    }
    // Every Maghribi-marked wasl plus the bare ones after a prefix.
    expect(wasl, greaterThan(12000));
  });

  test('no stacked marks collide in the Eastern text', () async {
    final quran = await WarshQuranPack.loadAsset();
    final byId = <String, String>{};
    final problems = <String>[];
    final consonantMaddaWithVowel = RegExp(
        '[\u0628-\u0646\u0647][\u064B-\u0652\u0654]+\u0653|[\u0628-\u0646\u0647]\u0653[\u064B-\u0652]');
    final hamzaPiledOnSeat =
        RegExp('[\u064A\u0649\u0648][\u064B-\u0653\u06E1]*[\u0652\u0653\u06E1][\u064B-\u0653\u06E1]*\u0654');
    final misplacedMeem = RegExp('\u0627[^\u0621-\u064A]*\u06E2|\u0650[^\u0621-\u064A]*\u06E2|\u06E2[^\u0621-\u064A]*\u0650');
    for (final surah in quran.surahs) {
      for (final ayah in surah.ayahs) {
        for (final word in ayah.words) {
          final eastern = easternWarshText(word.display);
          byId[word.id] = eastern;
          if (consonantMaddaWithVowel.hasMatch(eastern) ||
              hamzaPiledOnSeat.hasMatch(eastern) ||
              misplacedMeem.hasMatch(eastern) ||
              RegExp('[\u0623\u0625][^\u0621-\u064A]*\u06DF').hasMatch(eastern) ||
              eastern.contains('\u06E1\u06DF')) {
            problems.add('${word.id} $eastern');
          }
        }
      }
    }
    expect(problems, isEmpty);

    // Disjointed letters are bare, with the madda alone.
    expect(byId['2:1:1'], '\u0627\u0644\u0653\u0645\u0653\u06D6');
    expect(byId['19:1:1'],
        '\u0643\u0653\u0647\u06EA\u064A\u06EA\u0639\u0653\u0635\u0653\u06D6');
    expect(byId['68:1:1'], '\u0646\u0653\u06D6');
    // A hamza after a ya with its own sukun sits on a seat of its own.
    expect(byId['2:47:8'],
        '\u0634\u064E\u064A\u06E1\u0640\u0654\u08F0\u0627');
    // Iqlab: the meem goes on the right letter.
    expect(byId['2:94:3'], '\u0623\u064E\u0628\u064E\u062F\u064E\u06E2\u0627');
    expect(byId['2:40:10'], '\u0643\u064E\u0627\u0641\u0650\u0631\u0650\u06ED');
    // The eased hamza of أَءِذَا is the tas-hil dot, not a circle over it.
    expect(byId['13:5:5'], '\u0623\u064E\u06EC\u0630\u064E\u0627');
  });
}
