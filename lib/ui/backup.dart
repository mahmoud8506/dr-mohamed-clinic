import 'dart:convert';

import 'package:file_selector/file_selector.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await App.repo.runDailyBackupIfDue();
      await App.repo.loadBackups();
    });
  }

  /// Puts one of the app's own copies back. The confirmation says exactly what
  /// is on the phone now, because a restore replaces it.
  Future<void> _restoreFromList(BackupRow row) async {
    final repo = App.repo;
    final ok = await confirmDialog(
      context,
      title: 'استعادة نسخة',
      body: 'هيتم استبدال كل بيانات العيادة على الجهاز ده بنسخة ${_when(row.at)}.\n\n'
          'اللي على الجهاز دلوقتي: ${arNum(repo.patients.length)} مريضة و${arNum(repo.bookings.length)} حجز.\n'
          'قبل الاستبدال هتتعمل نسخة أمان من الوضع الحالي.',
      yes: 'استعادة',
    );
    if (!ok) return;
    final err = await repo.restoreBackup(row.id);
    if (!mounted) return;
    showToast(context, err ?? 'تمت الاستعادة');
  }

  /// «اليوم ٤:٢٠ ص» أو «٢٥ ديسمبر ٤:٢٠ ص».
  String _when(String iso) {
    final at = DateTime.tryParse(iso)?.toLocal();
    if (at == null) return iso;
    final d = dayKey(at) == dayKey(DateTime.now()) ? 'اليوم' : '${arNum(at.day)} ${monthAr[at.month - 1]}';
    final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final m = at.minute.toString().padLeft(2, '0');
    return '$d ${arNum(h)}:$m ${at.hour < 12 ? 'ص' : 'م'}';
  }

  String _countsLabel(BackupRow row) {
    try {
      final m = Map<String, Object?>.from(jsonDecode(row.counts) as Map);
      return '${arNum((m['patients'] ?? 0) as int)} مريضة · ${arNum((m['bookings'] ?? 0) as int)} حجز';
    } catch (_) {
      return '${arNum((row.size / 1024).round())} كيلوبايت';
    }
  }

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

  /// Restoring: say exactly what will be lost, pick the file, and let the
  /// repository do the checking before anything is replaced.
  Future<void> _restore() async {
    final repo = App.repo;
    final ok = await confirmDialog(
      context,
      title: 'استيراد نسخة احتياطية',
      body: 'هيتم استبدال كل بيانات العيادة على الجهاز ده بالنسخة اللي هتختارها.\n\n'
          'اللي هيضيع: ${arNum(repo.patients.length)} مريضة و${arNum(repo.bookings.length)} حجز '
          'مسجلين على الجهاز دلوقتي، وأي تعديل على الأسعار أو ساعات العمل أو حسابات الفريق '
          'اتعمل بعد آخر نسخة.\n\n'
          'ولو المزامنة شغالة، النسخة المستوردة هي اللي هتتزامن بعد كده.\n\n'
          'مش ممكن الرجوع بعد كده.',
      yes: 'اختار النسخة',
      no: 'رجوع',
    );
    if (!ok) return;
    if (!mounted) return;
    final picked = await openFile();
    if (picked == null) return;
    final path = picked.path;
    if (path.isEmpty) {
      if (mounted) showToast(context, 'تعذر قراءة الملف. جرّب تختاره تاني.');
      return;
    }
    setState(() => _busy = true);
    final result = await repo.importDatabase(path);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      showToast(context, result.error ?? 'تعذر الاستيراد.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('تم الاستيراد', style: Txt.h3),
        content: Text(
          'النسخة رجعت: ${arNum(result.patients)} مريضة، ${arNum(result.bookings)} حجز، '
          '${arNum(result.visits)} زيارة تمت.\n\n'
          'سجّل الدخول من جديد - النسخة المستوردة جايه بحسابات الفريق اللي كانت فيها.',
          style: Txt.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('تمام', style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (!mounted) return;
    Navigator.popUntil(context, (r) => r.isFirst);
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
                    DropdownMenuItem(value: 'off', child: Text('متوقف', style: TextStyle(fontFamily: 'Cairo'))),
                    DropdownMenuItem(value: 'daily', child: Text('كل يوم', style: TextStyle(fontFamily: 'Cairo'))),
                    DropdownMenuItem(value: 'weekly', child: Text('كل أسبوع', style: TextStyle(fontFamily: 'Cairo'))),
                    DropdownMenuItem(value: 'monthly', child: Text('كل شهر', style: TextStyle(fontFamily: 'Cairo'))),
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
          const SizedBox(height: 18),
          Text('نسخ التطبيق اليومية', style: Txt.h3),
          const SizedBox(height: 4),
          Text('بتتعمل لوحدها مرة كل يوم، والتطبيق بيحفظ آخر ٣٠ نسخة.', style: Txt.tiny),
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: App.repo,
            builder: (context, _) {
              final rows = App.repo.backups;
              if (rows.isEmpty) {
                return Text('لسه مفيش نسخة داخلية. أول نسخة هتتعمل أول ما التطبيق يفتح.', style: Txt.small);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in rows)
                    CardBox(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.inventory_2_outlined, size: 18, color: Pal.green),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_when(row.at), style: Txt.body),
                                Text(_countsLabel(row), style: Txt.tiny),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _restoreFromList(row),
                            child: const Text('استعادة',
                                style: TextStyle(fontFamily: 'Cairo', color: Pal.green, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Text('النسخة بتطلع ملف واحد فيه كل بيانات العيادة: المواعيد، المرضى، الأسعار والإعدادات.',
              style: Txt.tiny),
          if (App.repo.supportsImport) ...[
            const SizedBox(height: 24),
            CardBox(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('استيراد نسخة احتياطية', style: Txt.h3),
                  const SizedBox(height: 6),
                  Text(
                    'ترجّع العيادة لحالتها في يوم النسخة. الملف بيتفحص الأول: لازم يكون نسخة '
                    'من التطبيق ده وبإصدار التطبيق يقدر يفتحه، والاستبدال بيتم على نسخة مؤقتة - '
                    'لو الملف فيه مشكلة، بياناتك تفضل زي ما هي.',
                    style: Txt.tiny,
                  ),
                  const SizedBox(height: 12),
                  GhostButton(
                    label: _busy ? 'جاري...' : 'استيراد نسخة',
                    icon: Icons.restore_rounded,
                    color: Pal.red,
                    onTap: _busy ? null : _restore,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
