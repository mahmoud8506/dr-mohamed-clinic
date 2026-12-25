import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'booking.dart';
import 'common.dart';

class MyVisitsPage extends StatefulWidget {
  const MyVisitsPage({super.key});
  @override
  State<MyVisitsPage> createState() => _MyVisitsPageState();
}

class _MyVisitsPageState extends State<MyVisitsPage> {
  bool _past = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybePromptRating());
  }

  Future<void> _maybePromptRating() async {
    final repo = App.repo;
    final b = await repo.ratingCandidate(repo.activePhone);
    if (b == null || !mounted) return;
    await repo.markRatingPrompted(b.id);
    var stars = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('كيف كانت زيارتك؟', style: Txt.h3),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${b.visitTypeName} - ${dayLabel(parseDay(b.day))}', style: Txt.small),
              const SizedBox(height: 14),
              StarRow(value: stars, size: 32, onTap: (v) => setSheet(() => stars = v)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('لاحقاً', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إرسال', style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
    if (ok == true && stars > 0) {
      await repo.rateBooking(b, stars);
      if (!mounted) return;
      showToast(context, 'شكراً لتقييمك');
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final phone = repo.activePhone;
    final upcoming = phone.isEmpty ? <Booking>[] : repo.upcomingFor(phone);
    final past = phone.isEmpty ? <Booking>[] : repo.pastFor(phone);
    final list = _past ? past : upcoming;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GhostButton(
            label: 'حجز جديد',
            icon: Icons.add_rounded,
            height: 42,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitTypePage())),
          ),
        ),
        const SizedBox(height: 16),
        _Segmented(
          left: 'القادمة',
          right: 'السابقة',
          rightSelected: _past,
          onLeft: () => setState(() => _past = false),
          onRight: () => setState(() => _past = true),
        ),
        const SizedBox(height: 16),
        if (phone.isEmpty)
          EmptyState(
            icon: Icons.event_available_outlined,
            title: 'لا توجد مواعيد بعد',
            body: 'احجز موعدك الأول وسيظهر هنا',
          )
        else if (list.isEmpty)
          EmptyState(
            icon: _past ? Icons.history_rounded : Icons.event_note_outlined,
            title: _past ? 'لا توجد زيارات سابقة' : 'لا توجد مواعيد قادمة',
            body: _past ? 'ستظهر هنا بعد زيارتك للعيادة' : 'احجز موعداً جديداً من الرئيسية',
          )
        else
          for (final b in list) ...[
            BookingCard(booking: b, showPatient: false),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.left,
    required this.right,
    required this.rightSelected,
    required this.onLeft,
    required this.onRight,
  });
  final String left;
  final String right;
  final bool rightSelected;
  final VoidCallback onLeft;
  final VoidCallback onRight;

  @override
  Widget build(BuildContext context) {
    Widget tab(String label, bool active, VoidCallback onTap) => Expanded(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(11),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                boxShadow: active
                    ? const [BoxShadow(color: Color(0x0F17211C), blurRadius: 8, offset: Offset(0, 2))]
                    : null,
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 14.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? Pal.green : Pal.muted,
                ),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Pal.creamDeep, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [tab(left, !rightSelected, onLeft), tab(right, rightSelected, onRight)]),
    );
  }
}

class BookingCard extends StatelessWidget {
  const BookingCard({super.key, required this.booking, this.showPatient = false, this.doctorView = false});
  final Booking booking;
  final bool showPatient;
  final bool doctorView;

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final b = booking;
    final d = parseDay(b.day);
    final fileNo = repo.fileNoFor(b.patientPhone);
    return CardBox(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 58,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: Pal.cream, borderRadius: BorderRadius.circular(14), border: Border.all(color: Pal.line)),
                child: Column(
                  children: [
                    Text(weekdayAr[d.weekday], style: Txt.tiny),
                    Text(arNum(d.day),
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 20, fontWeight: FontWeight.w700, color: Pal.ink)),
                    Text(monthAr[d.month - 1], style: const TextStyle(fontFamily: 'Cairo', fontSize: 9.5, color: Pal.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(b.visitTypeName, style: Txt.h3)),
                        StatusChip(status: b.status, small: true),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      b.time.isEmpty ? 'قائمة انتظار - ${dayLabel(d)}' : '${timeLabel(b.time)} - ${dayLabel(d)}',
                      style: Txt.small,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      showPatient
                          ? '${b.patientName} - ${prettyPhone(b.patientPhone)}${fileNo == null ? '' : ' - ملف ${arNum(fileNo)}'}'
                          : 'رقم الحجز ${b.ref}${fileNo == null || !doctorView ? '' : ' - ملف ${arNum(fileNo)}'}',
                      style: Txt.tiny,
                    ),
                    if (!doctorView) ArrivalCountdown(booking: b),
                    if (!doctorView) QueuePosition(booking: b),
                    if (b.status == stReschedule && b.proposedDay.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(color: Pal.amberSoft, borderRadius: BorderRadius.circular(10)),
                        child: Text(
                          'مقترح: ${dayLabel(parseDay(b.proposedDay))} - ${timeLabel(b.proposedTime)}',
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: Pal.amber),
                        ),
                      ),
                    ],
                    if (b.doctorNote.isNotEmpty && b.status == stDeclined) ...[
                      const SizedBox(height: 6),
                      Text('ملاحظة العيادة: ${b.doctorNote}', style: Txt.tiny),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (!doctorView && !repo.patientCanChange(b) && (b.status == stAccepted || b.status == stArrived)) ...[
            const SizedBox(height: 10),
            Text('التعديل أو الإلغاء أونلاين متاح حتى ساعتين قبل الموعد. بعد كده كلمي العيادة.',
                style: Txt.tiny),
          ],
          if (!doctorView) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if ((b.status == stPending || b.status == stAccepted || b.status == stArrived) &&
                    repo.patientCanChange(b)) ...[
                  Expanded(
                    child: GhostButton(
                      label: 'تعديل الموعد',
                      icon: Icons.edit_calendar_outlined,
                      onTap: () {
                        final type = repo.visitTypes.firstWhere(
                          (t) => t.id == b.visitTypeId,
                          orElse: () => VisitType(
                            id: b.visitTypeId,
                            name: b.visitTypeName,
                            durationMin: b.durationMin,
                            price: b.price,
                          ),
                        );
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => DayTimePage(type: type, rescheduleOf: b)),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                if ((b.status == stPending || b.status == stAccepted || b.status == stArrived || b.status == stWaitlist) &&
                    (b.status == stWaitlist || repo.patientCanChange(b)))
                  Expanded(
                    child: GhostButton(
                      label: 'إلغاء',
                      color: Pal.red,
                      onTap: () async {
                        final ok = await confirmDialog(
                          context,
                          title: 'إلغاء الموعد',
                          body: 'هل تريد إلغاء هذا الموعد؟',
                          yes: 'إلغاء الموعد',
                          no: 'رجوع',
                        );
                        if (!ok) return;
                        await repo.cancelBooking(b);
                        if (!context.mounted) return;
                        showToast(context, 'تم إلغاء الموعد');
                      },
                    ),
                  ),
              ],
            ),
            if (b.status == stCompleted || b.status == stCancelled || b.status == stDeclined) ...[
              const SizedBox(height: 10),
              GhostButton(
                label: 'احجزي تاني',
                icon: Icons.refresh_rounded,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitTypePage())),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final phone = repo.activePhone;
    final list = repo.notificationsFor('patient', phone: phone);
    return ScreenFrame(
      title: 'الإشعارات',
      subtitle: 'تحديثات مواعيدك',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (list.isEmpty)
            const EmptyState(icon: Icons.notifications_none_rounded, title: 'لا توجد إشعارات', body: 'ستصلك هنا تحديثات مواعيدك')
          else
            for (final n in list) ...[
              CardBox(
                padding: const EdgeInsets.all(16),
                color: n.isRead ? Colors.white : Pal.greenSoft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: n.kind == 'cancel'
                            ? Pal.redSoft
                            : (n.kind == 'confirm' ? Pal.greenSoft : Pal.creamDeep),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        n.kind == 'confirm'
                            ? Icons.check_circle_outline
                            : (n.kind == 'cancel' ? Icons.cancel_outlined : (n.kind == 'remind' ? Icons.alarm : Icons.info_outline)),
                        size: 20,
                        color: n.kind == 'cancel' ? Pal.red : Pal.green,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n.title, style: Txt.h3),
                          const SizedBox(height: 4),
                          Text(n.body, style: Txt.small),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

class ClinicPage extends StatelessWidget {
  const ClinicPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = App.repo.clinic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.doctor, style: Txt.h2),
              const SizedBox(height: 4),
              Text(c.title1, style: Txt.small),
              Text(c.title2, style: Txt.small),
              const SizedBox(height: 16),
              Container(height: 1, color: Pal.line),
              const SizedBox(height: 16),
              KeyValueRow(icon: Icons.place_outlined, value: c.address, label: 'العنوان'),
              const SizedBox(height: 10),
              if (c.mapUrl.trim().isNotEmpty)
                KeyValueRow(
                  icon: Icons.map_outlined,
                  value: 'افتح الموقع على الخريطة',
                  onTap: () => launchUrl(Uri.parse(c.mapUrl), mode: LaunchMode.externalApplication),
                ),
              const SizedBox(height: 10),
              KeyValueRow(
                icon: Icons.call_outlined,
                value: '${c.phone1} - ${c.phone2}',
                label: 'تليفون',
                onTap: c.phone1.trim().isEmpty ? null : () => launchUrl(Uri.parse('tel:${prettyPhone(c.phone1)}')),
              ),
              const SizedBox(height: 10),
              KeyValueRow(icon: Icons.access_time_rounded, value: c.hoursText, label: 'مواعيد العمل'),
              const SizedBox(height: 18),
              if (c.whatsapp.trim().isNotEmpty)
                PrimaryButton(
                  label: 'واتساب العيادة',
                  icon: Icons.chat_outlined,
                  onTap: () => launchUrl(
                    Uri.parse(waLink(normalizePhone(c.whatsapp), 'السلام عليكم، أريد الاستفسار عن موعد في ${c.name}')),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  bool _loginMode = false;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final repo = App.repo;
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = _loginMode
        ? await repo.loginPatient(phone: _phone.text, pass: _pass.text)
        : await repo.registerPatient(name: _name.text, phone: _phone.text, pass: _pass.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
    if (err == null) showToast(context, _loginMode ? 'تم تسجيل الدخول' : 'تم إنشاء الحساب');
  }

  Future<void> _changePass(BuildContext context) async {
    final repo = App.repo;
    final phone = repo.patient?.phone ?? '';
    if (phone.isEmpty) return;
    final needsCurrent = !repo.hasDefaultPass(phone);
    final current = TextEditingController();
    final next = TextEditingController();
    final again = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('تغيير كلمة المرور', style: Txt.h3),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (needsCurrent) ...[
                  const FieldLabel('كلمة المرور الحالية'),
                  AppInput(controller: current, hint: '••••', obscure: true),
                  const SizedBox(height: 12),
                ],
                const FieldLabel('كلمة المرور الجديدة'),
                AppInput(controller: next, hint: '٤ أحرف على الأقل', obscure: true),
                const SizedBox(height: 12),
                const FieldLabel('تأكيد كلمة المرور'),
                AppInput(controller: again, hint: '••••', obscure: true),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  Text(err!, style: const TextStyle(fontFamily: 'Cairo', color: Pal.red, fontSize: 13)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
            TextButton(
              onPressed: () async {
                if (next.text.trim() != again.text.trim()) {
                  setD(() => err = 'كلمتا المرور غير متطابقتين');
                  return;
                }
                final e = await repo.changePatientPass(phone, current: current.text, next: next.text);
                if (e != null) {
                  setD(() => err = e);
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('حفظ',
                  style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
    current.dispose();
    next.dispose();
    again.dispose();
    if (ok == true && context.mounted) showToast(context, 'تم تغيير كلمة المرور');
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    // Listens to the data, so the default-password warning disappears the
    // moment she changes it, without leaving the page.
    return AnimatedBuilder(
      animation: repo,
      builder: (context, _) {
    final p = repo.patient;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p != null)
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: const BoxDecoration(color: Pal.greenSoft, shape: BoxShape.circle),
                      child: const Icon(Icons.person_outline_rounded, color: Pal.green, size: 26),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: Txt.h3),
                          Text(prettyPhone(p.phone), style: Txt.small),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text('حسابك يتيح لك متابعة كل مواعيدك وإشعاراتك من أي وقت.', style: Txt.small),
                if (repo.hasDefaultPass(p.phone)) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Pal.amber.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Pal.amber.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.lock_open_rounded, size: 18, color: Pal.amber),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'كلمة المرور بتاعتك لسه ${repo.defaultPatientPass} الافتراضية. غيّريها الآن عشان محدش يدخل حسابك.',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: Pal.amber, height: 1.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                GhostButton(
                  label: 'تغيير كلمة المرور',
                  icon: Icons.password_rounded,
                  height: 44,
                  onTap: () => _changePass(context),
                ),
                const SizedBox(height: 10),
                GhostButton(
                  label: 'تسجيل الخروج',
                  icon: Icons.logout_rounded,
                  color: Pal.red,
                  onTap: () async {
                    final ok = await confirmDialog(
                      context,
                      title: 'تسجيل الخروج',
                      body: 'سيتم إنهاء الجلسة على هذا الجهاز. مواعيدك تبقى محفوظة.',
                      yes: 'خروج',
                      no: 'رجوع',
                    );
                    if (!ok) return;
                    await repo.logoutPatient();
                    if (!context.mounted) return;
                    await leaveApp(context);
                  },
                ),
              ],
            ),
          )
        else
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_loginMode ? 'تسجيل الدخول' : 'إنشاء حساب', style: Txt.h2),
                const SizedBox(height: 4),
                Text('لتتابع مواعيدك وإشعاراتك', style: Txt.small),
                const SizedBox(height: 18),
                if (!_loginMode) ...[
                  const FieldLabel('الاسم'),
                  AppInput(controller: _name, hint: 'الاسم بالكامل', icon: Icons.person_outline_rounded),
                  const SizedBox(height: 14),
                ],
                const FieldLabel('رقم الموبايل'),
                AppInput(controller: _phone, hint: '01xxxxxxxxx', keyboard: TextInputType.phone, icon: Icons.phone_outlined),
                const SizedBox(height: 14),
                const FieldLabel('كلمة السر'),
                AppInput(controller: _pass, hint: '٤ أحرف على الأقل', obscure: true, icon: Icons.lock_outline_rounded),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(fontFamily: 'Cairo', color: Pal.red, fontSize: 13.5)),
                ],
                const SizedBox(height: 18),
                PrimaryButton(
                  label: _busy ? 'جارٍ...' : (_loginMode ? 'تسجيل الدخول' : 'إنشاء الحساب'),
                  enabled: !_busy,
                  onTap: _submit,
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => setState(() {
                    _loginMode = !_loginMode;
                    _error = null;
                  }),
                  child: Text(
                    _loginMode ? 'ليس لديك حساب؟ أنشئ حساباً' : 'لديك حساب؟ سجل الدخول',
                    style: const TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
      },
    );
  }
}
