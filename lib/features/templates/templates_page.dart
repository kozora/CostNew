import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/icon_map.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../widgets/pickers.dart';
import '../transactions/transaction_editor_page.dart';

/// 快捷记账模板页。
class TemplatesPage extends StatelessWidget {
  const TemplatesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final templates = app.templatesForCurrentBook;

    return Scaffold(
      appBar: AppBar(
        title: const Text('模板'),
        actions: [
          IconButton(
            tooltip: '新建模板',
            icon: const Icon(Icons.add),
            onPressed: () => _showTemplateEditor(context),
          ),
        ],
      ),
      body: templates.isEmpty
          ? const _TemplateEmpty()
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              itemCount: templates.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 4),
                    child: Text(
                      '当前账本：${app.currentBook.name} · 点击模板快捷记账',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                return _TemplateCard(template: templates[index - 1]);
              },
            ),
    );
  }
}

class _TemplateEmpty extends StatelessWidget {
  const _TemplateEmpty();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.bolt, size: 56, color: scheme.outline),
          const SizedBox(height: 12),
          const Text('还没有模板'),
          const SizedBox(height: 4),
          Text(
            '长按首页 + 或在此创建模板',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => _showTemplateEditor(context),
            icon: const Icon(Icons.add),
            label: const Text('新建模板'),
          ),
        ],
      ),
    );
  }
}

List<String> _invalidRefs(AppState app, Template t) {
  final out = <String>[];
  if (t.type == TxType.transfer) {
    if (t.fromAccountId != null && app.accountById(t.fromAccountId) == null) {
      out.add('转出账户');
    }
    if (t.toAccountId != null && app.accountById(t.toAccountId) == null) {
      out.add('转入账户');
    }
  } else {
    if (t.categoryId != null && app.categoryById(t.categoryId) == null) {
      out.add('分类');
    }
    if (t.subCategoryId != null && app.categoryById(t.subCategoryId) == null) {
      out.add('二级分类');
    }
    if (t.accountId != null && app.accountById(t.accountId) == null) {
      out.add('账户');
    }
  }
  return out;
}

bool _needsEditor(AppState app, Template t) {
  if (t.amountCents <= 0) return true;
  if (t.type == TxType.expense && t.discountCents > t.amountCents) {
    return true;
  }
  if (t.type == TxType.transfer) {
    return t.fromAccountId == null ||
        t.fromAccountId!.isEmpty ||
        t.toAccountId == null ||
        t.toAccountId!.isEmpty;
  }
  return t.categoryId == null ||
      t.categoryId!.isEmpty ||
      t.accountId == null ||
      t.accountId!.isEmpty;
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({required this.template});

  final Template template;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final t = template;
    final invalid = _invalidRefs(app, t);
    final cat = app.categoryById(t.categoryId);
    final sub = app.categoryById(t.subCategoryId);
    final catName = sub != null
        ? '${cat?.name ?? ''} / ${sub.name}'
        : (cat?.name ?? '');
    String accountText;
    if (t.type == TxType.transfer) {
      accountText =
          '${app.accountById(t.fromAccountId)?.name ?? '未选择'} → ${app.accountById(t.toAccountId)?.name ?? '未选择'}';
    } else {
      accountText = app.accountById(t.accountId)?.name ?? '未选择账户';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _handleTap(context),
          onLongPress: () => _showActions(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: Color(cat?.color ?? 0xFF607D8B),
                  foregroundColor: Colors.white,
                  child: Icon(iconFor(cat?.icon ?? 'bolt'), size: 20),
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
                              t.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          _typeBadge(context, t.type),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${t.type.label} · ${t.amountCents > 0 ? formatMoney(t.amountCents, currency: t.currency) : '金额待填'}'
                        '${catName.isEmpty ? '' : ' · $catName'} · $accountText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (t.note.isNotEmpty)
                        Text(
                          t.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      if (invalid.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '引用失效：${invalid.join('、')}，请编辑修复',
                            style: TextStyle(color: scheme.error, fontSize: 12),
                          ),
                        ),
                      if (t.claim ||
                          t.noBudget ||
                          t.noCount ||
                          t.discountCents > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 6,
                            children: [
                              if (t.claim) const _MiniChip(text: '待报销'),
                              if (t.noBudget) const _MiniChip(text: '不计预算'),
                              if (t.noCount) const _MiniChip(text: '不计收支'),
                              if (t.discountCents > 0)
                                _MiniChip(
                                  text:
                                      '优惠 ${formatMoney(t.discountCents, currency: t.currency)}',
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '模板操作',
                  onSelected: (v) {
                    if (v == 'edit') {
                      _showTemplateEditor(context, template: t);
                    } else if (v == 'delete') {
                      _confirmDelete(context, t);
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

  Widget _typeBadge(BuildContext context, TxType type) {
    final color = switch (type) {
      TxType.expense => kExpenseColor,
      TxType.income => kIncomeColor,
      TxType.transfer => kTransferColor,
    };
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(type.label, style: TextStyle(fontSize: 11, color: color)),
    );
  }

  Future<void> _handleTap(BuildContext context) async {
    final app = context.read<AppState>();
    final invalid = _invalidRefs(app, template);
    if (invalid.isNotEmpty) {
      _snack(context, '模板引用的${invalid.join('、')}已失效，请先编辑修复');
      return;
    }
    if (_needsEditor(app, template)) {
      final draft = _draftFromTemplate(app, template);
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => TransactionEditorPage(initial: draft),
        ),
      );
      if (saved == true && context.mounted) {
        _snack(context, '已保存');
      }
      return;
    }
    final tx = app.instantiateTemplate(template);
    if (tx == null) {
      _snack(context, '记账失败：模板不属于当前账本');
      return;
    }
    _snack(
      context,
      '已按模板「${template.name}」记账 ${formatMoney(tx.amountCents, currency: tx.currency)}',
    );
  }

  Future<void> _showActions(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('编辑'),
              onTap: () {
                Navigator.pop(ctx);
                _showTemplateEditor(context, template: template);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('删除'),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(context, template);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Template t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除模板'),
        content: Text('确定删除模板「${t.name}」吗？已生成的账单不受影响。'),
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
      context.read<AppState>().deleteTemplate(t.id);
      _snack(context, '已删除模板');
    }
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

TransactionRecord _draftFromTemplate(AppState app, Template t) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return TransactionRecord(
    id: '',
    bookId: app.currentBookId,
    type: t.type,
    amountCents: t.amountCents,
    currency: t.currency,
    exchangeRate: app.rateOf(t.currency, app.currentBook.currency),
    accountId: t.accountId,
    fromAccountId: t.fromAccountId,
    toAccountId: t.toAccountId,
    categoryId: t.categoryId,
    subCategoryId: t.subCategoryId,
    note: t.note,
    tags: [...t.tags],
    dateMs: now,
    discountCents: t.discountCents,
    noBudget: t.noBudget,
    noCount: t.noCount,
    claimStatus: t.claim ? ClaimStatus.pending : ClaimStatus.none,
    source: 'template',
    createdAt: now,
    updatedAt: now,
  );
}

Future<void> _showTemplateEditor(
  BuildContext context, {
  Template? template,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => _TemplateEditorDialog(template: template),
  );
  if (saved == true && context.mounted) {
    _snack(context, template == null ? '已添加模板' : '已保存模板');
  }
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class _TemplateEditorDialog extends StatefulWidget {
  const _TemplateEditorDialog({this.template});

  final Template? template;

  @override
  State<_TemplateEditorDialog> createState() => _TemplateEditorDialogState();
}

class _TemplateEditorDialogState extends State<_TemplateEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _tagsCtrl;
  late final TextEditingController _discountCtrl;

  late TxType _type;
  late String _currency;
  String? _categoryId;
  String? _subCategoryId;
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  bool _claim = false;
  bool _noBudget = false;
  bool _noCount = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = widget.template;
    _nameCtrl = TextEditingController(text: t?.name ?? '');
    _amountCtrl = TextEditingController(
      text: t == null || t.amountCents == 0
          ? ''
          : centsToEditable(t.amountCents),
    );
    _noteCtrl = TextEditingController(text: t?.note ?? '');
    _tagsCtrl = TextEditingController(text: t == null ? '' : t.tags.join(', '));
    _discountCtrl = TextEditingController(
      text: t == null || t.discountCents == 0
          ? ''
          : centsToEditable(t.discountCents),
    );
    _type = t?.type ?? TxType.expense;
    _currency = t?.currency ?? 'CNY';
    _categoryId = t?.categoryId;
    _subCategoryId = t?.subCategoryId;
    _accountId = t?.accountId;
    _fromAccountId = t?.fromAccountId;
    _toAccountId = t?.toAccountId;
    _claim = t?.claim ?? false;
    _noBudget = t?.noBudget ?? false;
    _noCount = t?.noCount ?? false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.template == null && _currency == 'CNY') {
      final book = context.read<AppState>().currentBook;
      if (book.currency != _currency) _currency = book.currency;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _tagsCtrl.dispose();
    _discountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickType(TxType next) async {
    setState(() {
      _type = next;
      _categoryId = null;
      _subCategoryId = null;
      if (next != TxType.expense) {
        _claim = false;
        _discountCtrl.clear();
      }
    });
  }

  Future<void> _pickCategory() async {
    final res = await pickCategorySheet(
      context,
      _type,
      selectedTopId: _categoryId,
      selectedSubId: _subCategoryId,
    );
    if (res == null || !mounted) return;
    setState(() {
      _categoryId = res.top?.id;
      _subCategoryId = res.sub?.id;
    });
  }

  Future<void> _pickAccount({required bool isFrom}) async {
    final res = await pickAccountSheet(
      context,
      selectedId: isFrom ? _fromAccountId : _accountId,
      allowNone: true,
      title: isFrom ? '选择转出账户' : '选择账户',
    );
    if (res == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _fromAccountId = res.id;
      } else {
        _accountId = res.id;
      }
    });
  }

  Future<void> _pickAccountTo() async {
    final res = await pickAccountSheet(
      context,
      selectedId: _toAccountId,
      allowNone: true,
      title: '选择转入账户',
    );
    if (res == null || !mounted) return;
    setState(() => _toAccountId = res.id);
  }

  Future<void> _pickCurrency() async {
    final code = await pickCurrencySheet(context, _currency);
    if (code == null || !mounted) return;
    setState(() => _currency = code);
  }

  void _save() {
    final app = context.read<AppState>();
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入模板名称');
      return;
    }
    final amountText = _amountCtrl.text.trim();
    final amount = amountText.isEmpty ? 0 : parseMoneyToCents(amountText);
    if (amount == null) {
      setState(() => _error = '金额格式不正确');
      return;
    }
    final discountText = _type == TxType.expense
        ? _discountCtrl.text.trim()
        : '';
    final discount = discountText.isEmpty ? 0 : parseMoneyToCents(discountText);
    if (discount == null) {
      setState(() => _error = '优惠金额格式不正确');
      return;
    }
    if (_type == TxType.expense && amount > 0 && discount > amount) {
      setState(() => _error = '优惠金额不能超过模板金额');
      return;
    }
    final tags = _tagsCtrl.text
        .split(RegExp(r'[,，\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final isTransfer = _type == TxType.transfer;

    if (widget.template == null) {
      app.addTemplate(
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
        discountCents: _type == TxType.expense ? discount : 0,
        noBudget: _noBudget,
        noCount: _noCount,
        claim: _type == TxType.expense && _claim,
      );
    } else {
      final t = widget.template!;
      app.updateTemplate(
        Template(
          id: t.id,
          bookId: t.bookId,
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
          discountCents: _type == TxType.expense ? discount : 0,
          noBudget: _noBudget,
          noCount: _noCount,
          claim: _type == TxType.expense && _claim,
          createdAt: t.createdAt,
          updatedAt: t.updatedAt,
        ),
      );
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final isTransfer = _type == TxType.transfer;
    final cat = app.categoryById(_categoryId);
    final sub = app.categoryById(_subCategoryId);
    final account = app.accountById(_accountId);
    final fromAcc = app.accountById(_fromAccountId);
    final toAcc = app.accountById(_toAccountId);

    return AlertDialog(
      title: Text(widget.template == null ? '新建模板' : '编辑模板'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '模板名称',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<TxType>(
                segments: const [
                  ButtonSegment(value: TxType.expense, label: Text('支出')),
                  ButtonSegment(value: TxType.income, label: Text('收入')),
                  ButtonSegment(value: TxType.transfer, label: Text('转账')),
                ],
                selected: {_type},
                onSelectionChanged: (s) => _pickType(s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '金额（可空，留空或 0 记账时再填）',
                  hintText: '0.00',
                ),
              ),
              const SizedBox(height: 8),
              _PickerField(label: '币种', value: _currency, onTap: _pickCurrency),
              if (!isTransfer) ...[
                const SizedBox(height: 8),
                _PickerField(
                  label: '分类',
                  value: sub != null
                      ? '${cat?.name ?? ''} / ${sub.name}'
                      : (cat?.name ?? '未选择'),
                  onTap: _pickCategory,
                ),
                const SizedBox(height: 8),
                _PickerField(
                  label: '账户',
                  value: account?.name ?? '未选择',
                  onTap: () => _pickAccount(isFrom: false),
                ),
              ] else ...[
                const SizedBox(height: 8),
                _PickerField(
                  label: '转出账户',
                  value: fromAcc?.name ?? '未选择',
                  onTap: () => _pickAccount(isFrom: true),
                ),
                const SizedBox(height: 8),
                _PickerField(
                  label: '转入账户',
                  value: toAcc?.name ?? '未选择',
                  onTap: _pickAccountTo,
                ),
              ],
              const SizedBox(height: 12),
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
              const SizedBox(height: 4),
              if (_type == TxType.expense)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('待报销'),
                  value: _claim,
                  onChanged: (v) => setState(() => _claim = v),
                ),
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
              if (scheme.brightness == Brightness.dark)
                const SizedBox(height: 4),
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
