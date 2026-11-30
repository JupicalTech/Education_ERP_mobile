import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../academic_years/providers/academic_years_providers.dart';
import '../../auth/data/user_role.dart';
import '../../auth/providers/auth_providers.dart';
import '../data/fee_model.dart';
import '../data/fees_repository.dart';
import '../data/indian_currency.dart';
import '../providers/fees_providers.dart';

class ConcessionsScreen extends ConsumerWidget {
  const ConcessionsScreen({super.key});

  Future<void> _requestDialog(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(feesRepositoryProvider);
    final students = await repo.searchStudents('');
    final years = ref.read(academicYearsProvider).value ?? const [];
    final heads = ref.read(feeHeadsProvider).value ?? const [];
    if (!context.mounted) return;
    if (students.isEmpty || years.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Need at least one student and academic year')),
      );
      return;
    }

    var selectedStudent = students.first;
    final yearId = (years.where((y) => y.isCurrent).firstOrNull ?? years.first).id;
    var type = ConcessionType.sibling;
    var valType = ConcessionValueType.percent;
    String? headId;
    final valCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Request Concession'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<FeeStudentSearchResult>(
                    initialValue: selectedStudent,
                    decoration: const InputDecoration(labelText: 'Student'),
                    items: students
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text('${s.name} (${s.admissionNumber})'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlg(() => selectedStudent = v);
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<ConcessionType>(
                    initialValue: type,
                    decoration: const InputDecoration(labelText: 'Concession Type'),
                    items: ConcessionType.values
                        .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setDlg(() {
                          type = v;
                          if (v == ConcessionType.rte) {
                            valType = ConcessionValueType.percent;
                            valCtrl.text = '100';
                          }
                        });
                      }
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (type != ConcessionType.rte) ...[
                    DropdownButtonFormField<ConcessionValueType>(
                      initialValue: valType,
                      decoration: const InputDecoration(labelText: 'Value Type'),
                      items: ConcessionValueType.values
                          .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDlg(() => valType = v);
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: valCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: valType == ConcessionValueType.percent
                            ? 'Percentage (%)'
                            : 'Yearly Amount (₹)',
                      ),
                      validator: (v) {
                        final n = double.tryParse(v?.trim() ?? '');
                        return (n == null || n <= 0) ? 'Invalid value' : null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  DropdownButtonFormField<String?>(
                    initialValue: headId,
                    decoration: const InputDecoration(labelText: 'Fee Head'),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All Fee Heads'),
                      ),
                      ...heads.map(
                        (h) => DropdownMenuItem<String?>(
                          value: h.id,
                          child: Text(h.name),
                        ),
                      ),
                    ],
                    onChanged: (v) => setDlg(() => headId = v),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(labelText: 'Reason'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && context.mounted) {
      try {
        await repo.requestConcession(
          studentId: selectedStudent.id,
          academicYearId: yearId,
          type: type,
          valueType: valType,
          value: type == ConcessionType.rte
              ? 100
              : double.parse(valCtrl.text.trim()),
          feeHeadId: headId,
          reason: reasonCtrl.text.trim(),
        );
        ref.invalidate(concessionsListProvider);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyFeeError(e))),
          );
        }
      }
    }
  }

  Future<void> _review(
    BuildContext context,
    WidgetRef ref,
    ConcessionItem item,
    ConcessionStatus status,
  ) async {
    try {
      await ref.read(feesRepositoryProvider).reviewConcession(
            concessionId: item.id,
            status: status,
          );
      ref.invalidate(concessionsListProvider);
      ref.invalidate(dueListProvider);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyFeeError(e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(currentProfileProvider).value?.role;
    final canApprove =
        role == UserRole.principal || role == UserRole.superAdmin;
    final listAsync = ref.watch(concessionsListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Concessions')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _requestDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Request'),
      ),
      body: listAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          icon: Icons.error_outline,
          title: 'Could not load concessions',
          subtitle: friendlyFeeError(e),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              icon: Icons.discount_outlined,
              title: 'No concession requests',
              subtitle: 'Tap Request to apply a sibling, RTE, or merit concession.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.lg),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (ctx, i) {
              final c = items[i];
              final valLabel = c.valueType == ConcessionValueType.percent
                  ? '${c.value.toStringAsFixed(0)}%'
                  : '${formatInr(c.value)}/yr';
              return AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${c.studentName} (${c.admissionNumber})',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        StatusChip(
                          status: c.status.chipType,
                          label: c.status.label,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${c.concessionType.label} • $valLabel • ${c.feeHeadName ?? "All Heads"}',
                    ),
                    if (c.reason.isNotEmpty)
                      Text(
                        c.reason,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (canApprove && c.status == ConcessionStatus.pending) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => _review(
                              context,
                              ref,
                              c,
                              ConcessionStatus.rejected,
                            ),
                            child: const Text('Reject'),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          FilledButton(
                            onPressed: () => _review(
                              context,
                              ref,
                              c,
                              ConcessionStatus.approved,
                            ),
                            child: const Text('Approve'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
