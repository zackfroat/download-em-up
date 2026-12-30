import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../models/project.dart';
import '../services/project_repository.dart';
import '../services/project_service.dart';

/// Admin form to create a project, or edit [project] when given.
class ProjectFormDialog extends StatefulWidget {
  final Project? project;

  const ProjectFormDialog({super.key, this.project});

  @override
  State<ProjectFormDialog> createState() => _ProjectFormDialogState();
}

class _ProjectFormDialogState extends State<ProjectFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.project?.code);
  late final _name = TextEditingController(text: widget.project?.name);
  late final _client = TextEditingController(text: widget.project?.client);
  late final _location = TextEditingController(text: widget.project?.location);
  late DateTime? _start = widget.project?.startDate;
  late DateTime? _end = widget.project?.endDate;
  late ProjectStatus _status = widget.project?.status ?? ProjectStatus.planning;
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _client.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    if (_start != null && _end != null && _end!.isBefore(_start!)) {
      setState(() => _error = 'The end date must be on or after the start date.');
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });

    String? optional(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    try {
      await ProjectService().save(Project(
        id: widget.project?.id ?? '',
        code: _code.text.trim(),
        name: _name.text.trim(),
        client: optional(_client),
        location: optional(_location),
        startDate: _start,
        endDate: _end,
        status: _status,
      ));
      if (mounted) Navigator.pop(context);
    } on ProjectException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.project == null;
    final isMobile = MediaQuery.of(context).size.width < 600;
    const gap = SizedBox(height: 14);

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 20, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isNew ? 'New Project' : 'Edit Project',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.darkText),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                gap,
                TextFormField(
                  controller: _code,
                  maxLength: 30,
                  decoration: const InputDecoration(labelText: 'Project Code', hintText: 'e.g. TWR-2026-01', counterText: ''),
                  validator: (v) => v!.trim().isEmpty ? 'Project code required' : null,
                ),
                gap,
                TextFormField(
                  controller: _name,
                  maxLength: 150,
                  decoration: const InputDecoration(labelText: 'Project Name', counterText: ''),
                  validator: (v) => v!.trim().isEmpty ? 'Project name required' : null,
                ),
                gap,
                TextFormField(
                  controller: _client,
                  decoration: const InputDecoration(labelText: 'Client (optional)'),
                ),
                gap,
                TextFormField(
                  controller: _location,
                  decoration: const InputDecoration(labelText: 'Location (optional)'),
                ),
                gap,
                _DateField(label: 'Start Date (optional)', value: _start, onChanged: (d) => setState(() => _start = d)),
                gap,
                _DateField(label: 'End Date (optional)', value: _end, onChanged: (d) => setState(() => _end = d)),
                gap,
                DropdownButtonFormField<ProjectStatus>(
                  initialValue: _status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: [
                    for (final s in ProjectStatus.values) DropdownMenuItem(value: s, child: Text(s.label)),
                  ],
                  onChanged: (s) => setState(() => _status = s!),
                ),
                if (_error != null) ...[
                  gap,
                  Text(
                    _error!,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.errorRed),
                  ),
                ],
                const SizedBox(height: 22),
                ElevatedButton(
                  onPressed: _isSaving ? null : _submit,
                  child: Text(_isSaving
                      ? 'Saving...'
                      : isNew
                          ? 'Create Project'
                          : 'Save Changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  const _DateField({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final date = value;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date ?? DateTime.now(),
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        isEmpty: date == null,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: date == null
              ? const Icon(Icons.calendar_today_rounded, size: 18)
              : IconButton(
                  tooltip: 'Clear date',
                  icon: const Icon(Icons.clear_rounded, size: 18),
                  onPressed: () => onChanged(null),
                ),
        ),
        child: date == null ? null : Text('${date.day}/${date.month}/${date.year}'),
      ),
    );
  }
}
