import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../projects/services/project_repository.dart';
import '../models/subcontractor.dart';
import '../services/subcontractor_api.dart';
import '../services/summary_report.dart';
import '../widgets/contract_form.dart';
import '../widgets/record_form.dart';
import '../widgets/spi_trend.dart';
import '../widgets/sub_widgets.dart';
import 'subcontractor_company_screen.dart';

enum SubcontractorTab { summary, safety, timeline, resources }

/// One subcontractor on one project: its SPI and the three tracks behind it.
class SubcontractorDetailScreen extends StatefulWidget {
  final String contractId;
  final String companyName;
  final String projectName;
  final bool isAdmin;
  final SubcontractorTab initialTab;

  const SubcontractorDetailScreen({
    super.key,
    required this.contractId,
    required this.companyName,
    required this.projectName,
    required this.isAdmin,
    this.initialTab = SubcontractorTab.summary,
  });

  @override
  State<SubcontractorDetailScreen> createState() => _SubcontractorDetailScreenState();
}

class _SubcontractorDetailScreenState extends State<SubcontractorDetailScreen> {
  SubcontractorContract? _contract;
  String? _error;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final contract = await SubcontractorApi.detail(widget.contractId);
      if (!mounted) return;
      setState(() {
        _contract = contract;
        _error = null;
      });
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Runs an action that needs no form, then reloads.
  Future<void> _run(String function, DbRow params) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    String? problem;
    try {
      await SubcontractorApi.rpc(function, params);
    } on ProjectException catch (e) {
      problem = e.message;
    }
    await _load();
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _error = problem ?? _error;
    });
  }

  Future<void> _form(
    String title,
    List<FormFieldSpec> fields,
    String function,
    DbRow Function(DbRow values) params, {
    String? note,
    String submitLabel = 'Save',
  }) async {
    final saved = await showRecordForm(
      context,
      title: title,
      note: note,
      fields: fields,
      submitLabel: submitLabel,
      onSubmit: (v) => SubcontractorApi.rpc(function, params(v)),
    );
    if (saved) await _load();
  }

  Future<void> _saveSummary(SubcontractorContract c) async {
    try {
      await saveReport(c.companyName, buildSummaryReport(c, widget.projectName));
    } catch (_) {
      if (mounted) setState(() => _error = 'This device could not save the file.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final contract = _contract;
    return DefaultTabController(
      length: SubcontractorTab.values.length,
      initialIndex: widget.initialTab.index,
      child: Scaffold(
        backgroundColor: AppColors.offWhite,
        appBar: AppBar(
          backgroundColor: Colors.white,
          title: Text(widget.companyName, overflow: TextOverflow.ellipsis),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: AppColors.brand,
            indicatorColor: AppColors.brand,
            dividerColor: AppColors.borderLight,
            tabs: [Tab(text: 'Summary'), Tab(text: 'Safety'), Tab(text: 'Timeline'), Tab(text: 'Resources')],
          ),
        ),
        body: contract == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(20),
                        child: SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Try Again'))),
                      ),
              )
            : TabBarView(children: [
                _tab(contract, _summary(contract)),
                _tab(contract, _safety(contract)),
                _tab(contract, _timeline(contract)),
                _tab(contract, _resources(contract)),
              ]),
      ),
    );
  }

  Widget _tab(SubcontractorContract c, List<Widget> children) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (_error != null) SubNotice(_error!),
                  if (c.performance.isExcluded)
                    const SubNotice('Excluded from this site after 3 Red Cards. New site records are blocked; open actions can still be closed.'),
                  if (c.isCompleted) const SubNotice('Contract completed. These records are final.', color: Color(0xFF64748B)),
                  ...children,
                ]),
              ),
            ),
          ],
        ),
      );

  // Summary --------------------------------------------------------------------

  List<Widget> _summary(SubcontractorContract c) {
    final p = c.performance;
    final canEdit = widget.isAdmin && !c.isCompleted;
    return [
      SubCard(title: 'Subcontractor Performance Index', children: [
        Wrap(spacing: 8, runSpacing: 6, children: contractBadges(c)),
        const SizedBox(height: 12),
        Wrap(spacing: 26, runSpacing: 14, children: [
          SubFigure('SPI / 100', formatScore(p.spi), color: p.grade.color),
          SubFigure('Safety', formatScore(p.safety)),
          SubFigure('Timeline', formatScore(p.timeline)),
          SubFigure('Resources', formatScore(p.resources)),
          SubFigure('Red Card strikes', '${p.strikes} / 3'),
          SubFigure('NCRs', '${p.ncrs}'),
          SubFigure('Open actions', '${p.openActions}'),
          SubFigure('Overdue', '${p.overdueActions}'),
        ]),
        if (p.grade == SpiGrade.unrated)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Grade A or B needs at least one record in all three tracks.', style: subMuted),
          ),
      ]),
      for (final m in c.memosDue)
        SubNotice(
          'The ${m}M Red Memo date has passed and it is not issued. ${widget.isAdmin ? 'Issue it on the Timeline tab.' : 'An admin issues it.'}',
          color: p.isBehind ? SpiGrade.red.color : AppColors.inProgress,
        ),
      for (final plan in c.rows('plans')) _plan(plan, canEdit),
      SubCard(title: 'Profile', children: [
        for (final (label, value) in [
          ('Trade', c.trade),
          ('Contract', c.contractNumber),
          ('Period', '${formatDate(c.startDate)} to ${formatDate(c.completionDate)}'),
          ('Registration', c.company['registration_no']),
          ('Contact', c.company['contact_person']),
          ('Phone', c.company['phone']),
          ('Email', c.company['email']),
        ])
          if (value != null) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('$label: $value')),
        Wrap(spacing: 8, children: [
          TextButton(onPressed: () => _openCompany(c), child: const Text('All Projects')),
          TextButton(onPressed: () => _saveSummary(c), child: const Text('Download Summary')),
          if (canEdit)
            TextButton(
              onPressed: () async {
                if (await showContractForm(context, contract: c)) await _load();
              },
              child: const Text('Edit'),
            ),
          if (canEdit)
            TextButton(
              onPressed: () => _form(
                'Complete Contract',
                const [],
                'sub_complete',
                (_) => {'p_contract': c.id},
                note: 'This fixes the final SPI and closes every record for this contract. It cannot be undone in the app.',
                submitLabel: 'Complete Contract',
              ),
              child: const Text('Complete Contract'),
            ),
        ]),
      ]),
      SubCard(title: 'SPI History', children: [
        SpiTrend(trendPoints(c.rows('history'))),
        const SizedBox(height: 10),
        for (final h in c.rows('history').take(30))
          Text(
            '${formatDate(h['date'])}: ${h['spi'] ?? '-'} (${SpiGrade.fromDb(h['grade'] as String?).label})',
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
      ]),
    ];
  }

  Future<void> _openCompany(SubcontractorContract c) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SubcontractorCompanyScreen(
        companyId: c.company['id'] as String,
        companyName: c.companyName,
        isAdmin: widget.isAdmin,
      ),
    ));
    await _load();
  }

  Widget _plan(DbRow plan, bool canEdit) {
    final actions = (plan['actions'] as List).cast<DbRow>();
    final isOpen = plan['closed_on'] == null;
    final done = actions.where((a) => a['done_on'] != null).length;
    return SubCard(
      title: 'Performance Improvement Plan',
      borderColor: isOpen ? SpiGrade.red.color : null,
      children: [
        Text(
          'Opened ${formatDate(plan['opened_on'])} at SPI ${plan['start_spi']}, target ${plan['target_spi']}. '
          '${isOpen ? '$done of ${actions.length} actions done.' : 'Closed ${formatDate(plan['closed_on'])}.'}',
          style: subMuted,
        ),
        for (final a in actions)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: a['done_on'] != null,
            onChanged: canEdit && isOpen && !_isBusy
                ? (v) => _run('sub_set_action', {'p_action': a['id'], 'p_done': v})
                : null,
            title: Text(a['action'] as String, style: const TextStyle(fontSize: 13.5)),
            subtitle: a['done_on'] == null ? null : Text('Done ${formatDate(a['done_on'])} by ${a['done_by_name'] ?? '-'}'),
          ),
        if (canEdit && isOpen)
          TextButton(
            onPressed: () => _form(
              'Add Action',
              const [FormFieldSpec('action', 'Action', type: FieldType.multiline)],
              'sub_add_action',
              (v) => {'p_plan': plan['id'], 'p_action': v['action']},
            ),
            child: const Text('Add Action'),
          ),
      ],
    );
  }

  // Track 1: Safety -------------------------------------------------------------

  void _addSafety(SubcontractorContract c, String kind, {DbRow? worker}) {
    final canExpire = kind == 'induction' || kind == 'training';
    final needsWorker = canExpire || kind == 'red_card';
    _form(
      'Record ${safetyKinds[kind]}',
      [
        FormFieldSpec('record_date', 'Date', type: FieldType.date, initial: isoDate(DateTime.now())),
        if (needsWorker || kind == 'ncr') ...[
          FormFieldSpec('worker_name', 'Worker Name', isRequired: needsWorker, initial: worker?['worker_name']),
          FormFieldSpec('worker_id', 'Worker ID / Safety Passport No.', isRequired: needsWorker, initial: worker?['worker_id']),
        ],
        if (kind == 'campaign') const FormFieldSpec('attendees', 'Attendees', type: FieldType.number),
        if (kind == 'inspection')
          const FormFieldSpec('passed', 'Result', type: FieldType.choice, options: {true: 'Passed', false: 'Failed'}),
        FormFieldSpec(
          'details',
          kind == 'campaign' || kind == 'training' ? 'Topic' : 'Details',
          type: FieldType.multiline,
          initial: worker == null ? null : '${worker['violations']} violations recorded.',
        ),
        if (canExpire)
          FormFieldSpec('expires_on', kind == 'induction' ? 'Passport Expires' : 'Certificate Expires', type: FieldType.date, isRequired: false),
        if (kind == 'hazard' || kind == 'ncr')
          FormFieldSpec('due_date', 'Fix By', type: FieldType.date, initial: isoDate(DateTime.now().add(const Duration(days: 7)))),
      ],
      'sub_add_safety',
      (v) => {
        'p_contract': c.id,
        'p': {...v, 'kind': kind},
      },
      note: switch (kind) {
        'red_card' => 'The worker is removed from site and this counts as strike ${c.performance.strikes + 1} of 3. '
            'At 3 strikes the subcontractor is excluded from this site.',
        'ncr' => 'Enter the worker ID when a worker is involved, so repeat violations are counted.',
        _ => null,
      },
      submitLabel: kind == 'red_card' ? 'Issue Red Card' : 'Save',
    );
  }

  List<Widget> _safety(SubcontractorContract c) {
    final p = c.performance;
    final records = c.rows('safety_records');
    final inspections = records.where((r) => r['kind'] == 'inspection' && r['voided_at'] == null);
    final passed = inspections.where((r) => r['passed'] == true).length;
    return [
      if (!c.isCompleted && !p.isExcluded) ...[
        for (final w in c.rows('red_cards_due'))
          SubNotice(
            '${w['worker_name'] ?? w['worker_id']} has ${w['violations']} violations. A Red Card is due.',
            action: widget.isAdmin
                ? TextButton(onPressed: () => _addSafety(c, 'red_card', worker: w), child: const Text('Issue Red Card'))
                : const Text('An admin issues Red Cards.', style: subMuted),
          ),
        if (p.isCampaignMissed)
          const SubNotice('No safety campaign recorded in the last 31 days.', color: Color(0xFFD97706)),
        SubCard(title: 'Add Record', children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in safetyKinds.entries)
              if (k.key != 'red_card' || widget.isAdmin)
                OutlinedButton(onPressed: () => _addSafety(c, k.key), child: Text(k.value)),
          ]),
        ]),
      ],
      SubCard(title: 'Inspection Summary', children: [
        if (inspections.isEmpty)
          const Text('No inspections yet.', style: subMuted)
        else
          Wrap(spacing: 26, runSpacing: 12, children: [
            SubFigure('Inspections', '${inspections.length}'),
            SubFigure('Passed', '$passed'),
            SubFigure('Failed', '${inspections.length - passed}'),
            SubFigure('Latest', '${formatDate(inspections.first['record_date'])} ${inspections.first['passed'] == true ? 'Passed' : 'Failed'}'),
          ]),
      ]),
      SubCard(title: 'Worker Safety Passports', children: [
        if (c.workers.isEmpty) const Text('Workers appear here after an induction or training.', style: subMuted),
        for (final w in c.workers)
          _Entry(title: '${w.name} (${w.id})', lines: [
            w.induction == null ? 'No induction recorded' : 'Inducted ${formatDate(w.induction!['record_date'])}, ${expiryLabel(w.induction!)}',
            for (final t in w.training) 'Training ${formatDate(t['record_date'])}: ${t['details']}, ${expiryLabel(t)}',
            if (w.violations > 0) 'NCRs: ${w.violations}',
            if (w.hasRedCard) 'RED CARD: removed from site',
          ]),
      ]),
      SubCard(title: 'Safety Records', children: [
        Text('Score ${formatScore(p.safety)}. Red Cards ${p.strikes} of 3. NCRs ${p.ncrs}.', style: subMuted),
        if (records.isEmpty) const Text('None yet.', style: subMuted),
        for (final r in records) _safetyRecord(c, r),
      ]),
    ];
  }

  Widget _safetyRecord(SubcontractorContract c, DbRow r) {
    final isVoided = r['voided_at'] != null;
    final status = r['status'] as String?;
    final canAct = !isVoided && !c.isCompleted;
    final worker = [r['worker_name'], r['worker_id']].nonNulls.join(', ');
    return _Entry(
      title: '${safetyKinds[r['kind']]}${r['passed'] == null ? '' : r['passed'] as bool ? ': Passed' : ': Failed'}',
      isStruckOut: isVoided,
      lines: [
        '${r['details']}',
        if (worker.isNotEmpty) 'Worker: $worker',
        if (r['expires_on'] != null) 'Certificate ${expiryLabel(r)}',
        if (r['attendees'] != null) 'Attendees: ${r['attendees']}',
        '${formatDate(r['record_date'])}, recorded by ${r['recorded_by'] ?? '-'}',
        if (r['corrective_action'] != null) 'Corrective action: ${r['corrective_action']}',
        if (status != null && !isVoided)
          '${statusLabel(r)}${status == 'closed' ? ' ${formatDate(r['closed_at'])} by ${r['closed_by_name'] ?? '-'}' : ''}'
              '. Follow-ups: ${r['follow_up_count']}',
        if (isVoided) 'Cancelled by ${r['voided_by_name'] ?? '-'}: ${r['void_reason']}',
      ],
      actions: [
        if (canAct && status == 'open')
          TextButton(
            onPressed: () => _form(
              'Corrective Action',
              [FormFieldSpec('action', 'What was done', type: FieldType.multiline, initial: r['corrective_action'])],
              'sub_follow_up',
              (v) => {'p_record': r['id'], 'p_step': 'submit', 'p_action': v['action']},
            ),
            child: const Text('Corrective Action Done'),
          ),
        if (canAct && status == 'action_submitted' && widget.isAdmin) ...[
          TextButton(
            onPressed: _isBusy ? null : () => _run('sub_follow_up', {'p_record': r['id'], 'p_step': 'close'}),
            child: const Text('Verified, Close'),
          ),
          TextButton(
            onPressed: _isBusy ? null : () => _run('sub_follow_up', {'p_record': r['id'], 'p_step': 'reopen'}),
            child: const Text('Not Fixed, Reopen'),
          ),
        ],
        if (canAct && widget.isAdmin)
          TextButton(
            onPressed: () => _form(
              'Cancel Record',
              const [FormFieldSpec('reason', 'Reason')],
              'sub_void_safety',
              (v) => {'p_record': r['id'], 'p_reason': v['reason']},
              note: 'For mistakes only. The record stays visible as cancelled and stops affecting the score.',
              submitLabel: 'Cancel Record',
            ),
            child: const Text('Cancel Record'),
          ),
      ],
    );
  }

  // Track 2: Timeline -----------------------------------------------------------

  List<Widget> _timeline(SubcontractorContract c) {
    final p = c.performance;
    final memos = {for (final m in c.rows('memos')) m['stage'] as String: m};
    final updates = c.rows('progress_updates');
    return [
      SubCard(title: 'Progress', children: [
        Wrap(spacing: 26, runSpacing: 12, children: [
          SubFigure('Score', formatScore(p.timeline)),
          SubFigure('Actual', p.actual == null ? '-' : '${formatScore(p.actual)}%'),
          SubFigure('Planned today', '${formatScore(p.planned)}%'),
          SubFigure('Completion', formatDate(c.completionDate)),
        ]),
        const SizedBox(height: 6),
        const Text('Planned progress assumes an even pace from start to completion.', style: subMuted),
        if (!c.isCompleted)
          TextButton(
            onPressed: () => _form(
              'Update Progress',
              [
                FormFieldSpec('date', 'Date', type: FieldType.date, initial: isoDate(DateTime.now())),
                const FormFieldSpec('percent', 'Work Done %', type: FieldType.number),
                const FormFieldSpec('note', 'Note', isRequired: false),
              ],
              'sub_add_progress',
              (v) => {'p_contract': c.id, 'p_date': v['date'], 'p_percent': v['percent'], 'p_note': v['note']},
            ),
            child: const Text('Update Progress'),
          ),
      ]),
      SubCard(title: 'Red Memos', children: [
        for (final months in const [4, 2, 1]) _memo(c, months, memos['${months}M']),
      ]),
      SubCard(title: 'Progress History', children: [
        if (updates.isEmpty) const Text('None yet.', style: subMuted),
        for (final u in updates)
          _Entry(title: '${u['percent']}%', lines: [
            if (u['note'] != null) '${u['note']}',
            '${formatDate(u['progress_date'])}, recorded by ${u['recorded_by'] ?? '-'}',
          ]),
      ]),
    ];
  }

  Widget _memo(SubcontractorContract c, int months, DbRow? memo) {
    final due = c.memoDue(months);
    final isDue = !DateTime.now().isBefore(due);
    return _Entry(
      title: '${months}M Red Memo',
      lines: memo == null
          ? [isDue ? 'Can be issued since ${formatDate(due)}. Not issued.' : 'Can be issued from ${formatDate(due)}.']
          : [
              'Issued ${formatDate(memo['issued_on'])} by ${memo['issued_by_name'] ?? '-'}',
              if (memo['responded_on'] == null)
                'Waiting for a reply.'
              else
                'Reply ${formatDate(memo['responded_on'])}: ${memo['response']}'
                    '${memo['eot_days'] == null ? '' : ' (extension requested: ${memo['eot_days']} days)'}',
            ],
      actions: [
        if (memo == null && isDue && widget.isAdmin && !c.isCompleted)
          TextButton(
            onPressed: _isBusy ? null : () => _run('sub_issue_memo', {'p_contract': c.id, 'p_stage': '${months}M'}),
            child: const Text('Issue Memo'),
          ),
        if (memo != null && memo['responded_on'] == null && !c.isCompleted)
          TextButton(
            onPressed: () => _form(
              'Record Reply',
              const [
                FormFieldSpec('response', 'Reply and reasons for delay', type: FieldType.multiline),
                FormFieldSpec('eot', 'Extension requested (days)', type: FieldType.number, isRequired: false),
              ],
              'sub_answer_memo',
              (v) => {'p_memo': memo['id'], 'p_response': v['response'], 'p_eot_days': v['eot']},
              note: 'If an extension is approved, an admin changes the completion date with Edit on the Summary tab.',
            ),
            child: const Text('Record Reply'),
          ),
      ],
    );
  }

  // Track 3: Resources ----------------------------------------------------------

  List<Widget> _resources(SubcontractorContract c) {
    final p = c.performance;
    final logs = c.rows('resource_logs');
    String share(int? value, int quota) => '${value ?? '-'} / $quota';
    return [
      SubCard(title: 'Site Resources', children: [
        Wrap(spacing: 26, runSpacing: 12, children: [
          SubFigure('Score', formatScore(p.resources)),
          SubFigure('Manpower / quota', share(p.manpower, c.requiredManpower),
              color: (p.manpower ?? c.requiredManpower) < c.requiredManpower ? SpiGrade.red.color : null),
          SubFigure('Machinery / quota', share(p.machinery, c.requiredMachinery),
              color: (p.machinery ?? c.requiredMachinery) < c.requiredMachinery ? SpiGrade.red.color : null),
        ]),
        if (!c.isCompleted && !p.isExcluded)
          TextButton(
            onPressed: () => _form(
              'Record Resources',
              [
                FormFieldSpec('date', 'Date', type: FieldType.date, initial: isoDate(DateTime.now())),
                const FormFieldSpec('manpower', 'Workers on Site', type: FieldType.number),
                const FormFieldSpec('machinery', 'Active Machines', type: FieldType.number),
                const FormFieldSpec('details', 'Machines / Notes', isRequired: false),
              ],
              'sub_add_resources',
              (v) => {
                'p_contract': c.id,
                'p_date': v['date'],
                'p_manpower': v['manpower'],
                'p_machinery': v['machinery'],
                'p_details': v['details'],
              },
              note: 'Recording the same day again corrects the earlier entry.',
            ),
            child: const Text('Record Today'),
          ),
      ]),
      SubCard(title: 'Resource History', children: [
        if (logs.isEmpty) const Text('None yet.', style: subMuted),
        for (final l in logs)
          _Entry(title: '${l['manpower']} workers, ${l['machinery']} machines', lines: [
            if (l['details'] != null) '${l['details']}',
            '${formatDate(l['log_date'])}, recorded by ${l['recorded_by'] ?? '-'}',
          ]),
      ]),
    ];
  }
}

/// One record in a list, separated by a line.
class _Entry extends StatelessWidget {
  final String title;
  final List<String> lines;
  final List<Widget> actions;
  final bool isStruckOut;

  const _Entry({required this.title, required this.lines, this.actions = const [], this.isStruckOut = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.borderLight))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.darkText,
              decoration: isStruckOut ? TextDecoration.lineThrough : null,
            ),
          ),
          for (final line in lines) Text(line, style: subMuted),
          if (actions.isNotEmpty) Wrap(spacing: 4, children: actions),
        ],
      ),
    );
  }
}
