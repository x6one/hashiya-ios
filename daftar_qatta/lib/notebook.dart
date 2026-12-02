import 'dart:convert';
import 'ledger.dart';

class QattaGroup {
  QattaGroup(this.id, this.current, {List<Ledger>? history})
    : history = history ?? [];
  final String id;
  Ledger current;
  final List<Ledger> history;
  Map<String, dynamic> json() => {
    'id': id,
    'current': current.json(),
    'history': history.map((b) => b.json()).toList(),
  };
  factory QattaGroup.read(Map j) => QattaGroup(
    j['id'],
    Ledger.read(j['current']),
    history: [for (final b in j['history'] ?? []) Ledger.read(b)],
  );
}

class RecoveryPoint {
  RecoveryPoint(this.label, this.at, this.data);
  final String label, data;
  final DateTime at;
  Map<String, dynamic> json() => {
    'label': label,
    'at': at.toUtc().toIso8601String(),
    'data': data,
  };
  factory RecoveryPoint.read(Map j) =>
      RecoveryPoint(j['label'], DateTime.parse(j['at']).toLocal(), j['data']);
}

class Notebook {
  Notebook({List<QattaGroup>? groups, this.recovery}) : groups = groups ?? [];
  final List<QattaGroup> groups;
  RecoveryPoint? recovery;
  QattaGroup group(String id) => groups.firstWhere((g) => g.id == id);
  Map<String, dynamic> json({bool withRecovery = true}) => {
    'format': 'daftar-qatta-notebook',
    'version': 1,
    'groups': groups.map((g) => g.json()).toList(),
    if (withRecovery && recovery != null) 'recovery': recovery!.json(),
  };
  String encode({bool withRecovery = true}) =>
      jsonEncode(json(withRecovery: withRecovery));
  void checkpoint(String label) => recovery = RecoveryPoint(
    label.length > 120 ? label.substring(0, 120) : label,
    DateTime.now(),
    encode(withRecovery: false),
  );
  static Notebook decode(String raw, {bool allowRecovery = true}) {
    final j = jsonDecode(raw);
    require(j is Map);
    if (j['format'] == 'daftar-qatta') {
      return Notebook(groups: [QattaGroup(newId(), Ledger.read(j))]);
    }
    require(
      j['format'] == 'daftar-qatta-notebook' &&
          j['version'] == 1 &&
          j['groups'] is List,
    );
    final n = Notebook(
          groups: [for (final g in j['groups']) QattaGroup.read(g)],
        ),
        ids = <String>{};
    require(n.groups.every((g) => g.id.isNotEmpty && ids.add(g.id)));
    if (j['recovery'] != null) {
      require(allowRecovery);
      n.recovery = RecoveryPoint.read(j['recovery']);
      final backup = decode(n.recovery!.data, allowRecovery: false);
      require(backup.recovery == null && validText(n.recovery!.label));
    }
    return n;
  }

  QattaGroup copyGroup(String id, String name) {
    require(validText(name));
    final source = group(id).current, m = thisMonth;
    final book = Ledger(name, 0, {m: source.rate(m)});
    for (final p in source.members.where((p) => p.active(m))) {
      book.members.add(
        Member(newId(), p.name, m)
          ..rates.addAll(
            source.personalRate(p, m) == null
                ? {}
                : {m: source.personalRate(p, m)!},
          ),
      );
    }
    final g = QattaGroup(newId(), book);
    groups.add(g);
    return g;
  }

  void renew(String id, {required bool carryBalance, required bool carryDues}) {
    final g = group(id), old = g.current, m = thisMonth;
    final future = old.entries
        .where((e) => e.member != null && !e.extra && e.month! >= m + 1)
        .toList();
    require(carryBalance || future.isEmpty);
    checkpoint('قبل تجديد القطّة');
    final next = Ledger(old.name, carryBalance ? old.balance : 0, {
      m: old.rate(m),
    });
    for (final p in old.members) {
      final dues = old.outstanding(p, m - 1);
      if (!p.active(m) &&
          (!carryDues || dues.isEmpty) &&
          !future.any((e) => e.member == p.id)) {
        continue;
      }
      final np = Member(newId(), p.name, m, p.active(m) ? p.last : m - 1)
        ..rates.addAll(
          old.personalRate(p, m) == null ? {} : {m: old.personalRate(p, m)!},
        );
      // Keep future month-specific agreements and the original obligation for credits.
      np.overrides.addAll(
        Map.fromEntries(p.overrides.entries.where((e) => e.key >= m)),
      );
      np.rates.addAll(Map.fromEntries(p.rates.entries.where((e) => e.key > m)));
      if (carryDues) {
        for (final month in dues) {
          np.extraDue.add(month);
          np.overrides[month] = old.remaining(p, month);
        }
      }
      next.members.add(np);
      for (final e in future.where((e) => e.member == p.id)) {
        np.charges[e.month!] = old.amountFor(p, e.month!);
        next.entries.add(
          Entry(
            newId(),
            e.amount,
            e.at,
            member: np.id,
            month: e.month,
            kind: 'credit',
            note: 'دفعة مقدّمة مرحّلة من دورة سابقة',
          ),
        );
      }
      // Current month already settled/partial stays settled/partial after renewal.
      // Carrying current receipts as credit prevents asking for the same money again.
      final current = old.credited(p.id, m);
      if (carryDues && current > 0) {
        np.charges[m] = old.amountFor(p, m);
        next.entries.add(
          Entry(
            newId(),
            current,
            old.payments(p.id, m).last.at,
            member: np.id,
            month: m,
            kind: 'credit',
            note: 'سداد الشهر مرحّل من الدورة السابقة',
            cashLinked: carryBalance,
          ),
        );
      }
    }
    Ledger.decode(next.encode());
    g.history.add(Ledger.decode(old.encode()));
    g.current = next;
  }

  void importGroups(Notebook incoming) {
    for (final g in incoming.groups) {
      groups.add(
        QattaGroup(
          newId(),
          Ledger.decode(g.current.encode()),
          history: [for (final b in g.history) Ledger.decode(b.encode())],
        ),
      );
    }
  }
}
