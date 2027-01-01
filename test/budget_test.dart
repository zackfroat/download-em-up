import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart' show Excel;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insideteam/features/auth/models/user_profile.dart';
import 'package:insideteam/features/auth/models/user_role.dart';
import 'package:insideteam/features/budget/models/budget.dart';
import 'package:insideteam/features/budget/screens/budget_screen.dart';
import 'package:insideteam/features/budget/screens/claim_detail_screen.dart';
import 'package:insideteam/features/budget/services/budget_api.dart';
import 'package:insideteam/features/budget/services/budget_reports.dart';
import 'package:insideteam/features/budget/widgets/budget_charts.dart';
import 'package:insideteam/features/dashboard/screens/staff_dashboard_screen.dart';
import 'package:insideteam/features/projects/models/project.dart';
import 'package:insideteam/features/projects/services/project_repository.dart';
import 'package:insideteam/features/projects/services/project_service.dart';
import 'package:insideteam/features/subcontractors/models/subcontractor.dart' show DbRow;

UserProfile user(UserRole role) => UserProfile(id: 'u1', email: 'a@test.local', fullName: 'Test User', employeeId: 'E1', role: role);

DbRow claim({DbRow extra = const {}}) => {
      'id': 'c1', 'claim_no': 7, 'project_id': 'p1', 'project': 'Test Tower', 'category_id': 1, 'subcategory_id': 101,
      'category': 'Petty Cash', 'subcategory': 'Stationery', 'description': 'Paper', 'claim_date': '2026-01-28',
      'claimant_name': 'Ali', 'amount': 500, 'receipt_path': 'p1/u2/x.pdf', 'receipt_name': 'r.pdf', 'status': 'pending_finance',
      'is_mine': false, 'finance_note': null, 'receipt_received_at': '2026-02-02T02:00:00Z', 'receipt_received_by': 'Fin',
      'decided_at': null, 'decided_by': null, 'similar': <dynamic>[], ...extra,
    };

DbRow total(int month, String status, num amount, {String project = 'p1', int category = 1, int subcategory = 101}) => {
      'month': month, 'project_id': project, 'category_id': category, 'subcategory_id': subcategory, 'status': status, 'count': 1, 'amount': amount,
    };

DbRow figures(num verified) => {
      'allocation': 1000, 'verified': verified, 'outstanding_count': 1, 'outstanding_amount': 20,
      'categories': <dynamic>[<String, dynamic>{'name': 'Petty Cash', 'amount': verified}],
    };

DbRow yearMap() => {
      'totals': <dynamic>[
        total(1, 'verified', 0.1), total(1, 'verified', 0.2, category: 2, subcategory: 201), total(1, 'verified', 499.7),
        total(1, 'pending_finance', 9000), total(1, 'pending_receipt', 9000), total(1, 'rejected', 9000),
        total(3, 'verified', 1200, project: 'p2'),
      ],
      'budgets': <dynamic>[
        <String, dynamic>{'month': 1, 'project_id': 'p1', 'amount': 1000},
        <String, dynamic>{'month': 3, 'project_id': 'p1', 'amount': 1000},
      ],
      'reviews': <dynamic>[
        <String, dynamic>{
          'month': '2026-01-01', 'project_id': null, 'project': null, 'figures': figures(450), 'current': figures(500), 'remarks': 'Fine “ok”',
          'unusual': null, 'corrective_actions': null, 'reviewed_by': 'Boss', 'review_date': '2026-02-10',
        },
      ],
    };

final categories = [
  for (final (i, n) in ['Petty Cash', 'Entertainment', 'Machinery', 'Transportation'].indexed)
    <String, dynamic>{'id': i + 1, 'name': n, 'subcategories': <dynamic>[<String, dynamic>{'id': (i + 1) * 100 + 1, 'name': 'Sub $n'}]},
];

class _Projects extends MockProjectRepository {
  @override
  Future<List<Project>> fetchProjects() async =>
      const [Project(id: 'p1', code: 'P1', name: 'Test Tower'), Project(id: 'p2', code: 'P2', name: 'Harbour Mall')];
}

void main() {
  late List<(String, DbRow)> calls;
  final data = BudgetYear.fromMap(2026, yearMap());

  setUp(() {
    calls = [];
    ProjectService().repository = _Projects();
    BudgetApi.download = (_) async => Uint8List(4);
    BudgetApi.rpc = (function, params) async {
      calls.add((function, params));
      return switch (function) {
        'budget_categories' => categories,
        'budget_claims' => <dynamic>[claim()],
        'budget_year' => yearMap(),
        'budget_claim_history' => <dynamic>[],
        _ => null,
      };
    };
  });

  Future<void> pump(WidgetTester tester, Widget screen, {double width = 390}) async {
    tester.view.physicalSize = Size(width, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      builder: (context, app) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)), child: app!),
      home: screen,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  test('only verified claims are expenses, and sen add up without drift', () {
    expect(data.spent(month: 1), 50000);
    expect(data.remaining(month: 1), 50000);
    expect(data.utilisation(month: 1), 50);
    expect(data.spent(), 170000);
    expect(data.allocation(), 200000);
    expect([for (var m = 1; m <= 12; m++) data.spent(month: m)].reduce((a, b) => a + b), data.spent());
    expect(data.extremes(), (highest: 3, lowest: 1));
  });

  test('no budget is not a budget of zero, and unbudgeted spending is counted', () {
    expect(data.allocation(month: 2), null);
    expect(data.utilisation(month: 2), null);
    // Project 2 spent in March; only project 1 has a March budget.
    expect(data.unbudgeted(), 1);
    expect(data.unbudgeted(month: 1), 0);
  });

  test('money text', () {
    expect(formatRm(123456789), 'RM 1,234,567.89');
    expect(formatRm(-5), '-RM 0.05');
    expect(toSen('19.99'), 1999);
  });

  test('three statuses come from the one stored status', () {
    final c = Claim(claim(extra: {'status': 'pending_receipt', 'receipt_received_at': null}));
    expect((c.approvalLabel, c.hasHardcopy), ('Pending', false));
    expect(Claim(claim(extra: {'status': 'verified'})).approvalLabel, 'Approved');
    expect(Claim(claim(extra: {'status': 'rejected'})).financeLabel, 'Rejected');
  });

  test('PDF and Excel hold the report figures', () async {
    final cats = [for (final c in categories) ClaimCategory.fromMap(c)];
    final yearly = yearlyReport(data, cats, null, 'All projects');
    final book = Excel.decodeBytes(buildExcel(yearly));
    expect(book.tables.keys, ['Summary', 'Months', 'Categories']);
    String cell(String sheet, int row, int col) => '${book.tables[sheet]!.rows[row][col]?.value}';
    expect((cell('Summary', 3, 1), cell('Summary', 4, 1)), ('2000', '1700'));
    expect((cell('Months', 3, 0), cell('Months', 3, 2), cell('Months', 4, 1)), ('January', '500', 'null'));
    // A saved review keeps its own figures in the report.
    final monthly = monthlyReport(data, cats, 1, null, 'All projects');
    expect((monthly.tables.first.rows[1][1] as Money).sen, 45000);
    for (final r in [yearly, monthly]) {
      expect(latin1.decode((await buildPdf(r)).sublist(0, 5)), '%PDF-');
    }
  });

  testWidgets('staff and supervisors see only claims, and no totals are requested', (tester) async {
    for (final role in [UserRole.staff, UserRole.supervisor]) {
      await pump(tester, BudgetScreen(user: user(role)));
      expect(find.text('New Claim'), findsOneWidget);
      expect(find.text('Dashboard'), findsNothing);
      expect(calls.map((c) => c.$1), isNot(contains('budget_year')));
    }
  });

  testWidgets('admin pages fit a phone and a computer', (tester) async {
    for (final width in [360.0, 1200.0]) {
      await pump(tester, BudgetScreen(user: user(UserRole.admin)), width: width);
      expect(find.byType(BudgetVsActualChart), findsOneWidget);
      expect(find.text('Set Monthly Budget'), findsOneWidget);
      await tapText(tester, 'Machinery');
      for (final tab in ['Monthly Review', 'Yearly Summary', 'Claims']) {
        await tapText(tester, tab);
        expect(tester.takeException(), null, reason: '$tab at $width');
      }
    }
  });

  testWidgets('only admins write reviews and set budgets', (tester) async {
    // No saved reviews: a month that has one shows Update Review instead.
    final rpc = BudgetApi.rpc;
    BudgetApi.rpc = (function, params) async =>
        function == 'budget_year' ? {...yearMap(), 'reviews': <dynamic>[]} : await rpc(function, params);
    await pump(tester, BudgetScreen(user: user(UserRole.finance)), width: 1200);
    expect(find.text('To Verify (1)'), findsOneWidget);
    await tapText(tester, 'Dashboard');
    expect(find.text('Set Monthly Budget'), findsNothing);
    await tapText(tester, 'Monthly Review');
    expect(find.text('Write Review'), findsNothing);
    await pump(tester, BudgetScreen(user: user(UserRole.admin)), width: 1200);
    await tapText(tester, 'Monthly Review');
    expect(find.text('Write Review'), findsOneWidget);
  });

  Future<void> detail(WidgetTester tester, UserRole role, [DbRow extra = const {}]) =>
      pump(tester, ClaimDetailScreen(claim: Claim(claim(extra: extra)), user: user(role), onEdit: (_) async => false));

  testWidgets('only Finance can verify, and not its own claim', (tester) async {
    for (final role in [UserRole.staff, UserRole.admin]) {
      await detail(tester, role);
      expect(find.text('Verify Claim'), findsNothing);
    }
    await detail(tester, UserRole.finance, {'is_mine': true});
    expect(find.text('Verify Claim'), findsNothing);
    await detail(tester, UserRole.finance, {'status': 'pending_receipt', 'receipt_received_at': null});
    expect(find.text('Verify Claim'), findsNothing);
    expect(find.text('Paper Receipt Received'), findsOneWidget);
    await detail(tester, UserRole.finance, {'similar': <dynamic>[3]});
    expect(find.textContaining('CLM-00003'), findsOneWidget);
    await tapText(tester, 'Verify Claim');
    expect(calls.last.$1, 'budget_decide_claim');
    expect(calls.last.$2, {'p_claim': 'c1', 'p_step': 'verify', 'p_reason': null});
  });

  testWidgets('a claim cannot be sent without a receipt', (tester) async {
    await pump(tester, BudgetScreen(user: user(UserRole.staff)));
    await tapText(tester, 'New Claim');
    await tapText(tester, 'Submit Claim');
    expect(find.text('Attach the receipt.'), findsOneWidget);
    expect(calls.map((c) => c.$1), isNot(contains('budget_save_claim')));
  });

  testWidgets('the Finance dashboard has the budget module only', (tester) async {
    await pump(tester, StaffDashboardScreen(user: user(UserRole.finance), onSignOut: () {}));
    expect(find.textContaining('MOD-04'), findsWidgets);
    expect(find.textContaining('MOD-05'), findsNothing);
  });
}
