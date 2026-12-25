import 'package:flutter/material.dart';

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
