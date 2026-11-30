import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/data/user_role.dart';
import '../../auth/providers/auth_providers.dart';
import '../../classes/providers/classes_providers.dart';
import '../data/fees_repository.dart';
import '../data/indian_currency.dart';
import '../providers/fees_providers.dart';
import 'collect_fee_screen.dart';
import 'concessions_screen.dart';
import 'fee_reports_screen.dart';
import 'fee_setup_screen.dart';
import 'school_settings_screen.dart';

Future<void> showCollectFeeSheet(BuildContext context, WidgetRef ref) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const CollectFeeScreen()),
  );
}

class FeesDuesView extends ConsumerWidget {
  const FeesDuesView({super.key, this.readOnly = false});

  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(currentProfileProvider).value?.role;
    final isAdmin = role == UserRole.principal || role == UserRole.superAdmin;
    final classes = ref.watch(classesProvider).value ?? const [];
    final filter = ref.watch(dueListFilterProvider);
    final duesAsync = ref.watch(dueListProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            if (!readOnly)
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CollectFeeScreen(),
                  ),
                ),
                icon: const Icon(Icons.add_card_outlined),
                label: const Text('Collect Fee'),
              ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const FeeSetupScreen()),
              ),
              icon: const Icon(Icons.tune_outlined),
              label: const Text('Fee Setup'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ConcessionsScreen(),
                ),
              ),
              icon: const Icon(Icons.discount_outlined),
              label: const Text('Concessions'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const FeeReportsScreen(),
                ),
              ),
              icon: const Icon(Icons.bar_chart_outlined),
              label: const Text('Reports'),
            ),
            if (isAdmin)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SchoolSettingsScreen(),
                  ),
                ),
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Fine & School Settings'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: filter.classId,
                decoration: const InputDecoration(
                  labelText: 'Filter by Class',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Classes'),
                  ),
                  ...classes.map(
                    (c) => DropdownMenuItem<String?>(
                      value: c.id,
                      child: Text(c.name),
                    ),
                  ),
                ],
                onChanged: (v) =>
                    ref.read(dueListFilterProvider.notifier).setClass(v),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            FilterChip(
              label: const Text('Overdue Only'),
              selected: filter.overdueOnly,
              onSelected: (v) =>
                  ref.read(dueListFilterProvider.notifier).setOverdueOnly(v),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: SectionHeader(title: 'Student Fee Dues'),
            ),
            TextButton.icon(
              onPressed: () async {
                try {
                  final sent = await ref
                      .read(feesRepositoryProvider)
                      .sendDueReminders(classId: filter.classId);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Sent $sent overdue fee reminder(s)'),
                      ),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(friendlyFeeError(e))),
                    );
                  }
                }
              },
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Send Reminders'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        duesAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.xl),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (e, _) => EmptyState(
            icon: Icons.error_outline,
            title: 'Could not load due list',
            subtitle: friendlyFeeError(e),
          ),
          data: (dues) {
            if (dues.isEmpty) {
              return const EmptyState(
                icon: Icons.check_circle_outline,
                title: 'No pending dues',
                subtitle: 'All matching students are up to date on fees.',
              );
            }
            return AppCard(
              padding: EdgeInsets.zero,
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: dues.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = dues[index];
                  final isOverdue = item.overdueDays > 0;
                  return ListTile(
                    onTap: readOnly
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => CollectFeeScreen(
                                  initialStudentId: item.studentId,
                                  initialStudentName: item.studentName,
                                ),
                              ),
                            ),
                    title: Text(
                      '${item.studentName} (${item.admissionNumber})',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    subtitle: Text(
                      [
                        item.classSection,
                        if (item.guardianPhone.isNotEmpty)
                          'Ph: ${item.guardianPhone}',
                        if (isOverdue) '${item.overdueDays}d overdue',
                      ].join(' • '),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatInr(item.dueAmount + item.lateFine),
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(color: colorScheme.onSurface),
                        ),
                        const SizedBox(height: 4),
                        StatusChip(
                          status:
                              isOverdue ? StatusType.overdue : StatusType.pending,
                          label: isOverdue
                              ? (item.lateFine > 0
                                  ? '+${formatInr(item.lateFine)} fine'
                                  : 'Overdue')
                              : 'Pending',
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
