import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/data/user_role.dart';
import '../../auth/providers/auth_providers.dart';
import '../data/fee_model.dart';
import '../data/fees_repository.dart';
import '../data/indian_currency.dart';
import '../providers/fees_providers.dart';
import 'receipt_detail_screen.dart';

class CollectFeeScreen extends ConsumerStatefulWidget {
  const CollectFeeScreen({
    super.key,
    this.initialStudentId,
    this.initialStudentName,
  });

  final String? initialStudentId;
  final String? initialStudentName;

  @override
  ConsumerState<CollectFeeScreen> createState() => _CollectFeeScreenState();
}

class _CollectFeeScreenState extends ConsumerState<CollectFeeScreen> {
  static final _dateFmt = DateFormat('dd MMM yyyy');
  final _searchCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();

  List<FeeStudentSearchResult> _students = const [];
  bool _searching = false;
  FeeStudentSearchResult? _selectedStudent;
  List<StudentFeeLedgerItem> _ledger = const [];
  bool _loadingLedger = false;
  String? _error;

  final Map<String, bool> _checked = {};
  final Map<String, TextEditingController> _amountCtrls = {};
  final Map<String, TextEditingController> _waiveCtrls = {};

  FeePaymentMode _mode = FeePaymentMode.upi;
  DateTime _paymentDate = DateTime.now();
  DateTime? _chequeDate;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialStudentId != null) {
      _selectedStudent = FeeStudentSearchResult(
        id: widget.initialStudentId!,
        admissionNumber: '',
        name: widget.initialStudentName ?? 'Student',
        classSection: '',
      );
      _loadLedger(widget.initialStudentId!);
    } else {
      _search('');
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _refCtrl.dispose();
    _bankCtrl.dispose();
    _remarksCtrl.dispose();
    for (final c in _amountCtrls.values) {
      c.dispose();
    }
    for (final c in _waiveCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final res = await ref.read(feesRepositoryProvider).searchStudents(q);
      if (mounted) {
        setState(() {
          _students = res;
          _searching = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyFeeError(e);
          _searching = false;
        });
      }
    }
  }

  Future<void> _deleteFeeDue(StudentFeeLedgerItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Fee Due?'),
        content: Text(
          'Remove unpaid "${item.feeHeadName} • ${item.periodLabel}" (${formatInr(item.balanceDue)})?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await ref.read(feesRepositoryProvider).deleteStudentFee(item.id);
      ref.invalidate(dueListProvider);
      ref.invalidate(feesDashboardStatsProvider);
      if (_selectedStudent != null) {
        await _loadLedger(_selectedStudent!.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unpaid fee due deleted.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text(friendlyFeeError(e)),
        ),
      );
    }
  }

  Future<void> _loadLedger(String studentId) async {
    setState(() {
      _loadingLedger = true;
      _error = null;
    });
    try {
      final items = await ref
          .read(feesRepositoryProvider)
          .fetchStudentFeeLedger(studentId);
      for (final c in _amountCtrls.values) {
        c.dispose();
      }
      for (final c in _waiveCtrls.values) {
        c.dispose();
      }
      _amountCtrls.clear();
      _waiveCtrls.clear();
      _checked.clear();

      for (final item in items) {
        if (item.balanceDue > 0) {
          _checked[item.id] = item.isOverdue;
          _amountCtrls[item.id] = TextEditingController(
            text: item.balanceDue.toStringAsFixed(0),
          );
          _waiveCtrls[item.id] = TextEditingController(text: '0');
        }
      }

      if (mounted) {
        setState(() {
          _ledger = items;
          _loadingLedger = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyFeeError(e);
          _loadingLedger = false;
        });
      }
    }
  }

  double _computeGrandTotal(bool canWaive) {
    var total = 0.0;
    for (final item in _ledger) {
      if (_checked[item.id] != true) continue;
      final amt = double.tryParse(_amountCtrls[item.id]?.text.trim() ?? '') ?? 0;
      final waive = canWaive
          ? (double.tryParse(_waiveCtrls[item.id]?.text.trim() ?? '') ?? 0)
          : 0.0;
      final netFine = (item.lateFine - waive).clamp(0.0, item.lateFine);
      total += amt + netFine;
    }
    return total;
  }

  Future<void> _submit(bool canWaive) async {
    final student = _selectedStudent;
    if (student == null) return;

    final selectedItems = <Map<String, dynamic>>[];
    for (final item in _ledger) {
      if (_checked[item.id] != true) continue;
      final amt = double.tryParse(_amountCtrls[item.id]?.text.trim() ?? '');
      if (amt == null || amt <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Enter a valid amount for ${item.feeHeadName}')),
        );
        return;
      }
      if (amt > item.balanceDue) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Amount for ${item.feeHeadName} exceeds due ${formatInr(item.balanceDue)}',
            ),
          ),
        );
        return;
      }
      final waive = canWaive
          ? (double.tryParse(_waiveCtrls[item.id]?.text.trim() ?? '') ?? 0)
          : 0.0;
      selectedItems.add({
        'student_fee_id': item.id,
        'amount': amt,
        'fine_waived': waive,
      });
    }

    if (selectedItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one installment')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final receipt = await ref.read(feesRepositoryProvider).collectFeePayment(
            studentId: student.id,
            items: selectedItems,
            mode: _mode,
            paymentDate: _paymentDate,
            referenceNo: _refCtrl.text.trim(),
            chequeBank: _mode == FeePaymentMode.cheque ? _bankCtrl.text.trim() : null,
            chequeDate: _mode == FeePaymentMode.cheque ? _chequeDate : null,
            remarks: _remarksCtrl.text.trim(),
          );
      ref.invalidate(dueListProvider);
      ref.invalidate(receiptsListProvider);
      ref.invalidate(feesDashboardStatsProvider);

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ReceiptDetailScreen(
            paymentId: receipt.id,
            initialReceipt: receipt,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyFeeError(e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentProfileProvider).value?.role;
    final canWaive =
        role == UserRole.principal || role == UserRole.superAdmin;
    final unpaid = _ledger.where((e) => e.balanceDue > 0).toList();
    final total = _computeGrandTotal(canWaive);

    return Scaffold(
      appBar: AppBar(title: const Text('Collect Fee')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (_selectedStudent == null) ...[
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                labelText: 'Search Student',
                hintText: 'Name, admission no, or class-section',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _searchCtrl.clear();
                    _search('');
                  },
                ),
              ),
              onChanged: _search,
            ),
            const SizedBox(height: AppSpacing.md),
            if (_searching)
              const Center(child: CircularProgressIndicator())
            else if (_students.isEmpty)
              const EmptyState(
                icon: Icons.person_search_outlined,
                title: 'No students found',
                subtitle: 'Try a different name or admission number.',
              )
            else
              AppCard(
                padding: EdgeInsets.zero,
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _students.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final s = _students[i];
                    return ListTile(
                      title: Text(s.name),
                      subtitle: Text(
                        '${s.admissionNumber} • ${s.classSection}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        setState(() => _selectedStudent = s);
                        _loadLedger(s.id);
                      },
                    );
                  },
                ),
              ),
          ] else ...[
            AppCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_selectedStudent!.name),
                subtitle: Text(
                  [
                    if (_selectedStudent!.admissionNumber.isNotEmpty)
                      _selectedStudent!.admissionNumber,
                    if (_selectedStudent!.classSection.isNotEmpty)
                      _selectedStudent!.classSection,
                  ].join(' • '),
                ),
                trailing: TextButton(
                  onPressed: () => setState(() {
                    _selectedStudent = null;
                    _ledger = const [];
                    _search('');
                  }),
                  child: const Text('Change'),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_loadingLedger)
              const Center(child: CircularProgressIndicator())
            else if (_error != null)
              EmptyState(
                icon: Icons.error_outline,
                title: 'Failed to load dues',
                subtitle: _error!,
              )
            else if (unpaid.isEmpty)
              const EmptyState(
                icon: Icons.check_circle_outline,
                title: 'No pending dues',
                subtitle: 'All fee installments for this student are settled.',
              )
            else ...[
              const SectionHeader(title: 'Select Installments'),
              const SizedBox(height: AppSpacing.sm),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < unpaid.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _InstallmentRow(
                        item: unpaid[i],
                        checked: _checked[unpaid[i].id] ?? false,
                        amountCtrl: _amountCtrls[unpaid[i].id]!,
                        waiveCtrl: _waiveCtrls[unpaid[i].id]!,
                        canWaive: canWaive,
                        dateLabel: _dateFmt.format(unpaid[i].dueDate),
                        onChanged: (v) =>
                            setState(() => _checked[unpaid[i].id] = v),
                        onAmountChanged: () => setState(() {}),
                        onDelete: unpaid[i].paidAmount == 0
                            ? () => _deleteFeeDue(unpaid[i])
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              const SectionHeader(title: 'Payment Details'),
              const SizedBox(height: AppSpacing.sm),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<FeePaymentMode>(
                      initialValue: _mode,
                      decoration:
                          const InputDecoration(labelText: 'Payment Mode'),
                      items: FeePaymentMode.values
                          .where((m) => m != FeePaymentMode.online)
                          .map(
                            (m) => DropdownMenuItem(
                              value: m,
                              child: Text(m.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _mode = v);
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Payment Date'),
                      subtitle: Text(_dateFmt.format(_paymentDate)),
                      trailing: const Icon(Icons.calendar_today_outlined),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _paymentDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null) {
                          setState(() => _paymentDate = picked);
                        }
                      },
                    ),
                    if (_mode == FeePaymentMode.upi ||
                        _mode == FeePaymentMode.card ||
                        _mode == FeePaymentMode.bankTransfer ||
                        _mode == FeePaymentMode.cheque) ...[
                      const SizedBox(height: AppSpacing.sm),
                      AppTextField(
                        controller: _refCtrl,
                        label: _mode == FeePaymentMode.cheque
                            ? 'Cheque Number'
                            : 'Transaction / Reference No',
                      ),
                    ],
                    if (_mode == FeePaymentMode.cheque) ...[
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        controller: _bankCtrl,
                        label: 'Cheque Bank Name',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Cheque Date'),
                        subtitle: Text(
                          _chequeDate != null
                              ? _dateFmt.format(_chequeDate!)
                              : 'Tap to select',
                        ),
                        trailing: const Icon(Icons.calendar_today_outlined),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _chequeDate ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (picked != null) {
                            setState(() => _chequeDate = picked);
                          }
                        },
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _remarksCtrl,
                      label: 'Remarks (optional)',
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Payable',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          formatInr(total),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppButton(
                      label: _submitting ? 'Processing...' : 'Confirm & Generate Receipt',
                      icon: Icons.check_circle_outline,
                      fullWidth: true,
                      onPressed: _submitting ? null : () => _submit(canWaive),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _InstallmentRow extends StatelessWidget {
  const _InstallmentRow({
    required this.item,
    required this.checked,
    required this.amountCtrl,
    required this.waiveCtrl,
    required this.canWaive,
    required this.dateLabel,
    required this.onChanged,
    required this.onAmountChanged,
    this.onDelete,
  });

  final StudentFeeLedgerItem item;
  final bool checked;
  final TextEditingController amountCtrl;
  final TextEditingController waiveCtrl;
  final bool canWaive;
  final String dateLabel;
  final ValueChanged<bool> onChanged;
  final VoidCallback onAmountChanged;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: item.isOverdue ? cs.errorContainer.withValues(alpha: 0.25) : null,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Checkbox(
                value: checked,
                onChanged: (v) => onChanged(v ?? false),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.feeHeadName} • ${item.periodLabel}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      'Due $dateLabel • Balance ${formatInr(item.balanceDue)}'
                      '${item.lateFine > 0 ? " • Fine ${formatInr(item.lateFine)}" : ""}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: item.isOverdue ? cs.error : null,
                          ),
                    ),
                  ],
                ),
              ),
              if (item.isOverdue)
                const StatusChip(status: StatusType.overdue, label: 'Overdue'),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Delete unpaid due',
                  icon: Icon(Icons.delete_outline, color: cs.error),
                  onPressed: onDelete,
                ),
            ],
          ),
          if (checked)
            Padding(
              padding: const EdgeInsets.only(left: 44, top: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Pay Amount (₹)',
                        isDense: true,
                      ),
                      onChanged: (_) => onAmountChanged(),
                    ),
                  ),
                  if (canWaive && item.lateFine > 0) ...[
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: TextField(
                        controller: waiveCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'Waive Fine (max ${item.lateFine.toInt()})',
                          isDense: true,
                        ),
                        onChanged: (_) => onAmountChanged(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
