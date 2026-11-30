import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/progress/daily_goals.dart';
import 'package:quran_warsh_hifdh/core/progress/user_progress.dart';
import 'package:quran_warsh_hifdh/core/reminders/revision_reminders.dart';

RevisionSessionRecord _session(
  DateTime startedAt, {
  int accepted = 30,
  int seconds = 300,
  int page = 1,
  bool memorization = false,
  bool completed = true,
  int hints = 0,
  MemorizationDifficulty? difficulty,
}) =>
    RevisionSessionRecord(
      id: '${startedAt.microsecondsSinceEpoch}-$page',
      startedAt: startedAt,
      durationSeconds: seconds,
      surahNumber: 1,
      surahName: 'الفاتحة',
      pageNumber: page,
      kind: memorization
          ? RevisionSessionKind.memorization
          : RevisionSessionKind.reading,
      difficulty:
          memorization ? difficulty ?? MemorizationDifficulty.medium : null,
      targetWords: accepted,
      acceptedWords: accepted,
      mistakeCount: 0,
      hintsUsed: hints,
      completed: completed,
    );

void main() {
  group('streaks', () {
    test('current and best streak survive beyond the 100 saved sessions', () {
      var progress = UserProgressSnapshot.empty;
      final start = DateTime(2026, 1, 1, 9);
      // 12 days in a row, a gap, then 4 days ending on "today".
      for (var day = 0; day < 12; day++) {
        for (var i = 0; i < 10; i++) {
          progress = progress.add(_session(
              DateTime(start.year, start.month, start.day + day, 9, i)));
        }
      }
      for (var day = 14; day < 18; day++) {
        progress = progress.add(
            _session(DateTime(start.year, start.month, start.day + day, 9)));
      }
      final today = DateTime(2026, 1, 18, 21);
      expect(progress.sessions, hasLength(100));
      expect(progress.streak(now: today), 4);
      expect(progress.bestStreak(), 12);

      final restored = UserProgressSnapshot.decode(progress.encode());
      expect(restored.bestStreak(), 12);
      expect(restored.streak(now: today), 4);
    });

    test('older saved progress derives its active days from sessions', () {
      final legacy = jsonEncode({
        'version': 3,
        'sessions': [
          _session(DateTime(2026, 3, 1, 8)).toJson(),
          _session(DateTime(2026, 3, 2, 8)).toJson(),
        ],
        'revisedWordIds': <String>[],
        'mistakes': <Object>[],
      });
      final progress = UserProgressSnapshot.decode(legacy);
      expect(progress.activeDays, {'2026-03-01', '2026-03-02'});
      expect(progress.streak(now: DateTime(2026, 3, 2, 22)), 2);
    });

    test('summary shows the week, the next milestone and a gentle line', () {
      final progress = UserProgressSnapshot.empty
          .add(_session(DateTime(2026, 5, 9, 7)))
          .add(_session(DateTime(2026, 5, 10, 7)));
      final summary = streakSummary(progress, now: DateTime(2026, 5, 10, 20));
      expect(summary.current, 2);
      expect(summary.todayActive, isTrue);
      expect(summary.lastSevenDays,
          [false, false, false, false, false, true, true]);
      expect(summary.nextMilestone, 3);
      expect(gentleStreakMessage(summary), contains('3 أيام'));
      expect(arabicDays(1), 'يوم واحد');
      expect(arabicDays(2), 'يومان');
      expect(arabicDays(14), '14 يومًا');
    });
  });

  group('daily challenges', () {
    test('the volume challenge counts ayahs, not words', () {
      var day = DateTime(2026, 11, 30, 20);
      while (
          dailyChallengesFor(UserProgressSnapshot.empty, now: day).first.kind !=
              DailyChallengeKind.ayahs) {
        day = day.add(const Duration(days: 1));
      }
      final progress = UserProgressSnapshot([
        RevisionSessionRecord.fromJson({
          ..._session(day.subtract(const Duration(hours: 2)), accepted: 118)
              .toJson(),
          'ayahCount': 9,
        }),
      ]);
      final volume = dailyChallengesFor(progress, now: day).first;
      expect(volume.title, isNot(contains('كلمة')));
      expect(volume.title, anyOf(contains('آية'), contains('آيات')));
      expect(volume.progress, 9);
    });

    test('three challenges are fixed for a day and rotate across days', () {
      final day = DateTime(2026, 11, 26, 10);
      final first = dailyChallengesFor(UserProgressSnapshot.empty, now: day);
      final again = dailyChallengesFor(UserProgressSnapshot.empty,
          now: day.add(const Duration(hours: 8)));
      final next = dailyChallengesFor(UserProgressSnapshot.empty,
          now: DateTime(2026, 11, 27, 10));
      expect(first, hasLength(3));
      expect(first.map((c) => c.kind), again.map((c) => c.kind));
      expect(first.map((c) => c.title), isNot(next.map((c) => c.title)));
      expect(first.every((c) => !c.done), isTrue);
    });

    test('progress counts only today and completes with real sessions', () {
      final today = DateTime(2026, 11, 26, 20);
      var progress = UserProgressSnapshot.empty
          // Yesterday's work does not count.
          .add(_session(DateTime(2026, 11, 25, 9), accepted: 500));
      for (var page = 1; page <= 3; page++) {
        progress = progress.add(_session(DateTime(2026, 11, 26, 9, page),
            accepted: 60, seconds: 600, page: page));
      }
      progress = progress.add(_session(DateTime(2026, 11, 26, 10),
          memorization: true, difficulty: MemorizationDifficulty.difficult));
      final challenges = dailyChallengesFor(progress, now: today);
      expect(challenges.every((c) => c.done), isTrue,
          reason: challenges.map((c) => '${c.title}:${c.progress}').join(', '));
    });

    test('a newly finished challenge produces one celebration', () {
      final now = DateTime(2026, 11, 26, 20);
      final before = UserProgressSnapshot.empty;
      final after = before.add(_session(DateTime(2026, 11, 26, 19),
          memorization: true, difficulty: MemorizationDifficulty.difficult));
      expect(celebrationAfterSession(before, after, now: now), isNotNull);
      expect(celebrationAfterSession(after, after, now: now), isNull);
    });
  });

  group('reminder planning', () {
    const plan = ReminderPlan(
      enabled: true,
      times: [ReminderTime(7, 30), ReminderTime(20, 0)],
      weekdays: {1, 3, 5},
    );

    test('reminders start at their next weekly occurrence', () {
      // Wednesday 26 November 2026, 12:00.
      final now = DateTime(2026, 11, 26 - 1, 12);
      expect(now.weekday, DateTime.wednesday);
      final planned = planReminders(plan, now: now);
      expect(planned, hasLength(6));
      final wednesday = planned.where((r) => r.weekday == DateTime.wednesday);
      // 07:30 already passed today, so it starts next week; 20:00 is today.
      expect(wednesday.map((r) => r.firstAt), {
        DateTime(2026, 12, 2, 7, 30),
        DateTime(2026, 11, 25, 20),
      });
      expect(planned.map((r) => r.id).toSet(), hasLength(6));
      expect(planned.every((r) => r.firstAt.isAfter(now)), isTrue);
    });

    test('after revising today, today\'s remaining reminder waits a week', () {
      final now = DateTime(2026, 11, 25, 12);
      final planned = planReminders(plan, now: now, revisedToday: true);
      final evening = planned.singleWhere(
          (r) => r.weekday == DateTime.wednesday && r.time.hour == 20);
      expect(evening.firstAt, DateTime(2026, 12, 2, 20));
      final noisy = planReminders(plan.copyWith(quietAfterRevision: false),
          now: now, revisedToday: true);
      expect(
          noisy
              .singleWhere(
                  (r) => r.weekday == DateTime.wednesday && r.time.hour == 20)
              .firstAt,
          DateTime(2026, 11, 25, 20));
    });

    test('each reminder carries a gentle message and they vary', () {
      final planned = planReminders(plan, now: DateTime(2026, 11, 25, 12));
      expect(planned.map((r) => r.message).toSet().length, greaterThan(3));
      expect(planned.every((r) => gentleReminderMessages.contains(r.message)),
          isTrue);
      final nextWeek = planReminders(plan, now: DateTime(2026, 12, 2, 12));
      expect(nextWeek.first.message, isNot(planned.first.message));
    });

    test('disabled or empty plans schedule nothing; plans round-trip', () {
      expect(planReminders(const ReminderPlan(), now: DateTime(2026)), isEmpty);
      expect(
          planReminders(plan.copyWith(weekdays: <int>{}), now: DateTime(2026)),
          isEmpty);
      final restored = ReminderPlan.fromJson(
          jsonDecode(jsonEncode(plan.toJson())) as Map<String, dynamic>);
      expect(restored.times, plan.times);
      expect(restored.weekdays, plan.weekdays);
      expect(restored.enabled, isTrue);
      expect(
          plan.copyWith(times: [
            const ReminderTime(22, 0),
            const ReminderTime(6, 0),
            const ReminderTime(12, 0),
            const ReminderTime(18, 0),
          ]).times,
          hasLength(ReminderPlan.maxTimes));
      expect(const ReminderTime(20, 5).arabicLabel, '8:05 مساءً');
      expect(const ReminderTime(0, 0).arabicLabel, '12:00 صباحًا');
    });
  });
}
