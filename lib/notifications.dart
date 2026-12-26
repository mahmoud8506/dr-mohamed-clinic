import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

/// Reminders that fire with the app closed.
///
/// They are scheduled on her own phone when she books, so they work offline.
/// What they cannot do: follow a change the clinic makes later. Until the data
/// is shared between phones (Turso, a later phase) her phone only knows what
/// it was told at booking time.
class ClinicNotifications {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Set by the app so tapping a reminder lands on her visits.
  static void Function()? onOpen;

  /// Set by the app so tapping the backup reminder opens the backup screen.
  static void Function()? onBackup;

  /// The backup reminder has its own id, away from the per-booking ids.
  static const int _backupId = 990017;

  static Future<void> init() async {
    if (kIsWeb || _ready) return;
    try {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Africa/Cairo'));
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (res) {
          if (res.payload == 'backup') {
            onBackup?.call();
          } else {
            onOpen?.call();
          }
        },
      );
      // Tapped while the app was closed: the launch details carry the payload.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true && launch?.notificationResponse?.payload == 'backup') {
        onBackup?.call();
      }
      _ready = true;
      onReady?.call();
    } catch (e) {
      debugPrint('notifications unavailable: $e');
    }
  }

  /// Asked at the moment she confirms a booking, not at start-up.
  static Future<bool> ensurePermission() async {
    if (kIsWeb || !_ready) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission();
      return granted ?? false;
    } catch (e) {
      debugPrint('notification permission failed: $e');
      return false;
    }
  }

  static int _base(String bookingId) => bookingId.hashCode & 0x7fffffff;

  /// Called once the plugin is ready, so a reminder saved earlier can be put
  /// back on a fresh install.
  static void Function()? onReady;

  static const NotificationDetails _backupDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'clinic_backup',
      'النسخة الاحتياطية',
      channelDescription: 'تنبيه بموعد نسخة بيانات العيادة',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'clinic_reminders',
      'تذكير المواعيد',
      channelDescription: 'تذكير قبل الموعد بيوم وقبلها بساعتين',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  /// A day before, and two hours before. Times already past are skipped.
  static Future<void> scheduleFor(Booking b, ClinicInfo c) async {
    if (kIsWeb || !_ready) return;
    if (b.day.isEmpty || b.time.isEmpty) return;
    await cancelFor(b);
    try {
      final d = parseDay(b.day);
      final m = minutesOf(b.time);
      final at = tz.TZDateTime(tz.local, d.year, d.month, d.day, m ~/ 60, m % 60);
      final now = tz.TZDateTime.now(tz.local);
      final base = _base(b.id);
      final when = '${dayLabel(d)} الساعة ${timeLabel(b.time)}';
      final dayBefore = at.subtract(const Duration(days: 1));
      if (dayBefore.isAfter(now)) {
        await _plugin.zonedSchedule(
          base,
          'موعدك بكرة',
          '${c.name}: $when - رقم الحجز ${b.ref}',
          dayBefore,
          _details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          payload: b.id,
        );
      }
      final twoHours = at.subtract(const Duration(hours: 2));
      if (twoHours.isAfter(now)) {
        await _plugin.zonedSchedule(
          base + 1,
          'موعدك بعد ساعتين',
          '$when - رقم الحجز ${b.ref}',
          twoHours,
          _details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
          payload: b.id,
        );
      }
    } catch (e) {
      debugPrint('could not schedule reminder: $e');
    }
  }

  /// Ten minutes past her appointment, the desk is told she has not arrived.
  ///
  /// It is put on the desk's own phone when the booking is confirmed, and taken
  /// off the moment she is marked as arrived, in the room, done or cancelled.
  /// Nothing runs in the background: Android fires it, and if the phone is off
  /// at that minute the red «متأخرة» on her card is the fallback.
  static Future<void> scheduleLate(Booking b, ClinicInfo c) async {
    if (kIsWeb || !_ready) return;
    if (b.day.isEmpty || b.time.isEmpty) return;
    try {
      final d = parseDay(b.day);
      final m = minutesOf(b.time);
      final at = tz.TZDateTime(tz.local, d.year, d.month, d.day, m ~/ 60, m % 60)
          .add(const Duration(minutes: 10));
      if (!at.isAfter(tz.TZDateTime.now(tz.local))) return;
      await _plugin.zonedSchedule(
        _base(b.id) + 2,
        'موعد متأخر',
        '${b.patientName} - ${timeLabel(b.time)} ما وصلتش: سجّلي وصولها أو ألغي الموعد',
        at,
        _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: b.id,
      );
    } catch (e) {
      debugPrint('could not schedule the late alert: $e');
    }
  }

  /// The backup reminder the backup screen promises: a notification at the
  /// chosen time, daily, weekly or monthly, that opens the backup screen.
  static Future<void> scheduleBackup(String freq, String time) async {
    if (kIsWeb || !_ready) return;
    try {
      await _plugin.cancel(_backupId);
      if (freq == 'off' || freq.isEmpty) return;
      final parts = time.split(':');
      final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 21;
      final minute = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
      final now = tz.TZDateTime.now(tz.local);
      var first = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
      if (!first.isAfter(now)) first = first.add(const Duration(days: 1));
      final match = switch (freq) {
        'daily' => DateTimeComponents.time,
        'weekly' => DateTimeComponents.dayOfWeekAndTime,
        'monthly' => DateTimeComponents.dayOfMonthAndTime,
        _ => null,
      };
      if (match == null) return;
      await _plugin.zonedSchedule(
        _backupId,
        'نسخة احتياطية',
        'وقت نسخة بيانات العيادة - افتح النسخ الاحتياطي واختار درايف أو واتساب',
        first,
        _backupDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: match,
        payload: 'backup',
      );
    } catch (e) {
      debugPrint('could not schedule backup reminder: $e');
    }
  }

  static Future<void> cancelFor(Booking b) async {
    if (kIsWeb || !_ready) return;
    try {
      final base = _base(b.id);
      await _plugin.cancel(base);
      await _plugin.cancel(base + 1);
      await _plugin.cancel(base + 2);
    } catch (e) {
      debugPrint('could not cancel reminder: $e');
    }
  }
}
