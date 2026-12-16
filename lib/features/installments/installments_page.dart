import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/installment_calculator.dart';
import '../../state/app_state.dart';
import '../../widgets/pickers.dart';

/// 分期计划页：消费分期 / 账单分期。
class InstallmentsPage extends StatelessWidget {
  const InstallmentsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final active = app.activeInstallmentPlans;
    final archived =
        app.data.installmentPlans
            .where((p) => p.bookId == app.currentBookId && p.isArchived)
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return Scaffold(
      appBar: AppBar(
        title: const Text('分期计划'),
        actions: [
          TextButton.icon(
            onPressed: () => _showInstallmentForm(context),
            icon: const Icon(Icons.add),
            label: const Text('新增分期'),
          ),
        ],
      ),
      body: active.isEmpty && archived.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.credit_score,
                    size: 56,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 12),
                  const Text('还没有分期计划'),
                  const SizedBox(height: 4),
                  Text(
                    '点击右上角「新增分期」创建',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                if (active.isNotEmpty) ...[
                  _SectionLabel(text: '进行中（${active.length}）'),
                  const SizedBox(height: 6),
                  ...active.map((p) => _InstallmentCard(plan: p)),
                ],
                if (archived.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _SectionLabel(text: '已归档（${archived.length}）'),
                  const SizedBox(height: 6),
                  ...archived.map((p) => _InstallmentCard(plan: p)),
                ],
              ],
            ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _InstallmentCard extends StatelessWidget {
  const _InstallmentCard({required this.plan});

  final InstallmentPlan plan;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final currency =
        app.bookById(plan.bookId)?.currency ?? app.currentBook.currency;
    final periods = app.periodsForPlan(plan.id);
    final posted = periods.where((p) => p.isPosted).length;
    final totalInterest = totalInterestCents(plan);
    final perPeriod = periods.isEmpty ? 0 : periods.first.amountCents;
    final accountName = app.accountById(plan.accountId)?.name ?? '账户已删除';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openDetail(context, plan.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  child: const Icon(Icons.credit_score, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              plan.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          _badge(context, plan.type.label, kTransferColor),
                          if (plan.isArchived)
                            _badge(context, '已归档', scheme.outline),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '账户：$accountName · 本金 ${formatMoney(plan.principalCents, currency: currency)} · ${plan.totalPeriods} 期 · 已入账 $posted 期',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        '每期 ${formatMoney(perPeriod, currency: currency)} · 总利息 ${formatMoney(totalInterest, currency: currency)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: plan.totalPeriods <= 0
                              ? 0
                              : (posted / plan.totalPeriods).clamp(0.0, 1.0),
                          minHeight: 5,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '分期操作',
                  onSelected: (v) => _onMenu(context, v),
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(value: 'next', child: Text('入账下一期')),
                    PopupMenuItem(
                      value: 'archive',
                      child: Text(plan.isArchived ? '取消归档' : '归档'),
                    ),
                    const PopupMenuItem(value: 'delete', child: Text('删除计划')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(BuildContext context, String text, Color color) {
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: color)),
    );
  }

  void _onMenu(BuildContext context, String value) {
    final app = context.read<AppState>();
    switch (value) {
      case 'next':
        if (plan.isArchived) {
          _snack(context, '已归档的分期计划不能入账，请先取消归档');
          return;
        }
        final hasNext = app.periodsForPlan(plan.id).any((p) => !p.isPosted);
        if (!hasNext) {
          _snack(context, '没有待入账的期数');
          return;
        }
        try {
          app.postNextInstallmentPeriod(plan.id);
          _snack(context, '已入账下一期');
        } on ArgumentError catch (e) {
          _snack(context, e.message?.toString() ?? '入账失败');
        }
        break;
      case 'archive':
        app.archiveInstallmentPlan(plan.id, !plan.isArchived);
        _snack(context, plan.isArchived ? '已取消归档' : '已归档');
        break;
      case 'delete':
        _confirmDelete(context);
        break;
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除分期计划'),
        content: Text('确定删除「${plan.name}」吗？是否同时删除已生成的分期账单？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('keep'),
            child: const Text('保留账单'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('delete'),
            child: const Text('同时删除账单'),
          ),
        ],
      ),
    );
    if (mode == null || !context.mounted) return;
    context.read<AppState>().deleteInstallmentPlan(
      plan.id,
      deleteTransactions: mode == 'delete',
    );
    _snack(context, mode == 'delete' ? '已删除计划及已生成账单' : '已删除计划，已生成账单已保留');
  }

  Future<void> _openDetail(BuildContext context, String planId) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _InstallmentDetailSheet(planId: planId),
    );
  }
}

class _InstallmentDetailSheet extends StatelessWidget {
  const _InstallmentDetailSheet({required this.planId});

  final String planId;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    InstallmentPlan? plan;
    for (final p in app.data.installmentPlans) {
      if (p.id == planId) {
        plan = p;
        break;
      }
    }
    if (plan == null) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('分期计划不存在或已删除')),
        ),
      );
    }
    final p = plan;
    final periods = app.periodsForPlan(planId);
    final posted = periods.where((x) => x.isPosted).length;
    final totalInterest = totalInterestCents(p);
    final currency =
        app.bookById(p.bookId)?.currency ?? app.currentBook.currency;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  '${p.type.label} · 本金 ${formatMoney(p.principalCents, currency: currency)} · ${p.totalPeriods} 期 · 已入账 $posted 期 · 总利息 ${formatMoney(totalInterest, currency: currency)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: periods.isEmpty
                ? const Center(child: Text('暂无期数'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                    itemCount: periods.length,
                    itemBuilder: (ctx, i) => _PeriodRow(
                      plan: p,
                      period: periods[i],
                      currency: currency,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _PeriodRow extends StatelessWidget {
  const _PeriodRow({
    required this.plan,
    required this.period,
    required this.currency,
  });

  final InstallmentPlan plan;
  final InstallmentPeriod period;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dt = DateTime.fromMillisecondsSinceEpoch(period.dueDateMs);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: period.isPosted
                ? scheme.primary
                : scheme.outlineVariant,
            foregroundColor: period.isPosted
                ? scheme.onPrimary
                : scheme.onSurfaceVariant,
            child: Text(
              '${period.periodNo}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '第 ${period.periodNo} 期 · ${formatDate(dt)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '本金 ${formatMoney(period.principalPartCents, currency: currency)} + 利息 ${formatMoney(period.interestPartCents, currency: currency)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatMoney(period.amountCents, currency: currency)),
              if (period.isPosted)
                Text(
                  '已入账',
                  style: TextStyle(fontSize: 12, color: scheme.primary),
                )
              else if (plan.isArchived)
                Text(
                  '已归档',
                  style: TextStyle(fontSize: 12, color: scheme.outline),
                )
              else
                TextButton(
                  onPressed: () {
                    try {
                      context.read<AppState>().postInstallmentPeriod(
                        plan.id,
                        period.id,
                      );
                      _snack(context, '已入账第 ${period.periodNo} 期');
                    } on ArgumentError catch (e) {
                      _snack(context, e.message?.toString() ?? '入账失败');
                    }
                  },
                  child: const Text('入账本期'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _showInstallmentForm(BuildContext context) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => const _InstallmentFormDialog(),
  );
  if (saved == true && context.mounted) {
    _snack(context, '已创建分期计划');
  }
}

enum _InterestMode { rate, fee }

class _InstallmentFormDialog extends StatefulWidget {
  const _InstallmentFormDialog();

  @override
  State<_InstallmentFormDialog> createState() => _InstallmentFormDialogState();
}

class _InstallmentFormDialogState extends State<_InstallmentFormDialog> {
  final _nameCtrl = TextEditingController();
  final _principalCtrl = TextEditingController();
  final _periodsCtrl = TextEditingController(text: '12');
  final _rateCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  InstallmentType _type = InstallmentType.consumer;
  _InterestMode _mode = _InterestMode.rate;
  String? _accountId;
  String? _settleAccountId;
  String? _categoryId;
  DateTime _startDate = DateTime.now();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _principalCtrl.dispose();
    _periodsCtrl.dispose();
    _rateCtrl.dispose();
    _feeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAccount({required bool settle}) async {
    final res = await pickAccountSheet(
      context,
      selectedId: settle ? _settleAccountId : _accountId,
      title: settle ? '选择还款账户' : '选择信用账户',
    );
    if (res == null || !mounted) return;
    setState(() {
      if (settle) {
        _settleAccountId = res.id;
      } else {
        _accountId = res.id;
      }
    });
  }

  Future<void> _pickCategory() async {
    final res = await pickCategorySheet(
      context,
      TxType.expense,
      selectedTopId: _categoryId,
    );
    if (res == null || !mounted) return;
    setState(() => _categoryId = res.top?.id);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _startDate = picked);
  }

  void _save() {
    final app = context.read<AppState>();
    final principal = parseMoneyToCents(_principalCtrl.text);
    if (principal == null || principal <= 0) {
      _snack(context, '请输入有效的分期本金');
      return;
    }
    final periods = int.tryParse(_periodsCtrl.text.trim());
    if (periods == null || periods <= 0) {
      _snack(context, '期数必须大于 0');
      return;
    }
    var annualRate = 0.0;
    var feeTotalCents = 0;
    if (_mode == _InterestMode.rate) {
      final pct = double.tryParse(_rateCtrl.text.trim().replaceAll('%', ''));
      if (pct == null || pct < 0) {
        _snack(context, '请输入有效的年化利率');
        return;
      }
      annualRate = pct / 100.0;
    } else {
      final fee = parseMoneyToCents(_feeCtrl.text);
      if (fee == null || fee < 0) {
        _snack(context, '请输入有效的总手续费');
        return;
      }
      feeTotalCents = fee;
    }
    try {
      app.createInstallmentPlan(
        name: _nameCtrl.text.trim(),
        type: _type,
        accountId: _accountId ?? '',
        settleAccountId: _type == InstallmentType.bill
            ? _settleAccountId
            : null,
        categoryId: _categoryId,
        principalCents: principal,
        totalPeriods: periods,
        annualRate: annualRate,
        feeTotalCents: feeTotalCents,
        startDateMs: _startDate.millisecondsSinceEpoch,
        billingDay: _startDate.day,
        note: _noteCtrl.text.trim(),
      );
      Navigator.of(context).pop(true);
    } on ArgumentError catch (e) {
      _snack(context, e.message?.toString() ?? '创建失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final account = app.accountById(_accountId);
    final settle = app.accountById(_settleAccountId);
    final cat = app.categoryById(_categoryId);

    return AlertDialog(
      title: const Text('新增分期'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<InstallmentType>(
                segments: const [
                  ButtonSegment(
                    value: InstallmentType.consumer,
                    label: Text('消费分期'),
                  ),
                  ButtonSegment(
                    value: InstallmentType.bill,
                    label: Text('账单分期'),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              const SizedBox(height: 8),
              _PickerField(
                label: '信用账户',
                value: account?.name ?? '未选择',
                onTap: () => _pickAccount(settle: false),
              ),
              if (_type == InstallmentType.bill) ...[
                const SizedBox(height: 8),
                _PickerField(
                  label: '还款账户',
                  value: settle?.name ?? '未选择',
                  onTap: () => _pickAccount(settle: true),
                ),
              ],
              const SizedBox(height: 8),
              _PickerField(
                label: '分类',
                value: cat?.name ?? '未选择（可选）',
                onTap: _pickCategory,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _principalCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '本金（元）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _periodsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '期数'),
              ),
              const SizedBox(height: 8),
              SegmentedButton<_InterestMode>(
                segments: const [
                  ButtonSegment(
                    value: _InterestMode.rate,
                    label: Text('按年化利率'),
                  ),
                  ButtonSegment(value: _InterestMode.fee, label: Text('按总手续费')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(height: 8),
              if (_mode == _InterestMode.rate)
                TextField(
                  controller: _rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '年化利率（%）',
                    hintText: '例如 12 表示年化 12%',
                  ),
                )
              else
                TextField(
                  controller: _feeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: '总手续费（元）'),
                ),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pickDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '首期日期',
                    suffixIcon: Icon(Icons.calendar_today, size: 18),
                  ),
                  child: Text(formatDate(_startDate)),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: '备注'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('创建')),
      ],
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.chevron_right),
        ),
        child: Text(
          value,
          style: TextStyle(
            color: value.startsWith('未') ? scheme.onSurfaceVariant : null,
          ),
        ),
      ),
    );
  }
}
