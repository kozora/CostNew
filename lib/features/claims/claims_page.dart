import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/icon_map.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../widgets/pickers.dart';
import '../transactions/transaction_editor_page.dart';

/// 报销管理页：待报销 / 已报销分区，报销、取消报销与待报销标记。
class ClaimsPage extends StatefulWidget {
  const ClaimsPage({super.key});

  @override
  State<ClaimsPage> createState() => _ClaimsPageState();
}

class _ClaimsPageState extends State<ClaimsPage> {
  int _filter = 0; // 0 全部 1 待报销 2 已报销

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final book = app.currentBook;
    final all =
        app.liveTransactions
            .where(
              (t) => t.bookId == app.currentBookId && t.type == TxType.expense,
            )
            .toList()
          ..sort((a, b) => b.dateMs.compareTo(a.dateMs));
    final pending = all.where((t) => _isPending(app, t)).toList();
    final done = all.where((t) => _isDone(app, t)).toList();
    final list = switch (_filter) {
      1 => pending,
      2 => done,
      _ => all,
    };

    var pendingTotal = 0;
    for (final t in pending) {
      final rest = t.amountCents - app.reimbursedCentsFor(t.id);
      if (rest > 0) {
        pendingTotal += app.convertCents(rest, t.currency, book.currency);
      }
    }
    var reimbursedTotal = 0;
    for (final t in all) {
      final r = app.reimbursedCentsFor(t.id);
      if (r > 0) {
        reimbursedTotal += app.convertCents(r, t.currency, book.currency);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('报销管理')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _SummaryCard(
                        title: '待报销总额',
                        amount: formatMoney(
                          pendingTotal,
                          currency: book.currency,
                        ),
                        count: pending.length,
                        color: kExpenseColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _SummaryCard(
                        title: '已报销总额',
                        amount: formatMoney(
                          reimbursedTotal,
                          currency: book.currency,
                        ),
                        count: done.length,
                        color: kIncomeColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text('全部 ${all.length}'),
                            selected: _filter == 0,
                            onSelected: (_) => setState(() => _filter = 0),
                          ),
                          ChoiceChip(
                            label: Text('待报销 ${pending.length}'),
                            selected: _filter == 1,
                            onSelected: (_) => setState(() => _filter = 1),
                          ),
                          ChoiceChip(
                            label: Text('已报销 ${done.length}'),
                            selected: _filter == 2,
                            onSelected: (_) => setState(() => _filter = 2),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text(
                      _filter == 1
                          ? '无待报销的账单'
                          : _filter == 2
                          ? '暂无已报销的账单'
                          : '暂无支出账单',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                    itemCount: list.length,
                    itemBuilder: (ctx, i) => _ClaimCard(tx: list[i]),
                  ),
          ),
        ],
      ),
    );
  }
}

bool _isPending(AppState app, TransactionRecord tx) {
  final r = app.reimbursedCentsFor(tx.id);
  if (r >= tx.amountCents) return false;
  return tx.claimStatus == ClaimStatus.pending || r > 0;
}

bool _isDone(AppState app, TransactionRecord tx) {
  final r = app.reimbursedCentsFor(tx.id);
  return r >= tx.amountCents || tx.claimStatus == ClaimStatus.done;
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.amount,
    required this.count,
    required this.color,
  });

  final String title;
  final String amount;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(
              amount,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            Text('$count 笔', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _ClaimCard extends StatelessWidget {
  const _ClaimCard({required this.tx});

  final TransactionRecord tx;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final reimb = app.reimbursedCentsFor(tx.id);
    final recs = app.reimbursementsFor(tx.id);
    final date = DateTime.fromMillisecondsSinceEpoch(tx.dateMs);
    final cat = app.categoryById(tx.categoryId);
    final title = tx.note.isEmpty ? app.categoryDisplayName(tx) : tx.note;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TransactionEditorPage(initial: tx),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Color(cat?.color ?? 0xFF607D8B),
                      foregroundColor: Colors.white,
                      child: Icon(iconFor(cat?.icon ?? 'category'), size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${formatDate(date)} · ${app.categoryDisplayName(tx)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatMoney(tx.amountCents, currency: tx.currency),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (reimb > 0)
                          Text(
                            '已报销 ${formatMoney(reimb, currency: tx.currency)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_isPending(app, tx))
                      FilledButton.tonal(
                        onPressed: () => _showReimburseDialog(context, tx),
                        child: const Text('报销'),
                      ),
                    if (_isPending(app, tx) && reimb == 0)
                      TextButton(
                        onPressed: () {
                          app.setClaimPending(tx.id, false);
                          _snack(context, '已取消待报销');
                        },
                        child: const Text('取消待报销'),
                      ),
                    if (recs.isNotEmpty)
                      TextButton(
                        onPressed: () =>
                            _confirmCancelReimbursements(context, tx),
                        child: const Text('取消报销'),
                      ),
                  ],
                ),
                if (recs.isNotEmpty) ...[
                  const Divider(height: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: recs.map((r) {
                      final rDate = DateTime.fromMillisecondsSinceEpoch(
                        r.dateMs,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.receipt_long, size: 14),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                '${formatDate(rDate)} · ${formatMoney(r.amountCents, currency: r.currency)} · ${app.accountDisplayName(r.accountId)}${r.note.isEmpty ? '' : ' · ${r.note}'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmCancelReimbursements(
    BuildContext context,
    TransactionRecord tx,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('取消报销'),
        content: Text('将删除该账单的报销记录，原账单恢复为待报销。确定取消吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      context.read<AppState>().cancelReimbursements(tx.id);
      _snack(context, '已取消报销，原账单恢复为待报销');
    }
  }
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _showReimburseDialog(
  BuildContext context,
  TransactionRecord tx,
) async {
  final app = context.read<AppState>();
  final reimb = app.reimbursedCentsFor(tx.id);
  final remaining = tx.amountCents - reimb;
  if (remaining <= 0) {
    _snack(context, '该账单已全额报销，无需重复报销');
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (ctx) => _ReimburseDialog(tx: tx, defaultAmountCents: remaining),
  );
}

class _ReimburseDialog extends StatefulWidget {
  const _ReimburseDialog({required this.tx, required this.defaultAmountCents});

  final TransactionRecord tx;
  final int defaultAmountCents;

  @override
  State<_ReimburseDialog> createState() => _ReimburseDialogState();
}

class _ReimburseDialogState extends State<_ReimburseDialog> {
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  String? _accountId;
  late DateTime _date;
  late int _hour;
  late int _minute;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: centsToEditable(widget.defaultAmountCents),
    );
    _noteCtrl = TextEditingController();
    final now = DateTime.now();
    _date = DateTime.fromMillisecondsSinceEpoch(widget.tx.dateMs);
    _hour = now.hour;
    _minute = now.minute;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAccount() async {
    final res = await pickAccountSheet(
      context,
      selectedId: _accountId,
      title: '选择报销账户',
    );
    if (res == null || !mounted) return;
    setState(() => _accountId = res.id);
  }

  Future<void> _pickDate() async {
    final first = DateTime.fromMillisecondsSinceEpoch(widget.tx.dateMs);
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(first) ? first : _date,
      firstDate: first,
      lastDate: now.isBefore(first) ? first : now,
    );
    if (d != null && mounted) setState(() => _date = d);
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
    final cents = parseMoneyToCents(_amountCtrl.text);
    if (cents == null || cents <= 0) {
      _snack(context, '请输入有效的报销金额');
      return;
    }
    final remaining =
        widget.tx.amountCents - app.reimbursedCentsFor(widget.tx.id);
    if (remaining <= 0) {
      _snack(context, '该账单已全额报销');
      return;
    }
    if (cents > remaining) {
      _snack(
        context,
        '报销金额不能超过剩余可报销金额 ${formatMoney(remaining, currency: widget.tx.currency)}',
      );
      return;
    }
    final dt = DateTime(_date.year, _date.month, _date.day, _hour, _minute);
    try {
      app.addReimbursement(
        originalId: widget.tx.id,
        amountCents: cents,
        accountId: _accountId ?? '',
        dateMs: dt.millisecondsSinceEpoch,
        note: _noteCtrl.text.trim(),
      );
      Navigator.of(context).pop();
      _snack(context, '报销已入账');
    } on ArgumentError catch (e) {
      _snack(context, e.message?.toString() ?? '报销失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final account = app.accountById(_accountId);
    return AlertDialog(
      title: const Text('报销'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '原账单：${widget.tx.note.isEmpty ? app.categoryDisplayName(widget.tx) : widget.tx.note} · ${formatMoney(widget.tx.amountCents, currency: widget.tx.currency)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '报销金额（元）'),
              ),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pickAccount,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '报销账户',
                    suffixIcon: Icon(Icons.chevron_right),
                  ),
                  child: Text(account?.name ?? '未选择'),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _pickDate,
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: '报销日期'),
                        child: Text(formatDate(_date)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _pickTime,
                    child: Text(
                      '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}',
                    ),
                  ),
                ],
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('确认报销')),
      ],
    );
  }
}
