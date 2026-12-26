import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'repo.dart';

/// One place the screens read the repository from.
class App {
  static late AppRepo repo;

  /// Which patient tab is showing: 0 الرئيسية، 1 مواعيدي، 2 العيادة، 3 حسابي.
  static final ValueNotifier<int> tab = ValueNotifier<int>(0);

  /// The app's navigator, so a notification tap can open a screen.
  static final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

  /// Set when the backup reminder was tapped and the backup screen still has
  /// to be opened.
  static bool openBackup = false;

  /// Set when the app was opened from the clinic's entrance code, so the
  /// arrival screen comes up instead of the home page.
  static bool openArrival = false;

  /// Set on the first doctor launch on a device that has no sync token, so the
  /// sync screen comes up once and he sets the clinic password there.
  static bool openSync = false;
  static bool syncAsked = false;
}

String waLink(String phone, String text) => 'https://wa.me/$phone?text=${Uri.encodeComponent(text)}';

/// The same message, handed to one named app instead of to whoever answers.
///
/// The clinic's number lives on WhatsApp Business, so the send has to go there:
/// plain WhatsApp would sign it with whatever number is in the phone. An intent
/// URL carries the package name, which is the only way to choose the app.
String waIntent(String phone, String text, String package) {
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  return 'intent://send?phone=$digits&text=${Uri.encodeComponent(text)}'
      '#Intent;scheme=whatsapp;package=$package;end';
}

/// Opens WhatsApp on [phone] with [text] written out and ready to send.
///
/// On Android the clinic's own app is tried first - WhatsApp Business, then
/// plain WhatsApp - because the message must leave from the clinic's number.
/// Where neither answers (or on the web) the usual wa.me link opens whatever
/// WhatsApp the phone offers.
Future<bool> openWhatsApp(String phone, String text) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    for (final package in const ['com.whatsapp.w4b', 'com.whatsapp']) {
      try {
        if (await launchUrl(Uri.parse(waIntent(phone, text, package)),
            mode: LaunchMode.externalApplication)) {
          return true;
        }
      } catch (_) {
        // That app is not on this phone - the next one is tried.
      }
    }
  }
  try {
    return await launchUrl(Uri.parse(waLink(phone, text)),
        mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
