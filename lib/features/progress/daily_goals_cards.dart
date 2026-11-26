import 'package:flutter/material.dart';

import '../../core/progress/daily_goals.dart';

/// Current and best streak, the last seven days and the next milestone.
class StreakCard extends StatelessWidget {
  const StreakCard({super.key, required this.streak});

  final StreakSummary streak;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const flame = Color(0xFFE0782E);
    const dayLetters = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];
    final today = DateTime.now();
    return Container(
      key: const Key('streak-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: dark
              ? [const Color(0xFF3A2614), const Color(0xFF1E1A16)]
              : [const Color(0xFFFFEBD6), const Color(0xFFFFF7EC)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: flame.withValues(alpha: .25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: flame.withValues(alpha: streak.todayActive ? 1 : .18),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.local_fire_department_rounded,
                  size: 32,
                  color: streak.todayActive ? Colors.white : flame,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      streak.current == 0
                          ? 'لا سلسلة بعد'
                          : 'سلسلة ${arabicDays(streak.current)}',
                      key: const Key('current-streak'),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'أفضل سلسلة: ${streak.best == 0 ? '—' : arabicDays(streak.best)}',
                      key: const Key('best-streak'),
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var index = 0; index < 7; index++)
                Expanded(
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: streak.lastSevenDays[index]
                              ? flame
                              : colors.surfaceContainerHighest,
                          border: index == 6
                              ? Border.all(color: flame, width: 2)
                              : null,
                        ),
                        child: streak.lastSevenDays[index]
                            ? const Icon(Icons.check_rounded,
                                size: 16, color: Colors.white)
                            : null,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        index == 6
                            ? 'اليوم'
                            : dayLetters[DateTime(today.year, today.month,
                                        today.day - (6 - index))
                                    .weekday -
                                1],
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              key: const Key('streak-milestone-progress'),
              minHeight: 6,
              value: streak.nextMilestone == 0
                  ? 0
                  : (streak.current / streak.nextMilestone).clamp(0, 1),
              color: flame,
              backgroundColor: flame.withValues(alpha: .15),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            gentleStreakMessage(streak),
            key: const Key('streak-message'),
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
        ],
      ),
    );
  }
}

/// Today's three small challenges with their progress.
class DailyChallengesCard extends StatelessWidget {
  const DailyChallengesCard({super.key, required this.challenges});

  final List<DailyChallenge> challenges;

  static IconData iconFor(DailyChallengeKind kind) => switch (kind) {
        DailyChallengeKind.words => Icons.record_voice_over_rounded,
        DailyChallengeKind.minutes => Icons.timer_outlined,
        DailyChallengeKind.thumunTest => Icons.quiz_outlined,
        DailyChallengeKind.difficultTest => Icons.military_tech_outlined,
        DailyChallengeKind.noHintPage => Icons.visibility_off_outlined,
        DailyChallengeKind.twoPages => Icons.auto_stories_outlined,
      };

  String _progressLabel(DailyChallenge challenge) =>
      challenge.kind == DailyChallengeKind.minutes
          ? '${challenge.progress ~/ 60}/${challenge.target ~/ 60} د'
          : '${challenge.progress.clamp(0, challenge.target)}/${challenge.target}';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final done = challenges.where((challenge) => challenge.done).length;
    return Container(
      key: const Key('daily-challenges-card'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.flag_rounded, color: colors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'تحديات اليوم',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: done == challenges.length
                      ? colors.primary
                      : colors.primaryContainer,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$done/${challenges.length}',
                  key: const Key('daily-challenges-done'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: done == challenges.length
                        ? colors.onPrimary
                        : colors.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            done == challenges.length
                ? 'أتممتها كلها اليوم. بارك الله فيك.'
                : 'تتجدد كل يوم، وكلها في حدود ربع ساعة.',
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          for (final challenge in challenges)
            Padding(
              key: Key('daily-challenge-${challenge.kind.name}'),
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: challenge.done
                          ? colors.primary
                          : colors.primaryContainer.withValues(alpha: .6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      challenge.done
                          ? Icons.check_rounded
                          : iconFor(challenge.kind),
                      size: 20,
                      color: challenge.done
                          ? colors.onPrimary
                          : colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                challenge.title,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  decoration: challenge.done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            Text(
                              _progressLabel(challenge),
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            minHeight: 5,
                            value: challenge.fraction,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          challenge.detail,
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
