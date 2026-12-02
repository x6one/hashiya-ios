import 'dart:convert';
import 'dart:collection';
import 'dart:math';

int monthOf(DateTime d) => d.year * 12 + d.month - 1;
int get thisMonth => monthOf(DateTime.now());
const months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];
String ar(Object n) => '$n'.replaceAllMapped(
  RegExp('[0-9]'),
  (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)],
);
String monthLabel(int m) => '${months[m % 12]} ${ar(m ~/ 12)}';
String cash(int n) =>
    '${n < 0 ? '−' : ''}${ar(n.abs() ~/ 100)}${n % 100 == 0 ? '' : '٫${ar((n.abs() % 100).toString().padLeft(2, '0'))}'}';
int? parseCash(String raw) {
  var s = raw
      .trim()
      .replaceAll('٫', '.')
      .replaceAllMapped(
        RegExp('[٠-٩]'),
        (m) => '٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!).toString(),
      );
  if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(s)) return null;
  final p = s.split('.');
  return int.parse(p.first) * 100 +
      (p.length == 2 ? int.parse(p.last.padRight(2, '0')) : 0);
}

String newId() => List.generate(
  16,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();
void require(bool ok) {
  if (!ok) throw const FormatException('بيانات غير صالحة');
}

const maxAmount = 99999999999;

class Member {
  Member(
    this.id,
    this.name,
    this.start, [
    this.last,
    Set<int>? extraDue,
    Set<int>? excluded,
  ]) : extraDue = extraDue ?? {},
       excluded = excluded ?? {};
  final String id;
  String name;
  int start;
  int? last;
  final Set<int> extraDue, excluded;
  final Map<int, int> rates = {}, overrides = {}, charges = {};
  bool active(int m) => start <= m && (last == null || m <= last!);
  Map<String, dynamic> json() => {
    'id': id,
    'name': name,
    'start': start,
    'last': last,
    'extraDue': extraDue.toList()..sort(),
    'excluded': excluded.toList()..sort(),
    'rates': stringKeys(rates),
    'overrides': stringKeys(overrides),
    'charges': stringKeys(charges),
  };
  factory Member.read(Map j) =>
      Member(
          j['id'],
          j['name'],
          j['start'],
          j['last'],
          Set<int>.from(j['extraDue'] ?? []),
          Set<int>.from(j['excluded'] ?? []),
        )
        ..rates.addAll(readRates(j['rates']))
        ..overrides.addAll(readRates(j['overrides']))
        ..charges.addAll(readRates(j['charges']));
}

Map<String, int> stringKeys(Map<int, int> values) =>
    values.map((k, v) => MapEntry('$k', v));
Map<int, int> readRates(dynamic values) => {
  for (final e in ((values ?? {}) as Map).entries)
    int.parse(e.key): e.value as int,
};

class Entry {
  Entry(
    this.id,
    this.amount,
    this.at, {
    this.member,
    this.month,
    this.note = '',
    String? kind,
    this.cashLinked = true,
  }) : kind = kind ?? (member == null ? 'expense' : 'receipt');
  final String id, note, kind;
  final bool cashLinked;
  final String? member;
  final int amount;
  final int? month;
  final DateTime at;
  bool get expense => kind == 'expense';
  bool get adjustment => kind == 'adjustment';
  bool get transferred => kind == 'credit';
  bool get extra => kind == 'extra';
  bool get receipt => kind == 'receipt' || extra;
  Map<String, dynamic> json() => {
    'id': id,
    'amount': amount,
    'at': at.toUtc().toIso8601String(),
    'member': member,
    'month': month,
    'note': note,
    'kind': kind,
    'cashLinked': cashLinked,
  };
  factory Entry.read(Map j) => Entry(
    j['id'],
    j['amount'],
    DateTime.parse(j['at']).toLocal(),
    member: j['member'],
    month: j['month'],
    note: j['note'] ?? '',
    kind: j['kind'],
    cashLinked: j['cashLinked'] ?? true,
  );
}

enum ExcessPolicy { extra, advance }

class Ledger {
  Ledger(
    this.name,
    this.opening,
    this.rates, {
    List<Member>? members,
    List<Entry>? entries,
  }) : members = members ?? [],
       _entries = _EntryList(entries ?? []);
  String name;
  int opening;
  final Map<int, int> rates;
  final List<Member> members;
  final _EntryList _entries;
  List<Entry> get entries => _entries;
  int _indexedRevision = -1;
  final Map<String, Map<int, List<Entry>>> _paymentIndex = {};
  void _indexPayments() {
    if (_indexedRevision == _entries.revision) return;
    _paymentIndex.clear();
    for (final e in entries) {
      if (e.member != null && !e.extra) {
        (_paymentIndex[e.member!] ??= {})
            .putIfAbsent(e.month!, () => [])
            .add(e);
      }
    }
    _indexedRevision = _entries.revision;
  }

  int get trackingStart => rates.keys.reduce(min);
  int get first =>
      members.fold(trackingStart, (first, p) => p.extraDue.fold(first, min));
  int rate(int m) {
    final known = rates.keys.where((k) => k <= m);
    return rates[known.isEmpty ? trackingStart : known.reduce(max)]!;
  }

  int amountFor(Member p, int m) {
    if (p.charges.containsKey(m)) return p.charges[m]!;
    if (p.overrides.containsKey(m)) return p.overrides[m]!;
    final custom = personalRate(p, m);
    return custom == null || custom == 0 ? rate(m) : custom;
  }

  int? personalRate(Member p, int m) {
    final keys = p.rates.keys.where((k) => k <= m);
    return keys.isEmpty ? null : p.rates[keys.reduce(max)];
  }

  bool isDue(Member p, int m) =>
      (p.active(m) && !p.excluded.contains(m)) || p.extraDue.contains(m);
  Member person(String id) => members.firstWhere((p) => p.id == id);
  Iterable<Entry> payments(String id, int m) {
    _indexPayments();
    return _paymentIndex[id]?[m] ?? const <Entry>[];
  }

  int credited(String id, int m) =>
      payments(id, m).fold(0, (sum, e) => sum + e.amount);
  int remaining(Member p, int m) =>
      isDue(p, m) ? max(0, amountFor(p, m) - credited(p.id, m)) : 0;
  bool settled(Member p, int m) => isDue(p, m) && remaining(p, m) == 0;
  // Compatibility summary for a fully settled month. Partial payments are separate records.
  Entry? paid(String id, int m) {
    final p = person(id), all = payments(id, m).toList();
    if (all.isEmpty || !settled(p, m)) return null;
    all.sort((a, b) => a.at.compareTo(b.at));
    return Entry(
      all.last.id,
      credited(id, m),
      all.last.at,
      member: id,
      month: m,
      kind: all.last.kind,
    );
  }

  int get received =>
      entries.where((e) => e.receipt).fold(0, (s, e) => s + e.amount);
  int get spent =>
      entries.where((e) => e.expense).fold(0, (s, e) => s + e.amount);
  int get adjustments =>
      entries.where((e) => e.adjustment).fold(0, (s, e) => s + e.amount);
  int get balance => opening + received - spent + adjustments;
  int collected(int m) =>
      entries.where((e) => e.month == m).fold(0, (s, e) => s + e.amount);
  int extras(int m) => entries
      .where((e) => e.month == m && e.extra)
      .fold(0, (s, e) => s + e.amount);
  int expected(int m) =>
      members.where((p) => isDue(p, m)).fold(0, (s, p) => s + amountFor(p, m));
  int remainingTotal(int m) => members.fold(0, (s, p) => s + remaining(p, m));
  List<int> outstanding(Member p, int until) => [
    for (
      int m = p.extraDue.fold(p.start, min);
      m <= min(until, p.last ?? until);
      m++
    )
      if (remaining(p, m) > 0) m,
  ];
  int dueTotal(Member p, int until) =>
      outstanding(p, until).fold(0, (s, m) => s + remaining(p, m));
  void collect(String id, Iterable<int> selected) {
    final p = person(id), keys = selected.toSet();
    require(
      keys.isNotEmpty &&
          keys.every((m) => m <= thisMonth && remaining(p, m) > 0),
    );
    recordPayment(id, keys, keys.fold(0, (s, m) => s + remaining(p, m)));
  }

  /// Validate a complete allocation before adding any receipt or frozen charge.
  List<String> recordPayment(
    String id,
    Iterable<int> selected,
    int amount, {
    ExcessPolicy policy = ExcessPolicy.extra,
  }) {
    final p = person(id), keys = selected.toSet().toList()..sort();
    require(
      amount > 0 &&
          amount <= maxAmount &&
          keys.isNotEmpty &&
          keys.every((m) => validMonth(m) && m <= thisMonth && isDue(p, m)),
    );
    final pending = <Entry>[], freeze = <int, int>{};
    final now = DateTime.now();
    var left = amount;
    void allocate(int m) {
      final available = remaining(p, m);
      if (available <= 0 || left <= 0) return;
      final part = min(left, available);
      freeze[m] = amountFor(p, m);
      pending.add(Entry(newId(), part, now, member: id, month: m));
      left -= part;
    }

    for (final m in keys) {
      allocate(m);
    }
    if (left > 0 && policy == ExcessPolicy.advance) {
      require(p.active(thisMonth));
      for (
        int m = max(thisMonth + 1, keys.last + 1);
        left > 0 && m <= 2100 * 12 + 11;
        m++
      ) {
        if (!p.active(m)) break;
        if (isDue(p, m)) allocate(m);
      }
      require(left == 0);
    } else if (left > 0) {
      pending.add(
        Entry(
          newId(),
          left,
          now,
          member: id,
          month: keys.last,
          kind: 'extra',
          note: 'مساهمة إضافية',
        ),
      );
    }
    require(pending.isNotEmpty);
    p.charges.addAll(freeze);
    entries.addAll(pending);
    return pending.map((e) => e.id).toList();
  }

  void setMemberAmount(
    String id,
    int from,
    int amount, {
    bool onlyMonth = false,
  }) {
    require(validMonth(from) && amount > 0 && amount <= maxAmount);
    final p = person(id);
    if (onlyMonth) {
      require(credited(id, from) == 0);
      p.charges.remove(from);
      p.overrides[from] = amount;
    } else {
      p.rates[from] = amount;
    }
  }

  void setDueMonths(String id, int year, Set<int> selected) {
    final p = person(id), firstMonth = year * 12;
    final end = min(firstMonth + 11, min(thisMonth, p.last ?? thisMonth));
    require(
      year >= 2000 &&
          year <= thisMonth ~/ 12 &&
          selected.every((m) => m >= firstMonth && m <= end),
    );
    for (int m = firstMonth; m <= end; m++) {
      if (credited(id, m) > 0) continue;
      if (p.active(m)) {
        if (selected.contains(m)) {
          p.excluded.remove(m);
        } else {
          p.excluded.add(m);
        }
      } else if (selected.contains(m)) {
        p.extraDue.add(m);
      } else {
        p.extraDue.remove(m);
      }
    }
  }

  void deleteMember(String id, {required bool keepCash}) {
    person(id);
    final cash = entries
        .where((e) => e.member == id && e.receipt)
        .fold<int>(0, (s, e) => s + e.amount);
    final linkedCredit = entries
        .where((e) => e.member == id && e.transferred && e.cashLinked)
        .fold<int>(0, (sum, e) => sum + e.amount);
    entries.removeWhere((e) => e.member == id);
    members.removeWhere((p) => p.id == id);
    if (!keepCash && linkedCredit > 0) {
      entries.add(
        Entry(
          newId(),
          -linkedCredit,
          DateTime.now(),
          kind: 'adjustment',
          note: 'إزالة سداد مرحّل لعضو محذوف',
        ),
      );
    }
    if (keepCash && cash != 0) {
      entries.add(
        Entry(
          newId(),
          cash,
          DateTime.now(),
          kind: 'adjustment',
          note: 'تسوية رصيد بعد حذف عضو',
        ),
      );
    }
  }

  void removeEntry(String id) {
    final e = entries.firstWhere((e) => e.id == id);
    entries.removeWhere((v) => v.id == id);
    if (e.transferred && e.cashLinked) {
      entries.add(
        Entry(
          newId(),
          -e.amount,
          DateTime.now(),
          kind: 'adjustment',
          note: 'عكس سداد مرحّل',
        ),
      );
    }
  }

  void clearCollections(int month) {
    require(validMonth(month));
    for (final id
        in entries.where((e) => e.month == month).map((e) => e.id).toList()) {
      removeEntry(id);
    }
  }

  Map<String, dynamic> json() => {
    'format': 'daftar-qatta',
    'version': 3,
    'name': name,
    'opening': opening,
    'rates': stringKeys(rates),
    'members': members.map((p) => p.json()).toList(),
    'entries': entries.map((e) => e.json()).toList(),
  };
  String encode() => jsonEncode(json());
  static Ledger decode(String raw) => read(jsonDecode(raw));
  static Ledger read(dynamic j) {
    require(
      j is Map &&
          j['format'] == 'daftar-qatta' &&
          [1, 2, 3].contains(j['version']),
    );
    final b = Ledger(
      j['name'],
      j['opening'],
      readRates(j['rates']),
      members: [for (final p in j['members']) Member.read(p)],
      entries: [for (final e in j['entries']) Entry.read(e)],
    );
    require(
      validText(b.name) && b.opening.abs() <= maxAmount && b.rates.isNotEmpty,
    );
    final ids = <String>{};
    for (final p in b.members) {
      require(
        validText(p.name) &&
            p.id.isNotEmpty &&
            ids.add(p.id) &&
            validMonth(p.start) &&
            p.start >= b.trackingStart &&
            (p.last == null || (validMonth(p.last!) && p.last! >= p.start - 1)),
      );
      require(
        p.extraDue.every(
          (m) =>
              validMonth(m) && m < p.start && (p.last == null || m <= p.last!),
        ),
      );
      require(p.excluded.every((m) => validMonth(m) && p.active(m)));
    }
    final entryIds = <String>{}, legacyPairs = <String>{};
    for (final e in b.entries) {
      require(
        e.id.isNotEmpty &&
            entryIds.add(e.id) &&
            e.amount != 0 &&
            e.amount.abs() <= maxAmount &&
            e.at.year >= 2000 &&
            e.at.year <= 2100,
      );
      if (e.expense || e.adjustment) {
        require(
          e.member == null &&
              e.month == null &&
              validText(e.note) &&
              (e.adjustment || e.amount > 0),
        );
      } else {
        require(
          ['receipt', 'extra', 'credit'].contains(e.kind) &&
              e.amount > 0 &&
              ids.contains(e.member) &&
              e.month != null &&
              validMonth(e.month!) &&
              b.isDue(b.person(e.member!), e.month!),
        );
        if (j['version'] != 3) {
          require(legacyPairs.add('${e.member}/${e.month}'));
          b.person(e.member!).charges[e.month!] = e.amount;
        }
      }
    }
    for (final map in [
      b.rates,
      ...b.members.expand((p) => [p.overrides, p.charges]),
    ]) {
      require(
        map.entries.every(
          (e) => validMonth(e.key) && e.value > 0 && e.value <= maxAmount,
        ),
      );
    }
    for (final p in b.members) {
      require(
        p.rates.entries.every(
          (e) => validMonth(e.key) && e.value >= 0 && e.value <= maxAmount,
        ),
      );
      for (final m
          in b.entries
              .where((e) => e.member == p.id && !e.extra)
              .map((e) => e.month!)
              .toSet()) {
        require(b.credited(p.id, m) <= b.amountFor(p, m));
      }
    }
    return b;
  }
}

bool validMonth(int m) => m >= 2000 * 12 && m <= 2100 * 12 + 11;
bool validText(String s) => s.trim().isNotEmpty && s.length <= 120;

// Tracks every public list mutation so cached month lookups never go stale.
class _EntryList extends ListBase<Entry> {
  _EntryList(Iterable<Entry> values) : _values = List.of(values);
  final List<Entry> _values;
  int revision = 0;
  @override
  int get length => _values.length;
  @override
  set length(int value) {
    _values.length = value;
    revision++;
  }

  @override
  Entry operator [](int index) => _values[index];
  @override
  void operator []=(int index, Entry value) {
    _values[index] = value;
    revision++;
  }

  @override
  void add(Entry value) {
    _values.add(value);
    revision++;
  }

  @override
  void addAll(Iterable<Entry> values) {
    _values.addAll(values);
    revision++;
  }

  @override
  void insert(int index, Entry value) {
    _values.insert(index, value);
    revision++;
  }

  @override
  void insertAll(int index, Iterable<Entry> values) {
    _values.insertAll(index, values);
    revision++;
  }

  @override
  Entry removeAt(int index) {
    final value = _values.removeAt(index);
    revision++;
    return value;
  }

  @override
  void removeWhere(bool Function(Entry) test) {
    _values.removeWhere(test);
    revision++;
  }

  @override
  void retainWhere(bool Function(Entry) test) {
    _values.retainWhere(test);
    revision++;
  }

  @override
  void clear() {
    _values.clear();
    revision++;
  }
}
