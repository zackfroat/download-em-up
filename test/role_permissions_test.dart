import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insideteam/features/auth/services/auth_service.dart';
import 'package:insideteam/features/documentation/models/controlled_drawing.dart';
import 'package:insideteam/features/documentation/models/drawing_verification_job.dart';
import 'package:insideteam/features/documentation/screens/documentation_control_screen.dart';
import 'package:insideteam/features/documentation/widgets/controlled_drawing_sheet.dart';
import 'package:insideteam/features/documentation/widgets/drawing_viewer_sheet.dart';
import 'package:insideteam/features/materials/models/procurement_order.dart';
import 'package:insideteam/features/materials/screens/material_procurement_screen.dart';
import 'package:insideteam/features/materials/widgets/order_detail_sheet.dart';
import 'package:insideteam/features/safety/models/safety_flowchart_model.dart';
import 'package:insideteam/features/safety/screens/safety_training_screen.dart';
import 'package:insideteam/features/safety/widgets/safety_incident_detail_sheet.dart';
import 'package:insideteam/features/sop/models/sop_checklist.dart';
import 'package:insideteam/features/sop/screens/sop_checklist_screen.dart';
import 'package:insideteam/features/sop/widgets/sop_detail_sheet.dart';
import 'package:insideteam/features/subcontractors/models/subcontractor_record.dart';
import 'package:insideteam/features/subcontractors/screens/subcontractor_summary_screen.dart';
import 'package:insideteam/features/subcontractors/widgets/subcontractor_detail_sheet.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget child, {Size size = const Size(390, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // Unique key: each call starts from fresh widget state.
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      // The test font is about twice as wide as Roboto; scale it to match.
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
        child: app!,
      ),
      home: child,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> showSheet(WidgetTester tester, Widget sheet, {Size size = const Size(390, 2400)}) =>
      show(tester, Scaffold(body: sheet), size: size);

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  /// Staff see a locked notice and nothing happens; Admin can perform it.
  Future<void> expectAdminOnly(
    WidgetTester tester, {
    required Widget Function(bool isAdmin, VoidCallback onUpdate) sheet,
    required String button,
    String? notice,
    Size size = const Size(390, 2400),
  }) async {
    var updates = 0;
    await showSheet(tester, sheet(false, () => updates++), size: size);
    expect(find.text(button), findsNothing, reason: 'staff must not see "$button"');
    await tapText(tester, '${notice ?? button} (Admin Only)');
    expect(updates, 0);

    await showSheet(tester, sheet(true, () => updates++), size: size);
    await tapText(tester, button);
    expect(updates, 1, reason: 'admin must be able to use "$button"');
  }

  group('Safety', () {
    final record = SafetyIncidentRecord.sampleRecords.first;
    Widget Function(bool, VoidCallback) sheet(SafetyFlowStage stage) =>
        (isAdmin, onUpdate) => SafetyIncidentDetailSheet(
              record: record.copyWith(stage: stage),
              onUpdateRecord: (_) => onUpdate(),
              isAdmin: isAdmin,
            );

    testWidgets('red card and audit pass are admin-only on phones', (tester) async {
      await expectAdminOnly(tester, sheet: sheet(SafetyFlowStage.ncrIssued), button: 'Issue RED CARD (3rd Violation)');
      await expectAdminOnly(tester, sheet: sheet(SafetyFlowStage.monitoringActivities), button: 'Mark Safe & Compliance Audited');
      await expectAdminOnly(tester, sheet: sheet(SafetyFlowStage.correctiveActionVerified), button: 'Complete Safety Audit Record');
    });

    testWidgets('red card and audit pass are admin-only on wide screens', (tester) async {
      const wide = Size(1000, 2400);
      await expectAdminOnly(tester, sheet: sheet(SafetyFlowStage.ncrIssued), button: 'Issue Red Card', size: wide);
      await expectAdminOnly(tester, sheet: sheet(SafetyFlowStage.monitoringActivities), button: 'Audit & Pass', size: wide);
    });

    testWidgets('staff can still issue an NCR', (tester) async {
      var updates = 0;
      await showSheet(tester, sheet(SafetyFlowStage.monitoringActivities)(false, () => updates++));
      await tapText(tester, 'Issue Non-Conformance Report (NCR)');
      expect(updates, 1);
    });
  });

  testWidgets('Subcontractor memos and red cards are admin-only', (tester) async {
    Widget sheet(bool isAdmin, VoidCallback onUpdate) => SubcontractorDetailSheet(
          record: SubcontractorRecord.sampleSubcontractors.first,
          onUpdateRecord: (_) => onUpdate(),
          isAdmin: isAdmin,
        );
    await expectAdminOnly(tester,
        sheet: sheet, button: 'Escalate Milestone Memo (4M -> 2M -> 1M RED)', notice: 'Escalate Milestone Memo');
    await expectAdminOnly(tester, sheet: sheet, button: 'Issue Safety Memo & Red Card');
    await expectAdminOnly(tester, sheet: sheet, button: 'Log Non-Compliance Memo');
  });

  testWidgets('Payment step is admin-only', (tester) async {
    await expectAdminOnly(
      tester,
      sheet: (isAdmin, onUpdate) => OrderDetailSheet(
        order: ProcurementOrder.initialSampleOrders.first.copyWith(stage: ProcurementWorkflowStage.poApproved),
        onUpdateOrder: (_) => onUpdate(),
        isAdmin: isAdmin,
      ),
      button: 'Supplier Contacted & Obtain Proposed Date',
    );
  });

  testWidgets('Construction authorization is admin-only', (tester) async {
    await expectAdminOnly(
      tester,
      sheet: (isAdmin, onUpdate) => ControlledDrawingSheet(
        drawing: ControlledDrawing.sampleDrawings.first.copyWith(stage: DocControlStage.downloadedOffline),
        onUpdateDrawing: (_) => onUpdate(),
        isAdmin: isAdmin,
      ),
      button: 'Site Team Uses Latest Approved Drawing for Construction',
    );
  });

  testWidgets('Final engineering approval is admin-only', (tester) async {
    await expectAdminOnly(
      tester,
      sheet: (isAdmin, onUpdate) => DrawingViewerSheet(
        job: DrawingVerificationJob.sampleJobs.first.copyWith(stage: StubWorkflowStage.submittedForApproval),
        onUpdateJob: (_) => onUpdate(),
        isAdmin: isAdmin,
      ),
      button: 'Authorize Final Engineering Approval',
    );
  });

  group('SOP', () {
    const signOff = 'Sign Off & Authorize SOP Approval';
    SopChecklist sample(String id) => SopChecklist.sampleChecklists.firstWhere((c) => c.id == id);

    testWidgets('staff passing every item does not verify the checklist', (tester) async {
      // This sample names an engineer already and has one failed item (index 1).
      SopChecklist? latest;
      await showSheet(tester, SopDetailSheet(
        checklist: sample('SOP-2026-002'),
        onUpdateChecklist: (c) => latest = c,
        isAdmin: false,
      ));
      await tester.ensureVisible(find.text('Pass').at(1));
      await tester.tap(find.text('Pass').at(1));
      await tester.pumpAndSettle();
      expect(latest!.status, SopStatus.pendingVerification);
      expect(find.text(signOff), findsNothing);
      expect(find.text('$signOff (Admin Only)'), findsOneWidget);
    });

    testWidgets('staff cannot change a signed checklist', (tester) async {
      var updates = 0;
      await showSheet(tester, SopDetailSheet(
        checklist: sample('SOP-2026-001'),
        onUpdateChecklist: (_) => updates++,
        isAdmin: false,
      ));
      expect(find.textContaining('Locked: only Admin'), findsOneWidget);
      await tapText(tester, 'Fail');
      expect(updates, 0);
    });

    testWidgets('admin sign-off records the signed-in user', (tester) async {
      final login = AuthService().signIn(identifier: 'ADM9042A', password: 'password123');
      await tester.pump(const Duration(seconds: 1));
      final admin = (await login).user!;
      addTearDown(AuthService().signOut);

      final base = sample('SOP-2026-003');
      SopChecklist? latest;
      await showSheet(tester, SopDetailSheet(
        checklist: base.copyWith(items: [for (final i in base.items) i.copyWith(status: CheckItemStatus.pass)]),
        onUpdateChecklist: (c) => latest = c,
        isAdmin: true,
      ));
      await tapText(tester, signOff);
      expect(latest!.status, SopStatus.verifiedAndPassed);
      expect(latest!.verifyingEngineerName, '${admin.fullName} (${admin.employeeId})');
    });
  });

  group('Screens pass the role to their sheets', () {
    for (final role in ['Staff', 'Admin']) {
      testWidgets(role, (tester) async {
        final isAdmin = role == 'Admin';
        Future<T> open<T extends Widget>(Widget screen, String card) async {
          await show(tester, screen, size: const Size(1000, 2400));
          await tester.ensureVisible(find.textContaining(card).first);
          await tester.tap(find.textContaining(card).first);
          await tester.pumpAndSettle();
          return tester.widget<T>(find.byType(T));
        }

        expect((await open<SafetyIncidentDetailSheet>(SafetyTrainingScreen(roleName: role), SafetyIncidentRecord.sampleRecords.first.id)).isAdmin, isAdmin);
        expect((await open<SubcontractorDetailSheet>(SubcontractorSummaryScreen(roleName: role), SubcontractorRecord.sampleSubcontractors.first.companyName)).isAdmin, isAdmin);
        expect((await open<OrderDetailSheet>(MaterialProcurementScreen(roleName: role), ProcurementOrder.initialSampleOrders.first.poNumber)).isAdmin, isAdmin);
        expect((await open<ControlledDrawingSheet>(DocumentationControlScreen(roleName: role), ControlledDrawing.sampleDrawings.first.drawingNumber)).isAdmin, isAdmin);
        expect((await open<DrawingViewerSheet>(SopChecklistScreen(roleName: role), DrawingVerificationJob.sampleJobs.first.id)).isAdmin, isAdmin);

        // General checklists are on the second tab.
        await show(tester, SopChecklistScreen(roleName: role), size: const Size(1000, 2400));
        await tester.tap(find.text('Daily Site Quality Checklists'));
        await tester.pumpAndSettle();
        await tapText(tester, SopChecklist.sampleChecklists.first.title);
        expect(tester.widget<SopDetailSheet>(find.byType(SopDetailSheet)).isAdmin, isAdmin);
      });
    }
  });
}
