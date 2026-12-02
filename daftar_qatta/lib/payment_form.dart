import 'package:flutter/material.dart';
import 'ledger.dart';

Future<bool> receivePayment(
  BuildContext context,
  Ledger book,
  String id,
  List<int> months,
  Future<bool> Function(int, ExcessPolicy) save,
) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) =>
      _PaymentDialog(book: book, id: id, months: months, save: save),
).then((v) => v ?? false);

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({
    required this.book,
    required this.id,
    required this.months,
    required this.save,
  });
  final Ledger book;
  final String id;
  final List<int> months;
  final Future<bool> Function(int, ExcessPolicy) save;
  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final form = GlobalKey<FormState>();
  late final expected = widget.months.toSet().fold<int>(
    0,
    (sum, m) => sum + widget.book.remaining(widget.book.person(widget.id), m),
  );
  late final amount = TextEditingController(
    text: expected == 0 ? '' : cash(expected),
  );
  ExcessPolicy policy = ExcessPolicy.extra;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final ok = await widget.save(parseCash(amount.text)!, policy);
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context, true);
        return;
      }
      setState(
        () =>
            error = 'تعذّر تسجيل الدفعة. راجع المبلغ والشهور وحاول مرة ثانية.',
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'تعذّر تسجيل الدفعة. المدخلات محفوظة هنا للمحاولة مرة ثانية.',
        );
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final value = parseCash(amount.text) ?? 0,
        excess = (value - expected).clamp(0, maxAmount);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text('استلام دفعة · ${widget.book.person(widget.id).name}'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('المتبقي للشهور المختارة ${cash(expected)} ر.ق'),
              const SizedBox(height: 8),
              Text(
                widget.months.map(monthLabel).join('، '),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: amount,
                autofocus: true,
                enabled: !busy,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'المبلغ المستلم فعليًا',
                  suffixText: 'ر.ق',
                ),
                onChanged: (_) => setState(() {}),
                validator: (s) {
                  final a = parseCash(s ?? '');
                  return a == null || a == 0 ? 'أدخل مبلغًا أكبر من صفر' : null;
                },
              ),
              if (value > 0 && value < expected)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('سداد جزئي · يبقى ${cash(expected - value)} ر.ق'),
                ),
              if (excess > 0) ...[
                const SizedBox(height: 16),
                Text('فيه زيادة ${cash(excess)} ر.ق. كيف نحسبها؟'),
                RadioGroup<ExcessPolicy>(
                  groupValue: policy,
                  onChanged: (v) {
                    if (!busy) {
                      setState(() => policy = v!);
                    }
                  },
                  child: Column(
                    children: [
                      RadioListTile<ExcessPolicy>(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('مساهمة إضافية لهذا الشهر'),
                        value: ExcessPolicy.extra,
                        enabled: !busy,
                      ),
                      RadioListTile<ExcessPolicy>(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('دفعة مقدّمة للشهور القادمة'),
                        subtitle: const Text(
                          'تُوزّع من الشهر القادم حسب مبلغ العضو. تدخل الصندوق مرة واحدة.',
                        ),
                        value: ExcessPolicy.advance,
                        enabled: !busy,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'أكّد بعد استلام المبلغ. هذا تسجيل للحسابات داخل الجهاز.',
                style: TextStyle(fontSize: 12, height: 1.7),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(busy ? 'جارٍ الحفظ…' : 'تأكيد الاستلام'),
          ),
        ],
      ),
    );
  }
}
