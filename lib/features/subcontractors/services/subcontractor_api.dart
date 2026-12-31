import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/supabase_config.dart';
import '../../projects/services/project_repository.dart';
import '../models/subcontractor.dart';

/// Calls the database functions in supabase/migrations/0003_subcontractors.sql.
/// They check access, enforce the rules and recalculate the SPI.
class SubcontractorApi {
  /// Replaced in tests.
  static Future<dynamic> Function(String function, DbRow params) rpc = _supabaseRpc;

  static Future<dynamic> _supabaseRpc(String function, DbRow params) {
    if (!SupabaseConfig.isConfigured) {
      throw const ProjectException('Subcontractor records need the Supabase version of the app.');
    }
    return guardSupabase(
      () => Supabase.instance.client.rpc<dynamic>(function, params: params),
      duplicateMessage: 'This has already been recorded.',
    );
  }

  static Future<({List<SubcontractorContract> contracts, DbRow settings})> overview(String projectId) async {
    final data = await rpc('sub_overview', {'p_project': projectId}) as DbRow;
    return (
      contracts: [for (final c in data['contracts'] as List) SubcontractorContract.fromMap(c as DbRow)],
      settings: data['settings'] as DbRow,
    );
  }

  static Future<SubcontractorContract> detail(String contractId) async =>
      SubcontractorContract.fromMap(await rpc('sub_detail', {'p_contract': contractId}) as DbRow);

  static Future<List<DbRow>> companies() async => (await rpc('sub_companies', {}) as List).cast<DbRow>();
}
