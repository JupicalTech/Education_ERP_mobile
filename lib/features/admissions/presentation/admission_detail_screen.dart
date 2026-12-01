import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../data/admission_model.dart';
import '../providers/admissions_providers.dart';
import 'new_enquiry_screen.dart';

class AdmissionDetailScreen extends ConsumerStatefulWidget {
  const AdmissionDetailScreen({super.key, required this.enquiryId});

  final String enquiryId;

  @override
  ConsumerState<AdmissionDetailScreen> createState() =>
      _AdmissionDetailScreenState();
}

class _AdmissionDetailScreenState extends ConsumerState<AdmissionDetailScreen> {
  late final TextEditingController _noteController;
  bool _noteInitialized = false;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AdmissionEnquiry enquiry,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${enquiry.studentName}?'),
        content: const Text('Remove this admission enquiry?'),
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
    if (confirmed != true || !context.mounted) return;
    await ref.read(admissionsProvider.notifier).deleteEnquiry(enquiry.id);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Enquiry for ${enquiry.studentName} deleted.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enquiriesAsync = ref.watch(admissionsProvider);
    if (enquiriesAsync.isLoading && !enquiriesAsync.hasValue) {
      return Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: const LoadingView(message: 'Loading enquiry...'),
      );
    }
    final enquiries = enquiriesAsync.value ?? const <AdmissionEnquiry>[];
    final enquiry = enquiries.cast<AdmissionEnquiry?>().firstWhere(
      (e) => e?.id == widget.enquiryId,
      orElse: () => null,
    );

    if (enquiry == null) {
      return Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: const EmptyState(
          icon: Icons.search_off_outlined,
          title: 'Record not found',
        ),
      );
    }

    if (!_noteInitialized) {
      _noteController.text = enquiry.followUpNote;
      _noteInitialized = true;
    }

    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final isAdmitted = enquiry.status == LeadStatus.admitted;

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        children: [
          BreadcrumbBar(
            items: [
              BreadcrumbItem(
                label: 'Admissions',
                onTap: () => Navigator.of(context).pop(),
              ),
              BreadcrumbItem(label: enquiry.studentName),
            ],
          ),
          AppCard(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: colorScheme.primaryContainer,
                  child: Text(
                    enquiry.studentName.isNotEmpty
                        ? enquiry.studentName[0].toUpperCase()
                        : '?',
                    style: textTheme.titleLarge?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        enquiry.studentName,
                        style: textTheme.headlineSmall,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Applying for ${enquiry.applyingForClass} • ${enquiry.dateLabel}',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusChip(
                  status: enquiry.status.chipType,
                  label: enquiry.status.label,
                ),
                const SizedBox(width: AppSpacing.xs),
                IconButton(
                  tooltip: 'Edit enquiry',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => NewEnquiryScreen(editingEnquiry: enquiry),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Delete enquiry',
                  icon: Icon(
                    Icons.delete_outline,
                    color: colorScheme.error,
                  ),
                  onPressed: () => _confirmDelete(context, enquiry),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'Applicant & Guardian Details'),
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            child: Column(
              children: [
                _RecordRow(
                  label: 'Enquiry ID',
                  value: enquiry.id.toUpperCase(),
                ),
                const Divider(),
                _RecordRow(
                  label: 'Applying Class',
                  value: enquiry.applyingForClass,
                ),
                const Divider(),
                _RecordRow(
                  label: 'Guardian Name',
                  value: enquiry.guardianName,
                ),
                const Divider(),
                _RecordRow(
                  label: 'Guardian Phone',
                  value: enquiry.guardianPhone,
                ),
                const Divider(),
                _RecordRow(
                  label: 'Previous School',
                  value: enquiry.previousSchool,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'Documents & Verification'),
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              title: const Text('Birth Certificate & Transfer Certificate'),
              subtitle: Text(
                enquiry.documentsAttached
                    ? 'Documents verified and attached'
                    : 'Pending document submission',
              ),
              value: enquiry.documentsAttached,
              onChanged: isAdmitted
                  ? null
                  : (val) => ref
                        .read(admissionsProvider.notifier)
                        .updateDetails(enquiry.id, documentsAttached: val),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'Lead Status & Follow-up'),
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isAdmitted) ...[
                  Text('Current Stage', style: textTheme.labelMedium),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    children: [
                      LeadStatus.newLead,
                      LeadStatus.contacted,
                      LeadStatus.visited,
                    ]
                        .map(
                          (s) => ChoiceChip(
                            selected: enquiry.status == s,
                            label: Text(s.label),
                            onSelected: (_) => ref
                                .read(admissionsProvider.notifier)
                                .updateStatus(enquiry.id, s),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                AppTextField(
                  controller: _noteController,
                  label: 'Follow-up Note',
                  enabled: !isAdmitted,
                ),
                if (!isAdmitted) ...[
                  const SizedBox(height: AppSpacing.md),
                  Align(
                    alignment: Alignment.centerRight,
                    child: AppButton(
                      label: 'Save Note',
                      variant: AppButtonVariant.tonal,
                      onPressed: () {
                        ref
                            .read(admissionsProvider.notifier)
                            .updateDetails(
                              enquiry.id,
                              followUpNote: _noteController.text.trim(),
                            );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Follow-up note updated'),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!isAdmitted) ...[
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: 'Approve & Create Student',
              icon: Icons.how_to_reg_outlined,
              fullWidth: true,
              onPressed: () async {
                await ref
                    .read(admissionsProvider.notifier)
                    .approveAdmission(enquiry);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${enquiry.studentName} admitted and added to Students!',
                      ),
                    ),
                  );
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value, style: textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
