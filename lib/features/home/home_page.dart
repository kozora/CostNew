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
          child: const Icon(Icons.add, size: 28),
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
                      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                      child: Row(
                        children: [
                          Text(
                            relativeDayLabel(dt),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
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
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: kExpenseColor.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '支 ${formatMoney(totals.expense, currency: book.currency)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: kExpenseColor,
                                ),
                              ),
                            ),
                          if (totals.expense > 0 && totals.income > 0)
                            const SizedBox(width: 6),
                          if (totals.income > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: kIncomeColor.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '收 ${formatMoney(totals.income, currency: book.currency)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: kIncomeColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(kCardRadius),
                        boxShadow: kSoftShadow(),
                      ),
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
                                  color: kExpenseColor.withValues(alpha: 0.9),
                                  borderRadius: BorderRadius.circular(
                                    kCardRadius,
                                  ),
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
                              Divider(
                                indent: 76,
                                height: 0.5,
                                thickness: 0.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant
                                    .withValues(alpha: 0.5),
                              ),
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
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: kSoftShadow(const Color(0x3314604A)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [kHeroTop, kHeroBottom],
            ),
          ),
          child: Stack(
            children: [
              Positioned(right: -46, top: -52, child: _decoCircle(150, 0.10)),
              Positioned(left: -34, bottom: -46, child: _decoCircle(110, 0.07)),
              Column(
                children: [
                  Row(
                    children: [
                      _monthArrow(
                        Icons.chevron_left,
                        enabled: true,
                        onTap: () => setState(
                          () => _month = DateTime(
                            _month.year,
                            _month.month - 1,
                            1,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            '${_month.year}年${_month.month.toString().padLeft(2, '0')}月',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      ),
                      _monthArrow(
                        Icons.chevron_right,
                        enabled: !isCurrentMonth,
                        onTap: isCurrentMonth
                            ? null
                            : () => setState(
                                () => _month =
                                    DateTime(_month.year, _month.month + 1, 1),
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _summaryItem(
                          '支出',
                          formatMoney(summary.expense, currency: book.currency),
                          Icons.south_west,
                          const Color(0xFFFFD9CF),
                        ),
                      ),
                      Container(width: 1, height: 46, color: Colors.white24),
                      Expanded(
                        child: _summaryItem(
                          '收入',
                          formatMoney(summary.income, currency: book.currency),
                          Icons.north_east,
                          const Color(0xFFC9F5E0),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '本月结余',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatMoney(balance, currency: book.currency),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _decoCircle(double size, double alpha) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: alpha),
        shape: BoxShape.circle,
      ),
    );
  }

  Widget _monthArrow(
    IconData icon, {
    required bool enabled,
    VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: enabled ? 0.18 : 0.08),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 30,
          height: 30,
          child: Icon(
            icon,
            size: 18,
            color: Colors.white.withValues(alpha: enabled ? 1 : 0.4),
          ),
        ),
      ),
    );
  }

  Widget _summaryItem(String label, String value, IconData icon, Color tint) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.22),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 13, color: tint),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 12,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FittedBox(
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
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
      clipBehavior: Clip.none,
      child: Row(
        children: actions.asMap().entries.map((entry) {
          final i = entry.key;
          final a = entry.value;
          final color = kQuickActionPalette[i % kQuickActionPalette.length];
          return Padding(
            padding: EdgeInsets.only(right: i == actions.length - 1 ? 0 : 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: a.onTap,
              child: Container(
                width: 86,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: kSoftShadow(),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(a.icon, size: 21, color: color),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      a.label,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest,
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
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: kHeroTop.withValues(alpha: 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.receipt_long_outlined,
              size: 44,
              color: kHeroTop.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            '本月还没有账单',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            '点击右下角 + 记一笔，或试试智能截图记账',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('手动记一笔'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }
}
