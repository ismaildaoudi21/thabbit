import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/progress/user_progress.dart';

void main() {
  RevisionSessionRecord session({
    required String id,
    required DateTime day,
    int accepted = 20,
    int target = 25,
    int mistakes = 2,
    int hints = 1,
    bool completed = true,
    int? thumunId,
    int? ayahs,
  }) =>
      RevisionSessionRecord(
        id: id,
        startedAt: day,
        durationSeconds: 180,
        surahNumber: 2,
        surahName: 'البقرة',
        pageNumber: 3,
        kind: RevisionSessionKind.memorization,
        difficulty: MemorizationDifficulty.medium,
        thumunId: thumunId,
        targetWords: target,
        acceptedWords: accepted,
        mistakeCount: mistakes,
        hintsUsed: hints,
        completed: completed,
        ayahCount: ayahs,
      );

  test('progress and revision plan survive JSON persistence', () {
    final plan = RevisionPlan(
      startHizb: 3,
      endHizb: 8,
      difficulty: MemorizationDifficulty.difficult,
      dailySessions: 2,
      createdAt: DateTime(2026, 8, 28),
    );
    final progress = UserProgressSnapshot(
      [session(id: 'one', day: DateTime(2026, 8, 28))],
      activePlan: plan,
      revisedWordIds: const {'1:1:1', '1:1:2'},
    ).recordMistake(
      wordId: '1:1:3',
      surahNumber: 1,
      ayahNumber: 1,
      wordPosition: 2,
      pageNumber: 1,
      wordDisplay: 'رَبِّ',
      occurredAt: DateTime(2026, 8, 28, 12),
    );

    final restored = UserProgressSnapshot.decode(progress.encode());
    expect(restored.sessions, hasLength(1));
    expect(restored.sessions.single.score, 82);
    expect(restored.activePlan?.startHizb, 3);
    expect(restored.activePlan?.endHizb, 8);
    expect(restored.activePlan?.dailySessions, 2);
    expect(restored.revisedWordIds, {'1:1:1', '1:1:2'});
    expect(restored.mistakes.single.wordId, '1:1:3');
    expect(restored.mistakes.single.wordDisplay, 'رَبِّ');
    expect(restored.totalMistakeOccurrences, 1);
  });

  test('mistakes can be reset without changing revision progress or sessions',
      () {
    final original = UserProgressSnapshot(
      [session(id: 'one', day: DateTime(2026, 8, 28))],
      revisedWordIds: const {'1:1:1'},
    ).recordMistake(
      wordId: '1:1:2',
      surahNumber: 1,
      ayahNumber: 1,
      wordPosition: 1,
      pageNumber: 1,
      wordDisplay: 'الله',
    );

    final cleared = original.clearMistakes();
    expect(cleared.mistakes, isEmpty);
    expect(cleared.sessions, same(original.sessions));
    expect(cleared.revisedWordIds, {'1:1:1'});
  });

  test('tests for an unchanged plan only move forward through its thumuns', () {
    final plan = RevisionPlan(
      startHizb: 2,
      endHizb: 3,
      difficulty: MemorizationDifficulty.medium,
      dailySessions: 1,
      createdAt: DateTime(2026, 8, 28, 9),
    );
    expect(nextRevisionThumunId(plan: plan, sessions: const []), 9);

    final attempts = [
      session(
        id: 'first',
        day: DateTime(2026, 8, 28, 10),
        thumunId: 9,
      ),
      session(
        id: 'second',
        day: DateTime(2026, 8, 28, 11),
        thumunId: 10,
      ),
      session(
        id: 'older-plan',
        day: DateTime(2026, 8, 27),
        thumunId: 24,
      ),
    ];
    expect(nextRevisionThumunId(plan: plan, sessions: attempts), 11);
  });

  test('after the last eighth of the range the plan continues from its first',
      () {
    final plan = RevisionPlan(
      startHizb: 2,
      endHizb: 2,
      difficulty: MemorizationDifficulty.easy,
      dailySessions: 1,
      createdAt: DateTime(2026, 8, 28, 9),
    );
    final attempts = [
      session(
        id: 'last',
        day: DateTime(2026, 8, 28, 10),
        thumunId: 16,
      ),
    ];
    expect(nextRevisionThumunId(plan: plan, sessions: attempts), 9);
  });

  test('a new plan starts at a random eighth, then goes on in order', () {
    final base = RevisionPlan(
      startHizb: 2,
      endHizb: 3,
      difficulty: MemorizationDifficulty.medium,
      dailySessions: 1,
      createdAt: DateTime(2026, 8, 28, 9),
    );
    final starts = {
      for (var seed = 0; seed < 60; seed++)
        base.withRandomStart(math.Random(seed)).startThumunId!,
    };
    // Every start falls inside hizbs 2-3 (eighths 9-24), and they vary.
    expect(starts.every((id) => id >= 9 && id <= 24), isTrue);
    expect(starts.length, greaterThan(5));

    final plan = base.withStartThumun(19);
    expect(RevisionPlan.fromJson(plan.toJson()).startThumunId, 19);
    expect(nextRevisionThumunId(plan: plan, sessions: const []), 19);
    final attempts = [
      session(id: 'a', day: DateTime(2026, 8, 28, 10), thumunId: 19),
      session(id: 'b', day: DateTime(2026, 8, 28, 11), thumunId: 20),
    ];
    expect(nextRevisionThumunId(plan: plan, sessions: attempts), 21);
  });

  test('confirmed mistakes are counted per Quran word and sorted by recency',
      () {
    var progress = UserProgressSnapshot.empty.recordMistake(
      wordId: '1:1:3',
      surahNumber: 1,
      ayahNumber: 1,
      wordPosition: 2,
      pageNumber: 1,
      wordDisplay: 'رَبِّ',
      occurredAt: DateTime(2026, 8, 28, 10),
    );
    progress = progress.recordMistake(
      wordId: '1:1:4',
      surahNumber: 1,
      ayahNumber: 1,
      wordPosition: 3,
      pageNumber: 1,
      wordDisplay: 'الْعَٰلَمِينَ',
      occurredAt: DateTime(2026, 8, 28, 11),
    );
    progress = progress.recordMistake(
      wordId: '1:1:3',
      surahNumber: 1,
      ayahNumber: 1,
      wordPosition: 2,
      pageNumber: 1,
      wordDisplay: 'رَبِّ',
      occurredAt: DateTime(2026, 8, 28, 12),
    );

    expect(progress.mistakes, hasLength(2));
    expect(progress.mistakes.first.wordId, '1:1:3');
    expect(progress.mistakes.first.count, 2);
    expect(progress.totalMistakeOccurrences, 3);
  });

  test('unique revised words produce stable surah progress and can reset', () {
    final progress = UserProgressSnapshot.empty.markRevisedWords(
        const ['1:1:1', '1:1:2']).markRevisedWords(const ['1:1:2', '2:1:1']);

    expect(progress.revisedWordIds, {'1:1:1', '1:1:2', '2:1:1'});
    final resetFatihah = progress.resetRevisedWords(
      const ['1:1:1', '1:1:2', '1:1:3'],
    );
    expect(resetFatihah.revisedWordIds, {'2:1:1'});
  });

  test('version 1 session history migrates with empty word progress', () {
    const legacy = '{"version":1,"activePlan":null,"sessions":[]}';
    final restored = UserProgressSnapshot.decode(legacy);
    expect(restored.sessions, isEmpty);
    expect(restored.revisedWordIds, isEmpty);
    expect(restored.mistakes, isEmpty);
  });

  test('version 2 word progress migrates with an empty mistake log', () {
    const previous =
        '{"version":2,"activePlan":null,"revisedWordIds":["1:1:1"],"sessions":[]}';
    final restored = UserProgressSnapshot.decode(previous);
    expect(restored.revisedWordIds, {'1:1:1'});
    expect(restored.mistakes, isEmpty);
  });

  test('page auto-advance requires live ending evidence in regular revision',
      () {
    expect(
      shouldAdvanceRevisionPage(
        reachedPageEnd: true,
        challengeActive: false,
        transitionPending: false,
      ),
      isTrue,
    );
    expect(
      shouldAdvanceRevisionPage(
        reachedPageEnd: false,
        challengeActive: false,
        transitionPending: false,
      ),
      isFalse,
      reason: 'Opening an already completed page must not skip it.',
    );
    expect(
      shouldAdvanceRevisionPage(
        reachedPageEnd: true,
        challengeActive: true,
        transitionPending: false,
      ),
      isFalse,
      reason: 'Memorization challenges manage their own page boundaries.',
    );
    expect(
      shouldAdvanceRevisionPage(
        reachedPageEnd: true,
        challengeActive: false,
        transitionPending: true,
      ),
      isFalse,
      reason: 'An in-flight page turn must not start another transition.',
    );
  });

  test('streak and seven-day activity use local revision days', () {
    final now = DateTime(2026, 8, 28, 12);
    final progress = UserProgressSnapshot([
      session(id: 'today', day: DateTime(2026, 8, 28), ayahs: 3),
      session(id: 'yesterday', day: DateTime(2026, 8, 27), ayahs: 2),
      session(id: 'before', day: DateTime(2026, 8, 26), ayahs: 1),
      session(id: 'old', day: DateTime(2026, 8, 22), ayahs: 5),
    ]);

    expect(progress.streak(now: now), 3);
    expect(progress.lastSevenDays(now: now), [5, 0, 0, 0, 1, 2, 3]);
    expect(progress.completedToday(now: now), 1);
  });

  test('sessions keep their ayahs; older ones estimate them from words', () {
    final recorded = RevisionSessionRecord(
      id: 'new',
      startedAt: DateTime(2026, 11, 30, 18, 40),
      durationSeconds: 840,
      surahNumber: 2,
      surahName: 'البقرة',
      pageNumber: 3,
      kind: RevisionSessionKind.reading,
      targetWords: 120,
      acceptedWords: 118,
      mistakeCount: 2,
      hintsUsed: 0,
      completed: true,
      ayahCount: 9,
      firstAyah: '2:5',
      lastAyah: '2:13',
      miniTestId: 'run-1',
    );
    final restored = RevisionSessionRecord.fromJson(recorded.toJson());
    expect(restored.ayahs, 9);
    expect(restored.firstAyah, '2:5');
    expect(restored.lastAyah, '2:13');
    expect(restored.miniTestId, 'run-1');

    final legacy = RevisionSessionRecord.fromJson(
      session(id: 'old', day: DateTime(2026, 8, 22), accepted: 50).toJson(),
    );
    expect(legacy.ayahCount, isNull);
    expect(legacy.firstAyah, isNull);
    expect(legacy.ayahs, 4, reason: '50 words at 12.5 words per ayah');
  });

  test('history is capped and a saved plan is retained', () {
    var progress = UserProgressSnapshot.empty.withPlan(
      RevisionPlan(
        startHizb: 1,
        endHizb: 60,
        difficulty: MemorizationDifficulty.easy,
        dailySessions: 1,
        createdAt: DateTime(2026, 8, 1),
      ),
    );
    for (var index = 0; index < 110; index++) {
      progress = progress.add(
        session(id: '$index', day: DateTime(2026, 8, 28)),
      );
    }

    expect(progress.sessions, hasLength(100));
    expect(progress.sessions.first.id, '109');
    expect(progress.activePlan?.endHizb, 60);
  });
}
