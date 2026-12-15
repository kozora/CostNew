import 'package:flutter_test/flutter_test.dart';
import 'package:icost_clone/features/transactions/transaction_filters.dart';
import 'package:icost_clone/models/models.dart';

TransactionRecord _tx(
  String id, {
  TxType type = TxType.expense,
  String note = '',
  int dateMs = 0,
  String? categoryId,
  String? accountId,
  List<String> tags = const [],
}) {
  return TransactionRecord(
    id: id,
    bookId: 'b1',
    type: type,
    amountCents: 100,
    note: note,
    dateMs: dateMs,
    categoryId: categoryId,
    accountId: accountId,
    tags: tags,
    createdAt: 0,
    updatedAt: 0,
  );
}

void main() {
  test('按类型筛选', () {
    final list = [_tx('a'), _tx('b', type: TxType.income)];
    final f = TransactionFilter(types: {TxType.income});
    expect(f.apply(list).map((e) => e.id).toList(), ['b']);
  });

  test('按关键词/分类/账户/时间筛选', () {
    final list = [
      _tx('a', note: '午餐 火锅', dateMs: 1000, categoryId: 'c1', accountId: 'a1'),
      _tx('b', note: '打车', dateMs: 2000),
    ];
    expect(TransactionFilter(keyword: '火锅').apply(list).single.id, 'a');
    expect(TransactionFilter(categoryId: 'c1').apply(list).single.id, 'a');
    expect(TransactionFilter(accountId: 'a1').apply(list).single.id, 'a');
    expect(TransactionFilter(startMs: 1500).apply(list).single.id, 'b');
  });
}
