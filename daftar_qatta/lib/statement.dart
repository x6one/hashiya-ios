import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'design.dart';
import 'ledger.dart';
import 'storage.dart';

enum MonthStatus { paid, partial, unpaid, notDue }

class StatementMember {
  StatementMember(Ledger book, Member person, int month)
    : name = person.name,
      dueAmount = book.isDue(person, month) ? book.amountFor(person, month) : 0,
      receivedAmount = book.credited(person.id, month),
      extraAmount = book.entries
          .where((e) => e.member == person.id && e.month == month && e.extra)
          .fold<int>(0, (s, e) => s + e.amount),
      remainingAmount = book.remaining(person, month),
      status = book.settled(person, month)
          ? MonthStatus.paid
          : book.isDue(person, month)
          ? (book.credited(person.id, month) > 0
                ? MonthStatus.partial
                : MonthStatus.unpaid)
          : MonthStatus.notDue,
      unpaid = List.unmodifiable(book.outstanding(person, month)),
      previous = List.unmodifiable(book.outstanding(person, month - 1)),
      previousAmount = book
          .outstanding(person, month - 1)
          .fold<int>(0, (sum, m) => sum + book.remaining(person, m));
  final String name;
  final MonthStatus status;
  final List<int> unpaid, previous;
  final int previousAmount,
      dueAmount,
      receivedAmount,
      remainingAmount,
      extraAmount;
  bool get hasDues => unpaid.isNotEmpty;
}

class StatementData {
  StatementData._(
    this.group,
    this.month,
    this.issuedAt,
    this.collected,
    this.expected,
    this.remaining,
    this.members,
  );
  factory StatementData.fromLedger(
    Ledger source,
    int month, {
    DateTime? issuedAt,
  }) {
    final book = Ledger.decode(source.encode());
    return StatementData._(
      book.name,
      month,
      issuedAt ?? DateTime.now(),
      book.collected(month),
      book.expected(month),
      book.remainingTotal(month),
      List.unmodifiable([
        for (final person in book.members)
          if (person.active(month) ||
              book.isDue(person, month) ||
              book.outstanding(person, month).isNotEmpty)
            StatementMember(book, person, month),
      ]),
    );
  }
  final String group;
  final int month, collected, expected, remaining;
  final DateTime issuedAt;
  final List<StatementMember> members;
  static const membersPerPage = 6;
  int get pages => math.max(1, (members.length / membersPerPage).ceil());
  int get previousAmount =>
      members.fold(0, (sum, person) => sum + person.previousAmount);
  List<StatementMember> page(int index) =>
      members.skip(index * membersPerPage).take(membersPerPage).toList();
}

String monthCount(int count) => switch (count) {
  1 => 'شهر واحد',
  2 => 'شهران',
  >= 3 && <= 10 => '${ar(count)} أشهر',
  _ => '${ar(count)} شهرًا',
};

class StatementPage extends StatelessWidget {
  const StatementPage({super.key, required this.data, required this.index});
  final StatementData data;
  final int index;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 420,
    child: Material(
      color: paper,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const BrandMark(size: 40),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'دفتر القطه',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (data.pages > 1)
                    Text(
                      '${ar(index + 1)} من ${ar(data.pages)}',
                      style: const TextStyle(fontSize: 11, color: muted),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                data.group,
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'كشف قطّة ${monthLabel(data.month)}',
                style: const TextStyle(fontSize: 14, color: muted),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: ink,
                  borderRadius: BorderRadius.circular(21),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _ReportAmount('محصّل الشهر', data.collected),
                    ),
                    Container(
                      width: 1,
                      height: 46,
                      margin: const EdgeInsets.symmetric(horizontal: 14),
                      color: Colors.white24,
                    ),
                    Expanded(
                      child: _ReportAmount('متبقي الشهر', data.remaining),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xfff1e6cc),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      color: Color(0xff886529),
                      size: 17,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'متأخرات الشهور السابقة',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xff775a29),
                        ),
                      ),
                    ),
                    Money(
                      data.previousAmount,
                      size: 19,
                      color: const Color(0xff775a29),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const Row(
                children: [
                  Expanded(
                    child: Text(
                      'العضو',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                  SizedBox(
                    width: 95,
                    child: Text(
                      'حالة الشهر',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Divider(),
              if (data.members.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 26),
                  child: Text(
                    'ما فيه أعضاء لهذا الشهر',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                ),
              for (final person in data.page(index)) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Flexible(
                                  child: Text(
                                    person.name,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      height: 1.7,
                                    ),
                                  ),
                                ),
                                if (person.hasDues)
                                  const Padding(
                                    padding: EdgeInsetsDirectional.only(
                                      start: 6,
                                      top: 4,
                                    ),
                                    child: DebtMark(),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 95,
                            child: _MonthBadge(person.status),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'المطلوب ${cash(person.dueAmount)} · المحصّل ${cash(person.receivedAmount)} · المتبقي ${cash(person.remainingAmount)} ر.ق${person.extraAmount > 0 ? ' · زيادة ${cash(person.extraAmount)} ر.ق' : ''}',
                        style: const TextStyle(
                          fontSize: 10,
                          color: muted,
                          height: 1.8,
                        ),
                      ),
                      if (person.previous.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(
                          'متأخرات سابقة · ${cash(person.previousAmount)} ر.ق · ${monthCount(person.previous.length)}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: Color(0xff886529),
                            height: 1.6,
                          ),
                        ),
                        Text(
                          [
                            ...person.previous.take(4).map(monthLabel),
                            if (person.previous.length > 4)
                              'و${ar(person.previous.length - 4)} أشهر إضافية',
                          ].join('، '),
                          style: const TextStyle(
                            fontSize: 10,
                            color: muted,
                            height: 1.7,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
              const SizedBox(height: 18),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(padding: EdgeInsets.only(top: 2), child: DebtMark()),
                  SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'العلامة تعني وجود مستحقات غير مسدّدة حتى الشهر المختار، بما فيها قطّة هذا الشهر.',
                      style: TextStyle(fontSize: 10, color: muted, height: 1.8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'صدر في ${ar(data.issuedAt.day)} ${monthLabel(monthOf(data.issuedAt))}',
                style: const TextStyle(fontSize: 10, color: muted),
              ),
              const SizedBox(height: 18),
              const Credits(compact: true),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ReportAmount extends StatelessWidget {
  const _ReportAmount(this.label, this.amount);
  final String label;
  final int amount;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 11, color: Color(0xffd6e6d9)),
      ),
      const SizedBox(height: 5),
      Money(amount, size: 25, color: Colors.white),
    ],
  );
}

class _MonthBadge extends StatelessWidget {
  const _MonthBadge(this.status);
  final MonthStatus status;
  @override
  Widget build(BuildContext context) {
    final paid = status == MonthStatus.paid;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 5),
      decoration: BoxDecoration(
        color: paid
            ? mint
            : status == MonthStatus.unpaid
            ? const Color(0xfff5e9cf)
            : const Color(0xffe9ede7),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (paid) ...[
            const Icon(Icons.check_circle_rounded, color: ink, size: 13),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              switch (status) {
                MonthStatus.paid => 'مسدّد',
                MonthStatus.partial => 'سداد جزئي',
                MonthStatus.unpaid => 'غير مسدّد',
                MonthStatus.notDue => 'غير مستحق',
              },
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class StatementScreen extends StatefulWidget {
  const StatementScreen({super.key, required this.data, required this.storage});
  final StatementData data;
  final Storage storage;
  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  late final keys = List.generate(widget.data.pages, (_) => GlobalKey());
  bool sharing = false;
  Future<void> share() async {
    if (sharing) return;
    setState(() => sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final pages = <Uint8List>[];
      for (final key in keys) {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 3);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          if (bytes == null) throw StateError('Image capture failed');
          pages.add(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      }
      if (!mounted) return;
      await widget.storage.shareImages(
        pages,
        'كشف ${widget.data.group} · ${monthLabel(widget.data.month)}',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذّر تجهيز الكشف للمشاركة. حاول مرة ثانية.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppBackdrop(
    child: Scaffold(
      appBar: AppBar(
        title: const Text('كشف الشهر'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'الرجوع',
          onPressed: sharing ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: FilledButton.icon(
            onPressed: sharing ? null : share,
            icon: const Icon(Icons.ios_share_rounded),
            label: Text(
              sharing
                  ? 'جاري تجهيز الكشف…'
                  : widget.data.pages == 1
                  ? 'مشاركة الكشف كصورة'
                  : 'مشاركة الكشف · ${ar(widget.data.pages)} صور',
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'راجع الكشف ثم اختر التطبيق اللي تبي تشاركه فيه.${widget.data.pages > 1 ? ' الكشف موزّع على ${ar(widget.data.pages)} صور.' : ''}',
              style: const TextStyle(fontSize: 12, color: muted, height: 1.7),
            ),
            const SizedBox(height: 16),
            for (int i = 0; i < widget.data.pages; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: RepaintBoundary(
                    key: keys[i],
                    child: MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: TextScaler.noScaling),
                      child: StatementPage(data: widget.data, index: i),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
