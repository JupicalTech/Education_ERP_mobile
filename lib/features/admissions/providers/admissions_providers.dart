import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_client.dart';
import '../data/admission_model.dart';
import '../data/admissions_repository.dart';

final admissionsRepositoryProvider = Provider<AdmissionsRepository>(
  (ref) => SupabaseAdmissionsRepository(ref.watch(supabaseProvider)),
);

class AdmissionsNotifier extends AsyncNotifier<List<AdmissionEnquiry>> {
  @override
  FutureOr<List<AdmissionEnquiry>> build() {
    return ref.watch(admissionsRepositoryProvider).fetchEnquiries();
  }

  Future<void> addEnquiry({
    required String studentName,
    required String applyingForClass,
    required String guardianName,
    required String guardianPhone,
    required String previousSchool,
    required String followUpNote,
    required bool documentsAttached,
  }) async {
    final created = await ref.read(admissionsRepositoryProvider).createEnquiry(
          studentName: studentName,
          applyingForClass: applyingForClass,
          guardianName: guardianName,
          guardianPhone: guardianPhone,
          previousSchool: previousSchool,
          followUpNote: followUpNote,
          documentsAttached: documentsAttached,
        );
    final current = state.value ?? const [];
    state = AsyncData([created, ...current]);
  }

  Future<void> updateEnquiry(AdmissionEnquiry updated) async {
    final saved =
        await ref.read(admissionsRepositoryProvider).updateEnquiry(updated);
    final current = state.value ?? const [];
    state = AsyncData([
      for (final item in current)
        if (item.id == saved.id) saved else item,
    ]);
  }

  Future<void> deleteEnquiry(String id) async {
    await ref.read(admissionsRepositoryProvider).deleteEnquiry(id);
    final current = state.value ?? const [];
    state = AsyncData(current.where((item) => item.id != id).toList());
  }

  Future<void> updateStatus(String id, LeadStatus status) async {
    final current = state.value ?? const [];
    final existing = current.where((e) => e.id == id).firstOrNull;
    if (existing == null) return;
    await updateEnquiry(existing.copyWith(status: status));
  }

  Future<void> updateDetails(
    String id, {
    String? followUpNote,
    bool? documentsAttached,
  }) async {
    final current = state.value ?? const [];
    final existing = current.where((e) => e.id == id).firstOrNull;
    if (existing == null) return;
    await updateEnquiry(
      existing.copyWith(
        followUpNote: followUpNote,
        documentsAttached: documentsAttached,
      ),
    );
  }

  Future<void> approveAdmission(AdmissionEnquiry enquiry) async {
    await updateEnquiry(enquiry.copyWith(status: LeadStatus.admitted));
  }
}

final admissionsProvider =
    AsyncNotifierProvider<AdmissionsNotifier, List<AdmissionEnquiry>>(
  AdmissionsNotifier.new,
);

class AdmissionStatusFilterNotifier extends Notifier<LeadStatus?> {
  @override
  LeadStatus? build() => null;

  void select(LeadStatus? status) => state = status;
}

final admissionStatusFilterProvider =
    NotifierProvider<AdmissionStatusFilterNotifier, LeadStatus?>(
  AdmissionStatusFilterNotifier.new,
);

final filteredAdmissionsProvider = Provider<List<AdmissionEnquiry>>((ref) {
  final list = ref.watch(admissionsProvider).value ?? const [];
  final filter = ref.watch(admissionStatusFilterProvider);
  if (filter == null) return list;
  return list.where((e) => e.status == filter).toList();
});
