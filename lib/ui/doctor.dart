import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../models.dart';
import '../repo.dart';
import '../theme.dart';
import 'booking.dart';
import 'common.dart';
import 'backup.dart';
import 'display.dart';
import 'entrance.dart';
import 'revenue.dart';
import 'sync.dart';
import 'visits.dart';

class DoctorLoginPage extends StatefulWidget {
  const DoctorLoginPage({super.key, this.onBack});
  final VoidCallback? onBack;

  @override
  State<DoctorLoginPage> createState() => _DoctorLoginPageState();
}

class _DoctorLoginPageState extends State<DoctorLoginPage> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await App.repo.loginDoctor(_pass.text, username: _user.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      final said = App.repo.loginError;
      setState(() => _error = said.isEmpty ? 'كلمة المرور غير صحيحة' : said);
      return;
    }
    // The login page is a pushed route: pop back to the root so the doctor
    // shell (which replaced the patient shell underneath) is what shows.
    Navigator.popUntil(context, (r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'دخول الطبيب',
      subtitle: 'إدارة العيادة',
      onBack: widget.onBack ?? () => Navigator.pop(context),
      maxWidth: 520,
      child: CardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: Pal.greenSoft, borderRadius: BorderRadius.circular(16)),
                child: const Icon(Icons.lock_outline_rounded, color: Pal.green, size: 26),
              ),
            ),
            const SizedBox(height: 16),
            Text('اسم المستخدم', style: Txt.h3),
            const SizedBox(height: 10),
            AppInput(controller: _user, hint: 'اتركه فارغاً لو انت الطبيب', icon: Icons.person_outline_rounded),
            const SizedBox(height: 14),
            Text('كلمة المرور', style: Txt.h3),
            const SizedBox(height: 10),
            AppInput(controller: _pass, hint: '••••', obscure: true, icon: Icons.key_outlined),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(fontFamily: 'Cairo', color: Pal.red, fontSize: 13.5)),
            ],
            const SizedBox(height: 16),
            PrimaryButton(label: _busy ? 'جارٍ...' : 'دخول', enabled: !_busy, onTap: _login),
          ],
        ),
      ),
    );
  }
}

class DoctorShell extends StatefulWidget {
  const DoctorShell({super.key});
  @override
  State<DoctorShell> createState() => _DoctorShellState();
}

class _DoctorShellState extends State<DoctorShell> {
  int _index = 0;

  static const _items = [
    NavItem(icon: Icons.inbox_outlined, label: 'طلبات الحجز'),
    NavItem(icon: Icons.today_outlined, label: 'أجندة اليوم'),
    NavItem(icon: Icons.people_alt_outlined, label: 'المرضى'),
    NavItem(icon: Icons.tune_rounded, label: 'إدارة العيادة'),
  ];

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final pending = repo.pendingRequests.length;
    final sec = repo.isSecretary;
    final titles = sec ? const ['أجندة اليوم'] : const ['طلبات الحجز', 'أجندة اليوم', 'المرضى', 'إدارة العيادة'];
    final items = sec ? const [NavItem(icon: Icons.today_outlined, label: 'أجندة اليوم')] : _items;
    final index = _index >= titles.length ? 0 : _index;
    return AppShell(
      items: items,
      index: index,
      onTap: (i) => setState(() => _index = i),
      title: titles[index],
      brand: repo.clinic.name,
      brandSub: 'لوحة الطبيب',
      actions: [
        if (!sec && index == 0 && pending > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: Pal.amberSoft, borderRadius: BorderRadius.circular(20)),
            child: Text('${arNum(pending)} طلب', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: Pal.amber, fontWeight: FontWeight.w700)),
          ),
        const SizedBox(width: 6),
        const SyncButton(),
        const QuickSearchButton(),
        const LogoutButton(),
        const SizedBox(width: 10),
      ],
      sidebarFooter: GhostButton(
        label: 'خروج',
        icon: Icons.logout_rounded,
        color: Pal.red,
        onTap: () async {
          final ok = await confirmDialog(
            context,
            title: 'تسجيل الخروج',
            body: 'سيتم إنهاء جلسة الطبيب على هذا الجهاز.',
            yes: 'خروج',
            no: 'رجوع',
          );
          if (!ok) return;
          // The session ends and the app goes to the login screen - it does
          // not close, and it does not drop to the patient side.
          await repo.logoutDoctor();
        },
      ),
      child: sec
          ? const DoctorAgendaPage()
          : switch (index) {
              0 => const DoctorRequestsPage(),
              1 => const DoctorAgendaPage(),
              2 => const DoctorPatientsPage(),
              _ => const DoctorAdminPage(),
            },
    );
  }
}

/// Leaving the clinic side from anywhere: the header carries it the way it
/// carries the bell and the search. One confirmation, then the login screen.
class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'تسجيل الخروج',
      icon: const Icon(Icons.logout_rounded, color: Pal.red),
      onPressed: () async {
        final ok = await confirmDialog(
          context,
          title: 'تسجيل الخروج',
          body: 'سيتم إنهاء الجلسة على هذا الجهاز والرجوع لصفحة الدخول. بيانات العيادة تبقى كما هي.',
          yes: 'خروج',
          no: 'رجوع',
        );
        if (!ok) return;
        // The session ends and the app goes to the login screen - it does not
        // close, and it does not drop to the patient side.
        await App.repo.logoutDoctor();
      },
    );
  }
}

/// The way to «مزامنة العيادة» from anywhere, for the doctor and the
/// secretary alike. It carries a small amber dot while this device has no
/// token, so it reads as something to do rather than a setting.
class SyncButton extends StatelessWidget {
  const SyncButton({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return AnimatedBuilder(
      animation: repo,
      builder: (context, _) => Stack(
        clipBehavior: Clip.none,
        children: [
          IconButton(
            tooltip: 'مزامنة العيادة',
            icon: Icon(repo.syncEnabled ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                color: repo.syncEnabled ? Pal.ink : Pal.amber),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncPage())),
          ),
          if (!repo.syncEnabled)
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(color: Pal.amber, shape: BoxShape.circle),
              ),
            ),
        ],
      ),
    );
  }
}

/// Search from anywhere in the doctor's screens: her file number, her mobile,
/// her name, or a booking reference. One field, results as he types.
class QuickSearchButton extends StatelessWidget {
  const QuickSearchButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'بحث',
      icon: const Icon(Icons.search_rounded, color: Pal.ink),
      onPressed: () => showDialog(context: context, builder: (_) => const _QuickSearchDialog()),
    );
  }
}

class _QuickSearchDialog extends StatefulWidget {
  const _QuickSearchDialog();

  @override
  State<_QuickSearchDialog> createState() => _QuickSearchDialogState();
}

class _QuickSearchDialogState extends State<_QuickSearchDialog> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _open(String name, String phone) {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PatientHistoryPage(name: name, phone: phone)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final raw = _q.text.trim();
    final digits = normalizePhone(raw);
    final matches = <PatientRow>[];
    if (raw.isNotEmpty) {
      for (final p in repo.patients) {
        final byFile = p.fileNo != null && raw == '${p.fileNo}';
        final byPhone = digits.length >= 3 && p.phone.contains(digits);
        final byName = p.name.contains(raw);
        if (byFile || byPhone || byName) matches.add(p);
      }
    }
    final bookings = raw.isEmpty
        ? <Booking>[]
        : repo.bookings.where((b) => b.ref.toUpperCase().contains(raw.toUpperCase())).take(6).toList();

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.search_rounded, size: 20, color: Pal.green),
                  const SizedBox(width: 8),
                  Expanded(child: Text('بحث سريع', style: Txt.h3)),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20, color: Pal.muted),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _q,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'رقم الملف، الموبايل، الاسم، أو رقم الحجز',
                  hintStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 13.5, color: Pal.muted),
                  filled: true,
                  fillColor: Pal.creamDeep,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: raw.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text('اكتب رقم الملف أو الموبايل أو أي جزء من الاسم.',
                            style: Txt.small, textAlign: TextAlign.center),
                      )
                    : (matches.isEmpty && bookings.isEmpty)
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Text('مفيش نتيجة لـ «$raw».', style: Txt.small, textAlign: TextAlign.center),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              for (final p in matches.take(12))
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: CircleAvatar(
                                    backgroundColor: Pal.greenSoft,
                                    child: Text(p.fileNo == null ? '-' : arNum(p.fileNo!),
                                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: Pal.green)),
                                  ),
                                  title: Text(p.name.isEmpty ? prettyPhone(p.phone) : p.name, style: Txt.h3),
                                  subtitle: Text('${prettyPhone(p.phone)} - ${arNum(p.visits)} زيارة', style: Txt.tiny),
                                  trailing: const Icon(Icons.chevron_left_rounded, color: Pal.muted),
                                  onTap: () => _open(p.name, p.phone),
                                ),
                              for (final b in bookings)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const CircleAvatar(
                                    backgroundColor: Pal.creamDeep,
                                    child: Icon(Icons.confirmation_number_outlined, size: 18, color: Pal.green),
                                  ),
                                  title: Text('${b.patientName} - ${b.ref}', style: Txt.h3),
                                  subtitle: Text('${dayLabel(parseDay(b.day))} - ${statusLabel(b.status)}', style: Txt.tiny),
                                  trailing: const Icon(Icons.chevron_left_rounded, color: Pal.muted),
                                  onTap: () => _open(b.patientName, b.patientPhone),
                                ),
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DoctorRequestsPage extends StatefulWidget {
  const DoctorRequestsPage({super.key});

  @override
  State<DoctorRequestsPage> createState() => _DoctorRequestsPageState();
}

class _DoctorRequestsPageState extends State<DoctorRequestsPage> {
  @override
  void initState() {
    super.initState();
    // A request made from her phone should appear here without leaving the tab.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && App.repo.syncEnabled) App.repo.syncNow(silent: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: App.repo,
      builder: (context, _) => _body(context),
    );
  }

  /// The desk adds a woman to a day's waiting list: the walk-in who finds no
  /// slot, or one who phoned and the day was full. Nothing is booked yet - she
  /// takes her place by arrival, and the desk books her from the list.
  Future<void> _addToWaitlist(BuildContext context) async {
    final repo = App.repo;
    final types = repo.visitTypes.where((t) => t.active).toList();
    if (types.isEmpty) {
      showToast(context, 'أضف أنواع الزيارات الأول من «أنواع الزيارات».');
      return;
    }
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    var typeId = types.first.id;
    var day = dayKey(DateTime.now());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('إضافة لقائمة الانتظار', style: Txt.h3),
                const SizedBox(height: 4),
                Text('اتضيف في القائمة على اليوم المختار، والترتيب بالوصول.', style: Txt.tiny),
                const SizedBox(height: 16),
                const FieldLabel('الاسم'),
                AppInput(controller: nameCtrl, hint: 'اسم المريضة'),
                const SizedBox(height: 14),
                const FieldLabel('الموبايل'),
                AppInput(controller: phoneCtrl, hint: '01xxxxxxxxx', keyboard: TextInputType.phone),
                const SizedBox(height: 14),
                const FieldLabel('نوع الزيارة'),
                DropdownButtonFormField<String>(
                  value: typeId,
                  items: [
                    for (final t in types)
                      DropdownMenuItem(value: t.id, child: Text(t.name, style: const TextStyle(fontFamily: 'Cairo'))),
                  ],
                  onChanged: (v) => setSheet(() => typeId = v ?? typeId),
                  decoration: const InputDecoration(hintText: 'اختر النوع'),
                ),
                const SizedBox(height: 14),
                const FieldLabel('اليوم'),
                DayStrip(selected: day, durationMin: 20, onPick: (d) => setSheet(() => day = d)),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: 'إضافة للانتظار',
                  onTap: () async {
                    final name = nameCtrl.text.trim();
                    final phone = phoneCtrl.text.trim();
                    if (name.isEmpty || phone.isEmpty) {
                      showToast(ctx, 'اكتب الاسم والموبايل');
                      return;
                    }
                    final type = types.firstWhere((t) => t.id == typeId);
                    await repo.addToWaitlist(name: name, phone: phone, type: type, day: day);
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    showToast(context, 'اتضافت لقائمة الانتظار');
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final repo = App.repo;
    final stats = repo.doctorStats;
    final requests = repo.pendingRequests;
    // The waiting list is read day by day, in the order the desk set.
    final waits = [...repo.waitlist]..sort((x, y) {
        final d = x.day.compareTo(y.day);
        return d != 0 ? d : (x.queuePos ?? 0).compareTo(y.queuePos ?? 0);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: CardBox(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(['حجوزات اليوم', 'طلبات جديدة', 'حجوزات الأسبوع'][i], style: Txt.tiny),
                      const SizedBox(height: 6),
                      Text(
                        arNum([stats['today'], stats['pending'], stats['week']][i]),
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 24, fontWeight: FontWeight.w700, color: Pal.green),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 18),
        Text('طلبات تنتظر قرارك', style: Txt.h2),
        const SizedBox(height: 4),
        Text('القبول يقفل الموعد ويرسل إشعاراً للمريض.', style: Txt.small),
        const SizedBox(height: 14),
        if (requests.isEmpty && waits.isEmpty)
          const EmptyState(icon: Icons.inbox_outlined, title: 'لا توجد طلبات جديدة', body: 'كل الطلبات تمت معالجتها')
        else
          for (final b in requests) ...[
            _RequestCard(key: ValueKey('req-${b.id}'), booking: b),
            const SizedBox(height: 12),
          ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: Text('قائمة الانتظار', style: Txt.h3)),
            GhostButton(
              label: 'إضافة للانتظار',
              icon: Icons.person_add_alt_1_rounded,
              height: 40,
              onTap: () => _addToWaitlist(context),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('اللي تيجي من غير موعد تتضاف هنا في ثانية، وتاخد دورها بالوصول.', style: Txt.tiny),
        const SizedBox(height: 10),
        if (waits.isEmpty)
          Text('مفيش حد في الانتظار دلوقتي.', style: Txt.small)
        else
          for (final b in waits) ...[
            _RequestCard(key: ValueKey('wait-${b.id}'), booking: b, waitlist: true),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

/// Tomorrow's appointments, the ones the desk reminds the day before.
///
/// Each row opens the reminder message on WhatsApp, written out and ready; the
/// send goes to the clinic's own WhatsApp Business.
class _TomorrowStrip extends StatelessWidget {
  const _TomorrowStrip({required this.bookings});
  final List<Booking> bookings;

  @override
  Widget build(BuildContext context) {
    return CardBox(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.notifications_active_outlined, size: 18, color: Pal.green),
              const SizedBox(width: 8),
              Expanded(child: Text('تذكير بكرة: ${arNum(bookings.length)} مواعيد', style: Txt.h3)),
            ],
          ),
          const SizedBox(height: 4),
          Text('الرسالة تفتح على واتساب العيادة جاهزة - راجعها وابعت.', style: Txt.tiny),
          const SizedBox(height: 8),
          for (final b in bookings)
            InkWell(
              onTap: () => _open(context, b),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Text(timeLabel(b.time), style: Txt.tiny),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(b.patientName,
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 13.5, color: Pal.ink)),
                    ),
                    const Icon(Icons.chat_outlined, size: 16, color: Pal.green),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _open(BuildContext context, Booking b) {
    final repo = App.repo;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WhatsAppPreviewPage(
          phone: b.patientPhone,
          message: repo.reminderMessage(b, repo.clinic),
          booking: b,
          subtitle: 'تذكير بموعد بكرة',
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({super.key, required this.booking, this.waitlist = false});
  final Booking booking;
  final bool waitlist;

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final b = booking;
    final d = parseDay(b.day);
    final isReschedule = b.status == stReschedule;
    return CardBox(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(color: Pal.creamDeep, shape: BoxShape.circle),
                child: Center(
                  child: Text(
                    b.patientName.isEmpty ? '؟' : b.patientName.characters.first,
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.w700, color: Pal.green),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.patientName, style: Txt.h3),
                    Text('${b.visitTypeName} - ${b.ref}', style: Txt.tiny),
                  ],
                ),
              ),
              StatusChip(status: b.status, small: true),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: Pal.cream, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_outlined, size: 16, color: Pal.green),
                const SizedBox(width: 8),
                Text(
                  isReschedule && b.proposedDay.isNotEmpty
                      ? '${dayLabel(parseDay(b.proposedDay))} - ${timeLabel(b.proposedTime)}'
                      : (waitlist
                          ? '${dayLabel(d)} - قائمة انتظار${b.proposedTime.isEmpty ? '' : ' - اتعرض عليها ${timeLabel(b.proposedTime)}'}'
                          : '${dayLabel(d)} - ${timeLabel(b.time)}'),
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 13.5, color: Pal.ink),
                ),
                const Spacer(),
                Text(priceLabel(b.price), style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, color: Pal.muted)),
              ],
            ),
          ),
          if (b.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('ملاحظة المريض: ${b.note}', style: Txt.tiny),
          ],
          const SizedBox(height: 12),
          if (waitlist) ...[
            // Nobody is booked from a waiting list automatically: the desk books
            // her into a slot, or offers one on WhatsApp and waits for her word.
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    label: 'احجزيها في أول موعد فاضي',
                    height: 44,
                    icon: Icons.event_available_rounded,
                    onTap: () => _bookFirst(context, b),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _offer(context, b),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: Pal.greenSoft, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.schedule_rounded, color: Pal.green, size: 20),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _whatsapp(context, b),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: Pal.greenSoft, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.chat_outlined, color: Pal.green, size: 20),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                GhostButton(label: 'تقديم', icon: Icons.arrow_upward_rounded, height: 40, onTap: () => _move(context, b, true)),
                const SizedBox(width: 8),
                GhostButton(label: 'تأخير', icon: Icons.arrow_downward_rounded, height: 40, onTap: () => _move(context, b, false)),
              ],
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: PrimaryButton(
                    label: isReschedule ? 'قبول التعديل' : 'قبول',
                    height: 44,
                    icon: Icons.check_rounded,
                    onTap: () => _accept(context, b),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GhostButton(
                    label: 'رفض',
                    color: Pal.red,
                    height: 44,
                    onTap: () => _decline(context, b),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _whatsapp(context, b),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: Pal.greenSoft, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.chat_outlined, color: Pal.green, size: 20),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _accept(BuildContext context, Booking b) async {
    final repo = App.repo;
    if (b.status == stReschedule) {
      await repo.approveReschedule(b);
    } else {
      await repo.acceptBooking(b);
    }
    if (!context.mounted) return;
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('تم القبول', style: Txt.h3),
        content: Text('تم تأكيد الموعد وإشعار المريض. إرسال رسالة واتساب الآن؟', style: Txt.body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('واتساب', style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (send == true) {
      if (!context.mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => WhatsAppPreviewPage(
            phone: b.patientPhone,
            message: repo.whatsappMessage(b, repo.clinic),
            booking: b,
          ),
        ),
      );
    }
  }

  Future<void> _decline(BuildContext context, Booking b) async {
    final repo = App.repo;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('رفض الطلب', style: Txt.h3),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('سيصل إشعار للمريض بالرفض. سبب الرفض اختياري.', style: Txt.small),
            const SizedBox(height: 12),
            AppInput(controller: ctrl, hint: 'سبب الرفض (اختياري)'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('رجوع', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('رفض', style: TextStyle(fontFamily: 'Cairo', color: Pal.red, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;
    if (b.status == stReschedule) {
      await repo.rejectReschedule(b);
    } else {
      await repo.declineBooking(b, reason: ctrl.text.trim());
    }
  }

  void _whatsapp(BuildContext context, Booking b) {
    final repo = App.repo;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WhatsAppPreviewPage(
          phone: b.patientPhone,
          message: repo.whatsappMessage(b, repo.clinic),
          booking: b,
        ),
      ),
    );
  }

  /// Books a waiting woman into the first free slot of her day and offers the
  /// confirmation message in one go.
  Future<void> _bookFirst(BuildContext context, Booking b) async {
    final repo = App.repo;
    final err = await repo.bookFromWaitlist(b);
    if (!context.mounted) return;
    if (err != null) {
      showToast(context, err);
      return;
    }
    final fresh = repo.bookings.where((x) => x.id == b.id).toList();
    final booked = fresh.isEmpty ? b : fresh.first;
    showToast(context, 'اتحجزت ${timeLabel(booked.time)} - ${booked.ref}');
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('تم الحجز', style: Txt.h3),
        content: Text('${booked.patientName} اتحجزت ${dayLabel(parseDay(booked.day))} الساعة ${timeLabel(booked.time)}. نبعت لها رسالة التأكيد على واتساب؟',
            style: Txt.body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لاحقاً', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('واتساب', style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (send != true || !context.mounted) return;
    _whatsapp(context, booked);
  }

  /// Offers one free slot of her day to a woman on the waiting list.
  Future<void> _offer(BuildContext context, Booking b) async {
    final repo = App.repo;
    final slots = repo.slotsFor(b.day, b.durationMin);
    if (slots.isEmpty) {
      showToast(context, 'مفيش موعد فاضي ${dayLabel(parseDay(b.day))}');
      return;
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('عرض موعد على ${b.patientName}', style: Txt.h3),
              const SizedBox(height: 4),
              Text(dayLabel(parseDay(b.day)), style: Txt.tiny),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final slot in slots)
                    OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, slot),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Pal.green),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(timeLabel(slot), style: const TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    await repo.offerSlotTo(b, b.day, picked);
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WhatsAppPreviewPage(
          phone: b.patientPhone,
          message: repo.waitlistOfferMessage(b, b.day, picked, repo.clinic),
          booking: b,
          subtitle: 'عرض موعد فاضي',
        ),
      ),
    );
  }

  /// The desk orders the waiting list itself; the order survives a refresh.
  Future<void> _move(BuildContext context, Booking b, bool up) async {
    final moved = await App.repo.moveInWaitlist(b, up: up);
    if (!context.mounted) return;
    showToast(context, moved ? 'تم الترتيب' : 'هي في أول القائمة أو آخرها');
  }
}

/// Every message the clinic sends on WhatsApp is written by the app and then
/// shown here as editable text: the doctor changes the wording if he wants,
/// and only what is in the box goes out.
class WhatsAppPreviewPage extends StatefulWidget {
  const WhatsAppPreviewPage({
    super.key,
    required this.phone,
    required this.message,
    this.booking,
    this.subtitle = 'رسالة تأكيد الموعد',
  });

  final String phone;
  final String message;
  final String subtitle;

  /// When present, the booking card is drawn from it and sent as a picture
  /// beside the message.
  final Booking? booking;

  @override
  State<WhatsAppPreviewPage> createState() => _WhatsAppPreviewPageState();
}

class _WhatsAppPreviewPageState extends State<WhatsAppPreviewPage> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.message);
  Uint8List? _png;
  bool _sending = false;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _drawTicket();
  }

  /// The card is drawn once when the page opens, so he sees exactly the
  /// picture that will be sent before he sends it.
  Future<void> _drawTicket() async {
    final b = widget.booking;
    if (b == null) return;
    final bytes = await App.repo.ticketPng(b);
    if (!mounted) return;
    setState(() => _png = bytes);
  }

  /// The same ticket picture, on paper: a small page a printer turns into the
  /// slip she takes to the desk.
  Future<void> _print() async {
    final png = _png;
    if (png == null) return;
    setState(() => _printing = true);
    try {
      final doc = pw.Document();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(80 * PdfPageFormat.mm, 116 * PdfPageFormat.mm),
          build: (ctx) => pw.Padding(
            padding: const pw.EdgeInsets.all(3 * PdfPageFormat.mm),
            child: pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.contain),
          ),
        ),
      );
      final bytes = await doc.save();
      await Printing.layoutPdf(onLayout: (format) => bytes);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _send() async {
    final b = widget.booking;
    if (b == null) {
      await openWhatsApp(widget.phone, _ctrl.text);
      return;
    }
    setState(() => _sending = true);
    String? path;
    try {
      path = await App.repo.ticketFile(b);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (!mounted) return;
    if (path != null && path != 'download') {
      // The picture and the text go out together in one share.
      await Share.shareXFiles(
        [XFile(path, mimeType: 'image/png')],
        text: _ctrl.text,
      );
      return;
    }
    await openWhatsApp(widget.phone, _ctrl.text);
    if (!mounted) return;
    showToast(context, path == 'download'
        ? 'تم تنزيل صورة الحجز - ابعتها مع الرسالة'
        : 'الرسالة تفتح من غير صورة على الجهاز ده');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'معاينة وإرسال واتساب',
      subtitle: widget.subtitle,
      onBack: () => Navigator.pop(context),
      maxWidth: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            color: const Color(0xFFE7F6EC),
            border: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.chat_outlined, size: 18, color: Pal.green),
                    const SizedBox(width: 8),
                    Text('إلى ${prettyPhone(widget.phone)}', style: Txt.tiny),
                  ],
                ),
                if (_png != null) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(_png!, fit: BoxFit.contain),
                  ),
                  const SizedBox(height: 6),
                  Text('الصورة دي بتتبعت مع الرسالة', style: Txt.tiny),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _ctrl,
                  minLines: 8,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 14.5, height: 1.7, color: Pal.ink),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const SizedBox(height: 6),
                Text('تقدر تعدل الرسالة قبل الإرسال', style: Txt.tiny),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: _sending ? 'جاري التجهيز...' : 'إرسال على واتساب',
            icon: Icons.send_rounded,
            enabled: !_sending,
            onTap: _send,
          ),
          if (_png != null) ...[
            const SizedBox(height: 10),
            GhostButton(
              label: _printing ? 'جاري التحضير...' : 'طباعة التذكرة',
              icon: Icons.print_outlined,
              onTap: _printing ? null : _print,
            ),
          ],
          const SizedBox(height: 10),
          GhostButton(
            label: 'نسخ الرسالة',
            icon: Icons.copy_rounded,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: _ctrl.text));
              if (!context.mounted) return;
              showToast(context, 'تم نسخ الرسالة');
            },
          ),
        ],
      ),
    );
  }
}

/// «دور ٢» - where she stands among the women already in the clinic. Taken
/// from her own day's queue, so a woman who is here always has a number.
String _queuePlace(Booking b) {
  final n = _queueNumber(b);
  return n == null ? '' : 'دور ${arNum(n)}';
}

/// Her place in the queue as a number, for the round badge on the card.
int? _queueNumber(Booking b) => App.repo.queueIndexOn(b.day)[b.id];

class DoctorAgendaPage extends StatefulWidget {
  const DoctorAgendaPage({super.key});
  @override
  State<DoctorAgendaPage> createState() => _DoctorAgendaPageState();
}

class _DoctorAgendaPageState extends State<DoctorAgendaPage> {
  late String _day = dayKey(DateTime.now());

  /// The state a card is showing while its write is still in flight, so a tap
  /// answers in the same frame instead of after the database.
  final Map<String, String> _pending = {};

  /// Her place among the women in the clinic, computed from the list on screen.
  /// Whoever is in the examination room is first, then the doctor's order, then
  /// the order they arrived.
  Map<String, int> _numbers(List<Booking> list) {
    final queue = list.where((x) {
      final s = _pending[x.id] ?? x.status;
      return s == stInRoom || s == stArrived;
    }).toList();
    queue.sort((a, b) {
      final sa = _pending[a.id] ?? a.status;
      final sb = _pending[b.id] ?? b.status;
      final ra = sa == stInRoom ? 0 : 1;
      final rb = sb == stInRoom ? 0 : 1;
      if (ra != rb) return ra.compareTo(rb);
      // The booked patients keep their appointment order - coming early does
      // not move anyone up. A woman with no appointment queues behind them, in
      // the order the desk recorded her attendance.
      final wa = a.time.isEmpty;
      final wb = b.time.isEmpty;
      if (wa != wb) return wa ? 1 : -1;
      if (!wa) return a.time.compareTo(b.time);
      final pa = a.queuePos;
      final pb = b.queuePos;
      if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
      if (pa != null && pb == null) return -1;
      if (pa == null && pb != null) return 1;
      return a.arrivedAt.compareTo(b.arrivedAt);
    });
    return {for (var i = 0; i < queue.length; i++) queue[i].id: i + 1};
  }

  /// One booking as a page: saved and shared on the phone, downloaded in the
  /// browser. Built off the main thread by the repository.
  Future<void> _saveBookingPdf(BuildContext context, Booking b) async {
    try {
      final bytes = await App.repo.bookingPdf(b);
      final path = await App.repo.savePdf('booking-${b.ref}', bytes);
      if (!context.mounted) return;
      if (path == null) {
        showToast(context, 'تعذر تجهيز الملف');
        return;
      }
      if (path == 'download') {
        showToast(context, 'تم تنزيل الملف - افتحه أو اطبعه من المتصفح');
        return;
      }
      await Share.shareXFiles([XFile(path)], text: 'تأكيد موعد - ${b.patientName}');
    } catch (e) {
      if (context.mounted) showToast(context, 'تعذر تجهيز الملف');
    }
  }

  /// The whole day on one page, for the desk.
  Future<void> _saveAgendaPdf(BuildContext context) async {
    try {
      final bytes = await App.repo.agendaPdf(_day);
      final path = await App.repo.savePdf('agenda-$_day', bytes);
      if (!context.mounted) return;
      if (path == null) {
        showToast(context, 'تعذر تجهيز الملف');
        return;
      }
      if (path == 'download') {
        showToast(context, 'تم تنزيل أجندة اليوم - افتحها أو اطبعها من المتصفح');
        return;
      }
      await Share.shareXFiles([XFile(path)], text: 'أجندة ${dayLabel(parseDay(_day))}');
    } catch (e) {
      if (context.mounted) showToast(context, 'تعذر تجهيز الملف');
    }
  }

  /// Flip the chip now, write behind it, and put it back if the write fails.
  Future<void> _changeState(
      Booking b, String status, Future<void> Function() write, String done) async {
    setState(() => _pending[b.id] = status);
    try {
      await write();
    } catch (e) {
      if (!mounted) return;
      setState(() => _pending.remove(b.id));
      showToast(context, 'تعذر الحفظ - رجعنا الحالة زي ما كانت');
      return;
    }
    if (!mounted) return;
    setState(() => _pending.remove(b.id));
    showToast(context, done);
  }

  /// The queue moves with the clock: a woman who came early takes her turn the
  /// moment her hour comes, without anyone having to tap the screen.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    // Opening the screen is the moment to ask what changed elsewhere: a booking
    // made from her phone should be here without anyone tapping refresh.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (App.repo.syncEnabled) App.repo.syncNow(silent: true);
      // The ten-minute alerts for today go back on this phone every time the
      // desk opens the agenda, so a missed or wiped schedule repairs itself.
      App.repo.refreshDeskAlerts();
    });
  }

  /// A slot just came free: the first woman on that day's waiting list is
  /// offered it on WhatsApp. Nothing is booked until she answers.
  Future<void> _offerFreedSlot(BuildContext context, Booking freed) async {
    final repo = App.repo;
    if (freed.time.isEmpty) return;
    final waiting = repo.waitlistOn(freed.day);
    if (waiting.isEmpty) return;
    final first = waiting.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('الموعد فضي', style: Txt.h3),
        content: Text(
            '${timeLabel(freed.time)} بقى فاضي. نعرضه على ${first.patientName} - أول واحدة في قائمة الانتظار؟',
            style: Txt.body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بعدين', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ابعت لها', style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;
    await repo.offerSlotTo(first, freed.day, freed.time);
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WhatsAppPreviewPage(
          phone: first.patientPhone,
          message: repo.waitlistOfferMessage(first, freed.day, freed.time, repo.clinic),
          booking: first,
          subtitle: 'عرض موعد فاضي',
        ),
      ),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A booking that arrives from the patient side lands in the repository and
    // notifies; without this the screen kept showing what it was painted with
    // until he left it and came back.
    return AnimatedBuilder(
      animation: App.repo,
      builder: (context, _) => _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final repo = App.repo;
    final list = repo.bookingsOn(_day);
    // The queue numbers are computed here, from the list on screen and the
    // states being shown, so a woman entering the room renumbers everyone in
    // the same frame - a number is never left stale.
    final numbers = _numbers(list);
    final counted =
        list.where((b) => b.status == stAccepted || b.status == stCompleted || b.status == stArrived || b.status == stInRoom).toList();
    final income = counted.fold<int>(0, (s, b) => s + b.total);
    final noPrice = counted.where((b) => b.price == null).length;
    final closed = !repo.schedule.isOpenOn(parseDay(_day));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${dayLabel(parseDay(_day))}${closed ? ' - يوم مغلق' : ''}', style: Txt.h3),
        const SizedBox(height: 14),
        DayStrip(selected: _day, durationMin: 20, onPick: (d) {
            setState(() => _day = d);
            if (App.repo.syncEnabled) App.repo.syncNow(silent: true);
          }),
        if (repo.tomorrowBookings.isNotEmpty) ...[
          const SizedBox(height: 14),
          _TomorrowStrip(bookings: repo.tomorrowBookings),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: CardBox(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('عدد المواعيد', style: Txt.tiny),
                    const SizedBox(height: 4),
                    Text(arNum(list.length),
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 22, fontWeight: FontWeight.w700, color: Pal.green)),
                  ],
                ),
              ),
            ),
            // The day's money belongs to the doctor. A secretary sees the
            // count and the queue, never a figure in pounds.
            if (repo.canSeeMoney) ...[
              const SizedBox(width: 10),
              Expanded(
                child: CardBox(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('المتوقع', style: Txt.tiny),
                      const SizedBox(height: 4),
                      Text(noPrice == counted.length && counted.isNotEmpty ? 'لم تُحدَّد' : '${arNum(income)} ج.م',
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 22, fontWeight: FontWeight.w700, color: Pal.green)),
                      if (noPrice > 0 && noPrice < counted.length)
                        Text('+ ${arNum(noPrice)} بدون سعر', style: Txt.tiny),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        Builder(builder: (_) {
          // The queue is today's queue. On any other day the counters would be
          // describing a different day than the cards under them.
          if (_day != dayKey(DateTime.now())) return const SizedBox.shrink();
          final due = list.where((b) => b.status == stArrived && repo.timeHasCome(b)).length;
          final early = list.where(repo.waitingForHerTime).length;
          final late = repo.lateToday.length;
          if (due == 0 && early == 0 && late == 0) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              [
                'في الدور الآن ${arNum(due)}',
                'وصلوا بدري ومستنيين ميعادهم ${arNum(early)}',
                if (late > 0) 'متأخرة عن موعدها ${arNum(late)}',
              ].join(' - '),
              style: late > 0
                  ? const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: Pal.red, fontWeight: FontWeight.w700)
                  : Txt.tiny,
            ),
          );
        }),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: GhostButton(
                label: 'حجز سريع - مريضة جاءت بدون حجز',
                icon: Icons.person_add_alt_1_outlined,
                onTap: () => showWalkInSheet(context, _day),
              ),
            ),
            const SizedBox(width: 10),
            GhostButton(
              label: 'أجندة اليوم PDF',
              icon: Icons.picture_as_pdf_outlined,
              onTap: () => _saveAgendaPdf(context),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (list.isEmpty)
          const EmptyState(icon: Icons.event_busy_outlined, title: 'لا مواعيد في هذا اليوم', body: 'اختر يوماً آخر من الشريط')
        else
          for (final b in list) ...[
            CardBox(
              key: ValueKey('agenda-${b.id}'),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Column(
                    children: [
                      Text(timeLabel(b.time),
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.w700, color: Pal.green)),
                      const SizedBox(height: 2),
                      Text('${arNum(b.durationMin)} د', style: Txt.tiny),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: InkWell(
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PatientHistoryPage(name: b.patientName, phone: b.patientPhone),
                                  ),
                                ),
                                child: Text(b.patientName, style: Txt.h3, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                            if (b.ref.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Pal.cream,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(color: Pal.line),
                                ),
                                child: Text(
                                  b.ref,
                                  style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Pal.ink),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text('${b.visitTypeName} - ${prettyPhone(b.patientPhone)}', style: Txt.tiny),
                        if (b.status == stAccepted && repo.lateToday.any((x) => x.id == b.id))
                          Text(
                            'متأخرة ${arNum(repo.lateMinutes(b))} دقيقة عن موعدها',
                            style: const TextStyle(
                                fontFamily: 'Cairo', fontSize: 11, color: Pal.red, fontWeight: FontWeight.w700),
                          ),
                        if (b.arrivedAt.isNotEmpty)
                          Text(
                            [
                              'وصلت ${clockOfIso(b.arrivedAt)}',
                              if (repo.waitingForHerTime(b)) 'ميعادها لسه ما جاء',
                              if (repo.arrivedLate(b)) 'وصلت متأخرة - آخر الدور',
                            ].join(' - '),
                            style: repo.waitingForHerTime(b) || repo.arrivedLate(b)
                                ? const TextStyle(
                                    fontFamily: 'Cairo', fontSize: 11, color: Pal.amber, fontWeight: FontWeight.w700)
                                : Txt.tiny,
                          ),
                      ],
                    ),
                  ),
                  if (numbers[b.id] != null) ...[
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Pal.green, shape: BoxShape.circle),
                      child: Text(
                        arNum(numbers[b.id]),
                        style: const TextStyle(
                            fontFamily: 'Cairo', fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (repo.isLate(b)) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: Pal.creamDeep, borderRadius: BorderRadius.circular(8)),
                      child: const Text('متأخرة',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 11, fontWeight: FontWeight.w700, color: Pal.red)),
                    ),
                    const SizedBox(width: 6),
                  ],
                  StatusChip(status: _pending[b.id] ?? b.status, small: true),
                  const SizedBox(width: 8),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded, size: 20, color: Pal.muted),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    onSelected: (v) async {
                      if (v == 'edit') {
                        if (!context.mounted) return;
                        await showVisitEditSheet(context, b);
                      } else if (v == 'arrived') {
                        await _changeState(b, stArrived, () => repo.markArrived(b), 'تم تسجيل وصول المريضة');
                      } else if (v == 'done') {
                        await _changeState(b, stCompleted, () => repo.completeBooking(b), 'تم تسجيل الزيارة');
                      } else if (v == 'remind') {
                        if (!context.mounted) return;
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => WhatsAppPreviewPage(
                              phone: b.patientPhone,
                              message: repo.reminderMessage(b, repo.clinic),
                              booking: b,
                              subtitle: 'تذكير بالموعد',
                            ),
                          ),
                        );
                      } else if (v == 'pdf') {
                      await _saveBookingPdf(context, b);
                    } else if (v == 'move') {
                        if (!context.mounted) return;
                        await showDoctorRescheduleSheet(context, b);
                      } else if (v == 'up' || v == 'down') {
                        final moved = await repo.moveInQueue(b, up: v == 'up');
                        if (!context.mounted) return;
                        showToast(context, moved ? 'تم تغيير الدور' : 'مفيش تغيير - هي في أول الدور أو آخره');
                      } else if (v == 'inroom') {
                        await _changeState(b, stInRoom, () => repo.markInRoom(b), 'تم تسجيل دخولها حجرة الكشف');
                      } else if (v == 'call') {
                        await launchUrl(Uri.parse('tel:${prettyPhone(b.patientPhone)}'));
                      } else if (v == 'cancel') {
                        final ok = await confirmDialog(context,
                            title: 'إلغاء الموعد', body: 'سيصل إشعار للمريض بإلغاء الموعد.', yes: 'إلغاء الموعد');
                        if (!ok) return;
                        await repo.cancelBooking(b, byDoctor: true);
                        if (!context.mounted) return;
                        await _offerFreedSlot(context, b);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'arrived', child: Text('وصلت العيادة', style: TextStyle(fontFamily: 'Cairo'))),
                      const PopupMenuItem(value: 'inroom', child: Text('في حجرة الكشف', style: TextStyle(fontFamily: 'Cairo'))),
                      const PopupMenuItem(value: 'done', child: Text('تمت الزيارة', style: TextStyle(fontFamily: 'Cairo'))),
                      // Price and doctor note live in the doctor's sheet. She
                      // still moves a booking with «تأجيل الموعد» below.
                      if (repo.canSeeMoney)
                        const PopupMenuItem(value: 'edit', child: Text('تعديل الزيارة والسعر', style: TextStyle(fontFamily: 'Cairo'))),
                      const PopupMenuItem(value: 'move', child: Text('تأجيل الموعد', style: TextStyle(fontFamily: 'Cairo'))),
                      // Her place in the queue is his to set once she is in.
                      if (b.status == stArrived && repo.timeHasCome(b)) ...[
                        const PopupMenuItem(value: 'up', child: Text('تقديم في الدور', style: TextStyle(fontFamily: 'Cairo'))),
                        const PopupMenuItem(value: 'down', child: Text('تأخير في الدور', style: TextStyle(fontFamily: 'Cairo'))),
                      ],
                      const PopupMenuItem(value: 'pdf', child: Text('حفظ PDF', style: TextStyle(fontFamily: 'Cairo'))),
                      const PopupMenuItem(value: 'remind', child: Text('تذكير بالموعد', style: TextStyle(fontFamily: 'Cairo'))),
                      const PopupMenuItem(value: 'call', child: Text('اتصال', style: TextStyle(fontFamily: 'Cairo'))),
                      const PopupMenuItem(value: 'cancel', child: Text('إلغاء الموعد', style: TextStyle(fontFamily: 'Cairo', color: Pal.red))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

class DoctorAdminPage extends StatefulWidget {
  const DoctorAdminPage({super.key});
  @override
  State<DoctorAdminPage> createState() => _DoctorAdminPageState();
}

class _DoctorAdminPageState extends State<DoctorAdminPage> {
  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final c = repo.clinic;
    final stats = repo.doctorStats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!repo.syncEnabled) ...[
          CardBox(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncPage())),
            color: Pal.amberSoft,
            border: false,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.sync_disabled_rounded, size: 20, color: Pal.amber),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('الجهاز مش متفعّل للمزامنة - اضغط للتفعيل',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 13.5, fontWeight: FontWeight.w700, color: Pal.amber)),
                ),
                const Icon(Icons.chevron_left_rounded, size: 18, color: Pal.amber),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        CardBox(
          color: Pal.green,
          border: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.name, style: const TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
              const SizedBox(height: 4),
              Text(c.doctor, style: TextStyle(fontFamily: 'Cairo', fontSize: 13.5, color: Colors.white.withValues(alpha: 0.85))),
              const SizedBox(height: 16),
              Row(
                children: [
                  _MiniStat(label: 'اليوم', value: '${arNum(stats['today'])}'),
                  _MiniStat(label: 'طلبات', value: '${arNum(stats['pending'])}'),
                  _MiniStat(label: 'الأسبوع', value: '${arNum(stats['week'])}'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        CardBox(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(repo.schedule.paused ? Icons.pause_circle_outline : Icons.play_circle_outline, color: repo.schedule.paused ? Pal.red : Pal.green),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(repo.schedule.paused ? 'الحجز متوقف' : 'الحجز مفتوح', style: Txt.h3),
                    Text('إيقاف الاستقبال يمنع أي حجز جديد فوراً.', style: Txt.tiny),
                  ],
                ),
              ),
              _OpenSwitch(
                value: !repo.schedule.paused,
                onChanged: (open) async {
                  try {
                    await repo.setPaused(!open);
                  } catch (e) {
                    if (!context.mounted) return;
                    showToast(context, 'تعذر الحفظ. رجعنا الحالة زي ما كانت.');
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _AdminTile(
          icon: Icons.medical_information_outlined,
          title: 'أنواع الزيارة',
          subtitle: 'المدة والسعر لكل نوع',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitTypesAdminPage())),
        ),
        _AdminTile(
          icon: Icons.calendar_month_outlined,
          title: 'أيام وساعات العمل',
          subtitle: 'أيام الأسبوع ومواعيد الفتح والإغلاق',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HoursAdminPage())),
        ),
        _AdminTile(
          icon: Icons.timer_outlined,
          title: 'مدة الكشف',
          subtitle: 'المدة الافتراضية للمواعيد',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DurationAdminPage())),
        ),
        _AdminTile(
          icon: Icons.storefront_outlined,
          title: 'بيانات العيادة',
          subtitle: 'الاسم والعنوان والتليفون والمواعيد',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ClinicDataAdminPage())),
        ),
        _AdminTile(
          icon: Icons.chat_bubble_outline_rounded,
          title: 'رسالة الواتس',
          subtitle: 'نص التأكيد والتذكير - تعدله زي ما تحب',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WhatsAppTemplatePage())),
        ),
        _AdminTile(
          icon: Icons.tv_rounded,
          title: 'شاشة الاستقبال',
          subtitle: 'تابلت يعرض الدور الحالي واللي بعده',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReceptionDisplayPage())),
        ),
        _AdminTile(
          icon: Icons.qr_code_2_rounded,
          title: 'كود الدخول عند الباب',
          subtitle: 'المريضة تمسحه فتحجز أو تسجل وصولها',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EntranceQrPage())),
        ),
        _AdminTile(
          icon: repo.syncEnabled ? Icons.sync_rounded : Icons.sync_problem_rounded,
          title: 'مزامنة العيادة',
          subtitle: repo.syncEnabled
              ? 'جهاز الطبيب والسكرتيرة على نفس البيانات'
              : 'الجهاز ده محتاج تفعيل بكلمة سر المزامنة',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncPage())),
        ),
        _AdminTile(
          icon: Icons.payments_outlined,
          title: 'إيراد العيادة',
          subtitle: 'اليوم أو شهر أو فترة - مع تصدير PDF',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RevenuePage())),
        ),
        _AdminTile(
          icon: Icons.event_busy_outlined,
          title: 'تقرير الغياب',
          subtitle: 'من حجز ولم يحضر',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NoShowPage())),
        ),
        _AdminTile(
          icon: Icons.groups_2_outlined,
          title: 'سعة الموعد',
          subtitle: 'عدد المرضى في نفس الوقت',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CapacityAdminPage())),
        ),
        _AdminTile(
          icon: Icons.group_add_outlined,
          title: 'حسابات الفريق',
          subtitle: 'الطبيب والسكرتيرة - يوزر وباسورد',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StaffAdminPage())),
        ),
        _AdminTile(
          icon: Icons.backup_outlined,
          title: 'النسخ الاحتياطي',
          subtitle: 'نسخة من البيانات بره التطبيق',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BackupPage())),
        ),
        _AdminTile(
          icon: Icons.science_outlined,
          title: 'بيانات تجريبية',
          subtitle: 'حالات جاهزة للتجربة وتمسحها بضغطة',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DemoDataPage())),
        ),
        _AdminTile(
          icon: Icons.history_rounded,
          title: 'سجل التغييرات',
          subtitle: 'مين غيّر أو ألغى موعد وامتى',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangeLogPage())),
        ),
        _AdminTile(
          icon: Icons.insights_rounded,
          title: 'إحصائيات العيادة',
          subtitle: 'نسبة الغياب ومتوسط الانتظار وأزحم الأوقات',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StatsPage())),
        ),
        _AdminTile(
          icon: Icons.lock_outline_rounded,
          title: 'كلمة مرور الطبيب',
          subtitle: 'تغيير كلمة الدخول',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordPage())),
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontFamily: 'Cairo', fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
          Text(label, style: TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: Colors.white.withValues(alpha: 0.8))),
        ],
      ),
    );
  }
}

class _AdminTile extends StatelessWidget {
  const _AdminTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        onTap: onTap,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: Pal.creamDeep, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 20, color: Pal.green),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Txt.h3),
                  Text(subtitle, style: Txt.tiny),
                ],
              ),
            ),
            const Icon(Icons.chevron_left_rounded, size: 20, color: Pal.muted),
          ],
        ),
      ),
    );
  }
}

class VisitTypesAdminPage extends StatelessWidget {
  const VisitTypesAdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'أنواع الزيارة',
      subtitle: 'المدة والسعر لكل نوع',
      onBack: () => Navigator.pop(context),
      // Rebuilds on its own so a deleted or added type disappears from the
      // list immediately instead of waiting for the screen to be reopened.
      child: AnimatedBuilder(
        animation: repo,
        builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in repo.visitTypes) ...[
            CardBox(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.name, style: Txt.h3),
                        const SizedBox(height: 2),
                        Text('${arNum(t.durationMin)} دقيقة - ${priceLabel(t.price)}', style: Txt.small),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 20, color: Pal.green),
                    onPressed: () => _edit(context, t),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20, color: Pal.red),
                    onPressed: () async {
                      final ok = await confirmDialog(context,
                          title: 'حذف نوع الزيارة',
                          body: 'سيتم إخفاء "${t.name}" من قائمة الحجز. الحجوزات القديمة تبقى كما هي.',
                          yes: 'حذف');
                      if (!ok) return;
                      await repo.deleteVisitType(t.id);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 6),
          GhostButton(
            label: 'إضافة نوع زيارة',
            icon: Icons.add_rounded,
            onTap: () => _edit(context, null),
          ),
        ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, VisitType? existing) async {
    final repo = App.repo;
    final name = TextEditingController(text: existing?.name ?? '');
    final dur = TextEditingController(text: '${existing?.durationMin ?? 20}');
    final price = TextEditingController(text: existing?.price?.toString() ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(existing == null ? 'نوع زيارة جديد' : 'تعديل نوع الزيارة', style: Txt.h3),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FieldLabel('الاسم'),
              AppInput(controller: name, hint: 'كشف'),
              const SizedBox(height: 12),
              const FieldLabel('المدة بالدقائق'),
              AppInput(controller: dur, hint: '20', keyboard: TextInputType.number),
              const SizedBox(height: 12),
              const FieldLabel('السعر بالجنيه (اتركه فارغاً إن لم تحدد)'),
              AppInput(controller: price, hint: 'اتركه فارغاً', keyboard: TextInputType.number),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ', style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;
    final t = VisitType(
      id: existing?.id ?? newId('vt'),
      name: name.text.trim().isEmpty ? 'زيارة' : name.text.trim(),
      durationMin: int.tryParse(dur.text.trim()) ?? 20,
      price: int.tryParse(price.text.trim()),
      sort: existing?.sort ?? repo.visitTypes.length + 1,
      active: true,
    );
    await repo.saveVisitType(t);
  }
}

class HoursAdminPage extends StatefulWidget {
  const HoursAdminPage({super.key});
  @override
  State<HoursAdminPage> createState() => _HoursAdminPageState();
}

class _HoursAdminPageState extends State<HoursAdminPage> {
  late WorkingSchedule _s;

  @override
  void initState() {
    super.initState();
    // Edit a copy: backing out without saving must not change the real hours.
    _s = App.repo.schedule.copy();
  }

  Future<void> _pickTime(int weekday, bool isOpen) async {
    final h = _s.days[weekday];
    if (h == null) return;
    final current = isOpen ? h.open : h.close;
    final parts = current.split(':');
    final hh = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 9;
    final mm = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hh, minute: mm),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      final value = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      if (isOpen) {
        h.open = value;
      } else {
        h.close = value;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final offDays = List.generate(14, (i) => DateTime.now().add(Duration(days: i)));
    return ScreenFrame(
      title: 'أيام وساعات العمل',
      subtitle: 'حدد الأيام ومواعيد الفتح والإغلاق',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var wd = 6; wd <= 7; wd++) _dayRow(wd),
          for (var wd = 1; wd <= 5; wd++) _dayRow(wd),
          const SizedBox(height: 16),
          Text('إغلاق أيام محددة', style: Txt.h3),
          const SizedBox(height: 4),
          Text('مثل الأجازات أو الأعياد. اليوم المغلق لا يظهر مواعيد.', style: Txt.tiny),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in offDays)
                InkWell(
                  onTap: () => setState(() {
                    final k = dayKey(d);
                    if (_s.offDays.contains(k)) {
                      _s.offDays.remove(k);
                    } else {
                      _s.offDays.add(k);
                    }
                  }),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: _s.offDays.contains(dayKey(d)) ? Pal.redSoft : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _s.offDays.contains(dayKey(d)) ? Pal.red : Pal.line),
                    ),
                    child: Text(
                      '${weekdayAr[d.weekday]} ${arNum(d.day)}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12.5,
                        color: _s.offDays.contains(dayKey(d)) ? Pal.red : Pal.ink,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          PrimaryButton(
            label: 'حفظ التعديلات',
            onTap: () async {
              await repo.saveSchedule(_s);
              if (!context.mounted) return;
              showToast(context, 'تم حفظ ساعات العمل');
            },
          ),
        ],
      ),
    );
  }

  Widget _dayRow(int wd) {
    final h = _s.days[wd]!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CardBox(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox(width: 64, child: Text(weekdayAr[wd], style: Txt.h3)),
            Switch(
              value: !h.closed,
              activeThumbColor: Pal.green,
              onChanged: (v) => setState(() => h.closed = !v),
            ),
            const Spacer(),
            if (!h.closed) ...[
              InkWell(
                onTap: () => _pickTime(wd, true),
                child: _TimeChip(label: 'من', value: timeLabel(h.open)),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => _pickTime(wd, false),
                child: _TimeChip(label: 'إلى', value: timeLabel(h.close)),
              ),
            ] else
              Text('مغلق', style: Txt.small),
          ],
        ),
      ),
    );
  }
}

class _TimeChip extends StatelessWidget {
  const _TimeChip({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: Pal.cream, borderRadius: BorderRadius.circular(10), border: Border.all(color: Pal.line)),
      child: Row(
        children: [
          Text('$label ', style: Txt.tiny),
          Text(value, style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.w700, color: Pal.ink)),
        ],
      ),
    );
  }
}

class DurationAdminPage extends StatefulWidget {
  const DurationAdminPage({super.key});
  @override
  State<DurationAdminPage> createState() => _DurationAdminPageState();
}

class _DurationAdminPageState extends State<DurationAdminPage> {
  int _duration = 20;

  @override
  void initState() {
    super.initState();
    final t = App.repo.activeVisitTypes;
    if (t.isNotEmpty) _duration = t.first.durationMin;
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final today = dayKey(DateTime.now());
    final slots = repo.slotsFor(today, _duration);
    return ScreenFrame(
      title: 'مدة الكشف',
      subtitle: 'المدة التي يبني عليها النظام المواعيد',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('مدة الزيارة', style: Txt.h3),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in [10, 15, 20, 25, 30, 45])
                      InkWell(
                        onTap: () => setState(() => _duration = m),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 62,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _duration == m ? Pal.green : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _duration == m ? Pal.green : Pal.line),
                          ),
                          child: Text(
                            arNum(m),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: _duration == m ? Colors.white : Pal.ink,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('المدة الحالية: ${arNum(_duration)} دقيقة. عدد المواعيد المتاحة اليوم: ${arNum(slots.length)}.',
                    style: Txt.small),
                const SizedBox(height: 14),
                PrimaryButton(
                  label: 'حفظ',
                  onTap: () async {
                    for (final t in repo.visitTypes) {
                      if (t.durationMin != _duration) {
                        t.durationMin = _duration;
                        await repo.saveVisitType(t);
                      }
                    }
                    if (!context.mounted) return;
                    showToast(context, 'تم تحديث مدة الزيارة لكل الأنواع');
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('أوقات اليوم', style: Txt.h3),
                const SizedBox(height: 10),
                if (slots.isEmpty)
                  Text('لا توجد أوقات متاحة اليوم (يوم مغلق أو مكتمل).', style: Txt.small)
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final s in slots) Chip(label: Text(timeLabel(s), style: const TextStyle(fontFamily: 'Cairo', fontSize: 12)))],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ClinicDataAdminPage extends StatefulWidget {
  const ClinicDataAdminPage({super.key});
  @override
  State<ClinicDataAdminPage> createState() => _ClinicDataAdminPageState();
}

class _ClinicDataAdminPageState extends State<ClinicDataAdminPage> {
  late final TextEditingController _name;
  late final TextEditingController _doctor;
  late final TextEditingController _t1;
  late final TextEditingController _t2;
  late final TextEditingController _address;
  late final TextEditingController _map;
  late final TextEditingController _p1;
  late final TextEditingController _p2;
  late final TextEditingController _hours;
  late final TextEditingController _wa;

  @override
  void initState() {
    super.initState();
    final c = App.repo.clinic;
    _name = TextEditingController(text: c.name);
    _doctor = TextEditingController(text: c.doctor);
    _t1 = TextEditingController(text: c.title1);
    _t2 = TextEditingController(text: c.title2);
    _address = TextEditingController(text: c.address);
    _map = TextEditingController(text: c.mapUrl);
    _p1 = TextEditingController(text: c.phone1);
    _p2 = TextEditingController(text: c.phone2);
    _hours = TextEditingController(text: c.hoursText);
    _wa = TextEditingController(text: c.whatsapp);
  }

  @override
  void dispose() {
    for (final c in [_name, _doctor, _t1, _t2, _address, _map, _p1, _p2, _hours, _wa]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'بيانات العيادة',
      subtitle: 'تظهر للجميع في التطبيق',
      onBack: () => Navigator.pop(context),
      maxWidth: 720,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FieldLabel('اسم العيادة'),
                AppInput(controller: _name),
                const SizedBox(height: 14),
                const FieldLabel('اسم الطبيب'),
                AppInput(controller: _doctor),
                const SizedBox(height: 14),
                const FieldLabel('اللقب العلمي'),
                AppInput(controller: _t1),
                const SizedBox(height: 14),
                const FieldLabel('التخصص'),
                AppInput(controller: _t2),
                const SizedBox(height: 14),
                const FieldLabel('العنوان'),
                AppInput(controller: _address, maxLines: 3),
                const SizedBox(height: 14),
                const FieldLabel('رابط الخريطة'),
                AppInput(controller: _map),
                const SizedBox(height: 14),
                const FieldLabel('تليفون ١'),
                AppInput(controller: _p1, keyboard: TextInputType.phone),
                const SizedBox(height: 14),
                const FieldLabel('تليفون ٢'),
                AppInput(controller: _p2, keyboard: TextInputType.phone),
                const SizedBox(height: 14),
                const FieldLabel('مواعيد العمل (نص يظهر للمرضى)'),
                AppInput(controller: _hours, maxLines: 2),
                const SizedBox(height: 14),
                const FieldLabel('رقم واتساب'),
                AppInput(controller: _wa, keyboard: TextInputType.phone),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: 'حفظ',
                  onTap: () async {
                    final c = repo.clinic
                      ..name = _name.text.trim()
                      ..doctor = _doctor.text.trim()
                      ..title1 = _t1.text.trim()
                      ..title2 = _t2.text.trim()
                      ..address = _address.text.trim()
                      ..mapUrl = _map.text.trim()
                      ..phone1 = _p1.text.trim()
                      ..phone2 = _p2.text.trim()
                      ..hoursText = _hours.text.trim()
                      ..whatsapp = _wa.text.trim();
                    await repo.saveClinic(c);
                    if (!context.mounted) return;
                    showToast(context, 'تم حفظ بيانات العيادة');
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});
  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'كلمة مرور الطبيب',
      onBack: () => Navigator.pop(context),
      maxWidth: 520,
      child: CardBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const FieldLabel('كلمة المرور الحالية'),
            AppInput(controller: _old, obscure: true),
            const SizedBox(height: 14),
            const FieldLabel('كلمة المرور الجديدة'),
            AppInput(controller: _new, obscure: true),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(fontFamily: 'Cairo', color: Pal.red, fontSize: 13.5)),
            ],
            const SizedBox(height: 18),
            PrimaryButton(
              label: 'حفظ',
              onTap: () async {
                final repo = App.repo;
                final ok = await repo.checkDoctorPassword(_old.text);
                if (!ok) {
                  setState(() => _error = 'كلمة المرور الحالية غير صحيحة');
                  return;
                }
                if (_new.text.length < 4) {
                  setState(() => _error = 'كلمة المرور الجديدة ٤ أحرف على الأقل');
                  return;
                }
                await repo.setDoctorPassword(_new.text);
                if (!context.mounted) return;
                showToast(context, 'تم تغيير كلمة المرور');
                Navigator.pop(context);
              },
            ),
          ],
        ),
      ),
    );
  }
}


/// Every visit of one patient, newest first, each with its price.

/// Her login, on her page where the doctor can see and set it: the username
/// (her mobile unless changed), whether the password is still the default one,
/// a way to change both, and one tap to send them to her on WhatsApp.
class _PatientLoginCard extends StatefulWidget {
  const _PatientLoginCard({required this.phone, required this.name});
  final String phone;
  final String name;

  @override
  State<_PatientLoginCard> createState() => _PatientLoginCardState();
}

class _PatientLoginCardState extends State<_PatientLoginCard> {
  bool _shown = false;

  String get phone => widget.phone;

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    // Listens to the data, so what he sets shows here at once.
    return AnimatedBuilder(
      animation: repo,
      builder: (context, _) {
        final user = repo.usernameFor(phone);
        final hasLogin = repo.hasLogin(phone);
        final isDefault = repo.hasDefaultPass(phone);
        final pass = repo.passwordFor(phone);
        return CardBox(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.key_rounded, size: 18, color: Pal.green),
                  const SizedBox(width: 8),
                  Text('بيانات الدخول', style: Txt.h3),
                ],
              ),
              const SizedBox(height: 8),
              if (!hasLogin) ...[
                Text('لسه مفيش دخول. بيتفعّل تلقائياً أول ما يتم تأكيد حجزها.',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: Pal.muted)),
                const SizedBox(height: 10),
                GhostButton(
                  label: 'تعيين بيانات دخول',
                  icon: Icons.edit_outlined,
                  height: 42,
                  onTap: () => _edit(context),
                ),
              ] else ...[
                Text('اسم المستخدم: $user', style: Txt.small),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        pass == null
                            ? 'كلمة المرور: غير معروفة - عيّن واحدة جديدة'
                            : 'كلمة المرور: ${_shown ? pass : '••••••'}',
                        style: isDefault
                            ? const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: Pal.amber, fontWeight: FontWeight.w700)
                            : Txt.small,
                      ),
                    ),
                    if (pass != null)
                      IconButton(
                        onPressed: () => setState(() => _shown = !_shown),
                        icon: Icon(_shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            size: 20, color: Pal.muted),
                        tooltip: _shown ? 'إخفاء' : 'إظهار',
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                if (isDefault) ...[
                  const SizedBox(height: 2),
                  Text('افتراضية - اطلب منها تغييرها من صفحة «حسابي»',
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: Pal.amber)),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: GhostButton(
                        label: 'إرسال البيانات واتساب',
                        icon: Icons.chat_outlined,
                        height: 42,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => WhatsAppPreviewPage(
                              phone: phone,
                              message: repo.credentialsMessage(phone, repo.clinic),
                              subtitle: 'بيانات الدخول',
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: 'تعديل البيانات',
                        icon: Icons.edit_outlined,
                        height: 42,
                        onTap: () => _edit(context),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _edit(BuildContext context) async {
    final repo = App.repo;
    final user = TextEditingController(text: repo.usernameFor(phone));
    final pass = TextEditingController(text: repo.passwordFor(phone) ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('بيانات الدخول', style: Txt.h3),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FieldLabel('اسم المستخدم'),
              AppInput(controller: user, hint: 'رقم الموبايل'),
              const SizedBox(height: 12),
              const FieldLabel('كلمة المرور'),
              AppInput(controller: pass, hint: '••••'),
              const SizedBox(height: 8),
              Text('كلمة المرور بتتخزن بشكل يخلي العيادة تشوفها وتبعتها للمريضة في أي وقت.',
                  style: Txt.tiny),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: Pal.muted))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ',
                  style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;
    await repo.setPatientLogin(widget.phone,
        username: user.text.trim().isEmpty ? null : user.text.trim(),
        password: pass.text.trim().isEmpty ? null : pass.text.trim());
    if (!context.mounted) return;
    showToast(context, 'تم تحديث بيانات الدخول');
  }
}


class PatientHistoryPage extends StatelessWidget {
  const PatientHistoryPage({super.key, required this.name, required this.phone});

  final String name;
  final String phone;

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final key = normalizePhone(phone);
    final visits = repo.bookings.where((b) => b.patientPhone == key).toList()
      ..sort((a, b) {
        final d = b.day.compareTo(a.day);
        return d != 0 ? d : b.time.compareTo(a.time);
      });
    final done = visits
        .where((b) => b.status == stCompleted || b.status == stAccepted || b.status == stArrived || b.status == stInRoom)
        .toList();
    final total = done.fold<int>(0, (s, b) => s + b.total);
    final noPrice = done.where((b) => b.price == null).length;

    return ScreenFrame(
      title: name,
      subtitle: [
        if (repo.fileNoFor(phone) != null) 'ملف ${arNum(repo.fileNoFor(phone)!)}',
        'كل زيارات المريضة',
        prettyPhone(phone),
      ].join(' - '),
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Her password is the doctor's to see and send, not the desk's.
          if (repo.canSeePatientLogin) _PatientLoginCard(phone: phone, name: name),
          Row(
            children: [
              Expanded(
                child: CardBox(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('عدد الزيارات', style: Txt.tiny),
                      const SizedBox(height: 4),
                      Text(arNum(visits.length),
                          style: const TextStyle(
                              fontFamily: 'Cairo', fontSize: 22, fontWeight: FontWeight.w700, color: Pal.green)),
                    ],
                  ),
                ),
              ),
              // No total in money for the desk: what she needs from this file
              // is who the patient is, when she came and what state it is in.
              if (repo.canSeeMoney) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: CardBox(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('إجمالي الزيارات المسجلة', style: Txt.tiny),
                        const SizedBox(height: 4),
                        Text(noPrice == done.length && done.isNotEmpty ? 'لم تُحدَّد' : '${arNum(total)} ج.م',
                            style: const TextStyle(
                                fontFamily: 'Cairo', fontSize: 22, fontWeight: FontWeight.w700, color: Pal.green)),
                        if (noPrice > 0 && noPrice < done.length)
                          Text('+ ${arNum(noPrice)} بدون سعر', style: Txt.tiny),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (visits.isEmpty)
            const EmptyState(
                icon: Icons.history_rounded, title: 'لا زيارات سابقة', body: 'ستظهر هنا كل زيارة لهذه المريضة')
          else
            for (final b in visits) ...[
              CardBox(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${dayLabel(parseDay(b.day))}${b.time.isEmpty ? '' : ' - ${timeLabel(b.time)}'}',
                              style: Txt.h3),
                          const SizedBox(height: 3),
                          Text('${b.visitTypeName} - رقم الحجز ${b.ref}', style: Txt.tiny),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (repo.canSeeMoney)
                          Text(priceLabel(b.price),
                              style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: b.price == null ? Pal.muted : Pal.green)),
                        if (repo.canSeeMoney) const SizedBox(height: 4),
                        StatusChip(status: b.status, small: true),
                      ],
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


/// Everyone the clinic has seen, one card per phone number.
class DoctorPatientsPage extends StatefulWidget {
  const DoctorPatientsPage({super.key});

  @override
  State<DoctorPatientsPage> createState() => _DoctorPatientsPageState();
}

class _DoctorPatientsPageState extends State<DoctorPatientsPage> {
  final _search = TextEditingController();
  String _q = '';

  /// The patients list and every visit, as a file Excel opens.
  Future<void> _export() async {
    final path = await App.repo.exportVisitsFile();
    if (!mounted) return;
    if (path == null) {
      showToast(context, 'التصدير بيطلع من تطبيق الموبايل');
      return;
    }
    if (path == 'download') {
      showToast(context, 'تم تنزيل الملف - افتحه بإكسل');
      return;
    }
    await Share.shareXFiles([XFile(path)], text: 'قائمة المرضى والزيارات - عيادة د محمد عبدالحافظ');
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: App.repo,
      builder: (context, _) => _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final all = App.repo.patients;
    final q = _q.trim();
    final list = q.isEmpty
        ? all
        : all
            .where((p) => p.name.contains(q) || p.phone.contains(normalizePhone(q)))
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppInput(
                controller: _search,
                hint: 'ابحث بالاسم أو الموبايل',
                icon: Icons.search_rounded,
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            const SizedBox(width: 10),
            GhostButton(label: 'تصدير إكسل', icon: Icons.table_view_rounded, height: 46, onTap: _export),
          ],
        ),
        const SizedBox(height: 14),
        if (list.isEmpty)
          const EmptyState(
              icon: Icons.people_outline_rounded,
              title: 'لا مرضى بعد',
              body: 'كل من يحجز موعداً - من التطبيق أو حجز سريع - يظهر هنا')
        else
          for (final p in list) ...[
            CardBox(
              padding: const EdgeInsets.all(14),
              child: InkWell(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => PatientHistoryPage(name: p.name, phone: p.phone)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: Pal.greenSoft, borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.person_outline_rounded, color: Pal.green, size: 21),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: Txt.h3),
                          const SizedBox(height: 2),
                          Text(
                            p.fileNo == null
                                ? prettyPhone(p.phone)
                                : 'ملف ${arNum(p.fileNo!)} - ${prettyPhone(p.phone)}',
                            style: Txt.tiny,
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${arNum(p.visits)} زيارة', style: Txt.tiny),
                        if (p.upcoming > 0)
                          Text('${arNum(p.upcoming)} قادمة',
                              style: const TextStyle(
                                  fontFamily: 'Cairo', fontSize: 11, color: Pal.green, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_left_rounded, size: 18, color: Pal.muted),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}


/// The doctor's sheet on one visit: change its type, its price, and add any
/// financial additions on top. Nothing here is visible to the patient.
Future<void> showVisitEditSheet(BuildContext context, Booking b) async {
  final repo = App.repo;
  final types = repo.visitTypes.where((t) => t.active).toList();
  var typeId = b.visitTypeId;
  final priceCtrl = TextEditingController(text: b.price?.toString() ?? '');
  final addCtrl = TextEditingController(text: b.additions == 0 ? '' : b.additions.toString());
  final noteCtrl = TextEditingController(text: b.visitNote);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
      child: StatefulBuilder(
        builder: (ctx, setSheet) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('تعديل الزيارة', style: Txt.h3),
            const SizedBox(height: 4),
            Text('${b.patientName} - ${b.ref}', style: Txt.tiny),
            const SizedBox(height: 16),
            const FieldLabel('نوع الزيارة'),
            DropdownButtonFormField<String>(
              value: types.any((t) => t.id == typeId) ? typeId : null,
              items: [
                for (final t in types)
                  DropdownMenuItem(value: t.id, child: Text(t.name, style: const TextStyle(fontFamily: 'Cairo'))),
              ],
              onChanged: (v) => setSheet(() => typeId = v ?? typeId),
              decoration: const InputDecoration(hintText: 'اختر النوع'),
            ),
            const SizedBox(height: 14),
            const FieldLabel('سعر الزيارة'),
            AppInput(controller: priceCtrl, hint: 'اتركه فارغاً إن لم تحدده', keyboard: TextInputType.number),
            const SizedBox(height: 14),
            const FieldLabel('إضافات مالية'),
            AppInput(controller: addCtrl, hint: 'مبلغ إضافي على سعر الزيارة', keyboard: TextInputType.number),
            const SizedBox(height: 14),
            const FieldLabel('ملاحظة الطبيب'),
            AppInput(controller: noteCtrl, hint: 'ملاحظة قصيرة تفضل مع الزيارة في تاريخها', maxLines: 3),
            const SizedBox(height: 18),
            PrimaryButton(
              label: 'حفظ',
              onTap: () async {
                final picked = types.where((t) => t.id == typeId).toList();
                final priceText = priceCtrl.text.trim();
                await repo.updateVisit(
                  b,
                  visitTypeId: picked.isEmpty ? null : picked.first.id,
                  visitTypeName: picked.isEmpty ? null : picked.first.name,
                  durationMin: picked.isEmpty ? null : picked.first.durationMin,
                  setPrice: true,
                  price: priceText.isEmpty ? null : int.tryParse(priceText),
                  additions: int.tryParse(addCtrl.text.trim()) ?? 0,
                );
                if (noteCtrl.text.trim() != b.visitNote) {
                  await repo.setVisitNote(b, noteCtrl.text);
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (!context.mounted) return;
                showToast(context, 'تم تحديث الزيارة');
              },
            ),
          ],
        ),
      ),
    ),
  );
}


/// Add a patient who walked in without a booking into a free slot of the day.
Future<void> showWalkInSheet(BuildContext context, String day) async {
  final repo = App.repo;
  final types = repo.visitTypes.where((t) => t.active).toList();
  if (types.isEmpty) {
    showToast(context, 'أضف أنواع الزيارة أولاً من إدارة العيادة');
    return;
  }
  final nameCtrl = TextEditingController();
  final phoneCtrl = TextEditingController();
  var type = types.first;
  final slots = repo.slotsFor(day, type.durationMin);
  String? slot = slots.isEmpty ? null : slots.first;
  final dayOpen = repo.schedule.isOpenOn(parseDay(day));
  PatientRow? picked;
  String query = '';

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
      child: StatefulBuilder(
        builder: (ctx, setSheet) {
          final free = repo.slotsFor(day, type.durationMin);
          final chosen = free.contains(slot) ? slot : (free.isEmpty ? null : free.first);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('حجز سريع', style: Txt.h3),
              const SizedBox(height: 4),
              Text('مريضة جاءت بدون حجز - تتسجل كواصلة العيادة', style: Txt.tiny),
              if (!dayOpen) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Pal.redSoft, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      const Icon(Icons.event_busy_outlined, size: 18, color: Pal.red),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${dayLabel(parseDay(day))} يوم مغلق - مفيش أوقات متاحة فيه. اختار يوم مفتوح.',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: Pal.red)),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const FieldLabel('الاسم'),
              AppInput(
                controller: nameCtrl,
                hint: 'ابحث باسم مريضة عندك أو اكتب اسم جديد',
                icon: Icons.search_rounded,
                onChanged: (v) => setSheet(() => query = v),
              ),
              if (query.trim().length >= 2 && picked == null)
                Builder(builder: (ctx2) {
                  final q = query.trim();
                  final matches = repo.patients
                      .where((p) => p.name.contains(q) || p.phone.contains(normalizePhone(q)))
                      .take(5)
                      .toList();
                  if (matches.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('مريضة جديدة - هتتسجل بسجلها أول مرة.', style: Txt.tiny),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      children: [
                        for (final m in matches)
                          InkWell(
                            onTap: () => setSheet(() {
                              picked = m;
                              nameCtrl.text = m.name;
                              phoneCtrl.text = m.phone;
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  const Icon(Icons.person_outline_rounded, size: 18, color: Pal.green),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(m.name, style: Txt.body)),
                                  Text('${arNum(m.visits)} زيارة', style: Txt.tiny),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                }),
              if (picked != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.link_rounded, size: 15, color: Pal.green),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'مربوطة بسجل ${picked!.name} - ${arNum(picked!.visits)} زيارة'
                          '${picked!.fileNo == null ? '' : ' - ملف ${arNum(picked!.fileNo!)}'}',
                          style: Txt.tiny,
                        ),
                      ),
                      TextButton(
                        onPressed: () => setSheet(() {
                          picked = null;
                          nameCtrl.clear();
                          phoneCtrl.clear();
                          query = '';
                        }),
                        child: const Text('تغيير', style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              const FieldLabel('الموبايل'),
              if (picked == null)
                AppInput(controller: phoneCtrl, hint: '01xxxxxxxxx', keyboard: TextInputType.phone)
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(prettyPhone(picked!.phone), style: Txt.body),
                ),
              const SizedBox(height: 12),
              const FieldLabel('نوع الزيارة'),
              DropdownButtonFormField<String>(
                value: type.id,
                items: [
                  for (final t in types)
                    DropdownMenuItem(value: t.id, child: Text(t.name, style: const TextStyle(fontFamily: 'Cairo'))),
                ],
                onChanged: (v) => setSheet(() {
                  final match = types.where((t) => t.id == v).toList();
                  if (match.isNotEmpty) type = match.first;
                  slot = null;
                }),
                decoration: const InputDecoration(hintText: 'اختر النوع'),
              ),
              const SizedBox(height: 12),
              const FieldLabel('الوقت'),
              if (free.isEmpty)
                Text('لا يوجد وقت فاضي في هذا اليوم. جرّب يوماً آخر أو أضفها لقائمة الانتظار.',
                    style: Txt.small)
              else
                DropdownButtonFormField<String>(
                  value: chosen,
                  items: [
                    for (final t in free)
                      DropdownMenuItem(value: t, child: Text(timeLabel(t), style: const TextStyle(fontFamily: 'Cairo'))),
                  ],
                  onChanged: (v) => setSheet(() => slot = v),
                  decoration: const InputDecoration(hintText: 'اختر وقتاً'),
                ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'إضافة المريضة',
                enabled: free.isNotEmpty && dayOpen,
                onTap: () async {
                  final name = nameCtrl.text.trim();
                  final phone = phoneCtrl.text.trim();
                  if (name.isEmpty || phone.isEmpty) {
                    showToast(ctx, 'اكتب الاسم والموبايل');
                    return;
                  }
                  final at = chosen;
                  if (at == null) return;
                  final b = await repo.addWalkIn(name: name, phone: phone, type: type, day: day, time: at);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (!context.mounted) return;
                  showToast(context, 'تمت إضافة ${b.patientName} - ${b.ref}');
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}


/// Who changed or cancelled a booking, and when. Read from the log the
/// repository writes on every change, newest first.
class ChangeLogPage extends StatefulWidget {
  const ChangeLogPage({super.key});
  @override
  State<ChangeLogPage> createState() => _ChangeLogPageState();
}

class _ChangeLogPageState extends State<ChangeLogPage> {
  late final Future<List<LogRow>> _future = App.repo.loadChangeLog();

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'سجل التغييرات',
      subtitle: 'آخر التغييرات على المواعيد',
      onBack: () => Navigator.pop(context),
      maxWidth: 720,
      child: FutureBuilder<List<LogRow>>(
        future: _future,
        builder: (context, snap) {
          final rows = snap.data;
          if (rows == null) {
            return const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator(color: Pal.green)),
            );
          }
          if (rows.isEmpty) {
            return const EmptyState(
              icon: Icons.history_rounded,
              title: 'لا تغييرات بعد',
              body: 'أي تأكيد أو إلغاء أو تعديل موعد يظهر هنا باسم من عمله',
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final r in rows) ...[
                CardBox(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(color: Pal.creamDeep, borderRadius: BorderRadius.circular(11)),
                        child: const Icon(Icons.history_rounded, size: 19, color: Pal.green),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(r.patientName, style: Txt.h3)),
                                Text(r.actionLabel, style: Txt.tiny),
                              ],
                            ),
                            if (r.detail.isNotEmpty) Text(r.detail, style: Txt.small),
                            const SizedBox(height: 2),
                            Text('${r.actor} - ${_when(r.at)}', style: Txt.tiny),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          );
        },
      ),
    );
  }

  static String _when(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    return '${arNum(d.day)}/${arNum(d.month)} ${clockOfIso(iso)}';
  }
}

/// The clinic's own numbers: no-show rate, average wait, busiest hours.
class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = App.repo.stats;
    return ScreenFrame(
      title: 'إحصائيات العيادة',
      subtitle: 'محسوبة من مواعيد العيادة نفسها',
      onBack: () => Navigator.pop(context),
      maxWidth: 720,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: 'نسبة الغياب',
                  value: '${arNum(s.noShowRate)}%',
                  note: '${arNum(s.noShows)} من ${arNum(s.pastTotal)} موعد فات',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(
                  label: 'متوسط الانتظار',
                  value: '${arNum(s.avgWaitMin)} د',
                  note: 'من موعدها لحد ما تسجل وصول',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _StatCard(label: 'زيارات مكتملة', value: arNum(s.completed), note: 'من أول تشغيل'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(label: 'متوسط الانتظار', value: '${arNum(s.avgWaitMin)} د', note: 'من الوصول للدخول'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text('أزحم الأوقات', style: Txt.h3),
          const SizedBox(height: 4),
          Text('عدد المواعيد في كل ساعة، الأكثر ازدحاماً الأول', style: Txt.tiny),
          const SizedBox(height: 12),
          if (s.busiest.isEmpty)
            const EmptyState(icon: Icons.insights_rounded, title: 'لا بيانات بعد', body: 'الأرقام تظهر بعد أول مواعيد')
          else
            for (final e in s.busiest) ...[
              CardBox(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Text(timeLabel('${e.key.toString().padLeft(2, '0')}:00'),
                        style: const TextStyle(
                            fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.w700, color: Pal.green)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: e.value / s.busiest.first.value,
                          minHeight: 10,
                          backgroundColor: Pal.creamDeep,
                          valueColor: const AlwaysStoppedAnimation(Pal.green),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('${arNum(e.value)} موعد', style: Txt.tiny),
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

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value, required this.note});
  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) {
    return CardBox(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Txt.tiny),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(
                  fontFamily: 'Cairo', fontSize: 22, fontWeight: FontWeight.w700, color: Pal.green)),
          const SizedBox(height: 2),
          Text(note, style: Txt.tiny),
        ],
      ),
    );
  }
}

/// The doctor moving an appointment to another day and slot, with a
/// confirmation first because it changes her booking.
Future<void> showDoctorRescheduleSheet(BuildContext context, Booking b) async {
  final repo = App.repo;
  var day = b.day;
  String? slot = null;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
      child: StatefulBuilder(
        builder: (ctx, setSheet) {
          final free = repo.slotsFor(day, b.durationMin).where((s) => !(s == b.time && day == b.day)).toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('تأجيل الموعد', style: Txt.h3),
              const SizedBox(height: 4),
              Text('${b.patientName} - ${b.ref} - ${dayLabel(parseDay(b.day))} ${timeLabel(b.time)}', style: Txt.tiny),
              const SizedBox(height: 14),
              DayStrip(selected: day, durationMin: b.durationMin, onPick: (d) => setSheet(() {
                    day = d;
                    slot = null;
                  })),
              const SizedBox(height: 14),
              if (free.isEmpty)
                Text('لا يوجد وقت فاضي في اليوم ده. اختار يوم تاني.', style: Txt.small)
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in free)
                      SlotButton(label: timeLabel(s), selected: slot == s, onTap: () => setSheet(() => slot = s)),
                  ],
                ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'تأجيل الموعد',
                enabled: slot != null,
                onTap: () async {
                  final at = slot;
                  if (at == null) return;
                  final ok = await confirmDialog(
                    context,
                    title: 'تأجيل الموعد',
                    body: 'سيتم نقل ${b.patientName} إلى ${dayLabel(parseDay(day))} الساعة ${timeLabel(at)}، '
                        'والموعد القديم يتحرر برقم حجز جديد.',
                    yes: 'تأجيل',
                    no: 'رجوع',
                  );
                  if (!ok) return;
                  final fresh = await repo.doctorReschedule(b, day, at);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (!context.mounted) return;
                  showToast(context, fresh == null ? 'الموعد كما هو' : 'تم التأجيل - رقم الحجز ${fresh.ref}');
                },
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Test cases to try the queue on, and one button to remove them all.
class DemoDataPage extends StatelessWidget {
  const DemoDataPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'بيانات تجريبية',
      subtitle: 'حالات جاهزة للتجربة - وتمسحها بضغطة',
      onBack: () => Navigator.pop(context),
      maxWidth: 620,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardBox(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('إيه اللي هيتضاف', style: Txt.h3),
                const SizedBox(height: 6),
                Text(
                  'خمس حالات باسم «تجربة - …»:\n'
                  '• واحدة واصلة ومستنية دورها\n'
                  '• واحدة في حجرة الكشف\n'
                  '• واحدة خلصت زيارة\n'
                  '• واحدة جت متأخرة\n'
                  '• حجز بكرة',
                  style: Txt.small,
                ),
                const SizedBox(height: 8),
                Text('بتتضاف على أجندة اليوم، وتقدر تمسحها كلها في أي وقت.', style: Txt.tiny),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: repo.hasDemoData ? 'الحالات التجريبية موجودة بالفعل' : 'ضيف الحالات التجريبية',
            icon: Icons.science_outlined,
            enabled: !repo.hasDemoData,
            onTap: () async {
              await repo.seedDemo();
              if (!context.mounted) return;
              showToast(context, 'تمت الإضافة - افتح أجندة اليوم');
            },
          ),
          const SizedBox(height: 10),
          GhostButton(
            label: 'امسح كل الحالات التجريبية',
            icon: Icons.delete_sweep_outlined,
            color: Pal.red,
            onTap: () async {
              final ok = await confirmDialog(context,
                  title: 'حذف البيانات التجريبية',
                  body: 'هيتم حذف كل حالة اسمها يبدأ بـ «تجربة». الحالات الحقيقية مش هتتأثر.',
                  yes: 'حذف');
              if (!ok) return;
              final n = await repo.clearDemo();
              if (!context.mounted) return;
              showToast(context, n == 0 ? 'لا توجد حالات تجريبية' : 'تم حذف $n حالة تجريبية');
            },
          ),
        ],
      ),
    );
  }
}

/// Who booked and never came: derived from the day passing without an arrival
/// or a completion, so nothing has to be marked by hand.
class NoShowPage extends StatelessWidget {
  const NoShowPage({super.key});

  @override
  Widget build(BuildContext context) {
    final list = App.repo.noShows;
    return ScreenFrame(
      title: 'تقرير الغياب',
      subtitle: 'مواعيد فاتت من غير تسجيل وصول',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (list.isEmpty)
            const EmptyState(
                icon: Icons.done_all_rounded, title: 'لا غياب مسجل', body: 'كل المواعيد الفائتة تم تسجيلها')
          else
            for (final b in list) ...[
              CardBox(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(b.patientName, style: Txt.h3),
                          const SizedBox(height: 2),
                          Text('${dayLabel(parseDay(b.day))} - ${timeLabel(b.time)}', style: Txt.tiny),
                          Text('${b.visitTypeName} - ${b.ref}', style: Txt.tiny),
                        ],
                      ),
                    ),
                    GhostButton(
                      label: 'واتساب',
                      height: 38,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => WhatsAppPreviewPage(
                            phone: b.patientPhone,
                            message: App.repo.reminderMessage(b, App.repo.clinic),
                            booking: b,
                            subtitle: 'تذكير بموعد فات',
                          ),
                        ),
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

/// How many patients one slot takes before the rest go to the waiting list.
class CapacityAdminPage extends StatefulWidget {
  const CapacityAdminPage({super.key});

  @override
  State<CapacityAdminPage> createState() => _CapacityAdminPageState();
}

class _CapacityAdminPageState extends State<CapacityAdminPage> {
  late int _value = App.repo.schedule.slotCapacity;

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'سعة الموعد',
      subtitle: 'عدد المرضى في نفس الوقت',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('لو الحجز بقى أكثر من الرقم ده، الباقي بيروح قائمة انتظار اليوم.',
              style: Txt.small),
          const SizedBox(height: 16),
          for (final n in [1, 2, 3, 4, 5])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: CardBox(
                onTap: () async {
                  final s = App.repo.schedule..slotCapacity = n;
                  await App.repo.saveSchedule(s);
                  if (!context.mounted) return;
                  setState(() => _value = n);
                  showToast(context, 'تم الحفظ');
                },
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Expanded(child: Text(n == 1 ? 'مريضة واحدة في الوقت' : '${arNum(n)} مرضى في نفس الوقت', style: Txt.h3)),
                    if (_value == n) const Icon(Icons.check_circle_rounded, color: Pal.green, size: 22),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The people who can sign in to the clinic side, and what each of them sees.
class StaffAdminPage extends StatefulWidget {
  const StaffAdminPage({super.key});

  @override
  State<StaffAdminPage> createState() => _StaffAdminPageState();
}

class _StaffAdminPageState extends State<StaffAdminPage> {
  Future<void> _add() async {
    final repo = App.repo;
    final name = TextEditingController();
    final user = TextEditingController();
    final pass = TextEditingController();
    var role = 'secretary';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('حساب جديد', style: Txt.h3),
              const SizedBox(height: 14),
              const FieldLabel('الاسم'),
              AppInput(controller: name, hint: 'اسم الشخص'),
              const SizedBox(height: 12),
              const FieldLabel('اسم المستخدم'),
              AppInput(controller: user, hint: 'بالحروف الإنجليزية'),
              const SizedBox(height: 12),
              const FieldLabel('كلمة المرور'),
              AppInput(controller: pass, hint: '••••', obscure: true),
              const SizedBox(height: 12),
              const FieldLabel('الدور'),
              DropdownButtonFormField<String>(
                value: role,
                items: const [
                  DropdownMenuItem(value: 'secretary', child: Text('سكرتيرة - أجندة اليوم فقط', style: TextStyle(fontFamily: 'Cairo'))),
                  DropdownMenuItem(value: 'doctor', child: Text('طبيب - كل الصفحات', style: TextStyle(fontFamily: 'Cairo'))),
                ],
                onChanged: (v) => setSheet(() => role = v ?? role),
                decoration: const InputDecoration(),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'حفظ',
                onTap: () async {
                  final n = name.text.trim();
                  final u = user.text.trim().toLowerCase();
                  final pw = pass.text;
                  if (n.isEmpty || u.isEmpty || pw.isEmpty) {
                    showToast(ctx, 'اكتب الاسم واسم المستخدم وكلمة المرور');
                    return;
                  }
                  if (repo.staff.any((s) => s.username.toLowerCase() == u)) {
                    showToast(ctx, 'اسم المستخدم مستعمل');
                    return;
                  }
                  final list = [
                    ...repo.staff,
                    StaffUser(name: n, username: u, passHash: repo.hashPassword(pw), role: role),
                  ];
                  await repo.saveStaff(list);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (!mounted) return;
                  setState(() {});
                  showToast(context, 'تمت إضافة الحساب');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'حسابات الفريق',
      subtitle: 'الطبيب والسكرتيرة',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('السكرتيرة بتشوف «أجندة اليوم» بس: تسجل وصول المريضة وتتم الزيارة، وتفتح ملفها لتعرف مواعيدها ورقمها، من غير أسعار ولا إجماليات ولا بيانات دخول ولا ملاحظات طبيب.',
              style: Txt.small),
          const SizedBox(height: 14),
          for (final s in repo.staff) ...[
            CardBox(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name, style: Txt.h3),
                        const SizedBox(height: 2),
                        Text('${s.username} - ${s.role == 'doctor' ? 'طبيب' : 'سكرتيرة'}', style: Txt.tiny),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, color: Pal.red, size: 20),
                    onPressed: () async {
                      final ok = await confirmDialog(context,
                          title: 'حذف الحساب', body: 'هيتم منع ${s.name} من الدخول.', yes: 'حذف');
                      if (!ok) return;
                      final list = repo.staff.where((x) => x.username != s.username).toList();
                      await repo.saveStaff(list);
                      if (!mounted) return;
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (repo.staff.isEmpty) ...[
            const EmptyState(
                icon: Icons.group_outlined,
                title: 'لا حسابات بعد',
                body: 'أضف حساب السكرتيرة من هنا، وتدخل باسم المستخدم وكلمة المرور'),
            const SizedBox(height: 12),
          ],
          GhostButton(label: 'إضافة حساب', icon: Icons.person_add_alt_1_outlined, onTap: _add),
        ],
      ),
    );
  }
}

/// The «الحجز مفتوح» switch. It keeps its own value so the thumb moves the
/// instant it is tapped, whatever else is rebuilding around it, and only then
/// tells the repository to save.
class _OpenSwitch extends StatefulWidget {
  const _OpenSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  State<_OpenSwitch> createState() => _OpenSwitchState();
}

class _OpenSwitchState extends State<_OpenSwitch> {
  bool? _local;

  @override
  Widget build(BuildContext context) {
    final value = _local ?? widget.value;
    return Switch(
      value: value,
      activeThumbColor: Pal.green,
      onChanged: (v) {
        setState(() => _local = v);
        widget.onChanged(v);
        Future<void>.delayed(const Duration(milliseconds: 600), () {
          if (mounted) setState(() => _local = null);
        });
      },
    );
  }
}

/// The clinic's own WhatsApp wording. Two messages, one screen: the
/// confirmation he sends when he accepts, and the reminder he sends before the
/// appointment. What is on this screen is what leaves the phone - the same
/// template renders the preview, the test message and the real one.
class WhatsAppTemplatePage extends StatefulWidget {
  const WhatsAppTemplatePage({super.key});

  @override
  State<WhatsAppTemplatePage> createState() => _WhatsAppTemplatePageState();
}

class _WhatsAppTemplatePageState extends State<WhatsAppTemplatePage> {
  late final TextEditingController _confirm = TextEditingController(text: App.repo.waConfirmTemplate);
  late final TextEditingController _reminder = TextEditingController(text: App.repo.waReminderTemplate);
  int _tab = 0;
  bool _busy = false;

  static const List<String> _emojis = [
    '🌸', '🌷', '💐', '🌹', '✨', '💚', '❤️', '✅',
    '📅', '🕐', '⏰', '📍', '🏥', '🩺', '📞', '💬',
  ];

  TextEditingController get _active => _tab == 0 ? _confirm : _reminder;

  @override
  void dispose() {
    _confirm.dispose();
    _reminder.dispose();
    super.dispose();
  }

  void _insert(String token) {
    final c = _active;
    final text = c.text;
    final sel = c.selection;
    final start = sel.start >= 0 && sel.start <= text.length ? sel.start : text.length;
    final end = sel.end >= 0 && sel.end <= text.length ? sel.end : start;
    final next = text.replaceRange(start, end, token);
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    setState(() {});
  }

  /// The preview is the message itself, filled with a sample patient. The login
  /// block is the one part that holds a real patient's password, so in the
  /// preview it is named rather than shown.
  String get _preview {
    final template = _active.text.replaceAll('{بيانات الدخول}', '[بيانات الدخول: اسم المستخدم وكلمة المرور]');
    return App.repo.renderWhatsApp(
      template,
      App.repo.clinic,
      name: 'مريم أحمد',
      day: dayLabel(parseDay(dayKey(DateTime.now().add(const Duration(days: 1))))),
      time: timeLabel('17:30'),
      visitType: 'كشف',
      ref: 'A-101',
      phone: '01000000000',
    );
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await App.repo.saveWaTemplates(_confirm.text, _reminder.text);
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, 'تم حفظ الرسالة');
  }

  Future<void> _sendTest() async {
    final number = normalizePhone(App.repo.clinic.whatsapp);
    if (number.isEmpty) {
      showToast(context, 'اكتب رقم واتساب العيادة الأول من «بيانات العيادة».');
      return;
    }
    await openWhatsApp(number, _preview);
  }

  Widget _tabButton(String label, int index) {
    final on = _tab == index;
    return SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: () => setState(() => _tab = index),
        style: OutlinedButton.styleFrom(
          backgroundColor: on ? Pal.green : Colors.white,
          foregroundColor: on ? Colors.white : Pal.ink,
          side: BorderSide(color: on ? Pal.green : Pal.line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 14.5, fontWeight: FontWeight.w700),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _chip(String label, String insert) {
    return InkWell(
      onTap: () => _insert(insert),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Pal.greenSoft,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label,
            style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, color: Pal.green, fontWeight: FontWeight.w600)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'رسالة الواتس',
      subtitle: 'نص التأكيد ونص التذكير - بكلمات العيادة',
      onBack: () => Navigator.pop(context),
      maxWidth: 900,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _tabButton('رسالة التأكيد', 0)),
              const SizedBox(width: 10),
              Expanded(child: _tabButton('رسالة التذكير', 1)),
            ],
          ),
          const SizedBox(height: 16),
          CardBox(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('النص', style: Txt.h3),
                const SizedBox(height: 8),
                TextField(
                  key: ValueKey('wa-$_tab'),
                  controller: _active,
                  minLines: 9,
                  maxLines: 18,
                  textDirection: TextDirection.rtl,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 14.5, height: 1.7),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Pal.creamDeep,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.all(14),
                  ),
                ),
                const SizedBox(height: 12),
                Text('حقول بتتغير لوحدها - اضغط عليها تتحط مكان المؤشر', style: Txt.tiny),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final token in AppRepo.waTokens) _chip(token, token),
                  ],
                ),
                const SizedBox(height: 14),
                Text('رموز - اضغط تحطها في النص', style: Txt.tiny),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final emoji in _emojis)
                      InkWell(
                        onTap: () => _insert(emoji),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                          decoration: BoxDecoration(
                            color: Pal.creamDeep,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(emoji, style: const TextStyle(fontSize: 17)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'الروابط بتوصل كروابط بتتضغط: رابط مواعيدي بيفتح التطبيق، ورابط الموقع بيفتح الخريطة، '
                  'ورابط الاتصال بيفتح محادثة واتساب مع العيادة. الأرقام المكتوبة عادي بتتحول في واتساب لضغطة اتصال.',
                  style: Txt.tiny,
                ),
                const SizedBox(height: 6),
                Text(
                  'أزرار حقيقية جوه الرسالة (زرار «تأكيد» أو «إلغاء») محتاجة WhatsApp Business API - العيادة مش '
                  'مستخدماه، فمش هنحط زرار شكله زرار ويوصل نص عادي. الرابط هو التفاعل الوحيد اللي بيشتغل فعلاً.',
                  style: Txt.tiny,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          CardBox(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.visibility_outlined, size: 18, color: Pal.green),
                    const SizedBox(width: 8),
                    Text('المعاينة - دي الرسالة اللي هتوصل', style: Txt.h3),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE7F6E9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    _preview.isEmpty ? 'النص فاضي.' : _preview,
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, height: 1.8, color: Pal.ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  label: _busy ? 'جاري الحفظ...' : 'حفظ',
                  icon: Icons.check_rounded,
                  enabled: !_busy,
                  onTap: _save,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GhostButton(
                  label: 'إرسال تجربة',
                  icon: Icons.send_rounded,
                  onTap: _busy ? null : _sendTest,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () {
              setState(() {
                _active.text = _tab == 0 ? AppRepo.defaultWaConfirm : AppRepo.defaultWaReminder;
              });
            },
            child: const Text('رجوع للنص الأصلي',
                style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: Pal.muted)),
          ),
          const SizedBox(height: 6),
          Text(
            '«إرسال تجربة» بيفتح واتساب على رقم العيادة برسالة المعاينة، عشان تقراها على الموبايل قبل ما تتحفظ.',
            style: Txt.tiny,
          ),
        ],
      ),
    );
  }
}
