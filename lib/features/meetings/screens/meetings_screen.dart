import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../../core/widgets/app_footer.dart';
import '../../../core/widgets/module_app_bar.dart';
import '../../auth/models/user_profile.dart';
import '../../budget/widgets/budget_filter.dart' show FilterMenu;
import '../../projects/services/project_repository.dart';
import '../../projects/services/project_service.dart';
import '../../subcontractors/models/subcontractor.dart' show formatDate;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/meeting.dart';
import '../services/meeting_api.dart';
import '../widgets/meeting_forms.dart';
import '../widgets/meeting_lists.dart';
import 'meeting_detail_screen.dart';

/// MOD-08 Communication & Coordination: statistics, meeting records and
/// follow-up, all worked out from the saved meetings.
class MeetingsScreen extends StatefulWidget {
  final UserProfile user;

  const MeetingsScreen({super.key, required this.user});

  @override
  State<MeetingsScreen> createState() => _MeetingsScreenState();
}

class _MeetingsScreenState extends State<MeetingsScreen> with SingleTickerProviderStateMixin {
  static const _tabs = ['Dashboard', 'Meetings', 'Follow-Up'];

  late final _controller = TabController(length: _tabs.length, vsync: this)..addListener(() => setState(() {}));
  final _search = TextEditingController();
  final _projects = ProjectService();
  late final Timer _timer;

  List<Meeting>? _meetings;
  String? _project;
  DateTimeRange? _dates;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _projects.load());
    // Keeps an open dashboard up to date while others work on meetings.
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    _timer.cancel();
    _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    List<Meeting>? loaded;
    String? error;
    try {
      loaded = await MeetingApi.list();
    } on ProjectException catch (e) {
      error = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _meetings = loaded ?? _meetings;
      _error = error;
    });
  }

  Future<void> _open(String id) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => MeetingDetailScreen(meetingId: id, user: widget.user, projects: _projects.projects),
    ));
    if (mounted) await _load();
  }

  Future<void> _newMeeting() async {
    if (_projects.projects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_projects.error ?? 'You are not assigned to a project yet. Ask an admin to add you.'),
      ));
      return;
    }
    final id = await showMeetingForm(context, projects: _projects.projects, initialProject: _project ?? _projects.selected?.id);
    if (id != null && mounted) await _open(id);
  }

  Future<void> _pickDates() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      currentDate: DateTime.now(),
      initialDateRange: _dates,
      helpText: 'Date of meeting',
    );
    if (picked != null && mounted) setState(() => _dates = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: ModuleAppBar(
        title: 'Communication & Coordination',
        code: 'MOD-08',
        subtitle: 'Meetings, decisions and follow-up',
        actions: [IconButton(onPressed: _load, tooltip: 'Reload', icon: const Icon(Icons.refresh_rounded))],
      ),
      bottomNavigationBar: AppFooter(roleName: widget.user.role.displayName),
      floatingActionButton: _meetings == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _newMeeting,
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Meeting'),
            ),
      body: Column(children: [
        Container(
          width: double.infinity,
          color: Colors.white,
          child: TabBar(
            controller: _controller,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in _tabs) Tab(text: t)],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: SingleChildScrollView(
              key: ValueKey(_controller.index),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 90),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (_error != null)
                      SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Try Again'))),
                    if (_meetings != null) ...[
                      _filters(),
                      ..._content(),
                    ] else if (_error == null)
                      const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _filters() {
    final isRecords = _controller.index == 1;
    final hasFilter = _project != null || (isRecords && (_dates != null || _search.text.isNotEmpty));
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (isRecords)
          SizedBox(
            width: 326,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Search by Meeting Title',
                isDense: true,
                prefixIcon: Icon(Icons.search_rounded, size: 20),
              ),
            ),
          ),
        ListenableBuilder(
          listenable: _projects,
          builder: (context, _) => FilterMenu<String?>(
            'Project',
            _project,
            {
              null: 'All projects',
              // A chosen project stays listed while the projects reload.
              for (final m in _meetings!) m.projectId: m.project,
              for (final p in _projects.projects) p.id: p.name,
              if (_project != null && !_projects.projects.any((p) => p.id == _project) && !_meetings!.any((m) => m.projectId == _project))
                _project: 'Unavailable project',
            },
            (v) => setState(() => _project = v),
          ),
        ),
        if (isRecords)
          SizedBox(
            width: 210,
            child: InkWell(
              onTap: _pickDates,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Date of Meeting',
                  isDense: true,
                  contentPadding: EdgeInsets.fromLTRB(12, 12, 6, 12),
                  suffixIcon: Icon(Icons.calendar_today_rounded, size: 16),
                ),
                child: Text(
                  switch (_dates) {
                    null => 'Any date',
                    final d when d.start == d.end => formatDate(d.start),
                    final d => '${formatDate(d.start)} - ${formatDate(d.end)}',
                  },
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: AppColors.darkText),
                ),
              ),
            ),
          ),
        if (hasFilter)
          TextButton(
            onPressed: () => setState(() {
              _project = null;
              _dates = null;
              _search.clear();
            }),
            child: const Text('Clear Filters'),
          ),
      ]),
    );
  }

  List<Widget> _content() {
    final meetings = [
      for (final m in _meetings!)
        if (_project == null || m.projectId == _project) m,
    ];
    return switch (_controller.index) {
      0 => _dashboard(meetings),
      1 => _records(meetings),
      _ => _followUp(meetings),
    };
  }

  List<Widget> _dashboard(List<Meeting> meetings) {
    final s = MeetingStats(meetings);
    final completion = s.completion;
    return [
      SubCard(title: 'Meetings', children: [
        Wrap(spacing: 28, runSpacing: 14, children: [
          SubFigure('Meetings', '${meetings.length}'),
          SubFigure('This month', '${s.thisMonth}'),
          SubFigure('Minutes distributed', '${s.distributed}'),
          SubFigure('Not distributed', '${meetings.length - s.distributed}'),
        ]),
      ]),
      SubCard(title: 'Action Items', children: [
        Wrap(spacing: 28, runSpacing: 14, children: [
          SubFigure('Total', '${s.actions.length}'),
          for (final status in ActionStatus.values) SubFigure(status.label, '${s.count(status)}', color: status.color),
          SubFigure('Overdue', '${s.overdue}', color: s.overdue > 0 ? const Color(0xFFDC2626) : null),
        ]),
        if (completion != null) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: completion,
              minHeight: 8,
              color: AppColors.successGreen,
              backgroundColor: AppColors.borderLight,
              semanticsLabel: 'Action items completed',
            ),
          ),
          const SizedBox(height: 6),
          Text('${(completion * 100).floor()}% completed', style: subMuted),
        ],
      ]),
      _heading('Latest Meetings'),
      _meetingList(meetings.take(5), 'No meetings yet. Choose New Meeting to record the first one.'),
    ];
  }

  List<Widget> _records(List<Meeting> meetings) {
    final text = _search.text.trim().toLowerCase();
    final found = [
      for (final m in meetings)
        if (m.title.toLowerCase().contains(text) &&
            (_dates == null || (!m.date.isBefore(_dates!.start) && !m.date.isAfter(_dates!.end))))
          m,
    ];
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text('${found.length} ${found.length == 1 ? 'meeting' : 'meetings'}', style: subMuted),
      ),
      _meetingList(found, _meetings!.isEmpty ? 'No meetings yet.' : 'No meetings match this selection.'),
    ];
  }

  List<Widget> _followUp(List<Meeting> meetings) {
    final open = [
      for (final m in meetings)
        for (final a in m.outstanding) (m, a),
    ]..sort((a, b) => a.$2.dueOn.compareTo(b.$2.dueOn));
    final overdue = [for (final e in open) if (e.$2.isOverdue) e];
    final others = [for (final e in open) if (!e.$2.isOverdue) e];
    final undistributed = [for (final m in meetings) if (!m.isDistributed) m];
    return [
      _heading('Overdue Action Items (${overdue.length})'),
      ActionList(actions: overdue, emptyText: 'Nothing is overdue.', onOpen: (m) => _open(m.id)),
      _heading('Other Outstanding Action Items (${others.length})'),
      ActionList(actions: others, emptyText: 'No other action items are outstanding.', onOpen: (m) => _open(m.id)),
      _heading('Minutes Not Distributed (${undistributed.length})'),
      _meetingList(undistributed, 'All minutes have been distributed.'),
    ];
  }

  Widget _meetingList(Iterable<Meeting> meetings, String emptyText) =>
      MeetingList(meetings: meetings.toList(), emptyText: emptyText, onOpen: (m) => _open(m.id));

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.darkText)),
      );
}
