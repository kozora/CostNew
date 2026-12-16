import '../../core/money.dart';
import '../../models/models.dart';

/// 交易编辑页的纯逻辑（不依赖 Flutter，可单测）。

/// 组合支付分项金额求和（分）。
int combinedPartsSumCents(Iterable<int> amounts) =>
    amounts.fold(0, (a, b) => a + b);

/// 当前类型是否处于“组合支付”状态（仅支出支持）。
bool editorCombinedActive(TxType type, bool combined) =>
    type == TxType.expense && combined;

/// 记账记录主账户：转账与组合支付不使用单一 accountId。
String? editorPrimaryAccountId({
  required TxType type,
  required bool combined,
  required String? accountId,
}) => type == TxType.transfer || editorCombinedActive(type, combined)
    ? null
    : accountId;

/// 编辑页实付金额：支出 = 金额 - 优惠。
int editorPaidCents(int amountCents, int discountCents) {
  final v = amountCents - discountCents;
  return v < 0 ? 0 : v;
}

/// 校验编辑表单，返回错误文案；null 表示通过。
String? validateEditorFields({
  required TxType type,
  required int? amountCents,
  required bool hasCategory,
  required String? accountId,
  required String? fromAccountId,
  required String? toAccountId,
  required bool combined,
  required List<int> partAmounts,
  required List<String?> partAccountIds,
  required int discountCents,
  required int feeCents,
  required bool hasDateTime,
  String currency = 'CNY',
}) {
  if (amountCents == null || amountCents <= 0) return '请输入大于 0 的金额';
  if (discountCents < 0) return '优惠金额不能为负';
  if (type == TxType.expense && discountCents > amountCents) {
    return '优惠金额不能超过支出金额';
  }
  if (feeCents < 0) return '手续费不能为负';
  if (!hasDateTime) return '请选择日期时间';
  if (type != TxType.transfer && !hasCategory) return '请选择分类';

  if (type == TxType.transfer) {
    if (fromAccountId == null || fromAccountId.isEmpty) {
      return '请选择转出账户';
    }
    if (toAccountId == null || toAccountId.isEmpty) {
      return '请选择转入账户';
    }
    if (fromAccountId == toAccountId) return '转出账户与转入账户不能相同';
    return null;
  }

  if (combined) {
    if (partAmounts.length < 2) return '组合支付至少需要两个账户';
    for (var i = 0; i < partAmounts.length; i++) {
      final acc = i < partAccountIds.length ? partAccountIds[i] : null;
      if (acc == null || acc.isEmpty) {
        return '请选择第${i + 1}个分项账户';
      }
      if (partAmounts[i] <= 0) {
        return '第${i + 1}个分项金额必须大于 0';
      }
    }
    final paid = editorPaidCents(amountCents, discountCents);
    final sum = combinedPartsSumCents(partAmounts);
    if (sum != paid) {
      return '组合支付分项合计 ${formatMoney(sum, currency: currency)} 与实付金额 ${formatMoney(paid, currency: currency)} 不一致';
    }
    return null;
  }

  if (accountId == null || accountId.isEmpty) return '请选择账户';
  return null;
}

/// 标签输入拆分：支持中英文逗号、换行。
List<String> parseTagInput(String raw) {
  return raw
      .split(RegExp(r'[,，\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

/// 合并去重后的标签列表。
List<String> mergeTags(List<String> existing, String rawInput) {
  final out = List<String>.from(existing);
  for (final t in parseTagInput(rawInput)) {
    if (!out.contains(t)) out.add(t);
  }
  return out;
}
