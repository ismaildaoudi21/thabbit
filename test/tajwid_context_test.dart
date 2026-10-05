import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_quran.dart';
import 'package:quran_warsh_hifdh/core/recognition/recitation_progress_tracker.dart';
import 'package:quran_warsh_hifdh/core/recognition/tajwid_context.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('distinguishes idgham in afayin mat from iqlab before ba', () {
    final idgham = TajwidPageAnalysis.analyze([
      _word('3:144:10', 'أَفَإِيْن', 'افاين', 0),
      _word('3:144:11', 'مَّاتَ', 'مات', 1),
    ]);
    expect(
      idgham.boundaryRules.single,
      TajwidBoundaryRule.idghamWithGhunnah,
    );
    expect(
      idgham.primaryHintForWord(0)?.kind,
      TajwidRuleKind.idghamWithGhunnah,
    );

    final iqlab = TajwidPageAnalysis.analyze([
      _word('4:99:14', 'مِنۢ', 'من', 0),
      _word('4:99:15', 'بَيْتِهِۦ', 'بيتهي', 1),
    ]);
    expect(iqlab.boundaryRules.single, TajwidBoundaryRule.iqlab);
    expect(iqlab.primaryHintForWord(1)?.kind, TajwidRuleKind.iqlab);
  });

  test('recognition repairs only scoped assimilated boundary surfaces', () {
    final idgham = RecitationProgressTracker(
      const ['من', 'يقول', 'الحق'],
      boundaryRules: const [
        TajwidBoundaryRule.idghamWithGhunnah,
        null,
      ],
    ).track('ميقول الحق');
    expect(idgham.acceptedWordIndices, containsAll([0, 1, 2]));

    final iqlab = RecitationProgressTracker(
      const ['من', 'بعد', 'ذلك'],
      boundaryRules: const [TajwidBoundaryRule.iqlab, null],
    ).track('ممبعد ذلك');
    expect(iqlab.acceptedWordIndices, containsAll([0, 1, 2]));

    final collapsedIqlab = RecitationProgressTracker(
      const ['من', 'بعد', 'ذلك'],
      boundaryRules: const [TajwidBoundaryRule.iqlab, null],
    ).track('مبعد ذلك');
    expect(collapsedIqlab.acceptedWordIndices, containsAll([0, 1, 2]));

    final tanwinIqlab = RecitationProgressTracker(
      const ['سميع', 'بصير', 'عليم'],
      boundaryRules: const [TajwidBoundaryRule.iqlab, null],
    ).track('سميعمبصير عليم');
    expect(tanwinIqlab.acceptedWordIndices, containsAll([0, 1, 2]));

    final noRule = RecitationProgressTracker(
      const ['من', 'قبل', 'ذلك'],
      boundaryRules: const [TajwidBoundaryRule.ikhfaHaqiqi, null],
    ).track('مقبل ذلك');
    expect(noRule.acceptedWordIndices, isNot(contains(0)));
  });

  test('runtime analyzer scans the complete bundled corpus', () async {
    final pack = await WarshQuranPack.loadAsset();
    var hintCount = 0;
    var boundaryCount = 0;
    final seen = <TajwidRuleKind>{};
    for (final surah in pack.surahs) {
      final words = surah.ayahs.expand((ayah) => ayah.words).toList();
      final analysis = TajwidPageAnalysis.analyze(words);
      for (var index = 0; index < words.length; index++) {
        final hints = analysis.hintsForWord(index);
        hintCount += hints.length;
        seen.addAll(hints.map((hint) => hint.kind));
      }
      boundaryCount +=
          analysis.boundaryRules.whereType<TajwidBoundaryRule>().length;
    }

    expect(pack.wordCount, 77427);
    expect(hintCount, greaterThan(25000));
    expect(boundaryCount, greaterThan(10000));
    expect(
      seen,
      containsAll([
        TajwidRuleKind.izharHalqi,
        TajwidRuleKind.idghamWithGhunnah,
        TajwidRuleKind.idghamWithoutGhunnah,
        TajwidRuleKind.iqlab,
        TajwidRuleKind.ikhfaHaqiqi,
        TajwidRuleKind.ikhfaShafawi,
        TajwidRuleKind.idghamShafawi,
        TajwidRuleKind.qalqalah,
        TajwidRuleKind.lamShamsiyyah,
        TajwidRuleKind.lamQamariyyah,
        TajwidRuleKind.maddMuttasil,
        TajwidRuleKind.maddMunfasil,
        TajwidRuleKind.naqlLamTarif,
      ]),
    );
  });
}

QuranWord _word(String id, String display, String normalized, int position) =>
    QuranWord(
      id: id,
      surah: int.parse(id.split(':')[0]),
      ayah: int.parse(id.split(':')[1]),
      position: position,
      display: display,
      normalized: normalized,
    );
