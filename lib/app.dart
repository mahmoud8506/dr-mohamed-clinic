import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// The channel MainActivity listens on to start the send in a named app.
const MethodChannel _whatsappBusiness =
    MethodChannel('com.abdelhafez.clinic/whatsapp');

/// Opens WhatsApp on [phone] with [text] written out and ready to send.
///
/// The clinic's number lives on WhatsApp Business, so the send has to go there:
/// plain WhatsApp would sign it with whatever number is in the phone. Android
/// only lets an app pick the target app from inside itself, by package name, so
/// the send goes through MainActivity, which starts the intent for
/// com.whatsapp.w4b. When Business is not on the phone the usual wa.me link
/// opens whatever WhatsApp the phone offers.
Future<bool> openWhatsApp(String phone, String text) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      final sent = await _whatsappBusiness
          .invokeMethod<bool>('send', {'phone': phone, 'text': text});
      if (sent == true) return true;
    } catch (_) {
      // No Business app answered - the link below is the way in.
    }
  }
  try {
    return await launchUrl(Uri.parse(waLink(phone, text)),
        mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
