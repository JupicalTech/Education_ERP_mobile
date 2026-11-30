import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../data/fee_model.dart';
import '../data/fees_repository.dart';
import '../data/indian_currency.dart';
import '../providers/fees_providers.dart';

class FeeReportsScreen extends ConsumerStatefulWidget {
  const FeeReportsScreen({super.key});

  @override
  ConsumerState<FeeReportsScreen> createState() => _FeeReportsScreenState();
}

class _FeeReportsScreenState extends ConsumerState<FeeReportsScreen>
    with SingleTickerProviderStateMixin {
  static final _dateFmt = DateFormat('dd MMM yyyy');
  late final TabController _tabCtrl;

  DateTime _dailyDate = DateTime.now();
  DailyCollectionReport? _daily;
  bool _loadingDaily = true;
  String? _dailyErr;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  HeadWiseCollectionReport? _range;
  bool _loadingRange = true;
  String? _rangeErr;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadDaily();
    _loadRange();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDaily() async {
    setState(() {
      _loadingDaily = true;
      _dailyErr = null;
    });
    try {
      final res =
          await ref.read(feesRepositoryProvider).fetchDailyCollection(_dailyDate);
      if (mounted) {
        setState(() {
          _daily = res;
          _loadingDaily = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _dailyErr = friendlyFeeError(e);
          _loadingDaily = false;
        });
      }
    }
  }

  Future<void> _loadRange() async {
    setState(() {
      _loadingRange = true;
      _rangeErr = null;
    });
    try {
      final res = await ref
          .read(feesRepositoryProvider)
          .fetchCollectionReport(from: _from, to: _to);
      if (mounted) {
        setState(() {
          _range = res;
          _loadingRange = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _rangeErr = friendlyFeeError(e);
          _loadingRange = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fee Reports'),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: const [
            Tab(text: 'Daily Collection'),
            Tab(text: 'Head-wise Report'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _buildDailyTab(),
          _buildRangeTab(),
        ],
      ),
    );
  }

  Widget _buildDailyTab() {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        AppCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Selected Date'),
            subtitle: Text(_dateFmt.format(_dailyDate)),
            trailing: const Icon(Icons.calendar_today_outlined),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _dailyDate,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
              );
              if (picked != null) {
                _dailyDate = picked;
                _loadDaily();
              }
            },
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (_loadingDaily)
          const Center(child: CircularProgressIndicator())
        else if (_dailyErr != null)
          EmptyState(
            icon: Icons.error_outline,
            title: 'Error',
            subtitle: _dailyErr!,
          )
        else if (_daily != null) ...[
          Row(
            children: [
              Expanded(
                child: StatCard(
                  icon: Icons.payments_outlined,
                  value: formatInr(_daily!.totalAmount),
                  label: 'Total Collected',
                  tone: StatTone.success,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: StatCard(
                  icon: Icons.receipt_outlined,
                  value: '${_daily!.receiptCount}',
                  label: 'Receipts',
                  tone: StatTone.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'By Payment Mode'),
          const SizedBox(height: AppSpacing.sm),
          if (_daily!.byMode.isEmpty)
            const AppCard(child: Text('No collections on this date.'))
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < _daily!.byMode.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(_daily!.byMode[i].mode.label),
                      subtitle: Text('${_daily!.byMode[i].count} receipt(s)'),
                      trailing: Text(
                        formatInr(_daily!.byMode[i].amount),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'By Collector'),
          const SizedBox(height: AppSpacing.sm),
          if (_daily!.byCollector.isEmpty)
            const AppCard(child: Text('No collector data.'))
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < _daily!.byCollector.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(_daily!.byCollector[i].collectorName),
                      subtitle:
                          Text('${_daily!.byCollector[i].count} receipt(s)'),
                      trailing: Text(
                        formatInr(_daily!.byCollector[i].amount),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildRangeTab() {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Row(
          children: [
            Expanded(
              child: AppCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('From'),
                  subtitle: Text(_dateFmt.format(_from)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _from,
                      firstDate: DateTime(2020),
                      lastDate: _to,
                    );
                    if (picked != null) {
                      _from = picked;
                      _loadRange();
                    }
                  },
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: AppCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('To'),
                  subtitle: Text(_dateFmt.format(_to)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _to,
                      firstDate: _from,
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) {
                      _to = picked;
                      _loadRange();
                    }
                  },
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (_loadingRange)
          const Center(child: CircularProgressIndicator())
        else if (_rangeErr != null)
          EmptyState(
            icon: Icons.error_outline,
            title: 'Error',
            subtitle: _rangeErr!,
          )
        else if (_range != null) ...[
          Row(
            children: [
              Expanded(
                child: StatCard(
                  icon: Icons.payments_outlined,
                  value: formatInr(_range!.totalCollected),
                  label: 'Total Collected',
                  tone: StatTone.success,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: StatCard(
                  icon: Icons.warning_amber_outlined,
                  value: formatInr(_range!.totalFine),
                  label: 'Late Fine Collected',
                  tone: StatTone.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'Head-wise Breakdown'),
          const SizedBox(height: AppSpacing.sm),
          if (_range!.byHead.isEmpty)
            const AppCard(child: Text('No collections in this date range.'))
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < _range!.byHead.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(_range!.byHead[i].feeHeadName),
                      subtitle: _range!.byHead[i].fineCollected > 0
                          ? Text(
                              'Fine: ${formatInr(_range!.byHead[i].fineCollected)}',
                            )
                          : null,
                      trailing: Text(
                        formatInr(_range!.byHead[i].amountCollected),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }
}
