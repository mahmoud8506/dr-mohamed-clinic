import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app.dart';
import 'models.dart';
import 'notifications.dart';
import 'repo.dart';
import 'theme.dart';
import 'ui/arrival.dart';
import 'ui/backup.dart';
import 'ui/booking.dart';
import 'ui/common.dart';
import 'ui/doctor.dart';
import 'ui/login.dart';
import 'ui/patient_home.dart';
import 'ui/sync.dart';
import 'ui/visits.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  App.repo = AppRepo();
  // The code on the clinic door opens the app with ?arrive=1, so she lands on
  // «تسجيل الوصول» instead of the home page.
  try {
    final q = Uri.base.queryParameters;
    if (q.containsKey('arrive') || q.containsKey('checkin')) App.openArrival = true;
  } catch (_) {
    // A platform without a URL: nothing to read, nothing to do.
  }
  // Start loading, but never hold the first frame on it: the shell shows a
  // spinner (or the start-up error) while the database opens.
  ClinicNotifications.onOpen = () => App.tab.value = 1;
  ClinicNotifications.onBackup = () => App.openBackup = true;
  ClinicNotifications.onReady = () => App.repo.rescheduleBackup();
  unawaited(ClinicNotifications.init());
  unawaited(App.repo.init());
  runApp(const ClinicApp());
}

class ClinicApp extends StatelessWidget {
  const ClinicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'عيادة د محمد عبدالحافظ',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      navigatorKey: App.navKey,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const RootPage(),
    );
  }
}

class RootPage extends StatefulWidget {
  const RootPage({super.key});

  @override
  State<RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<RootPage> with WidgetsBindingObserver {
  /// Chosen «الدخول كزائرة» on this launch. A session (doctor or patient) is
  /// remembered; a guest choice is not, so the entry screen comes back next
  /// time and the clinic side stays reachable.
  bool _guest = false;

  /// A tapped backup reminder lands on the backup screen, not just the shell.
  void _openBackupIfAsked() {
    if (!App.openBackup) return;
    App.openBackup = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = App.navKey.currentState;
      if (nav == null) return;
      nav.push(MaterialPageRoute(builder: (_) => const BackupPage()));
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Coming back to the app is the moment to pick up what changed elsewhere -
  /// a booking made on the web while the phone was in a pocket.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) App.repo.syncNow(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: App.repo,
      builder: (context, _) {
        if (App.repo.initError != null) {
          return Scaffold(
            backgroundColor: Pal.cream,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 40, color: Pal.red),
                    const SizedBox(height: 12),
                    const Text('تعذر تشغيل التطبيق', style: Txt.h3, textAlign: TextAlign.center),
                    const SizedBox(height: 6),
                    Text('أغلق التطبيق وافتحه مرة أخرى. إذا تكرر الخطأ فأعد تثبيته.',
                        style: Txt.small, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          );
        }
        if (!App.repo.ready) {
          return const Scaffold(
            backgroundColor: Pal.cream,
            body: Center(child: CircularProgressIndicator(color: Pal.green)),
          );
        }
        if (App.repo.doctorIn) {
          _openBackupIfAsked();
          // First run on this device: the clinic password once, so the device
          // is enrolled before anything is written.
          if (App.repo.syncReady && !App.repo.syncEnabled && !App.syncAsked) {
            App.syncAsked = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final nav = App.navKey.currentState;
              if (nav == null) return;
              nav.push(MaterialPageRoute(builder: (_) => const SyncPage()));
            });
          }
          return const DoctorShell();
        }
        // A sign-out always lands on the login screen, whatever was open
        // before it - the doctor's session, the secretary's, or a patient's.
        if (App.repo.signedOut) {
          return LoginPage(
            onGuest: () {
              App.repo.signedOut = false;
              setState(() => _guest = true);
            },
          );
        }
        if (App.repo.patient != null || _guest) {
          if (App.openArrival) {
            App.openArrival = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final nav = App.navKey.currentState;
              if (nav == null) return;
              nav.push(MaterialPageRoute(builder: (_) => const ArrivalPage()));
            });
          }
          return const PatientShell();
        }
        return LoginPage(onGuest: () => setState(() => _guest = true));
      },
    );
  }
}

class PatientShell extends StatelessWidget {
  const PatientShell({super.key});

  static const _items = [
    NavItem(icon: Icons.home_outlined, label: 'الرئيسية'),
    NavItem(icon: Icons.event_note_outlined, label: 'مواعيدي'),
    NavItem(icon: Icons.local_hospital_outlined, label: 'العيادة'),
    NavItem(icon: Icons.person_outline_rounded, label: 'حسابي'),
  ];

  @override
  Widget build(BuildContext context) {
    final repo = App.repo;
    final phone = repo.activePhone;
    final unread = repo.unreadFor('patient', phone: phone);
    return ValueListenableBuilder<int>(
      valueListenable: App.tab,
      builder: (context, index, _) {
        final titles = ['الرئيسية', 'مواعيدي', 'العيادة', 'حسابي'];
        return AppShell(
          items: _items,
          index: index,
          onTap: (i) => App.tab.value = i,
          title: titles[index],
          actions: [
            const GuestLogoutButton(),
            BellButton(
              badge: unread,
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsPage()));
                await repo.markRead('patient', phone: repo.activePhone);
              },
            ),
            const SizedBox(width: 8),
          ],
          sidebarFooter: Row(
            children: [
              const Icon(Icons.verified_user_outlined, size: 16, color: Pal.muted),
              const SizedBox(width: 8),
              Expanded(child: Text(repo.patient == null ? 'زائر' : repo.patient!.name, style: Txt.tiny)),
            ],
          ),
          child: switch (index) {
            0 => PatientHomePage(
                onBook: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitTypePage())),
                onVisits: () => App.tab.value = 1,
                onClinic: () => App.tab.value = 2,
                onNotifications: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsPage()));
                  await repo.markRead('patient', phone: repo.activePhone);
                },
              ),
            1 => const MyVisitsPage(),
            2 => const ClinicPage(),
            _ => const AccountPage(),
          },
        );
      },
    );
  }
}
