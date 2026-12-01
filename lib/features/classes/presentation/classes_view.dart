import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/data/user_role.dart';
import '../../auth/providers/auth_providers.dart';
import '../data/class_model.dart';
import '../providers/classes_providers.dart';

class ClassesView extends ConsumerWidget {
  const ClassesView({super.key});

  String _homeRoute(WidgetRef ref) {
    return ref.read(currentProfileProvider).value?.role.homeRoute ??
        UserRole.principal.homeRoute;
  }

  void _openCreateClass(BuildContext context, WidgetRef ref) {
    context.push('${_homeRoute(ref)}/classes/new');
  }

  void _openEditClass(
    BuildContext context,
    WidgetRef ref,
    SchoolClass schoolClass,
  ) {
    context.push('${_homeRoute(ref)}/classes/${schoolClass.id}/edit');
  }

  Future<void> _confirmDeleteClass(
    BuildContext context,
    WidgetRef ref,
    SchoolClass schoolClass,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${schoolClass.name}?'),
        content: const Text(
          'This will remove the class and its sections if no students, attendance, teachers, or fee structures are linked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      await ref.read(classesProvider.notifier).deleteClass(schoolClass.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${schoolClass.name} deleted.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text('$e'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classesAsync = ref.watch(classesProvider);
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return classesAsync.when(
      loading: () => const LoadingView(message: 'Loading classes...'),
      error: (e, _) => ErrorView(
        message: 'Could not load classes: $e',
        onRetry: () => ref.invalidate(classesProvider),
      ),
      data: (classes) {
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Classes & Sections', style: textTheme.titleLarge),
                      const SizedBox(height: 2),
                      Text(
                        '${classes.length} classes configured',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                AppButton(
                  label: 'Add Classes',
                  icon: Icons.add,
                  onPressed: () => _openCreateClass(context, ref),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (classes.isEmpty)
              EmptyState(
                icon: Icons.class_outlined,
                title: 'No classes yet',
                subtitle: 'Add your first class and sections to get started.',
                actionLabel: 'Add Classes',
                onAction: () => _openCreateClass(context, ref),
              )
            else
              ...classes.map(
                (schoolClass) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: AppCard(
                    onTap: () => _openEditClass(context, ref, schoolClass),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Text(
                                    schoolClass.name,
                                    style: textTheme.titleMedium,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  StatusChip(
                                    status: StatusType.info,
                                    label:
                                        '${schoolClass.sections.length} sections',
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Edit class',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () =>
                                  _openEditClass(context, ref, schoolClass),
                            ),
                            IconButton(
                              tooltip: 'Delete class',
                              icon: Icon(
                                Icons.delete_outline,
                                color: colorScheme.error,
                              ),
                              onPressed: () =>
                                  _confirmDeleteClass(context, ref, schoolClass),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: schoolClass.sections
                              .map(
                                (sec) => Chip(
                                  label: Text('Section ${sec.name}'),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
