import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/icon_map.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  TxType _type = TxType.expense;

  Future<void> _editCategory(Category? existing, {String? parentId}) async {
    final app = context.read<AppState>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String icon = existing?.icon ?? 'category';
    int color = existing?.color ?? kSelectableColors.first;
    String? selectedParent = existing?.parentId ?? parentId;
    String? nameError;
    final type = existing?.type ?? _type;
    final topCats = app
        .topCategories(type)
        .where((c) => existing == null || c.id != existing.id)
        .toList();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? '新建分类' : '编辑分类'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: '分类名称',
                    errorText: nameError,
                  ),
                  autofocus: true,
                  onChanged: (_) {
                    if (nameError != null) setDlg(() => nameError = null);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: selectedParent,
                  decoration: const InputDecoration(labelText: '父分类（不选为一级分类）'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('无（一级分类）'),
                    ),
                    ...topCats.map(
                      (c) => DropdownMenuItem<String?>(
                        value: c.id,
                        child: Text(c.name),
                      ),
                    ),
                  ],
                  onChanged: (v) => setDlg(() => selectedParent = v),
                ),
                const SizedBox(height: 14),
                const Text(
                  '图标',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kSelectableIcons.map((n) {
                    final selected = icon == n;
                    return SizedBox(
                      width: 44,
                      height: 44,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setDlg(() => icon = n),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selected
                                ? Theme.of(ctx).colorScheme.primaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected
                                  ? Theme.of(ctx).colorScheme.primary
                                  : Colors.black12,
                            ),
                          ),
                          child: Icon(iconFor(n), size: 20),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Text(
                  '颜色',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kSelectableColors.map((c) {
                    final selected = color == c;
                    return SizedBox(
                      width: 44,
                      height: 44,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => setDlg(() => color = c),
                        child: Center(
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Color(c),
                              shape: BoxShape.circle,
                              border: selected
                                  ? Border.all(
                                      color: Theme.of(ctx).colorScheme.primary,
                                      width: 2,
                                    )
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
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  setDlg(() => nameError = '请输入分类名称');
                  return;
                }
                final siblings = selectedParent == null
                    ? app.topCategories(type, includeArchived: true)
                    : app.subCategoriesOf(
                        selectedParent,
                        includeArchived: true,
                      );
                if (siblings.any(
                  (c) =>
                      c.id != existing?.id &&
                      c.name.trim().toLowerCase() == name.toLowerCase(),
                )) {
                  setDlg(() => nameError = '同级已存在同名分类');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final name = nameCtrl.text.trim();
    if (existing == null) {
      app.addCategory(
        name: name,
        type: type,
        parentId: selectedParent,
        icon: icon,
        color: color,
      );
    } else {
      app.updateCategory(
        existing.copyWith(
          name: name,
          parentId: selectedParent,
          clearParent: selectedParent == null,
          icon: icon,
          color: color,
        ),
      );
    }
  }

  Future<void> _deleteCategory(Category c) async {
    final app = context.read<AppState>();
    final candidates = c.parentId == null
        ? app.topCategories(c.type).where((x) => x.id != c.id).toList()
        : app.subCategoriesOf(c.parentId).where((x) => x.id != c.id).toList();
    final hint = c.parentId == null
        ? '删除一级分类不会删除账单。其二级分类会迁移到所选一级分类；不迁移时二级分类会升为一级分类。若账单使用了该分类，不迁移则变为未分类。'
        : '删除二级分类不会删除账单。若账单使用了该分类，可迁移到同级的其他分类；不迁移时账单仍保留原一级分类。';
    String? migrateTo;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('删除分类「${c.name}」'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(hint),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: migrateTo,
                decoration: const InputDecoration(labelText: '迁移账单到（可选）'),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('不迁移（变为未分类）'),
                  ),
                  ...candidates.map(
                    (x) => DropdownMenuItem<String?>(
                      value: x.id,
                      child: Text(
                        x.parentId == null
                            ? x.name
                            : '${app.categoryById(x.parentId)?.name ?? ''} / ${x.name}',
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setDlg(() => migrateTo = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      app.deleteCategory(c.id, migrateToId: migrateTo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final tops = app.topCategories(_type, includeArchived: true);
    return Scaffold(
      appBar: AppBar(
        title: const Text('分类管理'),
        actions: [
          IconButton(
            tooltip: '新增一级分类',
            icon: const Icon(Icons.add),
            onPressed: () => _editCategory(null),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<TxType>(
              segments: const [
                ButtonSegment(
                  value: TxType.expense,
                  label: Text('支出分类'),
                  icon: Icon(Icons.remove_circle_outline),
                ),
                ButtonSegment(
                  value: TxType.income,
                  label: Text('收入分类'),
                  icon: Icon(Icons.add_circle_outline),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ),
          Expanded(
            child: tops.isEmpty
                ? const Center(child: Text('暂无分类'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    itemCount: tops.length,
                    itemBuilder: (ctx, i) {
                      final c = tops[i];
                      final children = app.subCategoriesOf(
                        c.id,
                        includeArchived: true,
                      );
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          children: [
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor: Color(c.color)
                                    .withValues(alpha: 0.15),
                                child: Icon(
                                  iconFor(c.icon),
                                  color: Color(c.color),
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                c.name,
                                style: TextStyle(
                                  decoration: c.isArchived
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              subtitle: Text(
                                c.isArchived
                                    ? '已归档'
                                    : '${children.length} 个二级分类',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: '新增二级分类',
                                    icon: const Icon(
                                      Icons.add_circle_outline,
                                      size: 20,
                                    ),
                                    onPressed: () =>
                                        _editCategory(null, parentId: c.id),
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (v) async {
                                      if (v == 'edit') {
                                        await _editCategory(c);
                                      } else if (v == 'archive') {
                                        app.updateCategory(
                                          c.copyWith(isArchived: !c.isArchived),
                                        );
                                      } else if (v == 'delete') {
                                        await _deleteCategory(c);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      const PopupMenuItem(
                                        value: 'edit',
                                        child: Text('编辑'),
                                      ),
                                      PopupMenuItem(
                                        value: 'archive',
                                        child: Text(
                                          c.isArchived ? '取消归档' : '归档',
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: Text('删除'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (children.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                                child: Column(
                                  children: children.map((sub) {
                                    return ListTile(
                                      dense: true,
                                      contentPadding: const EdgeInsets.only(
                                        left: 8,
                                      ),
                                      leading: Icon(
                                        iconFor(sub.icon),
                                        size: 16,
                                        color: Color(sub.color),
                                      ),
                                      title: Text(
                                        sub.name,
                                        style: TextStyle(
                                          decoration: sub.isArchived
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                      trailing: PopupMenuButton<String>(
                                        onSelected: (v) async {
                                          if (v == 'edit') {
                                            await _editCategory(sub);
                                          } else if (v == 'archive') {
                                            app.updateCategory(
                                              sub.copyWith(
                                                isArchived: !sub.isArchived,
                                              ),
                                            );
                                          } else if (v == 'delete') {
                                            await _deleteCategory(sub);
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(
                                            value: 'edit',
                                            child: Text('编辑'),
                                          ),
                                          PopupMenuItem(
                                            value: 'archive',
                                            child: Text(
                                              sub.isArchived ? '取消归档' : '归档',
                                            ),
                                          ),
                                          const PopupMenuItem(
                                            value: 'delete',
                                            child: Text('删除'),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
