import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// A time of day for a revision reminder.
@immutable
class ReminderTime implements Comparable<ReminderTime> {
  const ReminderTime(this.hour, this.minute)
      : assert(hour >= 0 && hour < 24),
        assert(minute >= 0 && minute < 60);

  final int hour;
  final int minute;

  int get minutesOfDay => hour * 60 + minute;

  /// 24-hour clock with Arabic period words: "8:30 مساءً".
  String get arabicLabel {
    final period = hour < 12 ? 'صباحًا' : 'مساءً';
    final twelveHour = hour % 12 == 0 ? 12 : hour % 12;
    return '$twelveHour:${minute.toString().padLeft(2, '0')} $period';
  }

  @override
  int compareTo(ReminderTime other) => minutesOfDay - other.minutesOfDay;

  @override
  bool operator ==(Object other) =>
      other is ReminderTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

/// What the user chose in the revision planner.
@immutable
class ReminderPlan {
  const ReminderPlan({
    this.enabled = false,
    this.times = const [ReminderTime(20, 0)],
    this.weekdays = const {1, 2, 3, 4, 5, 6, 7},
    this.quietAfterRevision = true,
  });

  static const maxTimes = 3;

  final bool enabled;

  /// Up to [maxTimes] times a day, kept sorted.
  final List<ReminderTime> times;

  /// [DateTime.weekday] values: Monday = 1 … Sunday = 7.
  final Set<int> weekdays;

  /// Skip the rest of a day's reminders once the user has revised that day.
  final bool quietAfterRevision;

  bool get isActive => enabled && times.isNotEmpty && weekdays.isNotEmpty;

  ReminderPlan copyWith({
    bool? enabled,
    List<ReminderTime>? times,
    Set<int>? weekdays,
    bool? quietAfterRevision,
  }) =>
      ReminderPlan(
        enabled: enabled ?? this.enabled,
        times: List.unmodifiable(
            ((times ?? this.times).toSet().toList()..sort()).take(maxTimes)),
        weekdays: Set.unmodifiable(weekdays ?? this.weekdays),
        quietAfterRevision: quietAfterRevision ?? this.quietAfterRevision,
      );

  Map<String, Object?> toJson() => {
        'version': 1,
        'enabled': enabled,
        'times': [
          for (final time in times) {'hour': time.hour, 'minute': time.minute}
        ],
        'weekdays': weekdays.toList()..sort(),
        'quietAfterRevision': quietAfterRevision,
      };

  factory ReminderPlan.fromJson(Map<String, dynamic> json) {
    final times = <ReminderTime>[];
    for (final item in json['times'] as List<dynamic>? ?? const []) {
      if (item is! Map) continue;
      final hour = item['hour'];
      final minute = item['minute'];
      if (hour is int && minute is int && hour >= 0 && hour < 24) {
        if (minute >= 0 && minute < 60) times.add(ReminderTime(hour, minute));
      }
    }
    return const ReminderPlan().copyWith(
      enabled: json['enabled'] == true,
      times: times.isEmpty ? null : times,
      weekdays: (json['weekdays'] as List<dynamic>? ?? const [1, 2, 3, 4, 5, 6, 7])
          .whereType<int>()
          .where((day) => day >= 1 && day <= 7)
          .toSet(),
      quietAfterRevision: json['quietAfterRevision'] != false,
    );
  }
}

class ReminderStore {
  ReminderStore([SharedPreferencesAsync? preferences])
      : _preferences = preferences ?? SharedPreferencesAsync();

  static const storageKey = 'reminders.revision_plan.v1';
  final SharedPreferencesAsync _preferences;

  Future<ReminderPlan> load() async {
    try {
      final source = await _preferences.getString(storageKey);
      if (source == null || source.isEmpty) return const ReminderPlan();
      return ReminderPlan.fromJson(jsonDecode(source) as Map<String, dynamic>);
    } catch (_) {
      return const ReminderPlan();
    }
  }

  Future<void> save(ReminderPlan plan) async {
    try {
      await _preferences.setString(storageKey, jsonEncode(plan.toJson()));
    } catch (_) {
      // The schedule still applies for this session.
    }
  }
}

/// Weekdays in the order an Arabic week is shown, starting on Saturday.
const arabicWeekOrder = [6, 7, 1, 2, 3, 4, 5];

String arabicWeekdayName(int weekday) => const {
      1: 'الإثنين',
      2: 'الثلاثاء',
      3: 'الأربعاء',
      4: 'الخميس',
      5: 'الجمعة',
      6: 'السبت',
      7: 'الأحد',
    }[weekday]!;

/// Gentle reminder lines. Every scheduled reminder gets a different one, and
/// the rotation moves on each week, so the same words do not keep returning.
const gentleReminderMessages = [
  'وردك ينتظرك. دقائق قليلة مع القرآن تثبّت ما حفظت.',
  'تذكير لطيف: آية تراجعها اليوم خير من صفحة تؤجلها.',
  'خذ نفسًا هادئًا وافتح صفحتك؛ القليل الدائم يبقى.',
  'حان موعد مراجعتك. ابدأ من حيث توقفت، والله يعينك.',
  'صفحة واحدة الآن تكفي لتبقى سلسلتك حيّة.',
  'ما حفظته أمانة، وأجمل حفظها المراجعة. هل نبدأ؟',
  'استعن بالله وابدأ بالآية التي توقفت عندها.',
  'خمس دقائق من التسميع تصنع فرقًا كبيرًا مع الأيام.',
  'قبل أن ينشغل يومك: لحظات مع وردك تطمئن قلبك.',
  'تقدّمك محفوظ، وصفحتك بانتظارك. نكمل معًا؟',
  'المراجعة اليومية سرّ الحفظ المتين. ابدأ بما تيسّر.',
  'لا يلزم الكثير؛ آيات قليلة بحضور قلب تكفي اليوم.',
  'وقت جميل للتسميع. اختر صفحة وابدأ بهدوء.',
  'كل مراجعة خطوة نحو حفظ أمتن، بإذن الله.',
];

const reminderTitle = 'ثَبِّتْ • وقت المراجعة';

/// One weekly repeating notification: a weekday and a time.
@immutable
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.weekday,
    required this.time,
    required this.firstAt,
    required this.message,
  });

  final int id;
  final int weekday;
  final ReminderTime time;

  /// The first local date-time it fires; it then repeats weekly.
  final DateTime firstAt;
  final String message;
}

/// Pure scheduling decision, kept separate from the plugin so it is testable.
///
/// When [revisedToday] and the plan is quiet after revision, today's later
/// reminders start next week instead, so a user who already revised is not
/// reminded again that day.
List<PlannedReminder> planReminders(
  ReminderPlan plan, {
  required DateTime now,
  bool revisedToday = false,
}) {
  if (!plan.isActive) return const [];
  final week = DateTime.utc(now.year, now.month, now.day)
          .difference(DateTime.utc(2024))
          .inDays ~/
      7;
  final planned = <PlannedReminder>[];
  for (final weekday in arabicWeekOrder.where(plan.weekdays.contains)) {
    for (var slot = 0; slot < plan.times.length; slot++) {
      final time = plan.times[slot];
      final daysAhead = (weekday - now.weekday) % 7;
      var first = DateTime(
          now.year, now.month, now.day + daysAhead, time.hour, time.minute);
      final today = daysAhead == 0;
      if (!first.isAfter(now) ||
          (today && revisedToday && plan.quietAfterRevision)) {
        first = DateTime(first.year, first.month, first.day + 7, time.hour,
            time.minute);
      }
      final id = weekday * 10 + slot;
      planned.add(PlannedReminder(
        id: id,
        weekday: weekday,
        time: time,
        firstAt: first,
        message: gentleReminderMessages[
            (week * 3 + weekday * ReminderPlan.maxTimes + slot) %
                gentleReminderMessages.length],
      ));
    }
  }
  return List.unmodifiable(planned);
}

/// Schedules the planned reminders as local notifications.
abstract class ReminderScheduler {
  /// Asks for notification permission; true when granted.
  Future<bool> requestPermission();

  /// Replaces all scheduled reminders with [plan].
  Future<void> apply(ReminderPlan plan, {bool revisedToday = false});

  /// Shows one reminder now so the user can preview it.
  Future<void> showPreview(String message);
}

/// Used in tests and on platforms without notifications.
class NoopReminderScheduler implements ReminderScheduler {
  const NoopReminderScheduler();
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<void> apply(ReminderPlan plan, {bool revisedToday = false}) async {}
  @override
  Future<void> showPreview(String message) async {}
}

class LocalNotificationReminderScheduler implements ReminderScheduler {
  LocalNotificationReminderScheduler([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _channelId = 'revision_reminders';
  static const _previewId = 999;
  final FlutterLocalNotificationsPlugin _plugin;
  Future<bool>? _ready;

  Future<bool> _initialize() => _ready ??= () async {
        try {
          tz_data.initializeTimeZones();
          try {
            final zone = await FlutterTimezone.getLocalTimezone();
            tz.setLocalLocation(tz.getLocation(zone.identifier));
          } catch (_) {
            // Keep UTC-based scheduling relative to the device offset below.
          }
          await _plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('ic_stat_thabbit'),
              iOS: DarwinInitializationSettings(
                requestAlertPermission: false,
                requestBadgePermission: false,
                requestSoundPermission: false,
              ),
            ),
          );
          return true;
        } catch (_) {
          _ready = null;
          return false;
        }
      }();

  NotificationDetails _details(String message) => NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'تذكير المراجعة',
          channelDescription: 'تذكيرات لطيفة في الأوقات التي تختارها.',
          styleInformation: BigTextStyleInformation(message),
        ),
        iOS: const DarwinNotificationDetails(),
      );

  @override
  Future<bool> requestPermission() async {
    if (!await _initialize()) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                    IOSFlutterLocalNotificationsPlugin>()
                ?.requestPermissions(alert: true, sound: true) ??
            false;
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin>()
                ?.requestNotificationsPermission() ??
            false;
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<void> apply(ReminderPlan plan, {bool revisedToday = false}) async {
    if (!await _initialize()) return;
    try {
      // Reminder ids are weekday * 10 + slot; clear every possible one.
      for (var weekday = 1; weekday <= 7; weekday++) {
        for (var slot = 0; slot < ReminderPlan.maxTimes; slot++) {
          await _plugin.cancel(id: weekday * 10 + slot);
        }
      }
      for (final reminder in planReminders(plan,
          now: DateTime.now(), revisedToday: revisedToday)) {
        final first = reminder.firstAt;
        await _plugin.zonedSchedule(
          id: reminder.id,
          title: reminderTitle,
          body: reminder.message,
          scheduledDate: tz.TZDateTime(tz.local, first.year, first.month,
              first.day, first.hour, first.minute),
          notificationDetails: _details(reminder.message),
          // Inexact keeps the app free of the exact-alarm permission; a few
          // minutes of drift is fine for a gentle reminder.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      }
    } catch (_) {
      // Reminders are optional; the app keeps working without them.
    }
  }

  @override
  Future<void> showPreview(String message) async {
    if (!await _initialize()) return;
    try {
      await _plugin.show(
        id: _previewId,
        title: reminderTitle,
        body: message,
        notificationDetails: _details(message),
      );
    } catch (_) {}
  }
}
