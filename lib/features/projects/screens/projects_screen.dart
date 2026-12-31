import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../../core/widgets/app_footer.dart';
import '../../auth/services/auth_service.dart';
import '../models/project.dart';
import '../services/project_service.dart';
import '../widgets/project_form_dialog.dart';
import '../widgets/project_status_badge.dart';
import '../widgets/project_team_sheet.dart';
import '../../../core/widgets/module_app_bar.dart';

/// Lists the user's projects. Everyone can switch project; admins can also
/// create and edit projects and assign staff.
class ProjectsScreen extends StatelessWidget {
  final bool isAdmin;

  const ProjectsScreen({super.key, required this.isAdmin});

  void _openForm(BuildContext context, [Project? project]) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProjectFormDialog(project: project),
    );
  }

  void _openTeam(BuildContext context, Project project) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProjectTeamSheet(project: project),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = ProjectService();
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: ModuleAppBar(
        title: 'Projects',
        subtitle: 'Pick your project',
        actions: [
          if (isAdmin)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton.icon(
                onPressed: () => _openForm(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New Project'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: AppFooter(roleName: AuthService().currentUser?.role.displayName ?? (isAdmin ? 'Admin' : 'Staff')),
      body: ListenableBuilder(
        listenable: service,
        builder: (context, _) {
          final projects = service.projects;
          return RefreshIndicator(
            onRefresh: service.load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                if (service.error != null)
                  _Message(service.error!, action: TextButton(onPressed: service.load, child: const Text('Try Again')))
                else if (projects.isEmpty && service.isLoading)
                  const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()))
                else if (projects.isEmpty)
                  _Message(isAdmin
                      ? 'No projects yet. Use New Project to create the first one.'
                      : 'You are not assigned to a project yet. Ask an admin to add you.'),
                for (final project in projects)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: _ProjectTile(
                        project: project,
                        isSelected: project.id == service.selected?.id,
                        onSelect: () {
                          service.select(project);
                          Navigator.pop(context);
                        },
                        onEdit: isAdmin ? () => _openForm(context, project) : null,
                        onTeam: isAdmin ? () => _openTeam(context, project) : null,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final Widget? action;

  const _Message(this.text, {this.action});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: AppColors.textMuted)),
          ?action,
        ],
      ),
    );
  }
}

class _ProjectTile extends StatelessWidget {
  final Project project;
  final bool isSelected;
  final VoidCallback onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onTeam;

  const _ProjectTile({
    required this.project,
    required this.isSelected,
    required this.onSelect,
    this.onEdit,
    this.onTeam,
  });

  @override
  Widget build(BuildContext context) {
    final details = [
      if (project.client != null) project.client!,
      if (project.location != null) project.location!,
      if (project.startDate != null || project.endDate != null) '${_date(project.startDate)} to ${_date(project.endDate)}',
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: isSelected ? AppColors.brand : AppColors.borderLight, width: isSelected ? 1.6 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(project.code, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                    ProjectStatusBadge(status: project.status),
                    if (isSelected)
                      const Text(
                        'Current',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.brand),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  project.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.darkText),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(details.join('  •  '), style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                ],
                if (onEdit != null || onTeam != null)
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: onEdit,
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit'),
                      ),
                      TextButton.icon(
                        onPressed: onTeam,
                        icon: const Icon(Icons.group_outlined, size: 16),
                        label: const Text('Team'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _date(DateTime? d) => d == null ? 'not set' : '${d.day}/${d.month}/${d.year}';
}
