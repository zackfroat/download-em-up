import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../config/supabase_config.dart';
import '../../projects/services/project_repository.dart';
import '../models/subcontractor.dart';

/// Calls the database functions in supabase/migrations (0003 and 0004).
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
    final data = await rpc('sub_dashboard', {'p_project': projectId}) as DbRow;
    return (
      contracts: [for (final c in data['contracts'] as List) SubcontractorContract.fromMap(c as DbRow)],
      settings: data['settings'] as DbRow,
    );
  }

  static Future<SubcontractorContract> detail(String contractId) async =>
      SubcontractorContract.fromMap(await rpc('sub_detail', {'p_contract': contractId}) as DbRow);

  /// The company with its contracts on every project the user can see.
  static Future<({DbRow company, List<SubcontractorContract> contracts})> company(String companyId) async {
    final data = await rpc('sub_company', {'p_company': companyId}) as DbRow;
    return (
      company: data,
      contracts: [for (final c in data['contracts'] as List) SubcontractorContract.fromMap(c as DbRow)],
    );
  }

  static Future<List<DbRow>> audit({String? projectId, String? companyId}) async =>
      (await rpc('sub_audit', {'p_project': projectId, 'p_company': companyId}) as List).cast<DbRow>();

  static Future<List<DbRow>> companies() async => (await rpc('sub_companies', {}) as List).cast<DbRow>();
}
