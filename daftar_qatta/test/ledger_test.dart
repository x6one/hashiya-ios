import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:daftar_qatta/ledger.dart';

void main() {
  final m = thisMonth;
  Ledger sample() => Ledger(
    'مجموعة اختبار',
    10000,
    {m - 2: 5000},
    members: [Member('1', 'عضو تجريبي', m - 2), Member('2', 'عضو إضافي', m)],
  );
  test(
    'separate month allocations from cash on hand and maintain settled amounts',
    () {
      final b = sample()..collect('1', [m - 2, m]);
      expect(b.collected(m - 1), 0);
      expect(b.collected(m), 5000);
      b.rates[m] = 6500;
      expect(b.expected(m), 11500);
      b.entries.add(Entry('expense', 1200, DateTime.now(), note: 'مصروف'));
      expect(b.balance, 18800);
      expect(b.spent, 1200);
      expect(b.outstanding(b.members.first, m), [m - 1]);
      expect(Ledger.decode(b.encode()).balance, 18800);
    },
  );
  test('duplicate or out-of-period allocations are rejected atomically', () {
    final b = sample()..collect('1', [m]);
    for (final batch in [
      [m - 1, m],
      [m - 3],
      [m + 1],
    ]) {
      expect(() => b.collect('1', batch), throwsFormatException);
    }
    expect(b.entries.length, 1);
    b.members.first.last = m;
    expect(b.expected(m + 1), 5000);
  });
  test(
    'archived members may pay arrears and joined dates scope old balances',
    () {
      final b = sample();
      b.members.first.last = m - 1;
      expect(b.expected(m), 5000);
      expect(b.expected(m - 1), 5000);
      b.collect('1', [m - 2, m - 1]);
      expect(b.balance, 20000);
      expect(() => b.collect('1', [m]), throwsFormatException);
    },
  );
  test('reject bad backups and duplicate entries', () {
    final b = sample()..collect('1', [m]);
    final j = jsonDecode(b.encode());
    j['entries'].add(j['entries'][0]);
    expect(() => Ledger.decode(jsonEncode(j)), throwsFormatException);
    j['entries'] = [];
    j['rates'] = {};
    expect(() => Ledger.decode(jsonEncode(j)), throwsFormatException);
  });
  test('Arabic decimal money stays exact', () {
    expect(parseCash('١٢٫٠٥'), 1205);
    expect(cash(1205), '١٢٫٠٥');
    expect(cash(-5), '−٠٫٠٥');
    expect(parseCash('0.001'), isNull);
    expect(parseCash('-1'), isNull);
    expect(parseCash('0'), 0);
  });
  test(
    'old backups migrate without changing receipts or outstanding months',
    () {
      final b = sample()..collect('1', [m]);
      final data = jsonDecode(b.encode()) as Map;
      data['version'] = 1;
      for (final p in data['members']) {
        p.remove('extraDue');
        p.remove('excluded');
      }
      final loaded = Ledger.decode(jsonEncode(data));
      expect(loaded.balance, b.balance);
      expect(loaded.outstanding(loaded.members.first, m), [m - 2, m - 1]);
      expect(jsonDecode(loaded.encode())['version'], 3);
    },
  );
  test(
    'historical selection crosses years without fabricating cash receipts',
    () {
      final b = Ledger(
        'دفتر',
        15000,
        {m: 10000},
        members: [Member('1', 'عضو', m)],
      );
      final lastYear = m ~/ 12 - 1;
      final past = {lastYear * 12 + 2, lastYear * 12 + 8};
      b.setDueMonths('1', lastYear, past);
      expect(b.balance, 15000);
      expect(b.received, 0);
      expect(b.outstanding(b.members.first, m), [...past, m]);
      expect(b.first, past.first);
      expect(b.expected(past.first), 10000);
      b.collect('1', past);
      expect(b.balance, 35000);
      b.setDueMonths('1', lastYear, {});
      expect(b.paid('1', past.first), isNotNull);
      expect(Ledger.decode(b.encode()).balance, 35000);
    },
  );
  test('deselecting a due month changes obligations and preserves cash', () {
    final b = sample();
    b.setDueMonths('1', m ~/ 12, {
      for (int n = m - 2; n <= m; n++)
        if (n ~/ 12 == m ~/ 12 && n != m) n,
    });
    expect(b.isDue(b.members.first, m), false);
    expect(b.expected(m), 5000);
    expect(b.balance, 10000);
    expect(() => b.collect('1', [m]), throwsFormatException);
    final restored = Ledger.decode(b.encode());
    expect(restored.isDue(restored.members.first, m), false);
  });
}
