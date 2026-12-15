import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/icon_map.dart';
import '../../core/money.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';

/// 资产页：总资产 / 总负债 / 净资产卡片，账户分组列表与账户管理。
class AssetsPage extends StatefulWidget {
  const AssetsPage({super.key});

  @override
  State<AssetsPage> createState() => _AssetsPageState();
}

class _AssetsPageState extends State<AssetsPage> {
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final book = app.currentBook;
    final net = app.netWorth();
    final all = app.accountsForBook();
    final showHidden = app.settings.showHiddenAccounts;

    final visible = all
        .where((a) => !a.isArchived && (showHidden || !a.isHidden))
        .toList();
    final assets = visible.where((a) => !a.type.isLiability).toList();
    final liabilities = visible.where((a) => a.type.isLiability).toList();
    final archived = all.where((a) => a.isArchived).toList();
    final hiddenCount = all.where((a) => !a.isArchived && a.isHidden).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('资产'),
        actions: [
          IconButton(
            tooltip: '添加账户',
            onPressed: () => _openAccountEditor(context),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAccountEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('添加账户'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _NetWorthCard(
            assets: net.assets,
            liabilities: net.liabilities,
            net: net.net,
            currency: book.currency,
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: SwitchListTile(
              title: const Text('显示隐藏账户'),
              subtitle: Text(
                hiddenCount > 0 ? '当前有 $hiddenCount 个隐藏账户' : '开启后将在列表中显示隐藏账户',
              ),
              secondary: const Icon(Icons.visibility_outlined),
              value: showHidden,
              onChanged: (v) => _onToggleShowHidden(context, v),
            ),
          ),
          if (assets.isNotEmpty) ...[
            _sectionTitle('资产账户', assets.length),
            for (final acc in assets) _accountTile(context, app, acc),
          ],
          if (liabilities.isNotEmpty) ...[
            _sectionTitle('负债账户', liabilities.length),
            for (final acc in liabilities) _accountTile(context, app, acc),
          ],
          if (assets.isEmpty && liabilities.isEmpty) const _EmptyAccountsHint(),
          if (archived.isNotEmpty) ...[
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: Text('已归档账户 (${archived.length})'),
                trailing: Icon(
                  _showArchived ? Icons.expand_less : Icons.expand_more,
                ),
                onTap: () => setState(() => _showArchived = !_showArchived),
              ),
            ),
            if (_showArchived)
              for (final acc in archived) _accountTile(context, app, acc),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, int count) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 6),
        Text(
          '$count',
          style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
        ),
      ],
    ),
  );

  Widget _accountTile(BuildContext context, AppState app, Account acc) {
    final bookCurrency = app.currentBook.currency;
    final balance = app.accountBalanceCents(acc);
    final converted = acc.currency == bookCurrency
        ? null
        : app.convertCents(balance, acc.currency, bookCurrency);

    final subtitleParts = <String>[acc.type.label];
    if (acc.cardTail.isNotEmpty) subtitleParts.add('尾号 ${acc.cardTail}');
    if (acc.currency != bookCurrency) subtitleParts.add(acc.currency);
    if (acc.isHidden) subtitleParts.add('已隐藏');
    if (acc.isArchived) subtitleParts.add('已归档');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => _openAccountEditor(context, account: acc),
        leading: CircleAvatar(
          backgroundColor: Color(acc.color).withValues(alpha: 0.15),
          child: Icon(iconFor(acc.icon), color: Color(acc.color)),
        ),
        title: Text(acc.name, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitleParts.join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatMoney(balance, currency: acc.currency),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: balance < 0
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                ),
                if (converted != null)
                  Text(
                    '≈ ${formatMoney(converted, currency: bookCurrency)}',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
              ],
            ),
            PopupMenuButton<String>(
              tooltip: '账户菜单',
              onSelected: (v) => _onAccountMenu(context, app, acc, v),
              itemBuilder: (ctx) => [
                const PopupMenuItem(value: 'edit', child: Text('编辑')),
                PopupMenuItem(
                  value: 'hidden',
                  child: Text(acc.isHidden ? '取消隐藏' : '隐藏'),
                ),
                PopupMenuItem(
                  value: 'archived',
                  child: Text(acc.isArchived ? '取消归档' : '归档'),
                ),
                const PopupMenuItem(value: 'delete', child: Text('删除')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _onAccountMenu(
    BuildContext context,
    AppState app,
    Account acc,
    String action,
  ) {
    switch (action) {
      case 'edit':
        _openAccountEditor(context, account: acc);
        return;
      case 'hidden':
        app.setAccountHidden(acc.id, !acc.isHidden);
        return;
      case 'archived':
        app.setAccountArchived(acc.id, !acc.isArchived);
        return;
      case 'delete':
        _confirmDeleteAccount(context, acc);
        return;
    }
  }

  Future<void> _onToggleShowHidden(BuildContext context, bool value) async {
    final app = context.read<AppState>();
    if (!app.settings.proUnlocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('「显示隐藏账户」为 Pro 功能，请先解锁 Pro')),
      );
      return;
    }
    await app.updateSettings(app.settings.copyWith(showHiddenAccounts: value));
  }

  Future<void> _confirmDeleteAccount(BuildContext context, Account acc) async {
    final app = context.read<AppState>();
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除账户「${acc.name}」'),
        content: const Text(
          '请选择关联账单的处理方式：\n'
          '· 保留账单：只删除账户，账单仍保留\n'
          '· 同时删除账单：账户及其全部关联账单一起删除',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: const Text('保留账单'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'all'),
            child: const Text('同时删除账单'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    app.deleteAccount(acc.id, deleteTransactions: choice == 'all');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(choice == 'all' ? '已删除账户及关联账单' : '已删除账户，账单已保留')),
      );
    }
  }

  Future<void> _openAccountEditor(
    BuildContext context, {
    Account? account,
  }) async {
    final app = context.read<AppState>();
    await showDialog<bool>(
      context: context,
      builder: (ctx) => _AccountEditDialog(app: app, account: account),
    );
  }
}

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({
    required this.assets,
    required this.liabilities,
    required this.net,
    required this.currency,
  });

  final int assets;
  final int liabilities;
  final int net;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '净资产',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(
              formatMoney(net, currency: currency),
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: net < 0 ? scheme.error : scheme.primary,
              ),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _stat('总资产', formatMoney(assets, currency: currency)),
                ),
                Expanded(
                  child: _stat(
                    '总负债',
                    formatMoney(liabilities, currency: currency),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
      const SizedBox(height: 2),
      Text(
        value,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ],
  );
}

class _EmptyAccountsHint extends StatelessWidget {
  const _EmptyAccountsHint();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          Icon(
            Icons.account_balance_wallet_outlined,
            size: 56,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 12),
          Text(
            '还没有账户，点击「添加账户」开始',
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}

class _AccountEditDialog extends StatefulWidget {
  const _AccountEditDialog({required this.app, this.account});

  final AppState app;
  final Account? account;

  @override
  State<_AccountEditDialog> createState() => _AccountEditDialogState();
}

class _AccountEditDialogState extends State<_AccountEditDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _balanceCtrl;
  late final TextEditingController _creditLimitCtrl;
  late final TextEditingController _billingDayCtrl;
  late final TextEditingController _cardTailCtrl;

  AccountType _type = AccountType.cash;
  String _currency = 'CNY';
  String _icon = 'account_balance_wallet';
  int _color = 0xFF2196F3;
  bool _isHidden = false;
  bool _isArchived = false;
  String? _error;

  bool get _isEditing => widget.account != null;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _nameCtrl = TextEditingController(text: a?.name ?? '');
    _balanceCtrl = TextEditingController(
      text: centsToEditable(a?.initialBalanceCents ?? 0),
    );
    _creditLimitCtrl = TextEditingController(
      text: a?.creditLimitCents == null
          ? ''
          : centsToEditable(a!.creditLimitCents!),
    );
    _billingDayCtrl = TextEditingController(
      text: a?.billingDay?.toString() ?? '',
    );
    _cardTailCtrl = TextEditingController(text: a?.cardTail ?? '');
    _type = a?.type ?? AccountType.cash;
    _currency = a?.currency ?? widget.app.currentBook.currency;
    _icon = a?.icon ?? 'account_balance_wallet';
    _color = a?.color ?? 0xFF2196F3;
    _isHidden = a?.isHidden ?? false;
    _isArchived = a?.isArchived ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _balanceCtrl.dispose();
    _creditLimitCtrl.dispose();
    _billingDayCtrl.dispose();
    _cardTailCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currencies = <String>[
      ...kSupportedCurrencies,
      if (!kSupportedCurrencies.contains(_currency)) _currency,
    ];
    return AlertDialog(
      scrollable: true,
      title: Text(_isEditing ? '编辑账户' : '添加账户'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: '账户名称'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<AccountType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: '账户类型'),
              items: [
                for (final t in AccountType.values)
                  DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _currency,
              decoration: const InputDecoration(labelText: '币种'),
              items: [
                for (final c in currencies)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _currency = v ?? _currency),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _balanceCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: '初始余额',
                prefixText: currencySymbol(_currency),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _creditLimitCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '信用额度（可选）',
                prefixText: currencySymbol(_currency),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _billingDayCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '账单日（1-31，可选）'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cardTailCtrl,
              maxLength: 8,
              decoration: const InputDecoration(labelText: '卡号尾号（可选）'),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickIcon,
                    icon: Icon(iconFor(_icon), color: Color(_color)),
                    label: const Text('选择图标'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickColor,
                    icon: Icon(Icons.palette_outlined, color: Color(_color)),
                    label: const Text('选择颜色'),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('隐藏账户'),
              value: _isHidden,
              onChanged: (v) => setState(() => _isHidden = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('归档账户'),
              value: _isArchived,
              onChanged: (v) => setState(() => _isArchived = v),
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

  Future<void> _pickIcon() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('选择图标'),
        content: SizedBox(
          width: 320,
          height: 320,
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final name in kSelectableIcons)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => Navigator.pop(ctx, name),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: name == _icon
                            ? Color(_color).withValues(alpha: 0.2)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        iconFor(name),
                        color: name == _icon ? Color(_color) : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen != null) setState(() => _icon = chosen);
  }

  Future<void> _pickColor() async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('选择颜色'),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in kSelectableColors)
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => Navigator.pop(ctx, c),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                    border: c == _color
                        ? Border.all(color: Colors.black87, width: 3)
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) setState(() => _color = chosen);
  }

  void _fail(String message) {
    setState(() => _error = message);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _save() {
    final app = widget.app;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _fail('请输入账户名称');
      return;
    }
    final balance = parseSignedMoneyToCents(_balanceCtrl.text.trim());
    if (balance == null) {
      _fail('初始余额格式不正确');
      return;
    }
    int? creditLimit;
    if (_creditLimitCtrl.text.trim().isNotEmpty) {
      creditLimit = parseMoneyToCents(_creditLimitCtrl.text.trim());
      if (creditLimit == null) {
        _fail('信用额度格式不正确');
        return;
      }
    }
    int? billingDay;
    if (_billingDayCtrl.text.trim().isNotEmpty) {
      billingDay = int.tryParse(_billingDayCtrl.text.trim());
      if (billingDay == null || billingDay < 1 || billingDay > 31) {
        _fail('账单日需为 1-31');
        return;
      }
    }
    final cardTail = _cardTailCtrl.text.trim();
    try {
      if (_isEditing) {
        final json = widget.account!.toJson();
        json['name'] = name;
        json['type'] = _type.name;
        json['currency'] = _currency;
        json['initialBalanceCents'] = balance;
        json['creditLimitCents'] = creditLimit;
        json['billingDay'] = billingDay;
        json['icon'] = _icon;
        json['color'] = _color;
        json['cardTail'] = cardTail;
        json['isHidden'] = _isHidden;
        json['isArchived'] = _isArchived;
        app.updateAccount(Account.fromJson(json));
      } else {
        final created = app.addAccount(
          name: name,
          type: _type,
          currency: _currency,
          initialBalanceCents: balance,
          creditLimitCents: creditLimit,
          billingDay: billingDay,
          icon: _icon,
          color: _color,
          cardTail: cardTail,
          isHidden: _isHidden,
        );
        if (_isArchived) app.setAccountArchived(created.id, true);
      }
      Navigator.pop(context, true);
    } on ArgumentError catch (e) {
      _fail(e.message?.toString() ?? e.toString());
    }
  }
}
