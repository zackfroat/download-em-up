import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../subcontractors/models/subcontractor.dart' show formatDate;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/meeting.dart';

const itemTitle = TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.darkText);

/// Meetings as cards. Tapping one opens it.
class MeetingList extends StatelessWidget {
  final List<Meeting> meetings;
  final String emptyText;
  final ValueChanged<Meeting> onOpen;

  const MeetingList({super.key, required this.meetings, required this.emptyText, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    if (meetings.isEmpty) return SubCard(children: [Text(emptyText, style: subMuted)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final m in meetings)
        TapCard(
          onTap: () => onOpen(m),
          children: [
            Wrap(spacing: 8, runSpacing: 4, children: [
              SubBadge(m.type.label, AppColors.textMuted),
              SubBadge('Follow-up: ${m.followUp.label}', m.followUp.color),
              m.isDistributed
                  ? const SubBadge('Minutes distributed', AppColors.successGreen)
                  : const SubBadge('Minutes not distributed', Color(0xFFB45309)),
            ]),
            const SizedBox(height: 6),
            Text(m.title, style: itemTitle),
            Text('${formatDate(m.date)}  •  ${m.project}', style: subMuted),
            Text(
              '${m.outstanding.length} of ${m.actions.length} action items outstanding'
              '  •  ${m.documentCount} ${m.documentCount == 1 ? 'document' : 'documents'}',
              style: subMuted,
            ),
          ],
        ),
    ]);
  }
}

/// Action items with the meeting they come from. Tapping one opens the meeting.
class ActionList extends StatelessWidget {
  final List<(Meeting, MeetingAction)> actions;
  final String emptyText;
  final ValueChanged<Meeting> onOpen;

  const ActionList({super.key, required this.actions, required this.emptyText, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return SubCard(children: [Text(emptyText, style: subMuted)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (meeting, action) in actions)
        TapCard(
          onTap: () => onOpen(meeting),
          children: [
            ActionSummary(action),
            Text('${meeting.title}  •  ${meeting.project}', style: subMuted),
          ],
        ),
    ]);
  }
}

class ActionSummary extends StatelessWidget {
  final MeetingAction action;

  const ActionSummary(this.action, {super.key});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(action.description, style: itemTitle),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 4, children: [
        SubBadge(action.status.label, action.status.color),
        SubBadge('${action.priority.label} priority', action.priority.color),
        if (action.isOverdue) const SubBadge('Overdue', Color(0xFFDC2626)),
      ]),
      const SizedBox(height: 4),
      Text('PIC: ${action.pic}  •  Target: ${formatDate(action.dueOn)}', style: subMuted),
    ]);
  }
}

/// A card that opens something.
class TapCard extends StatelessWidget {
  final VoidCallback onTap;
  final List<Widget> children;

  const TapCard({super.key, required this.onTap, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.borderLight),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)),
              const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ]),
          ),
        ),
      ),
    );
  }
}
