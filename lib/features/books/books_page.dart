import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/icon_map.dart';
import '../../core/money.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';

/// 账本管理页：多账本列表、切换当前账本、新建、编辑、复制、归档与删除。
class BooksPage extends StatelessWidget {
  const BooksPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final books = app.sortedBooks;
    final active = books.where((b) => !b.isArchived).toList();
    final archived = books.where((b) => b.isArchived).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('账本'),
        actions: [
          IconButton(
            tooltip: '添加账本',
            icon: const Icon(Icons.add),
            onPressed: () => _showBookEditor(context),
          ),
        ],
      ),
      body: books.isEmpty
          ? const Center(child: Text('暂无账本，点击右上角 + 添加'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                _SectionLabel(text: '我的账本（${active.length}）'),
                const SizedBox(height: 6),
                ...active.map((b) => _BookCard(book: b)),
                if (archived.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _SectionLabel(text: '已归档（${archived.length}）'),
                  const SizedBox(height: 6),
                  ...archived.map((b) => _BookCard(book: b)),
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

class _BookCard extends StatelessWidget {
  const _BookCard({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final isCurrent = app.currentBookId == book.id;
    final count = app.liveTransactions.where((t) => t.bookId == book.id).length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        color: isCurrent ? scheme.primaryContainer : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (isCurrent) return;
            app.switchBook(book.id);
            _snack(context, '已切换到「${book.name}」');
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: Color(book.color),
                  foregroundColor: Colors.white,
                  child: Icon(iconFor(book.icon), size: 20),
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
                              book.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (isCurrent) _badge(context, '当前', scheme.primary),
                          if (book.isDefault)
                            _badge(context, '默认', scheme.tertiary),
                          if (book.isArchived)
                            _badge(context, '已归档', scheme.outline),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$count 笔账单 · 本位币 ${book.currency}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '账本操作',
                  onSelected: (v) => _onMenu(context, v),
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(value: 'edit', child: Text('编辑')),
                    if (!book.isDefault)
                      const PopupMenuItem(
                        value: 'default',
                        child: Text('设为默认'),
                      ),
                    const PopupMenuItem(value: 'copy', child: Text('复制账本')),
                    PopupMenuItem(
                      value: 'archive',
                      enabled: !book.isDefault,
                      child: Text(book.isArchived ? '取消归档' : '归档'),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      enabled: !book.isDefault,
                      child: const Text('删除'),
                    ),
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
      case 'edit':
        _showBookEditor(context, book: book);
        break;
      case 'default':
        app.setDefaultBook(book.id);
        _snack(context, '已将「${book.name}」设为默认账本');
        break;
      case 'copy':
        _showCopyDialog(context, book);
        break;
      case 'archive':
        app.archiveBook(book.id, !book.isArchived);
        _snack(context, book.isArchived ? '已取消归档' : '已归档');
        break;
      case 'delete':
        _confirmDelete(context, book);
        break;
    }
  }
}

Widget _fieldLabel(BuildContext context, String text) {
  return Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );
}

Future<void> _showBookEditor(BuildContext context, {Book? book}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => _BookEditorDialog(book: book),
  );
  if (saved == true && context.mounted) {
    _snack(context, book == null ? '已添加账本' : '已保存账本');
  }
}

Future<void> _showCopyDialog(BuildContext context, Book book) async {
  final ctrl = TextEditingController(text: '${book.name} 副本');
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('复制账本'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: '新账本名称'),
          ),
          const SizedBox(height: 8),
          const Text(
            '将复制分类、账户、模板、预算和账单；周期入账、分期计划与存钱计划不会复制。',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: const Text('复制'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  if (name == null || !context.mounted) return;
  final copied = context.read<AppState>().copyBook(book.id, newName: name);
  if (copied != null) {
    _snack(context, '已复制为「${copied.name}」');
  }
}

Future<void> _confirmDelete(BuildContext context, Book book) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('删除账本'),
      content: Text(
        '删除「${book.name}」将同时删除该账本下的全部账单、账户、分类、模板、预算等数据，且不可恢复。确定删除吗？',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(ctx).colorScheme.error,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    context.read<AppState>().deleteBook(book.id);
    _snack(context, '已删除账本「${book.name}」');
  }
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class _BookEditorDialog extends StatefulWidget {
  const _BookEditorDialog({this.book});

  final Book? book;

  @override
  State<_BookEditorDialog> createState() => _BookEditorDialogState();
}

class _BookEditorDialogState extends State<_BookEditorDialog> {
  late final TextEditingController _nameCtrl;
  late String _currency;
  late String _icon;
  late int _color;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.book?.name ?? '');
    _currency = widget.book?.currency ?? 'CNY';
    _icon = widget.book?.icon ?? 'book';
    _color = widget.book?.color ?? kSelectableColors.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入账本名称');
      return;
    }
    final app = context.read<AppState>();
    if (widget.book == null) {
      app.addBook(name: name, currency: _currency, icon: _icon, color: _color);
    } else {
      app.updateBook(
        widget.book!.copyWith(
          name: name,
          // 本位币创建后保持不变，避免已有账单/账户的汇率与金额口径被改写。
          currency: widget.book!.currency,
          icon: _icon,
          color: _color,
        ),
      );
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = <int>{...kSelectableColors, _color}.toList();

    return AlertDialog(
      title: Text(widget.book == null ? '添加账本' : '编辑账本'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                maxLength: 20,
                decoration: InputDecoration(
                  labelText: '账本名称',
                  hintText: '不超过 8 个汉字',
                  errorText: _error,
                ),
              ),
              _fieldLabel(
                context,
                widget.book == null ? '币种' : '币种（本位币创建后不可修改）',
              ),
              DropdownButtonFormField<String>(
                initialValue: _currency,
                isExpanded: true,
                items: kSupportedCurrencies
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text('$c · ${currencySymbol(c)}'),
                      ),
                    )
                    .toList(),
                onChanged: widget.book == null
                    ? (v) {
                        if (v != null) setState(() => _currency = v);
                      }
                    : null,
              ),
              _fieldLabel(context, '图标'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kSelectableIcons.map((ic) {
                  final selected = _icon == ic;
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _icon = ic),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: selected
                            ? scheme.primaryContainer
                            : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                        border: selected
                            ? Border.all(color: scheme.primary, width: 1.5)
                            : null,
                      ),
                      child: Icon(iconFor(ic), size: 22),
                    ),
                  );
                }).toList(),
              ),
              _fieldLabel(context, '颜色'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: colors.map((c) {
                  final selected = _color == c;
                  return InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => setState(() => _color = c),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(color: scheme.onSurface, width: 2.5)
                            : null,
                      ),
                      child: selected
                          ? const Icon(
                              Icons.check,
                              size: 16,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  );
                }).toList(),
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
