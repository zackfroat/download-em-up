import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insideteam/features/auth/models/user_profile.dart';
import 'package:insideteam/features/auth/models/user_role.dart';
import 'package:insideteam/features/meetings/models/meeting.dart';
import 'package:insideteam/features/meetings/screens/meeting_detail_screen.dart';
import 'package:insideteam/features/meetings/screens/meetings_screen.dart';
import 'package:insideteam/features/meetings/services/meeting_api.dart';
import 'package:insideteam/features/projects/models/project.dart';
import 'package:insideteam/features/projects/services/project_repository.dart';
import 'package:insideteam/features/projects/services/project_service.dart';
import 'package:insideteam/features/subcontractors/models/subcontractor.dart' show DbRow;
import 'package:insideteam/features/subcontractors/widgets/record_form.dart' show isoDate;

const staff = UserProfile(id: 'u1', email: 'a@test.local', fullName: 'Test User', employeeId: 'E1', role: UserRole.staff);
const projects = [Project(id: 'p1', code: 'P1', name: 'Test Tower'), Project(id: 'p2', code: 'P2', name: 'Harbour Mall')];

String day(int fromToday) {
  final now = DateTime.now();
  return isoDate(DateTime(now.year, now.month, now.day + fromToday));
}

DbRow action(String id, String status, int due) => {
      'id': id, 'description': 'Action $id', 'pic': 'Siti', 'due_on': day(due), 'priority': 'high', 'status': status,
    };

DbRow meeting(String id, {DbRow extra = const {}}) => {
      'id': id, 'project_id': 'p1', 'project': 'Test Tower', 'title': 'Meeting $id', 'meeting_date': '2026-03-10',
      'meeting_type': 'weekly', 'distributed_on': null, 'distributed_to': null, 'created_by_name': 'Ali', 'can_delete': true,
      'document_count': 0, 'actions': <dynamic>[], ...extra,
    };

Uint8List docx(String body) {
  final xml = utf8.encode('<w:document xmlns:w="x"><w:body>$body</w:body></w:document>');
  return Uint8List.fromList(ZipEncoder().encode(Archive()..addFile(ArchiveFile('word/document.xml', xml.length, xml)))!);
}

class _Projects extends MockProjectRepository {
  @override
  Future<List<Project>> fetchProjects() async => projects;
}

void main() {
  late List<(String, DbRow)> calls;
  late List<String> removed;
  late DbRow detail;
  String? failWith;
  final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4'));

  setUp(() {
    calls = [];
    removed = [];
    failWith = null;
    detail = meeting('m1', extra: {
      'points': <dynamic>[
        <String, dynamic>{'id': 'pt1', 'topic': 'Crane', 'notes': 'Too slow'},
        <String, dynamic>{'id': 'pt2', 'topic': 'Concrete', 'notes': null},
      ],
      'decisions': <dynamic>[
        <String, dynamic>{'id': 'd1', 'decision': 'Hire another crane', 'point_ids': <dynamic>['pt1']},
      ],
      'actions': <dynamic>[action('a1', 'pending', -1)],
      'documents': <dynamic>[
        <String, dynamic>{'id': 'f1', 'file_name': 'Minutes.pdf', 'file_path': 'm1/u1/old.pdf', 'uploaded_by': 'Ali', 'uploaded_at': '2026-03-11T02:00:00Z'},
      ],
      'people': <dynamic>['Siti Noor', 'Ali Ahmad'],
    });
    ProjectService().repository = _Projects();
    MeetingApi.upload = (_, _) async {};
    MeetingApi.remove = (paths) async => removed.addAll(paths);
    MeetingApi.download = (_) async => pdf;
    MeetingApi.pick = () async => XFile.fromData(pdf, name: 'New.pdf', path: 'New.pdf');
    MeetingApi.rpc = (function, params) async {
      calls.add((function, params));
      if (failWith != null && function == failWith) throw const ProjectException('It failed.');
      return switch (function) {
        'meeting_list' => <dynamic>[
            meeting('m1', extra: {'title': 'Weekly sync', 'actions': <dynamic>[action('a1', 'pending', -1), action('a2', 'completed', -5)]}),
            meeting('m2', extra: {
              'title': 'Crane review', 'project_id': 'p2', 'project': 'Harbour Mall', 'distributed_on': '2026-03-12',
              'actions': <dynamic>[action('a3', 'in_progress', 0)],
            }),
          ],
        'meeting_detail' => detail,
        'meeting_save' => 'm1',
        'meeting_delete' => <dynamic>['m1/u1/old.pdf'],
        'meeting_delete_item' => params['p_kind'] == 'document' ? 'm1/u1/old.pdf' : null,
        'meeting_save_document' => params['p_replaces'] == null ? null : 'm1/u1/old.pdf',
        _ => null,
      };
    };
  });

  Future<void> pump(WidgetTester tester, Widget screen, {double width = 390}) async {
    tester.view.physicalSize = Size(width, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, app) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)), child: app!),
      home: screen,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openDetail(WidgetTester tester, {double width = 390}) =>
      pump(tester, const MeetingDetailScreen(meetingId: 'm1', user: staff, projects: projects), width: width);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String label, String text) =>
      tester.enterText(find.ancestor(of: find.text(label), matching: find.byType(TextFormField)), text);

  DbRow sent(String function) => calls.lastWhere((c) => c.$1 == function).$2;

  test('follow-up status and overdue come from the action items', () {
    FollowUpStatus status(List<DbRow> actions) => Meeting(meeting('m', extra: {'actions': actions})).followUp;
    expect(status([]), FollowUpStatus.none);
    expect(status([action('a', 'pending', 0)]), FollowUpStatus.pending);
    expect(status([action('a', 'pending', 1), action('b', 'completed', -9)]), FollowUpStatus.inProgress);
    expect(status([action('a', 'in_progress', -1)]), FollowUpStatus.overdue);
    expect(status([action('a', 'completed', -9)]), FollowUpStatus.completed);
  });

  test('minutes are checked by type and content', () {
    String? problem(String name, List<int> bytes) => MeetingApi.problemWith((name: name, bytes: Uint8List.fromList(bytes)));
    expect(problem('a.PDF', pdf), isNull);
    expect(problem('a.docx', docx('')), isNull);
    expect(problem('a.doc', [0xD0, 0xCF, 0x11, 0xE0, 1]), isNull);
    expect(problem('a.exe', pdf), contains('Choose a PDF'));
    expect(problem('a.docx', pdf), contains('not a working DOCX'));
    expect(problem('a.pdf', []), contains('not a working PDF'));
  });

  test('DOCX text is read by paragraph', () {
    final file = docx('<w:p><w:r><w:t>Site </w:t></w:r><w:r><w:t>&amp; safety</w:t></w:r></w:p><w:p><w:r><w:t>Next</w:t></w:r></w:p>');
    expect(MeetingApi.docxText(file), ['Site & safety', 'Next']);
    expect(MeetingApi.docxText(pdf), isNull);
  });

  test('a file whose record could not be saved is removed again', () async {
    failWith = 'meeting_save_document';
    await expectLater(
      MeetingApi.saveDocument('m1', (name: 'a.pdf', bytes: pdf), userId: 'u1'),
      throwsA(isA<ProjectException>()),
    );
    expect(removed.single, matches(RegExp(r'^m1/u1/[0-9a-f]{32}\.pdf$')));
  });

  for (final width in [360.0, 1200.0]) {
    testWidgets('statistics, filters and follow-up at $width', (tester) async {
      await pump(tester, const MeetingsScreen(user: staff), width: width);
      expect(find.text('33% completed'), findsOneWidget);
      await tap(tester, find.text('Meetings').first);
      expect(find.text('2 meetings'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'CRANE');
      await tester.pumpAndSettle();
      expect(find.text('Weekly sync'), findsNothing);
      expect(find.text('Crane review'), findsOneWidget);
      await tap(tester, find.text('Clear Filters'));
      await tap(tester, find.text('All projects'));
      await tap(tester, find.text('Test Tower').last);
      expect(find.text('Crane review'), findsNothing);
      await tap(tester, find.text('Clear Filters'));
      await tap(tester, find.text('Follow-Up'));
      expect(find.text('Overdue Action Items (1)'), findsOneWidget);
      expect(find.text('Other Outstanding Action Items (1)'), findsOneWidget);
      expect(find.text('Minutes Not Distributed (1)'), findsOneWidget);
    });
  }

  testWidgets('a new meeting is validated, saved and opened', (tester) async {
    await pump(tester, const MeetingsScreen(user: staff));
    await tap(tester, find.text('New Meeting'));
    await tap(tester, find.text('Create Meeting'));
    expect(find.text('Meeting Title required'), findsOneWidget);
    expect(find.text('Meeting Type required'), findsOneWidget);
    expect(calls.map((c) => c.$1), isNot(contains('meeting_save')));
    await type(tester, 'Meeting Title', 'Kick-off');
    await tap(tester, find.text('Meeting Type'));
    await tap(tester, find.text('Technical').last);
    await tap(tester, find.text('Create Meeting'));
    expect(sent('meeting_save')['p'],
        {'id': null, 'project_id': 'p1', 'meeting_date': day(0), 'title': 'Kick-off', 'meeting_type': 'technical'});
    expect(find.text('Meeting Record'), findsOneWidget);
  });

  testWidgets('points, decisions and action items can be added, edited and deleted', (tester) async {
    await openDetail(tester, width: 1200);
    expect(find.text('From point 1: Crane'), findsOneWidget);

    await tap(tester, find.byTooltip('Edit Discussion Point 2'));
    await type(tester, 'Notes or Explanation (optional)', 'Cracks');
    await tap(tester, find.text('Save'));
    expect(sent('meeting_save_item'),
        {'p_meeting': 'm1', 'p_kind': 'point', 'p': {'id': 'pt2', 'topic': 'Concrete', 'notes': 'Cracks'}});

    await tap(tester, find.byTooltip('Edit Decision 1'));
    await tap(tester, find.text('2. Concrete').last);
    await tap(tester, find.text('Save'));
    expect((sent('meeting_save_item')['p'] as DbRow)['point_ids'], ['pt1', 'pt2']);

    await tap(tester, find.text('Add Action Item'));
    await tap(tester, find.text('Save'));
    expect(find.text('Person in Charge (PIC) required'), findsOneWidget);
    expect(find.text('Target Completion Date required'), findsOneWidget);
    await type(tester, 'Action Description', 'Call supplier');
    await type(tester, 'Person in Charge (PIC)', 'sit');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Siti Noor'));
    await tap(tester, find.text('Target Completion Date'));
    await tap(tester, find.text('OK'));
    await tap(tester, find.text('Save'));
    expect(sent('meeting_save_item')['p'], {
      'id': null, 'description': 'Call supplier', 'pic': 'Siti Noor', 'due_on': day(0), 'priority': 'medium', 'status': 'pending',
    });

    await tap(tester, find.byTooltip('Delete Action Item 1'));
    await tap(tester, find.text('Cancel'));
    expect(calls.map((c) => c.$1), isNot(contains('meeting_delete_item')));
    await tap(tester, find.byTooltip('Delete Action Item 1'));
    await tap(tester, find.text('Delete'));
    expect(sent('meeting_delete_item'), {'p_meeting': 'm1', 'p_kind': 'action', 'p_id': 'a1'});
  });

  testWidgets('minutes can be replaced and deleted', (tester) async {
    await openDetail(tester);
    await tap(tester, find.byTooltip('Replace'));
    expect(sent('meeting_save_document')['p_replaces'], 'f1');
    expect(sent('meeting_save_document')['p_name'], 'New.pdf');
    expect(removed, ['m1/u1/old.pdf']);
    await tap(tester, find.byTooltip('Preview'));
    expect(find.text('Open PDF'), findsOneWidget);
    await tap(tester, find.text('Close'));
    await tap(tester, find.byTooltip('Delete Document'));
    await tap(tester, find.text('Delete'));
    expect(sent('meeting_delete_item')['p_kind'], 'document');
    expect(removed, ['m1/u1/old.pdf', 'm1/u1/old.pdf']);
  });

  testWidgets('only people who may delete the meeting see the button, and errors are shown', (tester) async {
    failWith = 'meeting_delete';
    await openDetail(tester);
    await tap(tester, find.text('Delete Meeting'));
    await tap(tester, find.text('Delete Meeting').last);
    expect(find.text('It failed.'), findsOneWidget);
    detail['can_delete'] = false;
    await tap(tester, find.byTooltip('Reload'));
    expect(find.text('Delete Meeting'), findsNothing);
  });
}
