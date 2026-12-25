import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// «مزامنة العيادة» - the first time on a device he sets the clinic's sync
/// password and this device is enrolled; after that the device carries its own
/// token and he can see the other devices and revoke any of them.
class SyncPage extends StatefulWidget {
  const SyncPage({super.key});

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  final _pass = TextEditingController();
  late final TextEditingController _name = TextEditingController(text: App.repo.syncDeviceName);
  bool _busy = false;
  String? _message;
  bool _ok = false;
  List<Map<String, Object?>> _devices = const [];

  @override
  void initState() {
    super.initState();
    if (App.repo.syncEnabled) _loadDevices();
  }

  @override
  void dispose() {
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadDevices() async {
    try {
      final list = await App.repo.listDevices();
      if (!mounted) return;
      setState(() => _devices = list);
    } catch (_) {
      if (!mounted) return;
      setState(() => _devices = const []);
    }
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final err = await App.repo.connectDevice(password: _pass.text, deviceName: _name.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _ok = false;
        _message = err;
      });
      return;
    }
    final syncErr = await App.repo.syncNow();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = syncErr == null;
      _message = syncErr ?? 'المزامنة متظبطة - $_lastSync';
      _pass.clear();
    });
    await _loadDevices();
  }

  String get _lastSync {
    final at = App.repo.syncDoneAt;
    if (at == null) return 'لسه ما اتعملتش على الجهاز ده';
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    final ms = App.repo.syncDurationMs;
    final took = ms == 0 ? '' : ' - استغرقت ${(ms / 1000).toStringAsFixed(1)} ث';
    return 'آخر مزامنة ${arNum(at.day)}/${arNum(at.month)} الساعة $h:$m$took';
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'مزامنة العيادة',
      subtitle: 'جهاز الطبيب والسكرتيرة على نفس البيانات',
      onBack: () => Navigator.pop(context),
      maxWidth: 680,
      child: AnimatedBuilder(
        // The sync status has its own notifier: a round starting or finishing
        // refreshes this screen only, never the clinic pages behind it.
        animation: Listenable.merge([repo.syncTick, repo]),
        builder: (context, _) {
          final linked = repo.syncEnabled;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardBox(
                color: linked ? Pal.greenSoft : Pal.amberSoft,
                border: false,
                child: Row(
                  children: [
                    Icon(linked ? Icons.verified_user_outlined : Icons.lock_outline_rounded,
                        color: linked ? Pal.green : Pal.amber, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(linked ? 'المزامنة متظبطة' : 'الجهاز ده مش متفعّل', style: Txt.h3),
                          const SizedBox(height: 2),
                          Text(
                            repo.syncError.isNotEmpty ? repo.syncError : (linked ? '${repo.syncDeviceName} - $_lastSync' : 'اكتب كلمة سر المزامنة تحت'),
                            style: Txt.tiny,
                          ),
                        ],
                      ),
                    ),
                    if (repo.syncing)
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Pal.green)),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (!linked) ...[
                CardBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('تفعيل المزامنة على الجهاز ده', style: Txt.h2),
                      const SizedBox(height: 4),
                      Text('كلمة السر دي هي مفتاح العيادة: بيها بتتفعّل الأجهزة، وبتتغير من لوحة الاستضافة لو احتجت.',
                          style: Txt.small),
                      const SizedBox(height: 16),
                      const FieldLabel('كلمة سر المزامنة'),
                      AppInput(controller: _pass, hint: '٦ أحرف على الأقل', obscure: true),
                      const SizedBox(height: 14),
                      const FieldLabel('اسم الجهاز'),
                      AppInput(controller: _name, hint: 'موبايل الطبيب، تابلت الاستقبال…'),
                      if (_message != null) ...[
                        const SizedBox(height: 12),
                        Text(_message!,
                            style: TextStyle(
                                fontFamily: 'Cairo', fontSize: 13, color: _ok ? Pal.green : Pal.red, fontWeight: FontWeight.w700)),
                      ],
                      const SizedBox(height: 18),
                      PrimaryButton(
                        label: _busy ? 'جاري التفعيل...' : 'تفعيل الجهاز',
                        icon: Icons.link_rounded,
                        enabled: !_busy,
                        onTap: _connect,
                      ),
                    ],
                  ),
                ),
              ] else ...[
                CardBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.phone_android_rounded, size: 18, color: Pal.green),
                          const SizedBox(width: 8),
                          Expanded(child: Text(repo.syncDeviceName, style: Txt.h3)),
                          Text('الجهاز ده', style: Txt.tiny),
                        ],
                      ),
                      const SizedBox(height: 12),
                      GhostButton(
                        label: 'مزامنة الآن',
                        icon: Icons.refresh_rounded,
                        onTap: _busy
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                final err = await repo.syncNow();
                                if (!mounted) return;
                                setState(() {
                                  _busy = false;
                                  _ok = err == null;
                                  _message = err ?? 'المزامنة متظبطة - $_lastSync';
                                });
                                await _loadDevices();
                              },
                      ),
                      const SizedBox(height: 8),
                      if (_message != null)
                        Text(_message!,
                            style: TextStyle(
                                fontFamily: 'Cairo', fontSize: 13, color: _ok ? Pal.green : Pal.red, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                CardBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('الأجهزة المتفعّلة', style: Txt.h3),
                      const SizedBox(height: 4),
                      Text('أي جهاز تقدر توقفه من هنا، وبعدها مش هيقدر يزامن تاني.', style: Txt.tiny),
                      const SizedBox(height: 10),
                      if (_devices.isEmpty)
                        Text('جاري التحميل...', style: Txt.small)
                      else
                        for (final d in _devices) ...[
                          Row(
                            children: [
                              Icon(
                                (d['revoked'] == true) ? Icons.block_rounded : Icons.smartphone_rounded,
                                size: 18,
                                color: (d['revoked'] == true) ? Pal.muted : Pal.green,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${d['device_name'] ?? ''}${d['current'] == true ? ' (الجهاز ده)' : ''}', style: Txt.body),
                                    if ((d['last_seen'] ?? '') != '')
                                      Text('آخر ظهور ${_shortTime('${d['last_seen']}')}', style: Txt.tiny),
                                  ],
                                ),
                              ),
                              if (d['current'] != true && d['revoked'] != true)
                                TextButton(
                                  onPressed: () async {
                                    final ok = await confirmDialog(
                                      context,
                                      title: 'إيقاف الجهاز',
                                      body: 'الجهاز «${d['device_name']}» هيتوقف عن المزامنة لحد ما يتفعّل من جديد بكلمة السر.',
                                      yes: 'إيقاف',
                                      no: 'رجوع',
                                    );
                                    if (!ok) return;
                                    final err = await repo.revokeDevice('${d['device_id']}');
                                    if (!mounted) return;
                                    showToast(context, err ?? 'تم إيقاف الجهاز');
                                    await _loadDevices();
                                  },
                                  child: const Text('إيقاف',
                                      style: TextStyle(fontFamily: 'Cairo', color: Pal.red, fontWeight: FontWeight.w700)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                        ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('إزاي بتشتغل', style: Txt.h3),
                    const SizedBox(height: 8),
                    Text(
                      '• الشغل بيتحفظ على الجهاز الأول، فالعيادة شغالة عادي من غير إنترنت.\n'
                      '• أول ما النت يرجع، اللي اتغير بيطلع للسيرفر واللي اتغير على الأجهزة التانية بينزل هنا.\n'
                      '• لو جهازين عدلوا نفس الحاجة، الأحدث هو اللي بيفضل.\n'
                      '• مفيش مفتاح للعيادة جوه التطبيق: كل جهاز ليه توكن خاص، ويتوقف من هنا في أي وقت.',
                      style: Txt.small,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _shortTime(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '${arNum(d.day)}/${arNum(d.month)} $h:$m';
  }
}
