import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:icost_clone/core/seed_data.dart';
import 'package:icost_clone/features/books/books_page.dart';
import 'package:icost_clone/features/claims/claims_page.dart';
import 'package:icost_clone/features/installments/installments_page.dart';
import 'package:icost_clone/features/recurring/recurring_page.dart';
import 'package:icost_clone/features/savings/savings_page.dart';
import 'package:icost_clone/features/templates/templates_page.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

AppState _newState() {
  // 直接构造内存状态，避免 widget 测试的 FakeAsync 中等待插件异步通道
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

Widget _wrap(AppState app, Widget child) {
  return ChangeNotifierProvider<AppState>.value(
    value: app,
    child: MaterialApp(home: child),
  );
}

void main() {
  testWidgets('BooksPage 展示账本、计数与切换', (tester) async {
    final app = _newState();
    await tester.pumpWidget(_wrap(app, const BooksPage()));
    expect(find.text('默认账本'), findsWidgets);
    expect(find.textContaining('笔账单'), findsOneWidget);
    expect(find.text('当前'), findsWidgets);

    final added = app.addBook(name: '旅行账本', currency: 'USD');
    await tester.pump();
    expect(find.text('旅行账本'), findsOneWidget);

    await tester.tap(find.text('旅行账本'));
    await tester.pump();
    expect(app.currentBookId, added.id);
  });

  testWidgets('TemplatesPage 空态与模板快捷记账', (tester) async {
    final app = _newState();
    await tester.pumpWidget(_wrap(app, const TemplatesPage()));
    expect(find.text('长按首页 + 或在此创建模板'), findsOneWidget);

    final cat = app.topCategories(TxType.expense).first;
    final acc = app.accountsForBook().first;
    app.addTemplate(
      name: '早餐模板',
      amountCents: 1200,
      categoryId: cat.id,
      accountId: acc.id,
    );
    await tester.pump();
    expect(find.text('早餐模板'), findsOneWidget);

    await tester.tap(find.text('早餐模板'));
    await tester.pump();
    expect(app.liveTransactions.where((t) => t.source == 'template').length, 1);
  });

  testWidgets('InstallmentsPage 展示分期并打开期数明细', (tester) async {
    final app = _newState();
    final acc = app.accountsForBook().first;
    final cat = app.topCategories(TxType.expense).first;
    app.createInstallmentPlan(
      name: '手机分期',
      type: InstallmentType.consumer,
      accountId: acc.id,
      categoryId: cat.id,
      principalCents: 120000,
      totalPeriods: 12,
      feeTotalCents: 1200,
      startDateMs: DateTime.now().millisecondsSinceEpoch,
    );
    await tester.pumpWidget(_wrap(app, const InstallmentsPage()));
    await tester.pump();
    expect(find.text('手机分期'), findsOneWidget);
    expect(find.textContaining('12 期'), findsWidgets);

    await tester.tap(find.text('手机分期'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 1 期'), findsWidgets);
  });

  testWidgets('RecurringPage 展示周期并支持开关', (tester) async {
    final app = _newState();
    final acc = app.accountsForBook().first;
    final cat = app.topCategories(TxType.expense).first;
    app.createRecurringPlan(
      name: '房租周期',
      type: TxType.expense,
      amountCents: 200000,
      accountId: acc.id,
      categoryId: cat.id,
      frequency: Frequency.monthly,
      interval: 1,
      startDate: DateTime.now().add(const Duration(days: 1)),
      hour: 9,
      minute: 0,
    );
    await tester.pumpWidget(_wrap(app, const RecurringPage()));
    await tester.pump();
    expect(find.text('房租周期'), findsOneWidget);
    expect(find.textContaining('每月'), findsWidgets);

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(app.recurringPlansForCurrentBook.first.isEnabled, isFalse);
  });

  testWidgets('ClaimsPage 汇总与待报销列表', (tester) async {
    final app = _newState();
    final cat = app.topCategories(TxType.expense).first;
    final acc = app.accountsForBook().first;
    final now = DateTime.now().millisecondsSinceEpoch;
    app.addTransaction(
      TransactionRecord(
        id: 'test-claim-1',
        bookId: app.currentBookId,
        type: TxType.expense,
        amountCents: 5000,
        currency: 'CNY',
        accountId: acc.id,
        categoryId: cat.id,
        note: '打车报销',
        dateMs: now,
        claimStatus: ClaimStatus.pending,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await tester.pumpWidget(_wrap(app, const ClaimsPage()));
    await tester.pump();
    expect(find.text('待报销总额'), findsOneWidget);
    expect(find.text('已报销总额'), findsOneWidget);
    expect(find.text('打车报销'), findsWidgets);

    await tester.tap(find.widgetWithText(FilledButton, '报销').first);
    await tester.pumpAndSettle();
    expect(find.text('确认报销'), findsOneWidget);
  });

  testWidgets('SavingsPage 展示存钱计划与进度', (tester) async {
    final app = _newState();
    final acc = app.accountsForBook().first;
    app.createSavingsGoal(
      name: '旅行基金',
      accountId: acc.id,
      targetCents: 100000,
      initialCents: 10000,
      monthlyPlanCents: 5000,
    );
    await tester.pumpWidget(_wrap(app, const SavingsPage()));
    await tester.pump();
    expect(find.text('旅行基金'), findsOneWidget);
    expect(find.textContaining('已存'), findsWidgets);
    expect(find.textContaining('月度计划'), findsWidgets);
  });
}
