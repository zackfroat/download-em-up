import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insideteam/features/auth/services/auth_service.dart';
import 'package:insideteam/features/projects/models/project.dart';
import 'package:insideteam/features/projects/screens/projects_screen.dart';
import 'package:insideteam/features/projects/services/project_repository.dart';
import 'package:insideteam/features/projects/services/project_service.dart';
import 'package:insideteam/features/projects/widgets/project_team_sheet.dart';

void main() {
  final service = ProjectService();
  late MockProjectRepository repo;

  Future<void> signIn(String email, String password) async {
    final result = await AuthService().signIn(identifier: email, password: password);
    expect(result.isSuccess, isTrue, reason: result.errorMessage);
  }

  Future<void> asAdmin() => signIn('admin@insideteam.com', 'password123');
  Future<void> asStaff() => signIn('staff@insideteam.com', 'password123');

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), textScaler: TextScaler.linear(0.5)),
        child: child,
      ),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    service.clear();
    repo = MockProjectRepository();
    service.repository = repo;
  });

  test('dates and status survive the trip to the database format', () {
    final map = Project(
      code: 'A', name: 'B', startDate: DateTime(2026, 1, 5), status: ProjectStatus.onHold,
    ).toMap();
    expect(map['start_date'], '2026-01-05');
    expect(map['end_date'], isNull);
    final back = Project.fromMap({...map, 'id': 'x'});
    expect(back.startDate, DateTime(2026, 1, 5));
    expect(back.status, ProjectStatus.onHold);
  });

  test('staff see a project only while assigned, and cannot create', () async {
    await asAdmin();
    final created = await service.save(const Project(code: 'NEW', name: 'New Project'));
    expect(service.selected?.id, created.id);

    await asStaff();
    expect((await repo.fetchProjects()).map((p) => p.code), ['DEMO-01']);
    expect(repo.save(const Project(code: 'X', name: 'X')), throwsA(isA<ProjectException>()));

    await asAdmin();
    await repo.setMember(created.id, 'mock-uuid-staff-001', assigned: true);
    await asStaff();
    expect((await repo.fetchProjects()).length, 2);
  });

  test('sign-out drops projects, even from a request still in flight', () async {
    await asAdmin();
    final loading = service.load();
    service.clear();
    await loading;
    expect(service.projects, isEmpty);
    expect(service.isLoading, isFalse);
  });

  testWidgets('admin creates a project from the form', (tester) async {
    await tester.runAsync(asAdmin);
    await tester.runAsync(service.load);
    await pump(tester, const ProjectsScreen(isAdmin: true));

    await tester.tap(find.text('New Project'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create Project'));
    await tester.tap(find.text('Create Project'));
    await tester.pumpAndSettle();
    expect(find.text('Project code required'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Project Code'), 'demo-01');
    await tester.enterText(find.widgetWithText(TextFormField, 'Project Name'), 'River Bridge');
    await tester.tap(find.text('Create Project'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already exists'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Project Code'), 'RB-01');
    await tester.tap(find.text('Create Project'));
    await tester.pumpAndSettle();
    expect(find.text('River Bridge'), findsOneWidget);
    expect(service.selected?.code, 'RB-01');
  });

  testWidgets('staff get no create, edit or team controls', (tester) async {
    await tester.runAsync(asStaff);
    await tester.runAsync(service.load);
    await pump(tester, const ProjectsScreen(isAdmin: false));
    expect(find.text('Demo Tower Line'), findsOneWidget);
    for (final label in ['New Project', 'Edit', 'Team']) {
      expect(find.text(label), findsNothing);
    }
  });

  testWidgets('admin removes a staff member from the team', (tester) async {
    await tester.runAsync(asAdmin);
    final project = (await tester.runAsync(repo.fetchProjects))!.single;
    await pump(tester, Scaffold(body: ProjectTeamSheet(project: project)));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => repo.fetchMemberIds(project.id)), isEmpty);
  });
}
