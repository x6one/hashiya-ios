import 'dart:io';
import 'dart:ui' as ui;
import 'package:daftar_qatta/design.dart';
import 'package:daftar_qatta/ledger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik-Variable.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  Future<void> screenshot(WidgetTester t, String name) async {
    final dir = Platform.environment['DAFTAR_CAPTURE_DIR'];
    if (dir == null) return;
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')),
    );
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(dir).create(recursive: true);
      await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    if (target.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        target,
        180,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await Scrollable.ensureVisible(t.element(target), alignment: .3);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  Ledger fixture() {
    final m = thisMonth;
    final b = Ledger(
      'قطّة الأصدقاء',
      250000,
      {m - 3: 10000},
      members: [
        Member('1', 'عضو تجريبي', m),
        Member('2', 'عضو إضافي', m - 3),
        Member('3', 'عضو ثالث', m - 3),
      ],
    );
    b.collect('2', [m - 3, m - 2, m - 1, m]);
    b.collect('3', [m - 3, m - 2, m - 1]);
    return b;
  }

  testWidgets(
    'member can select, persist and collect scattered historic months',
    (t) async {
      t.view.physicalSize = const Size(393, 852);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final store = MemoryStore()..value = fixture().encode();
      await t.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture'),
          child: LedgerTestApp(storage: store),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await screenshot(t, 'collection');
      await tap(t, find.text('عضو تجريبي'));
      await tap(t, find.text('تعديل الاستحقاقات'));
      await tap(t, find.byKey(const ValueKey('member-previous-year')));
      final oldYear = thisMonth ~/ 12 - 1;
      for (final m in [oldYear * 12 + 2, oldYear * 12 + 8]) {
        await tap(t, find.byKey(ValueKey('member-month-$m')));
      }
      await screenshot(t, 'member-months');
      await tap(t, find.text('حفظ الاستحقاقات'));
      var saved = Ledger.decode(store.value!);
      expect(saved.person('1').extraDue, {oldYear * 12 + 2, oldYear * 12 + 8});
      expect(saved.balance, 320000);
      await tap(t, find.byKey(ValueKey('member-month-${oldYear * 12 + 2}')));
      await tap(t, find.text('تسجيل الدفعة · ١٠٠ ر.ق'));
      await tap(t, find.text('تأكيد الاستلام'));
      saved = Ledger.decode(store.value!);
      expect(saved.balance, 330000);
      expect(saved.paid('1', oldYear * 12 + 2), isNotNull);
      await tap(t, find.text('تراجع'));
      saved = Ledger.decode(store.value!);
      expect(saved.balance, 320000);
      expect(saved.paid('1', oldYear * 12 + 2), isNull);
      await tap(t, find.byTooltip('الرجوع'));
      await tap(t, find.text('الصندوق'));
      await screenshot(t, 'wallet');
    },
  );

  testWidgets('narrow screen and large text keep payment controls accessible', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 740);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final store = MemoryStore()..value = fixture().encode();
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: LedgerTestApp(storage: store),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await tap(t, find.text('عضو تجريبي'));
    await screenshot(t, 'large-type');
  });

  testWidgets('opening completes and releases its input overlay', (t) async {
    final store = MemoryStore()..reducedMotion = false;
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: LedgerTestApp(storage: store),
      ),
    );
    await t.pump(const Duration(milliseconds: 700));
    await screenshot(t, 'opening');
    await t.pumpAndSettle();
    expect(find.byType(BrandMark), findsOneWidget);
    expect(find.text('إنشاء دفتر جديد'), findsOneWidget);
  });

  testWidgets('reduced motion skips the opening overlay', (t) async {
    await t.pumpWidget(LedgerTestApp(storage: MemoryStore()));
    await t.pumpAndSettle();
    expect(find.byType(BrandMark), findsOneWidget);
    expect(find.text('إنشاء دفتر جديد'), findsOneWidget);
  });
}
