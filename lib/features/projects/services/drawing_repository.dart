import 'dart:math';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/supabase_config.dart';
import '../../auth/services/auth_service.dart';
import '../models/project_drawing.dart';
import 'project_repository.dart';

/// Where drawings sent in a project are stored.
abstract class DrawingRepository {
  static DrawingRepository instance =
      SupabaseConfig.isConfigured ? SupabaseDrawingRepository() : MockDrawingRepository();

  /// Every drawing for admins; only their own for staff. Newest first.
  Future<List<ProjectDrawing>> fetchDrawings(String projectId);

  Future<void> send(String projectId, String fileName, Uint8List bytes);

  /// Admin only.
  Future<void> approve(ProjectDrawing drawing, String accessCode);

  /// The approved drawing with this code, or null when there is none.
  Future<ProjectDrawing?> findByCode(String projectId, String accessCode);

  Future<Uint8List> download(ProjectDrawing drawing);
}

/// Access is enforced by the database: see supabase/migrations/0002_job_drawings.sql.
class SupabaseDrawingRepository implements DrawingRepository {
  static const _duplicateCode = 'That access code is already used in this project.';

  SupabaseClient get _client => Supabase.instance.client;
  StorageFileApi get _files => _client.storage.from('drawings');

  @override
  Future<List<ProjectDrawing>> fetchDrawings(String projectId) => guardSupabase(() async {
        final rows = await _client
            .from('project_drawings')
            .select('*, sender:user_profiles!submitted_by(full_name), drawing_access_codes(code)')
            .eq('project_id', projectId)
            .order('submitted_at', ascending: false);
        return rows.map(ProjectDrawing.fromMap).toList();
      });

  @override
  Future<void> send(String projectId, String fileName, Uint8List bytes) => guardSupabase(() async {
        final random = Random.secure();
        final name = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
        final path = '$projectId/${_client.auth.currentUser!.id}/$name.${ProjectDrawing.extensionOf(fileName)}';
        await _files.uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(contentType: 'application/octet-stream'),
        );
        await _client.from('project_drawings').insert({
          'project_id': projectId,
          'file_name': fileName,
          'file_path': path,
        });
      });

  @override
  Future<void> approve(ProjectDrawing drawing, String accessCode) => guardSupabase(
        () => _client.rpc<void>('approve_drawing', params: {'p_drawing': drawing.id, 'p_code': accessCode}),
        duplicateMessage: _duplicateCode,
      );

  @override
  Future<ProjectDrawing?> findByCode(String projectId, String accessCode) => guardSupabase(() async {
        final rows = await _client.rpc<List<dynamic>>(
          'find_drawing_by_code',
          params: {'p_project': projectId, 'p_code': accessCode},
        );
        return rows.isEmpty ? null : ProjectDrawing.fromMap(rows.first as Map<String, dynamic>);
      });

  @override
  Future<Uint8List> download(ProjectDrawing drawing) => guardSupabase(() => _files.download(drawing.filePath));
}

/// Used in Development Mock Mode. Nothing is kept after a reload.
class MockDrawingRepository implements DrawingRepository {
  final List<ProjectDrawing> _drawings = [];
  final Map<String, Uint8List> _bytes = {};
  final Map<String, String> _senders = {};

  @override
  Future<List<ProjectDrawing>> fetchDrawings(String projectId) async {
    final user = AuthService().currentUser;
    return [
      for (final d in _drawings.reversed)
        if (d.projectId == projectId && user != null && (user.role.isAdmin || _senders[d.id] == user.id))
          user.role.isAdmin ? d : _withoutCode(d),
    ];
  }

  @override
  Future<void> send(String projectId, String fileName, Uint8List bytes) async {
    final user = AuthService().currentUser!;
    final id = 'mock-drawing-${_drawings.length + 1}';
    _bytes[id] = bytes;
    _senders[id] = user.id;
    _drawings.add(ProjectDrawing(
      id: id,
      projectId: projectId,
      fileName: fileName,
      filePath: id,
      submittedAt: DateTime.now(),
      submittedByName: user.fullName,
    ));
  }

  @override
  Future<void> approve(ProjectDrawing drawing, String accessCode) async {
    if (AuthService().currentUser?.role.isAdmin != true) {
      throw const ProjectException('Your account is not allowed to do this.');
    }
    if (_match(drawing.projectId, accessCode) != null) {
      throw const ProjectException(SupabaseDrawingRepository._duplicateCode);
    }
    _drawings[_drawings.indexWhere((d) => d.id == drawing.id)] = ProjectDrawing(
      id: drawing.id,
      projectId: drawing.projectId,
      fileName: drawing.fileName,
      filePath: drawing.filePath,
      submittedAt: drawing.submittedAt,
      submittedByName: drawing.submittedByName,
      approvedAt: DateTime.now(),
      accessCode: accessCode.trim(),
    );
  }

  @override
  Future<ProjectDrawing?> findByCode(String projectId, String accessCode) async {
    final match = _match(projectId, accessCode);
    return match == null ? null : _withoutCode(match);
  }

  @override
  Future<Uint8List> download(ProjectDrawing drawing) async => _bytes[drawing.id]!;

  ProjectDrawing? _match(String projectId, String code) {
    for (final d in _drawings) {
      if (d.projectId == projectId && d.accessCode?.toLowerCase() == code.trim().toLowerCase()) return d;
    }
    return null;
  }

  static ProjectDrawing _withoutCode(ProjectDrawing d) => ProjectDrawing(
        id: d.id,
        projectId: d.projectId,
        fileName: d.fileName,
        filePath: d.filePath,
        submittedAt: d.submittedAt,
        approvedAt: d.approvedAt,
      );
}
