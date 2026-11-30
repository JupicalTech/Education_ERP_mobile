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
import '../data/receipt_pdf_service.dart';
import '../providers/fees_providers.dart';

class ReceiptDetailScreen extends ConsumerStatefulWidget {
  const ReceiptDetailScreen({
    super.key,
    required this.paymentId,
    this.initialReceipt,
  });

  final String paymentId;
  final FeeReceipt? initialReceipt;

  @override
  ConsumerState<ReceiptDetailScreen> createState() =>
      _ReceiptDetailScreenState();
}

class _ReceiptDetailScreenState extends ConsumerState<ReceiptDetailScreen> {
  static final _dateFmt = DateFormat('dd MMM yyyy');
  FeeReceipt? _receipt;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _receipt = widget.initialReceipt;
    _loading = widget.initialReceipt == null;
    if (widget.initialReceipt == null) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref
          .read(feesRepositoryProvider)
          .fetchReceipt(widget.paymentId);
      if (mounted) {
        setState(() {
          _receipt = r;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyFeeError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _cancelReceipt(FeeReceipt receipt) async {
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Receipt'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cancel ${receipt.receiptNo} (${formatInr(receipt.totalAmount)})? '
                'This reverses the paid balance on the student\'s fees.',
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cancellation Reason *',
                  hintText: 'e.g. Cheque bounced, wrong entry',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Reason is required'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Cancel Receipt'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await ref
          .read(feesRepositoryProvider)
          .cancelPayment(
            paymentId: receipt.id,
            reason: reasonCtrl.text.trim(),
          );
      ref.invalidate(receiptsListProvider);
      ref.invalidate(dueListProvider);
      ref.invalidate(feesDashboardStatsProvider);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Receipt cancelled successfully')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyFeeError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(currentProfileProvider).value?.role;
    final canCancel =
        role == UserRole.principal || role == UserRole.superAdmin;
    final receipt = _receipt;

    return Scaffold(
      appBar: AppBar(
        title: Text(receipt?.receiptNo ?? 'Receipt'),
        actions: [
          if (receipt != null) ...[
            IconButton(
              tooltip: 'Share PDF',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => ReceiptPdfService.shareReceipt(receipt),
            ),
            IconButton(
              tooltip: 'Print PDF',
              icon: const Icon(Icons.print_outlined),
              onPressed: () => ReceiptPdfService.printReceipt(receipt),
            ),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: EmptyState(
                icon: Icons.error_outline,
                title: 'Could not load receipt',
                subtitle: _error!,
              ),
            )
          : receipt == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  receipt.schoolName,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                if (receipt.schoolAddress.isNotEmpty)
                                  Text(
                                    receipt.schoolAddress,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                          StatusChip(
                            status: receipt.status.chipType,
                            label: receipt.status.label,
                          ),
                        ],
                      ),
                      const Divider(height: AppSpacing.xl),
                      _kv('Receipt No', receipt.receiptNo),
                      _kv('Date', _dateFmt.format(receipt.paymentDate)),
                      _kv(
                        'Student',
                        '${receipt.studentName} (${receipt.admissionNumber})',
                      ),
                      if (receipt.classSection.isNotEmpty)
                        _kv('Class', receipt.classSection),
                      if (receipt.guardianName.isNotEmpty)
                        _kv('Parent / Guardian', receipt.guardianName),
                      _kv('Mode', receipt.mode.label),
                      if (receipt.referenceNo != null &&
                          receipt.referenceNo!.isNotEmpty)
                        _kv('Reference', receipt.referenceNo!),
                      if (receipt.chequeBank != null &&
                          receipt.chequeBank!.isNotEmpty)
                        _kv('Cheque Bank', receipt.chequeBank!),
                      if (receipt.collectorName.isNotEmpty)
                        _kv('Collected By', receipt.collectorName),
                      if (receipt.cancelReason != null &&
                          receipt.cancelReason!.isNotEmpty)
                        _kv('Cancel Reason', receipt.cancelReason!),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Fee Breakdown'),
                const SizedBox(height: AppSpacing.sm),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < receipt.items.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          title: Text(receipt.items[i].feeHeadName),
                          subtitle: Text(receipt.items[i].periodLabel),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                formatInr(receipt.items[i].amountApplied),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              if (receipt.items[i].fineCharged > 0)
                                Text(
                                  '+ Fine ${formatInr(receipt.items[i].fineCharged)}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ],
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Total Paid',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Text(
                                  formatInr(receipt.totalAmount),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              amountToIndianWords(receipt.totalAmount),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        label: 'Share PDF',
                        icon: Icons.share_outlined,
                        onPressed: () =>
                            ReceiptPdfService.shareReceipt(receipt),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: AppButton(
                        label: 'Print',
                        icon: Icons.print_outlined,
                        onPressed: () =>
                            ReceiptPdfService.printReceipt(receipt),
                      ),
                    ),
                  ],
                ),
                if (canCancel && receipt.status == PaymentStatus.success) ...[
                  const SizedBox(height: AppSpacing.md),
                  OutlinedButton.icon(
                    onPressed: () => _cancelReceipt(receipt),
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Cancel Receipt'),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
