import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../../core/widgets/app_footer.dart';
import '../../../core/widgets/module_app_bar.dart';
import '../../auth/models/user_profile.dart';
import '../../projects/services/project_repository.dart';
import '../../projects/services/project_service.dart';
import '../../subcontractors/widgets/record_form.dart';
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/budget.dart';
import '../services/budget_api.dart';
import '../widgets/budget_dashboard_tab.dart';
import '../widgets/budget_filter.dart';
import '../widgets/budget_review_tabs.dart';
import '../widgets/claims_tab.dart';
import 'claim_detail_screen.dart';
import 'claim_form_screen.dart';

enum _Tab {
  verify('To Verify', {}),
  dashboard('Dashboard', {FilterField.month, FilterField.project, FilterField.category}),
  claims('Claims', {FilterField.claimMonth, FilterField.project, FilterField.category, FilterField.status}),
  review('Monthly Review', {FilterField.month, FilterField.project}),
  yearly('Yearly Summary', {FilterField.project});

  const _Tab(this.label, this.filters);

  final String label;
  final Set<FilterField> filters;
}

/// MOD-04. Staff send and follow their own claims, Finance verifies them, and
/// admins set budgets and write the reviews.
class BudgetScreen extends StatefulWidget {
  final UserProfile user;

  const BudgetScreen({super.key, required this.user});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> with SingleTickerProviderStateMixin {
  late final List<_Tab> _tabs = widget.user.role.isAdmin
      ? [_Tab.dashboard, _Tab.claims, _Tab.review, _Tab.yearly]
      : widget.user.role.isFinance
          ? _Tab.values
          : [_Tab.claims];
  late final _controller = TabController(length: _tabs.length, vsync: this)..addListener(() => setState(() {}));
  final _filter = BudgetFilter();
  final _projects = ProjectService();
  late final Timer _timer;

  List<ClaimCategory> _categories = [];
  List<Claim>? _claims;
  List<Claim> _waiting = [];
  BudgetYear? _data;
  late int _loadedYear = _filter.year;
  String? _error;
  int _request = 0;

  bool get _seesAll => widget.user.role.isAdmin || widget.user.role.isFinance;

  @override
  void initState() {
    super.initState();
    _filter.addListener(_onFilter);
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _projects.load());
    // Keeps an open dashboard up to date while Finance verifies elsewhere.
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    _timer.cancel();
    _controller.dispose();
    _filter.dispose();
    super.dispose();
  }

  void _onFilter() {
    if (_filter.year != _loadedYear) {
      _loadedYear = _filter.year;
      _claims = null;
      _data = null;
      _load();
    }
    setState(() {});
  }

  Future<void> _load() async {
    final request = ++_request;
    final year = _loadedYear;
    try {
      final (categories, claims, waiting, data) = await (
        _categories.isEmpty ? BudgetApi.categories() : Future.value(_categories),
        BudgetApi.claims(year),
        widget.user.role.isFinance ? BudgetApi.waiting() : Future.value(<Claim>[]),
        _seesAll ? BudgetApi.year(year) : Future<BudgetYear?>.value(),
      ).wait;
      if (!mounted || request != _request) return;
      setState(() {
        _categories = categories;
        _claims = claims;
        _waiting = waiting;
        _data = data;
        _error = null;
      });
    } on ParallelWaitError catch (e) {
      final (a, b, c, d) = e.errors as (AsyncError?, AsyncError?, AsyncError?, AsyncError?);
      final cause = (a ?? b ?? c ?? d)!.error;
      if (!mounted || request != _request) return;
      setState(() => _error = cause is ProjectException ? cause.message : 'Budget records could not be loaded.');
    }
  }

  void _say(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<bool> _openForm(BuildContext from, [Claim? claim]) async {
    final saved = await Navigator.of(from).push<bool>(MaterialPageRoute(
      builder: (_) => ClaimFormScreen(
        user: widget.user,
        projects: _projects.projects,
        categories: _categories,
        initialProject: _filter.project ?? _projects.selected?.id,
        claim: claim,
      ),
    ));
    return saved ?? false;
  }

  Future<void> _newClaim() async {
    if (_projects.projects.isEmpty) {
      _say(_projects.error ?? 'You are not assigned to a project yet. Ask an admin to add you.');
      return;
    }
    if (await _openForm(context) && mounted) {
      _say('Claim sent. Now hand the paper receipt to Finance.');
      await _load();
    }
  }

  Future<void> _open(Claim claim) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ClaimDetailScreen(claim: claim, user: widget.user, onEdit: (from) => _openForm(from, claim)),
    ));
    if (changed == true) await _load();
  }

  Future<void> _setBudget() async {
    final (year, month) = (_filter.year, _filter.month);
    final current = _filter.project == null ? null : _data?.allocation(month: month, project: _filter.project);
    final saved = await showRecordForm(
      context,
      title: 'Budget for ${monthNames[month - 1]} $year',
      note: 'One amount per project per month. Saving replaces the earlier amount.',
      fields: [
        FormFieldSpec(
          'project',
          'Project',
          type: FieldType.choice,
          initial: _filter.project,
          options: {for (final p in _projects.projects) p.id: p.name},
        ),
        FormFieldSpec(
          'amount',
          'Monthly Budget (RM)',
          type: FieldType.money,
          initial: current == null ? null : (current / 100).toStringAsFixed(2),
        ),
      ],
      onSubmit: (v) => BudgetApi.rpc('budget_set_allocation', {
        'p_project': v['project'],
        'p_month': isoDate(DateTime(year, month)),
        'p_amount': v['amount'],
      }),
    );
    if (saved) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tabs[_controller.index];
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: ModuleAppBar(
        title: 'Budget Monitoring',
        code: 'MOD-04',
        subtitle: _seesAll ? 'Claims, budgets and reviews' : 'My expense claims',
        actions: [IconButton(onPressed: _load, tooltip: 'Reload', icon: const Icon(Icons.refresh_rounded))],
      ),
      bottomNavigationBar: AppFooter(roleName: widget.user.role.displayName),
      floatingActionButton: _categories.isEmpty || (tab != _Tab.claims && tab != _Tab.verify)
          ? null
          : FloatingActionButton.extended(
              onPressed: _newClaim,
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Claim'),
            ),
      body: Column(children: [
        if (_tabs.length > 1)
          Container(
            width: double.infinity,
            color: Colors.white,
            child: TabBar(
              controller: _controller,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                for (final t in _tabs)
                  Tab(text: t == _Tab.verify && _waiting.isNotEmpty ? '${t.label} (${_waiting.length})' : t.label),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: SingleChildScrollView(
              key: ValueKey(tab),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 90),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: ListenableBuilder(
                    listenable: _projects,
                    builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (_error != null)
                        SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Try Again'))),
                      if (tab.filters.isNotEmpty)
                        BudgetFilterBar(filter: _filter, projects: _projects.projects, categories: _categories, fields: tab.filters),
                      if (_claims == null || (_seesAll && _data == null))
                        if (_error == null)
                          const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
                        else
                          const SizedBox()
                      else
                        _content(tab),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _content(_Tab tab) {
    final f = _filter;
    final projectName = f.project == null
        ? 'All projects'
        : _projects.projects.where((p) => p.id == f.project).firstOrNull?.name ?? 'Project';
    return switch (tab) {
      _Tab.verify => ClaimList(claims: _waiting, emptyText: 'No claims are waiting for Finance.', onOpen: _open),
      _Tab.claims => ClaimList(
          claims: [
            for (final c in _claims!)
              if ((f.claimMonth == null || c.date.month == f.claimMonth) &&
                  (f.project == null || c.projectId == f.project) &&
                  (f.category == null || c.categoryId == f.category) &&
                  (f.subcategory == null || c.subcategoryId == f.subcategory) &&
                  (f.status == null || c.status == f.status))
                c,
          ],
          emptyText: 'No claims match this selection.',
          onOpen: _open,
        ),
      _Tab.dashboard => BudgetDashboardTab(
          data: _data!,
          categories: _categories,
          filter: f,
          onSetBudget: widget.user.role.isAdmin ? _setBudget : null,
          onShowClaims: (status) {
            // The status graph counts every category of the month.
            f.update(() {
              f.status = status;
              f.claimMonth = f.month;
              f.category = null;
              f.subcategory = null;
            });
            _controller.index = _tabs.indexOf(_Tab.claims);
          },
        ),
      _Tab.review => MonthlyReviewTab(
          data: _data!,
          categories: _categories,
          filter: f,
          projectName: projectName,
          canWrite: widget.user.role.isAdmin,
          onSaved: _load,
        ),
      _Tab.yearly => YearlySummaryTab(data: _data!, categories: _categories, project: f.project, projectName: projectName),
    };
  }
}
