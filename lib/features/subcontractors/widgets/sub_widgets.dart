import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../models/subcontractor.dart';

/// White card used across the subcontractor screens.
class SubCard extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final Color? borderColor;

  const SubCard({super.key, this.title, required this.children, this.borderColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor ?? AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(title!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.darkText)),
            ),
          ...children,
        ],
      ),
    );
  }
}

class SubBadge extends StatelessWidget {
  final String label;
  final Color color;

  const SubBadge(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

/// A label with its value, sized to its content so it wraps on phones.
class SubFigure extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const SubFigure(this.label, this.value, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color ?? AppColors.darkText)),
        Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
      ],
    );
  }
}

class SubNotice extends StatelessWidget {
  final String text;
  final Color color;
  final Widget? action;

  const SubNotice(this.text, {super.key, this.color = const Color(0xFFDC2626), this.action});

  @override
  Widget build(BuildContext context) {
    return SubCard(
      borderColor: color,
      children: [
        Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
        ?action,
      ],
    );
  }
}

const subMuted = TextStyle(fontSize: 12.5, color: AppColors.textMuted);

/// Badges for a contract: grade, and exclusion or completion when they apply.
List<Widget> contractBadges(SubcontractorContract c) => [
      SubBadge(c.performance.grade.label, c.performance.grade.color),
      if (c.performance.isExcluded) const SubBadge('EXCLUDED FROM SITE', Color(0xFFDC2626)),
      if (c.isCompleted) const SubBadge('Completed', Color(0xFF64748B)),
      if (c.isInactive) const SubBadge('Inactive company', AppColors.inProgress),
    ];
