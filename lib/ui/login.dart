import 'package:flutter/material.dart';

import '../app.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';
import 'doctor.dart';

/// The first screen: her account, a guest entry, or the clinic side.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onGuest});

  final VoidCallback onGuest;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;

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
    final err = _register
        ? await repo.registerPatient(name: _name.text, phone: _phone.text, pass: _pass.text)
        : await repo.loginPatient(phone: _phone.text, pass: _pass.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = App.repo.clinic;
    return Scaffold(
      backgroundColor: Pal.cream,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  Center(
                    child: Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(color: Pal.greenSoft, borderRadius: BorderRadius.circular(19)),
                      child: const Icon(Icons.local_hospital_outlined, color: Pal.green, size: 30),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(c.name, style: const TextStyle(fontFamily: 'Tajawal', fontSize: 19, fontWeight: FontWeight.w700, color: Pal.ink), textAlign: TextAlign.center),
                  const SizedBox(height: 4),
                  Text(c.doctor, style: Txt.small, textAlign: TextAlign.center),
                  Text(c.title1, style: Txt.small, textAlign: TextAlign.center),
                  Text(c.title2, style: Txt.small, textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  CardBox(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(_register ? 'تسجيل حساب جديد' : 'الدخول إلى حسابي', style: Txt.h3),
                        const SizedBox(height: 12),
                        if (_register) ...[
                          const FieldLabel('الاسم'),
                          AppInput(controller: _name, hint: 'اسمك'),
                          const SizedBox(height: 10),
                        ],
                        const FieldLabel('رقم الموبايل'),
                        AppInput(controller: _phone, hint: '01xxxxxxxxx', keyboard: TextInputType.phone),
                        const SizedBox(height: 10),
                        const FieldLabel('كلمة السر'),
                        AppInput(controller: _pass, hint: '••••', obscure: true),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          Text(_error!, style: const TextStyle(fontFamily: 'Tajawal', color: Pal.red, fontSize: 13)),
                        ],
                        const SizedBox(height: 14),
                        PrimaryButton(
                          label: _busy ? '...' : (_register ? 'إنشاء الحساب' : 'دخول'),
                          enabled: !_busy,
                          onTap: _submit,
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => setState(() {
                            _register = !_register;
                            _error = null;
                          }),
                          child: Text(
                            _register ? 'عندي حساب بالفعل - دخول' : 'معنديش حساب - تسجيل حساب جديد',
                            style: const TextStyle(fontFamily: 'Tajawal', color: Pal.green),
                          ),
                        ),
                        TextButton(
                          onPressed: widget.onGuest,
                          child: const Text('الدخول كزائرة',
                              style: TextStyle(fontFamily: 'Tajawal', color: Pal.muted)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const DoctorLoginPage()),
                      ),
                      icon: const Icon(Icons.lock_outline_rounded, size: 15, color: Pal.muted),
                      label: const Text('دخول إدارة العيادة',
                          style: TextStyle(fontFamily: 'Tajawal', fontSize: 12.5, color: Pal.muted)),
                    ),
                  ),
                  Text('بياناتك محفوظة على جهازك فقط', style: Txt.tiny, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
