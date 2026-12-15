import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:icost_clone/features/transactions/transaction_editor_page.dart';
import 'package:icost_clone/core/seed_data.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

Widget _wrap(Widget child) {
  return ChangeNotifierProvider<AppState>(
    create: (_) => AppState(),
    child: MaterialApp(home: child),
  );
}

void main() {
  testWidgets('新建记账页可渲染并带必填校验', (tester) async {
    await tester.pumpWidget(_wrap(const TransactionEditorPage()));
    expect(find.text('记账'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('支出'), findsWidgets);

    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.text('请输入大于 0 的金额'), findsOneWidget);
  });

  testWidgets('新建预填页填充金额', (tester) async {
    final draft = TransactionRecord(
      id: '',
      bookId: '',
      type: TxType.expense,
      amountCents: 1234,
      dateMs: DateTime.now().millisecondsSinceEpoch,
      createdAt: 0,
      updatedAt: 0,
    );
    await tester.pumpWidget(_wrap(TransactionEditorPage(initial: draft)));
    expect(find.text('记账'), findsOneWidget);
    expect(find.text('12.34'), findsOneWidget);
  });

  testWidgets('编辑已有支出页显示退款与报销入口', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now().millisecondsSinceEpoch;
    final data = AppData.empty();
    data.books.add(
      Book(
        id: 'b1',
        name: '默认账本',
        isDefault: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final cats = buildDefaultCategories('b1');
    data.categories.addAll(cats);
    data.accounts.addAll(buildDefaultAccounts('b1', 'CNY'));
    final tx = TransactionRecord(
      id: 't1',
      bookId: 'b1',
      type: TxType.expense,
      amountCents: 1000,
      categoryId: cats.first.id,
      accountId: data.accounts.first.id,
      dateMs: now,
      createdAt: now,
      updatedAt: now,
    );
    data.transactions.add(tx);
    final app = AppState()
      ..data = data
      ..currentBookId = 'b1';
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: app,
        child: MaterialApp(home: TransactionEditorPage(initial: tx)),
      ),
    );
    expect(find.text('编辑账单'), findsOneWidget);
    expect(find.text('退款'), findsWidgets);
    expect(find.text('报销'), findsWidgets);
  });
}
