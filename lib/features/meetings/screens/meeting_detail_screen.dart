import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../auth/models/user_profile.dart';
import '../../projects/models/project.dart';
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow, formatDate;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/meeting.dart';
import '../services/meeting_api.dart';
import '../widgets/meeting_forms.dart';
import '../widgets/meeting_lists.dart';
import '../widgets/minutes_card.dart';

/// One meeting with everything recorded about it. Each change is saved at once.
class MeetingDetailScreen extends StatefulWidget {
  final String meetingId;
  final UserProfile user;
  final List<Project> projects;

  const MeetingDetailScreen({super.key, required this.meetingId, required this.user, required this.projects});

  @override
  State<MeetingDetailScreen> createState() => _MeetingDetailScreenState();
}

class _MeetingDetailScreenState extends State<MeetingDetailScreen> {
  Meeting? _meeting;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    Meeting? loaded;
    String? error;
    try {
      loaded = await MeetingApi.detail(widget.meetingId);
    } on ProjectException catch (e) {
      error = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _meeting = loaded ?? _meeting;
      _error = error;
    });
  }

  Future<void> _reloadIf(Future<bool> saved) async {
    if (await saved && mounted) await _load();
  }

  Future<void> _edit() async {
    if (await showMeetingForm(context, projects: widget.projects, meeting: _meeting) != null && mounted) await _load();
  }

  /// Asks first. Returns true once [action] is done.
  Future<bool> _confirm(String title, String text, String button, Future<void> Function() action) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: Text(button)),
        ],
      ),
    );
    if (sure != true) return false;
    try {
      await action();
      return true;
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return false;
    }
  }

  Future<void> _deleteItem(String kind, String label, DbRow item, String text) => _reloadIf(_confirm(
        'Delete $label?',
        text,
        'Delete',
        () => MeetingApi.deleteItem(widget.meetingId, kind, item['id'] as String),
      ));

  Future<void> _deleteMeeting() async {
    final deleted = await _confirm(
      'Delete this meeting?',
      '"${_meeting!.title}" and its discussion points, decisions, action items and minutes will be deleted. This cannot be undone.',
      'Delete Meeting',
      () => MeetingApi.delete(widget.meetingId),
    );
    if (deleted && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final m = _meeting;
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text('Meeting Record'),
        actions: [
          IconButton(onPressed: _load, tooltip: 'Reload', icon: const Icon(Icons.refresh_rounded)),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_error != null) SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Reload'))),
              if (m != null) ...[
                _info(m),
                LayoutBuilder(builder: (context, box) {
                  final record = [_points(m), _decisions(m), _actions(m)];
                  final followUp = [_minutes(m), _distribution(m)];
                  return box.maxWidth > 760
                      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(flex: 3, child: Column(children: record)),
                          const SizedBox(width: 16),
                          Expanded(flex: 2, child: Column(children: followUp)),
                        ])
                      : Column(children: [...record, ...followUp]);
                }),
              ] else if (_error == null)
                const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _info(Meeting m) => SubCard(children: [
        Wrap(spacing: 8, runSpacing: 6, children: [
          SubBadge(m.type.label, AppColors.textMuted),
          SubBadge('Follow-up: ${m.followUp.label}', m.followUp.color),
        ]),
        const SizedBox(height: 8),
        Text(m.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.darkText)),
        const SizedBox(height: 4),
        Text('${formatDate(m.date)}  •  ${m.project}', style: const TextStyle(color: AppColors.darkText)),
        Text('Recorded by ${m.createdBy}', style: subMuted),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: _edit, child: const Text('Edit Details')),
          if (m.canDelete)
            TextButton(
              onPressed: _deleteMeeting,
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
              child: const Text('Delete Meeting'),
            ),
        ]),
      ]);

  Widget _points(Meeting m) => _section(
        'Discussion Points',
        empty: 'No discussion points yet.',
        addLabel: 'Add Discussion Point',
        onAdd: () => _reloadIf(showPointForm(context, m)),
        items: [
          for (final (i, p) in m.points.indexed)
            _item(
              'Discussion Point ${i + 1}',
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${i + 1}. ${p['topic']}', style: itemTitle),
                if (p['notes'] != null) Text(p['notes'] as String, style: const TextStyle(fontSize: 13.5)),
              ]),
              onEdit: () => _reloadIf(showPointForm(context, m, p)),
              onDelete: () => _deleteItem('point', 'discussion point', p, 'Decisions linked to it are kept without the link.'),
            ),
        ],
      );

  Widget _decisions(Meeting m) => _section(
        'Decisions',
        empty: 'No decisions yet.',
        addLabel: 'Add Decision',
        onAdd: () => _reloadIf(showDecisionForm(context, m)),
        items: [
          for (final (i, d) in m.decisions.indexed)
            _item(
              'Decision ${i + 1}',
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d['decision'] as String, style: itemTitle),
                for (final (n, p) in m.points.indexed)
                  if ((d['point_ids'] as List).contains(p['id'])) Text('From point ${n + 1}: ${p['topic']}', style: subMuted),
              ]),
              onEdit: () => _reloadIf(showDecisionForm(context, m, d)),
              onDelete: () => _deleteItem('decision', 'decision', d, 'This cannot be undone.'),
            ),
        ],
      );

  Widget _actions(Meeting m) => _section(
        'Action Items',
        empty: 'No action items yet.',
        addLabel: 'Add Action Item',
        onAdd: () => _reloadIf(showActionForm(context, m)),
        items: [
          for (final (i, a) in m.actions.indexed)
            _item(
              'Action Item ${i + 1}',
              ActionSummary(a),
              onEdit: () => _reloadIf(showActionForm(context, m, a.row)),
              onDelete: () => _deleteItem('action', 'action item', a.row, 'To keep a record of finished work, set its status to Completed instead.'),
            ),
        ],
      );

  Widget _minutes(Meeting m) => MinutesCard(
        meeting: m,
        userId: widget.user.id,
        onChanged: _load,
        onDelete: (d) => _deleteItem('document', 'document', d, '"${d['file_name']}" will be deleted. This cannot be undone.'),
      );

  Widget _distribution(Meeting m) => SubCard(title: 'Distribution & Follow-Up', children: [
        Wrap(spacing: 8, runSpacing: 6, children: [
          m.isDistributed
              ? const SubBadge('Minutes distributed', AppColors.successGreen)
              : const SubBadge('Minutes not distributed', Color(0xFFB45309)),
        ]),
        const SizedBox(height: 8),
        if (m.isDistributed) ...[
          Text('Distribution date: ${formatDate(m.distributedOn)}'),
          if (m.distributedTo != null) Text('Distributed to: ${m.distributedTo}'),
        ],
        Text('Follow-up status: ${m.followUp.label}'),
        Text('Outstanding action items: ${m.outstanding.length}'),
        Text('Overdue action items: ${m.overdue.length}'),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
            onPressed: () => _reloadIf(showDistributionForm(context, m)),
            child: Text(m.isDistributed ? 'Edit Distribution' : 'Mark as Distributed'),
          ),
          if (m.isDistributed)
            TextButton(
              onPressed: () => _reloadIf(_confirm(
                'Mark as not distributed?',
                'The distribution date and recipients will be cleared.',
                'Mark as Not Distributed',
                () => MeetingApi.rpc('meeting_set_distribution', {'p_meeting': m.id, 'p_date': null, 'p_to': null}),
              )),
              child: const Text('Not Distributed'),
            ),
        ]),
      ]);

  Widget _section(
    String title, {
    required String empty,
    required String addLabel,
    required VoidCallback onAdd,
    required List<Widget> items,
  }) =>
      SubCard(title: items.isEmpty ? title : '$title (${items.length})', children: [
        if (items.isEmpty) Text(empty, style: subMuted),
        ...items,
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded, size: 18), label: Text(addLabel)),
      ]);

  Widget _item(String name, Widget child, {required VoidCallback onEdit, required VoidCallback onDelete}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.borderLight))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: child),
          IconButton(onPressed: onEdit, tooltip: 'Edit $name', icon: const Icon(Icons.edit_outlined, size: 20)),
          IconButton(onPressed: onDelete, tooltip: 'Delete $name', icon: const Icon(Icons.delete_outline_rounded, size: 20)),
        ]),
      );
}
