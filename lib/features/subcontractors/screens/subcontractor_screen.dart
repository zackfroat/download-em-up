import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../../core/widgets/app_footer.dart';
import '../../projects/services/project_repository.dart';
import '../../projects/services/project_service.dart';
import '../models/subcontractor.dart';
import '../services/subcontractor_api.dart';
import '../widgets/contract_form.dart';
import '../widgets/sub_widgets.dart';
import '../widgets/subcontractor_flowchart_modal.dart';
import 'subcontractor_detail_screen.dart';
import '../../../core/widgets/module_app_bar.dart';

/// Central performance dashboard for the current project's subcontractors.
/// Opened from both the Safety and the Subcontractor modules.
class SubcontractorScreen extends StatefulWidget {
  final bool isAdmin;

  /// The track opened first when a subcontractor is chosen.
  final SubcontractorTab initialTab;

  const SubcontractorScreen({super.key, required this.isAdmin, this.initialTab = SubcontractorTab.summary});

  @override
  State<SubcontractorScreen> createState() => _SubcontractorScreenState();
}

class _SubcontractorScreenState extends State<SubcontractorScreen> {
  final _project = ProjectService().selected;
  List<SubcontractorContract>? _contracts;
  DbRow? _settings;
  String? _error;
  String _query = '';
  SpiGrade? _filter;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final project = _project;
    if (project == null) return;
    try {
      final data = await SubcontractorApi.overview(project.id);
      if (!mounted) return;
      setState(() {
        _contracts = data.contracts;
        _settings = data.settings;
        _error = null;
      });
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open(SubcontractorContract contract) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SubcontractorDetailScreen(
        contractId: contract.id,
        companyName: contract.companyName,
        projectName: _project!.name,
        isAdmin: widget.isAdmin,
        initialTab: widget.initialTab,
      ),
    ));
    await _load();
  }

  /// Offers companies already registered elsewhere, so each has one profile.
  Future<void> _register() async {
    final List<DbRow> companies;
    try {
      companies = await SubcontractorApi.companies();
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (!mounted) return;
    final available = companies.where((c) => !(c['contracts'] as List).any((x) => x['project_id'] == _project!.id)).toList();

    DbRow? existing;
    if (available.isNotEmpty) {
      final choice = await showDialog<Object>(
        context: context,
        builder: (context) => SimpleDialog(
          backgroundColor: Colors.white,
          title: const Text('Add Subcontractor', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'new'),
              child: const Text('Register a new company', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.brand)),
            ),
            for (final c in available)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, c),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c['company_name'] as String),
                    for (final x in (c['contracts'] as List).cast<DbRow>()) _otherProject(x),
                  ],
                ),
              ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      existing = choice is DbRow ? choice : null;
    }
    if (await showContractForm(context, projectId: _project!.id, existingCompany: existing)) await _load();
  }

  Widget _otherProject(DbRow contract) {
    final p = Performance.fromMap(contract['performance'] as DbRow);
    return Text(
      '${contract['project']}: ${p.isExcluded ? 'EXCLUDED FROM SITE' : '${p.grade.label}, SPI ${formatScore(p.spi)}'}',
      style: TextStyle(fontSize: 12, color: p.grade.color),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: ModuleAppBar(
        title: widget.initialTab == SubcontractorTab.safety ? 'Subcontractor Safety' : 'Subcontractors',
        code: widget.initialTab == SubcontractorTab.safety ? 'MOD-01' : 'MOD-05',
        subtitle: 'Compliance and SPI',
        actions: [
          IconButton(
            tooltip: 'View flowchart',
            icon: const Icon(Icons.account_tree_outlined, color: AppColors.brand),
            onPressed: () => showDialog(context: context, builder: (_) => const SubcontractorFlowchartModal()),
          ),
          if (widget.isAdmin && settings != null)
            IconButton(
              tooltip: 'SPI scoring',
              icon: const Icon(Icons.tune_rounded, color: AppColors.brand),
              onPressed: () async {
                if (await showSpiSettingsForm(context, settings)) await _load();
              },
            ),
        ],
      ),
      bottomNavigationBar: AppFooter(roleName: widget.isAdmin ? 'Admin' : 'Staff'),
      floatingActionButton: widget.isAdmin && _contracts != null
          ? FloatingActionButton.extended(
              onPressed: _register,
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Subcontractor'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 90),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _content()),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content() {
    final project = _project;
    final contracts = _contracts;
    if (project == null) return const [Text('Choose a project on the dashboard first.', style: subMuted)];
    return [
      Text('${project.code} - ${project.name}', style: subMuted),
      const SizedBox(height: 12),
      if (_error != null) SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Try Again'))),
      if (contracts == null && _error == null) const Center(child: CircularProgressIndicator()),
      if (contracts != null) ..._dashboard(contracts),
    ];
  }

  List<Widget> _dashboard(List<SubcontractorContract> all) {
    if (all.isEmpty) {
      return [
        Text(
          widget.isAdmin
              ? 'No subcontractors on this project yet. Use Add Subcontractor to register one.'
              : 'No subcontractors on this project yet. An admin registers them.',
          style: subMuted,
        ),
      ];
    }
    // Totals describe who is on site now; finished contracts stay in the list.
    final active = all.where((c) => !c.isCompleted).toList();
    final onSite = active.where((c) => !c.performance.isExcluded);
    int grade(SpiGrade g) => active.where((c) => c.performance.grade == g).length;
    int sum(Iterable<SubcontractorContract> list, int Function(SubcontractorContract) value) =>
        list.fold(0, (total, c) => total + value(c));

    final query = _query.toLowerCase();
    final shown = all.where((c) =>
        (_filter == null || c.performance.grade == _filter) &&
        '${c.companyName} ${c.trade} ${c.contractNumber}'.toLowerCase().contains(query));

    return [
      SubCard(title: 'Overall Performance', children: [
        Wrap(spacing: 26, runSpacing: 14, children: [
          SubFigure('Active contracts', '${active.length}'),
          SubFigure('Grade A', '${grade(SpiGrade.a)}', color: SpiGrade.a.color),
          SubFigure('Grade B', '${grade(SpiGrade.b)}', color: SpiGrade.b.color),
          SubFigure('Red Alert', '${grade(SpiGrade.red)}', color: SpiGrade.red.color),
          SubFigure('Not rated yet', '${grade(SpiGrade.unrated)}'),
          SubFigure('Excluded', '${active.where((c) => c.performance.isExcluded).length}'),
          SubFigure('Outstanding actions', '${sum(active, (c) => c.performance.openActions)}'),
          SubFigure('Overdue', '${sum(active, (c) => c.performance.overdueActions)}'),
          SubFigure('Manpower / quota', '${sum(onSite, (c) => c.performance.manpower ?? 0)} / ${sum(onSite, (c) => c.requiredManpower)}'),
          SubFigure('Machinery / quota', '${sum(onSite, (c) => c.performance.machinery ?? 0)} / ${sum(onSite, (c) => c.requiredMachinery)}'),
        ]),
      ]),
      TextField(
        onChanged: (v) => setState(() => _query = v),
        decoration: const InputDecoration(labelText: 'Search company, trade or contract', prefixIcon: Icon(Icons.search_rounded)),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final g in [null, ...SpiGrade.values])
          ChoiceChip(
            label: Text(switch (g) {
              null => 'All',
              SpiGrade.a => 'Grade A',
              SpiGrade.b => 'Grade B',
              SpiGrade.red => 'Red Alert',
              SpiGrade.unrated => 'Not rated',
            }),
            selected: _filter == g,
            onSelected: (_) => setState(() => _filter = g),
          ),
      ]),
      const SizedBox(height: 14),
      if (shown.isEmpty) const Text('No subcontractor matches.', style: subMuted),
      for (final c in shown) _ContractCard(contract: c, onTap: () => _open(c)),
    ];
  }
}

class _ContractCard extends StatelessWidget {
  final SubcontractorContract contract;
  final VoidCallback onTap;

  const _ContractCard({required this.contract, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = contract.performance;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SubCard(
        borderColor: p.grade == SpiGrade.red ? p.grade.color : null,
        children: [
          Wrap(spacing: 8, runSpacing: 6, children: contractBadges(contract)),
          const SizedBox(height: 8),
          Text(contract.companyName, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.darkText)),
          Text('${contract.trade} - ${contract.contractNumber}', style: subMuted),
          const SizedBox(height: 12),
          Wrap(spacing: 24, runSpacing: 10, children: [
            SubFigure('SPI', formatScore(p.spi), color: p.grade.color),
            SubFigure('Safety', formatScore(p.safety)),
            SubFigure('Timeline', formatScore(p.timeline)),
            SubFigure('Resources', formatScore(p.resources)),
            SubFigure('Red Cards', '${p.strikes} / 3'),
            SubFigure('Open actions', '${p.openActions}'),
          ]),
        ],
      ),
    );
  }
}
