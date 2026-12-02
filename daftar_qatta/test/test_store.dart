import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:daftar_qatta/main.dart';
import 'package:daftar_qatta/design.dart';
import 'package:daftar_qatta/storage.dart';

class MemoryStore extends Storage {
  String? value;
  String? incoming;
  bool fail = false;
  bool reducedMotion = true;
  @override
  Future<Map<String, bool>> preferences() async => {
    'reduceMotion': reducedMotion,
  };
  @override
  Future<String?> load() async => value;
  @override
  Future<void> save(String s) async {
    if (fail) throw Exception();
    value = s;
  }

  @override
  Future<String?> importFile() async => incoming;
}

// Existing widget suites exercise the ledger screen in isolation. Group routing
// and atomic multi-group persistence are covered separately in groups_test.dart.
class LedgerTestApp extends StatelessWidget {
  const LedgerTestApp({super.key, required this.storage});
  final MemoryStore storage;
  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: appTheme(),
    builder: (context, child) => VisualSettings(
      reduceMotion: storage.reducedMotion,
      reduceTransparency: false,
      child: child!,
    ),
    home: LaunchReveal(child: Home(storage: storage)),
  );
}
