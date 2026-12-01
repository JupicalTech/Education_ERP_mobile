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
    final types = await repo.fetchConcessionTypes(activeOnly: true);
    final years = ref.read(academicYearsProvider).value ?? const [];
    final heads = ref.read(feeHeadsProvider).value ?? const [];
    if (!context.mounted) return;
    if (students.isEmpty || years.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Need at least one student and academic year')),
      );
      return;
    }
    if (types.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active concession types configured')),
      );
      return;
    }

    var selectedStudent = students.first;
    final yearId = (years.where((y) => y.isCurrent).firstOrNull ?? years.first).id;
    var selectedType = types.first;
    var valType = ConcessionValueType.percent;
    String? headId;
    final valCtrl = TextEditingController(
      text: selectedType.isRte ? '100' : '',
    );
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isWide = MediaQuery.sizeOf(ctx).width >= 600;
          return AlertDialog(
            title: const Text('Request Concession'),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.xl,
            ),
            content: SizedBox(
              width: isWide ? 540 : double.maxFinite,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<FeeStudentSearchResult>(
                        initialValue: selectedStudent,
                        isExpanded: true,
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
                      DropdownButtonFormField<ConcessionTypeModel>(
                        initialValue: selectedType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Concession Type',
                        ),
                        items: types
                            .map(
                              (t) => DropdownMenuItem(
                                value: t,
                                child: Text(t.name),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setDlg(() {
                              selectedType = v;
                              if (v.isRte) {
                                valType = ConcessionValueType.percent;
                                valCtrl.text = '100';
                              }
                            });
                          }
                        },
                      ),
                      if (!selectedType.isRte) ...[
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child:
                                  DropdownButtonFormField<ConcessionValueType>(
                                initialValue: valType,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Value Type',
                                ),
                                items: ConcessionValueType.values
                                    .map(
                                      (t) => DropdownMenuItem(
                                        value: t,
                                        child: Text(t.label),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setDlg(() => valType = v);
                                },
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: TextFormField(
                                controller: valCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText:
                                      valType == ConcessionValueType.percent
                                          ? 'Percentage (%)'
                                          : 'Yearly Amount (₹)',
                                ),
                                validator: (v) {
                                  final n = double.tryParse(v?.trim() ?? '');
                                  return (n == null || n <= 0)
                                      ? 'Invalid value'
                                      : null;
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      DropdownButtonFormField<String?>(
                        initialValue: headId,
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'Fee Head'),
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
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Reason / Remarks',
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                  ),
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
                child: const Text('Submit Request'),
              ),
            ],
          );
        },
      ),
    );

    if (ok == true && context.mounted) {
      try {
        await repo.requestConcession(
          studentId: selectedStudent.id,
          academicYearId: yearId,
          concessionTypeId: selectedType.id,
          valueType: valType,
          value: selectedType.isRte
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

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Concessions'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Requests'),
              Tab(text: 'Concession Types'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildRequestsTab(context, ref, canApprove, listAsync),
            const _ConcessionTypesTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildRequestsTab(
    BuildContext context,
    WidgetRef ref,
    bool canApprove,
    AsyncValue<List<ConcessionItem>> listAsync,
  ) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        AppButton(
          label: 'Request Concession',
          icon: Icons.add,
          fullWidth: true,
          onPressed: () => _requestDialog(context, ref),
        ),
        const SizedBox(height: AppSpacing.md),
        listAsync.when(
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
                subtitle:
                    'Tap Request Concession to apply a sibling, RTE, or merit concession.',
              );
            }
            return ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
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
                        '${c.displayTypeName} • $valLabel • ${c.feeHeadName ?? "All Heads"}',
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
      ],
    );
  }
}

class _ConcessionTypesTab extends ConsumerWidget {
  const _ConcessionTypesTab();

  Future<void> _showTypeDialog(
    BuildContext context,
    WidgetRef ref, {
    ConcessionTypeModel? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final orderCtrl = TextEditingController(
      text: '${existing?.displayOrder ?? 10}',
    );
    var isRte = existing?.isRte ?? false;
    var active = existing?.isActive ?? true;
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            existing == null ? 'Add Concession Type' : 'Edit Concession Type',
          ),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: orderCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Display Order'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('RTE Rule (100% Tuition)'),
                  value: isRte,
                  onChanged: (v) => setDlg(() => isRte = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  value: active,
                  onChanged: (v) => setDlg(() => active = v),
                ),
              ],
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
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && context.mounted) {
      try {
        await ref.read(feesRepositoryProvider).saveConcessionType(
              id: existing?.id,
              name: nameCtrl.text.trim(),
              isRte: isRte,
              isActive: active,
              displayOrder: int.tryParse(orderCtrl.text.trim()) ?? 0,
            );
        ref.invalidate(concessionTypesProvider);
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyFeeError(e))),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final typesAsync = ref.watch(concessionTypesProvider);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        AppButton(
          label: 'Add Concession Type',
          icon: Icons.add,
          fullWidth: true,
          onPressed: () => _showTypeDialog(context, ref),
        ),
        const SizedBox(height: AppSpacing.md),
        typesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
            icon: Icons.error_outline,
            title: 'Error',
            subtitle: friendlyFeeError(e),
          ),
          data: (types) => AppCard(
            padding: EdgeInsets.zero,
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: types.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final t = types[i];
                return ListTile(
                  title: Text(t.name),
                  subtitle: Text(
                    [
                      if (t.isRte) 'RTE (100% Tuition)',
                      if (!t.isActive) 'Inactive',
                    ].join(' • '),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _showTypeDialog(context, ref, existing: t),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
