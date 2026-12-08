import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../../ui.dart';

/// A bill as a statement slip (owner 2026-12-04, mock "Card page bill UX" C,
/// "ทำสี ทำกรอบ ให้มันเด่นๆ"): a tinted card with a dashed frame in [tone],
/// its title and due pill, the lines it came from with dotted leaders (a
/// line may fold its [StatementLine.details] open), a dashed rule, the
/// total in big figures and one [action] under it.
class StatementBillCard extends StatelessWidget {
  const StatementBillCard({
    required this.title,
    required this.lines,
    required this.totalLabel,
    required this.total,
    this.due,
    this.tone = Tone.warning,
    this.action,
    super.key,
  });

  final String title;

  /// The due pill ("ครบพรุ่งนี้ 5 ธ.ค.").
  final String? due;

  /// warning = due soon, danger = late: the frame, tint and pill.
  final Tone tone;
  final List<StatementLine> lines;
  final String totalLabel;
  final double total;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final color = tone.color(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const radius = 18.0;
    return CustomPaint(
      foregroundPainter: _DashedFrame(color: color, radius: radius),
      child: Container(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            color.withValues(alpha: 0.08),
            scheme.surfaceContainer,
          ),
          borderRadius: BorderRadius.circular(radius),
        ),
        padding: const EdgeInsets.all(PpForgeSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                PpForgeIcon(AppIcons.receipt, color: color),
                const SizedBox(width: PpForgeSpacing.sm),
                Expanded(
                  child: Text(
                    title,
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (due != null) PpForgeBadge(label: due!, tone: tone),
              ],
            ),
            const SizedBox(height: PpForgeSpacing.md),
            for (final l in lines) _LineView(line: l),
            const SizedBox(height: PpForgeSpacing.sm),
            CustomPaint(
              size: const Size(double.infinity, 1),
              painter: _DashedRule(color: color.withValues(alpha: 0.6)),
            ),
            const SizedBox(height: PpForgeSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    totalLabel,
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                MoneyText(
                  total,
                  tone: MoneyTone.expense,
                  style: text.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            if (action != null) ...[
              const SizedBox(height: PpForgeSpacing.md),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// One line of a [StatementBillCard]: label ····· value; with [details] it
/// folds them open on tap ([open]).
class StatementLine {
  const StatementLine({
    required this.label,
    required this.value,
    this.details = const [],
    this.open = false,
    this.onToggle,
  });

  final String label;
  final String value;
  final List<StatementDetail> details;
  final bool open;
  final VoidCallback? onToggle;
}

/// A folded row under a [StatementLine] ("คอมประกอบ · งวด 1/12  ฿3,575.17").
class StatementDetail {
  const StatementDetail({required this.label, required this.value, this.sub});

  final String label;
  final String? sub;
  final String value;
}

class _LineView extends StatelessWidget {
  const _LineView({required this.line});

  final StatementLine line;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final foldable = line.details.isNotEmpty;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Row(
        children: [
          Text(line.label, style: muted),
          if (foldable)
            PpForgeIcon(
              line.open ? AppIcons.collapse : AppIcons.expand,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          const SizedBox(width: PpForgeSpacing.xs),
          Expanded(
            child: CustomPaint(
              size: const Size(double.infinity, 1),
              painter: _DashedRule(
                color: scheme.outlineVariant,
                dash: 2,
                gap: 3,
              ),
            ),
          ),
          const SizedBox(width: PpForgeSpacing.xs),
          Text(line.value, style: text.bodyMedium),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (foldable)
          InkWell(
            onTap: line.onToggle,
            borderRadius: BorderRadius.circular(8),
            child: row,
          )
        else
          row,
        if (foldable && line.open)
          for (final d in line.details)
            Padding(
              padding: const EdgeInsets.only(
                left: PpForgeSpacing.md,
                bottom: PpForgeSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.label,
                          style: text.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (d.sub != null)
                          Text(
                            d.sub!,
                            style: text.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(d.value, style: text.bodySmall),
                ],
              ),
            ),
      ],
    );
  }
}

/// A dashed rounded frame around the card.
class _DashedFrame extends CustomPainter {
  _DashedFrame({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final PathMetric m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedFrame old) =>
      old.color != color || old.radius != radius;
}

/// A horizontal dashed / dotted rule across its width.
class _DashedRule extends CustomPainter {
  _DashedRule({required this.color, this.dash = 6, this.gap = 4});

  final Color color;
  final double dash;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashedRule old) => old.color != color;
}
