import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'ledger.dart';
import 'storage.dart';
import 'forms.dart';
import 'design.dart';
import 'member_page.dart';
import 'statement.dart';
import 'about.dart';

void main() => runApp(DaftarApp(storage: Storage()));

class DaftarApp extends StatefulWidget {
  const DaftarApp({super.key, required this.storage});
  final Storage storage;
  @override
  State<DaftarApp> createState() => _DaftarAppState();
}

class _DaftarAppState extends State<DaftarApp> with WidgetsBindingObserver {
  Map<String, bool> preferences = {};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    readPreferences();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAccessibilityFeatures() {
    readPreferences();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) readPreferences();
  }

  Future<void> readPreferences() async {
    final result = await widget.storage.preferences();
    if (mounted) setState(() => preferences = result);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'قطه',
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: appTheme(),
    builder: (context, child) => VisualSettings(
      reduceMotion: preferences['reduceMotion'] ?? false,
      reduceTransparency: preferences['reduceTransparency'] ?? false,
      child: child!,
    ),
    home: LaunchReveal(child: Home(storage: widget.storage)),
  );
}

class Home extends StatefulWidget {
  const Home({super.key, required this.storage});
  final Storage storage;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  Ledger? book;
  final revision = ValueNotifier<int>(0);
  bool loading = true, failed = false, saving = false, unpaidOnly = false;
  int tab = 0, month = thisMonth, lastNow = thisMonth;
  Timer? clock;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    clock = Timer.periodic(const Duration(minutes: 1), (_) => rollMonth());
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock?.cancel();
    revision.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) rollMonth();
  }

  void rollMonth() {
    if (lastNow != thisMonth && mounted) {
      setState(() {
        if (month == lastNow) month = thisMonth;
        lastNow = thisMonth;
      });
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final raw = await widget.storage.load();
      final loaded = raw == null ? null : Ledger.decode(raw);
      if (mounted) setState(() => book = loaded);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void tell(String message, {VoidCallback? undo}) {
    if (!mounted) return;
    final s = ScaffoldMessenger.of(context);
    s.clearSnackBars();
    s.showSnackBar(
      SnackBar(
        content: Text(message),
        action: undo == null
            ? null
            : SnackBarAction(label: 'تراجع', onPressed: undo),
      ),
    );
  }

  Future<bool> commit(Ledger next) async {
    if (saving) return false;
    setState(() => saving = true);
    try {
      final raw = next.encode();
      Ledger.decode(raw);
      await widget.storage.save(raw);
      if (mounted) {
        setState(() {
          book = next;
          failed = false;
        });
        revision.value++;
      }
      return true;
    } catch (_) {
      tell('تعذّر حفظ التغيير. حاول مرة ثانية.');
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> change(void Function(Ledger) fn) async {
    if (saving || book == null) return false;
    final next = Ledger.decode(book!.encode());
    try {
      fn(next);
    } catch (_) {
      tell('تعذّر تنفيذ التغيير على هذا السجل.');
      return false;
    }
    return commit(next);
  }

  Future<void> create() async {
    final a = await ask(
      context,
      'إنشاء قطه',
      const [
        FieldSpec('اسم المجموعة'),
        FieldSpec('القطّة الشهرية لكل عضو', money: true),
        FieldSpec('الرصيد الافتتاحي', money: true, zero: true, initial: '٠'),
      ],
      month: thisMonth,
      from: 2000 * 12,
      to: thisMonth,
      note: 'الرصيد الافتتاحي هو المبلغ الموجود قبل أول دفعة بتسجّلها هنا.',
    );
    if (a != null &&
        await commit(
          Ledger(a.values[0], a.amount(2), {a.month: a.amount(1)}),
        ) &&
        mounted) {
      setState(() => month = thisMonth);
    }
  }

  Future<void> add() async {
    final a = await ask(
      context,
      'إضافة عضو',
      const [FieldSpec('اسم العضو')],
      month: month,
      from: book!.trackingStart,
      to: thisMonth,
      monthTitle: 'أول شهر عليه قطّة',
    );
    if (a != null) {
      final id = newId();
      if (await change(
            (b) => b.members.add(Member(id, a.values.first, a.month)),
          ) &&
          mounted) {
        await detail(book!.person(id), editing: true);
      }
    }
  }

  Future<void> pay(String id, List<int> keys) async {
    final ids = <String>[];
    if (await change((b) {
      b.collect(id, keys);
      ids.addAll(
        b.entries.skip(b.entries.length - keys.toSet().length).map((e) => e.id),
      );
    })) {
      tell(
        'تم تسجيل الدفعة',
        undo: () {
          change((b) => b.entries.removeWhere((e) => ids.contains(e.id)));
        },
      );
    }
  }

  Future<void> detail(Member p, {bool editing = false}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemberPage(
          id: p.id,
          changes: revision,
          readBook: () => book!,
          onChange: change,
          onPay: pay,
          onOptions: memberMenu,
          editInitially: editing,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void statement() {
    final data = StatementData.fromLedger(book!, month);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatementScreen(data: data, storage: widget.storage),
      ),
    );
  }

  Future<void> memberMenu(Member p) async {
    final op = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                p.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            for (final (key, label, icon) in [
              ('due', 'فتح ملف العضو', Icons.calendar_month_outlined),
              ('edit', 'تعديل الاسم', Icons.edit_outlined),
              if (p.last == null)
                ('leave', 'إنهاء العضوية', Icons.person_remove_outlined),
              if (!book!.entries.any((e) => e.member == p.id))
                ('delete', 'حذف الاسم نهائيًا', Icons.delete_outline),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(ctx, key),
              ),
          ],
        ),
      ),
    );
    if (!mounted || op == null) return;
    if (op == 'due') {
      await detail(p);
      return;
    }
    if (op == 'edit') {
      final a = await ask(context, 'تعديل اسم العضو', [
        FieldSpec('اسم العضو', initial: p.name),
      ]);
      if (a != null) await change((b) => b.person(p.id).name = a.values.first);
      return;
    }
    if (op == 'delete') {
      if (await confirm(
        context,
        'حذف الاسم؟',
        'تُحذف عضوية ${p.name} وكل استحقاقاته غير المسدّدة.',
        'حذف',
      )) {
        await change((b) => b.members.removeWhere((v) => v.id == p.id));
      }
      return;
    }
    final paidMonths = book!.entries
        .where((e) => e.member == p.id)
        .map((e) => e.month!);
    final earliest = paidMonths.fold(p.start - 1, max);
    final end = await chooseMonth(
      context,
      thisMonth,
      min(earliest, thisMonth),
      thisMonth,
      purpose: "آخر شهر مستحق على العضو",
    );
    if (!mounted || end == null) return;
    if (await confirm(
      context,
      'إنهاء العضوية؟',
      '${monthLabel(end)} هو آخر شهر مستحق على ${p.name}. تبقى الدفعات القديمة محفوظة وتقدر تحصّل المتأخرات.',
      'إنهاء العضوية',
    )) {
      await change((b) => b.person(p.id).last = end);
    }
  }

  Future<void> expense() async {
    final a = await ask(context, 'تسجيل مصروف', const [
      FieldSpec('على وش انصرف؟'),
      FieldSpec('المبلغ', money: true),
    ]);
    if (a != null) {
      await change(
        (b) => b.entries.add(
          Entry(newId(), a.amount(1), DateTime.now(), note: a.values.first),
        ),
      );
    }
  }

  Future<void> reverse(Entry e) async {
    if (await confirm(
      context,
      e.expense ? 'إلغاء المصروف؟' : 'إلغاء الدفعة؟',
      e.expense
          ? 'يرجع مبلغ ${cash(e.amount)} ر.ق لرصيد الصندوق.'
          : 'ترجع قطّة ${monthLabel(e.month!)} غير مسدّدة، وينخصم مبلغ الدفعة من الصندوق.',
      'تأكيد الإلغاء',
    )) {
      await change((b) => b.entries.removeWhere((x) => x.id == e.id));
    }
  }

  Future<void> config() async {
    final b = book!;
    final a = await ask(context, 'تعديل المجموعة', [
      FieldSpec('اسم المجموعة', initial: b.name),
      FieldSpec(
        'الرصيد الافتتاحي',
        initial: cash(b.opening),
        money: true,
        zero: true,
      ),
    ]);
    if (a != null) {
      await change((b) {
        b.name = a.values.first;
        b.opening = a.amount(1);
      });
    }
  }

  Future<void> fee() async {
    final a = await ask(
      context,
      'تعديل مبلغ القطّة',
      [
        FieldSpec(
          'المبلغ لكل عضو',
          money: true,
          initial: cash(book!.rate(thisMonth)),
        ),
      ],
      month: thisMonth,
      from: thisMonth,
      to: thisMonth + 1,
      monthTitle: 'يسري التعديل من',
      note:
          'يسري المبلغ على الشهور غير المسدّدة من الشهر المحدد. تحتفظ الدفعات المسجّلة بقيمتها.',
    );
    if (a != null) await change((b) => b.rates[a.month] = a.amount(0));
  }

  Future<void> restore() async {
    try {
      final raw = await widget.storage.importFile();
      if (raw == null || !mounted) return;
      final next = Ledger.decode(raw);
      if (next.first > thisMonth) throw const FormatException();
      if (!await confirm(
        context,
        'استعادة «${next.name}»؟',
        'النسخة فيها ${ar(next.members.length)} أعضاء و${ar(next.entries.length)} حركات.${book != null || failed ? ' تستبدل هذه النسخة الدفتر الموجود على الجهاز.' : ''}',
        'استعادة',
      )) {
        return;
      }
      if (await commit(next) && mounted) {
        setState(() {
          tab = 0;
          month = thisMonth;
          unpaidOnly = false;
        });
      }
    } catch (_) {
      tell('تعذّر قراءة النسخة. اختر ملف نسخة احتياطية صالحًا من قطه.');
    }
  }

  Future<void> backup() async {
    try {
      if (await widget.storage.export(book!.encode())) {
        tell('تم تصدير النسخة الاحتياطية');
      }
    } catch (_) {
      tell('تعذّر تصدير النسخة الاحتياطية');
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = book;
    final still = VisualSettings.still(context);
    return AppBackdrop(
      child: Scaffold(
        extendBody: true,
        bottomNavigationBar: b == null
            ? null
            : FloatingNav(
                index: tab,
                onChanged: saving ? null : (i) => setState(() => tab = i),
              ),
        body: SafeArea(
          bottom: false,
          child: AbsorbPointer(
            absorbing: saving,
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : b == null
                ? welcome()
                : AnimatedSwitcher(
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    transitionBuilder: (child, animation) =>
                        FadeTransition(opacity: animation, child: child),
                    child: ListView(
                      key: PageStorageKey(tab),
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 130),
                      children: [
                        Row(
                          children: [
                            const BrandMark(size: 44),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'قطه',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    b.name,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                ],
                              ),
                            ),
                            if (saving)
                              const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            else if (tab != 2)
                              IconButton(
                                tooltip: 'إعدادات المجموعة',
                                onPressed: () => setState(() => tab = 2),
                                icon: const Icon(Icons.tune_rounded, size: 22),
                              ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        if (tab == 0)
                          ...collection(b)
                        else if (tab == 1)
                          ...wallet(b)
                        else
                          ...settings(b),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget welcome() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: BrandMark(size: 92),
            ),
            const SizedBox(height: 30),
            Text(
              failed ? 'تعذّر فتح الدفتر' : 'قطه',
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w600,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              failed
                  ? 'جرّب فتحه مرة ثانية، أو استعد نسخة محفوظة.'
                  : 'دفعات الأعضاء، مصروفات المجموعة، ورصيد الصندوق. كلها محفوظة على آيفونك.',
              style: const TextStyle(fontSize: 16, height: 1.9, color: muted),
            ),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: failed ? load : create,
              icon: Icon(failed ? Icons.refresh : Icons.add_rounded),
              label: Text(failed ? 'إعادة المحاولة' : 'إنشاء دفتر جديد'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: restore,
              child: const Text('استعادة نسخة احتياطية'),
            ),
            const SizedBox(height: 28),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.wifi_off_rounded, size: 15, color: muted),
                SizedBox(width: 8),
                Text(
                  'يعمل بدون إنترنت',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 22),
            const Credits(),
            TextButton(
              onPressed: () => showAppPrivacy(context, widget.storage),
              child: const Text('الخصوصية والدعم'),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> collection(Ledger b) {
    final roster = b.members
        .where((p) => p.active(month) || b.isDue(p, month))
        .toList();
    final expected = b.expected(month), collected = b.collected(month);
    final count = roster.where((p) => b.paid(p.id, month) != null).length;
    final show = roster
        .where(
          (p) =>
              !unpaidOnly || b.isDue(p, month) && b.paid(p.id, month) == null,
        )
        .toList();
    return [
      Row(
        children: [
          Expanded(
            child: GlassAction(
              icon: Icons.calendar_month_outlined,
              label: monthLabel(month),
              onPressed: () async {
                final v = await chooseMonth(context, month, b.first, thisMonth);
                if (v != null && mounted) setState(() => month = v);
              },
            ),
          ),
          const SizedBox(width: 8),
          GlassAction(
            icon: Icons.chevron_right_rounded,
            tooltip: 'الشهر السابق',
            label: null,
            onPressed: month > b.first ? () => setState(() => month--) : null,
          ),
          const SizedBox(width: 8),
          GlassAction(
            icon: Icons.chevron_left_rounded,
            tooltip: 'الشهر التالي',
            label: null,
            onPressed: month < thisMonth ? () => setState(() => month++) : null,
          ),
        ],
      ),
      const SizedBox(height: 18),
      BalanceCard(
        caption: 'تم تحصيله عن هذا الشهر',
        amount: collected,
        progress: expected == 0 ? 0 : collected / expected,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                Text('المطلوب  ${cash(expected)} ر.ق'),
                Text('المتبقي  ${cash(expected - collected)} ر.ق'),
              ],
            ),
            if (roster.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${ar(count)} من ${ar(roster.where((p) => b.isDue(p, month)).length)} أعضاء سدّدوا',
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      GlassAction(
        icon: Icons.ios_share_rounded,
        label: 'معاينة ومشاركة كشف الشهر',
        onPressed: statement,
      ),
      SectionHeading(
        'الأعضاء',
        action: TextButton.icon(
          onPressed: add,
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          label: const Text('إضافة عضو'),
        ),
      ),
      if (roster.isNotEmpty) ...[
        Row(
          children: [
            GlassAction(
              label: 'الكل · ${ar(roster.length)}',
              selected: !unpaidOnly,
              onPressed: () => setState(() => unpaidOnly = false),
            ),
            const SizedBox(width: 8),
            GlassAction(
              label: 'غير مسدّد',
              selected: unpaidOnly,
              onPressed: () => setState(() => unpaidOnly = true),
            ),
          ],
        ),
        const SizedBox(height: 14),
      ],
      Panel(
        children: show.isEmpty
            ? [
                EmptyState(
                  roster.isEmpty
                      ? 'أضف أعضاء مجموعتك وابدأ تسجيل دفعاتهم.'
                      : 'كل الدفعات المستحقة لهذا الشهر مسجّلة.',
                  icon: roster.isEmpty
                      ? Icons.group_outlined
                      : Icons.check_circle_outline_rounded,
                ),
              ]
            : [for (final p in show) memberRow(b, p)],
      ),
    ];
  }

  Widget memberRow(Ledger b, Member p) {
    final paid = b.paid(p.id, month) != null;
    final due = b.isDue(p, month);
    final old = b.outstanding(p, month - 1);
    final status = paid || !due;
    final action = AnimatedSwitcher(
      duration: VisualSettings.still(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      child: status
          ? Container(
              key: ValueKey(paid ? 'paid' : 'excluded'),
              constraints: const BoxConstraints(minHeight: 46),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: paid ? mint : Colors.white.withValues(alpha: .5),
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (paid) ...[
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 15,
                      color: ink,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      paid ? 'مسدّد' : 'غير مستحق',
                      style: const TextStyle(fontSize: 12, color: ink),
                    ),
                  ),
                ],
              ),
            )
          : GlassAction(
              key: const ValueKey('pay'),
              primary: true,
              onPressed: () => pay(p.id, [month]),
              label: 'دفع ${months[month % 12]}',
            ),
    );
    final large = MediaQuery.textScalerOf(context).scale(14) > 20;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => detail(p),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
          child: Column(
            children: [
              Row(
                children: [
                  InitialBadge(p.name),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Flexible(
                              child: Text(
                                p.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w500,
                                  fontSize: 14,
                                  height: 1.6,
                                ),
                              ),
                            ),
                            if (b.outstanding(p, month).isNotEmpty)
                              const Padding(
                                padding: EdgeInsetsDirectional.only(
                                  start: 5,
                                  top: 3,
                                ),
                                child: DebtMark(),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          old.isEmpty
                              ? 'ما عليه متأخرات سابقة'
                              : 'متأخرات سابقة · ${ar(old.length)} أشهر',
                          style: const TextStyle(
                            fontSize: 10,
                            color: muted,
                            height: 1.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!large) ...[
                    const SizedBox(width: 10),
                    SizedBox(width: 112, child: action),
                  ],
                ],
              ),
              if (large) ...[
                const SizedBox(height: 12),
                Align(alignment: AlignmentDirectional.centerEnd, child: action),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> wallet(Ledger b) {
    final entries = b.entries.reversed;
    return [
      BalanceCard(
        caption: 'الموجود في الصندوق',
        amount: b.balance,
        footer: Text('الرصيد الافتتاحي  ${cash(b.opening)} ر.ق'),
      ),
      const SizedBox(height: 18),
      Panel(
        children: [
          ListTile(
            leading: const Icon(Icons.south_west_rounded),
            title: const Text('إجمالي التحصيل'),
            trailing: Money(b.received, size: 22),
          ),
          ListTile(
            leading: const Icon(Icons.north_east_rounded),
            title: const Text('إجمالي المصروفات'),
            trailing: Money(b.spent, size: 22),
          ),
        ],
      ),
      SectionHeading(
        'سجل الحركات',
        action: TextButton.icon(
          onPressed: expense,
          icon: const Icon(Icons.add_rounded, size: 19),
          label: const Text('تسجيل مصروف'),
        ),
      ),
      Panel(
        children: entries.isEmpty
            ? [
                const EmptyState(
                  'تظهر هنا الدفعات والمصروفات بعد تسجيلها.',
                  icon: Icons.receipt_long_outlined,
                ),
              ]
            : [
                for (final e in entries)
                  ListTile(
                    onTap: () => reverse(e),
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: e.expense ? const Color(0xfff3e8da) : mint,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        e.expense
                            ? Icons.north_east_rounded
                            : Icons.south_west_rounded,
                        color: e.expense ? const Color(0xff915c39) : ink,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      e.expense ? e.note : b.person(e.member!).name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      '${e.expense ? 'مصروف' : 'قطّة ${monthLabel(e.month!)}'}\n${ar(e.at.day)} ${monthLabel(monthOf(e.at))}',
                    ),
                    isThreeLine: true,
                    trailing: Money(
                      e.expense ? -e.amount : e.amount,
                      size: 21,
                      color: e.expense ? const Color(0xff915c39) : ink,
                    ),
                  ),
              ],
      ),
    ];
  }

  List<Widget> settings(Ledger b) => [
    const SectionHeading('إعدادات المجموعة'),
    Panel(
      children: [
        ListTile(
          onTap: config,
          leading: const Icon(Icons.edit_outlined),
          title: const Text('اسم المجموعة والرصيد الافتتاحي'),
          subtitle: Text(b.name),
          trailing: const Icon(Icons.chevron_left_rounded, size: 20),
        ),
        ListTile(
          onTap: fee,
          leading: const Icon(Icons.payments_outlined),
          title: const Text('مبلغ القطّة الشهرية'),
          subtitle: Text(
            '${cash(b.rate(thisMonth))} ر.ق لكل عضو${b.rates.containsKey(thisMonth + 1) ? ' · من الشهر القادم ${cash(b.rate(thisMonth + 1))} ر.ق' : ''}',
          ),
          trailing: const Icon(Icons.chevron_left_rounded, size: 20),
        ),
      ],
    ),
    SectionHeading(
      'إدارة الأعضاء',
      action: TextButton.icon(
        onPressed: add,
        icon: const Icon(Icons.add_rounded, size: 19),
        label: const Text('إضافة عضو'),
      ),
    ),
    Panel(
      children: b.members.isEmpty
          ? [const EmptyState('ما أضفت أعضاء بعد')]
          : [
              for (final p in b.members)
                ListTile(
                  onTap: () => detail(p),
                  leading: InitialBadge(p.name),
                  title: Text(
                    p.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    p.last == null
                        ? 'من ${monthLabel(p.start)}'
                        : 'انتهت العضوية · ${monthLabel(p.last!)}',
                  ),
                  trailing: IconButton(
                    tooltip: 'خيارات ${p.name}',
                    onPressed: () => memberMenu(p),
                    icon: const Icon(Icons.more_horiz_rounded),
                  ),
                ),
            ],
    ),
    const SectionHeading('النسخة الاحتياطية'),
    Panel(
      children: [
        ListTile(
          onTap: backup,
          leading: const Icon(Icons.ios_share_outlined),
          title: const Text('تصدير نسخة إلى الملفات'),
          trailing: const Icon(Icons.chevron_left_rounded, size: 20),
        ),
        ListTile(
          onTap: restore,
          leading: const Icon(Icons.file_download_outlined),
          title: const Text('استعادة نسخة من الملفات'),
          trailing: const Icon(Icons.chevron_left_rounded, size: 20),
        ),
      ],
    ),
    const SizedBox(height: 28),
    TextButton.icon(
      onPressed: () => showAppPrivacy(context, widget.storage),
      icon: const Icon(Icons.privacy_tip_outlined, size: 19),
      label: const Text('الخصوصية والدعم'),
    ),
    const Credits(),
  ];
}
