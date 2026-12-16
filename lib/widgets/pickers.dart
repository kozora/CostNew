import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/icon_map.dart';
import '../core/money.dart';
import '../models/models.dart';
import '../state/app_state.dart';

/// 选择账户的返回结果。
///
/// [id] 为 null 表示选择了“不选择账户”（仅在 allowNone 为 true 时出现）。
class AccountPick {
  final String? id;
  const AccountPick(this.id);
}

/// 账户选择底部弹窗。返回 null 表示取消。
Future<AccountPick?> pickAccountSheet(
  BuildContext context, {
  String? selectedId,
  bool allowNone = false,
  String? title,
}) {
  final app = context.read<AppState>();
  // 新选账户时不提供已归档账户；仅当当前已选账户已被归档时保留它以便编辑旧账单。
  var accounts = app.accountsSelectable();
  final selected = app.accountById(selectedId);
  if (selected != null && !accounts.any((a) => a.id == selected.id)) {
    accounts = [selected, ...accounts];
  }
  return showModalBottomSheet<AccountPick>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _AccountSheet(
      accounts: accounts,
      selectedId: selectedId,
      allowNone: allowNone,
      title: title ?? '选择账户',
      app: app,
    ),
  );
}

class _AccountSheet extends StatefulWidget {
  final List<Account> accounts;
  final String? selectedId;
  final bool allowNone;
  final String title;
  final AppState app;

  const _AccountSheet({
    required this.accounts,
    required this.selectedId,
    required this.allowNone,
    required this.title,
    required this.app,
  });

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.accounts.where((a) {
      if (q.isEmpty) return true;
      return a.name.toLowerCase().contains(q) ||
          a.cardTail.toLowerCase().contains(q);
    }).toList();

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜索账户名称 / 尾号',
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            const SizedBox(height: 8),
            if (widget.allowNone)
              ListTile(
                leading: const Icon(Icons.block),
                title: const Text('不选择账户'),
                onTap: () => Navigator.of(context).pop(const AccountPick(null)),
              ),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('没有匹配的账户'))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final a = list[i];
                        final selected = a.id == widget.selectedId;
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: Color(a.color),
                            child: Icon(
                              iconFor(a.icon),
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          title: Text(a.name),
                          subtitle: Text(
                            '${a.type.label} · 余额 ${formatMoney(widget.app.accountBalanceCents(a), currency: a.currency)}${a.isArchived ? ' · 已归档' : ''}',
                          ),
                          trailing: selected
                              ? const Icon(
                                  Icons.check_circle,
                                  color: Colors.green,
                                )
                              : null,
                          onTap: () =>
                              Navigator.of(context).pop(AccountPick(a.id)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 分类选择底部弹窗。返回 null 表示取消。
/// 选中的 top 是一级分类，sub 是二级分类（可为空）。
Future<({Category? top, Category? sub})?> pickCategorySheet(
  BuildContext context,
  TxType type, {
  String? selectedTopId,
  String? selectedSubId,
}) {
  final app = context.read<AppState>();
  return showModalBottomSheet<({Category? top, Category? sub})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _CategorySheet(
      type: type,
      selectedTopId: selectedTopId,
      selectedSubId: selectedSubId,
      app: app,
    ),
  );
}

class _CategorySheet extends StatefulWidget {
  final TxType type;
  final String? selectedTopId;
  final String? selectedSubId;
  final AppState app;

  const _CategorySheet({
    required this.type,
    required this.selectedTopId,
    required this.selectedSubId,
    required this.app,
  });

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  String _q = '';
  Category? _top;

  @override
  Widget build(BuildContext context) {
    final top = _top;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 16, 8),
              child: Row(
                children: [
                  if (top != null)
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => setState(() {
                        _top = null;
                        _q = '';
                      }),
                    )
                  else
                    const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      top == null ? '选择分类' : '选择二级分类 · ${top.name}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜索分类',
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: top == null ? _buildTopList() : _buildSubList(top)),
          ],
        ),
      ),
    );
  }

  Widget _buildTopList() {
    final q = _q.trim().toLowerCase();
    if (q.isNotEmpty) {
      final all = widget.app
          .categoriesForBook()
          .where((c) => c.type == widget.type && !c.isArchived)
          .where((c) => c.name.toLowerCase().contains(q))
          .toList();
      if (all.isEmpty) {
        return const Center(child: Text('没有匹配的分类'));
      }
      return ListView(
        children: all.map((c) {
          final parent = c.parentId == null
              ? null
              : widget.app.categoryById(c.parentId);
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: Color(c.color),
              child: Icon(iconFor(c.icon), color: Colors.white, size: 18),
            ),
            title: Text(c.name),
            subtitle: parent == null ? null : Text(parent.name),
            onTap: () => Navigator.of(context).pop(
              c.parentId == null ? (top: c, sub: null) : (top: parent, sub: c),
            ),
          );
        }).toList(),
      );
    }
    final tops = widget.app.topCategories(widget.type);
    if (tops.isEmpty) {
      return const Center(child: Text('暂无分类'));
    }
    return ListView(
      children: tops.map((c) {
        final subs = widget.app.subCategoriesOf(c.id);
        final selected = c.id == widget.selectedTopId;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: Color(c.color),
            child: Icon(iconFor(c.icon), color: Colors.white, size: 18),
          ),
          title: Text(c.name),
          subtitle: subs.isEmpty ? null : Text('${subs.length} 个子分类'),
          trailing: selected
              ? const Icon(Icons.check_circle, color: Colors.green)
              : (subs.isEmpty ? null : const Icon(Icons.chevron_right)),
          onTap: () {
            if (subs.isEmpty) {
              Navigator.of(context).pop((top: c, sub: null));
            } else {
              setState(() => _top = c);
            }
          },
        );
      }).toList(),
    );
  }

  Widget _buildSubList(Category top) {
    final subs = widget.app.subCategoriesOf(top.id);
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.format_list_bulleted),
          title: const Text('仅选择一级分类'),
          trailing:
              (widget.selectedTopId == top.id &&
                  (widget.selectedSubId == null ||
                      widget.selectedSubId!.isEmpty))
              ? const Icon(Icons.check_circle, color: Colors.green)
              : null,
          onTap: () => Navigator.of(context).pop((top: top, sub: null)),
        ),
        if (subs.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('该分类下没有二级分类')),
          )
        else
          ...subs.map((s) {
            final selected = s.id == widget.selectedSubId;
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: Color(s.color),
                child: Icon(iconFor(s.icon), color: Colors.white, size: 18),
              ),
              title: Text(s.name),
              trailing: selected
                  ? const Icon(Icons.check_circle, color: Colors.green)
                  : null,
              onTap: () => Navigator.of(context).pop((top: top, sub: s)),
            );
          }),
      ],
    );
  }
}

const Map<String, String> _currencyNames = {
  'CNY': '人民币',
  'USD': '美元',
  'EUR': '欧元',
  'JPY': '日元',
  'TWD': '新台币',
  'HKD': '港币',
  'KRW': '韩元',
  'GBP': '英镑',
  'MOP': '澳门元',
  'AUD': '澳元',
  'THB': '泰铢',
  'CAD': '加拿大元',
  'NZD': '新西兰元',
  'SGD': '新加坡元',
  'AED': '阿联酋迪拉姆',
  'MYR': '马来西亚林吉特',
  'INR': '印度卢比',
  'IDR': '印尼盾',
  'RUB': '俄罗斯卢布',
  'PHP': '菲律宾比索',
  'VND': '越南盾',
  'CHF': '瑞士法郎',
  'TRY': '土耳其里拉',
};

/// 币种选择底部弹窗。返回 null 表示取消。
Future<String?> pickCurrencySheet(BuildContext context, String current) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _CurrencySheet(current: current.toUpperCase()),
  );
}

class _CurrencySheet extends StatefulWidget {
  final String current;
  const _CurrencySheet({required this.current});

  @override
  State<_CurrencySheet> createState() => _CurrencySheetState();
}

class _CurrencySheetState extends State<_CurrencySheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = kSupportedCurrencies
        .where(
          (c) =>
              q.isEmpty ||
              c.toLowerCase().contains(q) ||
              (_currencyNames[c] ?? '').toLowerCase().contains(q),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '选择币种',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: '搜索币种代码 / 名称',
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('没有匹配的币种'))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final code = list[i];
                        return ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              currencySymbol(code),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          title: Text('$code · ${_currencyNames[code] ?? ''}'),
                          trailing: code == widget.current
                              ? const Icon(
                                  Icons.check_circle,
                                  color: Colors.green,
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(code),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
