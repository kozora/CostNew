import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/money.dart';
import '../../state/app_state.dart';

/// 多币种与汇率设置页。
class CurrenciesPage extends StatefulWidget {
  const CurrenciesPage({super.key});

  @override
  State<CurrenciesPage> createState() => _CurrenciesPageState();
}

class _CurrenciesPageState extends State<CurrenciesPage> {
  bool _refreshing = false;

  Future<void> _refreshRates() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final quote = await context.read<AppState>().refreshCurrencyRates();
      if (!mounted) return;
      setState(() => _refreshing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已更新 ${quote.ratesToCny.length} 种币种（${quote.source}）'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _refreshing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('汇率更新失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final book = app.currentBook;
    final rates = app.data.currencyRatesToCny;
    final codes = rates.keys.toList()
      ..sort((a, b) {
        if (a == 'CNY') return -1;
        if (b == 'CNY') return 1;
        return a.compareTo(b);
      });

    final accounts = app.accountsForBook();
    final counts = <String, int>{};
    final sums = <String, int>{};
    for (final a in accounts) {
      counts[a.currency] = (counts[a.currency] ?? 0) + 1;
      sums[a.currency] = (sums[a.currency] ?? 0) + app.accountBalanceCents(a);
    }
    final accountCurrencies = counts.keys.toList()
      ..sort((a, b) {
        if (a == book.currency) return -1;
        if (b == book.currency) return 1;
        return a.compareTo(b);
      });

    return Scaffold(
      appBar: AppBar(title: const Text('多币种与汇率')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.book_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '当前账本',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            Text(
                              book.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      const Text('账本本位币'),
                      const Spacer(),
                      Text(
                        '${book.currency}（${currencySymbol(book.currency)}）',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '多币种记账：在编辑账单时选择币种，系统会按下面的汇率自动折算为账本本位币，并在保存账单时固化汇率（exchangeRate）。账户也可以单独设置币种。',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.cloud_sync_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '在线汇率',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '免费接口 open.er-api.com / frankfurter.dev',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _refreshing ? null : _refreshRates,
                        icon: _refreshing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync, size: 18),
                        label: Text(_refreshing ? '更新中…' : '更新汇率'),
                      ),
                    ],
                  ),
                  if (app.settings.currencyRatesUpdatedAt > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '上次更新：${formatDateTime(DateTime.fromMillisecondsSinceEpoch(app.settings.currencyRatesUpdatedAt))} · ${app.settings.currencyRatesSource}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  '汇率（1 单位 = ? CNY）',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () => _addCurrency(context),
                child: const Text('添加币种'),
              ),
              TextButton(
                onPressed: () => _confirmReset(context),
                child: const Text('重置默认'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final code in codes)
            _rateTile(context, app, code, rates[code] ?? 1.0, book.currency),
          const SizedBox(height: 18),
          Text(
            '当前账本账户币种概览',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          if (accountCurrencies.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '当前账本还没有账户',
                style: TextStyle(color: Colors.grey.shade600),
              ),
            )
          else
            for (final code in accountCurrencies)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 16,
                    child: Text(
                      code.length >= 3 ? code.substring(0, 3) : code,
                      style: const TextStyle(fontSize: 9),
                    ),
                  ),
                  title: Text('$code · ${counts[code]} 个账户'),
                  subtitle: Text(
                    '原币合计 ${formatMoney(sums[code] ?? 0, currency: code)}'
                    '${code == book.currency ? '' : ' ≈ ${formatMoney(app.convertCents(sums[code] ?? 0, code, book.currency), currency: book.currency)}'}',
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _rateTile(
    BuildContext context,
    AppState app,
    String code,
    double rate,
    String bookCurrency,
  ) {
    final isCny = code == 'CNY';
    final isBookCurrency = code == bookCurrency;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        dense: true,
        title: Row(
          children: [
            Text(code, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 6),
            Text(
              currencySymbol(code),
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            if (isBookCurrency) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  '本位币',
                  style: TextStyle(fontSize: 10, color: Colors.green),
                ),
              ),
            ],
          ],
        ),
        subtitle: Text(
          '1 $code = ${formatRateValue(rate)} CNY',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: isCny
            ? Text(
                '基准',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              )
            : IconButton(
                tooltip: '编辑汇率',
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () => _editRate(context, code, rate),
              ),
      ),
    );
  }

  Future<void> _editRate(
    BuildContext context,
    String code,
    double current,
  ) async {
    final app = context.read<AppState>();
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => _RateEditDialog(code: code, initialRate: current),
    );
    if (value != null) {
      app.setCurrencyRate(code, value);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已更新 $code 汇率为 ${formatRateValue(value)}')),
        );
      }
    }
  }

  Future<void> _addCurrency(BuildContext context) async {
    final app = context.read<AppState>();
    final available = kSupportedCurrencies
        .where((c) => !app.data.currencyRatesToCny.containsKey(c))
        .toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('可选币种都已添加汇率')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => _AddCurrencyDialog(app: app, available: available),
    );
    if (ok == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已添加币种汇率')));
    }
  }

  Future<void> _confirmReset(BuildContext context) async {
    final app = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置默认汇率'),
        content: const Text('将把所有汇率恢复为默认值，自定义的汇率会丢失。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (ok == true) {
      app.resetCurrencyRates();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已恢复默认汇率')));
      }
    }
  }
}

/// 把汇率格式化得紧凑一些（去掉尾部 0）。
String formatRateValue(double rate) {
  var s = rate.toStringAsFixed(6);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    s = s.replaceFirst(RegExp(r'\.$'), '');
  }
  return s;
}

class _RateEditDialog extends StatefulWidget {
  const _RateEditDialog({required this.code, required this.initialRate});

  final String code;
  final double initialRate;

  @override
  State<_RateEditDialog> createState() => _RateEditDialogState();
}

class _RateEditDialogState extends State<_RateEditDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: formatRateValue(widget.initialRate),
  );
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final v = double.tryParse(_ctrl.text.trim());
    if (v == null || !v.isFinite || v <= 0) {
      setState(() => _error = '请输入大于 0 的汇率');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.code} 对 CNY 汇率'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('1 ${widget.code} = ? CNY'),
          const SizedBox(height: 8),
          TextField(
            controller: _ctrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '汇率'),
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
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}

class _AddCurrencyDialog extends StatefulWidget {
  const _AddCurrencyDialog({required this.app, required this.available});

  final AppState app;
  final List<String> available;

  @override
  State<_AddCurrencyDialog> createState() => _AddCurrencyDialogState();
}

class _AddCurrencyDialogState extends State<_AddCurrencyDialog> {
  late String _code = widget.available.first;
  final TextEditingController _rateCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _rateCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final v = double.tryParse(_rateCtrl.text.trim());
    if (v == null || !v.isFinite || v <= 0) {
      setState(() => _error = '请输入大于 0 的汇率');
      return;
    }
    widget.app.setCurrencyRate(_code, v);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加币种'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _code,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '币种'),
              items: [
                for (final c in widget.available)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _code = v ?? _code),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _rateCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: '1 单位该币种 = ? CNY'),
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
        FilledButton(onPressed: _save, child: const Text('添加')),
      ],
    );
  }
}
