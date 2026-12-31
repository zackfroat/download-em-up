import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insideteam/features/projects/services/project_repository.dart';
import 'package:insideteam/features/projects/services/project_service.dart';
import 'package:insideteam/features/auth/services/auth_service.dart';
import 'package:insideteam/features/subcontractors/models/subcontractor.dart';
import 'package:insideteam/features/subcontractors/screens/subcontractor_detail_screen.dart';
import 'package:insideteam/features/subcontractors/screens/subcontractor_screen.dart';
import 'package:insideteam/features/subcontractors/services/subcontractor_api.dart';
import 'package:insideteam/features/subcontractors/services/summary_report.dart';

DbRow contract({DbRow performance = const {}, DbRow extra = const {}}) => {
      'id': 'c1', 'contract_number': 'C-1', 'start_date': '2026-01-01', 'completion_date': '2027-12-31',
      'required_manpower': 10, 'required_machinery': 4, 'completed_on': null,
      'company': <String, dynamic>{'id': 's1', 'company_name': 'Mega <Piling>', 'trade': 'Piling'},
      'performance': <String, dynamic>{
        'spi': 92.5, 'grade': 'A', 'excluded': false, 'strikes': 0, 'safety': 100, 'timeline': 100, 'resources': 75,
        'ncrs': 0, 'open_actions': 0, 'overdue_actions': 0, 'campaign_missed': false, 'planned': 50, 'actual': 50,
        'manpower': 5, 'machinery': 4, ...performance,
      },
      ...extra,
    };

void main() {
  late List<(String, DbRow)> calls;
  late DbRow current;

  setUp(() {
    calls = [];
    current = contract();
    SubcontractorApi.rpc = (function, params) async {
      calls.add((function, params));
      return switch (function) {
        'sub_overview' => <String, dynamic>{'contracts': [current], 'settings': <String, dynamic>{'weight_safety': 40}},
        'sub_detail' => current,
        'sub_companies' => <dynamic>[],
        _ => null,
      };
    };
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
        child: app!,
      ),
      home: screen,
    ));
    await tester.pumpAndSettle();
  }

  Widget detail({required bool isAdmin, SubcontractorTab tab = SubcontractorTab.summary}) => SubcontractorDetailScreen(
      contractId: 'c1', companyName: 'Mega', projectName: 'P', isAdmin: isAdmin, initialTab: tab);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('dashboard shows scores and only admins can add or change scoring', (tester) async {
    await tester.runAsync(() async {
      ProjectService().clear();
      ProjectService().repository = MockProjectRepository();
      await AuthService().signIn(identifier: 'admin@insideteam.com', password: 'password123');
      await ProjectService().load();
    });
    await pump(tester, const SubcontractorScreen(isAdmin: true));
    expect(find.text('92.5'), findsOneWidget);
    expect(find.text('Add Subcontractor'), findsOneWidget);
    expect(find.byTooltip('SPI scoring'), findsOneWidget);
    await pump(tester, const SubcontractorScreen(isAdmin: false));
    expect(find.text('Mega <Piling>'), findsOneWidget);
    expect(find.text('Add Subcontractor'), findsNothing);
    expect(find.byTooltip('SPI scoring'), findsNothing);
  });

  testWidgets('safety actions follow the role', (tester) async {
    current = contract(extra: {
      'safety_records': [
        <String, dynamic>{'id': 'r1', 'kind': 'ncr', 'record_date': '2026-12-01', 'details': 'No harness', 'status': 'action_submitted',
          'due_date': '2026-12-08', 'follow_up_count': 0},
      ],
      'red_cards_due': [<String, dynamic>{'worker_name': 'Ali', 'worker_id': 'W1', 'violations': 3}],
    });
    await pump(tester, detail(isAdmin: false, tab: SubcontractorTab.safety));
    expect(find.text('NCR'), findsWidgets);
    for (final label in ['Red Card', 'Issue Red Card', 'Verified, Close', 'Cancel Record']) {
      expect(find.text(label), findsNothing, reason: label);
    }

    await pump(tester, detail(isAdmin: true, tab: SubcontractorTab.safety));
    await tap(tester, find.text('Verified, Close'));
    expect(calls.any((c) => c.$1 == 'sub_follow_up' && c.$2['p_step'] == 'close'), isTrue);
    await tap(tester, find.text('Issue Red Card'));
    await tap(tester, find.widgetWithText(ElevatedButton, 'Issue Red Card'));
    final card = calls.singleWhere((c) => c.$1 == 'sub_add_safety').$2['p'] as DbRow;
    expect(card['kind'], 'red_card');
    expect(card['worker_id'], 'W1');
  });

  testWidgets('forms check their input and send whole numbers', (tester) async {
    await pump(tester, detail(isAdmin: false, tab: SubcontractorTab.resources));
    await tap(tester, find.text('Record Today'));
    await tap(tester, find.widgetWithText(ElevatedButton, 'Save'));
    expect(find.text('Workers on Site required'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Workers on Site'), '-3');
    await tester.enterText(find.widgetWithText(TextFormField, 'Active Machines'), '4');
    await tap(tester, find.widgetWithText(ElevatedButton, 'Save'));
    expect(find.text('Enter a whole number, 0 or more'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Workers on Site'), '9');
    await tap(tester, find.widgetWithText(ElevatedButton, 'Save'));
    final sent = calls.singleWhere((c) => c.$1 == 'sub_add_resources').$2;
    expect((sent['p_manpower'], sent['p_machinery']), (9, 4));
  });

  testWidgets('an excluded subcontractor gets no new site records', (tester) async {
    current = contract(performance: {'excluded': true, 'strikes': 3, 'grade': 'red'});
    await pump(tester, detail(isAdmin: true, tab: SubcontractorTab.safety));
    expect(find.textContaining('Excluded from this site'), findsOneWidget);
    expect(find.text('Add Record'), findsNothing);
  });

  test('memo dates stay inside short months', () {
    final c = SubcontractorContract.fromMap(contract(extra: {'completion_date': '2027-06-30'}));
    expect(c.memoDue(4), DateTime(2027, 2, 28));
    expect(c.memoDue(1), DateTime(2027, 5, 30));
  });

  test('summary escapes text and handles missing values', () {
    final html = buildSummaryReport(SubcontractorContract.fromMap(contract(performance: {'spi': null, 'actual': null})), 'P & Q');
    expect(html, contains('Mega &lt;Piling&gt;'));
    expect(html, contains('P &amp; Q'));
    expect(html, isNot(contains('null')));
  });
}
