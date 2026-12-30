/// A drawing sent in a project. Once an admin approves it, it has an access
/// code that staff use to download it.
class ProjectDrawing {
  static const allowedExtensions = ['pdf', 'dwg', 'dxf', 'png', 'jpg', 'jpeg'];
  static const maxBytes = 50 * 1024 * 1024;

  final String id;
  final String projectId;
  final String fileName;
  final String filePath;
  final DateTime submittedAt;
  final DateTime? approvedAt;

  /// Filled in for admins only.
  final String? submittedByName;
  final String? accessCode;

  const ProjectDrawing({
    required this.id,
    required this.projectId,
    required this.fileName,
    required this.filePath,
    required this.submittedAt,
    this.approvedAt,
    this.submittedByName,
    this.accessCode,
  });

  bool get isApproved => approvedAt != null;

  static String extensionOf(String fileName) =>
      fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';

  factory ProjectDrawing.fromMap(Map<String, dynamic> map) => ProjectDrawing(
        id: map['id'] as String,
        projectId: map['project_id'] as String,
        fileName: map['file_name'] as String,
        filePath: map['file_path'] as String,
        submittedAt: DateTime.parse(map['submitted_at'] as String).toLocal(),
        approvedAt: map['approved_at'] == null ? null : DateTime.parse(map['approved_at'] as String).toLocal(),
        submittedByName: (map['sender'] as Map?)?['full_name'] as String?,
        accessCode: (map['drawing_access_codes'] as Map?)?['code'] as String?,
      );
}
