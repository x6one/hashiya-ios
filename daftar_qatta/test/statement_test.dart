import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;
import 'package:daftar_qatta/design.dart';
import 'package:daftar_qatta/ledger.dart';
import 'package:daftar_qatta/main.dart';
import 'package:daftar_qatta/statement.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_store.dart';

class SharingStore extends MemoryStore {
  final received = Completer<List<Uint8List>>();
  @override
  Future<bool> shareImages(List<Uint8List> images, String title) async {
    received.complete(images);
    return false;
  }
}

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

  Ledger sample() {
    final m = thisMonth;
    final b = Ledger(
      'قطّة الأصدقاء',
      50000,
      {m - 2: 10000},
      members: [
        Member('1', 'عضو سدّد الشهر وعليه متأخرات', m - 2),
        Member('2', 'عضو عليه قطّة الشهر', m),
        Member('3', 'عضو مسدّد كاملًا', m),
        Member('4', 'عضو سابق', m - 2, m - 1),
      ],
    );
    b.collect('1', [m]);
    b.collect('3', [m]);
    return b;
  }

  test(
    'report preserves paid status alongside old dues and includes former members',
    () {
      final b = sample(), r = StatementData.fromLedger(sample(), thisMonth);
      expect(r.collected, 20000);
      expect(r.expected, 30000);
      expect(r.previousAmount, 40000);
      expect(r.members.length, 4);
      expect(r.members[0].status, MonthStatus.paid);
      expect(r.members[0].hasDues, true);
      expect(r.members[1].status, MonthStatus.unpaid);
      expect(r.members[2].hasDues, false);
      expect(r.members[3].status, MonthStatus.notDue);
      expect(r.members[3].hasDues, true);
      final snapshot = StatementData.fromLedger(b, thisMonth);
      b.person('1').name = 'تغيير الاسم';
      b.collect('2', [thisMonth]);
      expect(snapshot.members.first.name, 'عضو سدّد الشهر وعليه متأخرات');
      expect(snapshot.collected, 20000);
    },
  );
  test(
    'report pages retain every member once and money is scoped to the selected month',
    () {
      final b = sample();
      for (int i = 5; i <= 21; i++) {
        b.members.add(Member('$i', 'عضو رقم ${ar(i)}', thisMonth));
      }
      final report = StatementData.fromLedger(b, thisMonth);
      final all = [for (int i = 0; i < report.pages; i++) ...report.page(i)];
      expect(report.pages, 4);
      expect(all.length, 21);
      expect(all.map((p) => p.name).toSet().length, 21);
      final previous = StatementData.fromLedger(b, thisMonth - 1);
      expect(previous.collected, 0);
      expect(previous.expected, 20000);
      expect(previous.members.length, 2);
    },
  );

  Future<void> tap(WidgetTester t, Finder target) async {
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
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'settle all confirms receipt and retains each month in member history',
    (t) async {
      t.view.physicalSize = const Size(393, 852);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final store = MemoryStore()..value = sample().encode();
      await t.pumpWidget(DaftarApp(storage: store));
      await t.pumpAndSettle();
      await tap(t, find.text('عضو سدّد الشهر وعليه متأخرات'));
      await tap(t, find.byKey(const ValueKey('settle-all')));
      expect(find.textContaining('٢٠٠ ر.ق'), findsWidgets);
      await tap(t, find.text('إلغاء'));
      expect(Ledger.decode(store.value!).balance, 70000);
      await tap(t, find.byKey(const ValueKey('settle-all')));
      await tap(t, find.text('تأكيد الاستلام'));
      final saved = Ledger.decode(store.value!);
      expect(saved.balance, 90000);
      expect(saved.entries.where((e) => e.member == '1').length, 3);
      expect(saved.outstanding(saved.person('1'), thisMonth), isEmpty);
      expect(find.byKey(const ValueKey('settle-all')), findsNothing);
      await tap(t, find.text('السجل الشهري للعضو'));
      if ((thisMonth - 1) ~/ 12 != thisMonth ~/ 12) {
        await tap(t, find.byTooltip('السنة السابقة'));
      }
      await tap(t, find.byKey(ValueKey('history-${thisMonth - 1}')));
      expect(find.text('دفعة مسجّلة'), findsOneWidget);
      expect(find.textContaining('تاريخ استلام الدفعة'), findsOneWidget);
      expect(saved.paid('1', thisMonth - 1)!.amount, 10000);
    },
  );
  testWidgets(
    'sharing generates readable paginated PNGs and leaves the ledger intact',
    (t) async {
      t.view.physicalSize = const Size(393, 852);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final b = sample();
      for (int i = 5; i <= 8; i++) {
        b.members.add(Member('$i', 'عضو تجريبي ${ar(i)}', thisMonth));
      }
      final before = b.encode();
      final data = StatementData.fromLedger(b, thisMonth);
      final store = SharingStore();
      await t.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          theme: appTheme(),
          home: StatementScreen(data: data, storage: store),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(ownerArabic), findsNWidgets(2));
      final dir = Platform.environment['DAFTAR_CAPTURE_DIR'];
      if (dir != null) {
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find
              .ancestor(
                of: find.byType(StatementPage).first,
                matching: find.byType(RepaintBoundary),
              )
              .first,
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ImageByteFormat.png);
          await Directory(dir).create(recursive: true);
          await File(
            '$dir/statement.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }
      await t.tap(find.text('مشاركة الكشف · ٢ صور'));
      await t.pump();
      for (int tries = 0; tries < 250 && !store.received.isCompleted; tries++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(
        store.received.isCompleted,
        true,
        reason: 'PNG export should finish',
      );
      final images = await store.received.future;
      expect(images.length, 2);
      for (final image in images) {
        expect(image.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
        expect(ByteData.sublistView(image).getUint32(16), 1260);
      }
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(b.encode(), before);
    },
  );
}
