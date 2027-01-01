import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/models/user_profile.dart';
import '../../auth/models/user_role.dart';
import '../../auth/services/auth_service.dart';
import '../models/project.dart';

/// A problem that can be shown to the user as is.
class ProjectException implements Exception {
  final String message;
  const ProjectException(this.message);

  @override
  String toString() => message;
}

/// Where projects and staff assignments are stored.
abstract class ProjectRepository {
  /// Projects the signed-in user may see.
  Future<List<Project>> fetchProjects();

  /// Creates the project when it is new, otherwise updates it.
  Future<Project> save(Project project);

  Future<List<UserProfile>> fetchStaff();
  Future<Set<String>> fetchMemberIds(String projectId);
  Future<void> setMember(String projectId, String userId, {required bool assigned});
}

/// Access is enforced by the database: see supabase/migrations/0001_projects.sql.
class SupabaseProjectRepository implements ProjectRepository {
  SupabaseClient get _client => Supabase.instance.client;

  @override
  Future<List<Project>> fetchProjects() => guardSupabase(() async {
        final rows = await _client.from('projects').select().order('name');
        return rows.map(Project.fromMap).toList();
      });

  @override
  Future<Project> save(Project project) => guardSupabase(() async {
        final table = _client.from('projects');
        final row = project.isNew
            ? await table.insert(project.toMap()).select().single()
            : await table.update(project.toMap()).eq('id', project.id).select().single();
        return Project.fromMap(row);
      });

  @override
  Future<List<UserProfile>> fetchStaff() => guardSupabase(() async {
        final rows = await _client.from('user_profiles').select().inFilter('role', ['staff', 'supervisor']).order('full_name');
        return rows.map((row) => UserProfile.fromMap(row)).toList();
      });

  @override
  Future<Set<String>> fetchMemberIds(String projectId) => guardSupabase(() async {
        final rows = await _client.from('project_members').select('user_id').eq('project_id', projectId);
        return {for (final row in rows) row['user_id'] as String};
      });

  @override
  Future<void> setMember(String projectId, String userId, {required bool assigned}) => guardSupabase(() async {
        final table = _client.from('project_members');
        final key = {'project_id': projectId, 'user_id': userId};
        if (assigned) {
          await table.insert(key);
        } else {
          await table.delete().match(key);
        }
      });
}

/// Turns Supabase errors into a [ProjectException] the user can read.
Future<T> guardSupabase<T>(
  Future<T> Function() action, {
  String duplicateMessage = 'That project code or assignment already exists.',
}) async {
  try {
    return await action();
  } on PostgrestException catch (e) {
    throw ProjectException(switch (e.code) {
      '23505' => duplicateMessage,
      '42501' || 'PGRST116' => 'Your account is not allowed to do this.',
      '23514' => 'One of the values is not allowed. Check the form and try again.',
      'PGRST202' || 'PGRST205' => 'The database has not been set up for this yet.',
      'P0001' => e.message,
      _ => 'The database rejected the request: ${e.message}',
    });
  } on StorageException catch (e) {
    throw ProjectException('The file could not be transferred: ${e.message}');
  } catch (_) {
    throw const ProjectException('Could not reach the server. Check your connection and try again.');
  }
}

/// Used in Development Mock Mode. Nothing is kept after a reload.
class MockProjectRepository implements ProjectRepository {
  static const _staff = UserProfile(
    id: 'mock-uuid-staff-001',
    email: 'staff@insideteam.com',
    fullName: 'Za Atizi Zainuddin',
    employeeId: 'D1CDIM2625C',
    role: UserRole.staff,
    department: 'Safety & Compliance Division',
  );

  final List<Project> _projects = [
    const Project(
      id: 'mock-project-1',
      code: 'DEMO-01',
      name: 'Demo Tower Line',
      client: 'Sample Client',
      location: 'North Sector',
      status: ProjectStatus.active,
    ),
  ];
  final Map<String, Set<String>> _members = {
    'mock-project-1': {_staff.id},
  };
  int _nextId = 2;

  UserProfile? get _user => AuthService().currentUser;

  void _requireAdmin() {
    if (_user?.role.isAdmin != true) {
      throw const ProjectException('Your account is not allowed to do this.');
    }
  }

  @override
  Future<List<Project>> fetchProjects() async {
    final user = _user;
    if (user == null) return [];
    return [
      for (final p in _projects)
        if (user.role.isAdmin || (_members[p.id]?.contains(user.id) ?? false)) p,
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Future<Project> save(Project project) async {
    _requireAdmin();
    final code = project.code.toLowerCase();
    if (_projects.any((p) => p.id != project.id && p.code.toLowerCase() == code)) {
      throw const ProjectException('That project code or assignment already exists.');
    }
    if (project.isNew) {
      final saved = project.withId('mock-project-${_nextId++}');
      _projects.add(saved);
      return saved;
    }
    _projects[_projects.indexWhere((p) => p.id == project.id)] = project;
    return project;
  }

  @override
  Future<List<UserProfile>> fetchStaff() async {
    _requireAdmin();
    return const [_staff];
  }

  @override
  Future<Set<String>> fetchMemberIds(String projectId) async {
    _requireAdmin();
    return {...?_members[projectId]};
  }

  @override
  Future<void> setMember(String projectId, String userId, {required bool assigned}) async {
    _requireAdmin();
    final members = _members.putIfAbsent(projectId, () => {});
    assigned ? members.add(userId) : members.remove(userId);
  }
}
