import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'user_progress.dart';

/// One ayah inside the range a mini test draws from.
class MiniTestAyah {
  const MiniTestAyah({
    required this.globalId,
    required this.surah,
    required this.ayah,
    required this.wordCount,
    required this.surahAyahCount,
  });

  /// 1-based position of the ayah in the whole Quran.
  final int globalId;
  final int surah;
  final int ayah;
  final int wordCount;

  /// How many ayahs the whole surah has.
  final int surahAyahCount;
}

/// A run of consecutive ayahs recited from memory in one round.
class MiniTestRound {
  const MiniTestRound({
    required this.startAyahId,
    required this.endAyahId,
    required this.surah,
    required this.firstAyah,
    required this.lastAyah,
    required this.wordCount,
  });

  /// Global ayah ids, both inclusive.
  final int startAyahId;
  final int endAyahId;
  final int surah;
  final int firstAyah;
  final int lastAyah;
  final int wordCount;

  int get ayahCount => lastAyah - firstAyah + 1;
}

/// What the reader chose before a mini test.
class MiniTestSetup {
  const MiniTestSetup({
    required this.startHizb,
    required this.endHizb,
    required this.difficulty,
    required this.rounds,
    required this.speakHasbuk,
    this.voiceId,
  });

  final int startHizb;
  final int endHizb;
  final MemorizationDifficulty difficulty;
  final int rounds;
  final bool speakHasbuk;

  /// The voice the reader picked for «حسبك»; null lets the phone choose a
  /// man's voice.
  final String? voiceId;
}

/// Picks [rounds] runs of consecutive ayahs from [ayahs], in reading order,
/// like a teacher who listens at a few places and moves on.
///
/// The range is split into equal parts and each round starts at a random
/// ayah of its part, so the rounds always move forward through the range and
/// never overlap. A round stays inside one surah: 2 to 3 ayahs in a small
/// surah (at most [smallSurahAyahs] ayahs), 3 to 7 otherwise, shortened when
/// the ayahs are long so a round stays a few minutes long.
List<MiniTestRound> planMiniTestRounds({
  required List<MiniTestAyah> ayahs,
  required int rounds,
  required math.Random random,
  int smallSurahAyahs = 20,
  int maxWords = 110,
}) {
  final result = <MiniTestRound>[];
  final count = ayahs.length;
  if (count == 0 || rounds <= 0) return result;
  (int, int) lengths(int index) =>
      ayahs[index].surahAyahCount <= smallSurahAyahs ? (2, 3) : (3, 7);
  var previousEnd = -1;
  for (var round = 0; round < rounds; round++) {
    final partStart = math.max(round * count ~/ rounds, previousEnd + 1);
    final partEnd = round == rounds - 1 ? count : (round + 1) * count ~/ rounds;
    if (partStart >= partEnd) continue;
    // Prefer starts where a full round fits in the same surah.
    final roomy = [
      for (var index = partStart; index < partEnd; index++)
        if (index + lengths(index).$1 - 1 < count &&
            ayahs[index + lengths(index).$1 - 1].surah == ayahs[index].surah)
          index,
    ];
    var start = roomy.isEmpty
        ? partStart + random.nextInt(partEnd - partStart)
        : roomy[random.nextInt(roomy.length)];
    final surah = ayahs[start].surah;
    final (minAyahs, maxAyahs) = lengths(start);
    var surahEnd = start;
    while (surahEnd + 1 < count && ayahs[surahEnd + 1].surah == surah) {
      surahEnd++;
    }
    final length = minAyahs + random.nextInt(maxAyahs - minAyahs + 1);
    var end = math.min(start + length - 1, surahEnd);
    // Near the end of a surah, start a little earlier to keep a full round.
    while (end - start + 1 < minAyahs &&
        start - 1 > previousEnd &&
        ayahs[start - 1].surah == surah) {
      start--;
    }
    int words() => [
          for (var index = start; index <= end; index++) ayahs[index].wordCount,
        ].fold(0, (sum, value) => sum + value);
    while (end - start + 1 > minAyahs && words() > maxWords) {
      end--;
    }
    result.add(MiniTestRound(
      startAyahId: ayahs[start].globalId,
      endAyahId: ayahs[end].globalId,
      surah: surah,
      firstAyah: ayahs[start].ayah,
      lastAyah: ayahs[end].ayah,
      wordCount: words(),
    ));
    previousEnd = end;
  }
  return result;
}

/// How one round went.
class MiniTestRoundResult {
  const MiniTestRoundResult({
    required this.ayahs,
    required this.words,
    required this.mistakes,
    required this.hints,
  });

  final int ayahs;
  final int words;
  final int mistakes;
  final int hints;

  bool get flawless => mistakes == 0 && hints == 0;
}

/// Points for a round: 10 per ayah, minus mistakes and hints, plus a bonus
/// for a flawless round that grows with each flawless round in a row.
int miniTestRoundPoints(MiniTestRoundResult result, {required int combo}) {
  final base =
      math.max(0, 10 * result.ayahs - 2 * result.mistakes - 3 * result.hints);
  if (!result.flawless) return base;
  return base + 15 + 5 * math.max(0, combo - 1);
}

/// One to three stars for a finished test.
int miniTestStars(List<MiniTestRoundResult> results) {
  final words = results.fold<int>(0, (sum, result) => sum + result.words);
  if (words == 0) return 1;
  final slips = results.fold<int>(
      0, (sum, result) => sum + result.mistakes + result.hints);
  final accuracy = 1 - slips / words;
  if (accuracy >= .95 && results.every((result) => result.hints == 0)) {
    return 3;
  }
  return accuracy >= .8 ? 2 : 1;
}

/// Share of words recited without a mistake or hint, 0 to 100.
int miniTestAccuracy(List<MiniTestRoundResult> results) {
  final words = results.fold<int>(0, (sum, result) => sum + result.words);
  if (words == 0) return 0;
  final slips = results.fold<int>(
      0, (sum, result) => sum + result.mistakes + result.hints);
  return (100 * math.max(0, words - slips) / words).round();
}

/// A title earned with the points of every mini test.
class MiniTestRank {
  const MiniTestRank(this.title, this.minPoints);

  final String title;
  final int minPoints;

  static const all = [
    MiniTestRank('مبتدئ', 0),
    MiniTestRank('مثابر', 200),
    MiniTestRank('متقن', 600),
    MiniTestRank('ضابط', 1500),
    MiniTestRank('حافظ متين', 3500),
  ];

  static MiniTestRank forPoints(int points) =>
      all.lastWhere((rank) => points >= rank.minPoints);

  /// The next title, or null at the highest one.
  static MiniTestRank? after(MiniTestRank rank) {
    final index = all.indexOf(rank);
    return index + 1 < all.length ? all[index + 1] : null;
  }
}

/// Totals kept across mini tests on this device.
class MiniTestStats {
  const MiniTestStats({
    this.totalPoints = 0,
    this.bestScore = 0,
    this.testsCompleted = 0,
    this.flawlessRounds = 0,
  });

  final int totalPoints;
  final int bestScore;
  final int testsCompleted;
  final int flawlessRounds;

  MiniTestRank get rank => MiniTestRank.forPoints(totalPoints);

  MiniTestStats addTest({required int points, required int flawless}) =>
      MiniTestStats(
        totalPoints: totalPoints + points,
        bestScore: math.max(bestScore, points),
        testsCompleted: testsCompleted + 1,
        flawlessRounds: flawlessRounds + flawless,
      );

  Map<String, Object> toJson() => {
        'totalPoints': totalPoints,
        'bestScore': bestScore,
        'testsCompleted': testsCompleted,
        'flawlessRounds': flawlessRounds,
      };

  factory MiniTestStats.fromJson(Map<String, dynamic> json) => MiniTestStats(
        totalPoints: json['totalPoints'] as int? ?? 0,
        bestScore: json['bestScore'] as int? ?? 0,
        testsCompleted: json['testsCompleted'] as int? ?? 0,
        flawlessRounds: json['flawlessRounds'] as int? ?? 0,
      );
}

class MiniTestStatsStore {
  MiniTestStatsStore([SharedPreferencesAsync? preferences])
      : _preferences = preferences ?? SharedPreferencesAsync();

  static const key = 'mini_test.stats.v1';
  final SharedPreferencesAsync _preferences;

  Future<MiniTestStats> load() async {
    try {
      final raw = await _preferences.getString(key);
      if (raw == null) return const MiniTestStats();
      return MiniTestStats.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const MiniTestStats();
    }
  }

  Future<void> save(MiniTestStats stats) async {
    try {
      await _preferences.setString(key, jsonEncode(stats.toJson()));
    } catch (_) {
      // The result was shown; only the running total is lost.
    }
  }
}
