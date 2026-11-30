import 'dart:math' as math;

import 'user_progress.dart';

/// The kinds of small daily challenge the app can offer.
enum DailyChallengeKind {
  /// Recite a number of ayahs (any reading or test).
  ayahs,

  /// Spend a number of minutes revising.
  minutes,

  /// Complete one eighth-of-a-hizb memorisation test.
  thumunTest,

  /// Complete a memorisation test at the difficult level.
  difficultTest,

  /// Finish a page or test without asking for a hint.
  noHintPage,

  /// Revise two different pages.
  twoPages,
}

class DailyChallenge {
  const DailyChallenge({
    required this.kind,
    required this.title,
    required this.detail,
    required this.target,
    required this.progress,
  });

  final DailyChallengeKind kind;
  final String title;
  final String detail;
  final int target;
  final int progress;

  bool get done => progress >= target;
  double get fraction => target <= 0 ? 1 : (progress / target).clamp(0, 1);
}

/// Three small challenges for [now]'s local day.
///
/// The set rotates from day to day but is fixed within a day, so the list
/// never changes under the user. Each day has one volume challenge, one test
/// challenge and one quality challenge, sized to stay achievable in about a
/// quarter of an hour.
List<DailyChallenge> dailyChallengesFor(
  UserProgressSnapshot progress, {
  DateTime? now,
}) {
  final day = (now ?? DateTime.now()).toLocal();
  final today = dayKey(day);
  final sessions = progress.sessions
      .where((session) => dayKey(session.startedAt.toLocal()) == today)
      .toList(growable: false);
  // Days since 2024-01-01, so the rotation does not depend on the time zone.
  final index = DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(2024))
      .inDays;

  final ayahs =
      sessions.fold<int>(0, (total, session) => total + session.ayahs);
  final seconds = sessions.fold<int>(
      0, (total, session) => total + session.durationSeconds);
  final tests = sessions
      .where((session) =>
          session.kind == RevisionSessionKind.memorization && session.completed)
      .toList(growable: false);
  final cleanPages = sessions
      .where((session) =>
          session.hintsUsed == 0 &&
          session.acceptedWords > 0 &&
          (session.completed || session.completion >= .9))
      .length;
  final pages = sessions
      .where((session) => session.ayahs >= 2)
      .map((session) => session.pageNumber)
      .toSet()
      .length;

  const ayahTargets = [5, 8, 10, 12, 15];
  final ayahTarget = ayahTargets[index % ayahTargets.length];
  final volume = index.isEven
      ? DailyChallenge(
          kind: DailyChallengeKind.ayahs,
          title: 'سمّع ${arabicAyahs(ayahTarget)}',
          detail: 'كل آية تكملها في القراءة أو الاختبار تُحسب.',
          target: ayahTarget,
          progress: ayahs,
        )
      : DailyChallenge(
          kind: DailyChallengeKind.minutes,
          title: 'راجع ${arabicMinutes(10 + (index % 3) * 5)}',
          detail: 'وقت التسميع في أي صفحة أو اختبار.',
          target: (10 + (index % 3) * 5) * 60,
          progress: seconds,
        );
  final test = index % 3 == 2
      ? DailyChallenge(
          kind: DailyChallengeKind.difficultTest,
          title: 'أكمل اختبارًا بمستوى صعب',
          detail: 'اختبار ثُمن من خطة المراجعة بمستوى المساعدة «صعب».',
          target: 1,
          progress: tests
              .where((session) =>
                  session.difficulty == MemorizationDifficulty.difficult)
              .length,
        )
      : DailyChallenge(
          kind: DailyChallengeKind.thumunTest,
          title: 'أكمل اختبار ثُمن واحد',
          detail: 'من زر خطة المراجعة، بأي مستوى مساعدة.',
          target: 1,
          progress: tests.length,
        );
  final quality = index % 2 == 0
      ? DailyChallenge(
          kind: DailyChallengeKind.noHintPage,
          title: 'صفحة دون تلميح',
          detail: 'أنهِ صفحة أو اختبارًا دون طلب تلميح.',
          target: 1,
          progress: cleanPages,
        )
      : DailyChallenge(
          kind: DailyChallengeKind.twoPages,
          title: 'راجع صفحتين مختلفتين',
          detail: 'آيتان على الأقل في كل صفحة.',
          target: 2,
          progress: pages,
        );
  return List.unmodifiable([volume, test, quality]);
}

class StreakSummary {
  const StreakSummary({
    required this.current,
    required this.best,
    required this.todayActive,
    required this.lastSevenDays,
    required this.nextMilestone,
  });

  final int current;
  final int best;
  final bool todayActive;

  /// Oldest first; the last entry is today.
  final List<bool> lastSevenDays;
  final int nextMilestone;

  int get daysToMilestone => math.max(0, nextMilestone - current);
}

const streakMilestones = [3, 7, 14, 21, 30, 40, 60, 100, 200, 365];

StreakSummary streakSummary(UserProgressSnapshot progress, {DateTime? now}) {
  final day = (now ?? DateTime.now()).toLocal();
  final days = progress.activeDays;
  final current = progress.streak(now: day);
  return StreakSummary(
    current: current,
    best: math.max(current, progress.bestStreak()),
    todayActive: days.contains(dayKey(day)),
    lastSevenDays: List.generate(
      7,
      (offset) => days.contains(
        dayKey(DateTime(day.year, day.month, day.day - (6 - offset))),
      ),
    ),
    nextMilestone: streakMilestones.firstWhere(
      (milestone) => milestone > current,
      orElse: () => ((current ~/ 100) + 1) * 100,
    ),
  );
}

/// A short, gentle line for the streak card. It never scolds.
String gentleStreakMessage(StreakSummary streak) {
  if (streak.current == 0) {
    return streak.best > 0
        ? 'كل يوم بداية جديدة. صفحة واحدة اليوم تعيد سلسلتك.'
        : 'ابدأ سلسلتك اليوم ولو بآية واحدة.';
  }
  if (!streak.todayActive) {
    return 'سلسلتك ${arabicDays(streak.current)}. مراجعة قصيرة اليوم تحفظها.';
  }
  if (streak.daysToMilestone == 1) {
    return 'غدًا تبلغ ${arabicDays(streak.nextMilestone)} بإذن الله.';
  }
  return 'أحسنت، راجعت اليوم. بقي ${arabicDays(streak.daysToMilestone)} لبلوغ '
      '${arabicDays(streak.nextMilestone)}.';
}

/// What changed between two snapshots, for an encouraging message after a
/// session. Null when there is nothing new to celebrate.
String? celebrationAfterSession(
  UserProgressSnapshot before,
  UserProgressSnapshot after, {
  DateTime? now,
}) {
  final previousStreak = before.streak(now: now);
  final streak = after.streak(now: now);
  if (streak > previousStreak && streakMilestones.contains(streak)) {
    return 'ما شاء الله! ${arabicDays(streak)} متتالية من المراجعة.';
  }
  final previous = dailyChallengesFor(before, now: now);
  final current = dailyChallengesFor(after, now: now);
  final allDone = current.every((challenge) => challenge.done);
  if (allDone && !previous.every((challenge) => challenge.done)) {
    return 'أتممت تحديات اليوم كلها. بارك الله في وقتك.';
  }
  for (var index = 0; index < current.length; index++) {
    if (current[index].done && !previous[index].done) {
      return 'أنجزت تحدي «${current[index].title}».';
    }
  }
  return null;
}

/// "يوم واحد", "يومان", "3 أيام", "14 يومًا".
String arabicDays(int count) => switch (count) {
      1 => 'يوم واحد',
      2 => 'يومان',
      >= 3 && <= 10 => '$count أيام',
      _ => '$count يومًا',
    };

/// "آية واحدة", "آيتين", "5 آيات", "12 آية", after a verb such as «سمّع».
String arabicAyahs(int count) => switch (count) {
      1 => 'آية واحدة',
      2 => 'آيتين',
      >= 3 && <= 10 => '$count آيات',
      _ => '$count آية',
    };

/// "دقيقة واحدة", "دقيقتان", "10 دقائق", "15 دقيقة".
String arabicMinutes(int count) => switch (count) {
      1 => 'دقيقة واحدة',
      2 => 'دقيقتان',
      >= 3 && <= 10 => '$count دقائق',
      _ => '$count دقيقة',
    };
