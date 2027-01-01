import 'dart:math';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/supabase_config.dart';
import '../../budget/services/budget_api.dart';
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;
import '../models/stub_record.dart';

/// Calls the database functions in supabase/migrations/0007_stub_verification.sql.
/// They check access and enforce the order of the steps.
class StubApi {
  static const bucket = 'stub-records';

  /// Photos and PDFs, the same as receipts.
  static const fileTypes = BudgetApi.receiptTypes;
  static const maxFileBytes = BudgetApi.maxReceiptBytes;

  /// These five are replaced in tests.
  static Future<XFile?> Function() pick = () => openFile(acceptedTypeGroups: [
        XTypeGroup(label: 'Photo or PDF', extensions: fileTypes.keys.toList(), mimeTypes: fileTypes.values.toSet().toList()),
      ]);
  static Future<dynamic> Function(String function, DbRow params) rpc = _supabaseRpc;
  static Future<void> Function(String path, Uint8List bytes) upload = (path, bytes) => guardSupabase(
        () => Supabase.instance.client.storage.from(bucket).uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: fileTypes[BudgetApi.extensionOf(path)]),
            ),
      );
  static Future<Uint8List> Function(String path) download =
      (path) => guardSupabase(() => Supabase.instance.client.storage.from(bucket).download(path));
  static Future<void> Function(List<String> paths) remove =
      (paths) => guardSupabase(() => Supabase.instance.client.storage.from(bucket).remove(paths));

  static Future<dynamic> _supabaseRpc(String function, DbRow params) {
    if (!SupabaseConfig.isConfigured) {
      throw const ProjectException('Stub verification needs the Supabase version of the app.');
    }
    return guardSupabase(() => Supabase.instance.client.rpc<dynamic>(function, params: params));
  }

  /// The project's drawings, plumbness limit and stub records.
  static Future<DbRow> overview(String projectId) async => await rpc('stub_overview', {'p_project': projectId}) as DbRow;

  static Future<StubRecord> detail(String id) async => StubRecord(await rpc('stub_detail', {'p_record': id}) as DbRow);

  /// Lets the user choose a file and adds it to the record. False when they cancel.
  static Future<bool> addFile(String recordId, {required String userId}) async {
    final file = await pick();
    if (file == null) return false;
    final type = BudgetApi.extensionOf(file.name);
    if (!fileTypes.containsKey(type)) throw const ProjectException('Choose a JPG, PNG, WEBP or PDF file.');
    if (file.name.length > 200) throw const ProjectException('The file name is longer than 200 characters. Rename it first.');
    if (await file.length() > maxFileBytes) throw const ProjectException('The file is larger than 10 MB.');

    final random = Random.secure();
    final name = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
    final path = '$recordId/$userId/$name.$type';
    await upload(path, await file.readAsBytes());
    try {
      await rpc('stub_add_file', {'p_record': recordId, 'p_path': path, 'p_name': file.name});
    } on ProjectException {
      await _tidyUp(path);
      rethrow;
    }
    return true;
  }

  static Future<void> deleteFile(String recordId, String fileId) async {
    final path = await rpc('stub_delete_file', {'p_record': recordId, 'p_file': fileId}) as String?;
    if (path != null) await _tidyUp(path);
  }

  /// The record is already right, so a file that cannot be removed now is only
  /// left over in storage.
  static Future<void> _tidyUp(String path) async {
    try {
      await remove([path]);
    } on ProjectException catch (_) {}
  }
}
