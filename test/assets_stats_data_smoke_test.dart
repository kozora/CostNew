import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:icost_clone/features/assets/assets_page.dart';
import 'package:icost_clone/features/budgets/budgets_page.dart';
import 'package:icost_clone/features/currencies/currencies_page.dart';
import 'package:icost_clone/features/stats/stats_page.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

AppState _dataState() {
  final app = AppState();
  app.data = AppData.empty();
  final now = DateTime.now();
  final ts = now.millisecondsSinceEpoch;
  app.data.books.add(
    Book(
      id: 'b1',
      name: '测试账本',
      currency: 'CNY',
      isDefault: true,
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.data.categories.add(
    Category(
      id: 'c1',
      bookId: 'b1',
      name: '餐饮',
      type: TxType.expense,
      icon: 'restaurant',
      color: 0xFFFF7043,
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.data.accounts.add(
    Account(
      id: 'a1',
      bookId: 'b1',
      name: '现金',
      type: AccountType.cash,
      currency: 'CNY',
      initialBalanceCents: 100000,
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.data.transactions.add(
    TransactionRecord(
      id: 't1',
      bookId: 'b1',
      type: TxType.expense,
      amountCents: 5000,
      categoryId: 'c1',
      accountId: 'a1',
      note: '午饭',
      dateMs: ts,
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.data.budgets.add(
    CategoryBudget(
      id: 'bud1',
      bookId: 'b1',
      categoryId: 'c1',
      amountCents: 10000,
      currency: 'CNY',
      rollover: false,
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.currentBookId = 'b1';
  return app;
}

Widget _wrap(AppState app, Widget child) =>
    ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('StatsPage 有数据可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_dataState(), const StatsPage()));
    await tester.pumpAndSettle();
    expect(find.text('支出分类占比'), findsOneWidget);
    expect(find.text('近 6 个月收支'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('分类排行'), 300);
    expect(find.text('分类排行'), findsOneWidget);
  });

  testWidgets('BudgetsPage 有数据可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_dataState(), const BudgetsPage()));
    await tester.pumpAndSettle();
    expect(find.text('餐饮'), findsWidgets);
    expect(find.textContaining('已用'), findsWidgets);
  });

  testWidgets('AssetsPage 有数据可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_dataState(), const AssetsPage()));
    await tester.pumpAndSettle();
    expect(find.text('现金'), findsWidgets);
    expect(find.text('资产账户'), findsOneWidget);
  });

  testWidgets('CurrenciesPage 有账户概览', (tester) async {
    await tester.pumpWidget(_wrap(_dataState(), const CurrenciesPage()));
    await tester.pumpAndSettle();
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('个账户'), findsWidgets);
  });
}
