import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:icost_clone/core/seed_data.dart';
import 'package:icost_clone/features/data/data_page.dart';
import 'package:icost_clone/features/home/home_page.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

AppState _seedState() {
  final app = AppState();
  final now = DateTime.now();
  final ts = now.millisecondsSinceEpoch;
  final book = Book(
    id: 'book-test',
    name: '默认账本',
    currency: 'CNY',
    isDefault: true,
    createdAt: ts,
    updatedAt: ts,
  );
  app.data = AppData.empty();
  app.data.books.add(book);
  app.data.categories.addAll(buildDefaultCategories(book.id, now: now));
  app.data.accounts.addAll(
    buildDefaultAccounts(book.id, book.currency, now: now),
  );
  app.currentBookId = book.id;
  app.initialized = true;
  return app;
}

Widget _wrap(AppState app, Widget child) =>
    ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('HomeTab 空账本渲染统计卡片与空态', (tester) async {
    final app = _seedState();
    await tester.pumpWidget(_wrap(app, const HomeTab()));
    await tester.pump();
    expect(find.text('默认账本'), findsOneWidget);
    expect(find.text('支出'), findsOneWidget);
    expect(find.text('收入'), findsOneWidget);
    expect(find.textContaining('结余'), findsOneWidget);
    expect(find.text('本月还没有账单'), findsOneWidget);
    expect(find.text('智能截图'), findsOneWidget);
    expect(find.text('文本记账'), findsOneWidget);
  });

  testWidgets('HomeTab 有账单时展示交易项与当日汇总', (tester) async {
    final app = _seedState();
    final food = app
        .topCategories(TxType.expense)
        .firstWhere((c) => c.name == '餐饮');
    final wechat = app.accountsForBook().firstWhere((a) => a.name == '微信钱包');
    final now = DateTime.now().millisecondsSinceEpoch;
    app.addTransaction(
      TransactionRecord(
        id: 't1',
        bookId: app.currentBookId,
        type: TxType.expense,
        amountCents: 2500,
        currency: 'CNY',
        accountId: wechat.id,
        categoryId: food.id,
        note: '午饭',
        dateMs: now,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await tester.pumpWidget(_wrap(app, const HomeTab()));
    await tester.pump();
    expect(find.text('午饭'), findsWidgets);
    expect(find.textContaining('-¥25.00'), findsWidgets);
    expect(find.textContaining('支 ¥25.00'), findsOneWidget);
  });

  testWidgets('DataPage 可渲染导出与 URL Scheme 说明', (tester) async {
    final app = _seedState();
    await tester.pumpWidget(_wrap(app, const DataPage()));
    await tester.pump();
    expect(find.text('账单导出（Excel / CSV）'), findsOneWidget);
    expect(find.text('模板导入账单'), findsOneWidget);
    expect(find.text('导出 JSON 备份'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('URL Scheme 使用说明'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('URL Scheme 使用说明'), findsOneWidget);
  });
}
