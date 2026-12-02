import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'design.dart';
import 'ledger.dart';

class MemberHistory extends StatefulWidget {
  const MemberHistory({
    super.key,
    required this.id,
    required this.readBook,
    required this.changes,
  });
  final String id;
  final Ledger Function() readBook;
  final ValueListenable<int> changes;
  @override
  State<MemberHistory> createState() => _MemberHistoryState();
}

class _MemberHistoryState extends State<MemberHistory> {
  int year = thisMonth ~/ 12;
  int filter = 0;
  Future<void> pickYear() async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اختر السنة'),
        content: SizedBox(
          width: 310,
          height: 330,
          child: YearPicker(
            firstDate: DateTime(2000),
            lastDate: DateTime(lastYear, 12, 31),
            selectedDate: DateTime(year),
            onChanged: (date) => Navigator.pop(ctx, date.year),
          ),
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => year = chosen);
  }

  int get lastYear => widget
      .readBook()
      .entries
      .where((e) => e.member == widget.id)
      .fold(thisMonth ~/ 12, (y, e) => e.month! ~/ 12 > y ? e.month! ~/ 12 : y);
  void details(Ledger book, int month) {
    final p = book.person(widget.id);
    final list = book.entries
        .where((e) => e.member == widget.id && e.month == month)
        .toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .72,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
            children: [
              Text(
                monthLabel(month),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(p.name, style: const TextStyle(color: muted)),
              const SizedBox(height: 18),
              Text(
                book.settled(p, month)
                    ? 'دفعة مسجّلة'
                    : book.credited(p.id, month) > 0
                    ? 'سداد جزئي'
                    : month > thisMonth
                    ? 'شهر قادم'
                    : book.isDue(p, month)
                    ? 'مستحق غير مسدّد'
                    : 'غير مستحق',
              ),
              if (book.isDue(p, month)) ...[
                Text('المطلوب ${cash(book.amountFor(p, month))} ر.ق'),
                Text('المسدّد ${cash(book.credited(p.id, month))} ر.ق'),
                Text('المتبقي ${cash(book.remaining(p, month))} ر.ق'),
              ],
              for (final e in list)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    e.extra
                        ? 'مساهمة إضافية'
                        : e.transferred
                        ? 'دفعة مرحّلة'
                        : 'تاريخ استلام الدفعة',
                  ),
                  subtitle: Text(
                    '${ar(e.at.day)} ${monthLabel(monthOf(e.at))} · ${ar(e.at.hour.toString().padLeft(2, '0'))}:${ar(e.at.minute.toString().padLeft(2, '0'))}',
                  ),
                  trailing: Money(e.amount, size: 21),
                ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: widget.changes,
    builder: (context, revision, child) {
      final book = widget.readBook();
      final person = book.person(widget.id);
      final months = [for (int m = year * 12; m < year * 12 + 12; m++) m];
      final receipts = book.entries.where(
        (e) => e.member == widget.id && e.month! ~/ 12 == year,
      );
      final shown = months.where(
        (m) =>
            filter == 0 ||
            (filter == 1
                ? book.paid(widget.id, m) != null
                : book.remaining(person, m) > 0 &&
                      (filter == 2
                          ? book.credited(person.id, m) > 0
                          : m <= thisMonth)),
      );
      return AppBackdrop(
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            title: const Text('السجل الشهري'),
            leading: IconButton(
              tooltip: 'الرجوع',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
            children: [
              Text(person.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 18),
              GlassSurface(
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'السنة السابقة',
                      onPressed: year > 2000
                          ? () => setState(() => year--)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: pickYear,
                        child: Text(
                          ar(year),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'السنة التالية',
                      onPressed: year < lastYear
                          ? () => setState(() => year++)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              BalanceCard(
                caption: 'دفعات أشهر سنة ${ar(year)}',
                amount: receipts.fold(0, (sum, e) => sum + e.amount),
                footer: Text(
                  '${ar(months.where((m) => book.settled(person, m)).length)} أشهر مسدّدة',
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (index, label) in [
                    'الكل',
                    'مسدّد',
                    'سداد جزئي',
                    'غير مسدّد',
                  ].indexed)
                    GlassAction(
                      label: label,
                      selected: filter == index,
                      onPressed: () => setState(() => filter = index),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Panel(
                children: shown.isEmpty
                    ? [
                        const EmptyState(
                          'ما فيه شهور بهذه الحالة',
                          icon: Icons.calendar_month_outlined,
                        ),
                      ]
                    : [for (final m in shown) historyRow(book, person, m)],
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget historyRow(Ledger book, Member person, int m) {
    final payment = book.paid(widget.id, m);
    final due = m <= thisMonth && book.remaining(person, m) > 0;
    final partial = book.credited(person.id, m) > 0 && payment == null;
    final label = payment != null
        ? 'مسدّد'
        : partial
        ? 'سداد جزئي'
        : due
        ? 'غير مسدّد'
        : m > thisMonth
        ? 'قادم'
        : 'غير مستحق';
    return ListTile(
      key: ValueKey('history-$m'),
      onTap: () => details(book, m),
      leading: payment != null
          ? const Icon(Icons.check_circle_outline_rounded, color: ink)
          : due
          ? const DebtMark()
          : const Icon(Icons.calendar_month_outlined, color: muted),
      title: Text(
        monthLabel(m),
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        payment != null
            ? 'مسدّد · استُلمت ${ar(payment.at.day)} ${monthLabel(monthOf(payment.at))}'
            : '$label${partial ? ' · سدّد ${cash(book.credited(person.id, m))} ر.ق' : ''}',
      ),
      trailing: payment != null || due
          ? Money(payment?.amount ?? book.remaining(person, m), size: 19)
          : const Icon(Icons.chevron_left_rounded, size: 18),
    );
  }
}
