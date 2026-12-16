import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/recurrence.dart';
import '../../state/app_state.dart';
import '../../widgets/pickers.dart';

/// 周期入账页。
class RecurringPage extends StatelessWidget {
  const RecurringPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final plans = app.recurringPlansForCurrentBook;

    return Scaffold(
      appBar: AppBar(
        title: const Text('周期入账'),
        actions: [
          TextButton.icon(
            onPressed: () => _showRecurringForm(context),
            icon: const Icon(Icons.add),
            label: const Text('新增周期'),
          ),
        ],
      ),
      body: plans.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.repeat,
                    size: 56,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 12),
                  const Text('还没有周期计划'),
                  const SizedBox(height: 4),
                  Text(
                    '点击右上角「新增周期」创建',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: plans.map((p) => _RecurringCard(plan: p)).toList(),
            ),
    );
  }
}

String _frequencyText(RecurringPlan p) {
  final unit = switch (p.frequency) {
    Frequency.daily => '天',
    Frequency.weekly => '周',
    Frequency.monthly => '个月',
    Frequency.yearly => '年',
  };
  if (p.interval <= 1) return p.frequency.label;
  return '每 ${p.interval} $unit';
}

Color _typeColor(TxType type) {
  return switch (type) {
    TxType.expense => kExpenseColor,
    TxType.income => kIncomeColor,
    TxType.transfer => kTransferColor,
  };
}

class _RecurringCard extends StatelessWidget {
  const _RecurringCard({required this.plan});

  final RecurringPlan plan;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final next = DateTime.fromMillisecondsSinceEpoch(plan.nextRunMs);
    final end = plan.endDateMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(plan.endDateMs!);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showRecurringForm(context, plan: plan),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: _typeColor(plan.type)
                      .withValues(alpha: 0.15),
                  foregroundColor: _typeColor(plan.type),
                  child: Icon(switch (plan.type) {
                    TxType.expense => Icons.arrow_upward,
                    TxType.income => Icons.arrow_downward,
                    TxType.transfer => Icons.swap_horiz,
                  }, size: 20),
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
                          _badge(
                            context,
                            plan.type.label,
                            _typeColor(plan.type),
                          ),
                          if (!plan.isEnabled)
                            _badge(context, '已停用', scheme.outline),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatMoney(plan.amountCents, currency: plan.currency)} · ${_frequencyText(plan)} · 下次 ${formatDateTime(next)}'
                        '${end == null ? '' : ' · 至 ${formatDate(end)}'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (plan.note.isNotEmpty)
                        Text(
                          plan.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                Switch(
                  value: plan.isEnabled,
                  onChanged: (v) {
                    app.toggleRecurringPlan(plan.id, v);
                    _snack(context, v ? '已启用周期计划' : '已停用周期计划');
                  },
                ),
                PopupMenuButton<String>(
                  tooltip: '周期操作',
                  onSelected: (v) {
                    if (v == 'edit') {
                      _showRecurringForm(context, plan: plan);
                    } else if (v == 'delete') {
                      _confirmDelete(context);
                    }
                  },
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑')),
                    PopupMenuItem(value: 'delete', child: Text('删除')),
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

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除周期计划'),
        content: Text('删除「${plan.name}」后不再自动生成账单，已生成的历史账单会保留。确定删除吗？'),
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
      context.read<AppState>().deleteRecurringPlan(plan.id);
      _snack(context, '已删除周期计划（历史账单已保留）');
    }
  }
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _showRecurringForm(
  BuildContext context, {
  RecurringPlan? plan,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => _RecurringFormDialog(plan: plan),
  );
  if (saved == true && context.mounted) {
    _snack(context, plan == null ? '已创建周期计划' : '已保存周期计划');
  }
}

class _RecurringFormDialog extends StatefulWidget {
  const _RecurringFormDialog({this.plan});

  final RecurringPlan? plan;

  @override
  State<_RecurringFormDialog> createState() => _RecurringFormDialogState();
}

class _RecurringFormDialogState extends State<_RecurringFormDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _intervalCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _tagsCtrl;
  late final TextEditingController _discountCtrl;
  late final TextEditingController _feeCtrl;

  late TxType _type;
  late String _currency;
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  String? _categoryId;
  String? _subCategoryId;
  late Frequency _frequency;
  late DateTime _startDate;
  DateTime? _endDate;
  late int _hour;
  late int _minute;
  bool _noBudget = false;
  bool _noCount = false;

  @override
  void initState() {
    super.initState();
    final p = widget.plan;
    _nameCtrl = TextEditingController(text: p?.name ?? '');
    _amountCtrl = TextEditingController(
      text: p == null ? '' : centsToEditable(p.amountCents),
    );
    _intervalCtrl = TextEditingController(text: '${p?.interval ?? 1}');
    _noteCtrl = TextEditingController(text: p?.note ?? '');
    _tagsCtrl = TextEditingController(text: p == null ? '' : p.tags.join(', '));
    _discountCtrl = TextEditingController(
      text: p == null || p.discountCents == 0
          ? ''
          : centsToEditable(p.discountCents),
    );
    _feeCtrl = TextEditingController(
      text: p == null || p.feeCents == 0 ? '' : centsToEditable(p.feeCents),
    );
    _type = p?.type ?? TxType.expense;
    _currency = p?.currency ?? 'CNY';
    _accountId = p?.accountId;
    _fromAccountId = p?.fromAccountId;
    _toAccountId = p?.toAccountId;
    _categoryId = p?.categoryId;
    _subCategoryId = p?.subCategoryId;
    _frequency = p?.frequency ?? Frequency.monthly;
    _startDate = p == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(p.startDateMs);
    _endDate = (p != null && p.endDateMs != null)
        ? DateTime.fromMillisecondsSinceEpoch(p.endDateMs!)
        : null;
    _hour = p?.hour ?? 8;
    _minute = p?.minute ?? 0;
    _noBudget = p?.noBudget ?? false;
    _noCount = p?.noCount ?? false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.plan == null && _currency == 'CNY') {
      final book = context.read<AppState>().currentBook;
      if (book.currency != _currency) _currency = book.currency;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _intervalCtrl.dispose();
    _noteCtrl.dispose();
    _tagsCtrl.dispose();
    _discountCtrl.dispose();
    _feeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAccount({required String which}) async {
    final current = which == 'from'
        ? _fromAccountId
        : which == 'to'
        ? _toAccountId
        : _accountId;
    final res = await pickAccountSheet(
      context,
      selectedId: current,
      title: which == 'from'
          ? '选择转出账户'
          : which == 'to'
          ? '选择转入账户'
          : '选择账户',
    );
    if (res == null || !mounted) return;
    setState(() {
      if (which == 'from') {
        _fromAccountId = res.id;
      } else if (which == 'to') {
        _toAccountId = res.id;
      } else {
        _accountId = res.id;
      }
    });
  }

  Future<void> _pickCategory() async {
    final res = await pickCategorySheet(
      context,
      _type,
      selectedTopId: _categoryId,
    );
    if (res == null || !mounted) return;
    setState(() {
      _categoryId = res.top?.id;
      _subCategoryId = res.sub?.id;
    });
  }

  Future<void> _pickCurrency() async {
    final code = await pickCurrencySheet(context, _currency);
    if (code == null || !mounted) return;
    setState(() => _currency = code);
  }

  Future<void> _pickStartDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null && mounted) {
      setState(() {
        _startDate = d;
        if (_endDate != null && _endDate!.isBefore(d)) _endDate = d;
      });
    }
  }

  Future<void> _pickEndDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _endDate ?? _startDate,
      firstDate: _startDate,
      lastDate: DateTime(2100),
    );
    if (d != null && mounted) setState(() => _endDate = d);
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
    );
    if (t != null && mounted) {
      setState(() {
        _hour = t.hour;
        _minute = t.minute;
      });
    }
  }

  void _save() {
    final app = context.read<AppState>();
    final amount = parseMoneyToCents(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      _snack(context, '金额必须大于 0');
      return;
    }
    final interval = int.tryParse(_intervalCtrl.text.trim()) ?? 0;
    if (interval <= 0) {
      _snack(context, '间隔必须大于 0');
      return;
    }
    final discount =
        _type != TxType.expense || _discountCtrl.text.trim().isEmpty
        ? 0
        : (parseMoneyToCents(_discountCtrl.text) ?? -1);
    if (discount < 0) {
      _snack(context, '优惠金额格式不正确');
      return;
    }
    if (_type == TxType.expense && discount > amount) {
      _snack(context, '优惠金额不能超过支出金额');
      return;
    }
    final fee = _type != TxType.transfer || _feeCtrl.text.trim().isEmpty
        ? 0
        : (parseMoneyToCents(_feeCtrl.text) ?? -1);
    if (fee < 0) {
      _snack(context, '手续费格式不正确');
      return;
    }
    final tags = _tagsCtrl.text
        .split(RegExp(r'[,，\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final isTransfer = _type == TxType.transfer;
    if (isTransfer) {
      if (_fromAccountId == null ||
          _toAccountId == null ||
          _fromAccountId == _toAccountId ||
          app.accountById(_fromAccountId) == null ||
          app.accountById(_toAccountId) == null) {
        _snack(context, '请选择不同的转出与转入账户');
        return;
      }
    } else {
      if (_accountId == null || app.accountById(_accountId) == null) {
        _snack(context, '请选择账户');
        return;
      }
      if (_categoryId == null || app.categoryById(_categoryId) == null) {
        _snack(context, '请选择分类');
        return;
      }
    }
    if (_endDate != null) {
      final startDay = DateTime(
        _startDate.year,
        _startDate.month,
        _startDate.day,
      );
      final endDay = DateTime(_endDate!.year, _endDate!.month, _endDate!.day);
      if (endDay.isBefore(startDay)) {
        _snack(context, '结束日期不能早于开始日期');
        return;
      }
    }
    final name = _nameCtrl.text.trim();

    if (widget.plan == null) {
      try {
        app.createRecurringPlan(
          name: name,
          type: _type,
          amountCents: amount,
          currency: _currency,
          accountId: isTransfer ? null : _accountId,
          fromAccountId: isTransfer ? _fromAccountId : null,
          toAccountId: isTransfer ? _toAccountId : null,
          categoryId: isTransfer ? null : _categoryId,
          subCategoryId: isTransfer ? null : _subCategoryId,
          note: _noteCtrl.text.trim(),
          tags: tags,
          discountCents: discount,
          feeCents: fee,
          noBudget: _noBudget,
          noCount: _noCount,
          frequency: _frequency,
          interval: interval,
          startDate: _startDate,
          endDate: _endDate,
          hour: _hour,
          minute: _minute,
        );
        Navigator.of(context).pop(true);
      } on ArgumentError catch (e) {
        _snack(context, e.message?.toString() ?? '创建失败');
      }
      return;
    }

    final old = widget.plan!;
    final anchor = DateTime(
      _startDate.year,
      _startDate.month,
      _startDate.day,
      _hour,
      _minute,
    );
    final next = nextOccurrenceAfter(
      anchor,
      _frequency,
      interval,
      DateTime.now(),
    );
    app.updateRecurringPlan(
      RecurringPlan(
        id: old.id,
        bookId: old.bookId,
        name: name.isEmpty ? old.name : name,
        type: _type,
        amountCents: amount,
        currency: _currency,
        accountId: isTransfer ? null : _accountId,
        fromAccountId: isTransfer ? _fromAccountId : null,
        toAccountId: isTransfer ? _toAccountId : null,
        categoryId: isTransfer ? null : _categoryId,
        subCategoryId: isTransfer ? null : _subCategoryId,
        note: _noteCtrl.text.trim(),
        tags: tags,
        discountCents: discount,
        feeCents: fee,
        noBudget: _noBudget,
        noCount: _noCount,
        frequency: _frequency,
        interval: interval,
        startDateMs: anchor.millisecondsSinceEpoch,
        endDateMs: _endDate == null
            ? null
            : DateTime(
                _endDate!.year,
                _endDate!.month,
                _endDate!.day,
                23,
                59,
                59,
              ).millisecondsSinceEpoch,
        hour: _hour,
        minute: _minute,
        nextRunMs: next.millisecondsSinceEpoch,
        isEnabled: old.isEnabled,
        createdAt: old.createdAt,
        updatedAt: old.updatedAt,
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final isTransfer = _type == TxType.transfer;
    final account = app.accountById(_accountId);
    final fromAcc = app.accountById(_fromAccountId);
    final toAcc = app.accountById(_toAccountId);
    final cat = app.categoryById(_categoryId);
    final subCat = app.categoryById(_subCategoryId);

    return AlertDialog(
      title: Text(widget.plan == null ? '新增周期' : '编辑周期'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              const SizedBox(height: 8),
              SegmentedButton<TxType>(
                segments: const [
                  ButtonSegment(value: TxType.expense, label: Text('支出')),
                  ButtonSegment(value: TxType.income, label: Text('收入')),
                  ButtonSegment(value: TxType.transfer, label: Text('转账')),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() {
                  _type = s.first;
                  _categoryId = null;
                  _subCategoryId = null;
                }),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '金额（元）'),
              ),
              const SizedBox(height: 8),
              _PickerField(label: '币种', value: _currency, onTap: _pickCurrency),
              if (!isTransfer) ...[
                const SizedBox(height: 8),
                _PickerField(
                  label: '账户',
                  value: account?.name ?? '未选择',
                  onTap: () => _pickAccount(which: 'account'),
                ),
                const SizedBox(height: 8),
                _PickerField(
                  label: '分类',
                  value: subCat != null
                      ? '${cat?.name ?? ''} / ${subCat.name}'
                      : (cat?.name ?? '未选择'),
                  onTap: _pickCategory,
                ),
              ] else ...[
                const SizedBox(height: 8),
                _PickerField(
                  label: '转出账户',
                  value: fromAcc?.name ?? '未选择',
                  onTap: () => _pickAccount(which: 'from'),
                ),
                const SizedBox(height: 8),
                _PickerField(
                  label: '转入账户',
                  value: toAcc?.name ?? '未选择',
                  onTap: () => _pickAccount(which: 'to'),
                ),
              ],
              const SizedBox(height: 8),
              SegmentedButton<Frequency>(
                segments: const [
                  ButtonSegment(value: Frequency.daily, label: Text('每天')),
                  ButtonSegment(value: Frequency.weekly, label: Text('每周')),
                  ButtonSegment(value: Frequency.monthly, label: Text('每月')),
                  ButtonSegment(value: Frequency.yearly, label: Text('每年')),
                ],
                selected: {_frequency},
                onSelectionChanged: (s) => setState(() => _frequency = s.first),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _intervalCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '间隔'),
              ),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pickStartDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '开始日期',
                    suffixIcon: Icon(Icons.calendar_today, size: 18),
                  ),
                  child: Text(formatDate(_startDate)),
                ),
              ),
              Row(
                children: [
                  Checkbox(
                    value: _endDate != null,
                    onChanged: (v) => setState(() {
                      _endDate = (v ?? false) ? _startDate : null;
                    }),
                  ),
                  const Text('设置结束日期'),
                  if (_endDate != null)
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _pickEndDate,
                          child: Text(formatDate(_endDate!)),
                        ),
                      ),
                    ),
                ],
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pickTime,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '执行时间',
                    suffixIcon: Icon(Icons.access_time, size: 18),
                  ),
                  child: Text(
                    '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(labelText: '备注'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _tagsCtrl,
                decoration: const InputDecoration(
                  labelText: '标签',
                  hintText: '多个标签用逗号分隔',
                ),
              ),
              if (_type == TxType.expense) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _discountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: '优惠（元）'),
                ),
              ],
              if (_type == TxType.transfer) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _feeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: '手续费（元）'),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('不计预算'),
                value: _noBudget,
                onChanged: (v) => setState(() => _noBudget = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('不计收支'),
                value: _noCount,
                onChanged: (v) => setState(() => _noCount = v),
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
        FilledButton(onPressed: _save, child: const Text('保存')),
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
