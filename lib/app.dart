import 'package:flutter/foundation.dart';

import 'repo.dart';

/// One place the screens read the repository from.
class App {
  static late AppRepo repo;

  /// Which patient tab is showing: 0 الرئيسية، 1 مواعيدي، 2 العيادة، 3 حسابي.
  static final ValueNotifier<int> tab = ValueNotifier<int>(0);
}

String waLink(String phone, String text) => 'https://wa.me/$phone?text=${Uri.encodeComponent(text)}';
