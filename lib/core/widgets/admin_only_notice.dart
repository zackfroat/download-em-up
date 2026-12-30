import 'package:flutter/material.dart';
import '../constants/colors.dart';

/// Shown to staff in place of an action that only Admin accounts may perform.
class AdminOnlyNotice extends StatelessWidget {
  final String action;

  const AdminOnlyNotice({super.key, required this.action});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.offWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.textMuted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$action (Admin Only)',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
