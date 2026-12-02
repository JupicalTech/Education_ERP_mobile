import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../classes/providers/classes_providers.dart';
import '../data/admission_model.dart';
import '../providers/admissions_providers.dart';

class NewEnquiryScreen extends ConsumerStatefulWidget {
  const NewEnquiryScreen({super.key, this.editingEnquiry});

  final AdmissionEnquiry? editingEnquiry;

  @override
  ConsumerState<NewEnquiryScreen> createState() => _NewEnquiryScreenState();
}

class _NewEnquiryScreenState extends ConsumerState<NewEnquiryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _studentCtrl = TextEditingController();
  final _guardianCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _prevSchoolCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String? _applyingClass;
  bool _docsAttached = false;

  bool get _isEditing => widget.editingEnquiry != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editingEnquiry;
    if (editing != null) {
      _studentCtrl.text = editing.studentName;
      _guardianCtrl.text = editing.guardianName;
      _phoneCtrl.text = editing.guardianPhone;
      _prevSchoolCtrl.text =
          editing.previousSchool == 'Not specified' ? '' : editing.previousSchool;
      _noteCtrl.text = editing.followUpNote;
      _applyingClass = editing.applyingForClass;
      _docsAttached = editing.documentsAttached;
    }
  }

  @override
  void dispose() {
    _studentCtrl.dispose();
    _guardianCtrl.dispose();
    _phoneCtrl.dispose();
    _prevSchoolCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final prevSchool = _prevSchoolCtrl.text.trim().isEmpty
        ? 'Not specified'
        : _prevSchoolCtrl.text.trim();
    final note = _noteCtrl.text.trim();

    final selectedClass = _applyingClass ?? '';

    if (_isEditing) {
      await ref.read(admissionsProvider.notifier).updateEnquiry(
            widget.editingEnquiry!.copyWith(
              studentName: _studentCtrl.text.trim(),
              applyingForClass: selectedClass,
              guardianName: _guardianCtrl.text.trim(),
              guardianPhone: _phoneCtrl.text.trim(),
              previousSchool: prevSchool,
              followUpNote: note,
              documentsAttached: _docsAttached,
            ),
          );
    } else {
      await ref.read(admissionsProvider.notifier).addEnquiry(
            studentName: _studentCtrl.text.trim(),
            applyingForClass: selectedClass,
            guardianName: _guardianCtrl.text.trim(),
            guardianPhone: _phoneCtrl.text.trim(),
            previousSchool: prevSchool,
            followUpNote: note,
            documentsAttached: _docsAttached,
          );
    }

    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.green.shade700,
        behavior: SnackBarBehavior.floating,
        content: Row(
          children: [
            const Icon(Icons.check_circle_outline, color: Colors.white),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                _isEditing
                    ? 'Enquiry updated for ${_studentCtrl.text.trim()}'
                    : 'Enquiry added for ${_studentCtrl.text.trim()}',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dbClasses = ref.watch(classesProvider).value ?? const [];
    final classes = <String>{
      for (final c in dbClasses) c.name,
      if (_applyingClass != null && _applyingClass!.isNotEmpty) _applyingClass!,
    }.toList();

    if (_applyingClass == null && classes.isNotEmpty) {
      _applyingClass = classes.first;
    }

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
              BreadcrumbItem(label: _isEditing ? 'Edit Enquiry' : 'New Enquiry'),
            ],
          ),
          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(title: 'Student Details'),
                const SizedBox(height: AppSpacing.sm),
                AppCard(
                  child: Column(
                    children: [
                      AppTextField(
                        controller: _studentCtrl,
                        label: 'Student Full Name',
                        prefixIcon: Icons.person_outline,
                        textInputAction: TextInputAction.next,
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppDropdownField<String>(
                        label: 'Applying for Class',
                        hint: 'Select a class',
                        prefixIcon: Icons.class_outlined,
                        value: classes.contains(_applyingClass)
                            ? _applyingClass
                            : null,
                        items: classes,
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Required' : null,
                        onChanged: (val) {
                          setState(() => _applyingClass = val);
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        controller: _prevSchoolCtrl,
                        label: 'Previous School (optional)',
                        prefixIcon: Icons.school_outlined,
                        textInputAction: TextInputAction.next,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Guardian & Contact'),
                const SizedBox(height: AppSpacing.sm),
                AppCard(
                  child: Column(
                    children: [
                      AppTextField(
                        controller: _guardianCtrl,
                        label: 'Parent / Guardian Name',
                        prefixIcon: Icons.family_restroom_outlined,
                        textInputAction: TextInputAction.next,
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppTextField(
                        controller: _phoneCtrl,
                        label: 'Phone Number',
                        prefixIcon: Icons.phone_outlined,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                const SectionHeader(title: 'Documents & Follow-up'),
                const SizedBox(height: AppSpacing.sm),
                AppCard(
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Documents attached (TC / Birth Cert)',
                        ),
                        value: _docsAttached,
                        onChanged: (v) => setState(() => _docsAttached = v),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AppTextField(
                        controller: _noteCtrl,
                        label: 'Follow-up Note (optional)',
                        prefixIcon: Icons.notes_outlined,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                AppButton(
                  label: _isEditing ? 'Save Changes' : 'Submit Enquiry',
                  icon: _isEditing ? Icons.check : Icons.send_outlined,
                  fullWidth: true,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
