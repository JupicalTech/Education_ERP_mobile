import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../data/fee_model.dart';
import '../data/fees_repository.dart';
import '../providers/fees_providers.dart';

class SchoolSettingsScreen extends ConsumerStatefulWidget {
  const SchoolSettingsScreen({super.key});

  @override
  ConsumerState<SchoolSettingsScreen> createState() =>
      _SchoolSettingsScreenState();
}

class _SchoolSettingsScreenState extends ConsumerState<SchoolSettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();
  final _fineAmtCtrl = TextEditingController();
  final _graceCtrl = TextEditingController();
  final _capCtrl = TextEditingController();

  LateFineType _fineType = LateFineType.none;
  bool _initialized = false;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _footerCtrl.dispose();
    _fineAmtCtrl.dispose();
    _graceCtrl.dispose();
    _capCtrl.dispose();
    super.dispose();
  }

  void _populate(SchoolSettings s) {
    if (_initialized) return;
    _initialized = true;
    _nameCtrl.text = s.schoolName;
    _addrCtrl.text = s.address;
    _phoneCtrl.text = s.phone;
    _emailCtrl.text = s.email;
    _footerCtrl.text = s.receiptFooter;
    _fineType = s.lateFineType;
    _fineAmtCtrl.text = s.lateFineAmount.toStringAsFixed(0);
    _graceCtrl.text = '${s.lateFineGraceDays}';
    _capCtrl.text = s.lateFineMaxCap.toStringAsFixed(0);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final updated = SchoolSettings(
        schoolName: _nameCtrl.text.trim().isEmpty
            ? 'My School'
            : _nameCtrl.text.trim(),
        address: _addrCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        receiptFooter: _footerCtrl.text.trim(),
        lateFineType: _fineType,
        lateFineAmount: double.tryParse(_fineAmtCtrl.text.trim()) ?? 0,
        lateFineGraceDays: int.tryParse(_graceCtrl.text.trim()) ?? 0,
        lateFineMaxCap: double.tryParse(_capCtrl.text.trim()) ?? 0,
      );
      await ref.read(feesRepositoryProvider).updateSchoolSettings(updated);
      ref.invalidate(schoolSettingsProvider);
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('School settings saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyFeeError(e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(schoolSettingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('School & Fine Settings')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          icon: Icons.error_outline,
          title: 'Could not load settings',
          subtitle: friendlyFeeError(e),
        ),
        data: (s) {
          _populate(s);
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              const SectionHeader(title: 'School Details (for Receipts)'),
              const SizedBox(height: AppSpacing.sm),
              AppCard(
                child: Column(
                  children: [
                    AppTextField(controller: _nameCtrl, label: 'School Name'),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(controller: _addrCtrl, label: 'Address'),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(controller: _phoneCtrl, label: 'Phone'),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(controller: _emailCtrl, label: 'Email'),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _footerCtrl,
                      label: 'Receipt Footer',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              const SectionHeader(title: 'Late Fine Rules'),
              const SizedBox(height: AppSpacing.sm),
              AppCard(
                child: Column(
                  children: [
                    DropdownButtonFormField<LateFineType>(
                      initialValue: _fineType,
                      decoration:
                          const InputDecoration(labelText: 'Fine Calculation'),
                      items: LateFineType.values
                          .map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(t.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _fineType = v);
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _fineAmtCtrl,
                      label: 'Fine Amount (₹)',
                      keyboardType: TextInputType.number,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _graceCtrl,
                      label: 'Grace Days',
                      keyboardType: TextInputType.number,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    AppTextField(
                      controller: _capCtrl,
                      label: 'Max Fine Cap (₹, 0 = no cap)',
                      keyboardType: TextInputType.number,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: _saving ? 'Saving...' : 'Save Settings',
                icon: Icons.save_outlined,
                fullWidth: true,
                onPressed: _saving ? null : _save,
              ),
            ],
          );
        },
      ),
    );
  }
}
