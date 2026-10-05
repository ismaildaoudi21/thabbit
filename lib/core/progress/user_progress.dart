import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

enum RevisionSessionKind { reading, memorization }

enum MemorizationDifficulty { easy, medium, difficult }

extension MemorizationDifficultyLabels on MemorizationDifficulty {
  String get arabicLabel => switch (this) {
        MemorizationDifficulty.easy => 'سهل',
        MemorizationDifficulty.medium => 'متوسط',
        MemorizationDifficulty.difficult => 'صعب',
      };
}

class RevisionSessionRecord {
  const RevisionSessionRecord({
    required this.id,
    required this.startedAt,
    required this.durationSeconds,
    required this.surahNumber,
    required this.surahName,
    required this.pageNumber,
    required this.kind,
    required this.targetWords,
    required this.acceptedWords,
    required this.mistakeCount,
    required this.hintsUsed,
    required this.completed,
    this.difficulty,
    this.thumunId,
  });

  final String id;
  final DateTime startedAt;
  final int durationSeconds;
  final int surahNumber;
  final String surahName;
  final int pageNumber;
  final RevisionSessionKind kind;
  final MemorizationDifficulty? difficulty;
  final int? thumunId;
  final int targetWords;
  final int acceptedWords;
  final int mistakeCount;
  final int hintsUsed;
  final bool completed;

  double get completion =>
      targetWords <= 0 ? 0 : (acceptedWords / targetWords).clamp(0, 1);

  /// A practice indicator, not a tajwid or recitation-quality grade.
  double get accuracyEstimate {
    final evidence = acceptedWords + mistakeCount + hintsUsed;
    return evidence == 0 ? 0 : acceptedWords / evidence;
  }

  int get score => ((completion * .7 + accuracyEstimate * .3) * 100)
      .round()
      .clamp(0, 100)
      .toInt();

  Map<String, Object?> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'durationSeconds': durationSeconds,
        'surahNumber': surahNumber,
        'surahName': surahName,
        'pageNumber': pageNumber,
        'kind': kind.name,
        'difficulty': difficulty?.name,
        'thumunId': thumunId,
        'targetWords': targetWords,
        'acceptedWords': acceptedWords,
        'mistakeCount': mistakeCount,
        'hintsUsed': hintsUsed,
        'completed': completed,
      };

  factory RevisionSessionRecord.fromJson(Map<String, dynamic> json) {
    return RevisionSessionRecord(
      id: json['id'] as String,
      startedAt: DateTime.parse(json['startedAt'] as String),
      durationSeconds: json['durationSeconds'] as int,
      surahNumber: json['surahNumber'] as int,
      surahName: json['surahName'] as String,
      pageNumber: json['pageNumber'] as int,
      kind: RevisionSessionKind.values.byName(json['kind'] as String),
      difficulty: switch (json['difficulty']) {
        final String value => MemorizationDifficulty.values.byName(value),
        _ => null,
      },
      thumunId: json['thumunId'] as int?,
      targetWords: json['targetWords'] as int,
      acceptedWords: json['acceptedWords'] as int,
      mistakeCount: json['mistakeCount'] as int,
      hintsUsed: json['hintsUsed'] as int,
      completed: json['completed'] as bool,
    );
  }
}

class RevisionPlan {
  const RevisionPlan({
    required this.startHizb,
    required this.endHizb,
    required this.difficulty,
    required this.dailySessions,
    required this.createdAt,
  });

  final int startHizb;
  final int endHizb;
  final MemorizationDifficulty difficulty;
  final int dailySessions;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
        'startHizb': startHizb,
        'endHizb': endHizb,
        'difficulty': difficulty.name,
        'dailySessions': dailySessions,
        'createdAt': createdAt.toIso8601String(),
      };

  factory RevisionPlan.fromJson(Map<String, dynamic> json) => RevisionPlan(
        startHizb: json['startHizb'] as int,
        endHizb: json['endHizb'] as int,
        difficulty:
            MemorizationDifficulty.values.byName(json['difficulty'] as String),
        dailySessions: json['dailySessions'] as int,
        createdAt: DateTime.parse(json['createdAt'] as String),
      );
}

class RecitationMistakeRecord {
  const RecitationMistakeRecord({
    required this.wordId,
    required this.surahNumber,
    required this.ayahNumber,
    required this.wordPosition,
    required this.pageNumber,
    required this.wordDisplay,
    required this.count,
    required this.lastOccurredAt,
  });

  final String wordId;
  final int surahNumber;
  final int ayahNumber;
  final int wordPosition;
  final int pageNumber;
  final String wordDisplay;
  final int count;
  final DateTime lastOccurredAt;

  RecitationMistakeRecord register(DateTime occurredAt) =>
      RecitationMistakeRecord(
        wordId: wordId,
        surahNumber: surahNumber,
        ayahNumber: ayahNumber,
        wordPosition: wordPosition,
        pageNumber: pageNumber,
        wordDisplay: wordDisplay,
        count: count + 1,
        lastOccurredAt: occurredAt,
      );

  Map<String, Object?> toJson() => {
        'wordId': wordId,
        'surahNumber': surahNumber,
        'ayahNumber': ayahNumber,
        'wordPosition': wordPosition,
        'pageNumber': pageNumber,
        'wordDisplay': wordDisplay,
        'count': count,
        'lastOccurredAt': lastOccurredAt.toIso8601String(),
      };

  factory RecitationMistakeRecord.fromJson(Map<String, dynamic> json) =>
      RecitationMistakeRecord(
        wordId: json['wordId'] as String,
        surahNumber: json['surahNumber'] as int,
        ayahNumber: json['ayahNumber'] as int,
        wordPosition: json['wordPosition'] as int,
        pageNumber: json['pageNumber'] as int,
        wordDisplay: json['wordDisplay'] as String,
        count: json['count'] as int,
        lastOccurredAt: DateTime.parse(json['lastOccurredAt'] as String),
      );
}

class UserProgressSnapshot {
  const UserProgressSnapshot(
    this.sessions, {
    this.activePlan,
    this.revisedWordIds = const <String>{},
    this.mistakes = const <RecitationMistakeRecord>[],
  });

  static const empty = UserProgressSnapshot(<RevisionSessionRecord>[]);

  final List<RevisionSessionRecord> sessions;
  final RevisionPlan? activePlan;
  final Set<String> revisedWordIds;
  final List<RecitationMistakeRecord> mistakes;

  int get sessionCount => sessions.length;
  int get completedChallenges => sessions
      .where((session) =>
          session.kind == RevisionSessionKind.memorization && session.completed)
      .length;

  int completedToday({DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());
    return sessions
        .where((session) =>
            session.kind == RevisionSessionKind.memorization &&
            session.completed &&
            _dateOnly(session.startedAt.toLocal()) == today)
        .length;
  }

  int get totalSeconds =>
      sessions.fold(0, (total, session) => total + session.durationSeconds);
  int get totalAcceptedWords =>
      sessions.fold(0, (total, session) => total + session.acceptedWords);
  int get totalMistakeOccurrences =>
      mistakes.fold(0, (total, mistake) => total + mistake.count);
  double get averageAccuracy => sessions.isEmpty
      ? 0
      : sessions.fold<double>(
              0, (total, session) => total + session.accuracyEstimate) /
          sessions.length;

  int streak({DateTime? now}) {
    if (sessions.isEmpty) return 0;
    final today = _dateOnly(now ?? DateTime.now());
    final activeDays = sessions
        .map((session) => _dateOnly(session.startedAt.toLocal()))
        .toSet();
    var cursor = activeDays.contains(today)
        ? today
        : today.subtract(const Duration(days: 1));
    var count = 0;
    while (activeDays.contains(cursor)) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  List<int> lastSevenDays({DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());
    return List<int>.generate(7, (index) {
      final day = today.subtract(Duration(days: 6 - index));
      return sessions
          .where((session) => _dateOnly(session.startedAt.toLocal()) == day)
          .fold(0, (total, session) => total + session.acceptedWords);
    });
  }

  UserProgressSnapshot add(RevisionSessionRecord record) {
    final updated = <RevisionSessionRecord>[record, ...sessions];
    return UserProgressSnapshot(
      List.unmodifiable(updated.take(math.min(100, updated.length))),
      activePlan: activePlan,
      revisedWordIds: revisedWordIds,
      mistakes: mistakes,
    );
  }

  UserProgressSnapshot withPlan(RevisionPlan plan) => UserProgressSnapshot(
        sessions,
        activePlan: plan,
        revisedWordIds: revisedWordIds,
        mistakes: mistakes,
      );

  UserProgressSnapshot markRevisedWords(Iterable<String> wordIds) {
    final additions = wordIds
        .where(
            (wordId) => wordId.isNotEmpty && !revisedWordIds.contains(wordId))
        .toSet();
    if (additions.isEmpty) return this;
    return UserProgressSnapshot(
      sessions,
      activePlan: activePlan,
      revisedWordIds: Set.unmodifiable({...revisedWordIds, ...additions}),
      mistakes: mistakes,
    );
  }

  UserProgressSnapshot resetRevisedWords(Iterable<String> wordIds) {
    final removed = wordIds.toSet();
    if (removed.isEmpty ||
        revisedWordIds.every((id) => !removed.contains(id))) {
      return this;
    }
    return UserProgressSnapshot(
      sessions,
      activePlan: activePlan,
      revisedWordIds: Set.unmodifiable(
        revisedWordIds.where((id) => !removed.contains(id)),
      ),
      mistakes: mistakes,
    );
  }

  UserProgressSnapshot recordMistake({
    required String wordId,
    required int surahNumber,
    required int ayahNumber,
    required int wordPosition,
    required int pageNumber,
    required String wordDisplay,
    DateTime? occurredAt,
  }) {
    if (wordId.isEmpty) return this;
    final timestamp = occurredAt ?? DateTime.now();
    RecitationMistakeRecord? existing;
    for (final mistake in mistakes) {
      if (mistake.wordId == wordId) {
        existing = mistake;
        break;
      }
    }
    final occurrence = existing?.register(timestamp) ??
        RecitationMistakeRecord(
          wordId: wordId,
          surahNumber: surahNumber,
          ayahNumber: ayahNumber,
          wordPosition: wordPosition,
          pageNumber: pageNumber,
          wordDisplay: wordDisplay,
          count: 1,
          lastOccurredAt: timestamp,
        );
    final updated = <RecitationMistakeRecord>[
      occurrence,
      ...mistakes.where((mistake) => mistake.wordId != wordId),
    ];
    return UserProgressSnapshot(
      sessions,
      activePlan: activePlan,
      revisedWordIds: revisedWordIds,
      mistakes: List.unmodifiable(updated.take(math.min(500, updated.length))),
    );
  }

  UserProgressSnapshot clearMistakes() {
    if (mistakes.isEmpty) return this;
    return UserProgressSnapshot(
      sessions,
      activePlan: activePlan,
      revisedWordIds: revisedWordIds,
    );
  }

  String encode() => jsonEncode({
        'version': 3,
        'activePlan': activePlan?.toJson(),
        'revisedWordIds': revisedWordIds.toList()..sort(),
        'mistakes': mistakes.map((mistake) => mistake.toJson()).toList(),
        'sessions': sessions.map((session) => session.toJson()).toList(),
      });

  factory UserProgressSnapshot.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final version = json['version'];
    if (version != 1 && version != 2 && version != 3) {
      throw const FormatException('Unsupported progress schema.');
    }
    return UserProgressSnapshot(
      List.unmodifiable(
        (json['sessions'] as List<dynamic>).map(
          (item) => RevisionSessionRecord.fromJson(
            item as Map<String, dynamic>,
          ),
        ),
      ),
      activePlan: switch (json['activePlan']) {
        final Map<String, dynamic> value => RevisionPlan.fromJson(value),
        _ => null,
      },
      revisedWordIds: version == 2 || version == 3
          ? Set.unmodifiable(
              (json['revisedWordIds'] as List<dynamic>? ?? const <dynamic>[])
                  .whereType<String>(),
            )
          : const <String>{},
      mistakes: version == 3
          ? List.unmodifiable(
              (json['mistakes'] as List<dynamic>? ?? const <dynamic>[]).map(
                (item) => RecitationMistakeRecord.fromJson(
                  item as Map<String, dynamic>,
                ),
              ),
            )
          : const <RecitationMistakeRecord>[],
    );
  }
}

class UserProgressStore {
  UserProgressStore(this._preferences);

  static const _storageKey = 'progress.revision_sessions.v1';
  final SharedPreferencesAsync _preferences;

  Future<UserProgressSnapshot> load() async {
    final source = await _preferences.getString(_storageKey);
    if (source == null || source.isEmpty) return UserProgressSnapshot.empty;
    try {
      return UserProgressSnapshot.decode(source);
    } catch (_) {
      return UserProgressSnapshot.empty;
    }
  }

  Future<void> save(UserProgressSnapshot progress) =>
      _preferences.setString(_storageKey, progress.encode());
}

bool shouldAdvanceCompletedRevisionPage({
  required Set<int> previouslyAccepted,
  required Set<int> currentlyAccepted,
  required int pageWordCount,
  required bool challengeActive,
  required bool transitionPending,
}) =>
    !challengeActive &&
    !transitionPending &&
    pageWordCount > 0 &&
    currentlyAccepted.length == pageWordCount &&
    currentlyAccepted.any((index) => !previouslyAccepted.contains(index));

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

bool hasSameRevisionPlanConfiguration(RevisionPlan left, RevisionPlan right) =>
    left.startHizb == right.startHizb &&
    left.endHizb == right.endHizb &&
    left.difficulty == right.difficulty &&
    left.dailySessions == right.dailySessions;

/// Returns the next eighth for a plan without ever moving backwards.
///
/// A newly configured plan begins at its first eighth. Reopening the same
/// plan continues after the greatest eighth already attempted since that
/// plan was created. At the end of the selected range it remains at the last
/// eighth until the user explicitly creates or changes the plan.
int nextRevisionThumunId({
  required RevisionPlan plan,
  required Iterable<RevisionSessionRecord> sessions,
}) {
  final first = (plan.startHizb - 1) * 8 + 1;
  final last = plan.endHizb * 8;
  var greatestAttempt = first - 1;
  for (final session in sessions) {
    final thumunId = session.thumunId;
    if (session.kind != RevisionSessionKind.memorization ||
        thumunId == null ||
        session.startedAt.isBefore(plan.createdAt) ||
        thumunId < first ||
        thumunId > last) {
      continue;
    }
    greatestAttempt = math.max(greatestAttempt, thumunId);
  }
  return greatestAttempt < first ? first : math.min(last, greatestAttempt + 1);
}
