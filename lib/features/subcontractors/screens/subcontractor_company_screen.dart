import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../projects/services/project_repository.dart';
import '../models/subcontractor.dart';
import '../services/subcontractor_api.dart';
import '../widgets/overview_widgets.dart';
import '../widgets/record_form.dart';
import '../widgets/sub_widgets.dart';
import 'subcontractor_audit_screen.dart';
import 'subcontractor_detail_screen.dart';

/// The central profile: one company and its records on every project the user
/// can see. Scores stay per project; there is no agreed way to combine them.
class SubcontractorCompanyScreen extends StatefulWidget {
  final String companyId;
  final String companyName;
  final bool isAdmin;

  const SubcontractorCompanyScreen({super.key, required this.companyId, required this.companyName, required this.isAdmin});

  @override
  State<SubcontractorCompanyScreen> createState() => _SubcontractorCompanyScreenState();
}

class _SubcontractorCompanyScreenState extends State<SubcontractorCompanyScreen> {
  DbRow? _company;
  List<SubcontractorContract> _contracts = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await SubcontractorApi.company(widget.companyId);
      if (!mounted) return;
      setState(() {
        _company = data.company;
        _contracts = data.contracts;
        _error = null;
      });
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _setActive(bool active) async {
    final saved = await showRecordForm(
      context,
      title: active ? 'Reactivate Company' : 'Mark as Inactive',
      note: active
          ? 'The company can be added to projects again.'
          : 'The company cannot be added to new projects. Its records stay, and work on current contracts can continue.',
      fields: active ? const [] : const [FormFieldSpec('reason', 'Reason')],
      submitLabel: active ? 'Reactivate' : 'Mark as Inactive',
      onSubmit: (v) => SubcontractorApi.rpc(
        'sub_set_active',
        {'p_company': widget.companyId, 'p_active': active, 'p_reason': v['reason']},
      ),
    );
    if (saved) await _load();
  }

  Future<void> _open(SubcontractorContract c) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SubcontractorDetailScreen(
        contractId: c.id,
        companyName: c.companyName,
        projectName: c.projectName,
        isAdmin: widget.isAdmin,
      ),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final company = _company;
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Text(company?['company_name'] as String? ?? widget.companyName, overflow: TextOverflow.ellipsis),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (_error != null) SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Try Again'))),
                  if (company == null && _error == null) const Center(child: CircularProgressIndicator()),
                  if (company != null) ..._profile(company),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _profile(DbRow company) {
    final isInactive = company['inactive_on'] != null;
    int sum(int Function(SubcontractorContract) value) => _contracts.fold(0, (total, c) => total + value(c));
    return [
      if (isInactive)
        SubNotice(
          'Inactive since ${formatDate(company['inactive_on'])}: ${company['inactive_reason']}',
          color: AppColors.inProgress,
        ),
      SubCard(title: 'Company Profile', children: [
        for (final (label, value) in [
          ('Trade', company['trade']),
          ('Registration', company['registration_no']),
          ('Contact', company['contact_person']),
          ('Phone', company['phone']),
          ('Email', company['email']),
        ])
          if (value != null) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('$label: $value')),
        const SizedBox(height: 10),
        Wrap(spacing: 26, runSpacing: 14, children: [
          SubFigure('Projects', '${_contracts.length}'),
          SubFigure('Open NCRs', '${sum((c) => c.openNcrs)}'),
          SubFigure('Red Cards', '${sum((c) => c.performance.strikes)}'),
          SubFigure('Overdue actions', '${sum((c) => c.performance.overdueActions)}'),
          SubFigure('Inspections passed', '${sum((c) => c.inspectionsPassed)} / ${sum((c) => c.inspectionsPassed + c.inspectionsFailed)}'),
        ]),
        if (!widget.isAdmin)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Shows only the projects you are assigned to.', style: subMuted),
          ),
        if (widget.isAdmin)
          Wrap(spacing: 8, children: [
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SubcontractorAuditScreen(title: widget.companyName, companyId: widget.companyId),
              )),
              child: const Text('Change History'),
            ),
            TextButton(
              onPressed: () => _setActive(isInactive),
              child: Text(isInactive ? 'Reactivate' : 'Mark as Inactive'),
            ),
          ]),
      ]),
      correctiveActionsCard(_contracts, byProject: true),
      redCardHistoryCard(_contracts, byProject: true),
      const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Text('Performance by Project', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.darkText)),
      ),
      for (final c in _contracts) ContractCard(contract: c, showProject: true, onTap: () => _open(c)),
    ];
  }
}
