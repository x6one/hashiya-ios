import 'package:daftar_qatta/ledger.dart';
import 'package:daftar_qatta/notebook.dart';
import 'package:daftar_qatta/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_store.dart';

Future<void> hit(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      finder,
      180,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await Scrollable.ensureVisible(t.element(finder), alignment: .3);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

void main() {
  void screen(WidgetTester t) {
    t.view.physicalSize = const Size(440, 956);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  Notebook fixture() {
    final a = Ledger(
      'مجموعة الأهل',
      10000,
      {thisMonth: 20000},
      members: [
        Member('a', 'عضو أول', thisMonth),
        Member('b', 'عضو ثانٍ', thisMonth),
      ],
    );
    a.setMemberAmount('a', thisMonth, 50000);
    final b = Ledger(
      'مجموعة الرحلة',
      0,
      {thisMonth: 10000},
      members: [Member('a', 'عضو أول', thisMonth)],
    );
    return Notebook(groups: [QattaGroup('family', a), QattaGroup('trip', b)]);
  }

  testWidgets(
    'empty install creates independent groups and custom member fee',
    (t) async {
      screen(t);
      final store = MemoryStore();
      await t.pumpWidget(DaftarApp(storage: store));
      await t.pumpAndSettle();
      await hit(t, find.text('إنشاء دفتر جديد'));
      await t.enterText(find.byType(TextFormField).at(0), 'قطّة جديدة');
      await t.enterText(find.byType(TextFormField).at(1), '٢٠٠');
      await hit(t, find.text('حفظ'));
      expect(Notebook.decode(store.value!).groups.length, 1);
      await hit(t, find.text('إضافة عضو'));
      await t.enterText(find.byType(TextFormField).at(0), 'عضو مخصص');
      await t.enterText(find.byType(TextFormField).at(1), '٥٠٠');
      await hit(t, find.text('حفظ'));
      await hit(t, find.byTooltip('الرجوع'));
      await hit(t, find.text('دفع ${months[thisMonth % 12]}'));
      await t.enterText(find.byType(TextFormField), '١٢٥');
      await hit(t, find.text('تأكيد الاستلام'));
      var b = Notebook.decode(store.value!).groups.single.current;
      expect(b.balance, 12500);
      expect(b.remaining(b.members.single, thisMonth), 37500);
      await hit(t, find.text('كل المجموعات'));
      await hit(t, find.text('قطّة جديدة').first);
      await t.enterText(find.byType(TextFormField).at(0), 'مجموعة ثانية');
      await t.enterText(find.byType(TextFormField).at(1), '١٠٠');
      await hit(t, find.text('حفظ'));
      final n = Notebook.decode(store.value!);
      expect(n.groups.length, 2);
      expect(n.groups.first.current.balance, 12500);
      expect(n.groups.last.current.balance, 0);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(DaftarApp(storage: store));
      await t.pumpAndSettle();
      expect(find.text('مجموعة ثانية'), findsOneWidget);
      expect(find.text('قطّة جديدة'), findsNWidgets(2));
    },
  );
  testWidgets(
    'legacy data opens as first group and extra payment keeps groups isolated',
    (t) async {
      screen(t);
      final store = MemoryStore()
        ..value = fixture().groups.first.current.encode();
      await t.pumpWidget(DaftarApp(storage: store));
      await t.pumpAndSettle();
      await hit(t, find.text('مجموعة الأهل'));
      await hit(t, find.text('دفع ${months[thisMonth % 12]}').first);
      await t.enterText(find.byType(TextFormField), '٦٠٠');
      await t.pumpAndSettle();
      expect(find.textContaining('فيه زيادة'), findsOneWidget);
      await hit(t, find.text('تأكيد الاستلام'));
      final b = Notebook.decode(store.value!).groups.single.current;
      expect(b.received, 60000);
      expect(b.extras(thisMonth), 10000);
      expect(b.remaining(b.person('a'), thisMonth), 0);
    },
  );
  testWidgets(
    'failed multi-group save keeps original data and entered payment',
    (t) async {
      screen(t);
      final before = fixture().encode();
      final store = MemoryStore()..value = before;
      await t.pumpWidget(DaftarApp(storage: store));
      await t.pumpAndSettle();
      await hit(t, find.text('مجموعة الأهل'));
      await hit(t, find.text('دفع ${months[thisMonth % 12]}').first);
      await t.enterText(find.byType(TextFormField), '١٢٥');
      store.fail = true;
      await hit(t, find.text('تأكيد الاستلام'));
      expect(store.value, before);
      expect(find.widgetWithText(TextFormField, '١٢٥'), findsOneWidget);
      store.fail = false;
      await hit(t, find.text('تأكيد الاستلام'));
      final n = Notebook.decode(store.value!);
      expect(n.group('family').current.received, 12500);
      expect(n.group('trip').current.received, 0);
    },
  );
  testWidgets(
    'delete complete member history keeps cash and recovery can restore it',
    (t) async {
      screen(t);
      final initial = fixture();
      initial.group('family').current.collect('a', [thisMonth]);
      final store = MemoryStore()..value = initial.encode();
      await t.pumpWidget(DaftarApp(storage: store));
      await t.pumpAndSettle();
      await hit(t, find.text('مجموعة الأهل'));
      await hit(t, find.text('عضو أول'));
      await hit(t, find.byTooltip('خيارات العضو'));
      await hit(t, find.text('حذف العضو وسجله'));
      await hit(t, find.text('حذف مع إبقاء المبلغ بالصندوق'));
      var n = Notebook.decode(store.value!);
      expect(n.group('family').current.members.length, 1);
      expect(n.group('family').current.balance, 60000);
      expect(n.group('trip').current.members.length, 1);
      await hit(t, find.text('كل المجموعات'));
      await hit(t, find.text('استرجاع ما قبل المسح'));
      await hit(t, find.text('استرجاع البيانات'));
      await hit(t, find.text('استرجاع'));
      n = Notebook.decode(store.value!);
      expect(n.group('family').current.members.length, 2);
      expect(n.group('family').current.received, 50000);
    },
  );
  testWidgets(
    'renewal retains history as read-only and full-group copy has empty cash',
    (t) async {
      screen(t);
      final n = fixture();
      n.group('family').current.recordPayment('a', [thisMonth], 12500);
      final store = MemoryStore()..value = n.encode();
      await t.pumpWidget(DaftarApp(storage: store));
      await t.pumpAndSettle();
      await hit(t, find.byTooltip('خيارات مجموعة الأهل'));
      await hit(t, find.text('تجديد القطّة'));
      await hit(t, find.text('بدء الدورة الجديدة'));
      final renewed = Notebook.decode(store.value!);
      expect(renewed.group('family').history.length, 1);
      expect(renewed.group('family').current.balance, 22500);
      await hit(t, find.byTooltip('خيارات مجموعة الأهل'));
      await hit(t, find.text('الدورات السابقة'));
      await hit(t, find.text('الدورة ١ · مجموعة الأهل'));
      expect(find.text('المجموعات · دورة سابقة للقراءة'), findsOneWidget);
      await hit(t, find.text('عضو أول'));
      expect(find.text('دفعة إضافية أو مقدّمة'), findsNothing);
      await hit(t, find.byTooltip('الرجوع'));
      await hit(t, find.text('المجموعات · دورة سابقة للقراءة'));
      await hit(t, find.byTooltip('خيارات مجموعة الأهل'));
      await hit(t, find.text('نسخ المجموعة بأعضائها'));
      await hit(t, find.text('حفظ'));
      final result = Notebook.decode(store.value!);
      expect(result.groups.length, 3);
      expect(result.groups.last.current.received, 0);
      expect(result.groups.last.current.balance, 0);
    },
  );
}
