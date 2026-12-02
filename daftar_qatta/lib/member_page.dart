import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'design.dart';
import 'forms.dart';
import 'ledger.dart';
import 'member_history.dart';

class MemberPage extends StatefulWidget {
  const MemberPage({
    super.key,
    required this.id,
    required this.changes,
    required this.readBook,
    required this.onChange,
    required this.onPay,
    required this.onOptions,
    this.editInitially = false,
    this.readOnly = false,
    this.onSettle,
    this.onAmount,
  });
  final String id;
  final ValueListenable<int> changes;
  final Ledger Function() readBook;
  final Future<bool> Function(void Function(Ledger)) onChange;
  final Future<void> Function(String, List<int>) onPay;
  final Future<void> Function(Member) onOptions;
  final bool editInitially, readOnly;
  final Future<void> Function(String, List<int>)? onSettle;
  final Future<void> Function(Member)? onAmount;
  @override
  State<MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<MemberPage> {
  late bool editing = widget.editInitially;
  int year = thisMonth ~/ 12;
  bool busy = false;
  bool confirming = false;
  final selectedPayments = <int>{};
  final draftDue = <int>{};
  final changedYears = <int>{};
  Ledger get book => widget.readBook();
  Member get person => book.person(widget.id);
  @override
  void initState() {
    super.initState();
    resetDraft();
    widget.changes.addListener(refresh);
  }

  @override
  void dispose() {
    widget.changes.removeListener(refresh);
    super.dispose();
  }

  void refresh() {
    if (!mounted || !book.members.any((p) => p.id == widget.id)) return;
    setState(() {
      selectedPayments.removeWhere((m) => book.paid(widget.id, m) != null);
      if (changedYears.isEmpty) resetDraft();
    });
  }

  void resetDraft() {
    draftDue
      ..clear()
      ..addAll(book.outstanding(person, thisMonth));
    changedYears.clear();
  }

  Future<void> switchMode(bool next) async {
    if (next == editing) return;
    if (changedYears.isNotEmpty &&
        !await confirm(
          context,
          'تجاهل التعديلات؟',
          'فيه تغييرات على الأشهر ما حفظتها بعد.',
          'تجاهل',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      editing = next;
      resetDraft();
      selectedPayments.clear();
    });
  }

  Future<void> save() async {
    if (editing) {
      setState(() => busy = true);
      final success = await widget.onChange((b) {
        for (final y in changedYears) {
          b.setDueMonths(
            widget.id,
            y,
            draftDue.where((m) => m ~/ 12 == y).toSet(),
          );
        }
      });
      if (mounted && success) {
        setState(() {
          editing = false;
          resetDraft();
          selectedPayments.clear();
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تم حفظ الأشهر المستحقة')));
      }
    } else {
      await widget.onPay(widget.id, selectedPayments.toList()..sort());
      if (mounted) {
        setState(
          () => selectedPayments.removeWhere(
            (m) => book.paid(widget.id, m) != null,
          ),
        );
      }
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> settleAll() async {
    if (busy || confirming) return;
    final due = book.outstanding(person, thisMonth);
    if (due.isEmpty) return;
    final total = due.fold<int>(0, (sum, m) => sum + book.remaining(person, m));
    confirming = true;
    try {
      final accepted = await confirm(
        context,
        'تأكيد استلام الدفعة',
        'تسجيل استلام ${cash(total)} ر.ق من ${person.name}، عن ${ar(due.length)} أشهر مستحقة حتى ${monthLabel(thisMonth)}.',
        'تأكيد الاستلام',
      );
      if (accepted && mounted) {
        setState(() => busy = true);
        HapticFeedback.mediumImpact();
        await (widget.onSettle ?? widget.onPay)(widget.id, due);
        if (mounted) setState(() => selectedPayments.clear());
      }
    } finally {
      confirming = false;
      if (mounted) setState(() => busy = false);
    }
  }

  void history() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemberHistory(
          id: widget.id,
          readBook: widget.readBook,
          changes: widget.changes,
        ),
      ),
    );
  }

  Future<void> options() async {
    if (changedYears.isNotEmpty &&
        !await confirm(
          context,
          'تجاهل التعديلات؟',
          'فيه تغييرات على الأشهر ما حفظتها بعد.',
          'تجاهل',
        )) {
      return;
    }
    if (!mounted) return;
    await widget.onOptions(person);
    if (!mounted) return;
    if (!book.members.any((p) => p.id == widget.id)) {
      Navigator.pop(context);
    } else {
      setState(resetDraft);
    }
  }

  Future<void> close() async {
    if (busy) return;
    if (changedYears.isNotEmpty &&
        !await confirm(
          context,
          'تجاهل التعديلات؟',
          'فيه تغييرات على الأشهر ما حفظتها بعد.',
          'تجاهل',
        )) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final due = book.outstanding(person, thisMonth);
    final total = due.fold<int>(0, (s, m) => s + book.remaining(person, m));
    final paid = book.entries
        .where((e) => e.member == widget.id)
        .toList()
        .reversed;
    final amount = selectedPayments.fold<int>(
      0,
      (s, m) => s + book.remaining(person, m),
    );
    return PopScope(
      canPop: !busy && changedYears.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) close();
      },
      child: AppBackdrop(
        child: Scaffold(
          extendBody: true,
          appBar: AppBar(
            automaticallyImplyLeading: false,
            toolbarHeight:
                76 *
                (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
                  1.0,
                  2.0,
                ),
            titleSpacing: 20,
            elevation: 0,
            scrolledUnderElevation: 0,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            title: Row(
              children: [
                GlassAction(
                  onPressed: busy ? null : close,
                  tooltip: 'الرجوع',
                  icon: Icons.chevron_right_rounded,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ملف العضو',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                      Text(
                        person.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'خيارات العضو',
                  icon: const Icon(Icons.more_horiz_rounded),
                  onPressed: busy || widget.readOnly ? null : options,
                ),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: GlassSurface(
                radius: 26,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: FilledButton(
                    onPressed:
                        busy ||
                            widget.readOnly ||
                            (editing
                                ? changedYears.isEmpty
                                : selectedPayments.isEmpty)
                        ? null
                        : save,
                    child: busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            editing
                                ? 'حفظ الاستحقاقات'
                                : 'تسجيل الدفعة · ${cash(amount)} ر.ق',
                          ),
                  ),
                ),
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            bottom: false,
            child: AbsorbPointer(
              absorbing: busy,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 130),
                children: [
                  BalanceCard(
                    caption: 'المتبقي على العضو',
                    amount: total,
                    footer: Wrap(
                      spacing: 20,
                      runSpacing: 6,
                      children: [
                        Text('${ar(due.length)} أشهر مستحقة'),
                        Text(
                          'دفعات مسجّلة ${cash(paid.fold<int>(0, (s, e) => s + e.amount))} ر.ق',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  GlassAction(
                    icon: Icons.history_rounded,
                    label: 'السجل الشهري للعضو',
                    onPressed: history,
                  ),
                  if (!widget.readOnly && !editing && due.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    GlassAction(
                      key: const ValueKey('settle-all'),
                      icon: Icons.done_all_rounded,
                      label: 'سدّد كامل المتأخرات · ${cash(total)} ر.ق',
                      onPressed: settleAll,
                    ),
                  ],
                  if (person.last != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        'آخر شهر في العضوية · ${monthLabel(person.last!)}',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  if (!widget.readOnly && book.isDue(person, thisMonth)) ...[
                    const SizedBox(height: 10),
                    GlassAction(
                      icon: Icons.add_card_rounded,
                      label: 'دفعة إضافية أو مقدّمة',
                      onPressed: () => widget.onPay(widget.id, [thisMonth]),
                    ),
                    const SizedBox(height: 10),
                    GlassAction(
                      icon: Icons.payments_outlined,
                      label:
                          'قطّة العضو · ${cash(book.amountFor(person, thisMonth))} ر.ق',
                      onPressed: widget.onAmount == null
                          ? null
                          : () => widget.onAmount!(person),
                    ),
                  ],
                  const SizedBox(height: 24),
                  GlassSurface(
                    blur: false,
                    radius: 20,
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: Row(
                        children: [
                          for (final (value, label) in [
                            (false, 'تسجيل دفعة'),
                            (true, 'تعديل الاستحقاقات'),
                          ])
                            Expanded(
                              child: Semantics(
                                selected: editing == value,
                                button: true,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: widget.readOnly
                                      ? null
                                      : () => switchMode(value),
                                  child: AnimatedContainer(
                                    duration: VisualSettings.still(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 13,
                                      horizontal: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: editing == value
                                          ? ink
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Text(
                                      label,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: editing == value
                                            ? Colors.white
                                            : muted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      editing
                          ? 'حدّد الأشهر اللي بقيت عليه، ثم احفظ الاستحقاقات.'
                          : 'اختر الأشهر اللي استلمت دفعتها من العضو.',
                      style: const TextStyle(
                        color: muted,
                        fontSize: 13,
                        height: 1.7,
                      ),
                    ),
                  ),
                  GlassSurface(
                    radius: 18,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          tooltip: 'السنة السابقة',
                          key: const ValueKey('member-previous-year'),
                          onPressed: year > 2000
                              ? () => setState(() => year--)
                              : null,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                        Text(
                          ar(year),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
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
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final scale =
                          MediaQuery.textScalerOf(context).scale(14) / 14;
                      final columns = scale > 2
                          ? 1
                          : scale > 1.35 || constraints.maxWidth < 290
                          ? 2
                          : 3;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 9) / columns;
                      return Wrap(
                        spacing: 9,
                        runSpacing: 9,
                        children: [
                          for (int n = 0; n < 12; n++)
                            SizedBox(
                              width: width,
                              child: monthCell(year * 12 + n),
                            ),
                        ],
                      );
                    },
                  ),
                  if (editing)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(
                        'تعديل الاستحقاقات يغيّر المتبقي على العضو. التحصيل يزيد عند تسجيل الدفعة.',
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.7,
                          color: muted,
                        ),
                      ),
                    ),
                  if (editing && year * 12 < book.trackingStart)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'قيمة الشهر قبل بداية الدفتر · ${cash(book.rate(year * 12))} ر.ق',
                        style: const TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                  SectionHeading('سجل الدفعات'),
                  Panel(
                    children: paid.isEmpty
                        ? [
                            const EmptyState(
                              'ما تسجّلت دفعات لهذا العضو بعد',
                              icon: Icons.receipt_long_outlined,
                            ),
                          ]
                        : [
                            for (final e in paid)
                              ListTile(
                                leading: const Icon(
                                  Icons.check_circle_outline_rounded,
                                  color: ink,
                                ),
                                title: Text(
                                  '${monthLabel(e.month!)}${e.extra
                                      ? ' · مساهمة إضافية'
                                      : e.transferred
                                      ? ' · مرحّل'
                                      : ''}',
                                ),
                                subtitle: Text(
                                  'استُلمت ${ar(e.at.day)} ${monthLabel(monthOf(e.at))}',
                                ),
                                trailing: Money(e.amount, size: 19),
                              ),
                          ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget monthCell(int m) {
    final receipt = book.paid(widget.id, m);
    final isFuture = m > thisMonth;
    final afterMembership = person.last != null && m > person.last!;
    final due = book.isDue(person, m);
    final selected = editing
        ? draftDue.contains(m)
        : selectedPayments.contains(m);
    final enabled =
        !widget.readOnly &&
        !isFuture &&
        !afterMembership &&
        receipt == null &&
        (editing ? book.credited(widget.id, m) == 0 : due);
    final fill = receipt != null
        ? const Color(0xffe0ebe1)
        : selected
        ? editing
              ? const Color(0xfff1e5c9)
              : ink
        : Colors.white.withValues(alpha: .65);
    final color = selected && !editing ? Colors.white : ink;
    final status = receipt != null
        ? 'مسدّد'
        : book.credited(widget.id, m) > 0
        ? 'سداد جزئي'
        : isFuture
        ? 'قادم'
        : afterMembership
        ? 'خارج العضوية'
        : editing
        ? (selected ? 'مستحق' : 'غير مستحق')
        : due
        ? 'مستحق'
        : 'غير مستحق';
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: '${monthLabel(m)}، $status',
      child: AnimatedContainer(
        duration: VisualSettings.still(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected && editing
                ? gold
                : Colors.white.withValues(alpha: .95),
            width: 1.2,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('member-month-$m'),
            borderRadius: BorderRadius.circular(18),
            onTap: enabled
                ? () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      final set = editing ? draftDue : selectedPayments;
                      if (!set.add(m)) set.remove(m);
                      if (editing) changedYears.add(year);
                    });
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(9, 12, 9, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          months[m % 12],
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: enabled || receipt != null ? color : muted,
                          ),
                        ),
                      ),
                      if (receipt != null || selected)
                        Icon(
                          receipt != null
                              ? Icons.check_circle_rounded
                              : Icons.check_rounded,
                          size: 15,
                          color: color,
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    status,
                    style: TextStyle(
                      fontSize: 10,
                      color: selected && !editing
                          ? const Color(0xffd1e8d8)
                          : muted,
                    ),
                  ),
                  Visibility(
                    visible: receipt != null || !isFuture && (selected || due),
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Text(
                      '${cash(receipt?.amount ?? book.remaining(person, m))} ر.ق',
                      style: TextStyle(fontSize: 11, color: color, height: 1.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
