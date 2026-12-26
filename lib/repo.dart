import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'backup_io.dart' if (dart.library.html) 'backup_web.dart' as backup;
import 'booking_pdf.dart';
import 'ticket_image.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'db/db.dart';
import 'models.dart';
import 'notifications.dart';

/// The single data door of the app.
///
/// Everything the screens need goes through here, and here everything is
/// local SQLite. A remote (Turso behind a Cloudflare Worker) store plugs in
/// beside it later: rows already carry id / updated_at / deleted so a sync can
/// diff instead of re-uploading.
/// One line in the doctor's patients list.
class PatientRow {
  PatientRow({
    required this.name,
    required this.phone,
    required this.visits,
    required this.upcoming,
    required this.lastDay,
    this.fileNo,
  });

  String name;
  final String phone;
  int visits;
  int upcoming;
  String lastDay;

  /// Her file number: handed out once when the record is created, never reused.
  int? fileNo;
}

/// One line of the appointment change log.
class LogRow {
  LogRow({required this.patientName, required this.action, required this.detail, required this.actor, required this.at});
  final String patientName;
  final String action;
  final String detail;
  final String actor;
  final String at;

  String get actionLabel => switch (action) {
        'created' => 'حجز جديد',
        'accepted' => 'تأكيد',
        'declined' => 'رفض',
        'cancelled' => 'إلغاء',
        'reschedule' => 'طلب تعديل',
        'reschedule_ok' => 'تم نقل الموعد',
        'reschedule_no' => 'رفض النقل',
        'arrived' => 'تسجيل وصول',
        'in_room' => 'دخلت حجرة الكشف',
        'completed' => 'تمت الزيارة',
        'edited' => 'تعديل الزيارة',
        'note' => 'ملاحظة طبيب',
        'walkin' => 'حجز سريع',
        'queue' => 'تغيير الدور',
        _ => action,
      };
}

/// The clinic's own numbers, computed from its bookings.
class ClinicStats {
  ClinicStats({
    required this.noShowRate,
    required this.noShows,
    required this.pastTotal,
    required this.avgWaitMin,
    required this.busiest,
    required this.completed,
  });
  final int noShowRate;
  final int noShows;
  final int pastTotal;
  final int avgWaitMin;
  final List<MapEntry<int, int>> busiest;
  final int completed;
}

class AppRepo extends ChangeNotifier {
  late Database _db;

  ClinicInfo clinic = ClinicInfo();
  WorkingSchedule schedule = WorkingSchedule();
  List<VisitType> visitTypes = [];
  List<Booking> bookings = [];
  List<AppNotification> notifications = [];
  Patient? patient;
  bool doctorIn = false;

  /// 'doctor' or 'secretary' once someone signed in to the clinic side.
  String staffRole = 'doctor';

  /// The name of the person signed in, when the clinic gave one, so the change
  /// log says who did it and not only which role.
  String staffName = '';
  List<StaffUser> staff = [];

  /// Backup preference: 'off', 'daily', 'weekly' or 'monthly', plus the time he
  /// picked. Off by default - never a schedule he did not set.
  String backupFreq = 'off';
  String backupTime = '21:00';

  bool get isSecretary => doctorIn && staffRole == 'secretary';

  /// What a secretary may see, decided here and nowhere else.
  ///
  /// A secretary runs the desk: arrivals, the queue, times, contact details
  /// and the state of every booking. She does not see a price, a total in
  /// money, a medical note or a patient's login. Screens ask these getters
  /// instead of testing the role themselves, so a new screen cannot quietly
  /// hand her a figure or a password.
  bool get canSeeMoney => !isSecretary;
  bool get canSeeMedicalNotes => !isSecretary;
  bool get canSeePatientLogin => !isSecretary;
  bool ready = false;

  /// Set when start-up failed, so the shell can say so instead of spinning.
  String? initError;
  bool doctorPassIsDefault = false;

  /// File number per phone, read from the patient records.
  Map<String, int> _fileNos = {};

  /// Login per phone: the username and the stored hash, so the doctor can see
  /// who has a login and whether the password is still the default one.
  Map<String, Map<String, String>> _logins = {};

  /// The password every patient starts with, until she changes it.
  static const String defaultPatientPass = '1234';

  /// The same value for the screens, which hold the repository instance.
  String get defaultPass => defaultPatientPass;

  /// The phone a guest booked with, so "مواعيدي" works without an account.
  String guestPhone = '';

  String get activePhone => patient?.phone ?? guestPhone;

  Future<void> init() async {
    try {
      await _init();
    } catch (e, st) {
      initError = e.toString();
      debugPrint('start-up failed: $e\n$st');
    }
    notifyListeners();
  }

  Future<void> _init() async {
    _db = await Db.open();
    await _loadSettings();
    await _loadVisitTypes();
    await _repairSeededDefaults();
    await _loadBookings();
    await _loadFileNos();
    await _repairPatientLogins();
    await _repairBookingRefs();
    await _loadNotifications();
    await loadSyncSettings();
    final phone = await _getSetting('patient_phone');
    if (phone != null && phone.isNotEmpty) {
      final rows = await _db.query('patients', where: 'phone = ? AND deleted = 0', whereArgs: [phone], limit: 1);
      if (rows.isNotEmpty) {
        patient = Patient(
          id: rows.first['id'] as String,
          name: (rows.first['name'] ?? '') as String,
          phone: phone,
        );
      }
    }
    final session = await _getSetting('doctor_session');
    if (session != null && session.isNotEmpty) {
      doctorIn = true;
      staffRole = session == 'secretary' ? 'secretary' : 'doctor';
    }
    doctorPassIsDefault = await _isDefaultDoctorPass();
    guestPhone = (await _getSetting('guest_phone')) ?? '';
    ready = true;
    await rescheduleBackup();
  }

  // ---------------------------------------------------------------- settings

  Future<String?> _getSetting(String key) async {
    final rows = await _db.query('settings', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> _setSetting(String key, String value) async {
    await _db.insert(
      'settings',
      {'key': key, 'value': value, 'updated_at': nowIso(), 'deleted': 0},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> _loadSettings() async {
    final bk = await _getSetting('backup');
    if (bk != null && bk.isNotEmpty) {
      try {
        final m = Map<String, Object?>.from(jsonDecode(bk) as Map);
        backupFreq = (m['freq'] ?? 'off') as String;
        backupTime = (m['time'] ?? '21:00') as String;
      } catch (e) {
        debugPrint('backup setting unreadable: $e');
      }
    }
    final st = await _getSetting('staff');
    if (st != null && st.isNotEmpty) {
      try {
        final list = jsonDecode(st) as List;
        staff = list.map((e) => StaffUser.fromJson(Map<String, Object?>.from(e as Map))).toList();
      } catch (e) {
        debugPrint('staff list unreadable: $e');
      }
    }
    final c = await _getSetting('clinic');
    if (c != null && c.isNotEmpty) {
      clinic = ClinicInfo.fromJson(Map<String, Object?>.from(jsonDecode(c) as Map));
    }
    final s = await _getSetting('schedule');
    if (s != null && s.isNotEmpty) {
      schedule = WorkingSchedule.fromJson(Map<String, Object?>.from(jsonDecode(s) as Map));
    }
  }

  /// One-time repair of values the first seed got wrong, so a phone that
  /// already installed an earlier build ends up with the same text and the
  /// same "no price set yet" state as a fresh install.
  Future<void> _repairSeededDefaults() async {
    if (await _getSetting('repair_v1') == '1') return;

    if (clinic.title2.contains('تأكيد الإنجاب')) {
      clinic.title2 = 'إستشاري تأخر الإنجاب و الحقن المجهري';
      await _setSetting('clinic', jsonEncode(clinic.toJson()));
    }

    const seeded = {'vt-kashf': 300, 'vt-eada': 200, 'vt-haml': 250, 'vt-tabwid': 250};
    var untouched = 0;
    for (final e in seeded.entries) {
      final match = visitTypes.where((v) => v.id == e.key).toList();
      if (match.isNotEmpty && match.first.price == e.value) untouched++;
    }
    if (untouched == seeded.length) {
      for (final id in seeded.keys) {
        await _db.update('visit_types', {'price': null, 'updated_at': nowIso()}, where: 'id = ?', whereArgs: [id]);
      }
      await _loadVisitTypes();
    }
    await _setSetting('repair_v1', '1');
  }

  /// A woman whose booking was confirmed before logins existed has no
  /// password at all, so she could not get in with 1234. Open the default
  /// login for her. A record with no confirmed booking - a request still
  /// waiting, or one declined - gets nothing. A record that already carries
  /// a password is left exactly as it is.
  Future<void> _repairPatientLogins() async {
    if (await _getSetting('repair_logins_v1') == '1') return;
    const confirmed = [stAccepted, stArrived, stInRoom, stCompleted];
    final rows = await _db.query('patients', where: 'deleted = 0');
    for (final r in rows) {
      final hash = ((r['pass_hash'] ?? '') as String);
      final phone = (r['phone'] ?? '') as String;
      if (phone.isEmpty) continue;
      // A record that only holds the hash of the default password: the
      // password is known, so keep it in the readable form.
      if (hash == Db.hashPass(defaultPatientPass)) {
        await _db.update('patients', {'pass_text': defaultPatientPass, 'pass_hash': '', 'updated_at': nowIso()},
            where: 'id = ?', whereArgs: [r['id']]);
        continue;
      }
      if (hash.isNotEmpty) continue;
      final seen = await _db.query('bookings',
          where: 'patient_phone = ? AND deleted = 0 AND status IN (?, ?, ?, ?)',
          whereArgs: [phone, ...confirmed],
          limit: 1);
      if (seen.isEmpty) continue;
      final user = ((r['username'] ?? '') as String).isEmpty ? phone : (r['username'] as String);
      await _db.update(
        'patients',
        {'username': user, 'pass_text': defaultPatientPass, 'pass_hash': '', 'updated_at': nowIso()},
        where: 'id = ?',
        whereArgs: [r['id']],
      );
    }
    await _loadLogins();
    await _setSetting('repair_logins_v1', '1');
  }

  Future<void> saveClinic(ClinicInfo c) async {
    clinic = c;
    await _setSetting('clinic', jsonEncode(c.toJson()));
    notifyListeners();
  }

  Future<void> saveSchedule(WorkingSchedule s) async {
    schedule = s;
    _slotsCache.clear();
    await _setSetting('schedule', jsonEncode(s.toJson()));
    notifyListeners();
  }

  /// Flip the switch on screen first, then write it. A failed write puts it
  /// back and says so, instead of making the doctor wait on the database.
  Future<void> setPaused(bool paused) async {
    final was = schedule.paused;
    schedule.paused = paused;
    notifyListeners();
    try {
      await _setSetting('schedule', jsonEncode(schedule.toJson()));
    } catch (e) {
      schedule.paused = was;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> toggleOffDay(String day) async {
    if (schedule.offDays.contains(day)) {
      schedule.offDays.remove(day);
    } else {
      schedule.offDays.add(day);
    }
    await saveSchedule(schedule);
  }

  // ------------------------------------------------------------- visit types

  Future<void> _loadVisitTypes() async {
    final rows = await _db.query('visit_types', where: 'deleted = 0', orderBy: 'sort ASC');
    visitTypes = rows.map(VisitType.fromRow).toList();
  }

  List<VisitType> get activeVisitTypes => visitTypes.where((t) => t.active).toList();

  Future<void> saveVisitType(VisitType t) async {
    await _db.insert('visit_types', t.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    await _loadVisitTypes();
    notifyListeners();
  }

  Future<void> deleteVisitType(String id) async {
    await _db.update(
      'visit_types',
      {'deleted': 1, 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [id],
    );
    await _loadVisitTypes();
    notifyListeners();
  }

  Future<VisitType?> visitTypeById(String id) async {
    for (final t in visitTypes) {
      if (t.id == id) return t;
    }
    return null;
  }

  // ---------------------------------------------------------------- bookings

  Future<void> _loadBookings() async {
    final rows = await _db.query('bookings', where: 'deleted = 0', orderBy: 'day ASC, time ASC');
    bookings = rows.map(Booking.fromRow).toList();
    // Any change to the bookings invalidates the slot cache.
    _slotsCache.clear();
  }

  Future<void> _reloadBookings() async {
    await _loadBookings();
    notifyListeners();
  }

  // ------------------------------------------------------- patient file ids

  Future<void> _loadFileNos() async {
    final rows = await _db.query('patients', where: 'deleted = 0');
    final map = <String, int>{};
    for (final r in rows) {
      final no = r['file_no'] as int?;
      final phone = (r['phone'] ?? '') as String;
      if (no != null && phone.isNotEmpty) map[phone] = no;
    }
    _fileNos = map;
  }

  Future<void> _loadLogins() async {
    final rows = await _db.query('patients', where: 'deleted = 0');
    final map = <String, Map<String, String>>{};
    for (final r in rows) {
      final phone = (r['phone'] ?? '') as String;
      if (phone.isEmpty) continue;
      map[phone] = {
        'username': (r['username'] ?? '') as String,
        'text': (r['pass_text'] ?? '') as String,
        'hash': (r['pass_hash'] ?? '') as String,
      };
    }
    _logins = map;
  }

  /// Her username: the mobile number unless the doctor changed it.
  String usernameFor(String phone) {
    final p = normalizePhone(phone);
    final u = _logins[p]?['username'] ?? '';
    return u.isEmpty ? prettyPhone(p) : u;
  }

  /// True when the clinic has opened a login for her. That happens when it
  /// confirms her booking, or when she registers herself.
  bool hasLogin(String phone) {
    final r = _logins[normalizePhone(phone)];
    return r != null && ((r['text'] ?? '').isNotEmpty || (r['hash'] ?? '').isNotEmpty);
  }

  /// Her password, readable, so the clinic can show it and send it to her.
  /// Null only for a password set before passwords were readable - the
  /// clinic then sets a new one.
  String? passwordFor(String phone) {
    final t = _logins[normalizePhone(phone)]?['text'] ?? '';
    return t.isEmpty ? null : t;
  }

  /// True while she still uses the password the clinic gave her - the case
  /// for a woman whose booking was confirmed without her registering. A
  /// woman who registered herself set her own password, so this is false.
  bool hasDefaultPass(String phone) {
    final r = _logins[normalizePhone(phone)];
    if (r == null) return false;
    final text = r['text'] ?? '';
    if (text.isNotEmpty) return text == defaultPatientPass;
    final hash = r['hash'] ?? '';
    return hash.isNotEmpty && hash == Db.hashPass(defaultPatientPass);
  }

  /// True when her password is one she chose or the clinic set, and it is not
  /// the default. The clinic can still read it.
  bool hasOwnPass(String phone) => hasLogin(phone) && !hasDefaultPass(phone);

  /// Does what she typed match the stored password? Newer records keep it
  /// readable; an older record still holds a one-way hash, and that is
  /// compared the old way so she is not locked out.
  bool _passMatches(String phone, String typed) {
    final r = _logins[normalizePhone(phone)];
    if (r == null) return false;
    final text = r['text'] ?? '';
    if (text.isNotEmpty) return text == typed.trim();
    final hash = r['hash'] ?? '';
    return hash.isNotEmpty && hash == Db.hashPass(typed.trim());
  }

  /// The clinic confirming her booking opens her login: her mobile as the
  /// username, and 1234 until she changes it. A login she already has - her
  /// own password from registering - is left alone.
  Future<void> ensurePatientLogin(String phone) async {
    final p = normalizePhone(phone);
    if (p.isEmpty) return;
    final rows = await _db.query('patients', where: 'phone = ? AND deleted = 0', whereArgs: [p], limit: 1);
    if (rows.isEmpty) return;
    final stored = (rows.first['pass_hash'] ?? '') as String;
    final readable = (rows.first['pass_text'] ?? '') as String;
    if (stored.isNotEmpty || readable.isNotEmpty) return;
    final user = ((rows.first['username'] ?? '') as String).isEmpty ? p : (rows.first['username'] as String);
    await _db.update(
      'patients',
      {'username': user, 'pass_text': defaultPatientPass, 'pass_hash': '', 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [rows.first['id']],
    );
    await _loadLogins();
    notifyListeners();
  }

  /// The doctor setting her username and password. The password is kept in a
  /// form the clinic can read back and send to her - a deliberate trade he
  /// made so he can always tell her what it is.
  Future<void> setPatientLogin(String phone, {String? username, String? password}) async {
    final p = normalizePhone(phone);
    if (p.isEmpty) return;
    await ensurePatientRecord(name: '', phone: p);
    final map = <String, Object?>{'updated_at': nowIso()};
    if (username != null) map['username'] = username.trim();
    if (password != null && password.isNotEmpty) {
      map['pass_text'] = password;
      map['pass_hash'] = '';
    }
    await _db.update('patients', map, where: 'phone = ? AND deleted = 0', whereArgs: [p]);
    await _loadLogins();
    notifyListeners();
  }

  /// The message the clinic sends her with her login. The password goes in
  /// the message whether the clinic gave it or she chose it herself.
  String credentialsMessage(String phone, ClinicInfo c) {
    final p = normalizePhone(phone);
    final user = usernameFor(p);
    final pass = passwordFor(p);
    if (pass == null) {
      return 'أهلاً بك في ${c.name}\n\n'
          'اسم المستخدم: $user\n\n'
          'كلمة المرور غير معروفة للعيادة. برجاء تعيين كلمة مرور جديدة من صفحة المريضة قبل إرسال البيانات.\n'
          '${c.phone1}';
    }
    return 'أهلاً بك في ${c.name}\n\n'
        'بيانات الدخول لتطبيق العيادة:\n'
        'اسم المستخدم: $user\n'
        'كلمة المرور: $pass\n\n'
        'برجاء تغيير كلمة المرور بعد أول دخول من صفحة «حسابي».\n'
        '${c.phone1}';
  }

  /// She changes her own password from «حسابي». The current one has to match,
  /// except while it is still the default the clinic gave her.
  Future<String?> changePatientPass(String phone, {required String current, required String next}) async {
    final p = normalizePhone(phone);
    if (next.trim().length < 4) return 'كلمة السر الجديدة ٤ أحرف على الأقل';
    final rows = await _db.query('patients', where: 'phone = ? AND deleted = 0', whereArgs: [p], limit: 1);
    if (rows.isEmpty) {
      final waiting = bookings.any((b) => b.patientPhone == p && (b.status == stPending || b.status == stWaitlist));
      if (waiting) return 'حسابك بيتفعّل أول ما العيادة تأكد الحجز. هتلاقي بيانات الدخول في رسالة التأكيد.';
      return 'لا يوجد حساب بهذا الرقم';
    }
    final storedText = (rows.first['pass_text'] ?? '') as String;
    final storedHash = (rows.first['pass_hash'] ?? '') as String;
    final isDefault = storedText == defaultPatientPass ||
        (storedText.isEmpty && storedHash == Db.hashPass(defaultPatientPass));
    if (!isDefault && !_passMatches(p, current)) return 'كلمة السر الحالية غير صحيحة';
    if (next.trim() == defaultPatientPass) return 'اختر كلمة سر غير 1234';
    await _db.update('patients', {'pass_text': next.trim(), 'pass_hash': '', 'updated_at': nowIso()},
        where: 'id = ?', whereArgs: [rows.first['id']]);
    await _loadLogins();
    notifyListeners();
    return null;
  }

  /// Her file number, or null when the record does not exist yet.
  int? fileNoFor(String phone) => _fileNos[normalizePhone(phone)];

  /// The next file number. It only ever moves forward, so a number is never
  /// handed to two patients.
  Future<int> _nextFileNo() async {
    final stored = int.tryParse((await _getSetting('next_file_no')) ?? '') ?? 1;
    final rows = await _db.rawQuery('SELECT MAX(file_no) AS m FROM patients');
    final highest = (rows.first['m'] as int?) ?? 0;
    final n = stored > highest ? stored : highest + 1;
    await _setSetting('next_file_no', '${n + 1}');
    return n;
  }

  /// Makes sure a patient record exists for this phone, with a file number, and
  /// returns that number. A patient the clinic has never seen gets her record
  /// here - so a walk-in or a first booking lands in «المرضى» at once.
  Future<int?> ensurePatientRecord({required String name, required String phone}) async {
    final p = normalizePhone(phone);
    if (p.isEmpty) return null;
    final rows = await _db.query('patients', where: 'phone = ? AND deleted = 0', whereArgs: [p], limit: 1);
    if (rows.isNotEmpty) {
      final existing = rows.first['file_no'] as int?;
      if (existing != null) {
        _fileNos[p] = existing;
        return existing;
      }
      final n = await _nextFileNo();
      await _db.update('patients', {'file_no': n, 'updated_at': nowIso()},
          where: 'id = ?', whereArgs: [rows.first['id']]);
      _fileNos[p] = n;
      return n;
    }
    final n = await _nextFileNo();
    await _db.insert('patients', {
      'id': newId('pt'),
      'name': name.trim(),
      'phone': p,
      // A record from a booking carries no login yet: the clinic opens it
      // when it confirms the booking (see ensurePatientLogin).
      'file_no': n,
      'created_at': nowIso(),
      'updated_at': nowIso(),
      'deleted': 0,
    });
    _fileNos[p] = n;
    return n;
  }

  List<Booking> get pendingRequests {
    final list = bookings.where((b) => b.status == stPending || b.status == stReschedule).toList();
    list.sort((a, b) {
      final c = a.day.compareTo(b.day);
      return c != 0 ? c : a.time.compareTo(b.time);
    });
    return list;
  }

  List<Booking> get waitlist => bookings.where((b) => b.status == stWaitlist).toList();

  /// One day's waiting list, in the order the desk put it in.
  ///
  /// A woman who turns up without an appointment is added here in one tap; the
  /// list is the desk's to order, so the order lives in queue_pos and only the
  /// join time breaks a tie.
  List<Booking> waitlistOn(String day) {
    final list = bookings.where((b) => b.status == stWaitlist && b.day == day).toList()
      ..sort((a, b) {
        final qa = a.queuePos ?? 0;
        final qb = b.queuePos ?? 0;
        if (qa != qb) return qa.compareTo(qb);
        return a.createdAt.compareTo(b.createdAt);
      });
    return list;
  }

  /// The desk adds a woman to a day's waiting list - the walk-in who finds no
  /// slot, or one who phoned and the day was full.
  Future<Booking> addToWaitlist({
    required String name,
    required String phone,
    required VisitType type,
    required String day,
    String note = '',
  }) async {
    final b = await createBooking(
      name: name,
      phone: phone,
      type: type,
      day: day,
      time: '',
      note: note,
      waitlist: true,
      asGuest: false,
      allowDuplicate: true,
    );
    await _db.update('bookings', {'queue_pos': waitlistOn(day).length + 1, 'updated_at': nowIso()},
        where: 'id = ?', whereArgs: [b.id]);
    await _reloadBookings();
    return bookings.firstWhere((x) => x.id == b.id, orElse: () => b);
  }

  /// Moves one woman up or down the day's waiting list.
  Future<bool> moveInWaitlist(Booking b, {required bool up}) async {
    final list = waitlistOn(b.day);
    final i = list.indexWhere((x) => x.id == b.id);
    if (i < 0) return false;
    final j = up ? i - 1 : i + 1;
    if (j < 0 || j >= list.length) return false;
    final order = [...list];
    final held = order[i];
    order[i] = order[j];
    order[j] = held;
    for (var k = 0; k < order.length; k++) {
      await _db.update('bookings', {'queue_pos': k + 1, 'updated_at': nowIso()},
          where: 'id = ?', whereArgs: [order[k].id]);
    }
    await _reloadBookings();
    return true;
  }

  /// The desk offers a slot that just came free to a woman in the list.
  ///
  /// Nothing is booked: the offer is written on her row (the two proposal
  /// fields) and the log, the message goes out on WhatsApp, and the desk books
  /// her only when she answers. No schema of its own is needed for that.
  Future<void> offerSlotTo(Booking b, String day, String time) async {
    await _db.update(
      'bookings',
      {'proposed_day': day, 'proposed_time': time, 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _log(b, 'waitlist_offer', detail: '${dayLabel(parseDay(day))} ${timeLabel(time)}');
    await _reloadBookings();
  }

  /// Books a waiting woman into the first free slot of her day, or the slot
  /// named in [at]. Returns an error text, or null when she is booked.
  Future<String?> bookFromWaitlist(Booking b, {String? at}) async {
    final day = b.day;
    // The cached slot list is dropped on every change, but a booking made on
    // another device can land in between: read the day afresh here.
    final slots = _slotsFor(day, b.durationMin);
    final time = (at == null || at.isEmpty) ? (slots.isEmpty ? '' : slots.first) : at;
    if (time.isEmpty) return 'مفيش موعد فاضي ${dayLabel(parseDay(day))}';
    await _db.update(
      'bookings',
      {
        'time': time,
        'ref': _newRef(day, time),
        'proposed_day': '',
        'proposed_time': '',
        'updated_at': nowIso(),
      },
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _reloadBookings();
    final fresh = bookings.where((x) => x.id == b.id).toList();
    if (fresh.isEmpty) return 'مش لاقي الطلب';
    await acceptBooking(fresh.first);
    return null;
  }

  /// The booking that already holds this phone on this day, if any. A cancelled
  /// or refused one does not count, so she can book again after either.
  Booking? duplicateOn(String phone, String day, {String? ignoreId}) {
    final key = normalizePhone(phone);
    if (key.isEmpty || day.isEmpty) return null;
    for (final b in bookings) {
      if (b.id == ignoreId) continue;
      if (b.patientPhone != key || b.day != day) continue;
      if (b.status == stCancelled || b.status == stDeclined) continue;
      return b;
    }
    return null;
  }

  /// True once ten minutes have passed on today's confirmed appointment and she
  /// has not been marked as arrived - the same rule lateToday counts by.
  bool isLate(Booking b) => lateToday.any((x) => x.id == b.id);

  /// Puts today's ten-minute alerts back on this phone. Called when the desk
  /// opens the agenda, so a phone that was reinstalled, or that missed the
  /// moment, still gets them.
  Future<void> refreshDeskAlerts() async {
    if (!doctorIn) return;
    final today = dayKey(DateTime.now());
    for (final b in bookings) {
      if (b.day != today || b.status != stAccepted) continue;
      await ClinicNotifications.scheduleLate(b, clinic);
    }
  }

  /// What the desk sends when a slot comes free and a woman is first in the
  /// waiting list. Nothing is booked until she answers.
  String waitlistOfferMessage(Booking b, String day, String time, ClinicInfo c) =>
      'أهلاً ${b.patientName}،\n'
      'في موعد فضي ${dayLabel(parseDay(day))} الساعة ${timeLabel(time)} في ${c.name}.\n'
      'لو يناسبك، ردّي علينا ونحجزه لك.';

  /// Tomorrow's appointments, the ones the desk reminds the day before.
  List<Booking> get tomorrowBookings {
    final key = dayKey(DateTime.now().add(const Duration(days: 1)));
    final list = bookings
        .where((b) => b.day == key && (b.status == stAccepted || b.status == stPending))
        .toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    return list;
  }

  /// Every booking of one phone number, newest day first.
  List<Booking> bookingsForPhone(String phone) {
    final key = normalizePhone(phone);
    final list = bookings.where((b) => b.patientPhone == key).toList()
      ..sort((a, b) {
        final d = b.day.compareTo(a.day);
        return d != 0 ? d : b.time.compareTo(a.time);
      });
    return list;
  }

  /// One row per phone number the clinic has seen, newest name wins.
  List<PatientRow> get patients {
    final cached = _patientsCache;
    if (cached != null) return cached;
    final list = _computePatients();
    _patientsCache = list;
    return list;
  }

  /// Confirmed or later - a woman whose request is still waiting, or was
  /// declined, is not on the clinic's patient list yet.
  static bool _isPatientStatus(String status) =>
      status == stAccepted || status == stArrived || status == stInRoom || status == stCompleted;

  List<PatientRow> _computePatients() {
    final byPhone = <String, PatientRow>{};
    for (final b in bookings) {
      final key = b.patientPhone;
      if (key.isEmpty) continue;
      if (!_isPatientStatus(b.status)) continue;
      final row = byPhone[key];
      final upcoming = b.when.isAfter(DateTime.now().subtract(const Duration(days: 1))) &&
          (b.status == stAccepted || b.status == stPending || b.status == stArrived);
      if (row == null) {
        byPhone[key] = PatientRow(
          name: b.patientName,
          phone: key,
          visits: 1,
          upcoming: upcoming ? 1 : 0,
          lastDay: b.day,
          fileNo: _fileNos[key],
        );
      } else {
        row.visits += 1;
        if (upcoming) row.upcoming += 1;
        if (b.day.compareTo(row.lastDay) > 0) {
          row.lastDay = b.day;
          row.name = b.patientName;
        }
        row.fileNo ??= _fileNos[key];
      }
    }
    final list = byPhone.values.toList()
      ..sort((a, b) {
        final u = b.upcoming.compareTo(a.upcoming);
        if (u != 0) return u;
        return b.lastDay.compareTo(a.lastDay);
      });
    return list;
  }

  List<Booking> bookingsOn(String day) {
    final cached = _dayCache[day];
    if (cached != null) return cached;
    final list = _computeBookingsOn(day);
    _dayCache[day] = list;
    return list;
  }

  List<Booking> _computeBookingsOn(String day) {
    final list = bookings
        .where((b) => b.day == day && (b.status == stAccepted || b.status == stPending || b.status == stCompleted || b.status == stArrived || b.status == stInRoom))
        .toList();
    // The queue is the order people turned up in, but nobody is called before
    // her own appointment: the woman in the examination room is on top, then
    // those who have arrived and whose time has come, in the order they
    // arrived. A woman who came early waits below them until her hour, and
    // whoever has not arrived at all follows by appointment time.
    final today = dayKey(DateTime.now());
    int rank(Booking x) {
      if (x.status == stInRoom) return 0;
      // On another day's list there is no "her hour has not come": whoever is
      // marked arrived is simply in arrival order.
      if (x.status == stArrived) return (day != today || timeHasCome(x)) ? 1 : 2;
      if (x.status == stCompleted) return 4;
      return 3;
    }

    list.sort((a, b) {
      final ra = rank(a);
      final rb = rank(b);
      if (ra != rb) return ra.compareTo(rb);
      if (ra == 1) {
        // The doctor's own order wins; anyone he has not moved keeps the
        // order she arrived in, behind the ones he placed.
        final pa = a.queuePos;
        final pb = b.queuePos;
        if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
        if (pa != null && pb == null) return -1;
        if (pa == null && pb != null) return 1;
        final ea = a.arrivedAt.isEmpty;
        final eb = b.arrivedAt.isEmpty;
        if (ea != eb) return ea ? 1 : -1;
        final c = a.arrivedAt.compareTo(b.arrivedAt);
        if (c != 0) return c;
      }
      return a.time.compareTo(b.time);
    });
    return list;
  }

  // ------------------------------------------------------------- change log

  String get _actor {
    if (!doctorIn) return 'المريضة';
    final role = staffRole == 'secretary' ? 'السكرتيرة' : 'الطبيب';
    final me = staffName.trim();
    return me.isEmpty ? role : '$role $me';
  }

  Future<void> _log(Booking b, String action, {String detail = ''}) async {
    await _db.insert('booking_log', {
      'id': newId('log'),
      'booking_id': b.id,
      'patient_name': b.patientName,
      'action': action,
      'detail': detail,
      'actor': _actor,
      'at': nowIso(),
    });
  }

  /// The last 200 changes across all bookings, newest first.
  Future<List<LogRow>> loadChangeLog() async {
    final rows = await _db.query('booking_log', orderBy: 'at DESC', limit: 200);
    return rows
        .map((r) => LogRow(
              patientName: (r['patient_name'] ?? '') as String,
              action: (r['action'] ?? '') as String,
              detail: (r['detail'] ?? '') as String,
              actor: (r['actor'] ?? '') as String,
              at: (r['at'] ?? '') as String,
            ))
        .toList();
  }

  /// The doctor's short note on a visit, kept with it in her history.
  Future<void> setVisitNote(Booking b, String note) async {
    await _db.update('bookings', {'visit_note': note.trim(), 'updated_at': nowIso()},
        where: 'id = ?', whereArgs: [b.id]);
    await _reloadBookings();
    await _log(b, 'note', detail: note.trim());
  }

  // ---------------------------------------------------------------- reports

  /// Arrived late or not at all: her slot started more than ten minutes ago and
  /// she is still not marked as arrived.
  List<Booking> get lateToday {
    final today = dayKey(DateTime.now());
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final list = bookings
        .where((b) =>
            b.day == today &&
            b.time.isNotEmpty &&
            b.status == stAccepted &&
            nowMin > minutesOf(b.time) + 10)
        .toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    return list;
  }

  /// How many women are still in front of her in today's queue, using the same
  /// order the doctor's list shows. Null when she is not waiting in the clinic.
  int? queueAhead(Booking b) {
    final today = dayKey(DateTime.now());
    if (b.day != today) return null;
    if (b.status == stInRoom) return 0;
    if (b.status != stArrived) return null;
    final queue = bookingsOn(today)
        .where((x) => x.status == stInRoom || x.status == stArrived)
        .toList();
    var ahead = 0;
    for (final x in queue) {
      if (x.id == b.id) break;
      ahead++;
    }
    return ahead;
  }

  /// The arrived women of today, in the order they will be seen: the doctor's
  /// manual order first, then arrival order.
  List<Booking> get todayQueue => bookingsOn(dayKey(DateTime.now()))
      .where((x) => x.status == stArrived && timeHasCome(x))
      .toList();

  /// Everyone physically in the clinic on a given day, in the order they will
  /// be seen. Used for the queue number, so a woman who is here always has one
  /// - whether or not her hour has come, and on any day's list.
  List<Booking> queueOn(String day) {
    final list = bookingsOn(day).where((x) => x.status == stInRoom || x.status == stArrived).toList();
    list.sort(queueOrder);
    return list;
  }

  /// The order the desk expects to see, and the one the number follows.
  ///
  /// A booked woman who came on time keeps her appointment place, and coming
  /// early does not move her up. Everyone else - a woman with no appointment,
  /// and a booked woman who came more than ten minutes after her hour - queues
  /// behind them in the order the desk recorded her attendance, which is also
  /// what «تقديم» and «تأخير» set.
  static int queueOrder(Booking a, Booking b) {
    final pa = a.queuePos;
    final pb = b.queuePos;
    // The desk's own numbering wins once it exists: «تقديم» on a woman held up
    // on the road puts her back where she belongs, above women who are already
    // in the clinic. That is the one thing the rule must not override.
    if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
    final ka = queueRank(a);
    final kb = queueRank(b);
    if (ka != kb) return ka.compareTo(kb);
    if (ka == 0) return a.time.compareTo(b.time);
    if (pa != null && pb == null) return -1;
    if (pa == null && pb != null) return 1;
    return a.arrivedAt.compareTo(b.arrivedAt);
  }

  /// 0 for a booked woman who came on time, 1 for everyone else in the clinic.
  static int queueRank(Booking b) {
    if (b.time.isEmpty) return 1;
    if (b.arrivedAt.isEmpty) return 0;
    final at = DateTime.tryParse(b.arrivedAt)?.toLocal();
    if (at == null) return 0;
    if (dayKey(at) != b.day) return 0;
    return at.hour * 60 + at.minute > minutesOf(b.time) + 10 ? 1 : 0;
  }

  /// The doctor moving a woman up or down among those already in the clinic.
  /// Writes an explicit order for the whole queue, so it survives a refresh,
  /// and logs the move.
  Future<bool> moveInQueue(Booking b, {required bool up}) async {
    // The queue as it is on screen: everyone in the clinic that day, whether or
    // not her hour has come. Numbering all of them is what lets a late arrival
    // be moved back up past the women who are already here.
    final queue = queueOn(b.day);
    final i = queue.indexWhere((x) => x.id == b.id);
    if (i < 0) return false;
    final j = up ? i - 1 : i + 1;
    if (j < 0 || j >= queue.length) return false;
    final list = [...queue];
    final moved = list.removeAt(i);
    list.insert(j, moved);
    for (var k = 0; k < list.length; k++) {
      await _db.update('bookings', {'queue_pos': k + 1, 'updated_at': nowIso()},
          where: 'id = ?', whereArgs: [list[k].id]);
    }
    await _reloadBookings();
    await _log(b, 'queue', detail: up ? 'تقديم في الدور' : 'تأخير في الدور');
    return true;
  }

  /// What she reads on her own page once she is in the clinic.
  String? queueLine(Booking b) {
    final ahead = queueAhead(b);
    if (ahead == null) return null;
    if (b.status == stInRoom) return 'أنتِ في حجرة الكشف';
    if (ahead == 0) return 'دورك الآن - خليكي قريبة من الباب';
    if (ahead == 1) return 'أمامك حالة واحدة';
    if (ahead == 2) return 'أمامك حالتين';
    return 'أمامك ${arNum(ahead)} حالات';
  }

  int lateMinutes(Booking b) {
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    final late = nowMin - minutesOf(b.time);
    return late < 0 ? 0 : late;
  }

  /// No-show rate, average wait, and the busiest hours, from the clinic's own
  /// history. Nothing is invented: with no history the numbers are zero.
  ClinicStats get stats {
    final today = dayKey(DateTime.now());
    final past = bookings
        .where((b) =>
            b.day.compareTo(today) < 0 &&
            b.time.isNotEmpty &&
            b.status != stCancelled &&
            b.status != stDeclined &&
            b.status != stWaitlist)
        .toList();
    final noShows = past.where((b) => b.arrivedAt.isEmpty && b.status != stCompleted).length;
    final waited = <int>[];
    for (final b in bookings) {
      if (b.arrivedAt.isEmpty || b.time.isEmpty) continue;
      final at = DateTime.tryParse(b.arrivedAt)?.toLocal();
      if (at == null) continue;
      final arrival = at.hour * 60 + at.minute;
      final wait = arrival - minutesOf(b.time);
      if (wait >= 0) waited.add(wait);
    }
    waited.sort();
    final avgWait = waited.isEmpty ? 0 : (waited.reduce((a, b) => a + b) / waited.length).round();
    final byHour = <int, int>{};
    for (final b in bookings) {
      if (b.time.isEmpty) continue;
      final h = minutesOf(b.time) ~/ 60;
      byHour[h] = (byHour[h] ?? 0) + 1;
    }
    final hours = byHour.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return ClinicStats(
      noShowRate: past.isEmpty ? 0 : (noShows * 100 / past.length).round(),
      noShows: noShows,
      pastTotal: past.length,
      avgWaitMin: avgWait,
      busiest: hours.take(4).map((e) => MapEntry(e.key, e.value)).toList(),
      completed: bookings.where((b) => b.status == stCompleted).length,
    );
  }

  // ------------------------------------------------------------ demo cases

  static const String demoTag = 'تجربة';

  bool get hasDemoData => bookings.any((b) => b.patientName.startsWith(demoTag));

  /// Cases to try the queue on straight away: one waiting, one in the
  /// examination room, one finished, one who came late, and one tomorrow.
  /// Named «تجربة - …» so they are never mistaken for real patients.
  Future<void> seedDemo() async {
    if (hasDemoData) return;
    final now = DateTime.now();
    final today = dayKey(now);
    final tomorrow = dayKey(now.add(const Duration(days: 1)));
    final type = visitTypes.isNotEmpty ? visitTypes.first : null;
    String clock(int minutesAgo) => hhmm((now.hour * 60 + now.minute - minutesAgo + 1440 * 2) % 1440);
    String stamp(int minutesAgo) => now.subtract(Duration(minutes: minutesAgo)).toUtc().toIso8601String();

    Future<void> add(String name, String day, String time, String status,
        {String arrivedAt = '', required String phone}) async {
      final b = Booking(
        id: newId('bk'),
        ref: _newRef(day, time),
        patientName: '$demoTag - $name',
        patientPhone: normalizePhone(phone),
        visitTypeId: type?.id ?? 'vt-kashf',
        visitTypeName: type?.name ?? 'كشف',
        day: day,
        time: time,
        durationMin: type?.durationMin ?? 20,
        price: type?.price,
        status: status,
        arrivedAt: arrivedAt,
        createdAt: stamp(600),
      );
      await _db.insert('bookings', b.toRow());
      await ensurePatientRecord(name: b.patientName, phone: b.patientPhone);
    }

    await add('سارة', today, clock(45), stArrived, arrivedAt: stamp(40), phone: '01000000001');
    await add('منى', today, clock(25), stInRoom, arrivedAt: stamp(30), phone: '01000000002');
    await add('هدى', today, clock(150), stCompleted, arrivedAt: stamp(145), phone: '01000000003');
    await add('نور', today, clock(200), stArrived, arrivedAt: stamp(35), phone: '01000000004');
    await add('أمل', tomorrow, '12:00', stAccepted, phone: '01000000005');
    await _reloadBookings();
  }

  /// Removes every test case in one action.
  Future<int> clearDemo() async {
    final ids = bookings.where((b) => b.patientName.startsWith(demoTag)).map((b) => b.id).toList();
    for (final id in ids) {
      await _db.update('bookings', {'deleted': 1, 'updated_at': nowIso()}, where: 'id = ?', whereArgs: [id]);
    }
    await _db.update('patients', {'deleted': 1, 'updated_at': nowIso()},
        where: 'name LIKE ?', whereArgs: ['$demoTag%']);
    await _reloadBookings();
    await _loadFileNos();
    return ids.length;
  }

  /// The patients list and every visit, as CSV with a BOM so Excel opens the
  /// Arabic correctly.
  String visitsCsv() {
    String cell(String v) => '"${v.replaceAll('"', '""')}"';
    final rows = <String>[];
    rows.add(['ملف', 'الاسم', 'الموبايل', 'اليوم', 'الساعة', 'نوع الزيارة', 'السعر', 'الحالة', 'رقم الحجز']
        .map(cell)
        .join(','));
    final list = bookings.toList()
      ..sort((a, b) {
        final d = a.day.compareTo(b.day);
        return d != 0 ? d : a.time.compareTo(b.time);
      });
    for (final b in list) {
      rows.add([
        fileNoFor(b.patientPhone)?.toString() ?? '',
        b.patientName,
        prettyPhone(b.patientPhone),
        b.day,
        b.time.isEmpty ? '' : timeLabel(b.time),
        b.visitTypeName,
        b.price?.toString() ?? '',
        statusLabel(b.status),
        b.ref,
      ].map(cell).join(','));
    }
    return '\ufeff${rows.join('\r\n')}';
  }

  /// Whether her booked hour has come. Nobody is called before it: an early
  /// arrival keeps her place in the queue but waits for her slot.
  bool timeHasCome(Booking b) {
    final today = dayKey(DateTime.now());
    final cmp = b.day.compareTo(today);
    if (cmp != 0) return cmp < 0;
    if (b.time.isEmpty) return true;
    final now = DateTime.now();
    return minutesOf(b.time) <= now.hour * 60 + now.minute;
  }

  /// Arrived and waiting for her hour to come. This only means anything on
  /// today's list: a booking on another day is never "waiting for her hour" on
  /// the screen you are looking at.
  bool waitingForHerTime(Booking b) =>
      b.status == stArrived && b.day == dayKey(DateTime.now()) && !timeHasCome(b);

  List<Booking> upcomingFor(String phone) {
    final today = dayKey(DateTime.now());
    final list = bookings
        .where((b) => b.patientPhone == phone && b.day.compareTo(today) >= 0 && b.status != stDeclined && b.status != stCancelled)
        .toList();
    list.sort((a, b) {
      final c = a.day.compareTo(b.day);
      return c != 0 ? c : a.time.compareTo(b.time);
    });
    return list;
  }

  List<Booking> pastFor(String phone) {
    final today = dayKey(DateTime.now());
    final list = bookings
        .where((b) =>
            b.patientPhone == phone &&
            (b.day.compareTo(today) < 0 || b.status == stCompleted || b.status == stCancelled || b.status == stDeclined))
        .toList();
    list.sort((a, b) {
      final c = b.day.compareTo(a.day);
      return c != 0 ? c : b.time.compareTo(a.time);
    });
    return list;
  }

  /// Free start times for one day, generated from the working hours and the
  /// visit duration. A slot is taken when an active booking overlaps it.
  ///
  /// The day strip asks for twenty-one days on every rebuild, and each answer
  /// used to scan every booking. The answer only changes when the bookings or
  /// the schedule do, so it is cached until then.
  List<String> slotsFor(String day, int durationMin, {String? ignoreId}) {
    final key = '$day|$durationMin|${ignoreId ?? ''}';
    final hit = _slotsCache[key];
    if (hit != null) return hit;
    final out = _slotsFor(day, durationMin, ignoreId: ignoreId);
    _slotsCache[key] = out;
    return out;
  }

  final Map<String, List<String>> _slotsCache = {};

  List<String> _slotsFor(String day, int durationMin, {String? ignoreId}) {
    final d = parseDay(day);
    if (!schedule.isOpenOn(d)) return const [];
    final hours = schedule.days[d.weekday];
    if (hours == null) return const [];
    final start = minutesOf(hours.open);
    final end = minutesOf(hours.close);
    final step = durationMin <= 0 ? 20 : durationMin;
    final busy = bookings
        .where((b) => b.day == day && b.id != ignoreId && b.isActive && b.time.isNotEmpty)
        .toList();
    final now = DateTime.now();
    final isToday = day == dayKey(now);
    final nowMinutes = now.hour * 60 + now.minute;
    final out = <String>[];
    for (var t = start; t + step <= end; t += step) {
      if (isToday && t <= nowMinutes) continue;
      final taken = busy.where((b) {
        final bs = minutesOf(b.time);
        return t < bs + b.durationMin && bs < t + step;
      }).length;
      if (taken < schedule.slotCapacity) out.add(hhmm(t));
    }
    return out;
  }

  bool dayIsFull(String day, int durationMin) => slotsFor(day, durationMin).isEmpty;

  /// Next free reference for a day and slot: letter + weekday digit + a two
  /// digit sequence that restarts at 01 for every day and slot.
  String _newRef(String day, String time) {
    final head = refHead(day, time);
    var max = 0;
    for (final b in bookings) {
      if (!b.ref.startsWith(head)) continue;
      final seq = int.tryParse(b.ref.substring(head.length));
      if (seq != null && seq > max) max = seq;
    }
    return refWithSeq(head, max + 1);
  }

  /// One-time renumbering so a phone that already holds bookings ends up on
  /// the same scheme as a fresh install. Runs in day, slot and creation order,
  /// and only once.
  Future<void> _repairBookingRefs() async {
    try {
      await _repairBookingRefsInner();
    } catch (e) {
      debugPrint('booking reference repair skipped: $e');
    }
  }

  Future<void> _repairBookingRefsInner() async {
    if (await _getSetting('refs_v2') == '1') return;
    final sorted = [...bookings]..sort((a, b) {
        final d = a.day.compareTo(b.day);
        if (d != 0) return d;
        final t = a.time.compareTo(b.time);
        if (t != 0) return t;
        return a.createdAt.compareTo(b.createdAt);
      });
    final counters = <String, int>{};
    for (final b in sorted) {
      final head = refHead(b.day, b.time);
      final n = (counters[head] ?? 0) + 1;
      counters[head] = n;
      final ref = refWithSeq(head, n);
      if (b.ref == ref) continue;
      await _db.update('bookings', {'ref': ref, 'updated_at': nowIso()},
          where: 'id = ?', whereArgs: [b.id]);
    }
    await _loadBookings();
    await _setSetting('refs_v2', '1');
  }

  Future<Booking> createBooking({
    required String name,
    required String phone,
    required VisitType type,
    required String day,
    required String time,
    String note = '',
    bool waitlist = false,
    /// A booking the desk makes is not the guest on this phone: it must not
    /// become the number the app shows as «حجوزاتي» for whoever holds it.
    bool asGuest = true,
    /// The desk can book a second visit for the same phone on the same day when
    /// it knows why; a patient's own booking never can.
    bool allowDuplicate = false,
  }) async {
    if (!allowDuplicate) {
      final dup = duplicateOn(phone, day);
      if (dup != null) throw DuplicateBookingException(dup);
    }
    final b = Booking(
      id: newId('bk'),
      ref: _newRef(day, waitlist ? '' : time),
      patientId: patient?.phone == phone ? patient?.id : null,
      patientName: name.trim(),
      patientPhone: normalizePhone(phone),
      visitTypeId: type.id,
      visitTypeName: type.name,
      day: day,
      time: waitlist ? '' : time,
      durationMin: type.durationMin,
      price: type.price,
      status: waitlist ? stWaitlist : stPending,
      note: note.trim(),
      createdAt: nowIso(),
    );
    await _db.insert('bookings', b.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    if (asGuest) {
      guestPhone = b.patientPhone;
      await _setSetting('guest_phone', b.patientPhone);
    }
    await _addNotification(
      audience: 'doctor',
      phone: '',
      bookingId: b.id,
      kind: 'request',
      title: waitlist ? 'طلب قائمة انتظار' : 'طلب حجز جديد',
      body: waitlist
          ? '${b.patientName} يطلب الانضمام لقائمة انتظار ${dayLabel(parseDay(day))}.'
          : '${b.patientName} - ${b.visitTypeName} - ${dayLabel(parseDay(day))} ${timeLabel(b.time)} - ${b.ref}',
    );
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'info',
      title: waitlist ? 'تم تسجيلك في قائمة الانتظار' : 'تم إرسال طلب الحجز',
      body: waitlist
          ? 'سنبلغك عند توفر موعد في ${dayLabel(parseDay(day))}. رقم الطلب ${b.ref}.'
          : 'طلبك في ${dayLabel(parseDay(day))} الساعة ${timeLabel(b.time)} بانتظار تأكيد العيادة. رقم الحجز ${b.ref}.',
    );
    await _reloadBookings();
    // A request is only a request: no file, no account, nothing on the
    // patients list. Her record is created when the clinic confirms.
    await _log(b, 'created');
    if (!waitlist) {
      // Ask for the notification permission here, at the moment she commits,
      // then put the two reminders on her own phone.
      await ClinicNotifications.ensurePermission();
      await ClinicNotifications.scheduleFor(b, clinic);
    }
    return b;
  }

  /// Doctor accepts: the slot is locked, the patient is notified, and any
  /// other request that overlapped the same slot is declined automatically.
  Future<void> acceptBooking(Booking b) async {
    final start = minutesOf(b.time);
    final end = start + b.durationMin;
    final clashes = bookings
        .where((o) =>
            o.id != b.id &&
            o.day == b.day &&
            o.status == stPending &&
            o.time.isNotEmpty &&
            minutesOf(o.time) < end &&
            start < minutesOf(o.time) + o.durationMin)
        .toList();
    await _db.update(
      'bookings',
      {'status': stAccepted, 'proposed_day': '', 'proposed_time': '', 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _log(b, 'accepted');
    // Confirmation is the moment she becomes a patient of the clinic: her
    // record is created now, and her login opens with it - her mobile as the
    // username, 1234 until she changes it.
    await ensurePatientRecord(name: b.patientName, phone: b.patientPhone);
    await ensurePatientLogin(b.patientPhone);
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'confirm',
      title: 'تم تأكيد موعدك',
      body: 'موعدك ${dayLabel(parseDay(b.day))} الساعة ${timeLabel(b.time)} - ${b.visitTypeName}. رقم الحجز ${b.ref}.',
    );
    final remindAt = parseDay(b.day).subtract(const Duration(days: 1));
    final showAt = DateTime(remindAt.year, remindAt.month, remindAt.day, 18, 0).toUtc().toIso8601String();
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'remind',
      title: 'تذكير بموعدك',
      body: 'غداً موعدك في العيادة الساعة ${timeLabel(b.time)}. رقم الحجز ${b.ref}.',
      showAt: showAt,
    );
    for (final o in clashes) {
      await _db.update(
        'bookings',
        {'status': stDeclined, 'doctor_note': 'تم حجز الموعد لمريض آخر', 'updated_at': nowIso()},
        where: 'id = ?',
        whereArgs: [o.id],
      );
      await _addNotification(
        audience: 'patient',
        phone: o.patientPhone,
        bookingId: o.id,
        kind: 'cancel',
        title: 'تعذر تأكيد الموعد',
        body: 'تم حجز موعد ${dayLabel(parseDay(o.day))} الساعة ${timeLabel(o.time)} لمريض آخر. يمكنك اختيار موعد آخر.',
      );
    }
    // The desk's phone gets the ten-minute alert for this appointment.
    await ClinicNotifications.scheduleFor(b, clinic);
    await ClinicNotifications.scheduleLate(b, clinic);
    await _reloadBookings();
  }

  Future<void> declineBooking(Booking b, {String reason = ''}) async {
    await _db.update(
      'bookings',
      {'status': stDeclined, 'doctor_note': reason, 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _log(b, 'declined', detail: reason);
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'cancel',
      title: 'تم رفض طلب الحجز',
      body: reason.isEmpty
          ? 'طلبك ${b.ref} لم يتم تأكيده. برجاء اختيار موعد آخر أو التواصل مع العيادة.'
          : 'طلبك ${b.ref} لم يتم تأكيده: $reason',
    );
    await _reloadBookings();
  }

  Future<void> cancelBooking(Booking b, {bool byDoctor = false}) async {
    await _db.update(
      'bookings',
      {'status': stCancelled, 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _log(b, 'cancelled', detail: byDoctor ? 'من العيادة' : 'من المريضة');
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'cancel',
      title: 'تم إلغاء الموعد',
      body: byDoctor
          ? 'تم إلغاء موعدك ${dayLabel(parseDay(b.day))} الساعة ${timeLabel(b.time)} من جانب العيادة. برجاء حجز موعد آخر.'
          : 'تم إلغاء موعدك ${b.ref}.',
    );
    if (!byDoctor) {
      await _addNotification(
        audience: 'doctor',
        phone: '',
        bookingId: b.id,
        kind: 'cancel',
        title: 'إلغاء من المريض',
        body: '${b.patientName} ألغى موعد ${dayLabel(parseDay(b.day))} الساعة ${timeLabel(b.time)}.',
      );
    }
    await ClinicNotifications.cancelFor(b);
    await _reloadBookings();
  }

  Future<void> requestReschedule(Booking b, String day, String time) async {
    await _db.update(
      'bookings',
      {
        'status': stReschedule,
        'proposed_day': day,
        'proposed_time': time,
        'updated_at': nowIso(),
      },
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _log(b, 'reschedule', detail: '${dayLabel(parseDay(day))} ${timeLabel(time)}');
    await _addNotification(
      audience: 'doctor',
      phone: '',
      bookingId: b.id,
      kind: 'request',
      title: 'طلب تعديل موعد',
      body: '${b.patientName} يطلب نقل ${b.ref} إلى ${dayLabel(parseDay(day))} الساعة ${timeLabel(time)}.',
    );
    await _reloadBookings();
  }

  /// The doctor moving a booking to another day and slot: the old slot frees
  /// because the row moves off it, the new slot is taken, the reference follows
  /// the new slot, and the change is logged and sent to the patient.
  Future<Booking?> doctorReschedule(Booking b, String day, String time) async {
    if (day == b.day && time == b.time) return null;
    final ref = _newRef(day, time);
    final from = '${dayLabel(parseDay(b.day))} ${timeLabel(b.time)}';
    final to = '${dayLabel(parseDay(day))} ${timeLabel(time)}';
    await _db.update(
      'bookings',
      {
        'day': day,
        'time': time,
        'ref': ref,
        'status': stAccepted,
        'arrived_at': '',
        'queue_pos': null,
        'proposed_day': '',
        'proposed_time': '',
        'updated_at': nowIso(),
      },
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _reloadBookings();
    await _log(b, 'reschedule_ok', detail: 'من $from إلى $to - رقم $ref');
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'confirm',
      title: 'تم تغيير موعدك',
      body: 'موعدك الجديد $to. رقم الحجز $ref.',
    );
    final fresh = bookings.where((x) => x.id == b.id).toList();
    if (fresh.isNotEmpty) {
      await ClinicNotifications.cancelFor(b);
      await ClinicNotifications.scheduleFor(fresh.first, clinic);
    }
    return fresh.isEmpty ? null : fresh.first;
  }

  Future<void> approveReschedule(Booking b) async {
    if (b.proposedDay.isEmpty) return;
    await _db.update(
      'bookings',
      {
        'day': b.proposedDay,
        'time': b.proposedTime,
        'status': stAccepted,
        'proposed_day': '',
        'proposed_time': '',
        'updated_at': nowIso(),
      },
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _log(b, 'reschedule_ok', detail: '${dayLabel(parseDay(b.proposedDay))} ${timeLabel(b.proposedTime)}');
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'confirm',
      title: 'تم تأكيد الموعد الجديد',
      body: 'موعدك الجديد ${dayLabel(parseDay(b.proposedDay))} الساعة ${timeLabel(b.proposedTime)}. رقم الحجز ${b.ref}.',
    );
    await _reloadBookings();
    final fresh = bookings.where((x) => x.id == b.id).toList();
    if (fresh.isNotEmpty) await ClinicNotifications.scheduleFor(fresh.first, clinic);
  }

  Future<void> rejectReschedule(Booking b) async {
    await _db.update(
      'bookings',
      {'status': stAccepted, 'proposed_day': '', 'proposed_time': '', 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _log(b, 'reschedule_no');
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'info',
      title: 'الموعد الأصلي كما هو',
      body: 'تعذر نقل موعدك. موعدك ${dayLabel(parseDay(b.day))} الساعة ${timeLabel(b.time)} كما هو.',
    );
    await _reloadBookings();
  }

  /// Visits that count as revenue: completed ones inside the day range.
  List<Booking> revenueBetween(String fromDay, String toDay) {
    final list = bookings
        .where((b) => b.status == stCompleted && b.day.compareTo(fromDay) >= 0 && b.day.compareTo(toDay) <= 0)
        .toList()
      ..sort((a, b) {
        final d = a.day.compareTo(b.day);
        return d != 0 ? d : a.time.compareTo(b.time);
      });
    return list;
  }

  /// A reminder for the day before: short, with the day, the time and the
  /// reference so she can find it.
  String reminderMessage(Booking b, ClinicInfo c) => renderWhatsApp(
        waReminderTemplate,
        c,
        name: b.patientName,
        day: dayLabel(parseDay(b.day)),
        time: timeLabel(b.time),
        visitType: b.visitTypeName,
        ref: b.ref,
        phone: b.patientPhone,
      );

  /// Bookings whose day has passed and were never marked arrived or completed.
  /// Derived, so nobody has to remember to mark a no-show.
  List<Booking> get noShows {
    final today = dayKey(DateTime.now());
    final list = bookings
        .where((b) => b.day.compareTo(today) < 0 && b.time.isNotEmpty)
        .where((b) => b.status == stAccepted || b.status == stPending || b.status == stReschedule)
        .where((b) => b.arrivedAt.isEmpty)
        .toList()
      ..sort((a, b) {
        final d = b.day.compareTo(a.day);
        return d != 0 ? d : b.time.compareTo(a.time);
      });
    return list;
  }

  /// A patient may cancel or move her own appointment until two hours before.
  bool patientCanChange(Booking b) {
    if (b.day.isEmpty || b.time.isEmpty) return true;
    final at = parseDay(b.day).add(Duration(minutes: minutesOf(b.time)));
    return DateTime.now().isBefore(at.subtract(const Duration(hours: 2)));
  }

  /// A patient who walked in without booking: added straight into a free slot
  /// of today, already marked as arrived, with a reference from the same
  /// scheme.
  Future<Booking> addWalkIn({
    required String name,
    required String phone,
    required VisitType type,
    required String day,
    required String time,
  }) async {
    final b = Booking(
      id: newId('bk'),
      ref: _newRef(day, time),
      patientName: name.trim(),
      patientPhone: normalizePhone(phone),
      visitTypeId: type.id,
      visitTypeName: type.name,
      day: day,
      time: time,
      durationMin: type.durationMin,
      price: type.price,
      status: stArrived,
      arrivedAt: nowIso(),
      createdAt: nowIso(),
    );
    await _db.insert('bookings', b.toRow());
    await ensurePatientRecord(name: b.patientName, phone: b.patientPhone);
    await ensurePatientLogin(b.patientPhone);
    await _reloadBookings();
    await _log(b, 'walkin');
    return b;
  }

  /// The doctor correcting a visit: its type, its price, and any additions.
  /// A price of null means "not set yet" and shows as لم يُحدَّد everywhere.
  Future<void> updateVisit(
    Booking b, {
    String? visitTypeId,
    String? visitTypeName,
    int? durationMin,
    bool setPrice = false,
    int? price,
    int? additions,
  }) async {
    final map = <String, Object?>{'updated_at': nowIso()};
    if (visitTypeId != null) map['visit_type_id'] = visitTypeId;
    if (visitTypeName != null) map['visit_type_name'] = visitTypeName;
    if (durationMin != null) map['duration_min'] = durationMin;
    if (setPrice) map['price'] = price;
    if (additions != null) map['additions'] = additions;
    await _db.update('bookings', map, where: 'id = ?', whereArgs: [b.id]);
    await _reloadBookings();
    await _log(b, 'edited');
  }

  /// The patient is in the clinic. Keeps the booking in the day's list and
  /// still holds its slot, but the doctor can see at a glance who has arrived.
  Future<void> markArrived(Booking b) async {
    final at = nowIso();
    final late = _isLateArrival(b, at);
    await _db.update('bookings',
        {'status': stArrived, 'arrived_at': at, 'updated_at': nowIso()},
        where: 'id = ?', whereArgs: [b.id]);
    // A booked woman who came on time keeps her appointment place; a woman with
    // no appointment, and a booked woman who came late, take the next place
    // behind everyone already in the clinic, in the order attendance is
    // recorded. That is what the queue number follows.
    if (late || b.time.isEmpty) {
      await _db.update('bookings', {'queue_pos': await _endOfQueuePos()},
          where: 'id = ?', whereArgs: [b.id]);
    }
    await _reloadBookings();
    await _log(b, 'arrived', detail: late ? 'وصلت متأخرة - آخر الدور' : '');
  }

  /// Arrived more than ten minutes after her booked hour - on the day of the
  /// booking. Marking someone arrived on another day's list is not lateness,
  /// and comparing clocks across two different days is what produced
  /// «ميعادها لسه ما جاء» and «وصلت متأخرة» on the same card.
  bool _isLateArrival(Booking b, String arrivedIso) {
    if (b.time.isEmpty) return false;
    final at = DateTime.tryParse(arrivedIso)?.toLocal();
    if (at == null) return false;
    if (dayKey(at) != b.day) return false;
    return at.hour * 60 + at.minute > minutesOf(b.time) + 10;
  }

  /// The place after everyone already in the queue.
  Future<int> _endOfQueuePos() async {
    final today = dayKey(DateTime.now());
    var highest = 0;
    for (final x in bookings) {
      if (x.day != today) continue;
      if (x.status != stArrived && x.status != stInRoom) continue;
      final p = x.queuePos ?? 0;
      if (p > highest) highest = p;
    }
    // Nobody has an explicit place yet: pin the whole queue by arrival order
    // first, so she cannot slip in front of a woman who came on time.
    if (highest == 0) {
      final arrived = bookings
          .where((x) => x.day == today && x.status == stArrived && x.arrivedAt.isNotEmpty)
          .toList()
        ..sort((a, b) => a.arrivedAt.compareTo(b.arrivedAt));
      for (var i = 0; i < arrived.length; i++) {
        await _db.update('bookings', {'queue_pos': i + 1}, where: 'id = ?', whereArgs: [arrived[i].id]);
      }
      highest = arrived.length;
    }
    return highest + 1;
  }

  /// Whether she is in the queue now but came after her own hour.
  bool arrivedLate(Booking b) =>
      (b.status == stArrived || b.status == stInRoom) && b.arrivedAt.isNotEmpty && _isLateArrival(b, b.arrivedAt);

  /// She is in the examination room: the front of the queue until she is done.
  Future<void> markInRoom(Booking b) async {
    await _db.update('bookings',
        {
          'status': stInRoom,
          'arrived_at': b.arrivedAt.isEmpty ? nowIso() : b.arrivedAt,
          'updated_at': nowIso(),
        },
        where: 'id = ?', whereArgs: [b.id]);
    await _reloadBookings();
    await _log(b, 'in_room');
  }

  Future<void> completeBooking(Booking b) async {
    await _db.update(
      'bookings',
      {'status': stCompleted, 'updated_at': nowIso()},
      where: 'id = ?',
      whereArgs: [b.id],
    );
    await _addNotification(
      audience: 'patient',
      phone: b.patientPhone,
      bookingId: b.id,
      kind: 'info',
      title: 'شكراً لزيارتك',
      body: 'نتمنى أن تكون الزيارة مفيدة. لو في أي استفسار كلمينا على ${clinic.phone1}.',
    );
    await _reloadBookings();
    await _log(b, 'completed');
  }

  // ----------------------------------------------------------- notifications

  Future<void> _loadNotifications() async {
    final now = nowIso();
    final rows = await _db.query(
      'notifications',
      where: 'deleted = 0 AND show_at <= ?',
      whereArgs: [now],
      orderBy: 'created_at DESC',
    );
    notifications = rows.map(AppNotification.fromRow).toList();
  }

  Future<void> _addNotification({
    required String audience,
    required String phone,
    required String bookingId,
    required String kind,
    required String title,
    required String body,
    String? showAt,
  }) async {
    final n = AppNotification(
      id: newId('nt'),
      audience: audience,
      phone: phone,
      bookingId: bookingId,
      kind: kind,
      title: title,
      body: body,
      showAt: showAt ?? nowIso(),
      createdAt: nowIso(),
      isRead: false,
    );
    await _db.insert('notifications', n.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    await _loadNotifications();
  }

  List<AppNotification> notificationsFor(String audience, {String phone = ''}) {
    final list = notifications.where((n) {
      if (n.audience != audience) return false;
      if (audience == 'patient') return n.phone == phone;
      return true;
    }).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int unreadFor(String audience, {String phone = ''}) =>
      notificationsFor(audience, phone: phone).where((n) => !n.isRead).length;

  Future<void> markRead(String audience, {String phone = ''}) async {
    for (final n in notificationsFor(audience, phone: phone)) {
      if (n.isRead) continue;
      await _db.update('notifications', {'is_read': 1, 'updated_at': nowIso()}, where: 'id = ?', whereArgs: [n.id]);
    }
    await _loadNotifications();
    notifyListeners();
  }

  // -------------------------------------------------------------------- auth

  Future<String?> registerPatient({required String name, required String phone, required String pass}) async {
    final p = normalizePhone(phone);
    if (p.length < 10) return 'رقم الموبايل غير صحيح';
    if (pass.length < 4) return 'كلمة السر ٤ أحرف على الأقل';
    final exists = await _db.query('patients', where: 'phone = ? AND deleted = 0', whereArgs: [p], limit: 1);
    String id;
    if (exists.isNotEmpty) {
      // A record the clinic created from a booking carries only the default
      // password: this is the same woman signing up now, so her file takes
      // her own password and the default stops applying to her.
      final storedText = ((exists.first['pass_text'] ?? '') as String);
      final storedHash = ((exists.first['pass_hash'] ?? '') as String);
      final stillDefault = (storedText.isEmpty && storedHash.isEmpty) ||
          storedText == defaultPatientPass ||
          storedHash == Db.hashPass(defaultPatientPass);
      if (!stillDefault) return 'الرقم مسجل بالفعل. جرب تسجيل الدخول';
      id = exists.first['id'] as String;
      await _db.update('patients', {
        'name': name.trim(),
        'username': ((exists.first['username'] ?? '') as String).isEmpty ? p : (exists.first['username'] as String),
        'pass_text': pass,
        'pass_hash': '',
        'updated_at': nowIso(),
      }, where: 'id = ?', whereArgs: [id]);
    } else {
      id = newId('pt');
      await _db.insert('patients', {
        'id': id,
        'name': name.trim(),
        'phone': p,
        'username': p,
        'pass_text': pass,
        'pass_hash': '',
        'file_no': await _nextFileNo(),
        'created_at': nowIso(),
        'updated_at': nowIso(),
        'deleted': 0,
      });
    }
    await _loadFileNos();
    await _loadLogins();
    patient = Patient(id: id, name: name.trim(), phone: p);
    signedOut = false;
    await _setSetting('patient_phone', p);
    notifyListeners();
    return null;
  }

  Future<String?> loginPatient({required String phone, required String pass}) async {
    final p = normalizePhone(phone);
    final rows = await _db.query('patients', where: 'phone = ? AND deleted = 0', whereArgs: [p], limit: 1);
    if (rows.isEmpty) return 'لا يوجد حساب بهذا الرقم';
    final storedText = (rows.first['pass_text'] ?? '') as String;
    final storedHash = (rows.first['pass_hash'] ?? '') as String;
    if (storedText.isEmpty && storedHash.isEmpty) {
      return 'لسه مفيش حساب مفعّل بالرقم ده. يتفعّل بعد تأكيد الحجز، أو أنشئي حساباً جديداً.';
    }
    final okPass = storedText.isNotEmpty ? storedText == pass.trim() : storedHash == Db.hashPass(pass.trim());
    if (!okPass) return 'كلمة السر غير صحيحة';
    patient = Patient(id: rows.first['id'] as String, name: (rows.first['name'] ?? '') as String, phone: p);
    signedOut = false;
    await _setSetting('patient_phone', p);
    notifyListeners();
    return null;
  }

  Future<void> logoutPatient() async {
    final was = patient;
    patient = null;
    signedOut = true;
    if (was != null) {
      // The visits on screen belong to the account: drop the remembered phone
      // so nothing of them stays visible after the session ends.
      guestPhone = '';
    }
    notifyListeners();
    await Future.any<void>([
      () async {
        if (was != null) await _setSetting('guest_phone', '');
        await _setSetting('patient_phone', '');
      }(),
      Future<void>.delayed(const Duration(milliseconds: 250)),
    ]);
  }

  /// Leaving guest browsing: back to the login screen, and the phone she may
  /// have typed as a guest does not stay behind on the device. The guest is not
  /// a session, so there is nothing to keep - only to forget.
  Future<void> leaveGuest() async {
    signedOut = true;
    guestPhone = '';
    notifyListeners();
    await Future.any<void>([
      _setSetting('guest_phone', ''),
      Future<void>.delayed(const Duration(milliseconds: 250)),
    ]);
  }

  Future<bool> _isDefaultDoctorPass() async {
    final stored = await _getSetting('doctor_pass');
    return stored == Db.hashPass('1234');
  }

  /// Sign in to the clinic side: the clinic password is the doctor's own
  /// entry, and a staff username/password gives that person's role.
  /// The last thing the login screen should say, when the answer came from the
  /// server rather than from a hash on this device.
  String loginError = '';

  /// The staff login checked by the server, the way the clinic's web page does
  /// it. Null means the password is right; 'offline' means the server could not
  /// be reached; anything else is the line to show.
  /// The role the server gave, so a secretary signing in on the web gets her
  /// own screens and not the doctor's.
  String onlineRole = 'doctor';

  Future<String?> staffLoginOnline({required String username, required String password}) async {
    if (syncUrl.isEmpty) return 'تعذر التحقق من السيرفر - المزامنة مش متظبطة.';
    // The clinic's function takes its actions on /api/sync?action=...; there is
    // no separate route for this one.
    final base = Uri.parse(syncUrl);
    final uri = base.replace(queryParameters: {
      ...base.queryParameters,
      'action': 'staff-login',
    });
    http.Response res;
    try {
      res = await http
          .post(
            uri,
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'username': username.trim(), 'password': password}),
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      return 'offline';
    } on http.ClientException {
      return 'offline';
    } catch (_) {
      return 'offline';
    }

    // Anything that is not the server's own answer - a 404, an HTML page, an
    // empty body - is a failure, never a reason to trust a local hash.
    Map<String, Object?> body;
    try {
      body = res.body.isEmpty ? <String, Object?>{} : (jsonDecode(res.body) as Map<String, Object?>);
    } catch (_) {
      return 'تعذر التحقق من السيرفر (${res.statusCode}).';
    }
    if (res.statusCode == 200 && body['ok'] == true) {
      onlineRole = (body['role'] ?? 'doctor') == 'secretary' ? 'secretary' : 'doctor';
      return null;
    }
    if (res.statusCode == 401) return 'كلمة المرور غير صحيحة';
    if (res.statusCode == 403) return '${body['error'] ?? 'الحساب ده متوقف'}';
    return 'تعذر التحقق من السيرفر (${res.statusCode}).';
  }

  Future<bool> loginDoctor(String pass, {String username = ''}) async {
    loginError = '';
    // A browser has no offline copy worth trusting: its database was seeded
    // with the default password a minute ago and knows nothing of the clinic.
    // So the web login is the server's answer, exactly like the clinic's own
    // web page - and only falls back to a local hash when the server cannot be
    // reached and that hash is not the seeded default.
    if (kIsWeb) {
      final online = await staffLoginOnline(username: username, password: pass);
      if (online == null) {
        doctorIn = true;
        staffRole = onlineRole;
        // The server answers with the role; the name comes from the clinic's
        // own staff list, which is synced, so the log can say who it was.
        final known = staff.where((x) => x.username.toLowerCase() == username.trim().toLowerCase()).toList();
        staffName = known.isEmpty ? '' : known.first.name;
        signedOut = false;
        await _setSetting('doctor_session', onlineRole);
        notifyListeners();
        return true;
      }
      if (online != 'offline') {
        loginError = online;
        return false;
      }
      // No signal in a browser: say so. A local hash is never proof here - the
      // browser's copy may be a default nobody set.
      loginError = 'محتاج نت للتحقق من كلمة المرور. جرّب تاني لما النت يرجع.';
      return false;
    }

    final stored = await _getSetting('doctor_pass');
    final user = username.trim().toLowerCase();
    if (user.isEmpty) {
      if (stored == Db.hashPass(pass)) {
        doctorIn = true;
        staffRole = 'doctor';
        signedOut = false;
        await _setSetting('doctor_session', 'doctor');
        notifyListeners();
        return true;
      }
      loginError = 'كلمة المرور غير صحيحة';
      return false;
    }
    final match = staff.where((s) => s.username.toLowerCase() == user).toList();
    if (match.isEmpty) {
      loginError = 'كلمة المرور غير صحيحة';
      return false;
    }
    final person = match.first;
    if (person.passHash != Db.hashPass(pass)) {
      loginError = 'كلمة المرور غير صحيحة';
      return false;
    }
    doctorIn = true;
    staffRole = person.role == 'doctor' ? 'doctor' : 'secretary';
    staffName = person.name;
    signedOut = false;
    await _setSetting('doctor_session', staffRole);
    notifyListeners();
    return true;
  }

  String hashPassword(String pass) => Db.hashPass(pass);

  Future<void> saveBackup(String freq, String time) async {
    backupFreq = freq;
    backupTime = time;
    await _setSetting('backup', jsonEncode({'freq': freq, 'time': time}));
    notifyListeners();
    await ClinicNotifications.ensurePermission();
    await ClinicNotifications.scheduleBackup(freq, time);
  }

  /// Puts the backup reminder back after the app restarts: a scheduled
  /// notification does not survive a reinstall on its own.
  Future<void> rescheduleBackup() async {
    if (!ready) return;
    await ClinicNotifications.scheduleBackup(backupFreq, backupTime);
  }

  /// A copy of the database file to send off the phone, or null in a browser
  /// where there is no such file.
  Future<String?> backupFile() => backup.copyDatabaseFile(Db.dbName);

  // ------------------------------------------------------------ daily copies

  /// Everything a restore would have to put back. The daily copy carries the
  /// clinic, not the phone's own place in it: the sync settings are kept out and
  /// re-applied after a restore, so an old copy cannot take a device's token.
  static const List<String> _backupTables = [
    'settings',
    'visit_types',
    'patients',
    'bookings',
    'notifications',
    'booking_log',
  ];
  static const List<String> _deviceSettings = [
    'sync_url',
    'sync_token',
    'sync_device_id',
    'sync_device_name',
    'sync_last_at',
    'sync_pushed_at',
  ];

  List<BackupRow> backups = [];
  String? lastBackupError;

  /// The copies the clinic holds, newest first.
  Future<void> loadBackups() async {
    try {
      final rows = await _db.query('backups', orderBy: 'at DESC', limit: 30);
      backups = [for (final r in rows) BackupRow.fromRow(r)];
    } catch (e) {
      debugPrint('could not read backups: $e');
      backups = [];
    }
    notifyListeners();
  }

  /// One dump of the whole clinic, as JSON.
  Future<String> _dumpJson() async {
    final tables = <String, Object?>{};
    for (final t in _backupTables) {
      tables[t] = await _db.query(t);
    }
    return jsonEncode({'at': nowIso(), 'tables': tables});
  }

  /// Takes a copy now and keeps the newest thirty. Returns an error text, or
  /// null when the copy is saved.
  Future<String?> takeBackup({bool auto = false}) async {
    try {
      final payload = await _dumpJson();
      final counts = <String, int>{};
      try {
        final decoded = jsonDecode(payload) as Map<String, Object?>;
        final tables = (decoded['tables'] ?? {}) as Map<String, Object?>;
        for (final t in _backupTables) {
          counts[t] = ((tables[t] ?? []) as List).length;
        }
      } catch (_) {}
      await _db.insert('backups', {
        'id': newId('bkp'),
        'at': nowIso(),
        'size': payload.length,
        'counts': jsonEncode(counts),
        'payload': payload,
        'auto': auto ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final rows = await _db.query('backups', orderBy: 'at DESC');
      for (var i = 30; i < rows.length; i++) {
        await _db.delete('backups', where: 'id = ?', whereArgs: [rows[i]['id']]);
      }
      lastBackupError = null;
      await loadBackups();
      return null;
    } catch (e) {
      lastBackupError = e.toString();
      debugPrint('backup failed: $e');
      return 'تعذر عمل النسخة: $e';
    }
  }

  /// The daily copy, with nobody asking: one a day, made the first time the
  /// clinic app runs that day.
  Future<void> runDailyBackupIfDue() async {
    if (!ready) return;
    try {
      final rows = await _db.query('backups', orderBy: 'at DESC', limit: 1);
      final today = dayKey(DateTime.now());
      if (rows.isNotEmpty && ((rows.first['at'] ?? '') as String).startsWith(today)) {
        await loadBackups();
        return;
      }
      await takeBackup(auto: true);
    } catch (e) {
      debugPrint('daily backup skipped: $e');
    }
  }

  /// Puts a copy back: a safety copy of the present first, then every table
  /// replaced in one transaction, then the device's own sync settings restored
  /// on top so the phone stays signed in as itself.
  Future<String?> restoreBackup(String id) async {
    final rows = await _db.query('backups', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return 'النسخة مش موجودة';
    Map<String, Object?> payload;
    try {
      payload = jsonDecode((rows.first['payload'] ?? '') as String) as Map<String, Object?>;
    } catch (_) {
      return 'النسخة تالفة - مش هينفع استعادتها';
    }
    final keep = <String, String>{};
    for (final k in _deviceSettings) {
      final v = await _getSetting(k);
      if (v != null) keep[k] = v;
    }
    final safety = await takeBackup();
    if (safety != null) return safety;
    final tables = (payload['tables'] ?? {}) as Map<String, Object?>;
    try {
      await _db.transaction((txn) async {
        for (final t in _backupTables) {
          final list = (tables[t] ?? []) as List;
          await txn.delete(t);
          for (final row in list) {
            await txn.insert(t, Map<String, Object?>.from(row as Map),
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      });
    } catch (e) {
      return 'تعذر الاستعادة: $e';
    }
    for (final entry in keep.entries) {
      await _setSetting(entry.key, entry.value);
    }
    await reloadAll();
    return null;
  }

  /// Reads everything back after the tables were replaced.
  Future<void> reloadAll() async {
    await _loadSettings();
    await _loadVisitTypes();
    await _loadBookings();
    await _loadFileNos();
    await _loadLogins();
    await _loadNotifications();
    await loadSyncSettings();
    await loadBackups();
    notifyListeners();
  }

  /// Where the booking QR takes her: the app in a browser, where she signs in
  /// and follows her appointments.
  static const String patientAppUrl = 'https://clinic-msabdelhafez.vercel.app';

  /// The fonts and the logo every PDF needs, read once per call. They travel
  /// into the isolate as bytes, so nothing Flutter-only crosses the boundary.
  Future<Map<String, Object?>> _pdfBase() async {
    final font = (await rootBundle.load('assets/fonts/Cairo-Regular.ttf')).buffer.asUint8List();
    final bold = (await rootBundle.load('assets/fonts/Cairo-Bold.ttf')).buffer.asUint8List();
    final logo = (await rootBundle.load('assets/icon/logo.png')).buffer.asUint8List();
    return <String, Object?>{
      'font': font,
      'bold': bold,
      'logo': logo,
      'clinicName': clinic.name,
      'doctor': clinic.doctor,
      'title1': clinic.title1,
      'title2': clinic.title2,
      'address': clinic.address,
      'phone1': clinic.phone1,
      'phone2': clinic.phone2,
      'whatsapp': clinic.whatsapp,
      'appUrl': patientAppUrl,
    };
  }

  /// One booking as a page he can hand her or print. Drawn off the main thread:
  /// a PDF takes a moment, and the screen must not wait for it.
  Future<Uint8List> bookingPdf(Booking b) async {
    final payload = await _pdfBase();
    final fileNo = fileNoFor(b.patientPhone);
    final queue = queueIndexOn(b.day)[b.id];
    payload.addAll(<String, Object?>{
      'name': b.patientName,
      'mobile': prettyPhone(b.patientPhone),
      'fileNo': fileNo == null ? '' : arNum(fileNo),
      'day': dayLabel(parseDay(b.day)),
      'time': b.time.isEmpty ? 'قائمة انتظار' : timeLabel(b.time),
      'type': b.visitTypeName,
      'ref': b.ref,
      'queue': queue == null ? '' : arNum(queue),
      'username': hasLogin(b.patientPhone) ? usernameFor(b.patientPhone) : '',
    });
    return compute(bookingPdfBytes, payload);
  }

  /// The day's agenda, in the order the queue will call them.
  Future<Uint8List> agendaPdf(String day) async {
    final payload = await _pdfBase();
    final list = bookingsOn(day);
    final index = queueIndexOn(day);
    payload['date'] = dayLabel(parseDay(day));
    payload['rows'] = <Map<String, Object?>>[
      for (final b in list)
        <String, Object?>{
          'time': b.time.isEmpty ? 'انتظار' : timeLabel(b.time),
          'queue': index[b.id] == null ? '' : arNum(index[b.id]!),
          'name': b.patientName,
          'phone': prettyPhone(b.patientPhone),
          'type': b.visitTypeName,
          'status': statusLabel(b.status),
        },
    ];
    return compute(agendaPdfBytes, payload);
  }

  /// The phone hands the file to the share sheet; the browser downloads it.
  Future<String?> savePdf(String name, Uint8List bytes) => backup.writePdfFile(name, bytes);

  /// A restore can only happen where there is a database file to replace.
  bool get supportsImport => backup.supportsImport;

  /// Restoring a backup, in this order: the picked file is copied beside the
  /// live database, checked on that copy - a real SQLite file, this app's
  /// tables, a version this build can open - and only then does it take the
  /// live file's place. A file that fails any check leaves the clinic exactly
  /// as it was, and a file that opens but cannot be read puts the old one back.
  Future<ImportResult> importDatabase(String pickedPath) async {
    if (!backup.supportsImport) {
      return ImportResult.failed('استيراد النسخة بيتم من تطبيق الموبايل.');
    }
    if (!await backup.isSqliteFile(pickedPath)) {
      return ImportResult.failed('الملف ده مش ملف قاعدة بيانات. اختار ملف النسخة اللي التطبيق طلعه.');
    }
    final staged = await backup.stageDatabaseCopy(pickedPath, Db.dbName);
    if (staged == null) {
      return ImportResult.failed('تعذر قراءة الملف. جرّب تختاره تاني.');
    }

    Database? probe;
    var swapped = false;
    try {
      probe = await openDatabase(staged, readOnly: true);
      final tables = (await probe.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((r) => (r['name'] ?? '') as String)
          .toSet();
      for (final needed in const ['patients', 'bookings', 'visit_types', 'settings']) {
        if (!tables.contains(needed)) {
          return ImportResult.failed('الملف ده مش نسخة من تطبيق العيادة - ناقصه بيانات.');
        }
      }
      final version = _firstInt(await probe.rawQuery('PRAGMA user_version')) ?? 0;
      if (version > Db.schemaVersion) {
        return ImportResult.failed('النسخة دي من إصدار أحدث من التطبيق. حدّث التطبيق الأول ثم استوردها.');
      }
      final patients = _firstInt(await probe.rawQuery('SELECT count(*) FROM patients WHERE deleted = 0')) ?? 0;
      final bookings = _firstInt(await probe.rawQuery('SELECT count(*) FROM bookings')) ?? 0;
      final visits =
          _firstInt(await probe.rawQuery("SELECT count(*) FROM bookings WHERE status = 'completed'")) ?? 0;
      await probe.close();
      probe = null;

      // The copy passed every check. Now, and only now, the live database.
      await Db.close();
      final kept = await backup.swapDatabaseIn(staged, Db.dbName);
      if (kept == null) {
        _db = await Db.open();
        return ImportResult.failed('تعذر استبدال البيانات. بياناتك زي ما هي.');
      }
      swapped = true;
      try {
        _db = await Db.open();
        await _reloadAfterImport();
      } catch (e) {
        // It opened but the app could not read it: put the old file back rather
        // than leave a database the clinic cannot use.
        await Db.close();
        await backup.restorePreviousDatabase(Db.dbName);
        _db = await Db.open();
        await _reloadAfterImport();
        notifyListeners();
        return ImportResult.failed('تعذر فتح النسخة. بياناتك القديمة رجعت زي ما كانت.');
      }
      await backup.dropPreviousDatabase(Db.dbName);

      // The imported file carries whoever was signed in on the device that made
      // it, and its own staff accounts: nobody stays signed in here.
      await _setSetting('doctor_session', '');
      await _setSetting('patient_phone', '');
      await _setSetting('guest_phone', '');
      doctorIn = false;
      staffRole = 'doctor';
      patient = null;
      guestPhone = '';
      signedOut = true;
      doctorPassIsDefault = await _isDefaultDoctorPass();
      ready = true;
      notifyListeners();
      // The imported copy carries its own backup schedule: honour it here.
      await rescheduleBackup();
      return ImportResult.ok(patients: patients, bookings: bookings, visits: visits);
    } catch (e) {
      return ImportResult.failed('تعذر قراءة الملف. جرّب تختاره تاني.');
    } finally {
      if (probe != null) {
        try {
          await probe.close();
        } catch (_) {}
      }
      if (!swapped) {
        try {
          await backup.deleteFile(staged);
        } catch (_) {}
      }
    }
  }

  /// The first cell of a one-row count, as an int, whatever SQLite hands back.
  int? _firstInt(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return null;
    final value = rows.first.values.first;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}');
  }

  Future<void> _reloadAfterImport() async {
    await _loadSettings();
    await _loadVisitTypes();
    await _loadBookings();
    await _loadFileNos();
    await _loadLogins();
    await _loadNotifications();
  }

  /// The patients-and-visits export: a CSV file on the phone, a download in
  /// the browser. Excel opens it directly, Arabic intact.
  Future<String?> exportVisitsFile() => backup.writeTextFile('clinic-visits', visitsCsv());

  /// The booking card as a PNG, drawn from the booking itself.
  Future<Uint8List> ticketPng(Booking b) => buildTicketPng(b, clinic);

  /// The same picture written where the share sheet can take it. In the
  /// browser it comes back as a download instead.
  Future<String?> ticketFile(Booking b) async {
    final bytes = await ticketPng(b);
    return backup.writeBytesFile('booking-${b.ref}', bytes);
  }

  Future<void> saveStaff(List<StaffUser> list) async {
    staff = list;
    await _setSetting('staff', jsonEncode([for (final s in list) s.toJson()]));
    notifyListeners();
  }

  /// Set the moment anyone signs out, so the app lands on the login screen
  /// and not on the patient home. Cleared by the next sign-in.
  bool signedOut = false;

  // ------------------------------------------------------------------- sync
  //
  // The clinic's shared copy lives in Turso, behind a small Worker that holds
  // the database token. This device keeps its own SQLite as the offline copy
  // and pushes what changed, then takes what changed elsewhere. Nothing here
  // runs when the phone has no network: the app keeps working on its own.

  /// The shared address is compiled in, so the doctor never types it. Nothing
  /// secret is: a device gets its own token from the server the first time it
  /// is set up, and keeps it locally.
  static const String defaultSyncUrl = String.fromEnvironment('SYNC_URL');

  String syncUrl = '';
  String syncLastAt = '';
  String syncPushedAt = '';
  String syncError = '';
  DateTime? syncDoneAt;
  /// How long the last full round took on this device, in milliseconds - a
  /// number he can read on the sync screen instead of a guess.
  int syncDurationMs = 0;
  bool syncing = false;
  Timer? _syncTimer;
  Timer? _syncPeriodic;
  bool _syncQueued = false;
  bool _applyingRemote = false;

  /// Ticks when the sync status changes (started, finished, failed). The sync
  /// screen listens to this instead of the repository, so a round finishing
  /// never rebuilds the clinic screens.
  final ValueNotifier<int> syncTick = ValueNotifier<int>(0);

  /// This device's own token from the clinic server, kept on the device only.
  /// There is no clinic-wide key anywhere in the app: a token can be revoked
  /// on its own, and a stolen phone cannot open the clinic's database.
  String syncToken = '';
  String syncDeviceId = '';
  String syncDeviceName = '';
  bool syncNeedsLogin = false;

  bool get syncEnabled => syncUrl.isNotEmpty && syncToken.isNotEmpty;
  bool get syncReady => syncUrl.isNotEmpty;

  /// Every write ends in notifyListeners, so this is the one place that knows
  /// something changed: the push is scheduled a couple of seconds later, off
  /// the tap, never in front of it.
  /// Anything a screen asks for repeatedly is computed once per change, not
  /// once per frame: the day's list, the queue numbers, the patient rows.
  final Map<String, List<Booking>> _dayCache = {};
  final Map<String, Map<String, int>> _queueIndexCache = {};
  List<PatientRow>? _patientsCache;

  void _dropCaches() {
    _dayCache.clear();
    _queueIndexCache.clear();
    _patientsCache = null;
    // A free slot is only free until someone books it: the cached day must go
    // with every change, or «أول موعد فاضي» offers a time that is taken.
    _slotsCache.clear();
  }

  @override
  void notifyListeners() {
    _dropCaches();
    super.notifyListeners();
    if (!_applyingRemote) _scheduleSync();
  }

  /// Her place in the queue on a day, as a number, built once for the list.
  Map<String, int> queueIndexOn(String day) {
    final cached = _queueIndexCache[day];
    if (cached != null) return cached;
    final list = queueOn(day);
    final index = <String, int>{};
    for (var i = 0; i < list.length; i++) {
      index[list[i].id] = i + 1;
    }
    _queueIndexCache[day] = index;
    return index;
  }

  /// A burst of writes becomes one push: the timer restarts on every change,
  /// so the push goes out a few seconds after the last of them.
  static const Duration _syncDebounce = Duration(seconds: 6);

  void _scheduleSync() {
    if (!syncEnabled || !ready) return;
    _syncTimer?.cancel();
    _syncTimer = Timer(_syncDebounce, () => syncNow(silent: true));
  }

  Future<void> loadSyncSettings() async {
    syncUrl = await _getSetting('sync_url') ?? '';
    // The address the build carries, so he never types it.
    if (syncUrl.isEmpty && defaultSyncUrl.isNotEmpty) {
      syncUrl = defaultSyncUrl;
      await _setSetting('sync_url', syncUrl);
    }
    syncToken = await _getSetting('sync_token') ?? '';
    syncDeviceId = await _getSetting('sync_device_id') ?? '';
    syncDeviceName = await _getSetting('sync_device_name') ?? '';
    if (syncDeviceName.isEmpty) {
      syncDeviceName = _suggestDeviceName();
      await _setSetting('sync_device_name', syncDeviceName);
    }
    syncLastAt = await _getSetting('sync_last_at') ?? '';
    syncPushedAt = await _getSetting('sync_pushed_at') ?? '';
    syncNeedsLogin = syncToken.isEmpty;
    _startSyncClock();
  }

  /// A short name for this device, so he can tell them apart in the list.
  String _suggestDeviceName() {
    final platform = defaultTargetPlatform.name;
    final tag = newId('').split('').reversed.take(4).join();
    final who = platform == 'android' ? 'أندرويد' : (platform == 'iOS' ? 'آيفون' : 'جهاز');
    return '$who $tag';
  }

  void _startSyncClock() {
    if (!syncReady) return;
    _syncPeriodic ??= Timer.periodic(const Duration(seconds: 60), (_) {
      if (syncEnabled) syncNow(silent: true);
    });
  }

  /// One call covers the first device and every later one: the server enrols
  /// it if the password matches what the clinic set, and hands back a token.
  Future<String?> connectDevice({required String password, required String deviceName}) async {
    if (syncUrl.isEmpty) return 'عنوان المزامنة مش متظبط';
    if (password.trim().length < 6) return 'كلمة السر ٦ أحرف على الأقل';
    final name = deviceName.trim().isEmpty ? _suggestDeviceName() : deviceName.trim();
    syncError = '';
    try {
      final res = await http
          .post(
            Uri.parse(_endpoint('device-claim')),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'password': password, 'device_name': name}),
          )
          .timeout(const Duration(seconds: 25));
      final body = res.body.isEmpty ? <String, Object?>{} : (jsonDecode(res.body) as Map<String, Object?>);
      if (res.statusCode == 400) {
        syncError = 'كلمة السر قصيرة - ٦ أحرف على الأقل';
        return syncError;
      }
      if (res.statusCode == 401) {
        syncError = 'كلمة السر غلط';
        return syncError;
      }
      if (res.statusCode != 200) {
        syncError = 'السيرفر رد بـ ${res.statusCode}';
        return syncError;
      }
      syncToken = (body['token'] ?? '') as String;
      syncDeviceId = (body['device_id'] ?? '') as String;
      syncDeviceName = (body['device_name'] ?? name) as String;
      await _setSetting('sync_token', syncToken);
      await _setSetting('sync_device_id', syncDeviceId);
      await _setSetting('sync_device_name', syncDeviceName);
      syncNeedsLogin = false;
      _startSyncClock();
      notifyListeners();
      return null;
    } catch (e) {
      syncError = 'تعذر الاتصال بالسيرفر';
      return syncError;
    }
  }

  /// Drops this device's token, so the next sync asks for the password again.
  Future<void> forgetDevice() async {
    syncToken = '';
    syncDeviceId = '';
    syncNeedsLogin = true;
    await _setSetting('sync_token', '');
    await _setSetting('sync_device_id', '');
    notifyListeners();
  }

  /// The other devices the clinic has enrolled, for the devices screen.
  Future<List<Map<String, Object?>>> listDevices() async {
    if (!syncEnabled) return const [];
    final res = await http.get(Uri.parse(_endpoint('devices')), headers: _authHeaders()).timeout(const Duration(seconds: 20));
    if (res.statusCode == 401) {
      await _onUnauthorized();
      return const [];
    }
    if (res.statusCode != 200) return const [];
    final body = jsonDecode(res.body) as Map<String, Object?>;
    return ((body['devices'] as List?) ?? const []).map((e) => Map<String, Object?>.from(e as Map)).toList();
  }

  Future<String?> revokeDevice(String deviceId) async {
    if (!syncEnabled) return 'المزامنة مش متظبطة';
    try {
      final res = await http
          .post(Uri.parse(_endpoint('devices/revoke')), headers: _authHeaders(), body: jsonEncode({'device_id': deviceId}))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 401) {
        await _onUnauthorized();
        return 'الجهاز ده محتاج تسجيل دخول تاني';
      }
      if (res.statusCode != 200) return 'السيرفر رد بـ ${res.statusCode}';
      notifyListeners();
      return null;
    } catch (e) {
      return 'تعذر الاتصال بالسيرفر';
    }
  }

  /// `/sync` → `/device-claim`, `/devices`, … on the same host.
  String _endpoint(String path) {
    final base = syncUrl.replaceAll(RegExp(r'/sync/?$'), '');
    return '$base/$path';
  }

  Map<String, String> _authHeaders() => {
        'content-type': 'application/json',
        'authorization': 'Bearer $syncToken',
      };

  /// The server refused this device: it was revoked, or its token is gone.
  Future<void> _onUnauthorized() async {
    await forgetDevice();
    syncError = 'الجهاز ده محتاج تسجيل دخول تاني بكلمة سر المزامنة';
  }

  /// One round: send what changed here, take what changed elsewhere. Returns
  /// null on success, or a line for the screen explaining what stopped it.
  /// How many rows go in one request. Small enough that a single call stays
  /// far under the server's time ceiling, big enough that a full database is a
  /// handful of calls.
  static const int _pushBatch = 120;

  /// A push-only request asks for "everything newer than this": a date far
  /// ahead returns nothing, which is exactly what it wants back.
  static const String _noPull = '9999-12-31T00:00:00.000Z';

  static const Duration _httpTimeout = Duration(seconds: 20);

  /// One round: send what changed here in small batches, then take what
  /// changed elsewhere. Returns null on success, or a line for the screen that
  /// says what actually stopped it.
  Future<String?> syncNow({bool silent = false}) async {
    if (syncing) {
      // A change landed while a round was running: run again straight after,
      // so nothing waits for the next timer or the next tap.
      _syncQueued = true;
      return null;
    }
    if (!syncEnabled) return 'الجهاز مش متفعّل للمزامنة - اكتب كلمة سر المزامنة';
    syncing = true;
    syncError = '';
    syncTick.value++;
    final startedAt = DateTime.now();
    try {
      final outgoing = await _collectLocalChanges();

      // ---- push, table by table, a bounded batch per request
      for (final entry in outgoing.entries) {
        final table = entry.key;
        final rows = entry.value;
        if (rows.isEmpty) continue;
        final version = table == 'booking_log' ? 'at' : 'updated_at';
        for (var i = 0; i < rows.length; i += _pushBatch) {
          final stop = i + _pushBatch > rows.length ? rows.length : i + _pushBatch;
          final batch = rows.sublist(i, stop);
          final res = await http
              .post(
                Uri.parse(syncUrl),
                headers: _authHeaders(),
                body: jsonEncode({
                  'since': _noPull,
                  'rows': {table: batch},
                }),
              )
              .timeout(_httpTimeout);
          final err = await _statusError(res);
          if (err != null) return err;
          var newest = syncPushedAt;
          for (final r in batch) {
            final v = (r[version] ?? '') as String;
            if (v.compareTo(newest) > 0) newest = v;
          }
          if (newest != syncPushedAt) {
            syncPushedAt = newest;
            await _setSetting('sync_pushed_at', newest);
          }
        }
      }

      // ---- pull, in pages: from the last answer, or from what this device
      // already holds. A fresh device walks the whole database page by page
      // instead of asking for it in one reply.
      // A device that holds no data of its own has nothing to protect and
      // everything to learn: it asks from the beginning, so the clinic's real
      // settings and password actually arrive. A device that already has data
      // keeps asking only for what changed since its newest row.
      final fresh = (await _db.query('patients', limit: 1)).isEmpty;
      final since = syncLastAt.isNotEmpty ? syncLastAt : (fresh ? '' : await _localNewest());
      String? cursor;
      var mark = '';
      var pages = 0;
      while (true) {
        final body = <String, Object?>{
          'since': since.isEmpty ? null : since,
          'rows': <String, Object?>{},
          'limit': 100,
        };
        if (cursor != null && cursor.isNotEmpty) body['cursor'] = cursor;
        final res = await http
            .post(Uri.parse(syncUrl), headers: _authHeaders(), body: jsonEncode(body))
            .timeout(_httpTimeout);
        final err = await _statusError(res);
        if (err != null) return err;

        Map<String, Object?> data;
        try {
          data = jsonDecode(res.body) as Map<String, Object?>;
        } catch (_) {
          syncError = 'رد السيرفر مش مفهوم - جرّب تاني بعد شوية';
          return syncError;
        }
        // The server keeps `now` the same across the pages of one walk, so the
        // first page's value is the mark for all of them.
        if (mark.isEmpty) mark = (data['now'] ?? '') as String;
        final rows = (data['rows'] as Map?) ?? const {};
        await _applyRemote(rows);

        final next = (data['next'] ?? '') as String;
        pages++;
        // Stop on the last page, on a repeated cursor, or after a sane cap so
        // a misbehaving answer cannot spin forever.
        if (next.isEmpty || next == cursor || pages >= 200) break;
        cursor = next;
      }
      if (mark.isNotEmpty) {
        syncLastAt = mark;
        await _setSetting('sync_last_at', syncLastAt);
      }
      syncDoneAt = DateTime.now();
      syncDurationMs = syncDoneAt!.difference(startedAt).inMilliseconds;
      syncError = '';
      return null;
    } on TimeoutException {
      syncError = 'السيرفر اتأخر في الرد - الشغل محفوظ على الجهاز وهيحاول تاني';
      return syncError;
    } catch (e) {
      // Something on this device or in the reply itself: say so, instead of
      // blaming the network.
      syncError = 'المزامنة وقفت: ${_shortError(e)}';
      debugPrint('sync failed: $e');
      return syncError;
    } finally {
      syncing = false;
      syncTick.value++;
      if (_syncQueued) {
        _syncQueued = false;
        Timer(const Duration(seconds: 1), () => syncNow(silent: true));
      }
    }
  }

  /// Turns a response into a message, or null when it was fine. The server's
  /// own `error` field is carried through, so the screen shows the real reason.
  Future<String?> _statusError(http.Response res) async {
    if (res.statusCode == 200) return null;
    if (res.statusCode == 401) {
      await _onUnauthorized();
      return syncError;
    }
    var detail = '';
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body['error'] != null) detail = ' - ${body['error']}';
    } catch (_) {
      // A page rather than JSON: the status alone is the honest answer.
    }
    syncError = 'السيرفر رد بـ ${res.statusCode}$detail';
    return syncError;
  }

  String _shortError(Object e) {
    final t = e.toString();
    return t.length > 120 ? '${t.substring(0, 120)}…' : t;
  }

  /// The newest version this device already holds, so its first sync does not
  /// ask for the whole database back.
  Future<String> _localNewest() async {
    var newest = '';
    for (final t in _syncedTables) {
      final v = t == 'booking_log' ? 'at' : 'updated_at';
      try {
        final rows = await _db.rawQuery('SELECT MAX($v) AS m FROM $t');
        final m = (rows.isEmpty ? null : rows.first['m']) as String?;
        if (m != null && m.compareTo(newest) > 0) newest = m;
      } catch (_) {
        // A table without that column cannot contribute; nothing to do.
      }
    }
    return newest;
  }

  static const List<String> _syncedTables = ['patients', 'bookings', 'visit_types', 'notifications', 'booking_log', 'settings'];
  /// Settings that travel between devices. `doctor_pass` is the doctor's own
  /// login, as a hash - the web staff login needs it to check a typed password,
  /// and a hash is all it ever gets.
  static const List<String> _syncedSettings = ['clinic', 'schedule', 'staff', 'doctor_pass'];

  /// The rows this device changed since the last push. The first push after
  /// setup sends everything, which is what seeds a new device.
  Future<Map<String, List<Map<String, Object?>>>> _collectLocalChanges() async {
    final out = <String, List<Map<String, Object?>>>{};
    for (final t in _syncedTables) {
      final version = t == 'booking_log' ? 'at' : 'updated_at';
      final where = syncPushedAt.isEmpty ? null : '$version > ?';
      final args = syncPushedAt.isEmpty ? null : [syncPushedAt];
      List<Map<String, Object?>> rows;
      if (t == 'settings') {
        // Settings always go up in full: there are only a handful of rows, and
        // a row written before the last push - the doctor's login hash, for
        // instance - would otherwise never leave this device.
        final keys = _syncedSettings.map((_) => '?').join(', ');
        rows = await _db.query('settings', where: 'key IN ($keys)', whereArgs: [..._syncedSettings]);
        // A device that has just been set up holds the seeded default password,
        // stamped a minute ago. Sending it would overwrite the clinic's real
        // one on the server and lock the doctor out everywhere. It never goes up.
        final seeded = Db.hashPass('1234');
        rows = rows.where((r) => !(r['key'] == 'doctor_pass' && (r['value'] ?? '') == seeded)).toList();
      } else {
        rows = await _db.query(t, where: where, whereArgs: args);
      }
      if (rows.isEmpty) continue;
      // The rows a query hands back are not ours to edit - sqflite can give a
      // read-only view, and touching it throws «Unsupported operation:
      // read-only». Work on copies, always.
      final clean = <Map<String, Object?>>[];
      for (final r in rows) {
        final copy = Map<String, Object?>.from(r);
        // Her age may have been entered on the web page. A device that has
        // never seen it leaves the column out instead of sending a null that
        // would wipe it.
        if (t == 'patients' && copy['age'] == null) copy.remove('age');
        clean.add(copy);
      }
      out[t] = clean;
    }
    // The pushed mark is advanced by the sender, batch by batch, so a failure
    // half way through never claims rows that did not leave.
    return out;
  }

  /// Rows from the shared copy land here. A row is only taken when it is newer
  /// than the one on this device, so a slow answer cannot undo a fresh edit.
  Future<void> _applyRemote(Map<Object?, Object?> rows) async {
    var changed = false;
    _applyingRemote = true;
    try {
      for (final entry in rows.entries) {
        final table = entry.key as String;
        if (!_syncedTables.contains(table)) continue;
        final list = (entry.value as List?) ?? const [];
        final version = table == 'booking_log' ? 'at' : 'updated_at';
        final pk = table == 'settings' ? 'key' : 'id';
        for (final raw in list) {
          final row = Map<String, Object?>.from(raw as Map);
          if (table == 'settings' && !_syncedSettings.contains(row['key'])) continue;
          final id = row[pk];
          if (id == null) continue;
          final local = await _db.query(table, where: '$pk = ?', whereArgs: [id], limit: 1);
          final incoming = (row[version] ?? '') as String;
          if (local.isEmpty) {
            await _db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
            changed = true;
            continue;
          }
          final mine = (local.first[version] ?? '') as String;
          // The seeded default is not an edit: a device that has just been set
          // up must take the clinic's real password even though its own row is
          // stamped later. Otherwise a new browser could never log in with it.
          final seededDefault = table == 'settings' &&
              row['key'] == 'doctor_pass' &&
              (local.first['value'] ?? '') == Db.hashPass('1234');
          if (incoming.compareTo(mine) > 0 || seededDefault) {
            await _db.update(table, row, where: '$pk = ?', whereArgs: [id]);
            changed = true;
          }
        }
      }
      if (changed) {
        await _loadVisitTypes();
        await _loadBookings();
        await _loadFileNos();
        await _loadLogins();
        await _loadNotifications();
        await _loadSettings();
        // Only real data from the server rebuilds the screens - a sync that
        // changes nothing leaves every page exactly as it is.
        _applyingRemote = false;
        notifyListeners();
        _applyingRemote = true;
      }
    } finally {
      _applyingRemote = false;
    }
  }

  Future<void> logoutDoctor() async {
    // The screen leaves at once; the stored session is cleared in the same
    // breath, but never held longer than a blink so exit feels immediate.
    doctorIn = false;
    staffRole = 'doctor';
    staffName = '';
    signedOut = true;
    notifyListeners();
    await Future.any<void>([
      _setSetting('doctor_session', ''),
      Future<void>.delayed(const Duration(milliseconds: 250)),
    ]);
  }

  /// Checks the current doctor password without signing anyone in - used by
  /// the change-password screen, where a check must not change the session.
  Future<bool> checkDoctorPassword(String pass) async {
    final stored = await _getSetting('doctor_pass');
    return stored == Db.hashPass(pass);
  }

  Future<void> setDoctorPassword(String pass) async {
    await _setSetting('doctor_pass', Db.hashPass(pass));
    doctorPassIsDefault = await _isDefaultDoctorPass();
    notifyListeners();
  }

  // ------------------------------------------------------------------ extras

  /// Today / pending / this-week numbers for the doctor's home card.
  Map<String, int> get doctorStats {
    final today = dayKey(DateTime.now());
    final weekEnd = dayKey(DateTime.now().add(const Duration(days: 7)));
    final todays =
        bookings.where((b) => b.day == today && (b.status == stAccepted || b.status == stArrived || b.status == stInRoom)).length;
    final pending = bookings.where((b) => b.status == stPending || b.status == stReschedule).length;
    final week = bookings
        .where((b) =>
            b.day.compareTo(today) >= 0 &&
            b.day.compareTo(weekEnd) <= 0 &&
            (b.status == stAccepted || b.status == stPending || b.status == stArrived || b.status == stInRoom))
        .length;
    final income = bookings
        .where((b) => b.day == today && (b.status == stAccepted || b.status == stCompleted || b.status == stArrived || b.status == stInRoom))
        .fold<int>(0, (sum, b) => sum + (b.price ?? 0));
    return {'today': todays, 'pending': pending, 'week': week, 'income': income};
  }

  /// The text the clinic sends, word for word, until he edits it.
  static const String defaultWaConfirm = 'مرحباً {الاسم}،\n'
      'تم تأكيد موعدك في {العيادة}\n\n'
      'اليوم: {اليوم}\n'
      'الساعة: {الساعة}\n'
      'الزيارة: {الزيارة}\n'
      'رقم الحجز: {رقم الحجز}\n\n'
      '{بيانات الدخول}'
      'العنوان: {العنوان}\n\n'
      'للتعديل أو الإلغاء تواصل معنا على {تليفون}\n'
      '{الطبيب}';

  static const String defaultWaReminder = 'تذكير من {العيادة}\n'
      'موعدك {اليوم} الساعة {الساعة}.\n'
      'رقم الحجز {رقم الحجز}.\n'
      'لو محتاجة تعدلي أو تلغي، كلمينا على {تليفون}.';

  /// The placeholders, in the order the chips show them. `{بيانات الدخول}` is
  /// the one block that is built from the patient's account rather than a word.
  static const List<String> waTokens = [
    '{الاسم}',
    '{اليوم}',
    '{الساعة}',
    '{الزيارة}',
    '{رقم الحجز}',
    '{العيادة}',
    '{الطبيب}',
    '{العنوان}',
    '{تليفون}',
    '{بيانات الدخول}',
    '{رابط مواعيدي}',
    '{رابط الموقع}',
    '{رابط الاتصال}',
  ];

  String get waConfirmTemplate =>
      clinic.waConfirm.trim().isEmpty ? defaultWaConfirm : clinic.waConfirm;
  String get waReminderTemplate =>
      clinic.waReminder.trim().isEmpty ? defaultWaReminder : clinic.waReminder;

  Future<void> saveWaTemplates(String confirm, String reminder) async {
    clinic.waConfirm = confirm.trim();
    clinic.waReminder = reminder.trim();
    await saveClinic(clinic);
  }

  /// One message, built from the clinic's template. Every placeholder is filled
  /// here, so the confirmation and the reminder cannot drift apart.
  String renderWhatsApp(
    String template,
    ClinicInfo c, {
    required String name,
    required String day,
    required String time,
    required String visitType,
    required String ref,
    required String phone,
  }) {
    final p = normalizePhone(phone);
    // The confirmation is also the moment she learns how to get into the app.
    // A woman who set her own password is told to use it; her password is
    // never written into a message, because the clinic does not know it.
    final pass = passwordFor(p);
    final login = !hasLogin(p)
        ? ''
        : pass == null
            ? 'اسم المستخدم لتطبيق العيادة: ${usernameFor(p)}\n'
                'كلمة المرور غير معروفة للعيادة - اطلبي تعيين كلمة مرور جديدة.\n\n'
            : 'بيانات الدخول لتطبيق العيادة:\n'
                'اسم المستخدم: ${usernameFor(p)}\n'
                'كلمة المرور: $pass\n'
                '${pass == defaultPatientPass ? 'برجاء تغيير كلمة المرور بعد أول دخول من صفحة «حسابي».\n' : ''}\n';
    var out = template
        .replaceAll('{الاسم}', name)
        .replaceAll('{اليوم}', day)
        .replaceAll('{الساعة}', time)
        .replaceAll('{الزيارة}', visitType)
        .replaceAll('{رقم الحجز}', ref)
        .replaceAll('{العيادة}', c.name)
        .replaceAll('{الطبيب}', c.doctor)
        .replaceAll('{العنوان}', c.address)
        .replaceAll('{تليفون}', c.phone1)
        .replaceAll('{بيانات الدخول}', login)
        // Real links, built from the clinic's own data, so what she taps works.
        .replaceAll('{رابط مواعيدي}', c.appUrl)
        .replaceAll('{رابط الموقع}', c.mapUrl)
        .replaceAll('{رابط الاتصال}', 'https://wa.me/${normalizePhone(c.whatsapp)}');
    // An empty block leaves an empty line behind: close it up rather than send
    // a message with a hole in it.
    out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return out;
  }

  String whatsappMessage(Booking b, ClinicInfo c) => renderWhatsApp(
        waConfirmTemplate,
        c,
        name: b.patientName,
        day: dayLabel(parseDay(b.day)),
        time: b.time.isEmpty ? 'قائمة انتظار' : timeLabel(b.time),
        visitType: b.visitTypeName,
        ref: b.ref,
        phone: b.patientPhone,
      );
}

/// What a restore did, or why it refused to touch anything.
class ImportResult {
  const ImportResult._({this.error, this.patients = 0, this.bookings = 0, this.visits = 0});

  factory ImportResult.ok({required int patients, required int bookings, required int visits}) =>
      ImportResult._(patients: patients, bookings: bookings, visits: visits);

  factory ImportResult.failed(String message) => ImportResult._(error: message);

  final String? error;
  final int patients;
  final int bookings;
  final int visits;

  bool get ok => error == null;
}

/// Thrown when the same phone already holds a booking that day. The screens
/// catch it and say which booking it is, so she is not told «خطأ» for a booking
/// she made a minute ago.
class DuplicateBookingException implements Exception {
  DuplicateBookingException(this.existing);
  final Booking existing;

  @override
  String toString() => 'لها حجز بالفعل ${dayLabel(parseDay(existing.day))} الساعة ${timeLabel(existing.time)}';
}
