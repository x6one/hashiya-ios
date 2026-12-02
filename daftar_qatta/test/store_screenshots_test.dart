// Store fixtures remain in tests and never enter the installed app.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:daftar_qatta/ledger.dart';
import 'package:daftar_qatta/main.dart';
import 'package:daftar_qatta/notebook.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, asset) in [
      ('Rubik', 'assets/fonts/Rubik-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });
  testWidgets('capture actual store journeys with illustrative data', (
    t,
  ) async {
    final dir = Platform.environment['QATTA_STORE_CAPTURE_DIR'];
    if (dir == null) return;
    t.view.physicalSize = const Size(440, 956);
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    final m = thisMonth;
    final start = m ~/ 12 * 12;
    final book = Ledger(
      'مجموعة الأصدقاء',
      50000,
      {start: 10000},
      members: [
        Member('1', 'عضو أول', start),
        Member('2', 'عضو ثانٍ', start),
        Member('3', 'عضو ثالث', start),
        Member('4', 'عضو رابع', start),
        Member('5', 'عضو خامس', start),
        Member('6', 'عضو سادس', start),
      ],
    );
    book.setMemberAmount('1', start, 50000);
    book.setMemberAmount('2', start, 20000);
    for (final member in book.members) {
      book.collect(member.id, [
        for (int k = start; k < m; k++)
          if (member.id != '2' || k != start + 3) k,
      ]);
    }
    book.collect('1', [m]);
    book.recordPayment('2', [m], 5000);
    book.recordPayment('3', [m], 20000, policy: ExcessPolicy.advance);
    book.entries.add(
      Entry('expense', 22500, DateTime.now(), note: 'مستلزمات اللقاء'),
    );
    final trip = Ledger(
      'قطّة الرحلة',
      120000,
      {m: 30000},
      members: [Member('t1', 'عضو رحلة', m), Member('t2', 'عضو إضافي', m)],
    );
    final store = MemoryStore()
      ..value = Notebook(
        groups: [QattaGroup('friends', book), QattaGroup('trip', trip)],
      ).encode();
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('store-capture'),
        child: DaftarApp(storage: store),
      ),
    );
    await t.pumpAndSettle();
    Future<void> capture(String name) async {
      expect(t.takeException(), isNull);
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('store-capture')),
      );
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 3);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(dir).create(recursive: true);
        await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    Future<void> tap(Finder target) async {
      if (target.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          target,
          180,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await Scrollable.ensureVisible(t.element(target), alignment: .25);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    await capture('00-groups');
    await tap(find.text('مجموعة الأصدقاء'));
    await capture('01-collection');
    await tap(find.text('عضو ثانٍ'));
    await capture('02-member');
    await tap(find.text('السجل الشهري للعضو'));
    await capture('03-history');
    await tap(find.byTooltip('الرجوع'));
    await tap(find.text('دفعة إضافية أو مقدّمة'));
    await t.enterText(find.byType(TextFormField), '٣٥٠');
    await t.pumpAndSettle();
    await tap(find.text('دفعة مقدّمة للشهور القادمة'));
    await capture('08-payment');
    await tap(find.text('إلغاء'));
    await tap(find.byTooltip('الرجوع'));
    await tap(find.text('معاينة ومشاركة كشف الشهر'));
    await capture('04-statement');
    await tap(find.byTooltip('الرجوع'));
    await tap(find.text('الصندوق'));
    await capture('05-wallet');
    await tap(find.text('المجموعة'));
    await capture('06-settings');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('store-capture'),
        child: DaftarApp(storage: MemoryStore()),
      ),
    );
    await t.pumpAndSettle();
    await capture('07-welcome');
    await tap(find.byTooltip('الخصوصية والدعم'));
    expect(find.text('السياسة الكاملة'), findsOneWidget);
    await tap(find.text('إغلاق'));
  });
}
