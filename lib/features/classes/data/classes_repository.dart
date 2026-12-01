import 'package:supabase_flutter/supabase_flutter.dart';

import 'class_model.dart';

class ClassesException implements Exception {
  const ClassesException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class ClassesRepository {
  Future<List<SchoolClass>> fetchClasses();
  Future<SchoolClass?> fetchClassById(String classId);
  Future<String> saveClass({
    String? classId,
    required String name,
    int? displayOrder,
    required List<SectionInput> sections,
  });
  Future<void> deleteClass(String classId);
}

class SupabaseClassesRepository implements ClassesRepository {
  SupabaseClassesRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<SchoolClass>> fetchClasses() async {
    final rows = await _client
        .from('classes')
        .select(
          'id, name, display_order, sections(id, class_id, name, class_teacher_id)',
        )
        .order('display_order', ascending: true)
        .order('name', ascending: true);

    return (rows as List<dynamic>)
        .map((row) => SchoolClass.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<SchoolClass?> fetchClassById(String classId) async {
    final row = await _client
        .from('classes')
        .select(
          'id, name, display_order, sections(id, class_id, name, class_teacher_id)',
        )
        .eq('id', classId)
        .maybeSingle();

    if (row == null) return null;
    return SchoolClass.fromJson(row);
  }

  @override
  Future<String> saveClass({
    String? classId,
    required String name,
    int? displayOrder,
    required List<SectionInput> sections,
  }) async {
    try {
      final result = await _client.rpc(
        'save_class',
        params: {
          'p_class_id': classId,
          'p_name': name.trim(),
          'p_display_order': displayOrder,
          'p_sections': sections.map((s) => s.toJson()).toList(),
        },
      );
      return result as String;
    } on PostgrestException catch (e) {
      throw ClassesException(e.message);
    }
  }

  @override
  Future<void> deleteClass(String classId) async {
    try {
      await _client.rpc(
        'delete_class',
        params: {'p_class_id': classId},
      );
    } on PostgrestException catch (e) {
      throw ClassesException(e.message);
    }
  }
}
