import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:icost_clone/core/theme.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';
import 'package:icost_clone/widgets/transaction_tile.dart';

void main() {
  test('transactionAmountPrefix 支出/收入/转账', () {
    expect(transactionAmountPrefix(TxType.expense), '-');
    expect(transactionAmountPrefix(TxType.income), '+');
    expect(transactionAmountPrefix(TxType.transfer), '');
  });

  test('transactionAmountColor 支出红/收入绿/转账蓝', () {
    expect(transactionAmountColor(TxType.expense), kExpenseColor);
    expect(transactionAmountColor(TxType.income), kIncomeColor);
    expect(transactionAmountColor(TxType.transfer), kTransferColor);
  });

  testWidgets('TransactionTile 无分类时显示未分类和金额前缀', (tester) async {
    final tx = TransactionRecord(
      id: 't1',
      bookId: 'b1',
      type: TxType.expense,
      amountCents: 1234,
      dateMs: 0,
      createdAt: 0,
      updatedAt: 0,
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>(
        create: (_) => AppState(),
        child: MaterialApp(
          home: Scaffold(body: TransactionTile(tx: tx)),
        ),
      ),
    );
    expect(find.text('未分类'), findsOneWidget);
    expect(find.text('-¥12.34'), findsOneWidget);
  });
}
