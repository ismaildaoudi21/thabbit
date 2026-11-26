import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/reminders/revision_reminders.dart';

/// Lets the user choose when to receive gentle revision reminders.
class ReminderPlannerScreen extends StatefulWidget {
  const ReminderPlannerScreen({
    super.key,
    required this.scheduler,
    required this.store,
    this.revisedToday = false,
  });

  final ReminderScheduler scheduler;
  final ReminderStore store;
  final bool revisedToday;

  @override
  State<ReminderPlannerScreen> createState() => _ReminderPlannerScreenState();
}

class _ReminderPlannerScreenState extends State<ReminderPlannerScreen> {
  ReminderPlan? _plan;
  bool _busy = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final plan = await widget.store.load();
    if (mounted) setState(() => _plan = plan);
  }

  Future<void> _update(ReminderPlan plan) async {
    setState(() {
      _plan = plan;
      _notice = null;
    });
    await widget.store.save(plan);
    await widget.scheduler.apply(plan, revisedToday: widget.revisedToday);
  }

  Future<void> _setEnabled(bool enabled) async {
    final plan = _plan!;
    if (!enabled) {
      await _update(plan.copyWith(enabled: false));
      return;
    }
    setState(() => _busy = true);
    final granted = await widget.scheduler.requestPermission();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!granted) {
      setState(() => _notice =
          'لم يُسمح بالإشعارات. فعّلها لتطبيق ثَبِّتْ من إعدادات الهاتف ثم أعد المحاولة.');
      return;
    }
    await _update(plan.copyWith(enabled: true));
  }

  Future<void> _pickTime({int? replace}) async {
    final plan = _plan!;
    final initial = replace == null
        ? const TimeOfDay(hour: 20, minute: 0)
        : TimeOfDay(
            hour: plan.times[replace].hour,
            minute: plan.times[replace].minute,
          );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: 'وقت التذكير',
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final times = [...plan.times];
    final time = ReminderTime(picked.hour, picked.minute);
    if (replace == null) {
      times.add(time);
    } else {
      times[replace] = time;
    }
    await _update(plan.copyWith(times: times));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final plan = _plan;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        key: const Key('reminder-planner-screen'),
        appBar: AppBar(
          centerTitle: true,
          title: const Text(
            'تذكير المراجعة',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: plan == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [
                          colors.primaryContainer.withValues(alpha: .8),
                          colors.secondaryContainer.withValues(alpha: .5),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.notifications_active_rounded,
                            size: 36, color: colors.primary),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Text(
                            'اختر متى يذكّرك ثَبِّتْ بوردك، وستصلك في كل مرة رسالة لطيفة مختلفة.',
                            style: TextStyle(height: 1.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      key: const Key('reminders-enabled'),
                      secondary: const Icon(Icons.alarm_rounded),
                      title: const Text(
                        'تفعيل التذكير',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(plan.enabled
                          ? 'التذكيرات مفعّلة'
                          : 'لن تصلك تذكيرات حتى تفعّلها'),
                      value: plan.enabled,
                      onChanged: _busy ? null : _setEnabled,
                    ),
                  ),
                  if (_notice != null)
                    Container(
                      key: const Key('reminders-permission-notice'),
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        _notice!,
                        style: TextStyle(color: colors.onErrorContainer),
                      ),
                    ),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: plan.enabled ? 1 : .45,
                    child: IgnorePointer(
                      ignoring: !plan.enabled,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 18),
                          const Text(
                            'الأوقات',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var index = 0;
                                  index < plan.times.length;
                                  index++)
                                InputChip(
                                  key: Key('reminder-time-$index'),
                                  avatar: const Icon(Icons.schedule_rounded,
                                      size: 18),
                                  label: Text(plan.times[index].arabicLabel),
                                  onPressed: () => _pickTime(replace: index),
                                  onDeleted: plan.times.length > 1
                                      ? () => _update(plan.copyWith(
                                          times: [...plan.times]
                                            ..removeAt(index)))
                                      : null,
                                ),
                              if (plan.times.length < ReminderPlan.maxTimes)
                                ActionChip(
                                  key: const Key('add-reminder-time'),
                                  avatar: const Icon(Icons.add_rounded,
                                      size: 18),
                                  label: const Text('إضافة وقت'),
                                  onPressed: _pickTime,
                                ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'الأيام',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final weekday in arabicWeekOrder)
                                FilterChip(
                                  key: Key('reminder-day-$weekday'),
                                  label: Text(arabicWeekdayName(weekday)),
                                  selected: plan.weekdays.contains(weekday),
                                  onSelected: (selected) => _update(
                                    plan.copyWith(
                                      weekdays: selected
                                          ? {...plan.weekdays, weekday}
                                          : ({...plan.weekdays}
                                            ..remove(weekday)),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (plan.weekdays.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text('اختر يومًا واحدًا على الأقل.'),
                            ),
                          const SizedBox(height: 14),
                          Material(
                            color: colors.surfaceContainerLow,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: SwitchListTile(
                              key: const Key('reminders-quiet-after-revision'),
                              secondary: const Icon(Icons.bedtime_outlined),
                              title: const Text('لا تذكّرني إذا راجعت ذلك اليوم'),
                              subtitle: const Text(
                                  'تتوقف تذكيرات اليوم بعد أول مراجعة.'),
                              value: plan.quietAfterRevision,
                              onChanged: (value) => _update(
                                  plan.copyWith(quietAfterRevision: value)),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'التذكيرات القادمة',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          ..._upcoming(plan, colors),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            key: const Key('preview-reminder'),
                            onPressed: () => widget.scheduler.showPreview(
                              gentleReminderMessages[DateTime.now().minute %
                                  gentleReminderMessages.length],
                            ),
                            icon: const Icon(Icons.send_rounded),
                            label: const Text('إرسال تذكير تجريبي الآن'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'التذكيرات محلية على هاتفك: لا يُرسل أي شيء إلى خادم.',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                  ),
                ],
              ),
      ),
    );
  }

  List<Widget> _upcoming(ReminderPlan plan, ColorScheme colors) {
    final planned = planReminders(
      plan.copyWith(enabled: true),
      now: DateTime.now(),
      revisedToday: widget.revisedToday,
    ).toList()
      ..sort((a, b) => a.firstAt.compareTo(b.firstAt));
    if (planned.isEmpty) {
      return const [Text('لا توجد تذكيرات مجدولة.')];
    }
    return [
      for (final reminder in planned.take(3))
        Container(
          key: Key('upcoming-reminder-${reminder.id}'),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border:
                Border.all(color: colors.outlineVariant.withValues(alpha: .5)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.notifications_none_rounded, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${arabicWeekdayName(reminder.weekday)} • ${reminder.time.arabicLabel}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(reminder.message,
                        style: const TextStyle(fontSize: 13, height: 1.6)),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }
}
