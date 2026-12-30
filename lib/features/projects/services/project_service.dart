import 'package:flutter/foundation.dart';
import '../../../config/supabase_config.dart';
import '../models/project.dart';
import 'project_repository.dart';

/// The signed-in user's projects and the one they are working in.
class ProjectService extends ChangeNotifier {
  static final ProjectService _instance = ProjectService._internal();
  factory ProjectService() => _instance;
  ProjectService._internal();

  ProjectRepository repository =
      SupabaseConfig.isConfigured ? SupabaseProjectRepository() : MockProjectRepository();

  List<Project> _projects = [];
  String? _selectedId;
  bool _isLoading = false;
  String? _error;
  int _session = 0;

  List<Project> get projects => List.unmodifiable(_projects);
  bool get isLoading => _isLoading;
  String? get error => _error;

  Project? get selected {
    for (final p in _projects) {
      if (p.id == _selectedId) return p;
    }
    return _projects.isEmpty ? null : _projects.first;
  }

  Future<void> load() async {
    final session = _session;
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final loaded = await repository.fetchProjects();
      if (session != _session) return;
      _projects = loaded;
    } on ProjectException catch (e) {
      if (session != _session) return;
      _error = e.message;
    }
    _isLoading = false;
    notifyListeners();
  }

  void select(Project project) {
    _selectedId = project.id;
    notifyListeners();
  }

  /// Throws [ProjectException] when the project cannot be saved.
  Future<Project> save(Project project) async {
    final session = _session;
    final saved = await repository.save(project);
    if (session != _session) return saved;
    _projects = [
      for (final p in _projects)
        if (p.id != saved.id) p,
      saved,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (project.isNew) _selectedId = saved.id;
    notifyListeners();
    return saved;
  }

  /// Forgets everything on sign-out, including requests still in flight, so the
  /// next user never sees the previous user's projects.
  void clear() {
    _session++;
    _projects = [];
    _selectedId = null;
    _isLoading = false;
    _error = null;
    notifyListeners();
  }
}
