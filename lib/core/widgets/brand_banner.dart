import 'package:flutter/material.dart';
import '../constants/colors.dart';

/// Dark slate banner with a leading picture, a heading and an optional button.
class BrandBanner extends StatelessWidget {
  final Widget leading;
  final String title;
  final String text;
  final Widget? action;

  const BrandBanner({super.key, required this.leading, required this.title, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.navy, AppColors.darkText]),
        borderRadius: BorderRadius.circular(16),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final heading = Row(
          children: [
            leading,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(text, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, height: 1.4)),
                ],
              ),
            ),
            if (action != null && !isNarrow) ...[const SizedBox(width: 16), action!],
          ],
        );
        if (action == null || !isNarrow) return heading;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [heading, const SizedBox(height: 14), action!],
        );
      }),
    );
  }
}
