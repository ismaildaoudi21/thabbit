import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/progress/mini_test.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_navigation.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_quran.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late WarshQuranPack quran;
  late WarshNavigationPack navigation;
  setUpAll(() async {
    quran = await WarshQuranPack.loadAsset();
    navigation = await WarshNavigationPack.loadAsset();
  });

  List<MiniTestAyah> hizbAyahs(int startHizb, int endHizb) {
    final positions = navigation.positions;
    final start = positions[(startHizb - 1) * 8].startAyahId;
    final end = endHizb * 8 < positions.length
        ? positions[endHizb * 8].startAyahId
        : quran.ayahCount + 1;
    final ayahs = <MiniTestAyah>[];
    var id = 0;
    for (final surah in quran.surahs) {
      for (final ayah in surah.ayahs) {
        id++;
        if (id >= start && id < end) {
          ayahs.add(MiniTestAyah(
            globalId: id,
            surah: surah.number,
            ayah: ayah.number,
            wordCount: ayah.words.length,
            surahAyahCount: surah.ayahCount,
          ));
        }
      }
    }
    return ayahs;
  }

  test('rounds move forward, never overlap and stay in one surah', () {
    for (var hizb = 1; hizb <= 60; hizb += 1) {
      final endHizb = math.min(60, hizb + hizb % 3);
      final ayahs = hizbAyahs(hizb, endHizb);
      for (var seed = 0; seed < 25; seed++) {
        for (final count in const [3, 4, 5]) {
          final rounds = planMiniTestRounds(
            ayahs: ayahs,
            rounds: count,
            random: math.Random(seed * 7 + hizb),
          );
          expect(rounds, hasLength(count), reason: 'hizb $hizb seed $seed');
          for (var index = 0; index < rounds.length; index++) {
            final round = rounds[index];
            expect(round.ayahCount, inInclusiveRange(1, 7));
            expect(round.endAyahId - round.startAyahId + 1, round.ayahCount,
                reason: 'a round never crosses into another surah');
            final surahAyahs = quran.surahs[round.surah - 1].ayahCount;
            if (surahAyahs <= 20) {
              // Small surah: 2 to 3 ayahs.
              expect(round.ayahCount, inInclusiveRange(2, 3),
                  reason: 'hizb $hizb round $index');
            } else {
              expect(round.ayahCount, greaterThanOrEqualTo(3),
                  reason: 'hizb $hizb round $index');
            }
            if (round.ayahCount > 3) {
              expect(round.wordCount, lessThanOrEqualTo(110));
            }
            if (index > 0) {
              expect(round.startAyahId, greaterThan(rounds[index - 1].endAyahId),
                  reason: 'rounds go from the start of the range to its end');
            }
            expect(round.startAyahId, greaterThanOrEqualTo(ayahs.first.globalId));
            expect(round.endAyahId, lessThanOrEqualTo(ayahs.last.globalId));
          }
        }
      }
    }
  });

  test('rounds are drawn at random places', () {
    final ayahs = hizbAyahs(1, 2);
    final starts = {
      for (var seed = 0; seed < 30; seed++)
        planMiniTestRounds(
          ayahs: ayahs,
          rounds: 3,
          random: math.Random(seed),
        ).first.startAyahId,
    };
    expect(starts.length, greaterThan(10));
  });

  test('points reward flawless rounds and streaks of them', () {
    const flawless =
        MiniTestRoundResult(ayahs: 5, words: 40, mistakes: 0, hints: 0);
    const slips =
        MiniTestRoundResult(ayahs: 5, words: 40, mistakes: 2, hints: 1);
    expect(miniTestRoundPoints(flawless, combo: 1), 50 + 15);
    expect(miniTestRoundPoints(flawless, combo: 3), 50 + 15 + 10);
    expect(miniTestRoundPoints(slips, combo: 0), 50 - 4 - 3);
    expect(
      miniTestRoundPoints(
        const MiniTestRoundResult(ayahs: 3, words: 30, mistakes: 40, hints: 0),
        combo: 0,
      ),
      0,
    );

    expect(miniTestStars([flawless, flawless]), 3);
    expect(miniTestStars([flawless, slips]), 2);
    expect(
      miniTestStars([
        const MiniTestRoundResult(ayahs: 3, words: 20, mistakes: 8, hints: 2),
      ]),
      1,
    );
    expect(miniTestAccuracy([flawless, slips]), 96);
  });

  test('ranks grow with total points and stats are kept', () async {
    expect(MiniTestRank.forPoints(0).title, 'مبتدئ');
    expect(MiniTestRank.forPoints(199).title, 'مبتدئ');
    expect(MiniTestRank.forPoints(200).title, 'مثابر');
    expect(MiniTestRank.forPoints(99999).title, 'حافظ متين');
    expect(MiniTestRank.after(MiniTestRank.forPoints(99999)), isNull);

    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final store = MiniTestStatsStore();
    expect((await store.load()).testsCompleted, 0);
    final stats = const MiniTestStats()
        .addTest(points: 120, flawless: 2)
        .addTest(points: 90, flawless: 1);
    await store.save(stats);
    final restored = await store.load();
    expect(restored.totalPoints, 210);
    expect(restored.bestScore, 120);
    expect(restored.testsCompleted, 2);
    expect(restored.flawlessRounds, 3);
    expect(restored.rank.title, 'مثابر');
  });
}
