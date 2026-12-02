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
            lastDate: DateTime(thisMonth ~/ 12, 12, 31),
            selectedDate: DateTime(year),
            onChanged: (date) => Navigator.pop(ctx, date.year),
          ),
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => year = chosen);
  }

  void details(Ledger book, int month) {
    final person = book.person(widget.id);
    final payment = book.paid(widget.id, month);
    final due = book.isDue(person, month) && month <= thisMonth;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                monthLabel(month),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(person.name, style: const TextStyle(color: muted)),
              const SizedBox(height: 18),
              Text(
                payment != null
                    ? 'دفعة مسجّلة'
                    : due
                    ? 'مستحق غير مسدّد'
                    : month > thisMonth
                    ? 'شهر قادم'
                    : 'غير مستحق',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              if (payment != null || due)
                Money(payment?.amount ?? book.rate(month), size: 32),
              if (payment != null)
                Text(
                  'تاريخ استلام الدفعة\n${ar(payment.at.day)} ${monthLabel(monthOf(payment.at))} · ${ar(payment.at.hour.toString().padLeft(2, '0'))}:${ar(payment.at.minute.toString().padLeft(2, '0'))}',
                  style: const TextStyle(color: muted, height: 1.9),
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
                : m <= thisMonth &&
                      book.isDue(person, m) &&
                      book.paid(widget.id, m) == null),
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
                      onPressed: year < thisMonth ~/ 12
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
                footer: Text('${ar(receipts.length)} أشهر مسدّدة'),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (index, label) in [
                    'الكل',
                    'مسدّد',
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
    final due = m <= thisMonth && book.isDue(person, m) && payment == null;
    final label = payment != null
        ? 'مسدّد'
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
            : label,
      ),
      trailing: payment != null || due
          ? Money(payment?.amount ?? book.rate(m), size: 19)
          : const Icon(Icons.chevron_left_rounded, size: 18),
    );
  }
}
