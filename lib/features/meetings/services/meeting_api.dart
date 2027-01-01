import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xml/xml.dart';
import '../../../config/supabase_config.dart';
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;
import '../models/meeting.dart';

typedef MinutesFile = ({String name, Uint8List bytes});

/// Calls the database functions in supabase/migrations/0006_meetings.sql.
/// They check access and keep the records consistent.
class MeetingApi {
  static const bucket = 'meeting-minutes';
  static const fileTypes = {
    'pdf': 'application/pdf',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  };
  static const maxFileBytes = 20 * 1024 * 1024;

  static String extensionOf(String fileName) => fileName.split('.').last.toLowerCase();

  /// These five are replaced in tests.
  static Future<XFile?> Function() pick = () => openFile(acceptedTypeGroups: [
        XTypeGroup(label: 'Meeting minutes', extensions: fileTypes.keys.toList(), mimeTypes: fileTypes.values.toList()),
      ]);
  static Future<dynamic> Function(String function, DbRow params) rpc = _supabaseRpc;
  static Future<void> Function(String path, Uint8List bytes) upload = _upload;
  static Future<Uint8List> Function(String path) download =
      (path) => guardSupabase(() => Supabase.instance.client.storage.from(bucket).download(path));
  static Future<void> Function(List<String> paths) remove =
      (paths) => guardSupabase(() => Supabase.instance.client.storage.from(bucket).remove(paths));

  static Future<dynamic> _supabaseRpc(String function, DbRow params) {
    if (!SupabaseConfig.isConfigured) {
      throw const ProjectException('Meeting Management needs the Supabase version of the app.');
    }
    return guardSupabase(() => Supabase.instance.client.rpc<dynamic>(function, params: params));
  }

  static Future<void> _upload(String path, Uint8List bytes) => guardSupabase(
        () => Supabase.instance.client.storage.from(bucket).uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: fileTypes[extensionOf(path)]),
            ),
      );

  static Future<List<Meeting>> list() async => [for (final m in await rpc('meeting_list', {}) as List) Meeting(m as DbRow)];

  static Future<Meeting> detail(String id) async => Meeting(await rpc('meeting_detail', {'p_meeting': id}) as DbRow);

  /// Returns the id of the new or changed meeting.
  static Future<String> save(DbRow values) async => await rpc('meeting_save', {'p': values}) as String;

  static Future<void> delete(String id) async {
    final paths = await rpc('meeting_delete', {'p_meeting': id}) as List;
    await _tidyUp(paths.cast<String>());
  }

  /// [kind] is point, decision or action. Changes the item in values['id'], or adds one.
  static Future<void> saveItem(String meetingId, String kind, DbRow values) =>
      rpc('meeting_save_item', {'p_meeting': meetingId, 'p_kind': kind, 'p': values});

  /// [kind] is point, decision, action or document.
  static Future<void> deleteItem(String meetingId, String kind, String id) async {
    final path = await rpc('meeting_delete_item', {'p_meeting': meetingId, 'p_kind': kind, 'p_id': id}) as String?;
    await _tidyUp([?path]);
  }

  /// Adds [file] to the meeting, or puts it in the place of document [replaces].
  static Future<void> saveDocument(String meetingId, MinutesFile file, {required String userId, String? replaces}) async {
    final random = Random.secure();
    final name = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
    final path = '$meetingId/$userId/$name.${extensionOf(file.name)}';
    await upload(path, file.bytes);
    final String? old;
    try {
      old = await rpc('meeting_save_document', {
        'p_meeting': meetingId,
        'p_path': path,
        'p_name': file.name,
        'p_replaces': replaces,
      }) as String?;
    } on ProjectException {
      await _tidyUp([path]);
      rethrow;
    }
    await _tidyUp([?old]);
  }

  /// The record is already right, so a file that cannot be removed now is only
  /// left over in storage. Nobody can reach it from the app.
  static Future<void> _tidyUp(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await remove(paths);
    } on ProjectException catch (_) {}
  }

  /// Lets the user choose a file. Null when they cancel.
  static Future<MinutesFile?> pickMinutes() async {
    final file = await pick();
    if (file == null) return null;
    if (await file.length() > maxFileBytes) throw const ProjectException('The file is larger than 20 MB.');
    final minutes = (name: file.name, bytes: await file.readAsBytes());
    final problem = problemWith(minutes);
    if (problem != null) throw ProjectException(problem);
    return minutes;
  }

  /// Why [file] cannot be used as minutes, or null when it can.
  static String? problemWith(MinutesFile file) {
    final type = extensionOf(file.name);
    if (!fileTypes.containsKey(type)) return 'Choose a PDF, DOC or DOCX file.';
    if (file.name.length > 200) return 'The file name is longer than 200 characters. Rename it first.';
    final signature = switch (type) {
      'pdf' => const [0x25, 0x50, 0x44, 0x46], // %PDF
      'docx' => const [0x50, 0x4B], // a zip file
      _ => const [0xD0, 0xCF, 0x11, 0xE0], // an Office 97-2003 file
    };
    for (final (i, byte) in signature.indexed) {
      if (file.bytes.length <= i || file.bytes[i] != byte) {
        return 'This is not a working ${type.toUpperCase()} file. It may be damaged or renamed.';
      }
    }
    return null;
  }

  /// The text of a DOCX file, one entry per paragraph, or null when it cannot
  /// be read.
  static List<String>? docxText(Uint8List bytes) {
    try {
      final file = ZipDecoder().decodeBytes(bytes).findFile('word/document.xml');
      if (file == null) return null;
      final document = XmlDocument.parse(utf8.decode(file.content as List<int>));
      return [
        for (final paragraph in document.descendantElements.where((e) => e.name.qualified == 'w:p'))
          [
            for (final e in paragraph.descendantElements)
              if (e.name.qualified == 'w:t') e.innerText else if (e.name.qualified == 'w:tab') '\t' else if (e.name.qualified == 'w:br') '\n',
          ].join(),
      ];
    } catch (_) {
      return null;
    }
  }
}
