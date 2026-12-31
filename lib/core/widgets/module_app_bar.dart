import 'package:flutter/material.dart';
import '../constants/colors.dart';
import 'inside_team_logo.dart';

/// The header shared by every page opened from the dashboard.
class ModuleAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;

  /// Module code such as MOD-07. Left out on pages that are not a module.
  final String? code;
  final String subtitle;
  final List<Widget> actions;

  const ModuleAppBar({
    super.key,
    required this.title,
    required this.subtitle,
    this.code,
    this.actions = const [],
  });

  @override
  Size get preferredSize => const Size.fromHeight(65);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      toolbarHeight: 64,
      titleSpacing: 0,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1, color: AppColors.borderLight),
      ),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: AppColors.darkText),
        tooltip: 'Back',
        onPressed: () => Navigator.maybePop(context),
      ),
      title: Row(
        children: [
          const InsideTeamMark(size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.darkText),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(children: [
                    if (code != null)
                      TextSpan(
                        text: '$code  ',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.brand),
                      ),
                    TextSpan(text: subtitle),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [...actions, const SizedBox(width: 8)],
    );
  }
}
