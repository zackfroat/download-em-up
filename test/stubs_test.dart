import 'dart:convert';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insideteam/features/auth/models/user_role.dart';
import 'package:insideteam/features/auth/services/auth_service.dart';
import 'package:insideteam/features/projects/services/project_repository.dart';
import 'package:insideteam/features/projects/services/project_service.dart';
import 'package:insideteam/features/stubs/models/stub_record.dart';
import 'package:insideteam/features/stubs/screens/stub_detail_screen.dart';
import 'package:insideteam/features/stubs/services/stub_api.dart';
import 'package:insideteam/features/stubs/widgets/stub_flowchart_modal.dart';
import 'package:insideteam/features/stubs/widgets/stub_section.dart';
import 'package:insideteam/features/subcontractors/models/subcontractor.dart' show DbRow;

DbRow setting({List<String> wrong = const [], bool? verified, bool changed = false, DbRow? drawing}) => {
      'id': 's1', 'dimension_id': 'h0', 'tower_height': '23RT+0m', 'a1': 9374, 'a2': 13257, 'b1': wrong.isEmpty ? 9643 : 9634,
      'entered_by_name': 'Ali', 'entered_at': '2026-12-20T02:00:00Z', 'verified': verified,
      'checked_by_name': verified == null ? null : 'Sam', 'checked_at': verified == null ? null : '2026-12-21T02:00:00Z',
      'reason': verified == false ? 'Swapped digits' : null, 'wrong': <dynamic>[...wrong], 'drawing_changed': changed, 'drawing': drawing,
    };

DbRow record(String stage, {DbRow? values, DbRow extra = const {}}) => {
      'id': 'r1', 'tower_ref': 'T12', 'stage': stage, 'drawing_name': 'Stub 23T.pdf', 'created_by_name': 'Ali',
      'created_at': '2026-12-20T02:00:00Z', 'concreted_on': null, 'return_reason': null, 'limit_mm': 2.5,
      'can_verify': false, 'can_approve': false, 'can_delete': false,
      'heights': <dynamic>[<String, dynamic>{'id': 'h0', 'tower_height': '23RT+0m'}],
      'setting': values ?? setting(), 'settings': <dynamic>[values ?? setting()],
      'inspections': <dynamic>[], 'files': <dynamic>[], ...extra,
    };

const file = <String, dynamic>{
  'id': 'f1', 'file_name': 'Survey.pdf', 'file_path': 'r1/u/1.pdf', 'uploaded_by_name': 'Ali', 'uploaded_at': '2026-12-22T02:00:00Z',
};

void main() {
  late List<(String, DbRow)> calls;
  late List<String> removed;
  late DbRow detail;
  late DbRow overview;
  String? failWith;

  DbRow sent(String function) => calls.lastWhere((c) => c.$1 == function).$2;
  bool wasCalled(String function) => calls.any((c) => c.$1 == function);

  setUp(() {
    calls = [];
    removed = [];
    failWith = null;
    detail = record('verifying');
    overview = {'is_admin': false, 'limit_mm': null, 'drawings': <dynamic>[], 'records': <dynamic>[]};
    ProjectService().clear();
    ProjectService().repository = MockProjectRepository();
    StubApi.upload = (_, _) async {};
    StubApi.remove = (paths) async => removed.addAll(paths);
    StubApi.rpc = (function, params) async {
      calls.add((function, params));
      if (function == failWith) throw const ProjectException('It failed.');
      return switch (function) { 'stub_overview' => overview, 'stub_detail' => detail, 'stub_delete_file' => 'r1/u/1.pdf', _ => null };
    };
  });

  Future<void> show(WidgetTester tester, Widget child, {double width = 390}) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
        child: app!,
      ),
      home: child,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, DbRow d) {
    detail = d;
    return show(tester, const StubDetailScreen(recordId: 'r1'));
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> section(WidgetTester tester, String role) async {
    await tester.runAsync(() async {
      await AuthService().signIn(identifier: '$role@insideteam.com', password: 'password123');
      await ProjectService().load();
    });
    await show(tester, const Scaffold(body: SingleChildScrollView(child: StubSection())));
  }

  test('the supervisor role is read from the database', () {
    expect(UserRole.fromString('supervisor'), UserRole.supervisor);
    expect(UserRole.supervisor.isStaff || UserRole.supervisor.isAdmin || UserRole.supervisor.isFinance, isFalse);
  });

  group('verification', () {
    testWidgets('staff are told to wait and cannot verify', (tester) async {
      await open(tester, record('verifying'));
      expect(find.textContaining('Do not start concreting'), findsOneWidget);
      expect(find.text('Yes, Verified'), findsNothing);
      expect(find.text('No, Send Back'), findsNothing);
      expect(find.text('Record Concreting'), findsNothing);
    });

    testWidgets('staff see which value is wrong, not what it should be', (tester) async {
      await open(tester, record('verifying', values: setting(wrong: ['B1'])));
      expect(find.textContaining('B1 does not match the drawing'), findsOneWidget);
      expect(find.text('B1, differs from drawing'), findsOneWidget);
      expect(find.textContaining('9643'), findsNothing);
    });

    testWidgets('supervisor verifies matching values', (tester) async {
      await open(tester, record('verifying', extra: {'can_verify': true}));
      await tap(tester, find.text('Yes, Verified'));
      expect(wasCalled('stub_verify'), isFalse, reason: 'asks first');
      await tap(tester, find.text('Verify'));
      expect(sent('stub_verify'), {'p_record': 'r1', 'p_setting': 's1', 'p_ok': true});
    });

    testWidgets('supervisor can only send a mismatch back, with a reason', (tester) async {
      final wrong = setting(wrong: ['B1'], drawing: {'a1': 9374, 'a2': 13257, 'b1': 9643});
      await open(tester, record('verifying', values: wrong, extra: {'can_verify': true}));
      expect(find.text('Yes, Verified'), findsNothing);
      expect(find.text('B1, drawing 9643 mm'), findsOneWidget);
      await tap(tester, find.text('No, Send Back'));
      await tap(tester, find.widgetWithText(ElevatedButton, 'Send Back'));
      expect(wasCalled('stub_verify'), isFalse);
      await tester.enterText(field('What has to be corrected'), 'Swapped digits');
      await tap(tester, find.widgetWithText(ElevatedButton, 'Send Back'));
      expect(sent('stub_verify'), {'p_record': 'r1', 'p_setting': 's1', 'p_ok': false, 'p_reason': 'Swapped digits'});
    });

    testWidgets('a setting sent back is entered again from empty fields', (tester) async {
      await open(tester, record('setting', values: setting(verified: false, wrong: ['B1'])));
      expect(find.text('Swapped digits'), findsOneWidget);
      await tap(tester, find.text('Enter Setting Again'));
      await tap(tester, find.text('Send to Supervisor'));
      expect(find.text('A1 (mm) required'), findsOneWidget);
      for (final (label, value) in [('A1 (mm)', '9374'), ('A2 (mm)', '13257'), ('B1 (mm)', '9643')]) {
        await tester.enterText(field(label), value);
      }
      await tap(tester, find.text('Send to Supervisor'));
      expect(sent('stub_enter_setting'), {
        'p_record': 'r1',
        'p': {'dimension_id': 'h0', 'a1': 9374, 'a2': 13257, 'b1': 9643},
      });
    });

    testWidgets('a corrected drawing table stops verification and concreting', (tester) async {
      await open(tester, record('verifying', values: setting(changed: true), extra: {'can_verify': true}));
      expect(find.text('Yes, Verified'), findsNothing);
      await open(tester, record('concreting', values: setting(changed: true, verified: true)));
      expect(find.text('Record Concreting'), findsNothing);
      expect(find.textContaining('drawing table was corrected'), findsOneWidget);
    });
  });

  group('after concreting', () {
    testWidgets('nothing is measured for the user', (tester) async {
      await open(tester, record('inspection', extra: {'concreted_on': '2026-12-22', 'concreted_by_name': 'Ali'}));
      await tap(tester, find.text('Record Inspection'));
      await tap(tester, find.text('Save'));
      expect(find.text('Measured Plumbness (mm) required'), findsOneWidget);
      await tester.enterText(field('Measured Plumbness (mm)'), '1.55');
      await tap(tester, find.text('Save'));
      expect(find.text('Enter a number such as 1.5'), findsOneWidget);
      expect(wasCalled('stub_inspect'), isFalse);
      await tester.enterText(field('Measured Plumbness (mm)'), '1.5');
      await tap(tester, find.text('Save'));
      expect(sent('stub_inspect')['p_plumbness'], '1.5');
    });

    testWidgets('no limit, no inspection', (tester) async {
      await open(tester, record('inspection', extra: {'limit_mm': null}));
      expect(find.textContaining('has to set the plumbness limit'), findsOneWidget);
      expect(find.text('Record Inspection'), findsNothing);
    });

    testWidgets('submitting needs a file', (tester) async {
      await open(tester, record('records'));
      expect(find.text('Submit for Final Approval'), findsNothing);
      await open(tester, record('records', extra: {'files': <dynamic>[file]}));
      await tap(tester, find.text('Submit for Final Approval'));
      await tap(tester, find.text('Submit'));
      expect(wasCalled('stub_submit'), isTrue);
    });

    testWidgets('an upload that cannot be saved is removed, and wrong files are refused', (tester) async {
      await tester.runAsync(() => AuthService().signIn(identifier: 'staff@insideteam.com', password: 'password123'));
      final bytes = Uint8List.fromList(utf8.encode('%PDF-1.4'));
      StubApi.pick = () async => XFile.fromData(bytes, name: 'a.exe', path: 'a.exe');
      await open(tester, record('records'));
      await tap(tester, find.text('Upload File'));
      expect(find.text('Choose a JPG, PNG, WEBP or PDF file.'), findsOneWidget);
      expect(wasCalled('stub_add_file'), isFalse);

      StubApi.pick = () async => XFile.fromData(bytes, name: 'a.pdf', path: 'a.pdf');
      failWith = 'stub_add_file';
      await tester.runAsync(() async {
        await expectLater(StubApi.addFile('r1', userId: 'u1'), throwsA(isA<ProjectException>()));
      });
      expect(removed.single, sent('stub_add_file')['p_path']);
      expect(removed.single, matches(RegExp(r'^r1/u1/[0-9a-f]{32}\.pdf$')));
    });

    testWidgets('only the approver sees Approve, and files are locked', (tester) async {
      final waiting = {'files': <dynamic>[file]};
      await open(tester, record('approval', extra: waiting));
      expect(find.text('Approve'), findsNothing);
      expect(find.byTooltip('Delete File'), findsNothing);
      await open(tester, record('approval', extra: {...waiting, 'can_approve': true}));
      await tap(tester, find.text('Approve'));
      await tap(tester, find.text('Approve').last);
      expect(sent('stub_approve'), {'p_record': 'r1', 'p_ok': true});
    });

    testWidgets('a refusal from the database is shown', (tester) async {
      failWith = 'stub_submit';
      await open(tester, record('records', extra: {'files': <dynamic>[file]}));
      await tap(tester, find.text('Submit for Final Approval'));
      await tap(tester, find.text('Submit'));
      expect(find.text('It failed.'), findsOneWidget);
    });
  });

  group('section', () {
    DbRow drawing(List<DbRow> dimensions) => {'id': 'd1', 'file_name': 'Stub 23T.pdf', 'dimensions': <dynamic>[...dimensions]};
    const height = <String, dynamic>{'id': 'h0', 'tower_height': '23RT+0m'};

    testWidgets('staff need the access code, then the table, then can start', (tester) async {
      await section(tester, 'staff');
      expect(find.textContaining('with its access code above'), findsOneWidget);
      expect(find.text('Stub Setup (Admin)'), findsNothing);
      overview = {...overview, 'drawings': <dynamic>[drawing([])]};
      await tap(tester, find.text('Reload'));
      expect(find.textContaining('An admin has to add'), findsOneWidget);
      overview = {...overview, 'drawings': <dynamic>[drawing([height])], 'records': <dynamic>[record('completed')]};
      await tap(tester, find.text('Reload'));
      expect(find.text('T12 · 23RT+0m'), findsOneWidget);

      await tap(tester, find.text('New Stub Record'));
      await tester.enterText(field('Tower No. or Location'), 'T13');
      await tap(tester, find.byType(DropdownButtonFormField<Object>));
      await tap(tester, find.text('23RT+0m').last);
      for (final (label, value) in [('A1 (mm)', '9374'), ('A2 (mm)', '13257'), ('B1 (mm)', '9643')]) {
        await tester.enterText(field(label), value);
      }
      await tap(tester, find.text('Send to Supervisor'));
      expect(sent('stub_start')['p'], {
        'tower_ref': 'T13', 'dimension_id': 'h0', 'a1': 9374, 'a2': 13257, 'b1': 9643, 'drawing_id': 'd1',
      });
    });

    testWidgets('admin sets the limit and is warned about a likely typing mistake', (tester) async {
      overview = {
        ...overview,
        'is_admin': true,
        'drawings': <dynamic>[
          drawing([
            {...height, 'a1': 9374, 'a2': 13257, 'b1': 9643},
            {'id': 'h3', 'tower_height': '23RT+3m', 'a1': 10694, 'a2': 15213, 'b1': 10963},
          ]),
        ],
      };
      await section(tester, 'admin');
      expect(find.textContaining('not the diagonal of a square'), findsOneWidget);
      await tap(tester, find.text('Set Limit'));
      await tester.enterText(field('Largest Allowed Plumbness (mm)'), '2.5');
      await tap(tester, find.text('Save'));
      expect(sent('stub_set_limit')['p_limit'], '2.5');
    });
  });

  testWidgets('every step fits on a phone and a wide screen', (tester) async {
    for (final width in [360.0, 1200.0]) {
      for (final stage in StubStage.values) {
        detail = record(stage.name, values: setting(verified: true), extra: {
          'can_verify': true, 'can_approve': true, 'can_delete': true, 'concreted_on': '2026-12-22', 'files': <dynamic>[file],
          'inspections': <dynamic>[
            <String, dynamic>{'plumbness_mm': 1.5, 'limit_mm': 2.5, 'passed': true, 'inspected_on': '2026-12-23', 'inspected_by_name': 'Ali', 'notes': null},
          ],
        });
        await show(tester, const StubDetailScreen(recordId: 'r1'), width: width);
        expect(find.text(stage.label), findsOneWidget);
      }
      await show(tester, const StubFlowchartModal(), width: width);
      expect(find.text('Supervisor Verifies the Setting'), findsOneWidget);
    }
  });
}
