import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_quran.dart';
import 'package:quran_warsh_hifdh/core/recognition/recitation_progress_tracker.dart';

QuranWord _word(String display, String normalized) => QuranWord(
      id: 'test',
      surah: 1,
      ayah: 1,
      position: 0,
      display: display,
      normalized: normalized,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a final hamza written on waw uses its spoken spelling', () {
    // After a long ā or fatha the spoken hamza sits on alif or the line.
    expect(_word('جَزَٰٓؤُاْ', 'جزاوا').recognitionNormalized, 'جزا');
    expect(_word('شُرَكَٰٓؤُاْۖ', 'شركاوا').recognitionNormalized, 'شركا');
    expect(_word('نَبَؤُاْ', 'نبوا').recognitionNormalized, 'نبا');
    expect(_word('يَبْدَؤُاْ', 'يبدوا').recognitionNormalized, 'يبدا');
    expect(_word('بَلَٰٓؤٞاْ', 'بلاوا').recognitionNormalized, 'بلا');
    // After damma it stays on a waw.
    expect(_word('اِ۪مْرُؤٌاْ', 'امروا').recognitionNormalized, 'امرو');
    expect(_word('اَ۬للُّؤْلُؤُاْ', 'اللولوا').recognitionNormalized, 'اللولو');
    // An ordinary plural waw keeps its alif, as ASR writes it.
    expect(_word('قَالُواْ', 'قالوا').recognitionNormalized, 'قالوا');
  });

  test('Az-Zumar 33 accepts the recited form of جزاء', () async {
    final quran = await WarshQuranPack.loadAsset();
    final ayah = quran.surahs[38].ayahs[32];
    final words = ayah.words;
    final jaza = words.firstWhere((word) => word.display == 'جَزَٰٓؤُاْ');
    expect(jaza.normalized, 'جزاوا');
    expect(jaza.recognitionNormalized, 'جزا');

    final tracker = RecitationProgressTracker(
      words.map((word) => word.recognitionNormalized),
      startWordIndex: jaza.position - 1,
    );
    final update = tracker.track('ذلك جزاء المحسنين');
    expect(
      update.acceptedWordIndices,
      containsAll(<int>[jaza.position - 1, jaza.position, jaza.position + 1]),
    );
  });

  test('every final hamza-on-waw word gets a spoken form', () async {
    final quran = await WarshQuranPack.loadAsset();
    final affected = quran.surahs
        .expand((surah) => surah.ayahs)
        .expand((ayah) => ayah.words)
        .where((word) => RegExp('ؤ[\u064B-\u065F]*ا\u0652')
            .hasMatch(word.display))
        .toList();
    expect(affected, hasLength(44));
    for (final word in affected) {
      expect(word.recognitionNormalized.endsWith('وا'), isFalse,
          reason: '${word.id} ${word.display}');
    }
  });
}
