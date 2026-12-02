import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:daftar_qatta/ledger.dart';
import 'package:daftar_qatta/notebook.dart';

void main() {
  final m = thisMonth;
  Ledger make() => Ledger(
    'مجموعة',
    10000,
    {m - 2: 20000},
    members: [Member('a', 'عضو أول', m - 2), Member('b', 'عضو ثانٍ', m - 2)],
  );
  test(
    'legacy member receipt amounts migrate to independent group with exact money',
    () {
      final j = make().json();
      j['version'] = 1;
      j['entries'] = [
        Entry('old', 15000, DateTime.now(), member: 'a', month: m).json(),
      ];
      final n = Notebook.decode(jsonEncode(j)), b = n.groups.single.current;
      expect(b.balance, 25000);
      expect(b.amountFor(b.person('a'), m), 15000);
      expect(b.settled(b.person('a'), m), true);
      expect(b.remaining(b.person('b'), m), 20000);
      expect(Notebook.decode(n.encode()).groups.single.current.balance, 25000);
    },
  );
  test('same member ID in independent groups never mixes money or debts', () {
    final n = Notebook(
      groups: [QattaGroup('1', make()), QattaGroup('2', make())],
    );
    n.group('1').current.setMemberAmount('a', m, 50000);
    n.group('2').current.setMemberAmount('a', m, 20000);
    n.group('1').current.recordPayment('a', [m], 12500);
    expect(n.group('1').current.balance, 22500);
    expect(n.group('2').current.balance, 10000);
    expect(
      n.group('1').current.remaining(n.group('1').current.person('a'), m),
      37500,
    );
    expect(
      n.group('2').current.remaining(n.group('2').current.person('a'), m),
      20000,
    );
    expect(Notebook.decode(n.encode()).groups.length, 2);
  });
  test(
    'partial receipts aggregate and fee schedules never rewrite a paid obligation',
    () {
      final b = make(), p = b.person('a');
      b.setMemberAmount('a', m, 50000);
      b.recordPayment('a', [m], 12500);
      expect(b.paid('a', m), isNull);
      b.rates[m] = 30000;
      b.setMemberAmount('a', m, 80000);
      expect(b.amountFor(p, m), 50000);
      expect(b.remaining(p, m), 37500);
      expect(
        () => b.setMemberAmount('a', m, 60000, onlyMonth: true),
        throwsFormatException,
      );
      b.recordPayment('a', [m], 37500);
      expect(b.paid('a', m)!.amount, 50000);
      expect(b.payments('a', m).length, 2);
      expect(b.amountFor(p, m + 1), 80000);
      expect(Ledger.decode(b.encode()).received, 50000);
    },
  );
  test(
    'single month override and future return to group default remain independent',
    () {
      final b = make(), p = b.person('a');
      b.setMemberAmount('a', m - 1, 50000);
      b.setMemberAmount('a', m, 35000, onlyMonth: true);
      expect(b.amountFor(p, m - 1), 50000);
      expect(b.amountFor(p, m), 35000);
      expect(b.amountFor(p, m + 1), 50000);
      p.rates[m + 1] = 0;
      b.rates[m + 1] = 25000;
      expect(b.amountFor(p, m + 1), 25000);
      expect(
        Ledger.decode(
          b.encode(),
        ).amountFor(Ledger.decode(b.encode()).person('a'), m + 1),
        25000,
      );
    },
  );
  test('extra contribution never creates a negative outstanding balance', () {
    final b = make(), p = b.person('a');
    b.recordPayment('a', [m], 35000);
    expect(b.received, 35000);
    expect(b.collected(m), 35000);
    expect(b.extras(m), 15000);
    expect(b.expected(m), 40000);
    expect(b.remainingTotal(m), 20000);
    expect(b.remaining(p, m), 0);
    expect(Ledger.decode(b.encode()).balance, 45000);
  });
  test(
    'advance allocates one cash receipt across future months without double counting',
    () {
      final b = make(), p = b.person('a');
      b.recordPayment('a', [m], 75000, policy: ExcessPolicy.advance);
      expect(b.received, 75000);
      expect(b.balance, 85000);
      expect(b.credited('a', m), 20000);
      expect(b.credited('a', m + 1), 20000);
      expect(b.credited('a', m + 2), 20000);
      expect(b.credited('a', m + 3), 15000);
      expect(b.remaining(p, m + 3), 5000);
      expect(b.outstanding(p, m + 2), [m - 2, m - 1]);
      expect(Ledger.decode(b.encode()).balance, 85000);
    },
  );
  test(
    'unallocatable prepayment leaves cash, entries and frozen fees untouched',
    () {
      final b = make();
      b.person('a').last = m;
      final before = b.encode();
      expect(
        () => b.recordPayment('a', [m], 30000, policy: ExcessPolicy.advance),
        throwsFormatException,
      );
      expect(b.encode(), before);
    },
  );
  test(
    'deleting all personal records has explicit keep-cash or remove-cash behavior',
    () {
      for (final keep in [false, true]) {
        final b = make();
        b.recordPayment('a', [m], 35000);
        b.recordPayment('b', [m], 5000);
        b.deleteMember('a', keepCash: keep);
        expect(b.members.any((p) => p.id == 'a'), false);
        expect(b.entries.any((e) => e.member == 'a'), false);
        expect(b.encode().contains('عضو أول'), false);
        expect(b.received, 5000);
        expect(b.balance, keep ? 50000 : 15000);
        expect(Ledger.decode(b.encode()).balance, b.balance);
      }
    },
  );
  test(
    'reset one month preserves expenses and receipts allocated elsewhere',
    () {
      final b = make();
      b.recordPayment('a', [m], 35000, policy: ExcessPolicy.advance);
      b.entries.add(Entry('expense', 2500, DateTime.now(), note: 'مصروف'));
      b.clearCollections(m);
      expect(b.credited('a', m), 0);
      expect(b.credited('a', m + 1), 15000);
      expect(b.balance, 22500);
      expect(b.spent, 2500);
      expect(b.remaining(b.person('a'), m), 20000);
    },
  );
  test(
    'copy clones names and current agreements without receipts or balances',
    () {
      final b = make();
      b.setMemberAmount('a', m, 50000);
      b.collect('a', [m]);
      final n = Notebook(groups: [QattaGroup('g', b)]),
          copy = n.copyGroup('g', 'نسخة');
      expect(copy.current.balance, 0);
      expect(copy.current.entries, isEmpty);
      expect(copy.current.members.first.id, isNot('a'));
      expect(copy.current.members.first.name, 'عضو أول');
      expect(copy.current.amountFor(copy.current.members.first, m), 50000);
      expect(b.balance, 60000);
    },
  );
  test(
    'renewal preserves archived cycle, residual debts and advance cash exactly once',
    () {
      final b = make();
      b.recordPayment('a', [m - 2], 5000);
      b.recordPayment('a', [m], 35000, policy: ExcessPolicy.advance);
      final n = Notebook(groups: [QattaGroup('g', b)]), before = b.encode();
      n.renew('g', carryBalance: true, carryDues: true);
      final g = n.group('g'), p = g.current.members.first;
      expect(g.history.single.encode(), before);
      expect(g.current.balance, b.balance);
      expect(g.current.received, 0);
      expect(g.current.remaining(p, m - 2), 15000);
      expect(g.current.remaining(p, m), 0);
      expect(g.current.credited(p.id, m + 1), 15000);
      expect(g.current.remaining(p, m + 1), 5000);
      expect(Notebook.decode(n.encode()).group('g').current.balance, b.balance);
      final transferred = g.current.entries.firstWhere((e) => e.month == m + 1);
      g.current.removeEntry(transferred.id);
      expect(g.current.balance, b.balance - 15000);
    },
  );
  test(
    'renew with no carry is empty and requires future credit to be preserved',
    () {
      final n = Notebook(
        groups: [
          QattaGroup('g', make()..collect('a', [m])),
        ],
      );
      n.renew('g', carryBalance: false, carryDues: false);
      expect(n.group('g').current.balance, 0);
      expect(n.group('g').current.received, 0);
      final next = Notebook(
        groups: [
          QattaGroup(
            'g',
            make()
              ..recordPayment('a', [m], 30000, policy: ExcessPolicy.advance),
          ),
        ],
      );
      final before = next.encode();
      expect(
        () => next.renew('g', carryBalance: false, carryDues: true),
        throwsFormatException,
      );
      expect(next.encode(), before);
    },
  );
  test('recovery snapshots are bounded and excluded from export', () {
    final n = Notebook(groups: [QattaGroup('g', make())]);
    n.checkpoint('قبل الحذف');
    n.groups.clear();
    final loaded = Notebook.decode(n.encode());
    expect(loaded.groups, isEmpty);
    expect(Notebook.decode(loaded.recovery!.data).groups.length, 1);
    expect(Notebook.decode(n.encode(withRecovery: false)).recovery, isNull);
    n.checkpoint('تعديل ثانٍ');
    expect(Notebook.decode(n.recovery!.data).recovery, isNull);
  });
  test(
    'payment index follows edits, removal and additions of equal length',
    () {
      final b = make();
      b.recordPayment('a', [m], 10000);
      expect(b.credited('a', m), 10000);
      b.entries[0] = Entry(
        'replace',
        5000,
        DateTime.now(),
        member: 'a',
        month: m,
      );
      expect(b.credited('a', m), 5000);
      b.entries.removeWhere((e) => e.id == 'replace');
      b.entries.add(Entry('new', 15000, DateTime.now(), member: 'a', month: m));
      expect(b.credited('a', m), 15000);
    },
  );
  test(
    'removing carried credit changes cash only when that cash was carried',
    () {
      for (final carry in [false, true]) {
        final n = Notebook(
          groups: [
            QattaGroup('g', make()..collect('a', [m])),
          ],
        );
        n.renew('g', carryBalance: carry, carryDues: true);
        final b = n.group('g').current,
            before = b.balance,
            e = b.entries.single;
        b.removeEntry(e.id);
        expect(b.balance, carry ? before - e.amount : before);
      }
    },
  );
}
