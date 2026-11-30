import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/widgets/widgets.dart';
import '../fees/data/indian_currency.dart';
import '../fees/presentation/fees_dues_view.dart';
import '../fees/presentation/receipt_detail_screen.dart';
import '../fees/presentation/receipts_list_view.dart';
import '../fees/providers/fees_providers.dart';

class FeeClerkHome extends ConsumerWidget {
  const FeeClerkHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(feesDashboardStatsProvider).value;
    final recent = ref.watch(receiptsListProvider).value ?? const [];
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final todayLabel = stats != null ? formatInr(stats.collectedToday) : '₹0';
    final monthLabel =
        stats != null ? '${formatInr(stats.collectedThisMonth)} this month' : null;
    final pendingLabel = stats != null ? formatInr(stats.totalPending) : '₹0';
    final overdueSub =
        stats != null ? '${stats.overdueCount} overdue student(s)' : null;
    final receiptsToday = stats != null ? '${stats.receiptsToday}' : '0';

    return ResponsiveScaffold(
      title: 'Fee Desk',
      destinations: const [
        NavDestination(
          label: 'Desk',
          icon: Icons.point_of_sale_outlined,
          selectedIcon: Icons.point_of_sale_rounded,
        ),
        NavDestination(
          label: 'Dues',
          icon: Icons.pending_actions_outlined,
          selectedIcon: Icons.pending_actions_rounded,
        ),
        NavDestination(
          label: 'Receipts',
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long_rounded,
        ),
      ],
      bodies: [
        ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 680 ? 3 : 2;
                final spacing = AppSpacing.md;
                final width =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;

                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    SizedBox(
                      width: width,
                      child: StatCard(
                        icon: Icons.payments_outlined,
                        value: todayLabel,
                        label: "Today's Collection",
                        subtitle: monthLabel,
                        tone: StatTone.success,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: StatCard(
                        icon: Icons.pending_actions_outlined,
                        value: pendingLabel,
                        label: 'Pending Dues',
                        subtitle: overdueSub,
                        tone: StatTone.warning,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: StatCard(
                        icon: Icons.receipt_outlined,
                        value: receiptsToday,
                        label: 'Receipts Today',
                        tone: StatTone.primary,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Collect Fee',
              icon: Icons.add_card_outlined,
              fullWidth: true,
              onPressed: () => showCollectFeeSheet(context, ref),
            ),
            const SizedBox(height: AppSpacing.xl),
            const SectionHeader(title: 'Recent Receipts'),
            const SizedBox(height: AppSpacing.sm),
            if (recent.isEmpty)
              const AppCard(child: Text('No fee receipts collected yet.'))
            else
              AppCard(
                padding: EdgeInsets.zero,
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: recent.take(8).length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = recent[index];
                    return ListTile(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              ReceiptDetailScreen(paymentId: item.id),
                        ),
                      ),
                      title: Text(item.studentName, style: textTheme.titleSmall),
                      subtitle: Text(
                        '${item.receiptNo} • ${item.mode.label}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatInr(item.totalAmount),
                            style: textTheme.titleSmall?.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          StatusChip(
                            status: item.status.chipType,
                            label: item.status.label,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
        const FeesDuesView(),
        const ReceiptsListView(),
      ],
    );
  }
}
