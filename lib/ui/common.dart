import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;

import '../app.dart';
import '../models.dart';
import '../theme.dart';

class CardBox extends StatelessWidget {
  const CardBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color = Pal.card,
    this.border = true,
    this.radius = 20,
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final bool border;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: border ? Border.all(color: Pal.line) : null,
        boxShadow: const [
          BoxShadow(color: Color(0x0A17211C), blurRadius: 18, offset: Offset(0, 6)),
        ],
      ),
      child: child,
    );
    if (onTap == null) return box;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      child: box,
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.enabled = true,
    this.height = 54,
    this.color = Pal.green,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool enabled;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final active = enabled && onTap != null;
    return SizedBox(
      width: double.infinity,
      height: height,
      child: ElevatedButton(
        onPressed: active ? onTap : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          disabledBackgroundColor: Pal.line,
          foregroundColor: Colors.white,
          disabledForegroundColor: Pal.muted,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontFamily: 'Tajawal', fontSize: 17, fontWeight: FontWeight.w700),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
            Text(label),
          ],
        ),
      ),
    );
  }
}

class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.color = Pal.green,
    this.height = 48,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.35)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: const TextStyle(fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w500),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 6)],
            Text(label),
          ],
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, this.small = false});

  final String status;
  final bool small;

  @override
  Widget build(BuildContext context) {
    late String label;
    late Color fg;
    late Color bg;
    switch (status) {
      case stAccepted:
        label = 'مؤكد';
        fg = Pal.green;
        bg = Pal.greenSoft;
        break;
      case stPending:
        label = 'قيد الانتظار';
        fg = Pal.amber;
        bg = Pal.amberSoft;
        break;
      case stDeclined:
        label = 'مرفوض';
        fg = Pal.red;
        bg = Pal.redSoft;
        break;
      case stCancelled:
        label = 'ملغى';
        fg = Pal.red;
        bg = Pal.redSoft;
        break;
      case stReschedule:
        label = 'طلب تعديل';
        fg = Pal.amber;
        bg = Pal.amberSoft;
        break;
      case stInRoom:
        label = 'في حجرة الكشف';
        fg = Pal.green;
        bg = Pal.greenSoft;
        break;
      case stArrived:
        label = 'وصلت العيادة';
        fg = Pal.green;
        bg = Pal.greenSoft;
        break;
      case stCompleted:
        label = 'تمت الزيارة';
        fg = Pal.muted;
        bg = Pal.creamDeep;
        break;
      case stWaitlist:
        label = 'قائمة انتظار';
        fg = Pal.amber;
        bg = Pal.amberSoft;
        break;
      default:
        label = status;
        fg = Pal.muted;
        bg = Pal.creamDeep;
    }
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 8 : 11, vertical: small ? 3 : 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontFamily: 'Tajawal', fontSize: small ? 11.5 : 12.5, color: fg, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.trailing, this.onBack});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onBack != null) ...[
          _CircleIcon(icon: Icons.arrow_forward_rounded, onTap: onBack!),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Txt.h2),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: Txt.small),
              ],
            ],
          ),
        ),
        if (trailing != null)
          trailing!
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image.asset('assets/icon/logo_mark.png', width: 32, height: 32, fit: BoxFit.cover),
          ),
      ],
    );
  }
}

class _CircleIcon extends StatelessWidget {
  const _CircleIcon({required this.icon, required this.onTap, this.badge = 0});
  final IconData icon;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(30),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: Pal.line),
            ),
            child: Icon(icon, size: 20, color: Pal.ink),
          ),
          if (badge > 0)
            Positioned(
              top: -2,
              left: -2,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(color: Pal.red, shape: BoxShape.circle),
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                child: Text(
                  arNum(badge),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class BellButton extends StatelessWidget {
  const BellButton({super.key, required this.badge, required this.onTap});
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _CircleIcon(icon: Icons.notifications_none_rounded, onTap: onTap, badge: badge);
}

/// The live «باقي على حضورك» line on a patient's upcoming visit. It ticks on
/// its own, turns red once the hour has passed, and disappears when she is
/// marked as arrived.
class ArrivalCountdown extends StatefulWidget {
  const ArrivalCountdown({super.key, required this.booking, this.color, this.large = false});

  final Booking booking;
  final Color? color;
  final bool large;

  @override
  State<ArrivalCountdown> createState() => _ArrivalCountdownState();
}

class _ArrivalCountdownState extends State<ArrivalCountdown> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// The newest copy of her booking, so a change made elsewhere on the phone
  /// shows up on the next tick without the whole page rebuilding.
  Booking get _b {
    for (final x in App.repo.bookings) {
      if (x.id == widget.booking.id) return x;
    }
    return widget.booking;
  }

  @override
  Widget build(BuildContext context) {
    final text = arrivalCountdown(_b);
    if (text == null) return const SizedBox.shrink();
    final late = (minutesUntilAppointment(_b) ?? 0) < 0;
    final color = widget.color ?? (late ? Pal.red : Pal.green);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(late ? Icons.alarm_off_rounded : Icons.timer_outlined, size: widget.large ? 17 : 14, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: widget.large ? 13.5 : 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Her place in the queue once she is in the clinic: «أمامك ٣ حالات», or
/// «دورك الآن». Nothing shows before she arrives.
class QueuePosition extends StatefulWidget {
  const QueuePosition({super.key, required this.booking, this.color, this.large = false});

  final Booking booking;
  final Color? color;
  final bool large;

  @override
  State<QueuePosition> createState() => _QueuePositionState();
}

class _QueuePositionState extends State<QueuePosition> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// The newest copy of her booking, so her place follows the queue as it
  /// moves, without her refreshing anything.
  Booking get _b {
    for (final x in App.repo.bookings) {
      if (x.id == widget.booking.id) return x;
    }
    return widget.booking;
  }

  @override
  Widget build(BuildContext context) {
    final line = App.repo.queueLine(_b);
    if (line == null) return const SizedBox.shrink();
    final color = widget.color ?? Pal.green;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(Icons.groups_2_outlined, size: widget.large ? 17 : 14, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              line,
              style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: widget.large ? 13.5 : 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 14, fontWeight: FontWeight.w500, color: Pal.ink)),
      );
}

class AppInput extends StatelessWidget {
  const AppInput({
    super.key,
    required this.controller,
    this.hint,
    this.keyboard,
    this.obscure = false,
    this.maxLines = 1,
    this.icon,
    this.textInputAction,
    this.onChanged,
  });

  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboard;
  final bool obscure;
  final int maxLines;
  final IconData? icon;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      obscureText: obscure,
      maxLines: obscure ? 1 : maxLines,
      textInputAction: textInputAction,
      onChanged: onChanged,
      style: const TextStyle(fontFamily: 'Tajawal', fontSize: 15.5, color: Pal.ink),
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: icon == null ? null : Icon(icon, size: 20, color: Pal.muted),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.body});
  final IconData icon;
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    return CardBox(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: const BoxDecoration(color: Pal.creamDeep, shape: BoxShape.circle),
            child: Icon(icon, color: Pal.muted, size: 28),
          ),
          const SizedBox(height: 14),
          Text(title, style: Txt.h3, textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(body!, style: Txt.small, textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}

class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.value, this.onTap, this.size = 26});
  final int value;
  final ValueChanged<int>? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final filled = i < value;
        final star = Icon(
          filled ? Icons.star_rounded : Icons.star_border_rounded,
          size: size,
          color: filled ? Pal.amber : Pal.line,
        );
        if (onTap == null) return star;
        return InkWell(onTap: () => onTap!(i + 1), child: Padding(padding: const EdgeInsets.all(2), child: star));
      }),
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow({super.key, required this.icon, required this.value, this.label, this.onTap});
  final IconData icon;
  final String value;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Pal.green),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (label != null) Text(label!, style: Txt.tiny),
              Text(value, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, height: 1.55, color: Pal.ink)),
            ],
          ),
        ),
        if (onTap != null) const Icon(Icons.chevron_left_rounded, size: 18, color: Pal.muted),
      ],
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: row));
  }
}

class NavItem {
  const NavItem({required this.icon, required this.label});
  final IconData icon;
  final String label;
}

/// Responsive shell: bottom tabs on the phone, right-hand sidebar on a wide
/// screen (1440px web sheet).
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    required this.child,
    required this.title,
    this.actions = const [],
    this.sidebarFooter,
    this.brand = 'عيادة د محمد عبدالحافظ',
    this.brandSub = 'حجز المواعيد',
    this.maxWidth = 1120,
  });

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final Widget child;
  final String title;
  final List<Widget> actions;
  final Widget? sidebarFooter;
  final String brand;
  final String brandSub;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 980;
      if (wide) {
        return Scaffold(
          backgroundColor: Pal.cream,
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Sidebar(
                items: items,
                index: index,
                onTap: onTap,
                brand: brand,
                brandSub: brandSub,
                footer: sidebarFooter,
              ),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(32, 22, 32, 18),
                      decoration: const BoxDecoration(
                        color: Pal.cream,
                        border: Border(bottom: BorderSide(color: Pal.line)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(title, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 20, fontWeight: FontWeight.w700, color: Pal.ink)),
                          ),
                          ...actions,
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(32, 26, 32, 40),
                        child: Center(
                          child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }
      return Scaffold(
        backgroundColor: Pal.cream,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(title, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 19, fontWeight: FontWeight.w700, color: Pal.ink)),
                    ),
                    ...actions,
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  child: child,
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Pal.line)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 64,
              child: Row(
                children: List.generate(items.length, (i) {
                  final active = i == index;
                  return Expanded(
                    child: InkWell(
                      onTap: () => onTap(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(items[i].icon, size: 23, color: active ? Pal.green : Pal.muted),
                          const SizedBox(height: 3),
                          Text(
                            items[i].label,
                            style: TextStyle(
                              fontFamily: 'Tajawal',
                              fontSize: 11.5,
                              fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                              color: active ? Pal.green : Pal.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.items,
    required this.index,
    required this.onTap,
    required this.brand,
    required this.brandSub,
    this.footer,
  });

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final String brand;
  final String brandSub;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 268,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(left: BorderSide(color: Pal.line)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(color: Pal.green, borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.medical_services_outlined, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(brand, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 14.5, fontWeight: FontWeight.w700, color: Pal.ink)),
                        Text(brandSub, style: Txt.tiny),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            const SizedBox(height: 10),
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                child: InkWell(
                  onTap: () => onTap(i),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                      color: i == index ? Pal.greenSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(items[i].icon, size: 20, color: i == index ? Pal.green : Pal.muted),
                        const SizedBox(width: 12),
                        Text(
                          items[i].label,
                          style: TextStyle(
                            fontFamily: 'Tajawal',
                            fontSize: 15,
                            fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                            color: i == index ? Pal.green : Pal.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const Spacer(),
            if (footer != null) Padding(padding: const EdgeInsets.all(14), child: footer!),
          ],
        ),
      ),
    );
  }
}

void showToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message, style: const TextStyle(fontFamily: 'Tajawal')), duration: const Duration(seconds: 3)),
  );
}

Future<bool> confirmDialog(BuildContext context, {required String title, required String body, String yes = 'تأكيد', String no = 'إلغاء'}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title, style: Txt.h3),
      content: Text(body, style: Txt.body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no, style: const TextStyle(fontFamily: 'Tajawal', color: Pal.muted))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes, style: const TextStyle(fontFamily: 'Tajawal', color: Pal.green, fontWeight: FontWeight.w700))),
      ],
    ),
  );
  return res ?? false;
}

/// A pushed page: cream background, one centred column, header with back.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.onBack,
    this.trailing,
    this.maxWidth = 980,
    this.padded = true,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onBack;
  final Widget? trailing;
  final double maxWidth;
  final bool padded;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Pal.cream,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                  child: PageHeader(title: title, subtitle: subtitle, onBack: onBack, trailing: trailing),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(padded ? 18 : 0, 4, padded ? 18 : 0, 30),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// Leaving the session: on the phone the app closes, in the browser it goes
/// back to the signed-out patient home. Never lands on another screen.
Future<void> leaveApp(BuildContext context) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await SystemNavigator.pop();
    return;
  }
  App.tab.value = 0;
  Navigator.of(context).popUntil((r) => r.isFirst);
}
