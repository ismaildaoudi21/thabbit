part of '../../main.dart';

/// The first and last ayah of a mushaf page, as "surah:ayah".
typedef _PageAyahRange = ({String first, String last})? Function(
  int pageNumber,
);

/// What the mistakes log hands back: the cleared progress, or the mistake
/// to open in the mushaf.
class _MistakesOutcome {
  const _MistakesOutcome({this.updated, this.walk});

  final UserProgressSnapshot? updated;
  final _MistakeWalk? walk;
}

/// Ayahs revised in each surah: an ayah counts once all its words are.
List<int> _revisedAyahsBySurah(WarshQuranPack quran, Set<String> revised) => [
      for (final surah in quran.surahs)
        surah.ayahs
            .where((ayah) =>
                ayah.words.isNotEmpty &&
                ayah.words.every((word) => revised.contains(word.id)))
            .length,
    ];

(int, int)? _parseAyahKey(String? key) {
  if (key == null) return null;
  final parts = key.split(':');
  if (parts.length != 2) return null;
  final surah = int.tryParse(parts[0]);
  final ayah = int.tryParse(parts[1]);
  return surah == null || ayah == null ? null : (surah, ayah);
}

int _compareAyahs((int, int) a, (int, int) b) =>
    a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2;

String _surahName(WarshQuranPack quran, int number) =>
    number >= 1 && number <= quran.surahs.length
        ? quran.surahs[number - 1].nameArabic
        : '$number';

/// "البقرة 1–40", "البقرة 6", or "الفاتحة 7 – البقرة 5".
String _ayahRangeLabel(
    WarshQuranPack quran, (int, int) first, (int, int) last) {
  if (first.$1 == last.$1) {
    final name = _surahName(quran, first.$1);
    return first.$2 == last.$2
        ? '$name ${first.$2}'
        : '$name ${first.$2}–${last.$2}';
  }
  return '${_surahName(quran, first.$1)} ${first.$2} – ${_surahName(quran, last.$1)} ${last.$2}';
}

String _mistakesLabel(int count) => switch (count) {
      0 => 'بلا أخطاء',
      1 => 'خطأ واحد',
      2 => 'خطآن',
      >= 3 && <= 10 => '$count أخطاء',
      _ => '$count خطأ',
    };

String _roundsLabel(int count) => switch (count) {
      1 => 'جولة واحدة',
      2 => 'جولتان',
      >= 3 && <= 10 => '$count جولات',
      _ => '$count جولة',
    };

String _minutesShort(int seconds) => '${math.max(1, (seconds / 60).round())} د';

String _clock(DateTime time) {
  final local = time.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

const _weekdayLetters = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];

const _weekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

/// "اليوم", "أمس" or "الثلاثاء 24/11".
String _dayLabel(DateTime time, DateTime now) {
  final local = time.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final today = DateTime(now.year, now.month, now.day);
  final difference = today.difference(day).inDays;
  if (difference == 0) return 'اليوم';
  if (difference == 1) return 'أمس';
  return '${_weekdays[local.weekday - 1]} ${local.day}/${local.month}';
}

enum _SittingKind { reading, planTest, miniTest }

/// Sessions recited one after another: pages read in a row, or the rounds
/// of one mini test. The history shows one line for each.
class _Sitting {
  _Sitting(this.kind, RevisionSessionRecord first) : sessions = [first];

  final _SittingKind kind;

  /// Oldest first.
  final List<RevisionSessionRecord> sessions;

  DateTime get start => sessions.first.startedAt;
  DateTime get end => sessions.last.startedAt
      .add(Duration(seconds: sessions.last.durationSeconds));
  int get seconds =>
      sessions.fold(0, (total, session) => total + session.durationSeconds);
  int get ayahs => sessions.fold(0, (total, session) => total + session.ayahs);
  int get mistakes =>
      sessions.fold(0, (total, session) => total + session.mistakeCount);
}

_SittingKind _sittingKind(RevisionSessionRecord session) =>
    session.miniTestId != null
        ? _SittingKind.miniTest
        : session.kind == RevisionSessionKind.memorization
            ? _SittingKind.planTest
            : _SittingKind.reading;

/// Groups [sessions] (newest first, as saved) into sittings, newest first.
List<_Sitting> _sittingsOf(List<RevisionSessionRecord> sessions) {
  final sittings = <_Sitting>[];
  final ordered = sessions.toList()
    ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  for (final session in ordered) {
    final kind = _sittingKind(session);
    final last = sittings.isEmpty ? null : sittings.last;
    final sameDay = last != null &&
        dayKey(last.end.toLocal()) == dayKey(session.startedAt.toLocal());
    final joins = last != null &&
        last.kind == kind &&
        sameDay &&
        switch (kind) {
          _SittingKind.miniTest =>
            last.sessions.last.miniTestId == session.miniTestId,
          _SittingKind.reading =>
            session.startedAt.difference(last.end).inMinutes <= 10,
          _SittingKind.planTest => false,
        };
    if (joins) {
      last.sessions.add(session);
    } else {
      sittings.add(_Sitting(kind, session));
    }
  }
  return sittings.reversed.toList(growable: false);
}

class _ProgressDashboard extends StatefulWidget {
  const _ProgressDashboard({
    required this.progress,
    required this.quran,
    required this.pageAyahRange,
    required this.onResetSurah,
    required this.onClearMistakes,
  });

  final UserProgressSnapshot progress;
  final WarshQuranPack quran;
  final _PageAyahRange pageAyahRange;
  final Future<UserProgressSnapshot> Function(int surahNumber) onResetSurah;
  final Future<UserProgressSnapshot> Function() onClearMistakes;

  @override
  State<_ProgressDashboard> createState() => _ProgressDashboardState();
}

class _ProgressDashboardState extends State<_ProgressDashboard> {
  late UserProgressSnapshot _progress = widget.progress;
  late List<int> _revisedBySurah =
      _revisedAyahsBySurah(widget.quran, _progress.revisedWordIds);

  WarshQuranPack get quran => widget.quran;

  void _update(UserProgressSnapshot updated) => setState(() {
        _progress = updated;
        _revisedBySurah =
            _revisedAyahsBySurah(widget.quran, updated.revisedWordIds);
      });

  /// The ayah range a session covered; older sessions fall back on their page.
  ((int, int), (int, int))? _sessionRange(RevisionSessionRecord session) {
    var first = _parseAyahKey(session.firstAyah);
    var last = _parseAyahKey(session.lastAyah);
    if (first == null || last == null) {
      final page = widget.pageAyahRange(session.pageNumber);
      first = _parseAyahKey(page?.first);
      last = _parseAyahKey(page?.last);
    }
    return first == null || last == null ? null : (first, last);
  }

  String? _sittingRange(_Sitting sitting) {
    (int, int)? first;
    (int, int)? last;
    for (final session in sitting.sessions) {
      final range = _sessionRange(session);
      if (range == null) continue;
      if (first == null || _compareAyahs(range.$1, first) < 0) first = range.$1;
      if (last == null || _compareAyahs(range.$2, last) > 0) last = range.$2;
    }
    return first == null || last == null
        ? null
        : _ayahRangeLabel(quran, first, last);
  }

  int _miniTestPoints(_Sitting sitting) {
    var combo = 0;
    var points = 0;
    for (final session in sitting.sessions) {
      final result = MiniTestRoundResult(
        ayahs: session.ayahs,
        words: session.targetWords,
        mistakes: session.mistakeCount,
        hints: session.hintsUsed,
      );
      combo = result.flawless ? combo + 1 : 0;
      points += miniTestRoundPoints(result, combo: combo);
    }
    return points;
  }

  ({IconData icon, String title, String detail}) _describe(_Sitting sitting) {
    final range = _sittingRange(sitting);
    switch (sitting.kind) {
      case _SittingKind.reading:
        return (
          icon: Icons.mic_rounded,
          title: range == null ? 'تسميع' : 'تسميع · $range',
          detail: '${_ayahCountLabel(sitting.ayahs)} · '
              '${_minutesShort(sitting.seconds)} · '
              '${_mistakesLabel(sitting.mistakes)}',
        );
      case _SittingKind.planTest:
        final session = sitting.sessions.single;
        return (
          icon: Icons.route_rounded,
          title: range == null ? 'اختبار ثُمن' : 'اختبار ثُمن · $range',
          detail: [
            if (session.difficulty case final difficulty?)
              difficulty.arabicLabel,
            '${session.score}٪',
            _minutesShort(session.durationSeconds),
            if (!session.completed) 'لم يكتمل',
          ].join(' · '),
        );
      case _SittingKind.miniTest:
        final rounds = [
          for (final session in sitting.sessions)
            if (_sessionRange(session) case final range?)
              _ayahRangeLabel(quran, range.$1, range.$2),
        ];
        return (
          icon: Icons.bolt_rounded,
          title: 'اختبار قصير · ${_roundsLabel(sitting.sessions.length)}',
          detail: [
            if (rounds.isNotEmpty) rounds.join('، '),
            '${_miniTestPoints(sitting)} نقطة',
          ].join(' · '),
        );
    }
  }

  Future<void> _openMistakes() async {
    final outcome = await Navigator.of(context).push<_MistakesOutcome>(
      MaterialPageRoute(
        builder: (context) => _MistakeHistoryPage(
          quran: quran,
          mistakes: _progress.mistakes,
          onClearMistakes: widget.onClearMistakes,
        ),
      ),
    );
    if (!mounted || outcome == null) return;
    if (outcome.walk != null) {
      Navigator.of(context).pop(outcome.walk);
      return;
    }
    if (outcome.updated case final updated?) _update(updated);
  }

  Future<void> _openSurahProgress() async {
    final updated = await Navigator.of(context).push<UserProgressSnapshot>(
      MaterialPageRoute(
        builder: (context) => _SurahRevisionProgressPage(
          quran: quran,
          progress: _progress,
          onResetSurah: widget.onResetSurah,
        ),
      ),
    );
    if (updated != null && mounted) _update(updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final today = dayKey(now);
    final todaySessions = _progress.sessions
        .where((session) => dayKey(session.startedAt.toLocal()) == today)
        .toList(growable: false);
    final ayahsToday =
        todaySessions.fold<int>(0, (total, session) => total + session.ayahs);
    final secondsToday = todaySessions.fold<int>(
        0, (total, session) => total + session.durationSeconds);
    final activity = _progress.lastSevenDays(now: now);
    final maxActivity = math.max(1, activity.fold<int>(0, math.max));
    final revisedAyahs = _revisedBySurah.fold<int>(0, (a, b) => a + b);
    final recentSurahs = <int>[];
    for (final session in _progress.sessions) {
      if (!recentSurahs.contains(session.surahNumber) &&
          session.surahNumber >= 1 &&
          session.surahNumber <= quran.surahs.length &&
          _revisedBySurah[session.surahNumber - 1] > 0) {
        recentSurahs.add(session.surahNumber);
      }
      if (recentSurahs.length == 3) break;
    }
    final sittings = _sittingsOf(_progress.sessions).take(15).toList();
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: scheme.outlineVariant),
    );

    Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, top: 6),
          child: Text(
            text,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
        );

    final historyChildren = <Widget>[];
    String? currentDay;
    var group = <Widget>[];
    void flush() {
      if (group.isEmpty) return;
      historyChildren.add(Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: scheme.surfaceContainerLowest,
        shape: cardShape,
        clipBehavior: Clip.antiAlias,
        child: Column(children: group),
      ));
      group = <Widget>[];
    }

    for (final sitting in sittings) {
      final day = _dayLabel(sitting.start, now);
      if (day != currentDay) {
        flush();
        currentDay = day;
        historyChildren.add(Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(6, 12, 6, 6),
          child: Text(
            day,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ));
      }
      final described = _describe(sitting);
      if (group.isNotEmpty) {
        group.add(Divider(height: 1, color: scheme.outlineVariant));
      }
      group.add(ListTile(
        leading: CircleAvatar(
          backgroundColor: sitting.kind == _SittingKind.miniTest
              ? scheme.primary
              : scheme.primaryContainer,
          foregroundColor: sitting.kind == _SittingKind.miniTest
              ? scheme.onPrimary
              : scheme.onPrimaryContainer,
          child: Icon(described.icon, size: 20),
        ),
        title: Text(
          described.title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(described.detail),
        trailing: Text(
          _clock(sitting.start),
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
        ),
      ));
    }
    flush();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تقدمي')),
        body: ListView(
          key: const Key('progress-dashboard-list'),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            Text(
              'كل البيانات محفوظة على هذا الجهاز فقط.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 12),
            StreakCard(streak: streakSummary(_progress)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _StatTile(
                    key: const Key('stat-ayahs-today'),
                    icon: Icons.menu_book_rounded,
                    value: '$ayahsToday',
                    label: 'آيات اليوم',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatTile(
                    icon: Icons.timer_outlined,
                    value: '${(secondsToday / 60).round()}',
                    label: 'دقائق اليوم',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatTile(
                    icon: Icons.workspace_premium_outlined,
                    value: '${_progress.completedChallenges}',
                    label: 'اختبارات مكتملة',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DailyChallengesCard(challenges: dailyChallengesFor(_progress)),
            const SizedBox(height: 12),
            if (_progress.activePlan case final plan?) ...[
              Card(
                key: const Key('active-revision-plan-card'),
                margin: EdgeInsets.zero,
                elevation: 0,
                color: scheme.surfaceContainerLowest,
                shape: cardShape,
                child: ListTile(
                  leading: const Icon(Icons.route_outlined),
                  title: Text(
                    'خطة المراجعة: من الحزب ${_arabicNumber(plan.startHizb)} إلى ${_arabicNumber(plan.endHizb)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'اختبار ثُمن • ${plan.difficulty.arabicLabel} • هدف اليوم ${_arabicNumber(_progress.completedToday())}/${_arabicNumber(plan.dailySessions)}',
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Card(
              key: const Key('surah-revision-progress-button'),
              margin: EdgeInsets.zero,
              elevation: 0,
              color: scheme.surfaceContainerLowest,
              shape: cardShape,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _openSurahProgress,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'مراجعة السور',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            'كل السور',
                            style: TextStyle(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              color: scheme.primary),
                        ],
                      ),
                      Text(
                        '$revisedAyahs من ${quran.ayahCount} آية في المصحف',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                      for (final number in recentSurahs) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _surahName(quran, number),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              '${_revisedBySurah[number - 1]} من ${_ayahCountLabel(quran.surahs[number - 1].ayahCount)}',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: _revisedBySurah[number - 1] /
                                quran.surahs[number - 1].ayahCount,
                            minHeight: 7,
                            backgroundColor: scheme.surfaceContainerHighest,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            sectionTitle('آيات آخر 7 أيام'),
            const SizedBox(height: 8),
            Semantics(
              label:
                  'آيات كل يوم من آخر سبعة أيام: ${activity.map((value) => '$value').join('، ')}',
              child: SizedBox(
                key: const Key('weekly-progress-chart'),
                height: 96,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var index = 0; index < activity.length; index++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                activity[index] == 0
                                    ? ''
                                    : '${activity[index]}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                height: math.max(
                                    5.0, 56.0 * activity[index] / maxActivity),
                                decoration: BoxDecoration(
                                  color: activity[index] == 0
                                      ? scheme.surfaceContainerHighest
                                      : scheme.primary,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                index == 6
                                    ? 'اليوم'
                                    : index == 5
                                        ? 'أمس'
                                        : _weekdayLetters[now
                                                .subtract(
                                                    Duration(days: 6 - index))
                                                .weekday -
                                            1],
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              key: const Key('mistakes-log-button'),
              margin: EdgeInsets.zero,
              elevation: 0,
              color: theme.brightness == Brightness.dark
                  ? const Color(0xFF2A1A19)
                  : const Color(0xFFFFF6F4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: theme.brightness == Brightness.dark
                      ? const Color(0xFF5A2D29)
                      : const Color(0xFFEBC7C1),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                leading: CircleAvatar(
                  backgroundColor: theme.brightness == Brightness.dark
                      ? const Color(0xFF4A2422)
                      : const Color(0xFFF8DCD8),
                  foregroundColor: theme.brightness == Brightness.dark
                      ? const Color(0xFFFF9388)
                      : const Color(0xFF9B3D35),
                  child: const Icon(Icons.error_outline_rounded),
                ),
                title: const Text(
                  'سجل الأخطاء',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  _progress.mistakes.isEmpty
                      ? 'لا توجد أخطاء مؤكدة محفوظة بعد'
                      : '${_mistakeCountLabel(_progress.totalMistakeOccurrences)} في ${_placesLabel(_progress.mistakes.length)} · اضغط لتنتقل إليها',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _openMistakes,
              ),
            ),
            const SizedBox(height: 10),
            sectionTitle('سجل الجلسات'),
            if (sittings.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  'ابدأ التسميع أو الاختبار لتظهر جلساتك هنا.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              Column(
                key: const Key('recent-progress-sessions'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: historyChildren,
              ),
            const SizedBox(height: 14),
            Text(
              'النتائج مؤشرات للمراجعة مبنية على مطابقة النص، وليست حكماً على التجويد.',
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// "خطأ واحد", "خطآن", "5 أخطاء", "12 خطأ".
String _mistakeCountLabel(int count) =>
    count == 0 ? 'لا أخطاء' : _mistakesLabel(count);

/// "موضع واحد", "موضعين", "5 مواضع", "12 موضعًا".
String _placesLabel(int count) => switch (count) {
      1 => 'موضع واحد',
      2 => 'موضعين',
      >= 3 && <= 10 => '$count مواضع',
      _ => '$count موضعًا',
    };

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: scheme.primary, size: 20),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _MistakeHistoryPage extends StatefulWidget {
  const _MistakeHistoryPage({
    required this.quran,
    required this.mistakes,
    required this.onClearMistakes,
  });

  final WarshQuranPack quran;
  final List<RecitationMistakeRecord> mistakes;
  final Future<UserProgressSnapshot> Function() onClearMistakes;

  @override
  State<_MistakeHistoryPage> createState() => _MistakeHistoryPageState();
}

class _MistakeHistoryPageState extends State<_MistakeHistoryPage> {
  /// The surah the list is filtered to; null shows them all.
  int? _surah;

  /// Mushaf order: surah, ayah, then the word's place in the ayah.
  late final List<RecitationMistakeRecord> _ordered = widget.mistakes.toList()
    ..sort((a, b) {
      final bySurah = a.surahNumber.compareTo(b.surahNumber);
      if (bySurah != 0) return bySurah;
      final byAyah = a.ayahNumber.compareTo(b.ayahNumber);
      return byAyah != 0 ? byAyah : a.wordPosition.compareTo(b.wordPosition);
    });

  Future<void> _confirmClear() async {
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مسح سجل الأخطاء؟'),
        content: const Text(
          'سيُحذف سجل الأخطاء فقط. لن يتأثر تقدم المراجعة أو سجل الجلسات.',
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: const Key('confirm-reset-mistakes'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('مسح'),
          ),
        ],
      ),
    );
    if (shouldClear != true || !mounted) return;
    final updated = await widget.onClearMistakes();
    if (mounted) Navigator.pop(context, _MistakesOutcome(updated: updated));
  }

  String _lastTime(DateTime timestamp) {
    final day = _dayLabel(timestamp, DateTime.now());
    return day == 'اليوم' ? 'اليوم ${_clock(timestamp)}' : day;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final shown = _surah == null
        ? _ordered
        : _ordered.where((mistake) => mistake.surahNumber == _surah).toList();
    final surahs = <int, int>{};
    for (final mistake in _ordered) {
      surahs[mistake.surahNumber] = (surahs[mistake.surahNumber] ?? 0) + 1;
    }
    final total = _ordered.fold<int>(0, (sum, mistake) => sum + mistake.count);
    final script = MushafScriptSetting.current;

    final children = <Widget>[];
    int? groupSurah;
    var rows = <Widget>[];
    void flush() {
      if (rows.isEmpty) return;
      children.add(Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: rows),
      ));
      rows = <Widget>[];
    }

    for (var index = 0; index < shown.length; index++) {
      final mistake = shown[index];
      if (mistake.surahNumber != groupSurah) {
        flush();
        groupSurah = mistake.surahNumber;
        children.add(Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(6, 14, 6, 6),
          child: Text(
            'سورة ${_surahName(widget.quran, mistake.surahNumber)}',
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ));
      }
      if (rows.isNotEmpty) {
        rows.add(Divider(height: 1, color: scheme.outlineVariant));
      }
      final walkIndex = index;
      rows.add(InkWell(
        key: Key('mistake-${mistake.wordId}'),
        onTap: () => Navigator.pop(
          context,
          _MistakesOutcome(walk: _MistakeWalk(shown, walkIndex)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 10, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      script.text(mistake.wordDisplay),
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: script.fontFamily,
                        fontSize: 25 * script.fontScale,
                        height: script.lineHeight + .35,
                        color: isDark
                            ? const Color(0xFFFF9388)
                            : const Color(0xFF9B3D35),
                      ),
                    ),
                    Text(
                      'الآية ${mistake.ayahNumber} · آخر مرة ${_lastTime(mistake.lastOccurredAt)}',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: mistake.count > 1
                      ? (isDark
                          ? const Color(0xFF4A2422)
                          : const Color(0xFFF8DCD8))
                      : scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _timesLabel(mistake.count),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: mistake.count > 1
                        ? (isDark
                            ? const Color(0xFFFFB4AB)
                            : const Color(0xFF8A3029))
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: scheme.outline),
            ],
          ),
        ),
      ));
    }
    flush();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل الأخطاء'),
          actions: [
            if (_ordered.isNotEmpty)
              TextButton(
                key: const Key('reset-mistakes-button'),
                onPressed: _confirmClear,
                style: TextButton.styleFrom(
                  foregroundColor: isDark
                      ? const Color(0xFFFF9388)
                      : const Color(0xFFA3362E),
                ),
                child: const Text('مسح'),
              ),
          ],
        ),
        body: _ordered.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'لا توجد أخطاء مؤكدة محفوظة بعد.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                key: const Key('mistakes-history-list'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  Text(
                    '${_mistakeCountLabel(total)} في ${_placesLabel(_ordered.length)}. اضغط على أي خطأ لتنتقل إليه في المصحف.',
                    style: const TextStyle(fontSize: 14.5),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 50,
                    child: FilledButton.icon(
                      key: const Key('mistakes-walk-all'),
                      onPressed: () => Navigator.pop(
                        context,
                        _MistakesOutcome(walk: _MistakeWalk(shown, 0)),
                      ),
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text(
                        'راجع أخطاءك واحدًا واحدًا',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  if (surahs.length > 1) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('الكل'),
                          selected: _surah == null,
                          onSelected: (_) => setState(() => _surah = null),
                        ),
                        for (final entry in surahs.entries)
                          ChoiceChip(
                            key: Key('mistakes-filter-${entry.key}'),
                            label: Text(
                              '${_surahName(widget.quran, entry.key)} · ${entry.value}',
                            ),
                            selected: _surah == entry.key,
                            onSelected: (_) =>
                                setState(() => _surah = entry.key),
                          ),
                      ],
                    ),
                  ],
                  ...children,
                  const SizedBox(height: 14),
                  Text(
                    'النتائج للمراجعة، مبنية على مطابقة النص، وليست حكمًا على التجويد.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _SurahRevisionProgressPage extends StatefulWidget {
  const _SurahRevisionProgressPage({
    required this.quran,
    required this.progress,
    required this.onResetSurah,
  });

  final WarshQuranPack quran;
  final UserProgressSnapshot progress;
  final Future<UserProgressSnapshot> Function(int surahNumber) onResetSurah;

  @override
  State<_SurahRevisionProgressPage> createState() =>
      _SurahRevisionProgressPageState();
}

class _SurahRevisionProgressPageState
    extends State<_SurahRevisionProgressPage> {
  late UserProgressSnapshot _progress = widget.progress;
  late List<int> _revised =
      _revisedAyahsBySurah(widget.quran, _progress.revisedWordIds);
  late List<bool> _started = _startedSurahs(_progress.revisedWordIds);
  bool _changed = false;

  /// Surahs with at least one revised word.
  List<bool> _startedSurahs(Set<String> revised) => [
        for (final surah in widget.quran.surahs)
          surah.ayahs.any(
              (ayah) => ayah.words.any((word) => revised.contains(word.id))),
      ];

  Future<void> _confirmReset(QuranSurah surah) async {
    final shouldReset = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('إعادة تقدم سورة ${surah.nameArabic}؟'),
        content: const Text(
          'سيُمسح تقدم هذه السورة فقط. لن يُحذف سجل جلسات المراجعة.',
          textDirection: TextDirection.rtl,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            key: Key('confirm-reset-surah-${surah.number}'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('إعادة'),
          ),
        ],
      ),
    );
    if (shouldReset != true) return;
    final updated = await widget.onResetSurah(surah.number);
    if (!mounted) return;
    setState(() {
      _progress = updated;
      _revised = _revisedAyahsBySurah(widget.quran, updated.revisedWordIds);
      _started = _startedSurahs(updated.revisedWordIds);
      _changed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope<UserProgressSnapshot>(
        canPop: !_changed,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) Navigator.of(context).pop(_progress);
        },
        child: Scaffold(
          appBar: AppBar(title: const Text('مراجعة السور')),
          body: ListView.separated(
            key: const Key('surah-revision-progress-list'),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            itemCount: widget.quran.surahs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final surah = widget.quran.surahs[index];
              final revised = _revised[index];
              final completion =
                  surah.ayahCount == 0 ? 0.0 : revised / surah.ayahCount;
              final percentage = (completion * 100).round();
              return Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: scheme.surfaceContainerLowest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 7, 8, 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 17,
                            backgroundColor: scheme.secondaryContainer,
                            child: Text(
                              '${surah.number}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'سورة ${surah.nameArabic}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  revised > 0
                                      ? '$revised من ${_ayahCountLabel(surah.ayahCount)} • $percentage٪'
                                      : _started[index]
                                          ? 'بدأت مراجعتها • لم تكتمل آية بعد'
                                          : 'لم تبدأ مراجعتها بعد • ${_ayahCountLabel(surah.ayahCount)}',
                                  key: Key(
                                    'surah-revision-label-${surah.number}',
                                  ),
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            key: Key('reset-surah-progress-${surah.number}'),
                            tooltip: 'إعادة تقدم السورة',
                            onPressed: _started[index]
                                ? () => _confirmReset(surah)
                                : null,
                            icon: const Icon(Icons.restart_alt_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          key: Key('surah-revision-progress-${surah.number}'),
                          value: completion,
                          minHeight: 6,
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
