import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../auth/models/user_profile.dart';
import '../models/project.dart';
import '../services/project_repository.dart';
import '../services/project_service.dart';

/// Admin sheet to choose which staff can see a project.
class ProjectTeamSheet extends StatefulWidget {
  final Project project;

  const ProjectTeamSheet({super.key, required this.project});

  @override
  State<ProjectTeamSheet> createState() => _ProjectTeamSheetState();
}

class _ProjectTeamSheetState extends State<ProjectTeamSheet> {
  final _repository = ProjectService().repository;
  List<UserProfile>? _staff;
  Set<String> _members = {};
  final Set<String> _saving = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final staff = await _repository.fetchStaff();
      final members = await _repository.fetchMemberIds(widget.project.id);
      if (!mounted) return;
      setState(() {
        _staff = staff;
        _members = members;
        _error = null;
      });
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _toggle(UserProfile user, bool assigned) async {
    setState(() {
      _saving.add(user.id);
      _error = null;
    });
    try {
      await _repository.setMember(widget.project.id, user.id, assigned: assigned);
      if (!mounted) return;
      setState(() => assigned ? _members.add(user.id) : _members.remove(user.id));
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving.remove(user.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = _staff;
    return Material(
      color: Colors.white,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Project Team',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.darkText),
                        ),
                        Text(
                          '${widget.project.name}. Ticked staff can see this project; admins see every project.',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Text(_error!, style: const TextStyle(color: AppColors.errorRed, fontWeight: FontWeight.w600)),
              ),
            const Divider(height: 1, color: AppColors.borderLight),
            Expanded(
              child: staff == null
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : TextButton(onPressed: _load, child: const Text('Try Again')),
                    )
                  : staff.isEmpty
                      ? const Center(child: Text('There are no staff accounts yet.'))
                      : ListView(
                          children: [
                            for (final user in staff)
                              CheckboxListTile(
                                value: _members.contains(user.id),
                                onChanged: _saving.contains(user.id) ? null : (v) => _toggle(user, v!),
                                title: Text(user.fullName),
                                subtitle: Text(user.role.isStaff ? user.email : '${user.role.displayName} · ${user.email}'),
                              ),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
