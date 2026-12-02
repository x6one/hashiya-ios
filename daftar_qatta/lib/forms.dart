import 'package:flutter/material.dart';
import 'ledger.dart';

import 'design.dart';

class FieldSpec {
  const FieldSpec(
    this.label, {
    this.initial = '',
    this.money = false,
    this.zero = false,
    this.optional = false,
  });
  final String label, initial;
  final bool money, zero, optional;
}

class Answers {
  Answers(this.values, this.month);
  final List<String> values;
  final int month;
  int amount(int i) => parseCash(values[i])!;
}

Future<int?> chooseMonth(
  BuildContext context,
  int initial,
  int from,
  int to, {
  String? purpose,
}) {
  int year = initial ~/ 12;
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (purpose != null) Text(purpose),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'السنة السابقة',
                  onPressed: year > from ~/ 12 ? () => set(() => year--) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
                Text(ar(year)),
                IconButton(
                  tooltip: 'السنة التالية',
                  onPressed: year < to ~/ 12 ? () => set(() => year++) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
              ],
            ),
          ],
        ),
        content: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 5,
              children: [
                for (int n = 0; n < 12; n++)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: year * 12 + n == initial ? mint : null,
                    ),
                    onPressed: year * 12 + n >= from && year * 12 + n <= to
                        ? () => Navigator.pop(ctx, year * 12 + n)
                        : null,
                    child: Text(months[n]),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<Answers?> ask(
  BuildContext context,
  String title,
  List<FieldSpec> fields, {
  int? month,
  int? from,
  int? to,
  String monthTitle = 'شهر البداية',
  String? note,
}) => showDialog<Answers>(
  context: context,
  builder: (_) => _Fields(title, fields, month, from, to, monthTitle, note),
);

class _Fields extends StatefulWidget {
  const _Fields(
    this.title,
    this.fields,
    this.month,
    this.from,
    this.to,
    this.monthTitle,
    this.note,
  );
  final String title, monthTitle;
  final String? note;
  final List<FieldSpec> fields;
  final int? month, from, to;
  @override
  State<_Fields> createState() => _FieldsState();
}

class _FieldsState extends State<_Fields> {
  final key = GlobalKey<FormState>();
  late final ctrls = [
    for (final f in widget.fields) TextEditingController(text: f.initial),
  ];
  late int month = widget.month ?? thisMonth;
  @override
  void dispose() {
    for (final c in ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(widget.note!),
            ),
          for (final (i, f) in widget.fields.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextFormField(
                controller: ctrls[i],
                keyboardType: f.money
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText: f.label,
                  suffixText: f.money ? 'ر.ق' : null,
                ),
                validator: (s) {
                  if (f.optional && (s ?? '').trim().isEmpty) return null;
                  if (f.money) {
                    final v = parseCash(s ?? '');
                    return v == null || (!f.zero && v == 0)
                        ? 'أدخل مبلغًا صحيحًا'
                        : null;
                  }
                  return (s ?? '').trim().isEmpty || s!.trim().length > 120
                      ? 'اكتب من حرف إلى ١٢٠ حرفًا'
                      : null;
                },
              ),
            ),
          if (widget.month != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(widget.monthTitle),
              subtitle: Text(monthLabel(month)),
              trailing: const Icon(Icons.calendar_month_outlined),
              onTap: () async {
                final v = await chooseMonth(
                  context,
                  month,
                  widget.from!,
                  widget.to!,
                );
                if (v != null && mounted) setState(() => month = v);
              },
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () {
          if (key.currentState!.validate()) {
            Navigator.pop(
              context,
              Answers([for (final c in ctrls) c.text.trim()], month),
            );
          }
        },
        child: const Text('حفظ'),
      ),
    ],
  );
}

Future<bool> confirm(
  BuildContext c,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
