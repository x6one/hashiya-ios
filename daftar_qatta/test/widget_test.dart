import 'package:daftar_qatta/ledger.dart';
import 'test_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('empty setup, add member, pay, spend, reopen and reverse', (
    t,
  ) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = MemoryStore();
    Future<void> tap(String text) async {
      final item = find.text(text).last;
      await Scrollable.ensureVisible(t.element(item), alignment: .3);
      await t.pumpAndSettle();
      await t.tap(item);
      await t.pumpAndSettle();
    }

    await t.pumpWidget(LedgerTestApp(storage: store));
    await t.pumpAndSettle();
    await tap('إنشاء دفتر جديد');
    await t.enterText(find.byType(TextFormField).at(0), 'دفتر اختبار');
    await t.enterText(find.byType(TextFormField).at(1), '١٠٠');
    await tap('حفظ');
    expect(Ledger.decode(store.value!).members, isEmpty);
    await tap('إضافة عضو');
    await t.enterText(find.byType(TextFormField).first, 'عضو تجريبي');
    await tap('حفظ');
    await t.tap(find.byTooltip('الرجوع'));
    await t.pumpAndSettle();
    await tap('دفع ${months[thisMonth % 12]}');
    await tap('تأكيد الاستلام');
    expect(Ledger.decode(store.value!).balance, 10000);
    await tap('الصندوق');
    await tap('تسجيل مصروف');
    await t.enterText(find.byType(TextFormField).at(0), 'مستلزمات');
    await t.enterText(find.byType(TextFormField).at(1), '٢٥');
    await tap('حفظ');
    expect(Ledger.decode(store.value!).balance, 7500);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(LedgerTestApp(storage: store));
    await t.pumpAndSettle();
    await tap('الصندوق');
    expect(find.text('٧٥ ر.ق'), findsOneWidget);
    await tap('مستلزمات');
    await tap('تأكيد الإلغاء');
    expect(Ledger.decode(store.value!).balance, 10000);
  });
  testWidgets('failed write leaves previously saved balance intact', (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = MemoryStore()
      ..value = Ledger(
        'مجموعة',
        0,
        {thisMonth: 100},
        members: [Member('1', 'عضو', thisMonth)],
      ).encode()
      ..fail = true;
    await t.pumpWidget(LedgerTestApp(storage: store));
    await t.pumpAndSettle();
    await Scrollable.ensureVisible(
      t.element(find.text('دفع ${months[thisMonth % 12]}')),
      alignment: .3,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('دفع ${months[thisMonth % 12]}'));
    await t.pumpAndSettle();
    await t.tap(find.text('تأكيد الاستلام'));
    await t.pumpAndSettle();
    expect(Ledger.decode(store.value!).balance, 0);
    expect(find.text('تعذّر حفظ التغيير. حاول مرة ثانية.'), findsOneWidget);
  });

  testWidgets('restore needs a valid backup and explicit confirmation', (
    t,
  ) async {
    final store = MemoryStore()..incoming = 'broken';
    await t.pumpWidget(LedgerTestApp(storage: store));
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    await tap('استعادة نسخة احتياطية');
    expect(store.value, isNull);
    store.incoming = Ledger('دفتر محفوظ', 500, {thisMonth: 100}).encode();
    await tap('استعادة نسخة احتياطية');
    await tap('إلغاء');
    expect(store.value, isNull);
    await tap('استعادة نسخة احتياطية');
    await tap('استعادة');
    expect(find.text('دفتر محفوظ'), findsOneWidget);
    expect(Ledger.decode(store.value!).balance, 500);
  });
}
