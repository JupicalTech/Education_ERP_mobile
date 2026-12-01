import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../academic_years/providers/academic_years_providers.dart';
import '../../classes/providers/classes_providers.dart';
import '../data/fee_model.dart';
import '../data/fees_repository.dart';
import '../data/indian_currency.dart';
import '../providers/fees_providers.dart';

class FeeSetupScreen extends ConsumerStatefulWidget {
  const FeeSetupScreen({super.key});

  @override
  ConsumerState<FeeSetupScreen> createState() => _FeeSetupScreenState();
}

class _FeeSetupScreenState extends ConsumerState<FeeSetupScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fee Setup'),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: const [
            Tab(text: 'Fee Structures'),
            Tab(text: 'Fee Heads'),
            Tab(text: 'Transport Routes'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: const [
          _FeeStructuresTab(),
          _FeeHeadsTab(),
          _TransportRoutesTab(),
        ],
      ),
    );
  }
}

class _FeeStructuresTab extends ConsumerStatefulWidget {
  const _FeeStructuresTab();

  @override
  ConsumerState<_FeeStructuresTab> createState() => _FeeStructuresTabState();
}

class _FeeStructuresTabState extends ConsumerState<_FeeStructuresTab>
    with AutomaticKeepAliveClientMixin {
  String? _yearId;
  String? _classId;
  List<FeeStructureItem> _items = [];
  bool _loading = false;
  bool _saving = false;
  bool _initialLoaded = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  bool get wantKeepAlive => true;

  Future<void> _loadStructure() async {
    if (_yearId == null || _classId == null) return;
    setState(() => _loading = true);
    try {
      final loaded = await ref
          .read(feesRepositoryProvider)
          .fetchFeeStructureItems(academicYearId: _yearId!, classId: _classId!);
      if (mounted) {
        setState(() {
          _items = loaded;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyFeeError(e))),
        );
      }
    }
  }

  Future<void> _addOrEditItemDialog(
    List<FeeHead> heads, {
    FeeStructureItem? existing,
    int? editIndex,
  }) async {
    final activeHeads = heads
        .where(
          (h) =>
              h.isActive &&
              (existing?.feeHeadId == h.id ||
                  !_items.any((i) => i.feeHeadId == h.id)),
        )
        .toList();
    if (activeHeads.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All active fee heads are already added')),
      );
      return;
    }

    var selectedHead = existing != null
        ? activeHeads.firstWhere(
            (h) => h.id == existing.feeHeadId,
            orElse: () => activeHeads.first,
          )
        : activeHeads.first;
    var freq = existing?.frequency ?? FeeFrequency.monthly;
    final amtCtrl = TextEditingController(
      text: existing != null ? existing.amount.toStringAsFixed(0) : '',
    );
    final dayCtrl = TextEditingController(
      text: '${existing?.dueDay ?? 10}',
    );
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Add Fee Item' : 'Edit Fee Item'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<FeeHead>(
                  initialValue: selectedHead,
                  decoration: const InputDecoration(labelText: 'Fee Head'),
                  items: activeHeads
                      .map((h) => DropdownMenuItem(value: h, child: Text(h.name)))
                      .toList(),
                  onChanged: existing != null
                      ? null
                      : (v) {
                          if (v != null) setDlg(() => selectedHead = v);
                        },
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: amtCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Amount (₹)'),
                  validator: (v) {
                    final n = double.tryParse(v?.trim() ?? '');
                    return (n == null || n < 0) ? 'Enter valid amount' : null;
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<FeeFrequency>(
                  initialValue: freq,
                  decoration: const InputDecoration(labelText: 'Frequency'),
                  items: FeeFrequency.values
                      .map((f) => DropdownMenuItem(value: f, child: Text(f.label)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => freq = v);
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: dayCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Due Day of Month (1–28)',
                  ),
                  validator: (v) {
                    final n = int.tryParse(v?.trim() ?? '');
                    return (n == null || n < 1 || n > 28) ? '1 to 28' : null;
                  },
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
              child: Text(existing == null ? 'Add' : 'Update'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final updatedItem = FeeStructureItem(
        id: existing?.id,
        feeHeadId: selectedHead.id,
        feeHeadName: selectedHead.name,
        amount: double.parse(amtCtrl.text.trim()),
        frequency: freq,
        dueDay: int.parse(dayCtrl.text.trim()),
      );
      setState(() {
        if (editIndex != null) {
          _items = [
            for (var i = 0; i < _items.length; i++)
              if (i == editIndex) updatedItem else _items[i],
          ];
        } else {
          _items = [..._items, updatedItem];
        }
      });
    }
  }

  Future<void> _saveStructure() async {
    if (_yearId == null || _classId == null) return;
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      await ref.read(feesRepositoryProvider).saveFeeStructure(
            academicYearId: _yearId!,
            classId: _classId!,
            items: _items,
          );
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = 'Fee structure saved successfully.';
          _statusIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = friendlyFeeError(e);
          _statusIsError = true;
        });
      }
    }
  }

  Future<void> _deleteStructure() async {
    if (_yearId == null || _classId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Fee Structure?'),
        content: const Text(
          'This will remove this class fee structure and any unpaid generated dues for the selected academic year. Paid fee records are protected.',
        ),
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
    if (confirmed != true || !mounted) return;

    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      await ref.read(feesRepositoryProvider).deleteFeeStructure(
            academicYearId: _yearId!,
            classId: _classId!,
          );
      ref.invalidate(dueListProvider);
      ref.invalidate(feesDashboardStatsProvider);
      if (mounted) {
        setState(() {
          _items = const [];
          _saving = false;
          _statusMessage = 'Fee structure deleted.';
          _statusIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = friendlyFeeError(e);
          _statusIsError = true;
        });
      }
    }
  }

  Future<void> _generateForClass() async {
    if (_classId == null) return;
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      final count =
          await ref.read(feesRepositoryProvider).generateClassFees(_classId!);
      ref.invalidate(dueListProvider);
      ref.invalidate(feesDashboardStatsProvider);
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = 'Generated $count new fee installment(s).';
          _statusIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = friendlyFeeError(e);
          _statusIsError = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final years = ref.watch(academicYearsProvider).value ?? const [];
    final classes = ref.watch(classesProvider).value ?? const [];
    final heads = ref.watch(feeHeadsProvider).value ?? const [];

    if (_yearId == null && years.isNotEmpty) {
      _yearId = (years.where((y) => y.isCurrent).firstOrNull ?? years.first).id;
    }
    if (_classId == null && classes.isNotEmpty) {
      _classId = classes.first.id;
    }
    if (!_initialLoaded && _yearId != null && _classId != null) {
      _initialLoaded = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadStructure());
    }

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _yearId,
                decoration: const InputDecoration(labelText: 'Academic Year'),
                items: years
                    .map((y) => DropdownMenuItem(value: y.id, child: Text(y.name)))
                    .toList(),
                onChanged: (v) {
                  setState(() => _yearId = v);
                  _loadStructure();
                },
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _classId,
                decoration: const InputDecoration(labelText: 'Class'),
                items: classes
                    .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                    .toList(),
                onChanged: (v) {
                  setState(() => _classId = v);
                  _loadStructure();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: SectionHeader(title: 'Structure Items'),
            ),
            TextButton.icon(
              onPressed: () => _addOrEditItemDialog(heads),
              icon: const Icon(Icons.add),
              label: const Text('Add Head'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_items.isEmpty)
          const EmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: 'No fee items configured',
            subtitle: 'Tap "Add Head" to define fees for this class.',
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _items.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final item = _items[i];
                return ListTile(
                  title: Text(item.feeHeadName),
                  subtitle: Text('${item.frequency.label} • Due day ${item.dueDay}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatInr(item.amount),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _addOrEditItemDialog(
                          heads,
                          existing: item,
                          editIndex: i,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => setState(() => _items.removeAt(i)),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        if (_statusMessage != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: _statusIsError
                  ? Theme.of(context).colorScheme.errorContainer
                  : Colors.green.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _statusIsError
                    ? Theme.of(context).colorScheme.error
                    : Colors.green.shade400,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _statusIsError
                      ? Icons.error_outline
                      : Icons.check_circle_outline,
                  color: _statusIsError
                      ? Theme.of(context).colorScheme.error
                      : Colors.green.shade800,
                  size: 18,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: _statusIsError
                          ? Theme.of(context).colorScheme.onErrorContainer
                          : Colors.green.shade900,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: _saving ? 'Saving...' : 'Save Structure',
                icon: Icons.save_outlined,
                onPressed: _saving ? null : _saveStructure,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: AppButton(
                label: 'Generate Class Fees',
                icon: Icons.auto_awesome_outlined,
                onPressed: _saving ? null : _generateForClass,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            IconButton(
              tooltip: 'Delete fee structure',
              icon: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              onPressed: _saving ? null : _deleteStructure,
            ),
          ],
        ),
      ],
    );
  }
}

class _FeeHeadsTab extends ConsumerWidget {
  const _FeeHeadsTab();

  Future<void> _showHeadDialog(
    BuildContext context,
    WidgetRef ref, {
    FeeHead? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final orderCtrl = TextEditingController(
      text: '${existing?.displayOrder ?? 10}',
    );
    var refundable = existing?.isRefundable ?? false;
    var active = existing?.isActive ?? true;
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'Add Fee Head' : 'Edit Fee Head'),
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
                  title: const Text('Refundable (Caution Deposit)'),
                  value: refundable,
                  onChanged: (v) => setDlg(() => refundable = v),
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
        await ref.read(feesRepositoryProvider).saveFeeHead(
              id: existing?.id,
              name: nameCtrl.text.trim(),
              isRefundable: refundable,
              isActive: active,
              displayOrder: int.tryParse(orderCtrl.text.trim()) ?? 0,
            );
        ref.invalidate(feeHeadsProvider);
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
    final headsAsync = ref.watch(feeHeadsProvider);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        AppButton(
          label: 'Add Fee Head',
          icon: Icons.add,
          fullWidth: true,
          onPressed: () => _showHeadDialog(context, ref),
        ),
        const SizedBox(height: AppSpacing.md),
        headsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
            icon: Icons.error_outline,
            title: 'Error',
            subtitle: friendlyFeeError(e),
          ),
          data: (heads) => AppCard(
            padding: EdgeInsets.zero,
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: heads.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final h = heads[i];
                return ListTile(
                  title: Text(h.name),
                  subtitle: Text(
                    [
                      if (h.isRefundable) 'Refundable',
                      if (!h.isActive) 'Inactive',
                    ].join(' • '),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _showHeadDialog(context, ref, existing: h),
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

class _TransportRoutesTab extends ConsumerWidget {
  const _TransportRoutesTab();

  Future<void> _showRouteDialog(
    BuildContext context,
    WidgetRef ref, {
    TransportRoute? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final feeCtrl = TextEditingController(
      text: existing != null ? existing.monthlyFee.toStringAsFixed(0) : '',
    );
    var active = existing?.isActive ?? true;
    final formKey = GlobalKey<FormState>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            existing == null ? 'Add Transport Route' : 'Edit Transport Route',
          ),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Route Name'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: feeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Monthly Fee (₹)'),
                  validator: (v) {
                    final n = double.tryParse(v?.trim() ?? '');
                    return (n == null || n < 0) ? 'Invalid amount' : null;
                  },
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
        await ref.read(feesRepositoryProvider).saveTransportRoute(
              id: existing?.id,
              name: nameCtrl.text.trim(),
              monthlyFee: double.parse(feeCtrl.text.trim()),
              isActive: active,
            );
        ref.invalidate(transportRoutesProvider);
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
    final routesAsync = ref.watch(transportRoutesProvider);
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        AppButton(
          label: 'Add Transport Route',
          icon: Icons.add,
          fullWidth: true,
          onPressed: () => _showRouteDialog(context, ref),
        ),
        const SizedBox(height: AppSpacing.md),
        routesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
            icon: Icons.error_outline,
            title: 'Error',
            subtitle: friendlyFeeError(e),
          ),
          data: (routes) {
            if (routes.isEmpty) {
              return const EmptyState(
                icon: Icons.directions_bus_outlined,
                title: 'No transport routes',
                subtitle: 'Add bus routes and monthly fees here.',
              );
            }
            return AppCard(
              padding: EdgeInsets.zero,
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: routes.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final r = routes[i];
                  return ListTile(
                    title: Text(r.name),
                    subtitle: Text('${formatInr(r.monthlyFee)} / month'),
                    trailing: IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () =>
                          _showRouteDialog(context, ref, existing: r),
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
