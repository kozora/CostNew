import '../../models/models.dart';

/// 账单列表的轻量筛选条件（纯逻辑，可单测）。
class TransactionFilter {
  final Set<TxType> types;
  final String? categoryId;
  final String? accountId;
  final int? startMs;
  final int? endMs;
  final String keyword;
  final bool includeDeleted;

  const TransactionFilter({
    this.types = const {},
    this.categoryId,
    this.accountId,
    this.startMs,
    this.endMs,
    this.keyword = '',
    this.includeDeleted = false,
  });

  bool get isActive =>
      types.isNotEmpty ||
      categoryId != null ||
      accountId != null ||
      startMs != null ||
      endMs != null ||
      keyword.trim().isNotEmpty;

  bool matches(TransactionRecord tx) {
    if (!includeDeleted && tx.deletedAt != null) return false;
    if (types.isNotEmpty && !types.contains(tx.type)) return false;
    if (categoryId != null &&
        tx.categoryId != categoryId &&
        tx.subCategoryId != categoryId) {
      return false;
    }
    if (accountId != null) {
      final hit =
          tx.accountId == accountId ||
          tx.fromAccountId == accountId ||
          tx.toAccountId == accountId ||
          tx.paymentParts.any((p) => p.accountId == accountId);
      if (!hit) return false;
    }
    if (startMs != null && tx.dateMs < startMs!) return false;
    if (endMs != null && tx.dateMs > endMs!) return false;
    final q = keyword.trim().toLowerCase();
    if (q.isNotEmpty) {
      final has =
          tx.note.toLowerCase().contains(q) ||
          (tx.merchant ?? '').toLowerCase().contains(q) ||
          tx.tags.any((t) => t.toLowerCase().contains(q));
      if (!has) return false;
    }
    return true;
  }

  List<TransactionRecord> apply(Iterable<TransactionRecord> list) =>
      list.where(matches).toList();
}
