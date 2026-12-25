import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// «وصلت العيادة»: she says she is here, from her own phone, and her place in
/// today's queue appears at once - on her screen and on the reception display.
class ArrivalPage extends StatefulWidget {
  const ArrivalPage({super.key});

  @override
  State<ArrivalPage> createState() => _ArrivalPageState();
}

class _ArrivalPageState extends State<ArrivalPage> {
  final _phone = TextEditingController();
  bool _busy = false;
  String? _error;
  Booking? _done;

  @override
  void initState() {
    super.initState();
    final known = App.repo.activePhone;
    if (known.isNotEmpty) _phone.text = prettyPhone(known);
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _checkIn() async {
    final repo = App.repo;
    setState(() {
      _busy = true;
      _error = null;
    });
    final phone = normalizePhone(_phone.text);
    final today = dayKey(DateTime.now());
    final mine = repo.bookingsForPhone(phone).where((b) => b.day == today).toList();
    Booking? target;
    for (final b in mine) {
      if (b.status == stAccepted || b.status == stWaitlist) {
        target = b;
        break;
      }
      if (b.status == stArrived || b.status == stInRoom) {
        target = b;
      }
    }
    if (phone.length < 10) {
      setState(() {
        _busy = false;
        _error = 'اكتبي رقم الموبايل اللي حجزتي بيه';
      });
      return;
    }
    if (target == null) {
      setState(() {
        _busy = false;
        _error = mine.isEmpty
            ? 'مفيش حجز بالرقم ده النهاردة. لو حابة تحجزي، اضغطي «احجز موعد».'
            : 'حجزك النهاردة مش مؤكد لسه. لو محتاجة مساعدة كلمي العيادة.';
      });
      return;
    }
    if (target.status == stArrived || target.status == stInRoom) {
      setState(() {
        _busy = false;
        _done = target;
      });
      return;
    }
    await repo.markArrived(target);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = target;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final b = _done;
    return ScreenFrame(
      title: 'تسجيل الوصول',
      trailing: const GuestLogoutButton(),
      subtitle: 'قولي لنا وصلتي، ونحدد لك دورك',
      onBack: () => Navigator.pop(context),
      maxWidth: 620,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (b == null)
            CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('انتي في العيادة؟', style: Txt.h2),
                  const SizedBox(height: 4),
                  Text('اكتبي رقم الموبايل اللي حجزتي بيه، وهنحطك في الدور فوراً.', style: Txt.small),
                  const SizedBox(height: 18),
                  const FieldLabel('رقم الموبايل'),
                  AppInput(controller: _phone, hint: '01xxxxxxxxx', keyboard: TextInputType.phone, icon: Icons.phone_outlined),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(fontFamily: 'Cairo', color: Pal.red, fontSize: 13.5)),
                  ],
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: _busy ? '...' : 'أنا وصلت',
                    icon: Icons.check_circle_outline_rounded,
                    enabled: !_busy,
                    onTap: _checkIn,
                  ),
                ],
              ),
            )
          else
            CardBox(
              color: Pal.green,
              border: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, color: Colors.white, size: 26),
                      const SizedBox(width: 10),
                      Text('تم تسجيل وصولك', style: TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('${b.patientName} - ${b.visitTypeName}',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 15, color: Colors.white.withValues(alpha: 0.9))),
                  const SizedBox(height: 4),
                  Text('رقم الحجز ${b.ref}',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 14, color: Colors.white.withValues(alpha: 0.85))),
                  const SizedBox(height: 12),
                  QueuePosition(booking: b, color: Colors.white, large: true),
                  const SizedBox(height: 14),
                  Text('دورك بيتحدث على شاشة الاستقبال، وتقدري تتابعيه من صفحة «مواعيدي».',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: Colors.white.withValues(alpha: 0.85))),
                ],
              ),
            ),
          const SizedBox(height: 16),
          if (b != null)
            GhostButton(
              label: 'مواعيدي',
              icon: Icons.event_note_outlined,
              onTap: () {
                Navigator.pop(context);
                App.tab.value = 1;
              },
            ),
          const SizedBox(height: 12),
          Text('شاشة الاستقبال في العيادة بتعرض الدور الحالي واللي بعده، فمش محتاجة تسألي.',
              style: Txt.tiny, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
