import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// Backup settings, like WhatsApp's: he picks the frequency and the time, and
/// a copy of the database leaves the phone through the share sheet.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late String _freq = App.repo.backupFreq;
  late String _time = App.repo.backupTime;
  bool _busy = false;

  String get _freqLabel => switch (_freq) {
        'daily' => 'كل يوم',
        'weekly' => 'كل أسبوع',
        'monthly' => 'كل شهر',
        _ => 'متوقف',
      };

  Future<void> _pickTime() async {
    final parts = _time.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 21,
        minute: int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0,
      ),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    final value =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await App.repo.saveBackup(_freq, value);
    if (!mounted) return;
    setState(() => _time = value);
  }

  Future<void> _now() async {
    setState(() => _busy = true);
    try {
      final path = await App.repo.backupFile();
      if (!mounted) return;
      if (path == null) {
        showToast(context, 'النسخة الاحتياطية بتتصدّر من تطبيق الموبايل');
        return;
      }
      await Share.shareXFiles([XFile(path)], text: 'نسخة احتياطية - عيادة د محمد عبدالحافظ');
    } catch (e) {
      if (!mounted) return;
      showToast(context, 'تعذر تجهيز النسخة. جرّب تاني.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'النسخ الاحتياطي',
      subtitle: 'نسخة من بيانات العيادة بره التطبيق',
      onBack: () => Navigator.pop(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'النسخة اللي بتتصدّر هي اللي بتحميك لو الموبايل ضاع أو التطبيق اتشال. '
            'النسخة اللي جوه التطبيق لوحده مش كفاية.',
            style: Txt.small,
          ),
          const SizedBox(height: 16),
          CardBox(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('موعد النسخة', style: Txt.h3),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: _freq,
                  items: const [
                    DropdownMenuItem(value: 'off', child: Text('متوقف', style: TextStyle(fontFamily: 'Tajawal'))),
                    DropdownMenuItem(value: 'daily', child: Text('كل يوم', style: TextStyle(fontFamily: 'Tajawal'))),
                    DropdownMenuItem(value: 'weekly', child: Text('كل أسبوع', style: TextStyle(fontFamily: 'Tajawal'))),
                    DropdownMenuItem(value: 'monthly', child: Text('كل شهر', style: TextStyle(fontFamily: 'Tajawal'))),
                  ],
                  onChanged: (v) async {
                    final freq = v ?? _freq;
                    await App.repo.saveBackup(freq, _time);
                    if (!mounted) return;
                    setState(() => _freq = freq);
                  },
                  decoration: const InputDecoration(),
                ),
                if (_freq != 'off') ...[
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: _pickTime,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.schedule_outlined, size: 18, color: Pal.muted),
                          const SizedBox(width: 8),
                          Text('الوقت: ${timeLabel(_time)}', style: Txt.body),
                          const Spacer(),
                          const Icon(Icons.chevron_left_rounded, size: 18, color: Pal.muted),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'في الميعاد ده هيجيلك تنبيه، وتضغط عليه ضغطة واحدة وتختار درايف أو واتساب. '
                    'أندرويد مش بيسمح للتطبيق يبعت الملف لوحده في الخلفية.',
                    style: Txt.tiny,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: _busy ? 'جاري التجهيز...' : 'نسخة الآن',
            icon: Icons.backup_outlined,
            enabled: !_busy,
            onTap: _now,
          ),
          const SizedBox(height: 10),
          Text('النسخة بتطلع ملف واحد فيه كل بيانات العيادة: المواعيد، المرضى، الأسعار والإعدادات.',
              style: Txt.tiny),
        ],
      ),
    );
  }
}
