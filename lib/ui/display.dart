import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChrome, DeviceOrientation;

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// The screen that sits on the reception tablet: big enough to read across the
/// room. It shows whose turn it is, who is next, and the queue behind them -
/// nothing else, and no buttons to press by accident.
class ReceptionDisplayPage extends StatefulWidget {
  const ReceptionDisplayPage({super.key});

  @override
  State<ReceptionDisplayPage> createState() => _ReceptionDisplayPageState();
}

class _ReceptionDisplayPageState extends State<ReceptionDisplayPage> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // The tablet stays awake-ish and upright: this screen is read from a
    // distance, so it must not dim in the middle of a queue.
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return Scaffold(
      backgroundColor: Pal.green,
      body: AnimatedBuilder(
        animation: repo,
        builder: (context, _) {
          final today = dayKey(DateTime.now());
          final inClinic = repo
              .bookingsOn(today)
              .where((b) => b.status == stArrived || b.status == stInRoom)
              .toList();
          final now = inClinic.where((b) => b.status == stInRoom).toList();
          final current = now.isEmpty ? (inClinic.isEmpty ? null : inClinic.first) : now.first;
          final rest = inClinic.where((b) => b.id != current?.id).toList();
          final next = rest.isEmpty ? null : rest.first;
          final behind = rest.length > 1 ? rest.sublist(1) : <Booking>[];
          final clock = DateTime.now();

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 18, 28, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(repo.clinic.name,
                          style: const TextStyle(
                              fontFamily: 'Cairo', fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white)),
                      const Spacer(),
                      Text(timeLabel('${clock.hour.toString().padLeft(2, '0')}:${clock.minute.toString().padLeft(2, '0')}'),
                          style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: Colors.white.withValues(alpha: 0.9))),
                      const SizedBox(width: 14),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.close_rounded, color: Colors.white.withValues(alpha: 0.8), size: 26),
                        tooltip: 'خروج من الشاشة',
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final wide = c.maxWidth >= 760;
                        final nowCard = _NowCard(booking: current, position: current == null ? null : _pos(inClinic, current));
                        final nextCard = _NextCard(booking: next, position: next == null ? null : _pos(inClinic, next));
                        return wide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(flex: 3, child: nowCard),
                                  const SizedBox(width: 18),
                                  Expanded(flex: 2, child: nextCard),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(flex: 3, child: nowCard),
                                  const SizedBox(height: 14),
                                  Expanded(flex: 2, child: nextCard),
                                ],
                              );
                      },
                    ),
                  ),
                  if (behind.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 92,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: behind.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (_, i) {
                          final b = behind[i];
                          return Container(
                            width: 150,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('رقم ${arNum(_pos(inClinic, b) ?? 0)}',
                                    style: const TextStyle(
                                        fontFamily: 'Cairo', fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
                                const SizedBox(height: 2),
                                Text(b.patientName.split(' ').first,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontFamily: 'Cairo', fontSize: 13, color: Colors.white.withValues(alpha: 0.85))),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Her number in today's queue: whoever is in the room is 1, then the order
  /// the doctor's list shows.
  int? _pos(List<Booking> list, Booking b) {
    final i = list.indexWhere((x) => x.id == b.id);
    return i < 0 ? null : i + 1;
  }
}

class _NowCard extends StatelessWidget {
  const _NowCard({required this.booking, required this.position});
  final Booking? booking;
  final int? position;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('الدور الحالي', style: TextStyle(fontFamily: 'Cairo', fontSize: 18, color: Pal.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (b == null)
            const Expanded(
              child: Center(
                child: Text('مفيش حد في العيادة دلوقتي',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 26, color: Pal.muted)),
              ),
            )
          else ...[
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${arNum(position ?? 1)}',
                      style: const TextStyle(
                          fontFamily: 'Cairo', fontSize: 190, fontWeight: FontWeight.w700, color: Pal.green, height: 1)),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(b.patientName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 30, fontWeight: FontWeight.w700, color: Pal.ink)),
            const SizedBox(height: 2),
            Text(b.status == stInRoom ? 'داخل حجرة الكشف' : 'دورها الآن - تتوجه للحجرة',
                style: TextStyle(fontFamily: 'Cairo', fontSize: 17, color: Pal.green, fontWeight: FontWeight.w700)),
          ],
        ],
      ),
    );
  }
}

class _NextCard extends StatelessWidget {
  const _NextCard({required this.booking, required this.position});
  final Booking? booking;
  final int? position;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(26)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('التالي', style: TextStyle(fontFamily: 'Cairo', fontSize: 18, color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (b == null)
            Expanded(
              child: Center(
                child: Text('مفيش حالات منتظرة',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 20, color: Colors.white.withValues(alpha: 0.75))),
              ),
            )
          else ...[
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${arNum(position ?? 2)}',
                      style: const TextStyle(
                          fontFamily: 'Cairo', fontSize: 120, fontWeight: FontWeight.w700, color: Colors.white, height: 1)),
                ),
              ),
            ),
            Text(b.patientName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 2),
            Text('استعدي - جاي دورك', style: TextStyle(fontFamily: 'Cairo', fontSize: 15, color: Colors.white.withValues(alpha: 0.85))),
          ],
        ],
      ),
    );
  }
}
