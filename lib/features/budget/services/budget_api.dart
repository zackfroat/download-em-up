import 'dart:math';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/supabase_config.dart';
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;
import '../models/budget.dart';

/// Calls the database functions in supabase/migrations/0005_budget_claims.sql.
/// They check access and enforce the claim workflow.
class BudgetApi {
  static const receiptTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'pdf': 'application/pdf',
  };
  static const maxReceiptBytes = 10 * 1024 * 1024;

  static String extensionOf(String fileName) => fileName.split('.').last.toLowerCase();

  /// These three are replaced in tests.
  static Future<dynamic> Function(String function, DbRow params) rpc = _supabaseRpc;
  static Future<void> Function(String path, Uint8List bytes) upload = _upload;
  static Future<Uint8List> Function(String path) download =
      (path) => guardSupabase(() => Supabase.instance.client.storage.from('receipts').download(path));

  static Future<dynamic> _supabaseRpc(String function, DbRow params) {
    if (!SupabaseConfig.isConfigured) {
      throw const ProjectException('Budget Monitoring needs the Supabase version of the app.');
    }
    return guardSupabase(() => Supabase.instance.client.rpc<dynamic>(function, params: params));
  }

  static Future<void> _upload(String path, Uint8List bytes) => guardSupabase(
        () => Supabase.instance.client.storage.from('receipts').uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: receiptTypes[extensionOf(path)]),
            ),
      );

  static Future<List<ClaimCategory>> categories() async =>
      [for (final c in await rpc('budget_categories', {}) as List) ClaimCategory.fromMap(c as DbRow)];

  static Future<BudgetYear> year(int year) async =>
      BudgetYear.fromMap(year, await rpc('budget_year', {'p_year': year}) as DbRow);

  static Future<List<Claim>> claims(int year) => _claims(year, false);

  /// Every claim Finance still has to finish, oldest first.
  static Future<List<Claim>> waiting() => _claims(null, true);

  static Future<List<Claim>> _claims(int? year, bool waiting) async =>
      [for (final c in await rpc('budget_claims', {'p_year': year, 'p_waiting': waiting}) as List) Claim(c as DbRow)];

  /// Uploads [receipt] when there is a new one, then saves the claim.
  static Future<void> saveClaim(DbRow values, {required String userId, ({String name, Uint8List bytes})? receipt}) async {
    final claim = {...values};
    if (receipt != null) {
      final random = Random.secure();
      final name = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
      final path = '${values['project_id']}/$userId/$name.${extensionOf(receipt.name)}';
      await upload(path, receipt.bytes);
      claim['receipt_path'] = path;
      claim['receipt_name'] = receipt.name;
    }
    await rpc('budget_save_claim', {'p': claim});
  }

  static Future<List<DbRow>> history(String claimId) async =>
      (await rpc('budget_claim_history', {'p_claim': claimId}) as List).cast<DbRow>();
}
