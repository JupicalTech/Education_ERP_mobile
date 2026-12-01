import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/data/user_role.dart';
import '../../auth/providers/auth_providers.dart';
import '../data/class_model.dart';
import '../providers/classes_providers.dart';

class ClassFormScreen extends ConsumerStatefulWidget {
  const ClassFormScreen({super.key, this.classId});

  /// Null for create mode, non-null for edit mode.
  final String? classId;

  @override
  ConsumerState<ClassFormScreen> createState() => _ClassFormScreenState();
}

class _ClassFormScreenState extends ConsumerState<ClassFormScreen> {
  final _classNameCtrl = TextEditingController();
  final _displayOrderCtrl = TextEditingController();
  final _customSectionCtrl = TextEditingController();
  bool _controllersSynced = false;

  static const _quickClasses = [
    'Nursery',
    'LKG',
    'UKG',
    'Class 1',
    'Class 2',
    'Class 3',
    'Class 4',
    'Class 5',
    'Class 6',
    'Class 7',
    'Class 8',
    'Class 9',
    'Class 10',
    'Class 11',
    'Class 12',
  ];

  static const _quickSections = ['A', 'B', 'C', 'D', 'E'];

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(classFormProvider.notifier).initialize(widget.classId);
      if (!mounted) return;
      final formState = ref.read(classFormProvider);
      _syncControllers(formState);
    });
  }

  void _syncControllers(ClassFormState formState) {
    _classNameCtrl.text = formState.className;
    _displayOrderCtrl.text = formState.displayOrder.toString();
    _controllersSynced = true;
  }

  @override
  void dispose() {
    _classNameCtrl.dispose();
    _displayOrderCtrl.dispose();
    _customSectionCtrl.dispose();
    super.dispose();
  }

  void _navigateBack() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else if (context.canPop()) {
      context.pop();
    } else {
      final homeRoute = ref.read(currentProfileProvider).value?.role.homeRoute ??
          UserRole.principal.homeRoute;
      context.go(homeRoute);
    }
  }

  void _handleAddCustomSection() {
    final err = ref
        .read(classFormProvider.notifier)
        .addCustomSection(_customSectionCtrl.text);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text(err),
        ),
      );
      return;
    }
    _customSectionCtrl.clear();
  }

  Future<void> _handleSubmit() async {
    final isEdit = widget.classId != null;
    final ok = await ref.read(classFormProvider.notifier).submit();
    if (!ok || !mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isEdit ? 'Class updated successfully.' : 'Class created successfully.',
        ),
      ),
    );
    _navigateBack();
  }

  @override
  Widget build(BuildContext context) {
    final formState = ref.watch(classFormProvider);
    final existingClasses =
        ref.watch(classesProvider).value ?? const <SchoolClass>[];
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (!_controllersSynced && !formState.isLoading && formState.loadError == null) {
      _syncControllers(formState);
    }

    final existingNames = existingClasses
        .where((c) => c.id != widget.classId)
        .map((c) => c.name.trim().toLowerCase())
        .toSet();

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: formState.isLoading
          ? const LoadingView(message: 'Loading class details...')
          : formState.loadError != null
              ? ErrorView(
                  message: formState.loadError!,
                  onRetry: () => ref
                      .read(classFormProvider.notifier)
                      .initialize(widget.classId),
                )
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  children: [
                    BreadcrumbBar(
                      items: [
                        BreadcrumbItem(
                          label: 'Classes',
                          onTap: formState.isSaving ? null : _navigateBack,
                        ),
                        BreadcrumbItem(
                          label: formState.isEditMode
                              ? 'Edit Class'
                              : 'Add Class',
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                          if (formState.saveError != null) ...[
                            Container(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              decoration: BoxDecoration(
                                color: colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.error_outline,
                                    color: colorScheme.onErrorContainer,
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      formState.saveError!,
                                      style: textTheme.bodyMedium?.copyWith(
                                        color: colorScheme.onErrorContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                          ],

                          // Class Details Card
                          AppCard(
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Class Details',
                                  style: textTheme.titleMedium,
                                ),
                                const SizedBox(height: AppSpacing.md),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final isWide = constraints.maxWidth >= 520;
                                    final nameField = TextFormField(
                                      controller: _classNameCtrl,
                                      enabled: !formState.isSaving,
                                      decoration: const InputDecoration(
                                        labelText: 'Class Name',
                                        hintText: 'e.g. Nursery, Class 1, Grade 10',
                                        prefixIcon: Icon(Icons.class_outlined),
                                      ),
                                      onChanged: ref
                                          .read(classFormProvider.notifier)
                                          .setClassName,
                                    );
                                    final orderField = TextFormField(
                                      controller: _displayOrderCtrl,
                                      enabled: !formState.isSaving,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                      ],
                                      decoration: const InputDecoration(
                                        labelText: 'Display Order',
                                        hintText: '1',
                                        prefixIcon: Icon(Icons.sort),
                                      ),
                                      onChanged: (v) {
                                        final parsed = int.tryParse(v.trim());
                                        if (parsed != null) {
                                          ref
                                              .read(classFormProvider.notifier)
                                              .setDisplayOrder(parsed);
                                        }
                                      },
                                    );

                                    if (isWide) {
                                      return Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(flex: 3, child: nameField),
                                          const SizedBox(width: AppSpacing.md),
                                          Expanded(flex: 1, child: orderField),
                                        ],
                                      );
                                    }
                                    return Column(
                                      children: [
                                        nameField,
                                        const SizedBox(height: AppSpacing.md),
                                        orderField,
                                      ],
                                    );
                                  },
                                ),
                                if (!formState.isEditMode) ...[
                                  const SizedBox(height: AppSpacing.md),
                                  Text(
                                    'Quick Fill (tap to fill)',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Wrap(
                                    spacing: AppSpacing.xs,
                                    runSpacing: AppSpacing.xs,
                                    children: _quickClasses.map((c) {
                                      final alreadyExists = existingNames
                                          .contains(c.toLowerCase());
                                      return ActionChip(
                                        label: Text(c),
                                        visualDensity: VisualDensity.compact,
                                        onPressed:
                                            alreadyExists || formState.isSaving
                                                ? null
                                                : () {
                                                    _classNameCtrl.text = c;
                                                    _classNameCtrl.selection =
                                                        TextSelection.collapsed(
                                                      offset: c.length,
                                                    );
                                                    ref
                                                        .read(
                                                          classFormProvider
                                                              .notifier,
                                                        )
                                                        .setClassName(c);
                                                  },
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),

                          // Sections Card
                          AppCard(
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Sections',
                                        style: textTheme.titleMedium,
                                      ),
                                    ),
                                    StatusChip(
                                      status: StatusType.info,
                                      label:
                                          '${formState.sections.length} selected',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Quick-add standard sections or enter a custom name. You can rename or remove sections below.',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.md),
                                Wrap(
                                  spacing: AppSpacing.xs,
                                  runSpacing: AppSpacing.xs,
                                  children: _quickSections.map((sec) {
                                    final isSelected = formState.sections.any(
                                      (s) =>
                                          s.name.trim().toLowerCase() ==
                                          sec.toLowerCase(),
                                    );
                                    return FilterChip(
                                      label: Text('Section $sec'),
                                      selected: isSelected,
                                      onSelected: formState.isSaving
                                          ? null
                                          : (_) => ref
                                              .read(classFormProvider.notifier)
                                              .toggleQuickSection(sec),
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: AppSpacing.md),
                                Row(
                                  children: [
                                    Expanded(
                                      child: AppTextField(
                                        controller: _customSectionCtrl,
                                        enabled: !formState.isSaving,
                                        label: 'Add Custom Section',
                                        hint: 'e.g. Rose, Lotus, F',
                                        textInputAction: TextInputAction.done,
                                        onFieldSubmitted: (_) =>
                                            _handleAddCustomSection(),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    IconButton.filledTonal(
                                      tooltip: 'Add section',
                                      onPressed: formState.isSaving
                                          ? null
                                          : _handleAddCustomSection,
                                      icon: const Icon(Icons.add),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.lg),
                                if (formState.sections.isEmpty)
                                  Text(
                                    'No sections added yet. At least one section is required.',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.error,
                                    ),
                                  )
                                else
                                  Column(
                                    children: formState.sections.map((sec) {
                                      return Padding(
                                        key: ValueKey(sec.localKey),
                                        padding: const EdgeInsets.only(
                                          bottom: AppSpacing.sm,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: TextFormField(
                                                initialValue: sec.name,
                                                enabled: !formState.isSaving,
                                                decoration: InputDecoration(
                                                  labelText: sec.id == null
                                                      ? 'New Section'
                                                      : 'Section Name',
                                                  prefixIcon: const Icon(
                                                    Icons.meeting_room_outlined,
                                                  ),
                                                  suffix: sec.classTeacherId !=
                                                              null &&
                                                          !sec.clearClassTeacher
                                                      ? TextButton(
                                                          style: TextButton
                                                              .styleFrom(
                                                            visualDensity:
                                                                VisualDensity
                                                                    .compact,
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                              horizontal: 8,
                                                            ),
                                                          ),
                                                          onPressed: formState
                                                                  .isSaving
                                                              ? null
                                                              : () => ref
                                                                  .read(
                                                                    classFormProvider
                                                                        .notifier,
                                                                  )
                                                                  .unassignSectionTeacher(
                                                                    sec.localKey,
                                                                  ),
                                                          child: const Text(
                                                            'Unassign teacher',
                                                          ),
                                                        )
                                                      : null,
                                                ),
                                                onChanged: (v) => ref
                                                    .read(
                                                      classFormProvider
                                                          .notifier,
                                                    )
                                                    .renameSection(
                                                      sec.localKey,
                                                      v,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(
                                              width: AppSpacing.xs,
                                            ),
                                            IconButton(
                                              tooltip: 'Remove section',
                                              icon: Icon(
                                                Icons.close,
                                                color: colorScheme.error,
                                              ),
                                              onPressed: formState.isSaving
                                                  ? null
                                                  : () => ref
                                                      .read(
                                                        classFormProvider
                                                            .notifier,
                                                      )
                                                      .removeSection(
                                                        sec.localKey,
                                                      ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }).toList(),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xl),

                          // Action Buttons
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              AppButton(
                                label: 'Cancel',
                                variant: AppButtonVariant.outlined,
                                onPressed:
                                    formState.isSaving ? null : _navigateBack,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              AppButton(
                                label: formState.isEditMode
                                    ? 'Save Changes'
                                    : 'Create Class',
                                icon: Icons.check,
                                isLoading: formState.isSaving,
                                onPressed: _handleSubmit,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
    );
  }
}
