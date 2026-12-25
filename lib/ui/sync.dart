import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// «مزامنة» - the doctor pastes the address of the clinic's shared database
/// and its key once, on each device. The key is stored on the device only; it
/// is never written into the app itself.
class SyncPage extends StatefulWidget {
  const SyncPage({super.key});

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> {
  late final TextEditingController _url = TextEditingController(text: App.repo.syncUrl);
  late final TextEditingController _key = TextEditingController(text: App.repo.syncKey);
  bool _busy = false;
  String? _message;
  bool _ok = false;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final repo = App.repo;
    setState(() {
      _busy = true;
      _message = null;
    });
    await repo.saveSync(url: _url.text, key: _key.text);
    final err = await repo.syncNow();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = err == null;
      _message = err ?? 'تمت المزامنة';
    });
  }

  String get _lastSync {
    final at = App.repo.syncDoneAt;
    if (at == null) return 'لسه ما اتعملتش على الجهاز ده';
    final d = at;
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return 'آخر مزامنة ${arNum(d.day)}/${arNum(d.month)} الساعة $h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    return ScreenFrame(
      title: 'مزامنة العيادة',
      subtitle: 'جهاز الطبيب والسكرتيرة والويب على نفس البيانات',
      onBack: () => Navigator.pop(context),
      maxWidth: 680,
      child: AnimatedBuilder(
        animation: repo,
        builder: (context, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardBox(
                color: repo.syncEnabled ? Pal.greenSoft : Pal.amberSoft,
                border: false,
                child: Row(
                  children: [
                    Icon(repo.syncEnabled ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                        color: repo.syncEnabled ? Pal.green : Pal.amber, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(repo.syncEnabled ? 'المزامنة متظبطة' : 'المزامنة مش متظبطة',
                              style: Txt.h3),
                          const SizedBox(height: 2),
                          Text(
                            repo.syncError.isNotEmpty ? repo.syncError : _lastSync,
                            style: Txt.tiny,
                          ),
                        ],
                      ),
                    ),
                    if (repo.syncing)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Pal.green),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const FieldLabel('عنوان المزامنة'),
                    AppInput(controller: _url, hint: 'https://…/api/sync'),
                    const SizedBox(height: 14),
                    const FieldLabel('مفتاح المزامنة'),
                    AppInput(controller: _key, hint: '••••••', obscure: true),
                    const SizedBox(height: 8),
                    Text(
                      'المفتاح بيتخزن على الجهاز بس. لو ضاع، يتعمل واحد جديد من لوحة الاستضافة ويتحط هنا في كل الأجهزة.',
                      style: Txt.tiny,
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _message!,
                        style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 13,
                            color: _ok ? Pal.green : Pal.red,
                            fontWeight: FontWeight.w700),
                      ),
                    ],
                    const SizedBox(height: 18),
                    PrimaryButton(
                      label: _busy ? 'جاري الاتصال...' : 'حفظ واختبار الاتصال',
                      icon: Icons.sync_rounded,
                      enabled: !_busy,
                      onTap: _save,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              GhostButton(
                label: 'مزامنة الآن',
                icon: Icons.refresh_rounded,
                onTap: _busy || !repo.syncEnabled
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        final err = await repo.syncNow();
                        if (!mounted) return;
                        setState(() {
                          _busy = false;
                          _ok = err == null;
                          _message = err ?? 'تمت المزامنة';
                        });
                      },
              ),
              const SizedBox(height: 18),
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
                      '• كلمات المرور والجلسات مش بتتنقل بين الأجهزة؛ كل جهاز بيدخل بحسابه.',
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
}
