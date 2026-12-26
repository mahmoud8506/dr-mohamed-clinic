/// Data shapes for the clinic app. Every table carries id / updated_at /
/// deleted so a later Turso sync can diff rows instead of re-uploading all.

const String stPending = 'pending';
const String stAccepted = 'accepted';
const String stDeclined = 'declined';
const String stCancelled = 'cancelled';
const String stReschedule = 'reschedule';
const String stCompleted = 'completed';
const String stArrived = 'arrived';
const String stInRoom = 'in_room';
const String stWaitlist = 'waitlist';

const List<String> weekdayAr = ['', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const List<String> monthAr = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
];

/// Minutes from now until her appointment; negative once it has passed.
int? minutesUntilAppointment(Booking b) {
  if (b.day.isEmpty || b.time.isEmpty) return null;
  final at = parseDay(b.day).add(Duration(minutes: minutesOf(b.time)));
  return at.difference(DateTime.now()).inMinutes;
}

/// What the patient sees before she arrives: how long is left, or how late it
/// is once the hour has passed. Null once she has arrived, or when the booking
/// is no longer waiting for her.
String? arrivalCountdown(Booking b) {
  if (b.status == stArrived || b.status == stInRoom || b.status == stCompleted) return null;
  if (b.status != stAccepted && b.status != stPending) return null;
  final m = minutesUntilAppointment(b);
  if (m == null) return null;
  if (m < 0) {
    // Past a few hours it is no longer a countdown, it is old news.
    if (m < -180) return null;
    return 'فات موعدك بـ ${arNum(-m)} دقيقة - كلمي العيادة';
  }
  if (m < 60) return 'باقي على حضورك ${arNum(m)} دقيقة';
  if (m < 24 * 60) {
    final h = m ~/ 60;
    final mm = m % 60;
    return mm == 0
        ? 'باقي على حضورك ${arNum(h)} ساعة'
        : 'باقي على حضورك ${arNum(h)} ساعة و${arNum(mm)} دقيقة';
  }
  return 'باقي على موعدك ${arNum(m ~/ (24 * 60))} يوم';
}

/// The Arabic label for a booking status, used where a chip is not available.
String statusLabel(String status) => switch (status) {
      stPending => 'قيد الانتظار',
      stAccepted => 'مؤكد',
      stDeclined => 'مرفوض',
      stCancelled => 'ملغى',
      stReschedule => 'طلب تعديل',
      stCompleted => 'تمت الزيارة',
      stArrived => 'وصلت العيادة',
      stInRoom => 'في حجرة الكشف',
      stWaitlist => 'قائمة انتظار',
      _ => status,
    };

String arNum(Object? v) {
  const western = '0123456789';
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  final s = '$v';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = western.indexOf(ch);
    b.write(i >= 0 ? eastern[i] : ch);
  }
  return b.toString();
}

String nowIso() => DateTime.now().toUtc().toIso8601String();

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDay(String key) {
  final p = key.split('-');
  if (p.length != 3) return DateTime(2000, 1, 1);
  final y = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  final d = int.tryParse(p[2]);
  if (y == null || m == null || d == null || m < 1 || m > 12 || d < 1 || d > 31) {
    return DateTime(2000, 1, 1);
  }
  return DateTime(y, m, d);
}

String dayLabel(DateTime d) => '${weekdayAr[d.weekday]} ${arNum(d.day)} ${monthAr[d.month - 1]}';

String dayShort(DateTime d) => '${weekdayAr[d.weekday]} ${arNum(d.day)} ${monthAr[d.month - 1]}';

int minutesOf(String hhmm) {
  final p = hhmm.split(':');
  if (p.length < 2) return 0;
  final h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  if (h == null || m == null) return 0;
  return h * 60 + m;
}

String hhmm(int minutes) {
  final h = (minutes ~/ 60) % 24;
  final m = minutes % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

/// The clock time of a stored UTC timestamp, in the phone's own time zone.
String clockOfIso(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  return timeLabel('${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}');
}

String timeLabel(String hhmmStr) {
  final m = minutesOf(hhmmStr);
  var h = m ~/ 60;
  final mm = m % 60;
  final suffix = h >= 12 ? 'م' : 'ص';
  var h12 = h % 12;
  if (h12 == 0) h12 = 12;
  final mins = mm == 0 ? '' : ':${arNum(mm.toString().padLeft(2, '0'))}';
  return '${arNum(h12)}$mins $suffix';
}

/// Booking reference pieces.
///
/// The reference a patient keeps is the slot letter, the weekday digit and a
/// two digit sequence: A-101 is the first Saturday booking in the 3-5 slot.
/// A = 3:00-5:00 pm, B = 5:00-7:00 pm, C = 7:00-8:00 pm.
String refSlotLetter(String time) {
  if (time.isEmpty) return 'A';
  final m = minutesOf(time);
  if (m >= 19 * 60) return 'C';
  if (m >= 17 * 60) return 'B';
  return 'A';
}

/// Saturday 1, Sunday 2, Monday 3, Tuesday 4, Wednesday 5.
int refDayDigit(DateTime d) {
  switch (d.weekday) {
    case DateTime.saturday:
      return 1;
    case DateTime.sunday:
      return 2;
    case DateTime.monday:
      return 3;
    case DateTime.tuesday:
      return 4;
    case DateTime.wednesday:
      return 5;
    case DateTime.thursday:
      return 6;
    default:
      return 7;
  }
}

/// The head of a booking reference, e.g. "A-1". A waitlist request has no slot
/// yet, so it takes W and its weekday digit.
String refHead(String day, String time) =>
    '${time.isEmpty ? 'W' : refSlotLetter(time)}-${refDayDigit(parseDay(day))}';

String refWithSeq(String head, int seq) => '$head${seq.toString().padLeft(2, '0')}';

final RegExp refPattern = RegExp(r'^([ABCW])-([1-7])(\d{2,})$');

String newId(String prefix) {
  final micros = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final rnd = DateTime.now().hashCode.toRadixString(36).replaceAll('-', '');
  return '$prefix-$micros-$rnd';
}

class VisitType {
  VisitType({
    required this.id,
    required this.name,
    required this.durationMin,
    this.price,
    this.sort = 0,
    this.active = true,
  });

  final String id;
  String name;
  int durationMin;
  int? price;
  int sort;
  bool active;

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'duration_min': durationMin,
        'price': price,
        'sort': sort,
        'active': active ? 1 : 0,
        'updated_at': nowIso(),
        'deleted': 0,
      };

  factory VisitType.fromRow(Map<String, Object?> r) => VisitType(
        id: r['id'] as String,
        name: (r['name'] ?? '') as String,
        durationMin: (r['duration_min'] as int?) ?? 20,
        price: r['price'] as int?,
        sort: (r['sort'] as int?) ?? 0,
        active: ((r['active'] as int?) ?? 1) == 1,
      );
}

class Booking {
  Booking({
    required this.id,
    required this.ref,
    this.patientId,
    required this.patientName,
    required this.patientPhone,
    required this.visitTypeId,
    required this.visitTypeName,
    required this.day,
    required this.time,
    required this.durationMin,
    this.price,
    required this.status,
    this.note = '',
    this.doctorNote = '',
    this.rating = 0,
    this.proposedDay = '',
    this.proposedTime = '',
    this.additions = 0,
    this.arrivedAt = '',
    this.visitNote = '',
    this.queuePos,
    this.createdAt = '',
  });

  final String id;
  final String ref;
  String? patientId;
  String patientName;
  String patientPhone;
  String visitTypeId;
  String visitTypeName;
  String day;
  String time;
  int durationMin;
  int? price;
  String status;
  String note;
  String doctorNote;
  int rating;
  String proposedDay;
  String proposedTime;
  int additions;
  String arrivedAt;

  /// The doctor's own short note on the visit, kept in her history.
  String visitNote;

  /// The doctor's manual place in today's queue. Lower goes first; null means
  /// nobody moved her, so the arrival order decides.
  int? queuePos;
  String createdAt;

  /// What the visit actually brings in: its price plus any additions the
  /// doctor put on it.
  int get total => (price ?? 0) + additions;

  DateTime get when => parseDay(day);
  bool get isActive =>
      status == stPending ||
      status == stAccepted ||
      status == stReschedule ||
      status == stArrived ||
      status == stInRoom;

  Map<String, Object?> toRow() => {
        'id': id,
        'ref': ref,
        'patient_id': patientId,
        'patient_name': patientName,
        'patient_phone': patientPhone,
        'visit_type_id': visitTypeId,
        'visit_type_name': visitTypeName,
        'day': day,
        'time': time,
        'duration_min': durationMin,
        'price': price,
        'status': status,
        'note': note,
        'doctor_note': doctorNote,
        'rating': rating,
        'proposed_day': proposedDay,
        'proposed_time': proposedTime,
        'additions': additions,
        'arrived_at': arrivedAt,
        'visit_note': visitNote,
        'queue_pos': queuePos,
        'created_at': createdAt.isEmpty ? nowIso() : createdAt,
        'updated_at': nowIso(),
        'deleted': 0,
      };

  factory Booking.fromRow(Map<String, Object?> r) => Booking(
        id: r['id'] as String,
        ref: (r['ref'] ?? '') as String,
        patientId: r['patient_id'] as String?,
        patientName: (r['patient_name'] ?? '') as String,
        patientPhone: (r['patient_phone'] ?? '') as String,
        visitTypeId: (r['visit_type_id'] ?? '') as String,
        visitTypeName: (r['visit_type_name'] ?? '') as String,
        day: (r['day'] ?? '') as String,
        time: (r['time'] ?? '') as String,
        durationMin: (r['duration_min'] as int?) ?? 20,
        price: r['price'] as int?,
        status: (r['status'] ?? stPending) as String,
        note: (r['note'] ?? '') as String,
        doctorNote: (r['doctor_note'] ?? '') as String,
        rating: (r['rating'] as int?) ?? 0,
        proposedDay: (r['proposed_day'] ?? '') as String,
        additions: (r['additions'] as int?) ?? 0,
        arrivedAt: (r['arrived_at'] ?? '') as String,
        visitNote: (r['visit_note'] ?? '') as String,
        queuePos: r['queue_pos'] as int?,
        proposedTime: (r['proposed_time'] ?? '') as String,
        createdAt: (r['created_at'] ?? '') as String,
      );
}

class AppNotification {
  AppNotification({
    required this.id,
    required this.audience,
    required this.phone,
    required this.bookingId,
    required this.kind,
    required this.title,
    required this.body,
    required this.showAt,
    required this.createdAt,
    required this.isRead,
  });

  final String id;
  final String audience;
  final String phone;
  final String bookingId;
  final String kind;
  final String title;
  final String body;
  final String showAt;
  final String createdAt;
  bool isRead;

  Map<String, Object?> toRow() => {
        'id': id,
        'audience': audience,
        'phone': phone,
        'booking_id': bookingId,
        'kind': kind,
        'title': title,
        'body': body,
        'show_at': showAt,
        'created_at': createdAt,
        'is_read': isRead ? 1 : 0,
        'updated_at': nowIso(),
        'deleted': 0,
      };

  factory AppNotification.fromRow(Map<String, Object?> r) => AppNotification(
        id: r['id'] as String,
        audience: (r['audience'] ?? '') as String,
        phone: (r['phone'] ?? '') as String,
        bookingId: (r['booking_id'] ?? '') as String,
        kind: (r['kind'] ?? 'info') as String,
        title: (r['title'] ?? '') as String,
        body: (r['body'] ?? '') as String,
        showAt: (r['show_at'] ?? '') as String,
        createdAt: (r['created_at'] ?? '') as String,
        isRead: ((r['is_read'] as int?) ?? 0) == 1,
      );
}

class DayHours {
  DayHours({this.closed = false, this.open = '15:00', this.close = '20:00'});
  bool closed;
  String open;
  String close;

  Map<String, Object?> toJson() => {'closed': closed, 'open': open, 'close': close};

  factory DayHours.fromJson(Map<String, Object?> j) => DayHours(
        closed: (j['closed'] as bool?) ?? false,
        open: (j['open'] ?? '15:00') as String,
        close: (j['close'] ?? '20:00') as String,
      );
}

class WorkingSchedule {
  WorkingSchedule({
    Map<int, DayHours>? days,
    this.paused = false,
    List<String>? offDays,
    this.slotCapacity = 1,
  })  : days = days ?? _defaultDays(),
        offDays = offDays ?? [];

  /// Keyed by DateTime.weekday: 1 = الاثنين … 7 = الأحد.
  final Map<int, DayHours> days;
  bool paused;
  List<String> offDays;

  /// How many bookings one slot takes. Anything over goes to the waiting list.
  int slotCapacity;

  static Map<int, DayHours> _defaultDays() {
    final m = <int, DayHours>{};
    for (var i = 1; i <= 7; i++) {
      final closed = i == 4 || i == 5; // الخميس والجمعة
      m[i] = DayHours(closed: closed);
    }
    return m;
  }

  /// A copy that can be edited on screen without touching the live schedule
  /// until it is saved.
  WorkingSchedule copy() => WorkingSchedule.fromJson(Map<String, Object?>.from(toJson()));

  bool isOpenOn(DateTime d) {
    if (paused) return false;
    if (offDays.contains(dayKey(d))) return false;
    final h = days[d.weekday];
    return h != null && !h.closed;
  }

  Map<String, Object?> toJson() => {
        'paused': paused,
        'off_days': offDays,
        'slot_capacity': slotCapacity,
        'days': {for (final e in days.entries) '${e.key}': e.value.toJson()},
      };

  factory WorkingSchedule.fromJson(Map<String, Object?> j) {
    final m = <int, DayHours>{};
    final raw = (j['days'] as Map?) ?? {};
    for (var i = 1; i <= 7; i++) {
      final v = raw['$i'];
      m[i] = v is Map ? DayHours.fromJson(Map<String, Object?>.from(v)) : DayHours(closed: i == 4 || i == 5);
    }
    return WorkingSchedule(
      days: m,
      paused: (j['paused'] as bool?) ?? false,
      slotCapacity: ((j['slot_capacity'] as int?) ?? 1).clamp(1, 50).toInt(),
      offDays: ((j['off_days'] as List?) ?? []).map((e) => '$e').toList(),
    );
  }
}

/// Someone who can sign in to the clinic side: the doctor, or the secretary
/// who only sees the day's agenda.
class StaffUser {
  StaffUser({required this.name, required this.username, required this.passHash, this.role = 'secretary'});

  String name;
  String username;
  String passHash;
  String role; // 'doctor' أو 'secretary'

  Map<String, Object?> toJson() => {'name': name, 'username': username, 'pass': passHash, 'role': role};

  factory StaffUser.fromJson(Map<String, Object?> j) => StaffUser(
        name: (j['name'] ?? '') as String,
        username: (j['username'] ?? '') as String,
        passHash: (j['pass'] ?? '') as String,
        role: (j['role'] ?? 'secretary') as String,
      );
}

class ClinicInfo {
  ClinicInfo({
    this.name = 'عيادة د محمد عبدالحافظ',
    this.doctor = 'ا.د/ محمد سيد عبد الحافظ',
    this.title1 = 'أستاذ التوليد و أمراض النساء',
    this.title2 = 'إستشاري تأخر الإنجاب و الحقن المجهري',
    this.address =
        'المنصورة - ٢٦ شارع الدكتور محمود سامي (شارع المعهد الصحي) - تقاطع شارع المعمل من شارع جيهان - أمام بوابة مستشفى الطوارئ - برج العاصمة - الدور الثالث علوي',
    this.mapUrl = 'https://maps.app.goo.gl/SCf6ePZ7z1fMhNz69',
    this.phone1 = '0502948863',
    this.phone2 = '01117931025',
    this.hoursText = 'من السبت إلى الأربعاء، من ٣ عصراً إلى ٨ مساءً. الخميس والجمعة مغلقان.',
    this.whatsapp = '01117931025',
    this.appUrl = 'https://mahmoud8506.github.io/dr-mohamed-clinic/',
    this.waConfirm = '',
    this.waReminder = '',
  });

  String name;
  String doctor;
  String title1;
  String title2;
  String address;
  String mapUrl;
  String phone1;
  String phone2;
  String hoursText;
  String whatsapp;

  /// The address the entrance QR code opens: the web app on her phone.
  String appUrl;

  /// The clinic's own WhatsApp wording. Empty means the app's default text, so
  /// a clinic that never opened the screen sends exactly what it always sent.
  String waConfirm;
  String waReminder;

  Map<String, Object?> toJson() => {
        'name': name,
        'doctor': doctor,
        'title1': title1,
        'title2': title2,
        'address': address,
        'map_url': mapUrl,
        'phone1': phone1,
        'phone2': phone2,
        'hours_text': hoursText,
        'whatsapp': whatsapp,
        'app_url': appUrl,
        'wa_confirm': waConfirm,
        'wa_reminder': waReminder,
      };

  factory ClinicInfo.fromJson(Map<String, Object?> j) => ClinicInfo(
        name: (j['name'] ?? 'عيادة د محمد عبدالحافظ') as String,
        doctor: (j['doctor'] ?? 'ا.د/ محمد سيد عبد الحافظ') as String,
        title1: (j['title1'] ?? 'أستاذ التوليد و أمراض النساء') as String,
        title2: (j['title2'] ?? 'إستشاري تأخر الإنجاب و الحقن المجهري') as String,
        address: (j['address'] ?? '') as String,
        mapUrl: (j['map_url'] ?? '') as String,
        phone1: (j['phone1'] ?? '') as String,
        phone2: (j['phone2'] ?? '') as String,
        hoursText: (j['hours_text'] ?? '') as String,
        whatsapp: (j['whatsapp'] ?? '') as String,
        appUrl: (j['app_url'] ?? 'https://mahmoud8506.github.io/dr-mohamed-clinic/') as String,
        waConfirm: (j['wa_confirm'] ?? '') as String,
        waReminder: (j['wa_reminder'] ?? '') as String,
      );
}

class Patient {
  Patient({required this.id, required this.name, required this.phone});
  final String id;
  String name;
  final String phone;
}

/// 01012345678 -> 201012345678.
String normalizePhone(String raw) {
  var p = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  if (p.startsWith('+')) p = p.substring(1);
  if (p.startsWith('00')) p = p.substring(2);
  if (p.startsWith('0')) p = '20${p.substring(1)}';
  return p;
}

String prettyPhone(String p) {
  if (p.startsWith('20') && p.length == 12) return '0${p.substring(2)}';
  return p;
}

/// A price the doctor has not set yet must read as unset, never as a number.
String priceLabel(int? p) => p == null ? 'لم يُحدَّد' : '${arNum(p)} ج.م';

/// One of the clinic's own daily copies: when it was taken, how big it is, and
/// what it holds. The payload stays in the row; the screens only need this.
class BackupRow {
  BackupRow({
    required this.id,
    required this.at,
    required this.size,
    required this.counts,
    this.auto = false,
  });

  final String id;
  final String at;
  final int size;
  final String counts;
  final bool auto;

  factory BackupRow.fromRow(Map<String, Object?> r) => BackupRow(
        id: (r['id'] ?? '') as String,
        at: (r['at'] ?? '') as String,
        size: (r['size'] as int?) ?? 0,
        counts: (r['counts'] ?? '') as String,
        auto: ((r['auto'] as int?) ?? 0) == 1,
      );
}
