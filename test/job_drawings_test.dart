import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insideteam/features/auth/services/auth_service.dart';
import 'package:insideteam/features/projects/models/project_drawing.dart';
import 'package:insideteam/features/projects/services/drawing_repository.dart';
import 'package:insideteam/features/projects/services/project_repository.dart';
import 'package:insideteam/features/projects/services/project_service.dart';
import 'package:insideteam/features/projects/widgets/job_drawings_section.dart';

void main() {
  const job = 'mock-project-1';
  final bytes = Uint8List.fromList([1, 2, 3]);
  late MockDrawingRepository repo;

  Future<void> signIn(String role) async {
    final r = await AuthService().signIn(identifier: '$role@insideteam.com', password: 'password123');
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
  }

  Future<void> pump(WidgetTester tester, {required bool isAdmin}) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
        child: app!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: JobDrawingsSection(isAdmin: isAdmin))),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    DrawingRepository.instance = repo = MockDrawingRepository();
    ProjectService().clear();
    ProjectService().repository = MockProjectRepository();
  });

  test('database rows are read, with and without admin details', () {
    final row = {
      'id': 'd', 'project_id': 'p', 'file_name': 'Plan.PDF', 'file_path': 'p/u/x.pdf',
      'submitted_at': '2026-12-30T08:00:00+00:00', 'approved_at': null,
    };
    final staff = ProjectDrawing.fromMap(row);
    expect(staff.isApproved, isFalse);
    expect(staff.accessCode, isNull);
    final admin = ProjectDrawing.fromMap({
      ...row,
      'approved_at': '2026-12-30T09:00:00+00:00',
      'sender': {'full_name': 'Ali'},
      'drawing_access_codes': {'code': 'AFC-001'},
    });
    expect(admin.isApproved, isTrue);
    expect(admin.submittedByName, 'Ali');
    expect(admin.accessCode, 'AFC-001');
    expect(ProjectDrawing.extensionOf(admin.fileName), 'pdf');
  });

  testWidgets('staff send, admin approves with a code, staff find it by code', (tester) async {
    await tester.runAsync(() async {
      await signIn('staff');
      await ProjectService().load();
      await repo.send(job, 'Tower.pdf', bytes);
    });
    await pump(tester, isAdmin: false);
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);

    await tester.runAsync(() => signIn('admin'));
    await pump(tester, isAdmin: true);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'abc');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Approve Drawing'));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 6 characters'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'AFC-001');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Approve Drawing'));
    await tester.pumpAndSettle();
    expect(find.text('Access code: AFC-001'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);

    await tester.runAsync(() => signIn('staff'));
    await pump(tester, isAdmin: false);
    expect(find.textContaining('AFC-001'), findsNothing, reason: 'staff must not be shown the code');
    expect(find.text('Download for Site'), findsNothing);
    await tester.enterText(find.byType(TextField), 'WRONG-1');
    await tester.tap(find.byTooltip('Find drawing'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No approved drawing'), findsOneWidget);
    expect(find.text('Download for Site'), findsNothing);
    await tester.enterText(find.byType(TextField), 'afc-001');
    await tester.tap(find.byTooltip('Find drawing'));
    await tester.pumpAndSettle();
    expect(find.text('Download for Site'), findsOneWidget);
  });

  testWidgets('without a job there is nothing to send to', (tester) async {
    await pump(tester, isAdmin: false);
    expect(find.textContaining('Choose a project'), findsOneWidget);
    expect(find.text('Send Drawing'), findsNothing);
  });
}
