import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../../core/constants/strings.dart';
import '../../auth/models/user_profile.dart';
import '../models/dashboard_module.dart';
import '../screens/module_placeholder_screen.dart';
import '../../materials/screens/material_procurement_screen.dart';
import '../../documentation/screens/documentation_control_screen.dart';
import '../../sop/screens/sop_checklist_screen.dart';
import '../../equipment/screens/equipment_maintenance_screen.dart';
import '../../subcontractors/screens/subcontractor_detail_screen.dart';
import '../../subcontractors/screens/subcontractor_screen.dart';
import '../../budget/screens/budget_tracking_screen.dart';
import '../../../core/widgets/app_footer.dart';
import '../../projects/widgets/current_project_card.dart';
import 'dashboard_header.dart';
import 'module_card.dart';
import '../../../core/widgets/brand_banner.dart';
import '../../../core/widgets/inside_team_logo.dart';

/// Reusable layout for both Staff and Admin dashboards conforming strictly
/// to the Original Enterprise design.
class DashboardBody extends StatelessWidget {
  final UserProfile user;
  final VoidCallback onSignOut;
  final String roleBadgeTitle;
  final String summaryGreeting;
  final String summaryTagline;

  const DashboardBody({
    super.key,
    required this.user,
    required this.onSignOut,
    required this.roleBadgeTitle,
    required this.summaryGreeting,
    required this.summaryTagline,
  });

  @override
  Widget build(BuildContext context) {
    final modules = DashboardModule.standardModules;

    return Scaffold(
      backgroundColor: AppColors.offWhite,
      body: Column(
        children: [
          // 1. Welcome header with name, ID, avatar, and role
          DashboardHeader(
            user: user,
            onSignOut: onSignOut,
          ),

          // Main scrollable content
          Expanded(
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 2. Small summary section with welcome message & construction tagline
                      _buildSummarySection(),

                      const SizedBox(height: 14),

                      CurrentProjectCard(isAdmin: user.role.isAdmin),

                      const SizedBox(height: 24),

                      // 3. Section heading: "Your Workspace"
                      _buildSectionHeading(),

                      const SizedBox(height: 16),

                      // 4. The eight module cards in responsive grid
                      _buildModuleGrid(context, modules),

                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Locked/Sticky Footer at bottom of screen
          AppFooter(roleName: roleBadgeTitle),
        ],
      ),
    );
  }

  Widget _buildSummarySection() => BrandBanner(
        leading: const InsideTeamMark(size: 48),
        title: summaryGreeting,
        text: summaryTagline,
      );

  Widget _buildSectionHeading() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.workspaceHeading,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: AppColors.darkText,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          AppStrings.workspaceSubheading,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w400,
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildModuleGrid(
    BuildContext context,
    List<DashboardModule> modules,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        int crossAxisCount = 2;
        double childAspectRatio = 0.98;

        if (constraints.maxWidth > 920) {
          crossAxisCount = 4;
          childAspectRatio = 1.45;
        } else if (constraints.maxWidth > 600) {
          crossAxisCount = 3;
          childAspectRatio = 1.3;
        } else {
          crossAxisCount = 2;
          childAspectRatio = constraints.maxWidth < 360
              ? 0.78
              : constraints.maxWidth < 420
                  ? 0.84
                  : 0.92;
        }

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: modules.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            childAspectRatio: childAspectRatio,
          ),
          itemBuilder: (context, index) {
            final module = modules[index];
            return ModuleCard(
              module: module,
              onTap: () {
                if (module.id == 1) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => SubcontractorScreen(
                        isAdmin: user.role.isAdmin,
                        initialTab: SubcontractorTab.safety,
                      ),
                    ),
                  );
                  return;
                }
                if (module.id == 2) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => SopChecklistScreen(
                        roleName: roleBadgeTitle,
                      ),
                    ),
                  );
                  return;
                }
                if (module.id == 3) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => DocumentationControlScreen(
                        roleName: roleBadgeTitle,
                      ),
                    ),
                  );
                  return;
                }
                if (module.id == 4) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => BudgetTrackingScreen(
                        roleName: roleBadgeTitle,
                      ),
                    ),
                  );
                  return;
                }
                if (module.id == 5) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => SubcontractorScreen(
                        isAdmin: user.role.isAdmin,
                      ),
                    ),
                  );
                  return;
                }
                if (module.id == 6) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => MaterialProcurementScreen(
                        roleName: roleBadgeTitle,
                      ),
                    ),
                  );
                  return;
                }
                if (module.id == 7) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => EquipmentMaintenanceScreen(
                        roleName: roleBadgeTitle,
                      ),
                    ),
                  );
                  return;
                }
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => ModulePlaceholderScreen(
                      module: module,
                      roleName: roleBadgeTitle,
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}
