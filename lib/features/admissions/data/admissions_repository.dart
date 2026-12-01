import 'package:supabase_flutter/supabase_flutter.dart';

import 'admission_model.dart';

abstract interface class AdmissionsRepository {
  Future<List<AdmissionEnquiry>> fetchEnquiries();
  Future<AdmissionEnquiry> createEnquiry({
    required String studentName,
    required String applyingForClass,
    required String guardianName,
    required String guardianPhone,
    required String previousSchool,
    required String followUpNote,
    required bool documentsAttached,
  });
  Future<AdmissionEnquiry> updateEnquiry(AdmissionEnquiry enquiry);
  Future<void> deleteEnquiry(String id);
}

class SupabaseAdmissionsRepository implements AdmissionsRepository {
  SupabaseAdmissionsRepository(this._client);

  final SupabaseClient _client;

  static const _columns =
      'id, student_name, applying_for_class, guardian_name, guardian_phone, '
      'previous_school, follow_up_note, status, documents_attached, created_at';

  @override
  Future<List<AdmissionEnquiry>> fetchEnquiries() async {
    final rows = await _client
        .from('admission_enquiries')
        .select(_columns)
        .order('created_at', ascending: false);

    return (rows as List<dynamic>)
        .map((r) => AdmissionEnquiry.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<AdmissionEnquiry> createEnquiry({
    required String studentName,
    required String applyingForClass,
    required String guardianName,
    required String guardianPhone,
    required String previousSchool,
    required String followUpNote,
    required bool documentsAttached,
  }) async {
    final row = await _client
        .from('admission_enquiries')
        .insert({
          'student_name': studentName.trim(),
          'applying_for_class': applyingForClass.trim(),
          'guardian_name': guardianName.trim(),
          'guardian_phone': guardianPhone.trim(),
          'previous_school': previousSchool.trim().isEmpty
              ? 'Not specified'
              : previousSchool.trim(),
          'follow_up_note': followUpNote.trim(),
          'documents_attached': documentsAttached,
        })
        .select(_columns)
        .single();

    return AdmissionEnquiry.fromJson(row);
  }

  @override
  Future<AdmissionEnquiry> updateEnquiry(AdmissionEnquiry enquiry) async {
    final row = await _client
        .from('admission_enquiries')
        .update({
          'student_name': enquiry.studentName.trim(),
          'applying_for_class': enquiry.applyingForClass.trim(),
          'guardian_name': enquiry.guardianName.trim(),
          'guardian_phone': enquiry.guardianPhone.trim(),
          'previous_school': enquiry.previousSchool.trim().isEmpty
              ? 'Not specified'
              : enquiry.previousSchool.trim(),
          'follow_up_note': enquiry.followUpNote.trim(),
          'status': enquiry.status.dbValue,
          'documents_attached': enquiry.documentsAttached,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', enquiry.id)
        .select(_columns)
        .single();

    return AdmissionEnquiry.fromJson(row);
  }

  @override
  Future<void> deleteEnquiry(String id) async {
    await _client.from('admission_enquiries').delete().eq('id', id);
  }
}
