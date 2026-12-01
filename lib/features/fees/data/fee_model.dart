import '../../../core/widgets/status_chip.dart';

enum FeeFrequency {
  oneTime('one_time', 'One Time'),
  monthly('monthly', 'Monthly'),
  quarterly('quarterly', 'Quarterly'),
  halfYearly('half_yearly', 'Half Yearly'),
  yearly('yearly', 'Yearly');

  const FeeFrequency(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static FeeFrequency fromDb(String? v) => FeeFrequency.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => FeeFrequency.monthly,
      );
}

enum FeeStatus {
  pending('pending', 'Pending', StatusType.pending),
  partial('partial', 'Partial', StatusType.partial),
  paid('paid', 'Paid', StatusType.paid),
  waived('waived', 'Waived', StatusType.info),
  cancelled('cancelled', 'Cancelled', StatusType.info);

  const FeeStatus(this.dbValue, this.label, this.chipType);
  final String dbValue;
  final String label;
  final StatusType chipType;

  static FeeStatus fromDb(String? v) => FeeStatus.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => FeeStatus.pending,
      );
}

enum FeePaymentMode {
  cash('cash', 'Cash'),
  upi('upi', 'UPI'),
  cheque('cheque', 'Cheque'),
  card('card', 'Card'),
  bankTransfer('bank_transfer', 'Bank Transfer'),
  online('online', 'Online');

  const FeePaymentMode(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static FeePaymentMode fromDb(String? v) => FeePaymentMode.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => FeePaymentMode.cash,
      );
}

enum PaymentStatus {
  success('success', 'Success', StatusType.paid),
  cancelled('cancelled', 'Cancelled', StatusType.info),
  pending('pending', 'Pending', StatusType.pending),
  failed('failed', 'Failed', StatusType.overdue);

  const PaymentStatus(this.dbValue, this.label, this.chipType);
  final String dbValue;
  final String label;
  final StatusType chipType;

  static PaymentStatus fromDb(String? v) => PaymentStatus.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => PaymentStatus.success,
      );
}

enum ConcessionType {
  sibling('sibling', 'Sibling'),
  staffChild('staff_child', 'Staff Child'),
  meritScholarship('merit_scholarship', 'Merit Scholarship'),
  rte('rte', 'RTE (100% Tuition)'),
  management('management', 'Management'),
  other('other', 'Other');

  const ConcessionType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ConcessionType fromDb(String? v) => ConcessionType.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => ConcessionType.other,
      );
}

enum ConcessionValueType {
  percent('percent', 'Percent (%)'),
  fixed('fixed', 'Fixed (₹ / year)');

  const ConcessionValueType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ConcessionValueType fromDb(String? v) =>
      ConcessionValueType.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => ConcessionValueType.percent,
      );
}

enum ConcessionStatus {
  pending('pending', 'Pending', StatusType.pending),
  approved('approved', 'Approved', StatusType.paid),
  rejected('rejected', 'Rejected', StatusType.overdue);

  const ConcessionStatus(this.dbValue, this.label, this.chipType);
  final String dbValue;
  final String label;
  final StatusType chipType;

  static ConcessionStatus fromDb(String? v) =>
      ConcessionStatus.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => ConcessionStatus.pending,
      );
}

enum LateFineType {
  none('none', 'No Late Fine'),
  flatPerInstallment('flat_per_installment', 'Flat per Installment'),
  perDay('per_day', 'Per Day');

  const LateFineType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static LateFineType fromDb(String? v) => LateFineType.values.firstWhere(
        (e) => e.dbValue == v,
        orElse: () => LateFineType.none,
      );
}

double _toDouble(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

class SchoolSettings {
  const SchoolSettings({
    required this.schoolName,
    required this.address,
    required this.phone,
    required this.email,
    this.logoUrl,
    required this.receiptFooter,
    required this.lateFineType,
    required this.lateFineAmount,
    required this.lateFineGraceDays,
    required this.lateFineMaxCap,
  });

  final String schoolName;
  final String address;
  final String phone;
  final String email;
  final String? logoUrl;
  final String receiptFooter;
  final LateFineType lateFineType;
  final double lateFineAmount;
  final int lateFineGraceDays;
  final double lateFineMaxCap;

  factory SchoolSettings.fromJson(Map<String, dynamic> json) => SchoolSettings(
        schoolName: (json['school_name'] as String?) ?? 'My School',
        address: (json['address'] as String?) ?? '',
        phone: (json['phone'] as String?) ?? '',
        email: (json['email'] as String?) ?? '',
        logoUrl: json['logo_url'] as String?,
        receiptFooter: (json['receipt_footer'] as String?) ??
            'Thank you for your payment.',
        lateFineType: LateFineType.fromDb(json['late_fine_type'] as String?),
        lateFineAmount: _toDouble(json['late_fine_amount']),
        lateFineGraceDays: (json['late_fine_grace_days'] as num?)?.toInt() ?? 0,
        lateFineMaxCap: _toDouble(json['late_fine_max_cap']),
      );
}

class FeeHead {
  const FeeHead({
    required this.id,
    required this.name,
    required this.isRefundable,
    required this.isActive,
    required this.displayOrder,
  });

  final String id;
  final String name;
  final bool isRefundable;
  final bool isActive;
  final int displayOrder;

  factory FeeHead.fromJson(Map<String, dynamic> json) => FeeHead(
        id: json['id'] as String,
        name: json['name'] as String,
        isRefundable: (json['is_refundable'] as bool?) ?? false,
        isActive: (json['is_active'] as bool?) ?? true,
        displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
      );
}

class ConcessionTypeModel {
  const ConcessionTypeModel({
    required this.id,
    required this.name,
    required this.isRte,
    required this.isActive,
    required this.displayOrder,
  });

  final String id;
  final String name;
  final bool isRte;
  final bool isActive;
  final int displayOrder;

  factory ConcessionTypeModel.fromJson(Map<String, dynamic> json) =>
      ConcessionTypeModel(
        id: json['id'] as String,
        name: json['name'] as String,
        isRte: (json['is_rte'] as bool?) ?? false,
        isActive: (json['is_active'] as bool?) ?? true,
        displayOrder: (json['display_order'] as num?)?.toInt() ?? 0,
      );
}

class FeeStructureItem {
  const FeeStructureItem({
    this.id,
    required this.feeHeadId,
    this.feeHeadName = '',
    required this.amount,
    required this.frequency,
    this.firstDueDate,
    this.dueDay = 10,
  });

  final String? id;
  final String feeHeadId;
  final String feeHeadName;
  final double amount;
  final FeeFrequency frequency;
  final DateTime? firstDueDate;
  final int dueDay;

  factory FeeStructureItem.fromJson(Map<String, dynamic> json) {
    final head = json['fee_heads'] as Map<String, dynamic>?;
    return FeeStructureItem(
      id: json['id'] as String?,
      feeHeadId: json['fee_head_id'] as String,
      feeHeadName: (head?['name'] as String?) ?? '',
      amount: _toDouble(json['amount']),
      frequency: FeeFrequency.fromDb(json['frequency'] as String?),
      firstDueDate: json['first_due_date'] != null
          ? DateTime.tryParse(json['first_due_date'].toString())
          : null,
      dueDay: (json['due_day'] as num?)?.toInt() ?? 10,
    );
  }

  Map<String, dynamic> toRpcJson() => {
        'fee_head_id': feeHeadId,
        'amount': amount,
        'frequency': frequency.dbValue,
        'first_due_date': firstDueDate?.toIso8601String().split('T').first,
        'due_day': dueDay,
      };
}

class TransportRoute {
  const TransportRoute({
    required this.id,
    required this.name,
    required this.monthlyFee,
    required this.isActive,
  });

  final String id;
  final String name;
  final double monthlyFee;
  final bool isActive;

  factory TransportRoute.fromJson(Map<String, dynamic> json) => TransportRoute(
        id: json['id'] as String,
        name: json['name'] as String,
        monthlyFee: _toDouble(json['monthly_fee']),
        isActive: (json['is_active'] as bool?) ?? true,
      );
}

class StudentFeeSummary {
  const StudentFeeSummary({
    required this.studentId,
    required this.totalFee,
    required this.paidAmount,
    required this.dueAmount,
    required this.overdueAmount,
    required this.lateFine,
  });

  final String studentId;
  final double totalFee;
  final double paidAmount;
  final double dueAmount;
  final double overdueAmount;
  final double lateFine;

  factory StudentFeeSummary.fromJson(Map<String, dynamic> json) =>
      StudentFeeSummary(
        studentId: json['student_id'] as String,
        totalFee: _toDouble(json['total_fee']),
        paidAmount: _toDouble(json['paid_amount']),
        dueAmount: _toDouble(json['due_amount']),
        overdueAmount: _toDouble(json['overdue_amount']),
        lateFine: _toDouble(json['late_fine']),
      );
}

class StudentFeeLedgerItem {
  const StudentFeeLedgerItem({
    required this.id,
    required this.feeHeadId,
    required this.feeHeadName,
    required this.periodLabel,
    required this.periodKey,
    required this.dueDate,
    required this.baseAmount,
    required this.discountAmount,
    required this.netAmount,
    required this.paidAmount,
    required this.balanceDue,
    required this.lateFine,
    required this.status,
    required this.isOverdue,
  });

  final String id;
  final String feeHeadId;
  final String feeHeadName;
  final String periodLabel;
  final String periodKey;
  final DateTime dueDate;
  final double baseAmount;
  final double discountAmount;
  final double netAmount;
  final double paidAmount;
  final double balanceDue;
  final double lateFine;
  final FeeStatus status;
  final bool isOverdue;

  factory StudentFeeLedgerItem.fromJson(Map<String, dynamic> json) =>
      StudentFeeLedgerItem(
        id: json['id'] as String,
        feeHeadId: json['fee_head_id'] as String,
        feeHeadName: (json['fee_head_name'] as String?) ?? '',
        periodLabel: (json['period_label'] as String?) ?? '',
        periodKey: (json['period_key'] as String?) ?? '',
        dueDate: DateTime.parse(json['due_date'].toString()),
        baseAmount: _toDouble(json['base_amount']),
        discountAmount: _toDouble(json['discount_amount']),
        netAmount: _toDouble(json['net_amount']),
        paidAmount: _toDouble(json['paid_amount']),
        balanceDue: _toDouble(json['balance_due']),
        lateFine: _toDouble(json['late_fine']),
        status: FeeStatus.fromDb(json['status'] as String?),
        isOverdue: (json['is_overdue'] as bool?) ?? false,
      );
}

class DueListItem {
  const DueListItem({
    required this.studentId,
    required this.admissionNumber,
    required this.studentName,
    required this.classSection,
    required this.guardianPhone,
    required this.dueAmount,
    required this.lateFine,
    required this.earliestDueDate,
    required this.overdueDays,
  });

  final String studentId;
  final String admissionNumber;
  final String studentName;
  final String classSection;
  final String guardianPhone;
  final double dueAmount;
  final double lateFine;
  final DateTime earliestDueDate;
  final int overdueDays;

  factory DueListItem.fromJson(Map<String, dynamic> json) => DueListItem(
        studentId: json['student_id'] as String,
        admissionNumber: (json['admission_number'] as String?) ?? '',
        studentName: (json['student_name'] as String?) ?? '',
        classSection: (json['class_section'] as String?) ?? '',
        guardianPhone: (json['guardian_phone'] as String?) ?? '',
        dueAmount: _toDouble(json['due_amount']),
        lateFine: _toDouble(json['late_fine']),
        earliestDueDate: DateTime.parse(json['earliest_due_date'].toString()),
        overdueDays: (json['overdue_days'] as num?)?.toInt() ?? 0,
      );
}

class ReceiptLineItem {
  const ReceiptLineItem({
    required this.studentFeeId,
    required this.feeHeadName,
    required this.periodLabel,
    required this.amountApplied,
    required this.fineCharged,
    required this.fineWaived,
  });

  final String studentFeeId;
  final String feeHeadName;
  final String periodLabel;
  final double amountApplied;
  final double fineCharged;
  final double fineWaived;

  factory ReceiptLineItem.fromJson(Map<String, dynamic> json) =>
      ReceiptLineItem(
        studentFeeId: json['student_fee_id'] as String,
        feeHeadName: (json['fee_head_name'] as String?) ?? '',
        periodLabel: (json['period_label'] as String?) ?? '',
        amountApplied: _toDouble(json['amount_applied']),
        fineCharged: _toDouble(json['fine_charged']),
        fineWaived: _toDouble(json['fine_waived']),
      );
}

class FeeReceipt {
  const FeeReceipt({
    required this.id,
    required this.receiptNo,
    required this.studentId,
    required this.studentName,
    required this.admissionNumber,
    required this.classSection,
    required this.guardianName,
    required this.academicYearName,
    required this.paymentDate,
    required this.mode,
    required this.totalAmount,
    required this.fineAmount,
    required this.discountAmountAtPayment,
    this.referenceNo,
    this.chequeBank,
    this.chequeDate,
    this.remarks,
    required this.status,
    required this.collectorName,
    this.cancelReason,
    this.cancelledAt,
    required this.items,
    required this.schoolName,
    required this.schoolAddress,
    required this.schoolPhone,
    required this.schoolEmail,
    this.schoolLogoUrl,
    required this.receiptFooter,
  });

  final String id;
  final String receiptNo;
  final String studentId;
  final String studentName;
  final String admissionNumber;
  final String classSection;
  final String guardianName;
  final String academicYearName;
  final DateTime paymentDate;
  final FeePaymentMode mode;
  final double totalAmount;
  final double fineAmount;
  final double discountAmountAtPayment;
  final String? referenceNo;
  final String? chequeBank;
  final DateTime? chequeDate;
  final String? remarks;
  final PaymentStatus status;
  final String collectorName;
  final String? cancelReason;
  final DateTime? cancelledAt;
  final List<ReceiptLineItem> items;
  final String schoolName;
  final String schoolAddress;
  final String schoolPhone;
  final String schoolEmail;
  final String? schoolLogoUrl;
  final String receiptFooter;

  factory FeeReceipt.fromJson(Map<String, dynamic> json) {
    final school = (json['school'] as Map<String, dynamic>?) ?? const {};
    final rawItems = (json['items'] as List?) ?? const [];
    return FeeReceipt(
      id: json['id'] as String,
      receiptNo: (json['receipt_no'] as String?) ?? '',
      studentId: json['student_id'] as String,
      studentName: (json['student_name'] as String?) ?? '',
      admissionNumber: (json['admission_number'] as String?) ?? '',
      classSection: (json['class_section'] as String?) ?? '',
      guardianName: (json['guardian_name'] as String?) ?? '',
      academicYearName: (json['academic_year_name'] as String?) ?? '',
      paymentDate: DateTime.parse(json['payment_date'].toString()),
      mode: FeePaymentMode.fromDb(json['mode'] as String?),
      totalAmount: _toDouble(json['total_amount']),
      fineAmount: _toDouble(json['fine_amount']),
      discountAmountAtPayment: _toDouble(json['discount_amount_at_payment']),
      referenceNo: json['reference_no'] as String?,
      chequeBank: json['cheque_bank'] as String?,
      chequeDate: json['cheque_date'] != null
          ? DateTime.tryParse(json['cheque_date'].toString())
          : null,
      remarks: json['remarks'] as String?,
      status: PaymentStatus.fromDb(json['status'] as String?),
      collectorName: (json['collector_name'] as String?) ?? '',
      cancelReason: json['cancel_reason'] as String?,
      cancelledAt: json['cancelled_at'] != null
          ? DateTime.tryParse(json['cancelled_at'].toString())
          : null,
      items: rawItems
          .map((e) => ReceiptLineItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      schoolName: (school['school_name'] as String?) ?? 'My School',
      schoolAddress: (school['address'] as String?) ?? '',
      schoolPhone: (school['phone'] as String?) ?? '',
      schoolEmail: (school['email'] as String?) ?? '',
      schoolLogoUrl: school['logo_url'] as String?,
      receiptFooter: (school['receipt_footer'] as String?) ?? '',
    );
  }
}

class PaymentListItem {
  const PaymentListItem({
    required this.id,
    required this.receiptNo,
    required this.studentId,
    required this.studentName,
    required this.admissionNumber,
    required this.paymentDate,
    required this.mode,
    required this.totalAmount,
    required this.status,
  });

  final String id;
  final String receiptNo;
  final String studentId;
  final String studentName;
  final String admissionNumber;
  final DateTime paymentDate;
  final FeePaymentMode mode;
  final double totalAmount;
  final PaymentStatus status;

  factory PaymentListItem.fromJson(Map<String, dynamic> json) {
    final st = json['students'] as Map<String, dynamic>?;
    final fullName = st == null
        ? ''
        : '${st['first_name'] ?? ''} ${st['last_name'] ?? ''}'.trim();
    return PaymentListItem(
      id: json['id'] as String,
      receiptNo: (json['receipt_no'] as String?) ?? '',
      studentId: json['student_id'] as String,
      studentName: fullName,
      admissionNumber: (st?['admission_number'] as String?) ?? '',
      paymentDate: DateTime.parse(json['payment_date'].toString()),
      mode: FeePaymentMode.fromDb(json['mode'] as String?),
      totalAmount: _toDouble(json['total_amount']),
      status: PaymentStatus.fromDb(json['status'] as String?),
    );
  }
}

class ConcessionItem {
  const ConcessionItem({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.admissionNumber,
    required this.academicYearId,
    required this.concessionType,
    this.concessionTypeId,
    this.concessionTypeName,
    required this.valueType,
    required this.value,
    this.feeHeadId,
    this.feeHeadName,
    required this.reason,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String studentId;
  final String studentName;
  final String admissionNumber;
  final String academicYearId;
  final ConcessionType concessionType;
  final String? concessionTypeId;
  final String? concessionTypeName;
  final ConcessionValueType valueType;
  final double value;
  final String? feeHeadId;
  final String? feeHeadName;
  final String reason;
  final ConcessionStatus status;
  final DateTime createdAt;

  String get displayTypeName => concessionTypeName ?? concessionType.label;

  factory ConcessionItem.fromJson(Map<String, dynamic> json) {
    final st = json['students'] as Map<String, dynamic>?;
    final fh = json['fee_heads'] as Map<String, dynamic>?;
    final ct = json['concession_types'] as Map<String, dynamic>?;
    final fullName = st == null
        ? ''
        : '${st['first_name'] ?? ''} ${st['last_name'] ?? ''}'.trim();
    return ConcessionItem(
      id: json['id'] as String,
      studentId: json['student_id'] as String,
      studentName: fullName,
      admissionNumber: (st?['admission_number'] as String?) ?? '',
      academicYearId: json['academic_year_id'] as String,
      concessionType: ConcessionType.fromDb(json['concession_type'] as String?),
      concessionTypeId: json['concession_type_id'] as String?,
      concessionTypeName: ct?['name'] as String?,
      valueType: ConcessionValueType.fromDb(json['value_type'] as String?),
      value: _toDouble(json['value']),
      feeHeadId: json['fee_head_id'] as String?,
      feeHeadName: fh?['name'] as String?,
      reason: (json['reason'] as String?) ?? '',
      status: ConcessionStatus.fromDb(json['status'] as String?),
      createdAt: DateTime.parse(json['created_at'].toString()),
    );
  }
}

class FeesDashboardStats {
  const FeesDashboardStats({
    required this.collectedToday,
    required this.receiptsToday,
    required this.collectedThisMonth,
    required this.totalPending,
    required this.overdueCount,
  });

  final double collectedToday;
  final int receiptsToday;
  final double collectedThisMonth;
  final double totalPending;
  final int overdueCount;

  factory FeesDashboardStats.fromJson(Map<String, dynamic> json) =>
      FeesDashboardStats(
        collectedToday: _toDouble(json['collected_today']),
        receiptsToday: (json['receipts_today'] as num?)?.toInt() ?? 0,
        collectedThisMonth: _toDouble(json['collected_this_month']),
        totalPending: _toDouble(json['total_pending']),
        overdueCount: (json['overdue_count'] as num?)?.toInt() ?? 0,
      );
}

class ModeBreakdown {
  const ModeBreakdown({
    required this.mode,
    required this.amount,
    required this.count,
  });

  final FeePaymentMode mode;
  final double amount;
  final int count;

  factory ModeBreakdown.fromJson(Map<String, dynamic> json) => ModeBreakdown(
        mode: FeePaymentMode.fromDb(json['mode'] as String?),
        amount: _toDouble(json['amount']),
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}

class CollectorBreakdown {
  const CollectorBreakdown({
    required this.collectorName,
    required this.amount,
    required this.count,
  });

  final String collectorName;
  final double amount;
  final int count;

  factory CollectorBreakdown.fromJson(Map<String, dynamic> json) =>
      CollectorBreakdown(
        collectorName: (json['collector_name'] as String?) ?? 'System',
        amount: _toDouble(json['amount']),
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}

class DailyCollectionReport {
  const DailyCollectionReport({
    required this.date,
    required this.totalAmount,
    required this.receiptCount,
    required this.byMode,
    required this.byCollector,
  });

  final DateTime date;
  final double totalAmount;
  final int receiptCount;
  final List<ModeBreakdown> byMode;
  final List<CollectorBreakdown> byCollector;

  factory DailyCollectionReport.fromJson(Map<String, dynamic> json) {
    final modes = (json['by_mode'] as List?) ?? const [];
    final cols = (json['by_collector'] as List?) ?? const [];
    return DailyCollectionReport(
      date: DateTime.parse(json['date'].toString()),
      totalAmount: _toDouble(json['total_amount']),
      receiptCount: (json['receipt_count'] as num?)?.toInt() ?? 0,
      byMode: modes
          .map((e) => ModeBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
      byCollector: cols
          .map((e) => CollectorBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class HeadBreakdown {
  const HeadBreakdown({
    required this.feeHeadName,
    required this.amountCollected,
    required this.fineCollected,
  });

  final String feeHeadName;
  final double amountCollected;
  final double fineCollected;

  factory HeadBreakdown.fromJson(Map<String, dynamic> json) => HeadBreakdown(
        feeHeadName: (json['fee_head_name'] as String?) ?? '',
        amountCollected: _toDouble(json['amount_collected']),
        fineCollected: _toDouble(json['fine_collected']),
      );
}

class HeadWiseCollectionReport {
  const HeadWiseCollectionReport({
    required this.fromDate,
    required this.toDate,
    required this.totalCollected,
    required this.totalFine,
    required this.byHead,
  });

  final DateTime fromDate;
  final DateTime toDate;
  final double totalCollected;
  final double totalFine;
  final List<HeadBreakdown> byHead;

  factory HeadWiseCollectionReport.fromJson(Map<String, dynamic> json) {
    final heads = (json['by_head'] as List?) ?? const [];
    return HeadWiseCollectionReport(
      fromDate: DateTime.parse(json['from_date'].toString()),
      toDate: DateTime.parse(json['to_date'].toString()),
      totalCollected: _toDouble(json['total_collected']),
      totalFine: _toDouble(json['total_fine']),
      byHead: heads
          .map((e) => HeadBreakdown.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class FeeStudentSearchResult {
  const FeeStudentSearchResult({
    required this.id,
    required this.admissionNumber,
    required this.name,
    required this.classSection,
  });

  final String id;
  final String admissionNumber;
  final String name;
  final String classSection;
}
