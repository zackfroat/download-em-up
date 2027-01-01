import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../screens/projects_screen.dart';
import '../services/project_service.dart';
import 'project_status_badge.dart';

/// Dashboard card showing the current project; opens the project list.
class CurrentProjectCard extends StatefulWidget {
  final bool isAdmin;

  const CurrentProjectCard({super.key, required this.isAdmin});

  @override
  State<CurrentProjectCard> createState() => _CurrentProjectCardState();
}

class _CurrentProjectCardState extends State<CurrentProjectCard> {
  final _service = ProjectService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _service.load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _service,
      builder: (context, _) {
        final project = _service.selected;
        final String title;
        if (project != null) {
          title = project.name;
        } else if (_service.isLoading) {
          title = 'Loading projects...';
        } else if (_service.error != null) {
          title = _service.error!;
        } else {
          title = widget.isAdmin ? 'No projects yet. Create the first one.' : 'You are not assigned to a project yet.';
        }

        return Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.borderLight),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ProjectsScreen(isAdmin: widget.isAdmin)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                children: [
                  const Icon(Icons.location_city_rounded, color: AppColors.brand, size: 24),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              project == null ? 'Current project' : 'Current project: ${project.code}',
                              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                            ),
                            if (project != null) ProjectStatusBadge(status: project.status),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.darkText,
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Safety, subcontractors and Job Drawings (in SOP) belong to this project. Budget Monitoring and Communication & Coordination cover all your projects. Other records are sample data.',
                          style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
