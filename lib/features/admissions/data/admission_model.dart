import '../../../core/widgets/status_chip.dart';

enum LeadStatus {
  newLead('new', 'New', StatusType.info),
  contacted('contacted', 'Contacted', StatusType.pending),
  visited('visited', 'Visited', StatusType.partial),
  admitted('admitted', 'Admitted', StatusType.paid);

  const LeadStatus(this.dbValue, this.label, this.chipType);

  final String dbValue;
  final String label;
  final StatusType chipType;

  static LeadStatus fromDb(String? value) {
    return LeadStatus.values.firstWhere(
      (s) => s.dbValue == value,
      orElse: () => LeadStatus.newLead,
    );
  }
}

class AdmissionEnquiry {
  const AdmissionEnquiry({
    required this.id,
    required this.studentName,
    required this.applyingForClass,
    required this.guardianName,
    required this.guardianPhone,
    required this.previousSchool,
    required this.followUpNote,
    required this.status,
    required this.dateLabel,
    this.documentsAttached = false,
  });

  final String id;
  final String studentName;
  final String applyingForClass;
  final String guardianName;
  final String guardianPhone;
  final String previousSchool;
  final String followUpNote;
  final LeadStatus status;
  final String dateLabel;
  final bool documentsAttached;

  factory AdmissionEnquiry.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created_at'] as String?;
    final createdAt =
        createdRaw != null ? DateTime.tryParse(createdRaw)?.toLocal() : null;

    return AdmissionEnquiry(
      id: json['id'] as String,
      studentName: (json['student_name'] as String?) ?? '',
      applyingForClass: (json['applying_for_class'] as String?) ?? '',
      guardianName: (json['guardian_name'] as String?) ?? '',
      guardianPhone: (json['guardian_phone'] as String?) ?? '',
      previousSchool: (json['previous_school'] as String?) ?? 'Not specified',
      followUpNote: (json['follow_up_note'] as String?) ?? '',
      status: LeadStatus.fromDb(json['status'] as String?),
      dateLabel: _formatDateLabel(createdAt),
      documentsAttached: (json['documents_attached'] as bool?) ?? false,
    );
  }

  static String _formatDateLabel(DateTime? dt) {
    if (dt == null) return 'Just now';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(date).inDays;
    if (diff <= 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff < 7) return '$diff days ago';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  AdmissionEnquiry copyWith({
    String? studentName,
    String? applyingForClass,
    String? guardianName,
    String? guardianPhone,
    String? previousSchool,
    LeadStatus? status,
    String? followUpNote,
    bool? documentsAttached,
  }) {
    return AdmissionEnquiry(
      id: id,
      studentName: studentName ?? this.studentName,
      applyingForClass: applyingForClass ?? this.applyingForClass,
      guardianName: guardianName ?? this.guardianName,
      guardianPhone: guardianPhone ?? this.guardianPhone,
      previousSchool: previousSchool ?? this.previousSchool,
      followUpNote: followUpNote ?? this.followUpNote,
      status: status ?? this.status,
      dateLabel: dateLabel,
      documentsAttached: documentsAttached ?? this.documentsAttached,
    );
  }
}
