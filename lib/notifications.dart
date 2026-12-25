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
        onDidReceiveNotificationResponse: (_) => onOpen?.call(),
      );
      _ready = true;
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
          payload: b.id,
        );
      }
    } catch (e) {
      debugPrint('could not schedule reminder: $e');
    }
  }

  static Future<void> cancelFor(Booking b) async {
    if (kIsWeb || !_ready) return;
    try {
      final base = _base(b.id);
      await _plugin.cancel(base);
      await _plugin.cancel(base + 1);
    } catch (e) {
      debugPrint('could not cancel reminder: $e');
    }
  }
}
