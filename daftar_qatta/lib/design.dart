import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ledger.dart';

const ink = Color(0xff123f36);
const muted = Color(0xff60766b);
const paper = Color(0xfff6f7f1);
const mint = Color(0xffe2eee5);
const gold = Color(0xffdfbf7d);
const line = Color(0xffdce5dd);

class VisualSettings extends InheritedWidget {
  const VisualSettings({
    super.key,
    required super.child,
    this.reduceMotion = false,
    this.reduceTransparency = false,
  });
  final bool reduceMotion, reduceTransparency;
  static VisualSettings? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VisualSettings>();
  static bool still(BuildContext context) =>
      (of(context)?.reduceMotion ?? false) ||
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);
  @override
  bool updateShouldNotify(VisualSettings old) =>
      reduceMotion != old.reduceMotion ||
      reduceTransparency != old.reduceTransparency;
}

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: ink,
    primary: ink,
    surface: paper,
    onSurface: ink,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Rubik',
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    textTheme: const TextTheme(
      bodyLarge: TextStyle(fontSize: 16, height: 1.55),
      bodyMedium: TextStyle(fontSize: 14, height: 1.55),
      bodySmall: TextStyle(fontSize: 12, height: 1.5),
      titleLarge: TextStyle(
        fontSize: 23,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w500,
        height: 1.45,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(
          fontFamily: 'Rubik',
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        textStyle: const TextStyle(
          fontFamily: 'Rubik',
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(46, 46),
        foregroundColor: ink,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: line),
      ),
      filled: true,
      fillColor: Colors.white.withValues(alpha: .8),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
      iconColor: muted,
      subtitleTextStyle: TextStyle(
        fontFamily: 'Rubik',
        color: muted,
        fontSize: 12,
        height: 1.65,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: .7),
  );
}

class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xffe9f0e7), Color(0xfffbfaf5), Color(0xfff1eee3)],
        stops: [0, .55, 1],
      ),
    ),
    child: child,
  );
}

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 22,
    this.blur = true,
    this.tint,
  });
  final Widget child;
  final double radius;
  final bool blur;
  final Color? tint;
  @override
  Widget build(BuildContext context) {
    final opaque =
        (VisualSettings.of(context)?.reduceTransparency ?? false) ||
        MediaQuery.highContrastOf(context);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: opaque
              ? [paper, paper]
              : [
                  (tint ?? Colors.white).withValues(alpha: .78),
                  (tint ?? Colors.white).withValues(alpha: .46),
                ],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: opaque ? line : Colors.white.withValues(alpha: .92),
          width: 1.2,
        ),
      ),
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: ink.withValues(alpha: .055),
            blurRadius: 28,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: blur && !opaque
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: body,
              )
            : body,
      ),
    );
  }
}

class GlassAction extends StatefulWidget {
  const GlassAction({
    super.key,
    required this.onPressed,
    this.label,
    this.icon,
    this.primary = false,
    this.selected = false,
    this.tooltip,
  });
  final VoidCallback? onPressed;
  final String? label, tooltip;
  final IconData? icon;
  final bool primary, selected;
  @override
  State<GlassAction> createState() => _GlassActionState();
}

class _GlassActionState extends State<GlassAction> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final disabled = widget.onPressed == null;
    final duration = VisualSettings.still(context)
        ? Duration.zero
        : const Duration(milliseconds: 140);
    final foreground = disabled
        ? muted
        : widget.primary
        ? Colors.white
        : ink;
    return Tooltip(
      message: widget.tooltip ?? widget.label ?? '',
      child: AnimatedScale(
        scale: pressed ? .97 : 1,
        duration: duration,
        child: GlassSurface(
          radius: 17,
          tint: widget.primary
              ? ink
              : widget.selected
              ? mint
              : null,
          child: Material(
            color: widget.primary
                ? ink.withValues(alpha: .94)
                : Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(17),
              onTap: disabled
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      widget.onPressed!();
                    },
              onTapDown: disabled
                  ? null
                  : (_) => setState(() => pressed = true),
              onTapCancel: () => setState(() => pressed = false),
              onTapUp: (_) => setState(() => pressed = false),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.label == null ? 10 : 14,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.icon != null)
                        Icon(widget.icon, size: 20, color: foreground),
                      if (widget.icon != null && widget.label != null)
                        const SizedBox(width: 7),
                      if (widget.label != null)
                        Flexible(
                          child: Text(
                            widget.label!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: foreground,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FloatingNav extends StatelessWidget {
  const FloatingNav({super.key, required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int>? onChanged;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: GlassSurface(
        radius: 28,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            children: [
              for (final (i, item) in [
                (Icons.calendar_month_outlined, 'التحصيل'),
                (Icons.account_balance_wallet_outlined, 'الصندوق'),
                (Icons.group_outlined, 'المجموعة'),
              ].indexed)
                Expanded(
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: onChanged == null
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              onChanged!(i);
                            },
                      child: AnimatedContainer(
                        duration: VisualSettings.still(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        decoration: BoxDecoration(
                          color: i == index ? ink : Colors.transparent,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 10,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              item.$1,
                              size: 22,
                              color: i == index ? Colors.white : muted,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.$2,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: i == index ? Colors.white : muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 48, this.progress = 1});
  final double size, progress;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'شعار دفتر القطه',
    image: true,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff285d4d), ink],
        ),
        borderRadius: BorderRadius.circular(size * .30),
        border: Border.all(color: Colors.white.withValues(alpha: .20)),
        boxShadow: [
          BoxShadow(
            color: ink.withValues(alpha: .12),
            blurRadius: size * .30,
            offset: Offset(0, size * .10),
          ),
        ],
      ),
      child: CustomPaint(painter: _Mark(progress)),
    ),
  );
}

class _Mark extends CustomPainter {
  _Mark(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 3; i++) {
      final angle = -math.pi / 2 + i * math.pi * 2 / 3;
      final settle = Curves.easeOutCubic.transform(
        ((progress - i * .11) / .78).clamp(0, 1),
      );
      canvas.save();
      canvas.translate(
        math.cos(angle + .8) * (1 - settle) * 14,
        math.sin(angle + .8) * (1 - settle) * 14,
      );
      brush.color = [
        gold,
        const Color(0xffeaf3dd),
        const Color(0xff9bc5a7),
      ][i].withValues(alpha: settle);
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(50, 50), radius: 27),
        angle,
        math.pi * .48,
        false,
        brush,
      );
      canvas.restore();
    }
    canvas.drawCircle(
      const Offset(50, 50),
      5 * progress,
      Paint()..color = gold.withValues(alpha: progress),
    );
  }

  @override
  bool shouldRepaint(_Mark old) => old.progress != progress;
}

class LaunchReveal extends StatefulWidget {
  const LaunchReveal({super.key, required this.child});
  final Widget child;
  @override
  State<LaunchReveal> createState() => _LaunchRevealState();
}

class _LaunchRevealState extends State<LaunchReveal>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  @override
  void initState() {
    super.initState();
    controller.forward();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (VisualSettings.still(context)) controller.value = 1;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    child: widget.child,
    builder: (context, child) {
      final fade = Curves.easeInOut.transform(
        ((controller.value - .72) / .28).clamp(0, 1),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          child!,
          if (controller.value < 1)
            Positioned.fill(
              child: ExcludeSemantics(
                child: AbsorbPointer(
                  child: Opacity(
                    opacity: 1 - fade,
                    child: AppBackdrop(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            BrandMark(
                              size: 106,
                              progress: (controller.value / .66).clamp(0, 1),
                            ),
                            const SizedBox(height: 26),
                            Opacity(
                              opacity: ((controller.value - .26) / .30).clamp(
                                0,
                                1,
                              ),
                              child: const Text(
                                'دفتر القطه',
                                style: TextStyle(
                                  fontFamily: 'Rubik',
                                  decoration: TextDecoration.none,
                                  fontSize: 27,
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                            ),
                            const SizedBox(height: 22),
                            Opacity(
                              opacity: ((controller.value - .38) / .25).clamp(
                                0,
                                1,
                              ),
                              child: const Credits(compact: true),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => GlassSurface(
    blur: false,
    radius: 24,
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0)
            Divider(
              height: 1,
              indent: 18,
              endIndent: 18,
              color: ink.withValues(alpha: .07),
            ),
          child,
        ],
      ],
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
        ),
        if (action != null) ...[const SizedBox(width: 8), action!],
      ],
    ),
  );
}

class Money extends StatelessWidget {
  const Money(this.value, {super.key, this.size = 34, this.color = ink});
  final int value;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: cash(value),
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        TextSpan(
          text: ' ر.ق',
          style: TextStyle(fontSize: size * .43, fontWeight: FontWeight.w400),
        ),
      ],
    ),
    style: TextStyle(color: color, height: 1.5),
  );
}

class BalanceCard extends StatelessWidget {
  const BalanceCard({
    super.key,
    required this.caption,
    required this.amount,
    required this.footer,
    this.progress,
  });
  final String caption;
  final int amount;
  final Widget footer;
  final double? progress;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xff295e4c), Color(0xff123d35)],
      ),
      borderRadius: BorderRadius.circular(28),
      boxShadow: [
        BoxShadow(
          color: ink.withValues(alpha: .15),
          blurRadius: 30,
          offset: const Offset(0, 12),
        ),
      ],
      border: Border.all(color: Colors.white.withValues(alpha: .35)),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: Color(0xffe5eee3), fontSize: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(caption, style: const TextStyle(fontSize: 14)),
              ),
              const Icon(
                Icons.account_balance_wallet_outlined,
                color: Color(0xffb9d2b9),
                size: 22,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Money(amount, size: 39, color: Colors.white),
          const SizedBox(height: 20),
          if (progress != null) ...[
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progress),
              duration: VisualSettings.still(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 600),
              builder: (context, value, child) => LinearProgressIndicator(
                value: value,
                color: gold,
                backgroundColor: Colors.white.withValues(alpha: .14),
                minHeight: 5,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 16),
          ],
          footer,
        ],
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key, this.icon = Icons.group_outlined});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
    child: Column(
      children: [
        Icon(icon, size: 28, color: muted),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted, fontSize: 14, height: 1.7),
        ),
      ],
    ),
  );
}

class InitialBadge extends StatelessWidget {
  const InitialBadge(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: ink.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(15),
    ),
    child: Text(
      name.characters.first,
      style: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w500,
        color: ink,
      ),
    ),
  );
}

const ownerArabic = 'احمد العاوي';
const ownerEnglish = 'Ahmad Al-awi';

class Credits extends StatelessWidget {
  const Credits({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'جميع الحقوق محفوظة',
        style: TextStyle(
          fontFamily: 'Rubik',
          decoration: TextDecoration.none,
          fontSize: compact ? 9 : 10,
          color: muted,
          height: 1.7,
        ),
      ),
      Text(
        ownerArabic,
        style: TextStyle(
          fontFamily: 'Rubik',
          decoration: TextDecoration.none,
          fontSize: compact ? 11 : 12,
          color: ink,
          fontWeight: FontWeight.w500,
          height: 1.7,
        ),
      ),
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Text(
          '© $ownerEnglish',
          style: TextStyle(
            fontFamily: 'Rubik',
            decoration: TextDecoration.none,
            fontSize: 10,
            color: muted,
            height: 1.7,
          ),
        ),
      ),
    ],
  );
}

class DebtMark extends StatelessWidget {
  const DebtMark({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'عليه مستحقات غير مسدّدة',
    child: Container(
      width: 18,
      height: 18,
      decoration: const BoxDecoration(
        color: Color(0xffeddbb1),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.priority_high_rounded,
        color: Color(0xff7d5923),
        size: 13,
      ),
    ),
  );
}
