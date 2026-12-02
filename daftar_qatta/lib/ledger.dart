import 'dart:convert';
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
  final Set<int> extraDue;
  final Set<int> excluded;
  bool active(int m) => start <= m && (last == null || m <= last!);
  Map<String, dynamic> json() => {
    'id': id,
    'name': name,
    'start': start,
    'last': last,
    'extraDue': extraDue.toList()..sort(),
    'excluded': excluded.toList()..sort(),
  };
  factory Member.read(Map j) => Member(
    j['id'],
    j['name'],
    j['start'],
    j['last'],
    Set<int>.from(j['extraDue'] ?? []),
    Set<int>.from(j['excluded'] ?? []),
  );
}

class Entry {
  Entry(
    this.id,
    this.amount,
    this.at, {
    this.member,
    this.month,
    this.note = '',
  });
  final String id, note;
  final String? member;
  final int amount;
  final int? month;
  final DateTime at;
  bool get expense => member == null;
  Map<String, dynamic> json() => {
    'id': id,
    'amount': amount,
    'at': at.toUtc().toIso8601String(),
    'member': member,
    'month': month,
    'note': note,
  };
  factory Entry.read(Map j) => Entry(
    j['id'],
    j['amount'],
    DateTime.parse(j['at']).toLocal(),
    member: j['member'],
    month: j['month'],
    note: j['note'],
  );
}

class Ledger {
  Ledger(
    this.name,
    this.opening,
    this.rates, {
    List<Member>? members,
    List<Entry>? entries,
  }) : members = members ?? [],
       entries = entries ?? [];
  String name;
  int opening;
  final Map<int, int> rates;
  final List<Member> members;
  final List<Entry> entries;
  int get trackingStart => rates.keys.reduce(min);
  int get first =>
      members.fold(trackingStart, (first, p) => p.extraDue.fold(first, min));
  int rate(int m) {
    final known = rates.keys.where((k) => k <= m);
    return rates[known.isEmpty ? trackingStart : known.reduce(max)]!;
  }

  bool isDue(Member p, int m) =>
      (p.active(m) && !p.excluded.contains(m)) || p.extraDue.contains(m);
  Member person(String id) => members.firstWhere((p) => p.id == id);
  Entry? paid(String id, int m) =>
      entries.where((e) => e.member == id && e.month == m).firstOrNull;
  int get received =>
      entries.where((e) => !e.expense).fold(0, (s, e) => s + e.amount);
  int get spent =>
      entries.where((e) => e.expense).fold(0, (s, e) => s + e.amount);
  int get balance => opening + received - spent;
  int collected(int m) =>
      entries.where((e) => e.month == m).fold(0, (s, e) => s + e.amount);
  int expected(int m) => members
      .where((p) => isDue(p, m))
      .fold(0, (s, p) => s + (paid(p.id, m)?.amount ?? rate(m)));
  List<int> outstanding(Member p, int until) => [
    for (
      int m = p.extraDue.fold(p.start, min);
      m <= min(until, p.last ?? until);
      m++
    )
      if (isDue(p, m) && paid(p.id, m) == null) m,
  ];
  void collect(String id, Iterable<int> selected) {
    final p = person(id);
    final keys = selected.toSet();
    require(
      keys.isNotEmpty &&
          keys.every(
            (m) => isDue(p, m) && m <= thisMonth && paid(id, m) == null,
          ),
    );
    for (final m in keys) {
      entries.add(
        Entry(newId(), rate(m), DateTime.now(), member: id, month: m),
      );
    }
  }

  void setDueMonths(String id, int year, Set<int> selected) {
    final p = person(id);
    final firstMonth = year * 12;
    final end = min(firstMonth + 11, min(thisMonth, p.last ?? thisMonth));
    require(year >= 2000 && year <= thisMonth ~/ 12);
    require(selected.every((m) => m >= firstMonth && m <= end));
    for (int m = firstMonth; m <= end; m++) {
      if (paid(id, m) != null) continue;
      if (p.active(m)) {
        if (selected.contains(m)) {
          p.excluded.remove(m);
        } else {
          p.excluded.add(m);
        }
      } else {
        if (selected.contains(m)) {
          p.extraDue.add(m);
        } else {
          p.extraDue.remove(m);
        }
      }
    }
  }

  String encode() => jsonEncode({
    'format': 'daftar-qatta',
    'version': 2,
    'name': name,
    'opening': opening,
    'rates': rates.map((k, v) => MapEntry('$k', v)),
    'members': members.map((p) => p.json()).toList(),
    'entries': entries.map((p) => p.json()).toList(),
  });
  static Ledger decode(String raw) {
    final j = jsonDecode(raw);
    require(
      j is Map &&
          j['format'] == 'daftar-qatta' &&
          (j['version'] == 1 || j['version'] == 2),
    );
    final l = Ledger(
      j['name'],
      j['opening'],
      {
        for (final k in (j['rates'] as Map).entries)
          int.parse(k.key): k.value as int,
      },
      members: [for (final p in j['members']) Member.read(p)],
      entries: [for (final e in j['entries']) Entry.read(e)],
    );
    bool validText(String s) => s.trim().isNotEmpty && s.length <= 120;
    bool validMonth(int m) => m >= 2000 * 12 && m <= 2100 * 12 + 11;
    require(
      validText(l.name) &&
          l.opening >= 0 &&
          l.opening <= maxAmount &&
          l.rates.isNotEmpty,
    );
    require(
      l.rates.entries.every(
        (r) => validMonth(r.key) && r.value > 0 && r.value <= maxAmount,
      ),
    );
    final ids = <String>{};
    for (final p in l.members) {
      require(
        validText(p.name) &&
            p.id.isNotEmpty &&
            ids.add(p.id) &&
            p.start >= l.trackingStart &&
            validMonth(p.start) &&
            (p.last == null || (validMonth(p.last!) && p.last! >= p.start - 1)),
      );
    }
    for (final p in l.members) {
      require(
        p.extraDue.every(
          (m) =>
              validMonth(m) && m < p.start && (p.last == null || m <= p.last!),
        ),
      );
      require(p.excluded.every((m) => validMonth(m) && p.active(m)));
    }
    final pairs = <String>{}, entryIds = <String>{};
    for (final e in l.entries) {
      require(
        e.id.isNotEmpty &&
            entryIds.add(e.id) &&
            e.amount > 0 &&
            e.amount <= maxAmount,
      );
      if (e.expense) {
        require(e.month == null && validText(e.note));
      } else {
        require(
          ids.contains(e.member) &&
              e.month != null &&
              validMonth(e.month!) &&
              l.isDue(l.person(e.member!), e.month!) &&
              pairs.add('${e.member}/${e.month}'),
        );
      }
    }
    return l;
  }
}
