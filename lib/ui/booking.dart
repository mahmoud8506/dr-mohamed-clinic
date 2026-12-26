import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../repo.dart';
import '../theme.dart';
import 'common.dart';
import 'visits.dart';

class VisitTypePage extends StatefulWidget {
  const VisitTypePage({super.key});
  @override
  State<VisitTypePage> createState() => _VisitTypePageState();
}

class _VisitTypePageState extends State<VisitTypePage> {
  VisitType? _picked;

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final types = repo.activeVisitTypes;
    _picked ??= types.isEmpty ? null : types.first;

    return ScreenFrame(
      title: 'نوع الزيارة',
      trailing: const GuestLogoutButton(),
      subtitle: 'اختر نوع الزيارة المناسب',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in types) ...[
            CardBox(
              onTap: () => setState(() => _picked = t),
              padding: const EdgeInsets.all(16),
              color: _picked?.id == t.id ? Pal.greenSoft : Colors.white,
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _picked?.id == t.id ? Pal.green : Colors.transparent,
                      border: Border.all(color: _picked?.id == t.id ? Pal.green : Pal.line, width: 1.6),
                    ),
                    child: _picked?.id == t.id ? const Icon(Icons.check, size: 15, color: Colors.white) : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.name, style: Txt.h3),
                        const SizedBox(height: 3),
                        Text('مدة الزيارة ${arNum(t.durationMin)} دقيقة', style: Txt.tiny),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (types.isEmpty)
            const EmptyState(
                icon: Icons.medical_information_outlined, title: 'لا توجد أنواع زيارة', body: 'أضف أنواع الزيارة من إدارة العيادة'),
          const SizedBox(height: 8),
          PrimaryButton(
            label: 'متابعة',
            enabled: _picked != null,
            onTap: () {
              final t = _picked!;
              Navigator.push(context, MaterialPageRoute(builder: (_) => DayTimePage(type: t)));
            },
          ),
        ],
      ),
    );
  }
}

class DayTimePage extends StatefulWidget {
  const DayTimePage({super.key, required this.type, this.rescheduleOf});
  final VisitType type;
  final Booking? rescheduleOf;

  @override
  State<DayTimePage> createState() => _DayTimePageState();
}

class _DayTimePageState extends State<DayTimePage> {
  late String _day;
  String? _time;

  @override
  void initState() {
    super.initState();
    final repo = App.repo;
    _day = dayKey(DateTime.now());
    for (var i = 0; i < 21; i++) {
      final d = DateTime.now().add(Duration(days: i));
      if (repo.schedule.isOpenOn(d) &&
          repo.slotsFor(dayKey(d), widget.type.durationMin, ignoreId: widget.rescheduleOf?.id).isNotEmpty) {
        _day = dayKey(d);
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final slots = repo.slotsFor(_day, widget.type.durationMin, ignoreId: widget.rescheduleOf?.id);
    final isReschedule = widget.rescheduleOf != null;

    return ScreenFrame(
      title: isReschedule ? 'تعديل الموعد' : 'اليوم والوقت',
      trailing: const GuestLogoutButton(),
      subtitle: '${widget.type.name} - ${arNum(widget.type.durationMin)} دقيقة',
      onBack: () => Navigator.pop(context),
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 820;
        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DayStrip(
              selected: _day,
              durationMin: widget.type.durationMin,
              ignoreId: widget.rescheduleOf?.id,
              onPick: (d) => setState(() {
                _day = d;
                _time = null;
              }),
            ),
            const SizedBox(height: 18),
            Text('الأوقات المتاحة', style: Txt.h3),
            const SizedBox(height: 10),
            if (slots.isEmpty)
              CardBox(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('هذا اليوم مكتمل', style: Txt.h3),
                    const SizedBox(height: 4),
                    Text('يمكنك الانضمام لقائمة الانتظار وسنبلغك عند توفر موعد.', style: Txt.small),
                    const SizedBox(height: 12),
                    GhostButton(
                      label: 'قائمة الانتظار',
                      icon: Icons.hourglass_bottom_rounded,
                      onTap: () => _joinWaitlist(context),
                    ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final s in slots)
                    SlotButton(label: timeLabel(s), selected: _time == s, onTap: () => setState(() => _time = s)),
                ],
              ),
          ],
        );

        final summary = SummaryCard(
          type: widget.type,
          day: _day,
          time: _time,
          reschedule: isReschedule,
          onConfirm: _time == null
              ? null
              : () {
                  if (isReschedule) {
                    _confirmReschedule(context, _day, _time!);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => DetailsPage(type: widget.type, day: _day, time: _time!)),
                    );
                  }
                },
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: main),
              const SizedBox(width: 20),
              SizedBox(width: 320, child: summary),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [main, const SizedBox(height: 18), summary],
        );
      }),
    );
  }

  Future<void> _joinWaitlist(BuildContext context) async {
    final repo = App.repo;
    final name = repo.patient?.name;
    final phone = repo.activePhone;
    if (name == null || phone.isEmpty) {
      showToast(context, 'أدخل بياناتك أولاً لحجز موعد');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'قائمة الانتظار',
      body: 'سنضيفك لقائمة انتظار ${dayLabel(parseDay(_day))} ونبلغك عند توفر موعد.',
      yes: 'انضمام',
    );
    if (!ok) return;
    try {
      await repo.createBooking(name: name, phone: phone, type: widget.type, day: _day, time: '', waitlist: true);
    } on DuplicateBookingException catch (e) {
      if (!mounted) return;
      final same = e.existing;
      showToast(context,
          same.status == stWaitlist
              ? 'انتي مسجلة في قائمة انتظار ${dayLabel(parseDay(same.day))} بالفعل'
              : 'عندك حجز بالفعل ${dayLabel(parseDay(same.day))} الساعة ${timeLabel(same.time)} - رقم ${same.ref}');
      return;
    }
    if (!mounted) return;
    showToast(context, 'تم تسجيلك في قائمة الانتظار');
    Navigator.pop(context);
  }

  Future<void> _confirmReschedule(BuildContext context, String day, String time) async {
    final repo = App.repo;
    await repo.requestReschedule(widget.rescheduleOf!, day, time);
    if (!mounted) return;
    showToast(context, 'تم إرسال طلب التعديل للعيادة');
    Navigator.pop(context);
  }
}

class DayStrip extends StatelessWidget {
  const DayStrip({
    super.key,
    required this.selected,
    required this.durationMin,
    required this.onPick,
    this.ignoreId,
  });

  final String selected;
  final int durationMin;
  final ValueChanged<String> onPick;
  final String? ignoreId;

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final days = List.generate(21, (i) => DateTime.now().add(Duration(days: i)));
    return CardBox(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      // Chips are sized to fill the strip exactly, so a day is never half cut
      // at the edge: whatever does not fit scrolls.
      child: SizedBox(
        height: 82,
        child: LayoutBuilder(builder: (context, box) {
          const gap = 8.0;
          final fit = ((box.maxWidth + gap) / (72 + gap)).floor().clamp(3, 6).toInt();
          final chipWidth = (box.maxWidth - gap * (fit - 1)) / fit;
          return ListView.separated(
          clipBehavior: Clip.hardEdge,
          scrollDirection: Axis.horizontal,
          itemCount: days.length,
          separatorBuilder: (_, __) => const SizedBox(width: gap),
          itemBuilder: (context, i) {
            final d = days[i];
            final key = dayKey(d);
            final open = repo.schedule.isOpenOn(d);
            final full = open && repo.slotsFor(key, durationMin, ignoreId: ignoreId).isEmpty;
            final active = key == selected;
            return InkWell(
              onTap: open ? () => onPick(key) : null,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: chipWidth,
                decoration: BoxDecoration(
                  color: active ? Pal.green : (open ? Colors.white : Pal.creamDeep),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: active ? Pal.green : Pal.line),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(weekdayAr[d.weekday],
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            color: active ? Colors.white.withValues(alpha: 0.85) : Pal.muted)),
                    const SizedBox(height: 4),
                    Text(arNum(d.day),
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: active ? Colors.white : (open ? Pal.ink : Pal.muted))),
                    const SizedBox(height: 2),
                    Text(open ? (full ? 'مكتمل' : monthAr[d.month - 1]) : 'مغلق',
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 10,
                            color: active ? Colors.white.withValues(alpha: 0.8) : Pal.muted)),
                  ],
                ),
              ),
            );
          },
          );
        }),
      ),
    );
  }
}

class SlotButton extends StatelessWidget {
  const SlotButton({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 96,
        padding: const EdgeInsets.symmetric(vertical: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? Pal.green : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? Pal.green : Pal.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 14.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : Pal.ink,
          ),
        ),
      ),
    );
  }
}

class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.type,
    required this.day,
    required this.time,
    required this.onConfirm,
    required this.reschedule,
  });

  final VisitType type;
  final String day;
  final String? time;
  final VoidCallback? onConfirm;
  final bool reschedule;

  @override
  Widget build(BuildContext context) {
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ملخص الحجز', style: Txt.h3),
          const SizedBox(height: 14),
          KeyValueRow(icon: Icons.medical_information_outlined, value: type.name, label: 'نوع الزيارة'),
          const SizedBox(height: 8),
          KeyValueRow(icon: Icons.calendar_today_outlined, value: dayLabel(parseDay(day)), label: 'اليوم'),
          const SizedBox(height: 8),
          KeyValueRow(icon: Icons.schedule_outlined, value: time == null ? 'اختر وقتاً' : timeLabel(time!), label: 'الوقت'),
          const SizedBox(height: 8),
          const SizedBox(height: 16),
          PrimaryButton(
            label: reschedule ? 'إرسال طلب التعديل' : 'متابعة',
            enabled: onConfirm != null,
            onTap: onConfirm,
          ),
          if (reschedule) ...[
            const SizedBox(height: 8),
            Text('التعديل يحتاج موافقة العيادة.', style: Txt.tiny),
          ],
        ],
      ),
    );
  }
}

class DetailsPage extends StatefulWidget {
  const DetailsPage({super.key, required this.type, required this.day, required this.time});
  final VisitType type;
  final String day;
  final String time;

  @override
  State<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends State<DetailsPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _note = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final repo = App.repo;
    if (repo.patient != null) {
      _name.text = repo.patient!.name;
      _phone.text = prettyPhone(repo.patient!.phone);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final repo = App.repo;
    final name = _name.text.trim();
    final phone = normalizePhone(_phone.text.trim());
    if (name.length < 3) {
      setState(() => _error = 'اكتب الاسم بالكامل');
      return;
    }
    if (phone.length < 12 || !phone.startsWith('20')) {
      setState(() => _error = 'رقم الموبايل غير صحيح (مثال 01012345678)');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    // One booking a day: a second one on the same day from the same number is
    // almost always a double tap, and it is the desk's phone that rings twice.
    final dup = repo.duplicateOn(phone, widget.day);
    if (dup != null) {
      setState(() {
        _busy = false;
        _error = 'عندك حجز بالفعل ${dayLabel(parseDay(dup.day))} الساعة ${timeLabel(dup.time)} - رقم ${dup.ref}';
      });
      return;
    }
    Booking booking;
    try {
      booking = await repo.createBooking(
        name: name,
        phone: phone,
        type: widget.type,
        day: widget.day,
        time: widget.time,
        note: _note.text,
      );
    } on DuplicateBookingException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'عندك حجز بالفعل ${dayLabel(parseDay(e.existing.day))} الساعة ${timeLabel(e.existing.time)} - رقم ${e.existing.ref}';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => BookingDonePage(booking: booking)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'بيانات الحجز',
      trailing: const GuestLogoutButton(),
      subtitle: '${widget.type.name} - ${dayLabel(parseDay(widget.day))} - ${timeLabel(widget.time)}',
      onBack: () => Navigator.pop(context),
      maxWidth: 720,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FieldLabel('الاسم'),
                AppInput(controller: _name, hint: 'الاسم بالكامل', icon: Icons.person_outline_rounded),
                const SizedBox(height: 16),
                const FieldLabel('رقم الموبايل'),
                AppInput(controller: _phone, hint: '01xxxxxxxxx', keyboard: TextInputType.phone, icon: Icons.phone_outlined),
                const SizedBox(height: 16),
                const FieldLabel('ملاحظات (اختياري)'),
                AppInput(controller: _note, hint: 'أي تفاصيل تود إبلاغها للعيادة', maxLines: 2),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(fontFamily: 'Cairo', color: Pal.red, fontSize: 13.5)),
                ],
                const SizedBox(height: 18),
                PrimaryButton(label: _busy ? 'جارٍ الإرسال...' : 'تأكيد الحجز', enabled: !_busy, onTap: _submit),
                if (repo.patient == null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'الحجز بدون حساب متاح. أنشئ حساباً لاحقاً لمتابعة كل مواعيدك.',
                    style: Txt.tiny,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class BookingDonePage extends StatelessWidget {
  const BookingDonePage({super.key, required this.booking});
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'تأكيد الحجز',
      trailing: const GuestLogoutButton(),
      onBack: () => Navigator.popUntil(context, (r) => r.isFirst),
      maxWidth: 640,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            child: Column(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(color: Pal.greenSoft, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded, color: Pal.green, size: 32),
                ),
                const SizedBox(height: 14),
                Text('تم إرسال طلب الحجز', style: Txt.h2, textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text('بانتظار تأكيد العيادة. سيصلك إشعار عند التأكيد.', style: Txt.small, textAlign: TextAlign.center),
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: Pal.cream,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Pal.line),
                  ),
                  child: Column(
                    children: [
                      Text('رقم الحجز', style: Txt.tiny),
                      const SizedBox(height: 4),
                      Text(booking.ref,
                          style: const TextStyle(
                              fontFamily: 'Cairo', fontSize: 26, fontWeight: FontWeight.w700, color: Pal.green)),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                KeyValueRow(icon: Icons.person_outline_rounded, value: booking.patientName, label: 'الاسم'),
                const SizedBox(height: 8),
                KeyValueRow(icon: Icons.phone_outlined, value: prettyPhone(booking.patientPhone), label: 'الموبايل'),
                const SizedBox(height: 8),
                KeyValueRow(icon: Icons.medical_information_outlined, value: booking.visitTypeName, label: 'نوع الزيارة'),
                const SizedBox(height: 8),
                KeyValueRow(icon: Icons.calendar_today_outlined, value: dayLabel(parseDay(booking.day)), label: 'اليوم'),
                const SizedBox(height: 8),
                KeyValueRow(icon: Icons.schedule_outlined, value: timeLabel(booking.time), label: 'الوقت'),
                const SizedBox(height: 8),
                const SizedBox(height: 20),
                PrimaryButton(
                  label: 'مواعيدي',
                  onTap: () {
                    Navigator.popUntil(context, (r) => r.isFirst);
                    App.tab.value = 1;
                  },
                ),
                const SizedBox(height: 10),
                GhostButton(
                  label: 'العودة للرئيسية',
                  onTap: () => Navigator.popUntil(context, (r) => r.isFirst),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'رقم الحجز ${booking.ref} - احتفظ به للمتابعة. للتعديل أو الإلغاء من صفحة مواعيدي.',
            style: Txt.tiny,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
