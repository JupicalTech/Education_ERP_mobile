import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../data/fees_repository.dart';
import '../data/indian_currency.dart';
import '../providers/fees_providers.dart';
import 'receipt_detail_screen.dart';

class MyFeesView extends ConsumerStatefulWidget {
  const MyFeesView({super.key, required this.isParent});

  final bool isParent;

  @override
  ConsumerState<MyFeesView> createState() => _MyFeesViewState();
}

class _MyFeesViewState extends ConsumerState<MyFeesView> {
  static final _dateFmt = DateFormat('dd MMM yyyy');
  String? _selectedStudentId;

  @override
  Widget build(BuildContext context) {
    final studentsAsync = ref.watch(myLinkedFeeStudentsProvider);

    return studentsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => EmptyState(
        icon: Icons.error_outline,
        title: 'Could not load fee profile',
        subtitle: friendlyFeeError(e),
      ),
      data: (students) {
        if (students.isEmpty) {
          return EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No linked student record',
            subtitle: widget.isParent
                ? 'No children are linked to your parent account yet.'
                : 'Your student profile is not linked yet.',
          );
        }

        final activeStudent = students.firstWhere(
          (s) => s.id == _selectedStudentId,
          orElse: () => students.first,
        );

        final summaryAsync =
            ref.watch(studentFeeSummaryProvider(activeStudent.id));
        final ledgerAsync =
            ref.watch(studentFeeLedgerProvider(activeStudent.id));
        final receiptsAsync =
            ref.watch(studentReceiptsProvider(activeStudent.id));

        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (widget.isParent && students.length > 1) ...[
              const SectionHeader(title: 'Select Child'),
              const SizedBox(height: AppSpacing.sm),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: students.map((s) {
                    return Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.sm),
                      child: ChoiceChip(
                        selected: s.id == activeStudent.id,
                        label: Text(s.name),
                        onSelected: (_) =>
                            setState(() => _selectedStudentId = s.id),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            summaryAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(friendlyFeeError(e)),
              data: (sum) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          icon: Icons.account_balance_wallet_outlined,
                          value: formatInr(sum.totalFee),
                          label: 'Total Fee',
                          tone: StatTone.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: StatCard(
                          icon: Icons.check_circle_outline,
                          value: formatInr(sum.paidAmount),
                          label: 'Paid',
                          tone: StatTone.success,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          icon: Icons.pending_actions_outlined,
                          value: formatInr(sum.dueAmount),
                          label: 'Balance Due',
                          tone: sum.dueAmount > 0
                              ? StatTone.warning
                              : StatTone.success,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: StatCard(
                          icon: Icons.warning_amber_outlined,
                          value: formatInr(sum.lateFine),
                          label: 'Late Fine',
                          tone: sum.lateFine > 0
                              ? StatTone.warning
                              : StatTone.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const Tooltip(
                    message: 'Online payments will be available soon',
                    child: AppButton(
                      label: 'Pay Online (Coming Soon)',
                      icon: Icons.lock_outline,
                      fullWidth: true,
                      onPressed: null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            const SectionHeader(title: 'Fee Ledger'),
            const SizedBox(height: AppSpacing.sm),
            ledgerAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(friendlyFeeError(e)),
              data: (items) {
                if (items.isEmpty) {
                  return const AppCard(
                    child: Text('No fee installments generated yet.'),
                  );
                }
                return AppCard(
                  padding: EdgeInsets.zero,
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final item = items[i];
                      return ListTile(
                        title: Text('${item.feeHeadName} • ${item.periodLabel}'),
                        subtitle: Text(
                          'Due ${_dateFmt.format(item.dueDate)}'
                          '${item.discountAmount > 0 ? " • Discount ${formatInr(item.discountAmount)}" : ""}'
                          '${item.lateFine > 0 ? " • Fine ${formatInr(item.lateFine)}" : ""}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              item.balanceDue > 0
                                  ? formatInr(item.balanceDue)
                                  : formatInr(item.netAmount),
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            StatusChip(
                              status: item.isOverdue
                                  ? StatusType.overdue
                                  : item.status.chipType,
                              label: item.isOverdue
                                  ? 'Overdue'
                                  : item.status.label,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
            const SizedBox(height: AppSpacing.xl),
            const SectionHeader(title: 'Payment Receipts'),
            const SizedBox(height: AppSpacing.sm),
            receiptsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(friendlyFeeError(e)),
              data: (receipts) {
                if (receipts.isEmpty) {
                  return const AppCard(
                    child: Text('No payment receipts found.'),
                  );
                }
                return AppCard(
                  padding: EdgeInsets.zero,
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: receipts.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final r = receipts[i];
                      return ListTile(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ReceiptDetailScreen(paymentId: r.id),
                          ),
                        ),
                        title: Text(r.receiptNo),
                        subtitle: Text(
                          '${_dateFmt.format(r.paymentDate)} • ${r.mode.label}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  formatInr(r.totalAmount),
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                StatusChip(
                                  status: r.status.chipType,
                                  label: r.status.label,
                                ),
                              ],
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            const Icon(Icons.picture_as_pdf_outlined),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}
