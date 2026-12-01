import 'package:supabase_flutter/supabase_flutter.dart';

import 'fee_model.dart';

String friendlyFeeError(Object error) {
  if (error is PostgrestException) {
    final msg = error.message.trim();
    if (msg.contains('already cancelled')) {
      return 'This receipt was already cancelled.';
    }
    if (msg.contains('exceeds balance due')) {
      return msg;
    }
    if (msg.contains('payments already exist')) {
      return msg;
    }
    if (msg.contains('Unauthorized')) {
      return 'You do not have permission to perform this action.';
    }
    if (msg.contains('duplicate key')) {
      return 'A record with this name already exists.';
    }
    return msg.isNotEmpty ? msg : 'Database error occurred.';
  }
  final s = error.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

abstract class FeesRepository {
  Future<SchoolSettings> fetchSchoolSettings();
  Future<void> updateSchoolSettings(SchoolSettings settings);

  Future<List<FeeHead>> fetchFeeHeads({bool activeOnly = false});
  Future<void> saveFeeHead({
    String? id,
    required String name,
    required bool isRefundable,
    required bool isActive,
    required int displayOrder,
  });

  Future<List<ConcessionTypeModel>> fetchConcessionTypes({
    bool activeOnly = false,
  });
  Future<void> saveConcessionType({
    String? id,
    required String name,
    required bool isRte,
    required bool isActive,
    required int displayOrder,
  });

  Future<List<TransportRoute>> fetchTransportRoutes({bool activeOnly = false});
  Future<void> saveTransportRoute({
    String? id,
    required String name,
    required double monthlyFee,
    required bool isActive,
  });

  Future<List<FeeStructureItem>> fetchFeeStructureItems({
    required String academicYearId,
    required String classId,
  });
  Future<void> saveFeeStructure({
    required String academicYearId,
    required String classId,
    required List<FeeStructureItem> items,
  });
  Future<void> deleteFeeStructure({
    required String academicYearId,
    required String classId,
  });
  Future<void> deleteStudentFee(String studentFeeId);
  Future<int> generateClassFees(String classId);
  Future<int> generateSectionFees(String sectionId);

  Future<List<FeeStudentSearchResult>> searchStudents(String query);
  Future<List<FeeStudentSearchResult>> fetchMyLinkedStudents();

  Future<StudentFeeSummary> fetchStudentFeeSummary(String studentId);
  Future<List<StudentFeeLedgerItem>> fetchStudentFeeLedger(
    String studentId, {
    String? academicYearId,
  });

  Future<FeeReceipt> collectFeePayment({
    required String studentId,
    required List<Map<String, dynamic>> items,
    required FeePaymentMode mode,
    required DateTime paymentDate,
    String? referenceNo,
    String? chequeBank,
    DateTime? chequeDate,
    String? remarks,
  });

  Future<List<PaymentListItem>> fetchPayments({
    String? studentId,
    String? search,
    PaymentStatus? status,
  });
  Future<FeeReceipt> fetchReceipt(String paymentId);
  Future<void> cancelPayment({
    required String paymentId,
    required String reason,
  });

  Future<List<DueListItem>> fetchDueList({
    String? academicYearId,
    String? classId,
    String? sectionId,
    bool overdueOnly = false,
  });
  Future<int> sendDueReminders({String? classId, String? sectionId});

  Future<List<ConcessionItem>> fetchConcessions({ConcessionStatus? status});
  Future<void> requestConcession({
    required String studentId,
    required String academicYearId,
    ConcessionType type = ConcessionType.other,
    String? concessionTypeId,
    required ConcessionValueType valueType,
    required double value,
    String? feeHeadId,
    required String reason,
  });
  Future<void> reviewConcession({
    required String concessionId,
    required ConcessionStatus status,
  });

  Future<DailyCollectionReport> fetchDailyCollection(DateTime date);
  Future<HeadWiseCollectionReport> fetchCollectionReport({
    required DateTime from,
    required DateTime to,
  });
  Future<FeesDashboardStats> fetchDashboardStats();
}

class SupabaseFeesRepository implements FeesRepository {
  SupabaseFeesRepository(this._client);

  final SupabaseClient _client;

  static String _dateStr(DateTime d) => d.toIso8601String().split('T').first;

  @override
  Future<SchoolSettings> fetchSchoolSettings() async {
    final row = await _client
        .from('school_settings')
        .select()
        .eq('id', true)
        .single();
    return SchoolSettings.fromJson(row);
  }

  @override
  Future<void> updateSchoolSettings(SchoolSettings s) async {
    await _client.from('school_settings').upsert({
      'id': true,
      'school_name': s.schoolName.trim(),
      'address': s.address.trim(),
      'phone': s.phone.trim(),
      'email': s.email.trim(),
      'logo_url': s.logoUrl?.trim().isEmpty == true ? null : s.logoUrl?.trim(),
      'receipt_footer': s.receiptFooter.trim(),
      'late_fine_type': s.lateFineType.dbValue,
      'late_fine_amount': s.lateFineAmount,
      'late_fine_grace_days': s.lateFineGraceDays,
      'late_fine_max_cap': s.lateFineMaxCap,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<List<FeeHead>> fetchFeeHeads({bool activeOnly = false}) async {
    var query = _client.from('fee_heads').select();
    if (activeOnly) {
      query = query.eq('is_active', true);
    }
    final rows = await query.order('display_order').order('name');
    return (rows as List)
        .map((e) => FeeHead.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveFeeHead({
    String? id,
    required String name,
    required bool isRefundable,
    required bool isActive,
    required int displayOrder,
  }) async {
    final payload = {
      'name': name.trim(),
      'is_refundable': isRefundable,
      'is_active': isActive,
      'display_order': displayOrder,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null) {
      await _client.from('fee_heads').insert(payload);
    } else {
      await _client.from('fee_heads').update(payload).eq('id', id);
    }
  }

  @override
  Future<List<ConcessionTypeModel>> fetchConcessionTypes({
    bool activeOnly = false,
  }) async {
    var query = _client.from('concession_types').select();
    if (activeOnly) {
      query = query.eq('is_active', true);
    }
    final rows = await query.order('display_order').order('name');
    return (rows as List)
        .map((e) => ConcessionTypeModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveConcessionType({
    String? id,
    required String name,
    required bool isRte,
    required bool isActive,
    required int displayOrder,
  }) async {
    final payload = {
      'name': name.trim(),
      'is_rte': isRte,
      'is_active': isActive,
      'display_order': displayOrder,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null) {
      await _client.from('concession_types').insert(payload);
    } else {
      await _client.from('concession_types').update(payload).eq('id', id);
    }
  }

  @override
  Future<List<TransportRoute>> fetchTransportRoutes({
    bool activeOnly = false,
  }) async {
    var query = _client.from('transport_routes').select();
    if (activeOnly) {
      query = query.eq('is_active', true);
    }
    final rows = await query.order('name');
    return (rows as List)
        .map((e) => TransportRoute.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveTransportRoute({
    String? id,
    required String name,
    required double monthlyFee,
    required bool isActive,
  }) async {
    final payload = {
      'name': name.trim(),
      'monthly_fee': monthlyFee,
      'is_active': isActive,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (id == null) {
      await _client.from('transport_routes').insert(payload);
    } else {
      await _client.from('transport_routes').update(payload).eq('id', id);
    }
  }

  @override
  Future<List<FeeStructureItem>> fetchFeeStructureItems({
    required String academicYearId,
    required String classId,
  }) async {
    final struct = await _client
        .from('fee_structures')
        .select('id')
        .eq('academic_year_id', academicYearId)
        .eq('class_id', classId)
        .maybeSingle();
    if (struct == null) return const [];
    final rows = await _client
        .from('fee_structure_items')
        .select('*, fee_heads(name, display_order)')
        .eq('fee_structure_id', struct['id'] as String);
    return (rows as List)
        .map((e) => FeeStructureItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveFeeStructure({
    required String academicYearId,
    required String classId,
    required List<FeeStructureItem> items,
  }) async {
    await _client.rpc(
      'save_fee_structure',
      params: {
        'p_academic_year_id': academicYearId,
        'p_class_id': classId,
        'p_items': items.map((e) => e.toRpcJson()).toList(),
      },
    );
  }

  @override
  Future<int> generateClassFees(String classId) async {
    final res = await _client.rpc(
      'generate_class_fees',
      params: {'p_class_id': classId},
    );
    return (res as num).toInt();
  }

  @override
  Future<void> deleteFeeStructure({
    required String academicYearId,
    required String classId,
  }) async {
    await _client.rpc(
      'delete_fee_structure',
      params: {
        'p_academic_year_id': academicYearId,
        'p_class_id': classId,
      },
    );
  }

  @override
  Future<void> deleteStudentFee(String studentFeeId) async {
    await _client.rpc(
      'delete_student_fee',
      params: {'p_student_fee_id': studentFeeId},
    );
  }

  @override
  Future<int> generateSectionFees(String sectionId) async {
    final res = await _client.rpc(
      'generate_section_fees',
      params: {'p_section_id': sectionId},
    );
    return (res as num).toInt();
  }

  @override
  Future<List<FeeStudentSearchResult>> searchStudents(String query) async {
    final q = query.trim().toLowerCase();
    final rows = await _client
        .from('students')
        .select(
          'id, admission_number, first_name, last_name, '
          'student_enrollments(classes(name), sections(name))',
        )
        .eq('is_active', true)
        .order('first_name')
        .limit(100);

    final results = <FeeStudentSearchResult>[];
    for (final row in (rows as List).cast<Map<String, dynamic>>()) {
      final name = '${row['first_name'] ?? ''} ${row['last_name'] ?? ''}'.trim();
      final adm = (row['admission_number'] as String?) ?? '';
      final enrollments = (row['student_enrollments'] as List?) ?? const [];
      var classSection = '';
      if (enrollments.isNotEmpty) {
        final e = enrollments.last as Map<String, dynamic>;
        final cName = (e['classes'] as Map<String, dynamic>?)?['name'] ?? '';
        final sName = (e['sections'] as Map<String, dynamic>?)?['name'] ?? '';
        classSection = '$cName-$sName'.replaceAll(RegExp(r'^-|-$'), '');
      }
      if (q.isEmpty ||
          name.toLowerCase().contains(q) ||
          adm.toLowerCase().contains(q) ||
          classSection.toLowerCase().contains(q)) {
        results.add(
          FeeStudentSearchResult(
            id: row['id'] as String,
            admissionNumber: adm,
            name: name,
            classSection: classSection,
          ),
        );
      }
    }
    return results;
  }

  @override
  Future<List<FeeStudentSearchResult>> fetchMyLinkedStudents() async {
    final rows = await _client
        .from('students')
        .select(
          'id, admission_number, first_name, last_name, '
          'student_enrollments(classes(name), sections(name))',
        )
        .eq('is_active', true)
        .order('first_name');
    return (rows as List).cast<Map<String, dynamic>>().map((row) {
      final name = '${row['first_name'] ?? ''} ${row['last_name'] ?? ''}'.trim();
      final adm = (row['admission_number'] as String?) ?? '';
      final enrollments = (row['student_enrollments'] as List?) ?? const [];
      var classSection = '';
      if (enrollments.isNotEmpty) {
        final e = enrollments.last as Map<String, dynamic>;
        final cName = (e['classes'] as Map<String, dynamic>?)?['name'] ?? '';
        final sName = (e['sections'] as Map<String, dynamic>?)?['name'] ?? '';
        classSection = '$cName-$sName'.replaceAll(RegExp(r'^-|-$'), '');
      }
      return FeeStudentSearchResult(
        id: row['id'] as String,
        admissionNumber: adm,
        name: name,
        classSection: classSection,
      );
    }).toList();
  }

  @override
  Future<StudentFeeSummary> fetchStudentFeeSummary(String studentId) async {
    final res = await _client.rpc(
      'get_student_fee_summary',
      params: {'p_student_id': studentId},
    );
    return StudentFeeSummary.fromJson(res as Map<String, dynamic>);
  }

  @override
  Future<List<StudentFeeLedgerItem>> fetchStudentFeeLedger(
    String studentId, {
    String? academicYearId,
  }) async {
    final res = await _client.rpc(
      'get_student_fee_ledger',
      params: {
        'p_student_id': studentId,
        'p_academic_year_id': academicYearId,
      },
    );
    return (res as List)
        .map((e) => StudentFeeLedgerItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<FeeReceipt> collectFeePayment({
    required String studentId,
    required List<Map<String, dynamic>> items,
    required FeePaymentMode mode,
    required DateTime paymentDate,
    String? referenceNo,
    String? chequeBank,
    DateTime? chequeDate,
    String? remarks,
  }) async {
    final res = await _client.rpc(
      'collect_fee_payment',
      params: {
        'p_student_id': studentId,
        'p_items': items,
        'p_mode': mode.dbValue,
        'p_payment_date': _dateStr(paymentDate),
        'p_reference_no': referenceNo,
        'p_cheque_bank': chequeBank,
        'p_cheque_date': chequeDate != null ? _dateStr(chequeDate) : null,
        'p_remarks': remarks,
      },
    );
    return FeeReceipt.fromJson(res as Map<String, dynamic>);
  }

  @override
  Future<List<PaymentListItem>> fetchPayments({
    String? studentId,
    String? search,
    PaymentStatus? status,
  }) async {
    var query = _client
        .from('payments')
        .select(
          'id, receipt_no, student_id, payment_date, mode, total_amount, status, '
          'students(first_name, last_name, admission_number)',
        );
    if (studentId != null) {
      query = query.eq('student_id', studentId);
    }
    if (status != null) {
      query = query.eq('status', status.dbValue);
    }
    final rows = await query
        .order('created_at', ascending: false)
        .limit(200);
    final items = (rows as List)
        .map((e) => PaymentListItem.fromJson(e as Map<String, dynamic>))
        .toList();

    final q = search?.trim().toLowerCase() ?? '';
    if (q.isEmpty) return items;
    return items
        .where(
          (p) =>
              p.receiptNo.toLowerCase().contains(q) ||
              p.studentName.toLowerCase().contains(q) ||
              p.admissionNumber.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Future<FeeReceipt> fetchReceipt(String paymentId) async {
    final res = await _client.rpc(
      'get_receipt',
      params: {'p_payment_id': paymentId},
    );
    return FeeReceipt.fromJson(res as Map<String, dynamic>);
  }

  @override
  Future<void> cancelPayment({
    required String paymentId,
    required String reason,
  }) async {
    await _client.rpc(
      'cancel_payment',
      params: {'p_payment_id': paymentId, 'p_reason': reason},
    );
  }

  @override
  Future<List<DueListItem>> fetchDueList({
    String? academicYearId,
    String? classId,
    String? sectionId,
    bool overdueOnly = false,
  }) async {
    final res = await _client.rpc(
      'get_due_list',
      params: {
        'p_academic_year_id': academicYearId,
        'p_class_id': classId,
        'p_section_id': sectionId,
        'p_overdue_only': overdueOnly,
      },
    );
    return (res as List)
        .map((e) => DueListItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<int> sendDueReminders({String? classId, String? sectionId}) async {
    final res = await _client.rpc(
      'send_due_reminders',
      params: {'p_class_id': classId, 'p_section_id': sectionId},
    );
    return (res as num).toInt();
  }

  @override
  Future<List<ConcessionItem>> fetchConcessions({
    ConcessionStatus? status,
  }) async {
    var query = _client.from('concessions').select(
          '*, students(first_name, last_name, admission_number), '
          'fee_heads(name), concession_types(name)',
        );
    if (status != null) {
      query = query.eq('status', status.dbValue);
    }
    final rows = await query.order('created_at', ascending: false);
    return (rows as List)
        .map((e) => ConcessionItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> requestConcession({
    required String studentId,
    required String academicYearId,
    ConcessionType type = ConcessionType.other,
    String? concessionTypeId,
    required ConcessionValueType valueType,
    required double value,
    String? feeHeadId,
    required String reason,
  }) async {
    await _client.rpc(
      'request_concession',
      params: {
        'p_student_id': studentId,
        'p_academic_year_id': academicYearId,
        'p_concession_type': type.dbValue,
        'p_concession_type_id': concessionTypeId,
        'p_value_type': valueType.dbValue,
        'p_value': value,
        'p_fee_head_id': feeHeadId,
        'p_reason': reason,
      },
    );
  }

  @override
  Future<void> reviewConcession({
    required String concessionId,
    required ConcessionStatus status,
  }) async {
    await _client.rpc(
      'review_concession',
      params: {
        'p_concession_id': concessionId,
        'p_status': status.dbValue,
      },
    );
  }

  @override
  Future<DailyCollectionReport> fetchDailyCollection(DateTime date) async {
    final res = await _client.rpc(
      'get_daily_collection',
      params: {'p_date': _dateStr(date)},
    );
    return DailyCollectionReport.fromJson(res as Map<String, dynamic>);
  }

  @override
  Future<HeadWiseCollectionReport> fetchCollectionReport({
    required DateTime from,
    required DateTime to,
  }) async {
    final res = await _client.rpc(
      'get_collection_report',
      params: {'p_from': _dateStr(from), 'p_to': _dateStr(to)},
    );
    return HeadWiseCollectionReport.fromJson(res as Map<String, dynamic>);
  }

  @override
  Future<FeesDashboardStats> fetchDashboardStats() async {
    final res = await _client.rpc('get_fees_dashboard_stats');
    return FeesDashboardStats.fromJson(res as Map<String, dynamic>);
  }
}
