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
    this.ayahCount,
    this.firstAyah,
    this.lastAyah,
    this.miniTestId,
  });

  /// Words per ayah across the Warsh mushaf (77,427 / 6,214), used to
  /// estimate ayahs for sessions saved before ayahs were recorded.
  static const averageWordsPerAyah = 12.5;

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

  /// Ayahs recited to their end in this session. Older records have none.
  final int? ayahCount;

  /// The first and last ayah reached, as "surah:ayah".
  final String? firstAyah;
  final String? lastAyah;

  /// Shared by the rounds of one mini test.
  final String? miniTestId;

  /// Ayahs recited, estimated from the words for older records.
  int get ayahs => ayahCount ?? (acceptedWords / averageWordsPerAyah).round();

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
        if (ayahCount != null) 'ayahCount': ayahCount,
        if (firstAyah != null) 'firstAyah': firstAyah,
        if (lastAyah != null) 'lastAyah': lastAyah,
        if (miniTestId != null) 'miniTestId': miniTestId,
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
      ayahCount: json['ayahCount'] as int?,
      firstAyah: json['firstAyah'] as String?,
      lastAyah: json['lastAyah'] as String?,
      miniTestId: json['miniTestId'] as String?,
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
    this.startThumunId,
  });

  final int startHizb;
  final int endHizb;
  final MemorizationDifficulty difficulty;
  final int dailySessions;
  final DateTime createdAt;

  /// The eighth the plan's first test starts from, drawn at random when the
  /// plan is created. Plans saved before it existed start at their first.
  final int? startThumunId;

  int get firstThumunId => (startHizb - 1) * 8 + 1;
  int get lastThumunId => endHizb * 8;
  int get thumunCount => lastThumunId - firstThumunId + 1;

  RevisionPlan withStartThumun(int thumunId) => RevisionPlan(
        startHizb: startHizb,
        endHizb: endHizb,
        difficulty: difficulty,
        dailySessions: dailySessions,
        createdAt: createdAt,
        startThumunId: thumunId.clamp(firstThumunId, lastThumunId),
      );

  /// Draws a random first eighth inside the plan's range.
  RevisionPlan withRandomStart(math.Random random) =>
      withStartThumun(firstThumunId + random.nextInt(thumunCount));

  Map<String, Object?> toJson() => {
        'startHizb': startHizb,
        'endHizb': endHizb,
        'difficulty': difficulty.name,
        'dailySessions': dailySessions,
        'createdAt': createdAt.toIso8601String(),
        if (startThumunId != null) 'startThumunId': startThumunId,
      };

  factory RevisionPlan.fromJson(Map<String, dynamic> json) => RevisionPlan(
        startHizb: json['startHizb'] as int,
        endHizb: json['endHizb'] as int,
        difficulty:
            MemorizationDifficulty.values.byName(json['difficulty'] as String),
        dailySessions: json['dailySessions'] as int,
        createdAt: DateTime.parse(json['createdAt'] as String),
        startThumunId: json['startThumunId'] as int?,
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
    Set<String>? activeDays,
  }) : _activeDays = activeDays;

  static const empty = UserProgressSnapshot(<RevisionSessionRecord>[]);

  final List<RevisionSessionRecord> sessions;
  final RevisionPlan? activePlan;
  final Set<String> revisedWordIds;
  final List<RecitationMistakeRecord> mistakes;
  final Set<String>? _activeDays;

  /// Every local day (yyyy-MM-dd) with at least one session. Stored apart
  /// from [sessions], which keeps only the latest 100, so long streaks and
  /// the best streak survive.
  Set<String> get activeDays => _activeDaysMemo[this] ??= Set.unmodifiable({
        ...?_activeDays,
        for (final session in sessions) dayKey(session.startedAt.toLocal()),
      });

  UserProgressSnapshot _copy({
    List<RevisionSessionRecord>? sessions,
    RevisionPlan? activePlan,
    Set<String>? revisedWordIds,
    List<RecitationMistakeRecord>? mistakes,
    Set<String>? activeDays,
  }) =>
      UserProgressSnapshot(
        sessions ?? this.sessions,
        activePlan: activePlan ?? this.activePlan,
        revisedWordIds: revisedWordIds ?? this.revisedWordIds,
        mistakes: mistakes ?? this.mistakes,
        activeDays: activeDays ?? _activeDays,
      );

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
  int get totalAyahs =>
      sessions.fold(0, (total, session) => total + session.ayahs);
  int get totalMistakeOccurrences =>
      mistakes.fold(0, (total, mistake) => total + mistake.count);
  double get averageAccuracy => sessions.isEmpty
      ? 0
      : sessions.fold<double>(
              0, (total, session) => total + session.accuracyEstimate) /
          sessions.length;

  int streak({DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());
    final memo = _streakMemo[this];
    if (memo != null && memo.$1 == today) return memo.$2;
    final value = _computeStreak(today);
    _streakMemo[this] = (today, value);
    return value;
  }

  int _computeStreak(DateTime today) {
    final days = activeDays;
    if (days.isEmpty) return 0;
    var cursor = days.contains(dayKey(today)) ? today : _previousDay(today);
    var count = 0;
    while (days.contains(dayKey(cursor))) {
      count++;
      cursor = _previousDay(cursor);
    }
    return count;
  }

  /// The longest run of consecutive active days ever recorded.
  int bestStreak() {
    final days = activeDays.map(DateTime.parse).toList()..sort();
    var best = 0;
    var run = 0;
    DateTime? previous;
    for (final day in days) {
      run = previous != null && _previousDay(day) == previous ? run + 1 : 1;
      best = math.max(best, run);
      previous = day;
    }
    return best;
  }

  /// Ayahs recited on each of the last seven days, oldest first.
  List<int> lastSevenDays({DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());
    return List<int>.generate(7, (index) {
      final day = today.subtract(Duration(days: 6 - index));
      return sessions
          .where((session) => _dateOnly(session.startedAt.toLocal()) == day)
          .fold(0, (total, session) => total + session.ayahs);
    });
  }

  UserProgressSnapshot add(RevisionSessionRecord record) {
    final updated = <RevisionSessionRecord>[record, ...sessions];
    return _copy(
      sessions: List.unmodifiable(updated.take(math.min(100, updated.length))),
      activeDays: Set.unmodifiable(
        {...activeDays, dayKey(record.startedAt.toLocal())},
      ),
    );
  }

  UserProgressSnapshot withPlan(RevisionPlan plan) => _copy(activePlan: plan);

  UserProgressSnapshot markRevisedWords(Iterable<String> wordIds) {
    final additions = wordIds
        .where(
            (wordId) => wordId.isNotEmpty && !revisedWordIds.contains(wordId))
        .toSet();
    if (additions.isEmpty) return this;
    return _copy(
      revisedWordIds: Set.unmodifiable({...revisedWordIds, ...additions}),
    );
  }

  UserProgressSnapshot resetRevisedWords(Iterable<String> wordIds) {
    final removed = wordIds.toSet();
    if (removed.isEmpty ||
        revisedWordIds.every((id) => !removed.contains(id))) {
      return this;
    }
    return _copy(
      revisedWordIds: Set.unmodifiable(
        revisedWordIds.where((id) => !removed.contains(id)),
      ),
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
    return _copy(
      mistakes: List.unmodifiable(updated.take(math.min(500, updated.length))),
    );
  }

  UserProgressSnapshot clearMistakes() {
    if (mistakes.isEmpty) return this;
    return _copy(mistakes: const <RecitationMistakeRecord>[]);
  }

  String encode() => jsonEncode({
        'version': 4,
        'activeDays': activeDays.toList()..sort(),
        'activePlan': activePlan?.toJson(),
        'revisedWordIds': revisedWordIds.toList()..sort(),
        'mistakes': mistakes.map((mistake) => mistake.toJson()).toList(),
        'sessions': sessions.map((session) => session.toJson()).toList(),
      });

  factory UserProgressSnapshot.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final version = json['version'];
    if (version is! int || version < 1 || version > 4) {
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
      revisedWordIds: version >= 2
          ? Set.unmodifiable(
              (json['revisedWordIds'] as List<dynamic>? ?? const <dynamic>[])
                  .whereType<String>(),
            )
          : const <String>{},
      // Older schemas have no list; their days come from the saved sessions.
      activeDays: Set.unmodifiable(
        (json['activeDays'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .where((day) => DateTime.tryParse(day) != null),
      ),
      mistakes: version >= 3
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

bool shouldAdvanceRevisionPage({
  required bool reachedPageEnd,
  required bool challengeActive,
  required bool transitionPending,
}) =>
    !challengeActive && !transitionPending && reachedPageEnd;

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

// Snapshots are immutable, so derived values are computed once per snapshot
// (the reader asks for the streak on every rebuild).
final _activeDaysMemo = Expando<Set<String>>('activeDays');
final _streakMemo = Expando<(DateTime, int)>('streak');

// Calendar arithmetic rather than subtracting 24 hours, so a daylight-saving
// change can never skip or repeat a day.
DateTime _previousDay(DateTime day) =>
    DateTime(day.year, day.month, day.day - 1);

/// Local calendar day as yyyy-MM-dd.
String dayKey(DateTime value) => '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

bool hasSameRevisionPlanConfiguration(RevisionPlan left, RevisionPlan right) =>
    left.startHizb == right.startHizb &&
    left.endHizb == right.endHizb &&
    left.difficulty == right.difficulty &&
    left.dailySessions == right.dailySessions;

/// Returns the next eighth for a plan without ever moving backwards.
///
/// A new plan starts at its random [RevisionPlan.startThumunId]. After that
/// every test takes the eighth after the latest one attempted since the plan
/// was created, so the plan always moves on; after the last eighth of the
/// range it continues from the first.
int nextRevisionThumunId({
  required RevisionPlan plan,
  required Iterable<RevisionSessionRecord> sessions,
}) {
  final first = plan.firstThumunId;
  final last = plan.lastThumunId;
  RevisionSessionRecord? latest;
  for (final session in sessions) {
    final thumunId = session.thumunId;
    if (session.kind != RevisionSessionKind.memorization ||
        thumunId == null ||
        session.startedAt.isBefore(plan.createdAt) ||
        thumunId < first ||
        thumunId > last) {
      continue;
    }
    if (latest == null || !session.startedAt.isBefore(latest.startedAt)) {
      latest = session;
    }
  }
  if (latest == null) {
    return (plan.startThumunId ?? first).clamp(first, last);
  }
  final next = latest.thumunId! + 1;
  return next > last ? first : next;
}
