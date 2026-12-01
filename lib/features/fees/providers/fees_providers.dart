import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_client.dart';
import '../data/fee_model.dart';
import '../data/fees_repository.dart';

final feesRepositoryProvider = Provider<FeesRepository>(
  (ref) => SupabaseFeesRepository(ref.watch(supabaseProvider)),
);

final feesDashboardStatsProvider = FutureProvider<FeesDashboardStats>((ref) {
  return ref.watch(feesRepositoryProvider).fetchDashboardStats();
});

final schoolSettingsProvider = FutureProvider<SchoolSettings>((ref) {
  return ref.watch(feesRepositoryProvider).fetchSchoolSettings();
});

final feeHeadsProvider = FutureProvider<List<FeeHead>>((ref) {
  return ref.watch(feesRepositoryProvider).fetchFeeHeads();
});

final concessionTypesProvider =
    FutureProvider<List<ConcessionTypeModel>>((ref) {
  return ref.watch(feesRepositoryProvider).fetchConcessionTypes();
});

final transportRoutesProvider = FutureProvider<List<TransportRoute>>((ref) {
  return ref.watch(feesRepositoryProvider).fetchTransportRoutes();
});

final dueListFilterProvider =
    NotifierProvider<_DueListFilterNotifier, ({String? classId, bool overdueOnly})>(
      _DueListFilterNotifier.new,
    );

class _DueListFilterNotifier
    extends Notifier<({String? classId, bool overdueOnly})> {
  @override
  ({String? classId, bool overdueOnly}) build() =>
      (classId: null, overdueOnly: false);

  void setClass(String? classId) =>
      state = (classId: classId, overdueOnly: state.overdueOnly);

  void setOverdueOnly(bool overdueOnly) =>
      state = (classId: state.classId, overdueOnly: overdueOnly);
}

final dueListProvider = FutureProvider<List<DueListItem>>((ref) {
  final filter = ref.watch(dueListFilterProvider);
  return ref.watch(feesRepositoryProvider).fetchDueList(
        classId: filter.classId,
        overdueOnly: filter.overdueOnly,
      );
});

final receiptsSearchProvider =
    NotifierProvider<_ReceiptsSearchNotifier, String>(
      _ReceiptsSearchNotifier.new,
    );

class _ReceiptsSearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String q) => state = q;
}

final receiptsListProvider = FutureProvider<List<PaymentListItem>>((ref) {
  final q = ref.watch(receiptsSearchProvider);
  return ref.watch(feesRepositoryProvider).fetchPayments(search: q);
});

final concessionsListProvider = FutureProvider<List<ConcessionItem>>((ref) {
  return ref.watch(feesRepositoryProvider).fetchConcessions();
});

final myLinkedFeeStudentsProvider =
    FutureProvider<List<FeeStudentSearchResult>>((ref) {
  return ref.watch(feesRepositoryProvider).fetchMyLinkedStudents();
});

final studentFeeSummaryProvider =
    FutureProvider.family<StudentFeeSummary, String>((ref, studentId) {
  return ref.watch(feesRepositoryProvider).fetchStudentFeeSummary(studentId);
});

final studentFeeLedgerProvider =
    FutureProvider.family<List<StudentFeeLedgerItem>, String>((ref, studentId) {
  return ref.watch(feesRepositoryProvider).fetchStudentFeeLedger(studentId);
});

final studentReceiptsProvider =
    FutureProvider.family<List<PaymentListItem>, String>((ref, studentId) {
  return ref.watch(feesRepositoryProvider).fetchPayments(studentId: studentId);
});
