import 'package:flutter/material.dart';
import 'storage.dart';

const supportUrl = 'https://x6one.github.io/padel-pulse-support/qatta/';
const privacyUrl = '${supportUrl}privacy.html';
const supportEmail = 'xi6one@gmail.com';

Future<void> showAppPrivacy(
  BuildContext context,
  Storage storage,
) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: const Text('الخصوصية والدعم'),
    content: const SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'يحفظ دفتر القطه أسماء المجموعات والأعضاء والاستحقاقات والدفعات والمصروفات داخل التطبيق على جهازك. يعمل التسجيل بدون إنترنت، ولا نجمع بياناتك أو نرسلها إلى خادم للمطوّر.',
          ),
          SizedBox(height: 12),
          Text(
            'تختار بنفسك تصدير النسخ الاحتياطية ومشاركة الكشف. الملفات المصدّرة تحتوي على البيانات التي سجّلتها. وقد تشمل نسخة الجهاز الاحتياطية بيانات التطبيق وفق إعدادات Apple.',
          ),
          SizedBox(height: 12),
          Text(
            'يمكنك تعديل الأعضاء وحذفهم وحذف المجموعة وسجلاتها من أدوات التطبيق. تُحفظ نسخة استرجاع محلية واحدة قبل المسح وقد تحتوي أسماء وسجلات محذوفة، ويمكن حذفها من شاشة المجموعات. النسخ التي صدّرتها والملفات المشتركة تُدار من مكان حفظها. حذف التطبيق يزيل بياناته المحلية.',
          ),
          SizedBox(height: 12),
          Text('للمساعدة وطلبات الخصوصية'),
          SelectableText(supportEmail, textDirection: TextDirection.ltr),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () async {
          final opened = await storage.openUrl(privacyUrl);
          if (!opened && ctx.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تعذّر فتح الصفحة. حاول عند الاتصال بالإنترنت.'),
              ),
            );
          }
        },
        child: const Text('السياسة الكاملة'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('إغلاق'),
      ),
    ],
  ),
);
