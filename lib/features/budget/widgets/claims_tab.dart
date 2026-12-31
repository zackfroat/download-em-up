import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../subcontractors/models/subcontractor.dart' show formatDate;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/budget.dart';

/// A list of claims. Tapping one opens it.
class ClaimList extends StatelessWidget {
  final List<Claim> claims;
  final String emptyText;
  final ValueChanged<Claim> onOpen;

  const ClaimList({super.key, required this.claims, required this.emptyText, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    if (claims.isEmpty) return SubCard(children: [Text(emptyText, style: subMuted)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          '${claims.length} ${claims.length == 1 ? 'claim' : 'claims'}, ${formatRm(claims.fold(0, (sum, c) => sum + c.sen))} in total',
          style: subMuted,
        ),
      ),
      for (final c in claims)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.borderLight),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onOpen(c),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(c.number, style: subMuted),
                        SubBadge(c.status.label, c.status.color),
                        if (c.similar.isNotEmpty && c.status.isWaiting) const SubBadge('Possible duplicate', Color(0xFFB45309)),
                      ]),
                      const SizedBox(height: 4),
                      Text(
                        '${c.category}: ${c.subcategory}',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.darkText),
                      ),
                      Text(c.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: subMuted),
                      Text('${formatDate(c.date)}  •  ${c.project}  •  ${c.claimant}', style: subMuted),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Text(formatRm(c.sen), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.darkText)),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}
