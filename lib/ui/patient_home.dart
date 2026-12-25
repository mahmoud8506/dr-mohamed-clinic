import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'arrival.dart';
import 'common.dart';

class PatientHomePage extends StatelessWidget {
  const PatientHomePage({
    super.key,
    required this.onBook,
    required this.onVisits,
    required this.onClinic,
    required this.onNotifications,
  });

  final VoidCallback onBook;
  final VoidCallback onVisits;
  final VoidCallback onClinic;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final c = repo.clinic;
    final phone = repo.activePhone;
    final upcoming = phone.isEmpty
        ? <Booking>[]
        : repo.upcomingFor(phone).where((b) => b.status != stWaitlist).toList();
    final next = upcoming.isEmpty ? null : upcoming.first;
    final paused = repo.schedule.paused;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(repo.patient == null ? 'أهلاً بك' : 'أهلاً ${repo.patient!.name.split(' ').first}', style: Txt.h1),
            const SizedBox(height: 4),
            Text('احجز موعدك في العيادة في خطوتين', style: Txt.small),
          ],
        ),
        const SizedBox(height: 18),
        CardBox(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(color: Pal.greenSoft, borderRadius: BorderRadius.circular(16)),
                    child: const Icon(Icons.medical_services_outlined, color: Pal.green, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.doctor, style: Txt.h3),
                        const SizedBox(height: 3),
                        Text(c.title1, style: Txt.small),
                        Text(c.title2, style: Txt.small),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(height: 1, color: Pal.line),
              const SizedBox(height: 16),
              KeyValueRow(icon: Icons.access_time_rounded, value: c.hoursText, label: 'مواعيد العمل'),
              const SizedBox(height: 10),
              KeyValueRow(
                icon: Icons.place_outlined,
                value: c.address,
                label: 'العنوان',
                onTap: c.mapUrl.trim().isEmpty
                    ? null
                    : () => launchUrl(Uri.parse(c.mapUrl), mode: LaunchMode.externalApplication),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: paused ? 'الحجز متوقف حالياً' : 'احجز موعد',
                icon: Icons.calendar_month_outlined,
                enabled: !paused,
                onTap: onBook,
              ),
              if (paused) ...[
                const SizedBox(height: 10),
                Text('العيادة لا تستقبل حجوزات جديدة الآن. برجاء المحاولة لاحقاً أو التواصل هاتفياً.', style: Txt.small),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (next != null) ...[
          CardBox(
            color: Pal.green,
            border: false,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('زيارتك القادمة', style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: Colors.white.withValues(alpha: 0.8))),
                const SizedBox(height: 8),
                Text(
                  '${dayLabel(next.when)} - ${next.time.isEmpty ? 'قائمة انتظار' : timeLabel(next.time)}',
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                const SizedBox(height: 6),
                Text('${next.visitTypeName} - رقم الحجز ${next.ref}',
                    style: TextStyle(fontFamily: 'Cairo', fontSize: 14, color: Colors.white.withValues(alpha: 0.9))),
                ArrivalCountdown(booking: next, color: Colors.white, large: true),
                QueuePosition(booking: next, color: Colors.white, large: true),
                const SizedBox(height: 14),
                Row(
                  children: [
                    StatusChip(status: next.status),
                    const Spacer(),
                    TextButton(
                      onPressed: onVisits,
                      child: const Text('التفاصيل', style: TextStyle(fontFamily: 'Cairo', color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        LayoutBuilder(builder: (context, cc) {
          final wide = cc.maxWidth >= 700;
          final cards = [
            _QuickCard(icon: Icons.event_note_outlined, title: 'مواعيدي', body: 'كل حجوزاتك وحالتها', onTap: onVisits),
            _QuickCard(
                icon: Icons.how_to_reg_outlined,
                title: 'وصلت العيادة',
                body: 'سجلي وصولك وشوفي دورك',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ArrivalPage()))),
            if (c.phone1.trim().isNotEmpty)
              _QuickCard(
                  icon: Icons.call_outlined,
                  title: 'اتصل بالعيادة',
                  body: '${c.phone1} - ${c.phone2}',
                  onTap: () => launchUrl(Uri.parse('tel:${prettyPhone(c.phone1)}'))),
            _QuickCard(icon: Icons.location_on_outlined, title: 'العيادة', body: 'العنوان والمواعيد والخريطة', onTap: onClinic),
          ];
          if (wide) {
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: cards[i]),
                  ],
                ],
              ),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final card in cards) ...[card, const SizedBox(height: 10)],
            ],
          );
        }),
      ],
    );
  }
}

class _QuickCard extends StatelessWidget {
  const _QuickCard({required this.icon, required this.title, required this.body, required this.onTap});
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return CardBox(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: Pal.creamDeep, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 20, color: Pal.green),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(body, style: Txt.tiny, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_left_rounded, size: 18, color: Pal.muted),
        ],
      ),
    );
  }
}
