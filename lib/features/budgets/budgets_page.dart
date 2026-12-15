import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/money.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';

/// 分类预算页：按月查看总预算/分类预算的花费、额度与结转。
class BudgetsPage extends StatefulWidget {
  const BudgetsPage({super.key});

  @override
  State<BudgetsPage> createState() => _BudgetsPageState();
}

/// 已用 / 额度 的进度（0-1 之外的值由调用方自行展示超支）。
double budgetProgressRatio(int spent, int limit) =>
    limit <= 0 ? 0.0 : spent / limit;

/// 是否已超支。
bool budgetIsOver(int spent, int limit) => spent > limit;

class _BudgetsPageState extends State<BudgetsPage> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final budgets = app.budgetsForCurrentBook;
    final currency = app.currentBook.currency;

    return Scaffold(
      appBar: AppBar(
        title: const Text('预算'),
        actions: [
          IconButton(
            tooltip: '添加预算',
            onPressed: () => _openBudgetDialog(context),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openBudgetDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('添加预算'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _buildMonthSwitcher(),
          const SizedBox(height: 4),
          Text(
            '账本：${app.currentBook.name} · 金额均为账本本位币（$currency）',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 12),
          if (budgets.isEmpty)
            _buildEmptyState()
          else ...[
            for (final b in budgets) _budgetCard(context, app, b, currency),
            const SizedBox(height: 12),
            Text(
              '说明：预算统计已排除转账与「不计预算」账单；退款已冲减支出，不再重复扣减。',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMonthSwitcher() {
    return Row(
      children: [
        IconButton(
          tooltip: '上一月',
          onPressed: () => _shiftMonth(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Center(
            child: Text(
              formatMonth(_month),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        IconButton(
          tooltip: '下一月',
          onPressed: () => _shiftMonth(1),
          icon: const Icon(Icons.chevron_right),
        ),
        TextButton(
          onPressed: () {
            final now = DateTime.now();
            setState(() => _month = DateTime(now.year, now.month, 1));
          },
          child: const Text('本月'),
        ),
      ],
    );
  }

  Widget _buildEmptyState() => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
      child: Column(
        children: [
          Icon(Icons.savings_outlined, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          const Text('还没有预算'),
          const SizedBox(height: 6),
          Text(
            '点击右下角「添加预算」，设置总预算或分类预算，控制每月支出。',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ],
      ),
    ),
  );

  Widget _budgetCard(
    BuildContext context,
    AppState app,
    CategoryBudget budget,
    String currency,
  ) {
    final spent = app.budgetSpentCents(budget, _month);
    final limit = app.budgetEffectiveLimitCents(budget, _month);
    final ratio = budgetProgressRatio(spent, limit);
    final over = budgetIsOver(spent, limit);
    final color = over
        ? Theme.of(context).colorScheme.error
        : ratio > 0.8
        ? Colors.orange
        : Colors.green;
    final name = budget.categoryId == null
        ? '总预算'
        : (app.categoryById(budget.categoryId)?.name ?? '已删除分类');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: color.withValues(alpha: 0.15),
                  child: Icon(
                    budget.categoryId == null
                        ? Icons.account_balance_wallet_outlined
                        : Icons.category_outlined,
                    size: 18,
                    color: color,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (budget.rollover)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '结转',
                      style: TextStyle(fontSize: 11, color: Colors.blue),
                    ),
                  ),
                PopupMenuButton<String>(
                  tooltip: '预算菜单',
                  onSelected: (v) {
                    if (v == 'edit') {
                      _openBudgetDialog(context, budget: budget);
                    } else if (v == 'delete') {
                      _confirmDelete(context, budget);
                    }
                  },
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑')),
                    PopupMenuItem(value: 'delete', child: Text('删除')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '已用 ${formatMoney(spent, currency: currency)} / 额度 ${formatMoney(limit, currency: currency)}',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0).toDouble(),
                minHeight: 8,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  '${ratio > 0 ? (ratio * 100).toStringAsFixed(1) : '0.0'}%',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                const Spacer(),
                Text(
                  over
                      ? '超支 ${formatMoney(spent - limit, currency: currency)}'
                      : '剩余 ${formatMoney(limit - spent, currency: currency)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openBudgetDialog(
    BuildContext context, {
    CategoryBudget? budget,
  }) async {
    final app = context.read<AppState>();
    await showDialog<bool>(
      context: context,
      builder: (ctx) => _BudgetEditDialog(app: app, budget: budget),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    CategoryBudget budget,
  ) async {
    final app = context.read<AppState>();
    final name = budget.categoryId == null
        ? '总预算'
        : (app.categoryById(budget.categoryId)?.name ?? '已删除分类');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除预算「$name」'),
        content: const Text('确定删除这条预算吗？删除后不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      app.removeBudget(budget.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已删除预算')));
      }
    }
  }
}

class _BudgetEditDialog extends StatefulWidget {
  const _BudgetEditDialog({required this.app, this.budget});

  final AppState app;
  final CategoryBudget? budget;

  @override
  State<_BudgetEditDialog> createState() => _BudgetEditDialogState();
}

class _BudgetEditDialogState extends State<_BudgetEditDialog> {
  static const String _totalValue = '__total__';

  late final TextEditingController _amountCtrl;
  late String _selected;
  late bool _rollover;
  String? _error;

  bool get _isEditing => widget.budget != null;

  @override
  void initState() {
    super.initState();
    final b = widget.budget;
    _selected = b?.categoryId ?? _totalValue;
    _amountCtrl = TextEditingController(
      text: b == null ? '' : centsToEditable(b.amountCents),
    );
    _rollover = b?.rollover ?? true;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  void _fail(String message) {
    setState(() => _error = message);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final categories = app.topCategories(TxType.expense, includeArchived: true);
    final unknownCategory =
        _selected != _totalValue && categories.every((c) => c.id != _selected);

    return AlertDialog(
      scrollable: true,
      title: Text(_isEditing ? '编辑预算' : '添加预算'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '预算分类'),
              items: [
                const DropdownMenuItem(
                  value: _totalValue,
                  child: Text('总预算（不限定分类）'),
                ),
                for (final c in categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
                if (unknownCategory)
                  DropdownMenuItem(
                    value: _selected,
                    child: const Text('已删除分类'),
                  ),
              ],
              onChanged: (v) => setState(() => _selected = v ?? _selected),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '预算金额',
                prefixText: currencySymbol(app.currentBook.currency),
              ),
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('结转剩余预算'),
              subtitle: const Text('把上一周期的剩余额度带入本月'),
              value: _rollover,
              onChanged: (v) => setState(() => _rollover = v),
            ),
            Text(
              '提示：总预算不能小于各分类预算之和。',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }

  void _save() {
    final app = widget.app;
    final currency = app.currentBook.currency;
    final amount = parseMoneyToCents(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      _fail('请输入大于 0 的预算金额');
      return;
    }
    final categoryId = _selected == _totalValue ? null : _selected;
    final budgets = app.budgetsForCurrentBook;
    final selfId = widget.budget?.id;

    if (categoryId == null) {
      var sum = 0;
      for (final b in budgets) {
        if (b.categoryId != null && b.id != selfId) sum += b.amountCents;
      }
      if (amount < sum) {
        _fail('总预算不能小于各分类预算之和（合计 ${formatMoney(sum, currency: currency)}）');
        return;
      }
    } else {
      final totalBudgets = budgets
          .where((b) => b.categoryId == null && b.id != selfId)
          .toList();
      if (totalBudgets.isNotEmpty) {
        var sum = 0;
        for (final b in budgets) {
          if (b.categoryId != null && b.id != selfId) sum += b.amountCents;
        }
        sum += amount;
        if (sum > totalBudgets.first.amountCents) {
          _fail(
            '各分类预算合计 ${formatMoney(sum, currency: currency)} 超过总预算 ${formatMoney(totalBudgets.first.amountCents, currency: currency)}',
          );
          return;
        }
      }
    }

    try {
      if (selfId != null && widget.budget!.categoryId != categoryId) {
        app.removeBudget(selfId);
      }
      app.setBudget(
        categoryId: categoryId,
        amountCents: amount,
        rollover: _rollover,
      );
      Navigator.pop(context, true);
    } on ArgumentError catch (e) {
      _fail(e.message?.toString() ?? e.toString());
    }
  }
}
