import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/quran/mushaf_script.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_quran.dart';

/// Shadda and a short vowel may be stored in either order; both render the
/// same. Normalise to shadda-first, as the KFGQPC source stores them.
String _marksOrder(String value) => value.replaceAllMapped(
    RegExp('([\u064E\u064F\u0650])\u0651'), (m) => '\u0651${m[1]}');

String _eastern(String value) => _marksOrder(easternWarshText(value));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
}
