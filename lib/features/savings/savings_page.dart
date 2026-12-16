import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/money.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../widgets/pickers.dart';

/// 存钱打卡页。
class SavingsPage extends StatelessWidget {
  const SavingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final goals = app.savingsGoalsForCurrentBook;

    return Scaffold(
      appBar: AppBar(
        title: const Text('存钱打卡'),
        actions: [
          TextButton.icon(
            onPressed: () => _showGoalDialog(context),
            icon: const Icon(Icons.add),
            label: const Text('新增计划'),
          ),
        ],
      ),
      body: goals.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.savings_outlined,
                    size: 56,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 12),
                  const Text('还没有存钱打卡计划'),
                  const SizedBox(height: 4),
                  Text(
                    '点击右上角「新增计划」创建',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              itemCount: goals.length,
              itemBuilder: (ctx, i) => _SavingsGoalCard(goal: goals[i]),
            ),
    );
  }
}

class _SavingsGoalCard extends StatelessWidget {
  const _SavingsGoalCard({required this.goal});

  final SavingsGoal goal;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final saved = app.savedCentsForGoal(goal);
    final progress = goal.targetCents <= 0
        ? 0.0
        : (saved / goal.targetCents).clamp(0.0, 1.0).toDouble();
    final accountName = app.accountById(goal.accountId)?.name ?? '账户已删除';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: scheme.primaryContainer,
                    foregroundColor: scheme.onPrimaryContainer,
                    child: const Icon(Icons.savings, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          goal.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '账户：$accountName · 月度计划 ${formatMoney(goal.monthlyPlanCents, currency: app.currentBook.currency)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '存钱计划操作',
                    onSelected: (v) {
                      if (v == 'delete') _confirmDelete(context);
                    },
                    itemBuilder: (ctx) => const [
                      PopupMenuItem(value: 'delete', child: Text('删除计划')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '已存 ${formatMoney(saved, currency: app.currentBook.currency)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    ' / 目标 ${formatMoney(goal.targetCents, currency: app.currentBook.currency)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Spacer(),
                  Text(
                    '${(progress * 100).toStringAsFixed(0)}%',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: progress, minHeight: 6),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: () => _showCheckInDialog(context, goal),
                    child: const Text('打卡'),
                  ),
                  TextButton(
                    onPressed: () => _showCheckInsSheet(context, goal),
                    child: const Text('打卡记录'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除存钱计划'),
        content: Text('删除「${goal.name}」将同时删除其全部打卡记录（已生成的转账账单会保留），确定删除吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      context.read<AppState>().deleteSavingsGoal(goal.id);
      _snack(context, '已删除存钱计划');
    }
  }
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _showGoalDialog(BuildContext context) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => const _SavingsGoalDialog(),
  );
  if (saved == true && context.mounted) {
    _snack(context, '已创建存钱打卡计划');
  }
}

class _SavingsGoalDialog extends StatefulWidget {
  const _SavingsGoalDialog();

  @override
  State<_SavingsGoalDialog> createState() => _SavingsGoalDialogState();
}

class _SavingsGoalDialogState extends State<_SavingsGoalDialog> {
  final _nameCtrl = TextEditingController();
  final _targetCtrl = TextEditingController();
  final _initialCtrl = TextEditingController();
  final _monthlyCtrl = TextEditingController();
  String? _accountId;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetCtrl.dispose();
    _initialCtrl.dispose();
    _monthlyCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAccount() async {
    final res = await pickAccountSheet(
      context,
      selectedId: _accountId,
      title: '选择存钱账户',
    );
    if (res == null || !mounted) return;
    setState(() => _accountId = res.id);
  }

  void _save() {
    final app = context.read<AppState>();
    final target = parseMoneyToCents(_targetCtrl.text);
    if (target == null || target <= 0) {
      _snack(context, '目标金额必须大于 0');
      return;
    }
    final initial = _initialCtrl.text.trim().isEmpty
        ? 0
        : parseMoneyToCents(_initialCtrl.text);
    if (initial == null) {
      _snack(context, '初始金额格式不正确');
      return;
    }
    final monthly = _monthlyCtrl.text.trim().isEmpty
        ? 0
        : parseMoneyToCents(_monthlyCtrl.text);
    if (monthly == null) {
      _snack(context, '月度计划格式不正确');
      return;
    }
    try {
      app.createSavingsGoal(
        name: _nameCtrl.text.trim(),
        accountId: _accountId ?? '',
        targetCents: target,
        initialCents: initial,
        monthlyPlanCents: monthly,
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
    return AlertDialog(
      title: const Text('新增存钱计划'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: '计划名称'),
              ),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pickAccount,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '存钱账户',
                    suffixIcon: Icon(Icons.chevron_right),
                  ),
                  child: Text(account?.name ?? '未选择'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _targetCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '目标金额（元）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _initialCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '初始金额（元）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _monthlyCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '月度计划（元）'),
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

Future<void> _showCheckInDialog(BuildContext context, SavingsGoal goal) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _CheckInDialog(goal: goal),
  );
}

class _CheckInDialog extends StatefulWidget {
  const _CheckInDialog({required this.goal});

  final SavingsGoal goal;

  @override
  State<_CheckInDialog> createState() => _CheckInDialogState();
}

class _CheckInDialogState extends State<_CheckInDialog> {
  late final TextEditingController _amountCtrl;
  final _noteCtrl = TextEditingController();
  String? _fromAccountId;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.goal.monthlyPlanCents > 0
          ? centsToEditable(widget.goal.monthlyPlanCents)
          : '',
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFromAccount() async {
    final res = await pickAccountSheet(
      context,
      selectedId: _fromAccountId,
      allowNone: true,
      title: '选择转出账户（可选）',
    );
    if (!mounted || res == null) return;
    setState(() => _fromAccountId = res.id);
  }

  void _save() {
    final app = context.read<AppState>();
    final cents = parseMoneyToCents(_amountCtrl.text);
    if (cents == null || cents <= 0) {
      _snack(context, '请输入有效的存入金额');
      return;
    }
    try {
      app.addSavingsCheckIn(
        goalId: widget.goal.id,
        amountCents: cents,
        note: _noteCtrl.text.trim(),
        fromAccountId: _fromAccountId,
      );
      Navigator.of(context).pop();
      _snack(
        context,
        '打卡成功，已存 ${formatMoney(cents, currency: app.currentBook.currency)}',
      );
    } on ArgumentError catch (e) {
      _snack(context, e.message?.toString() ?? '打卡失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = context.watch<AppState>().accountById(_fromAccountId);
    return AlertDialog(
      title: Text('打卡 · ${widget.goal.name}'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '存入金额（元）'),
            ),
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _pickFromAccount,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: '转出账户（可选）',
                  suffixIcon: Icon(Icons.chevron_right),
                ),
                child: Text(from?.name ?? '不选则只记录打卡，不生成转账账单'),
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
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('打卡')),
      ],
    );
  }
}

Future<void> _showCheckInsSheet(BuildContext context, SavingsGoal goal) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _CheckInsSheet(goalId: goal.id),
  );
}

class _CheckInsSheet extends StatelessWidget {
  const _CheckInsSheet({required this.goalId});

  final String goalId;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final list = app.checkInsForGoal(goalId);
    SavingsGoal? goal;
    for (final g in app.data.savingsGoals) {
      if (g.id == goalId) {
        goal = g;
        break;
      }
    }
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.65,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '打卡记录 · ${goal?.name ?? ''}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('暂无打卡记录'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final c = list[i];
                      final d = DateTime.fromMillisecondsSinceEpoch(c.dateMs);
                      return ListTile(
                        leading: const Icon(Icons.savings_outlined),
                        title: Text(
                          formatMoney(
                            c.amountCents,
                            currency: app.currentBook.currency,
                          ),
                        ),
                        subtitle: Text(
                          '${formatDateTime(d)}${c.note.isEmpty ? '' : ' · ${c.note}'}',
                        ),
                        trailing: c.transactionId == null
                            ? null
                            : const Icon(Icons.receipt_long, size: 16),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
