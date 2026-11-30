import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../data/fees_repository.dart';
import '../data/indian_currency.dart';
import '../providers/fees_providers.dart';
import 'receipt_detail_screen.dart';

class ReceiptsListView extends ConsumerWidget {
  const ReceiptsListView({super.key});

  static final _dateFmt = DateFormat('dd MMM yyyy');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receiptsAsync = ref.watch(receiptsListProvider);

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        const SectionHeader(title: 'Fee Receipts'),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search Receipts',
            hintText: 'Receipt no, student name, or admission no',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (q) =>
              ref.read(receiptsSearchProvider.notifier).setQuery(q),
        ),
        const SizedBox(height: AppSpacing.md),
        receiptsAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (e, _) => EmptyState(
            icon: Icons.error_outline,
            title: 'Could not load receipts',
            subtitle: friendlyFeeError(e),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'No receipts yet',
                subtitle: 'Collected fee receipts will appear here.',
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
                  final r = items[i];
                  return ListTile(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReceiptDetailScreen(paymentId: r.id),
                      ),
                    ),
                    title: Text('${r.receiptNo} • ${r.studentName}'),
                    subtitle: Text(
                      '${_dateFmt.format(r.paymentDate)} • ${r.mode.label}',
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatInr(r.totalAmount),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        StatusChip(
                          status: r.status.chipType,
                          label: r.status.label,
                        ),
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
  }
}
