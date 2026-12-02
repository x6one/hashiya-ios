import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'about.dart';
import 'design.dart';
import 'forms.dart';
import 'ledger.dart';
import 'main.dart';
import 'notebook.dart';
import 'storage.dart';

class GroupHome extends StatefulWidget {
  const GroupHome({super.key, required this.storage});
  final Storage storage;
  @override
  State<GroupHome> createState() => _GroupHomeState();
}

class _GroupHomeState extends State<GroupHome> {
  Notebook data = Notebook();
  bool loading = true, failed = false, saving = false;
  String query = '';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final raw = await widget.storage.load();
      final next = raw == null ? Notebook() : Notebook.decode(raw);
      if (mounted) setState(() => data = next);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void tell(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> persist(Notebook next) async {
    if (saving) throw StateError('saving');
    setState(() => saving = true);
    try {
      final raw = next.encode();
      Notebook.decode(raw);
      await widget.storage.save(raw);
      if (mounted) {
        setState(() {
          data = next;
          failed = false;
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> change(void Function(Notebook) fn) async {
    if (saving || loading) return false;
    try {
      final next = Notebook.decode(data.encode());
      fn(next);
      await persist(next);
      return true;
    } catch (_) {
      tell('تعذّر حفظ التغيير. بياناتك السابقة محفوظة.');
      return false;
    }
  }

  Future<void> open(String id, {Ledger? archived}) async {
    final adapter = GroupStorage(
      widget.storage,
      read: () => archived?.encode() ?? data.group(id).current.encode(),
      write: (book) async {
        if (archived != null) throw StateError('archive');
        final next = Notebook.decode(data.encode()),
            old = next.group(id).current;
        final b = Ledger.decode(book);
        if (old.entries.any((e) => !b.entries.any((v) => v.id == e.id)) ||
            old.members.any((p) => !b.members.any((v) => v.id == p.id))) {
          next.checkpoint('قبل المسح في ${old.name}');
        }
        next.group(id).current = b;
        await persist(next);
      },
    );
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Home(
          storage: adapter,
          onGroups: () => Navigator.pop(context),
          readOnly: archived != null,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> create() async {
    final a = await ask(
      context,
      'قطّة جديدة',
      const [
        FieldSpec('اسم المجموعة'),
        FieldSpec('المبلغ الافتراضي لكل عضو', money: true),
        FieldSpec('الرصيد الافتتاحي', money: true, zero: true, initial: '٠'),
      ],
      month: thisMonth,
      from: 2000 * 12,
      to: thisMonth,
      note:
          'كل مجموعة لها أعضاء وحسابات وصندوق مستقل. تقدر تخصص مبلغ كل عضو بعد إضافته. الرصيد الافتتاحي هو الموجود قبل أول دفعة ستسجّلها هنا.',
    );
    if (a == null) return;
    final id = newId();
    if (await change(
          (n) => n.groups.add(
            QattaGroup(
              id,
              Ledger(a.values[0], a.amount(2), {a.month: a.amount(1)}),
            ),
          ),
        ) &&
        mounted) {
      await open(id);
    }
  }

  Future<void> export({String? id}) async {
    try {
      final raw = id == null
          ? data.encode(withRecovery: false)
          : Notebook(groups: [data.group(id)]).encode(withRecovery: false);
      if (await widget.storage.export(raw)) tell('تم تصدير النسخة الاحتياطية');
    } catch (_) {
      tell('تعذّر تصدير النسخة الاحتياطية');
    }
  }

  Future<void> importBackup() async {
    try {
      final raw = await widget.storage.importFile();
      if (raw == null || !mounted) return;
      final incoming = Notebook.decode(raw);
      if (incoming.groups.isEmpty) throw const FormatException();
      final mode = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('استعادة نسخة احتياطية'),
          content: Text(
            'النسخة تحتوي ${ar(incoming.groups.length)} مجموعات. اختر طريقة الاستعادة.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'replace'),
              child: const Text('استبدال كل المجموعات'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'add'),
              child: const Text('إضافة المجموعات'),
            ),
          ],
        ),
      );
      if (mode == null || !mounted) return;
      if (mode == 'replace' &&
          !await confirm(
            context,
            'استبدال البيانات الحالية؟',
            'تُستبدل ${ar(data.groups.length)} مجموعات بالنسخة المختارة. تُحفظ نسخة استرجاع محلية قبل الاستبدال.',
            'تأكيد الاستبدال',
          )) {
        return;
      }
      await change((n) {
        n.checkpoint('قبل استعادة نسخة احتياطية');
        if (mode == 'replace') n.groups.clear();
        n.importGroups(incoming);
      });
    } catch (_) {
      tell('تعذّر قراءة النسخة. اختر ملف نسخة احتياطية صالحًا.');
    }
  }

  Future<void> options(QattaGroup g) async {
    final op = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  g.current.name,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              for (final (key, label, icon) in [
                ('copy', 'نسخ المجموعة بأعضائها', Icons.copy_all_outlined),
                ('renew', 'تجديد القطّة', Icons.restart_alt_rounded),
                ('history', 'الدورات السابقة', Icons.history_rounded),
                ('backup', 'تصدير نسخة المجموعة', Icons.ios_share_outlined),
                ('delete', 'حذف المجموعة بالكامل', Icons.delete_outline),
              ])
                ListTile(
                  leading: Icon(icon),
                  title: Text(label),
                  onTap: () => Navigator.pop(ctx, key),
                ),
            ],
          ),
        ),
      ),
    );
    if (op == null || !mounted) return;
    if (op == 'backup') {
      await export(id: g.id);
      return;
    }
    if (op == 'copy') {
      final a = await ask(
        context,
        'نسخ المجموعة',
        [
          FieldSpec(
            'اسم المجموعة الجديدة',
            initial: '${g.current.name} — نسخة',
          ),
        ],
        note:
            'تُنقل أسماء الأعضاء ومبالغهم الحالية. تبدأ التحصيلات والمصروفات والرصيد من الصفر.',
      );
      if (a != null) await change((n) => n.copyGroup(g.id, a.values.first));
      return;
    }
    if (op == 'history') {
      if (g.history.isEmpty) {
        tell('ما فيه دورات سابقة لهذه المجموعة بعد.');
        return;
      }
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('الدورات السابقة — للقراءة')),
              for (final (i, b) in g.history.indexed)
                ListTile(
                  title: Text('الدورة ${ar(i + 1)} · ${b.name}'),
                  subtitle: Text(
                    'من ${monthLabel(b.trackingStart)} · الرصيد ${cash(b.balance)} ر.ق',
                  ),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    open(g.id, archived: b);
                  },
                ),
            ],
          ),
        ),
      );
      return;
    }
    if (op == 'delete') {
      if (await confirm(
        context,
        'حذف المجموعة بالكامل؟',
        'تُحذف «${g.current.name}» وأعضاؤها وجميع دوراتها وسجلاتها. المجموعات الأخرى مستقلة. تُحفظ نسخة استرجاع محلية قبل الحذف.',
        'حذف المجموعة',
      )) {
        await change((n) {
          n.checkpoint('قبل حذف مجموعة');
          n.groups.removeWhere((v) => v.id == g.id);
        });
      }
      return;
    }
    var carryBalance = true, carryDues = true;
    final hasAdvance = g.current.entries.any(
      (e) => e.member != null && !e.extra && e.month! > thisMonth,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('تجديد القطّة'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'تُحفظ الدورة الحالية كاملة للرجوع إليها، وتبدأ دورة جديدة بنفس الأعضاء ومبالغهم من الشهر الحالي.',
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('ترحيل رصيد الصندوق'),
                subtitle: Text(
                  '${cash(g.current.balance)} ر.ق${hasAdvance ? ' · يشمل دفعات مقدّمة محفوظة' : ''}',
                ),
                value: carryBalance,
                onChanged: hasAdvance
                    ? null
                    : (v) => set(() => carryBalance = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('ترحيل المستحقات وحالة الشهر الحالي'),
                subtitle: const Text(
                  'يحفظ السداد الجزئي والكامل لهذا الشهر، والمبالغ غير المسدّدة من الشهور السابقة.',
                ),
                value: carryDues,
                onChanged: (v) => set(() => carryDues = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('بدء الدورة الجديدة'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await change(
        (n) => n.renew(g.id, carryBalance: carryBalance, carryDues: carryDues),
      );
    }
  }

  Future<void> recovery() async {
    final point = data.recovery;
    if (point == null) return;
    final op = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('آخر نسخة استرجاع محلية'),
        scrollable: true,
        content: Text(
          '${point.label}\n${ar(point.at.day)}/${ar(point.at.month)}/${ar(point.at.year)}\nتحتوي نسخة ما قبل المسح على السجلات والأسماء السابقة. يمكن حذفها نهائيًا من هنا. تصدير النسخ لا يشمل هذه النسخة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const Text('حذف نسخة الاسترجاع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'restore'),
            child: const Text('استرجاع البيانات'),
          ),
        ],
      ),
    );
    if (op == null || !mounted) return;
    if (op == 'restore') {
      if (await confirm(
        context,
        'استرجاع ما قبل المسح؟',
        'تستبدل هذه النسخة كل المجموعات الحالية، بما فيها التغييرات التي أضفتها بعدها.',
        'استرجاع',
      )) {
        try {
          await persist(Notebook.decode(point.data));
        } catch (_) {
          tell('تعذّر استرجاع النسخة. بياناتك الحالية محفوظة.');
        }
      }
    } else if (await confirm(
      context,
      'حذف نسخة الاسترجاع نهائيًا؟',
      'تُمسح النسخة المحلية السابقة. تبقى بيانات المجموعات الحالية كما هي.',
      'حذف النسخة',
    )) {
      await change((n) => n.recovery = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = data.groups
        .where((g) => g.current.name.contains(query))
        .toList();
    return AppBackdrop(
      child: Scaffold(
        body: SafeArea(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
                  children: [
                    Row(
                      children: [
                        const BrandMark(size: 48),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'دفتر القطه',
                            style: TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'الخصوصية والدعم',
                          onPressed: () =>
                              showAppPrivacy(context, widget.storage),
                          icon: const Icon(Icons.help_outline_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'كل قطّة لها حكايتها',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'مجموعات مستقلة. حسابات واضحة. محفوظة على آيفونك.',
                      style: TextStyle(color: muted, height: 1.7),
                    ),
                    const SizedBox(height: 22),
                    if (failed) ...[
                      const Text(
                        'تعذّر فتح البيانات. جرّب إعادة المحاولة أو استعد نسخة محفوظة.',
                      ),
                      TextButton(
                        onPressed: load,
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                    FilledButton.icon(
                      onPressed: saving || failed ? null : create,
                      icon: const Icon(Icons.add_rounded),
                      label: Text(
                        data.groups.isEmpty ? 'إنشاء دفتر جديد' : 'قطّة جديدة',
                      ),
                    ),
                    if (data.groups.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'ابحث عن مجموعة',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                        onChanged: (v) => setState(() => query = v.trim()),
                      ),
                      SectionHeading('مجموعاتك · ${ar(data.groups.length)}'),
                      for (final g in shown)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: GlassSurface(
                            child: ListTile(
                              key: ValueKey('group-${g.id}'),
                              contentPadding: const EdgeInsets.all(18),
                              title: Text(
                                g.current.name,
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 9),
                                child: Text(
                                  '${ar(g.current.members.where((p) => p.active(thisMonth)).length)} أعضاء\nالصندوق ${cash(g.current.balance)} ر.ق · مستحقات ${cash(g.current.members.fold<int>(0, (s, p) => s + g.current.dueTotal(p, thisMonth)))} ر.ق',
                                  style: const TextStyle(height: 1.9),
                                ),
                              ),
                              trailing: IconButton(
                                tooltip: 'خيارات ${g.current.name}',
                                onPressed: saving ? null : () => options(g),
                                icon: const Icon(Icons.more_horiz_rounded),
                              ),
                              onTap: saving ? null : () => open(g.id),
                            ),
                          ),
                        ),
                      if (shown.isEmpty)
                        const EmptyState('ما فيه مجموعة بهذا الاسم'),
                      TextButton.icon(
                        onPressed: saving ? null : () => export(),
                        icon: const Icon(Icons.ios_share_outlined),
                        label: const Text('تصدير نسخة لكل المجموعات'),
                      ),
                    ],
                    TextButton.icon(
                      onPressed: saving ? null : importBackup,
                      icon: const Icon(Icons.file_download_outlined),
                      label: const Text('استعادة نسخة احتياطية'),
                    ),
                    if (data.recovery != null)
                      TextButton.icon(
                        onPressed: saving ? null : recovery,
                        icon: const Icon(Icons.restore_rounded),
                        label: const Text('استرجاع ما قبل المسح'),
                      ),
                    if (saving)
                      const Center(child: CircularProgressIndicator()),
                    const SizedBox(height: 18),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.wifi_off_rounded, size: 16, color: muted),
                        SizedBox(width: 8),
                        Text(
                          'يعمل بدون إنترنت',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    const Credits(),
                  ],
                ),
        ),
      ),
    );
  }
}

class GroupStorage extends Storage {
  GroupStorage(this.base, {required this.read, required this.write});
  final Storage base;
  final String Function() read;
  final Future<void> Function(String) write;
  @override
  Future<String?> load() async => read();
  @override
  Future<void> save(String s) => write(s);
  @override
  Future<Map<String, bool>> preferences() => base.preferences();
  @override
  Future<bool> export(String s) => base.export(s);
  @override
  Future<String?> importFile() => base.importFile();
  @override
  Future<bool> shareImages(List<Uint8List> images, String title) =>
      base.shareImages(images, title);
  @override
  Future<bool> openUrl(String url) => base.openUrl(url);
}
