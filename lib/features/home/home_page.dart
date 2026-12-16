import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../widgets/transaction_tile.dart';
import '../books/books_page.dart';
import '../data/data_page.dart';
import '../smart/screenshot_import_page.dart';
import '../smart/screenshot_recognize_page.dart';
import '../smart/smart_accounting_settings_page.dart';
import '../smart/smart_text_page.dart';
import '../smart/voice_record_page.dart';
import '../templates/templates_page.dart';
import '../transactions/transaction_editor_page.dart';

class HomeTab extends StatefulWidget {
  const HomeTab({super.key});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
  }

  Future<void> _openEditor([TransactionRecord? initial]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionEditorPage(initial: initial),
      ),
    );
  }

  Future<void> _pickScreenshot() async {
    final app = context.read<AppState>();
    if (!app.settings.smartScreenshotEnabled) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('截图识别功能未开启，请在智能记账设置中开启')));
      return;
    }
    final source = await showModalBottomSheet<ImageSource?>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择账单截图'),
              subtitle: const Text('支持支付宝、微信、云闪付账单详情/支付成功页'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍摄账单截图'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.collections_outlined),
              title: const Text('截图导入（账单列表批量）'),
              subtitle: const Text('一次解析多条账单'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ScreenshotImportPage(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 100,
      );
      if (picked == null || !mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ScreenshotRecognizePage(imagePath: picked.path),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('选择图片失败：$e')));
      }
    }
  }

  void _showBookSwitcher() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Consumer(
          builder: (ctx, ref, _) {
            final a = ctx.watch<AppState>();
            final books = a.sortedBooks.where((b) => !b.isArchived).toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListTile(
                  title: Text(
                    '切换账本',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                ...books.map(
                  (b) => ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Color(b.color).withValues(alpha: 0.15),
                      child: Icon(Icons.book, color: Color(b.color), size: 20),
                    ),
                    title: Text(b.name),
                    subtitle: Text(
                      '本位币 ${b.currency}${b.isDefault ? ' · 默认账本' : ''}',
                    ),
                    trailing: b.id == a.currentBookId
                        ? Icon(
                            Icons.check_circle,
                            color: Theme.of(ctx).colorScheme.primary,
                          )
                        : null,
                    onTap: () {
                      a.switchBook(b.id);
                      Navigator.pop(ctx);
                    },
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('管理账本'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BooksPage()),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  TransactionRecord _draftFromTemplate(Template t, AppState app) {
    final now = app.nowMs();
    return TransactionRecord(
      id: '',
      bookId: app.currentBookId,
      type: t.type,
      amountCents: t.amountCents,
      currency: t.currency,
      exchangeRate: app.exchangeRateFor(t.currency, app.currentBook.currency),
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

  Future<void> _recordFromTemplate(Template t) async {
    final app = context.read<AppState>();
    final needsEdit =
        t.amountCents <= 0 ||
        (t.type == TxType.expense && t.discountCents > t.amountCents) ||
        (t.type == TxType.expense || t.type == TxType.income) &&
            (t.categoryId == null ||
                app.categoryById(t.categoryId) == null ||
                t.accountId == null ||
                app.accountById(t.accountId) == null) ||
        (t.type == TxType.transfer &&
            (t.fromAccountId == null ||
                app.accountById(t.fromAccountId) == null ||
                t.toAccountId == null ||
                app.accountById(t.toAccountId) == null));
    if (needsEdit) {
      await _openEditor(_draftFromTemplate(t, app));
      return;
    }
    final tx = app.instantiateTemplate(t);
    if (tx != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已按模板记账：${t.name} ${formatMoney(t.amountCents, currency: t.currency)}',
          ),
        ),
      );
    }
  }

  bool _txVisible(TransactionRecord tx, AppState app) {
    if (app.settings.showHiddenAccounts) return true;
    return !app.transactionUsesHiddenAccount(tx);
  }

  ({int income, int expense}) _dayTotals(
    List<TransactionRecord> list,
    AppState app,
  ) {
    final book = app.currentBook;
    var income = 0;
    var expense = 0;
    for (final tx in list) {
      if (tx.noCount) continue;
      final rate = tx.exchangeRate ?? app.rateOf(tx.currency, book.currency);
      if (tx.type == TxType.expense) {
        expense += (app.txPaidCents(tx) * rate).round();
      } else if (tx.type == TxType.income) {
        final base = (tx.amountCents * rate).round();
        if (tx.source == 'refund') {
          expense -= base;
        } else {
          income += base;
        }
      }
    }
    if (expense < 0) expense = 0;
    return (income: income, expense: expense);
  }

  Future<bool> _confirmDelete(TransactionRecord tx) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这笔账单？'),
        content: Text(
          '「${tx.note.isEmpty ? '未填写备注' : tx.note}」${formatMoney(tx.amountCents, currency: tx.currency)} 将被删除。',
        ),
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
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final book = app.currentBook;
    final excludeHidden = !app.settings.showHiddenAccounts;
    final summary = app.monthSummary(
      _month,
      excludeHiddenAccounts: excludeHidden,
    );
    final all = app
        .transactionsInMonth(_month)
        .where((t) => _txVisible(t, app))
        .toList();
    final groups = <String, List<TransactionRecord>>{};
    final dayDates = <String, DateTime>{};
    for (final tx in all) {
      final dt = DateTime.fromMillisecondsSinceEpoch(tx.dateMs);
      final key = formatDate(dt);
      groups.putIfAbsent(key, () => []).add(tx);
      dayDates[key] = dt;
    }
    final now = DateTime.now();
    final isCurrentMonth = _month.year == now.year && _month.month == now.month;
    final templates = app.templatesForCurrentBook;
    final totalBudget = app.budgetsForCurrentBook
        .where((b) => b.categoryId == null)
        .toList();
    final totalBudgetItem = totalBudget.isEmpty ? null : totalBudget.first;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _showBookSwitcher,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    book.name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.expand_more, size: 20),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: '智能记账设置',
            icon: const Icon(Icons.auto_awesome_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const SmartAccountingSettingsPage(),
              ),
            ),
          ),
          IconButton(
            tooltip: '数据与导出',
            icon: const Icon(Icons.file_upload_outlined),
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const DataPage())),
          ),
        ],
      ),
      floatingActionButton: GestureDetector(
        onLongPress: () =>
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const TemplatesPage())),
        child: FloatingActionButton(
          tooltip: '记一笔（长按选择模板）',
          onPressed: () => _openEditor(),
          child: const Icon(Icons.add),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async => app.notify(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
          children: [
            _buildSummaryCard(context, app, summary, isCurrentMonth),
            const SizedBox(height: 12),
            _buildQuickActions(context),
            if (templates.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildTemplatesRow(context, app, templates),
            ],
            if (totalBudgetItem != null) ...[
              const SizedBox(height: 12),
              _buildBudgetCard(context, app, totalBudgetItem),
            ],
            const SizedBox(height: 16),
            if (all.isEmpty)
              _buildEmpty()
            else
              ...groups.entries.map((e) {
                final list = e.value;
                final totals = _dayTotals(list, app);
                final dt = dayDates[e.key]!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                      child: Row(
                        children: [
                          Text(
                            relativeDayLabel(dt),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            formatDayHeader(dt).split(' ').last,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          if (totals.expense > 0)
                            Text(
                              '支 ${formatMoney(totals.expense, currency: book.currency)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: kExpenseColor,
                              ),
                            ),
                          if (totals.expense > 0 && totals.income > 0)
                            const SizedBox(width: 8),
                          if (totals.income > 0)
                            Text(
                              '收 ${formatMoney(totals.income, currency: book.currency)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: kIncomeColor,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Card(
                      child: Column(
                        children: [
                          for (var i = 0; i < list.length; i++) ...[
                            Dismissible(
                              key: ValueKey(list[i].id),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 20),
                                decoration: BoxDecoration(
                                  color: Colors.red.withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.white,
                                ),
                              ),
                              confirmDismiss: (_) => _confirmDelete(list[i]),
                              onDismissed: (_) {
                                app.deleteTransaction(list[i].id);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('账单已删除')),
                                  );
                                }
                              },
                              child: TransactionTile(
                                tx: list[i],
                                onTap: () => _openEditor(list[i]),
                              ),
                            ),
                            if (i != list.length - 1)
                              const Divider(indent: 68, height: 1),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(
    BuildContext context,
    AppState app,
    ({int income, int expense}) summary,
    bool isCurrentMonth,
  ) {
    final book = app.currentBook;
    final balance = summary.income - summary.expense;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2E7D5B), Color(0xFF1F5F46)],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => setState(
                  () => _month = DateTime(_month.year, _month.month - 1, 1),
                ),
                icon: const Icon(Icons.chevron_left, color: Colors.white),
                tooltip: '上一月',
              ),
              Expanded(
                child: Center(
                  child: Text(
                    '${_month.year}年${_month.month.toString().padLeft(2, '0')}月',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: isCurrentMonth
                    ? null
                    : () => setState(
                        () =>
                            _month = DateTime(_month.year, _month.month + 1, 1),
                      ),
                icon: Icon(
                  Icons.chevron_right,
                  color: Colors.white.withValues(
                    alpha: isCurrentMonth ? 0.35 : 1,
                  ),
                ),
                tooltip: '下一月',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: _summaryItem(
                  '支出',
                  formatMoney(summary.expense, currency: book.currency),
                ),
              ),
              Container(width: 1, height: 34, color: Colors.white24),
              Expanded(
                child: _summaryItem(
                  '收入',
                  formatMoney(summary.income, currency: book.currency),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '结余 ${formatMoney(balance, currency: book.currency)}',
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
        const SizedBox(height: 4),
        FittedBox(
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    final actions = <({IconData icon, String label, VoidCallback onTap})>[
      (
        icon: Icons.document_scanner_outlined,
        label: '智能截图',
        onTap: _pickScreenshot,
      ),
      (
        icon: Icons.collections_outlined,
        label: '截图导入',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const ScreenshotImportPage())),
      ),
      (
        icon: Icons.edit_note,
        label: '文本记账',
        onTap: () =>
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const SmartTextPage())),
      ),
      (
        icon: Icons.mic_none,
        label: '语音记账',
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const VoiceRecordPage())),
      ),
      (
        icon: Icons.bolt,
        label: '模板记账',
        onTap: () =>
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const TemplatesPage())),
      ),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: actions.map((a) {
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: a.onTap,
              child: Container(
                width: 78,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.black.withValues(alpha: 0.05),
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      a.icon,
                      size: 22,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 5),
                    Text(a.label, style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTemplatesRow(
    BuildContext context,
    AppState app,
    List<Template> templates,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              '模板快捷记账',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const TemplatesPage())),
              child: const Text('管理'),
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: templates.take(8).map((t) {
              final amount = t.amountCents > 0
                  ? formatMoney(t.amountCents, currency: t.currency)
                  : '补录金额';
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  avatar: const Icon(Icons.bolt, size: 16),
                  label: Text(
                    '${t.name} · $amount',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () => _recordFromTemplate(t),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildBudgetCard(
    BuildContext context,
    AppState app,
    CategoryBudget budget,
  ) {
    final excludeHidden = !app.settings.showHiddenAccounts;
    final spent = app.budgetSpentCents(
      budget,
      _month,
      excludeHiddenAccounts: excludeHidden,
    );
    final limit = app.budgetEffectiveLimitCents(
      budget,
      _month,
      excludeHiddenAccounts: excludeHidden,
    );
    final remain = limit - spent;
    final ratio = limit <= 0 ? 0.0 : (spent / limit).clamp(0.0, 1.0);
    final color = remain < 0
        ? kExpenseColor
        : (ratio > 0.8 ? Colors.orange : kIncomeColor);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.pie_chart_outline, size: 18),
                const SizedBox(width: 6),
                const Text(
                  '本月总预算',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const Spacer(),
                Text(
                  remain >= 0
                      ? '剩余 ${formatMoney(remain, currency: app.currentBook.currency)}'
                      : '超支 ${formatMoney(-remain, currency: app.currentBook.currency)}',
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: Colors.black12,
                color: color,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '已用 ${formatMoney(spent, currency: app.currentBook.currency)} / 额度 ${formatMoney(limit, currency: app.currentBook.currency)}',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Padding(
      padding: const EdgeInsets.only(top: 56),
      child: Column(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 64,
            color: Colors.black.withValues(alpha: 0.15),
          ),
          const SizedBox(height: 12),
          const Text(
            '本月还没有账单',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            '点击右下角 + 记一笔，或试试智能截图记账',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('手动记一笔'),
          ),
        ],
      ),
    );
  }
}
