import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:icost_clone/core/seed_data.dart';
import 'package:icost_clone/data/data_store.dart';
import 'package:icost_clone/features/home/home_page.dart';
import 'package:icost_clone/features/smart/screenshot_parser.dart';
import 'package:icost_clone/features/smart/smart_prefill.dart';
import 'package:icost_clone/features/transactions/transaction_editor_logic.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

Future<AppState> _makeApp() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final app = AppState();
  await app.init(store: MemoryDataStore());
  return app;
}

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

Widget _wrap(AppState app, Widget child) {
  return ChangeNotifierProvider<AppState>.value(
    value: app,
    child: MaterialApp(home: child),
  );
}

TransactionRecord _tx(
  AppState app, {
  required String accountId,
  String? categoryId,
  String? subCategoryId,
  int amountCents = 1000,
  String note = '',
}) {
  final ts = app.nowMs();
  return TransactionRecord(
    id: app.newId(),
    bookId: app.currentBookId,
    type: TxType.expense,
    amountCents: amountCents,
    accountId: accountId,
    categoryId: categoryId,
    subCategoryId: subCategoryId,
    note: note,
    dateMs: ts,
    createdAt: ts,
    updatedAt: ts,
  );
}

void main() {
  test('隐藏账户：首页汇总、预算与净资产统一按显示设置过滤', () async {
    final app = await _makeApp();
    final cash = app.accountsForBook().firstWhere((a) => a.name == '现金');
    final food = app
        .topCategories(TxType.expense)
        .firstWhere((c) => c.name == '餐饮');
    final tx = _tx(
      app,
      accountId: cash.id,
      categoryId: food.id,
      amountCents: 1000,
    );
    app.addTransaction(tx);
    app.setAccountHidden(cash.id, true);
    final month = DateTime.now();
    expect(app.transactionUsesHiddenAccount(tx), isTrue);
    expect(app.monthSummary(month, excludeHiddenAccounts: true).expense, 0);
    expect(app.monthSummary(month).expense, 1000);
    app.setBudget(categoryId: null, amountCents: 5000, rollover: false);
    final budget = app.budgetsForCurrentBook.single;
    expect(app.budgetSpentCents(budget, month, excludeHiddenAccounts: true), 0);
    expect(app.budgetSpentCents(budget, month), 1000);
    await app.updateSettings(
      app.settings.copyWith(proUnlocked: false, showHiddenAccounts: false),
    );
    expect(app.netWorth().net, 0);
  });

  testWidgets('隐藏账户账单不在首页显示，也不计入首页收支汇总', (tester) async {
    final app = _seedState();
    final wechat = app.accountsForBook().firstWhere((a) => a.name == '微信钱包');
    final food = app
        .topCategories(TxType.expense)
        .firstWhere((c) => c.name == '餐饮');
    app.addTransaction(
      _tx(
        app,
        accountId: wechat.id,
        categoryId: food.id,
        amountCents: 2500,
        note: '午饭',
      ),
    );
    app.setAccountHidden(wechat.id, true);
    await tester.pumpWidget(_wrap(app, const HomeTab()));
    await tester.pump();
    expect(find.text('午饭'), findsNothing);
    // 新首页：结余胶囊（本月结余 + 金额），且支出/收入/结余三处金额均为 0。
    expect(find.text('本月结余'), findsOneWidget);
    expect(find.text('¥0.00'), findsNWidgets(3));
    app.setAccountHidden(wechat.id, false);
    await tester.pump();
    expect(find.text('午饭'), findsWidgets);
  });

  test('报销金额不能超过剩余可报销金额', () async {
    final app = await _makeApp();
    final cash = app.accountsForBook().firstWhere((a) => a.name == '现金');
    final pet = app.addCategory(name: '报销测试', type: TxType.expense);
    final original = _tx(
      app,
      accountId: cash.id,
      categoryId: pet.id,
      amountCents: 10000,
    );
    app.addTransaction(original);
    final now = app.nowMs();
    expect(
      () => app.addReimbursement(
        originalId: original.id,
        amountCents: 12000,
        accountId: cash.id,
        dateMs: now,
      ),
      throwsArgumentError,
    );
    app.addReimbursement(
      originalId: original.id,
      amountCents: 6000,
      accountId: cash.id,
      dateMs: now,
    );
    expect(
      () => app.addReimbursement(
        originalId: original.id,
        amountCents: 5000,
        accountId: cash.id,
        dateMs: now,
      ),
      throwsArgumentError,
    );
    app.addReimbursement(
      originalId: original.id,
      amountCents: 4000,
      accountId: cash.id,
      dateMs: now,
    );
    expect(app.transactionById(original.id)!.claimStatus, ClaimStatus.done);
    expect(
      () => app.addReimbursement(
        originalId: original.id,
        amountCents: 1,
        accountId: cash.id,
        dateMs: now,
      ),
      throwsArgumentError,
    );
  });

  test('删除分类时迁移与升一级都保持两级结构', () async {
    final app = await _makeApp();
    final cash = app.accountsForBook().first;
    final topA = app.addCategory(name: '甲类', type: TxType.expense);
    final topB = app.addCategory(name: '乙类', type: TxType.expense);
    final subA1 = app.addCategory(
      name: '甲一',
      type: TxType.expense,
      parentId: topA.id,
    );
    final subA2 = app.addCategory(
      name: '甲二',
      type: TxType.expense,
      parentId: topA.id,
    );
    final txA = _tx(
      app,
      accountId: cash.id,
      categoryId: topA.id,
      subCategoryId: subA1.id,
      note: '甲一账单',
    );
    app.addTransaction(txA);
    app.deleteCategory(topA.id, migrateToId: topB.id);
    expect(app.categoryById(topA.id), isNull);
    expect(app.categoryById(subA1.id)!.parentId, topB.id);
    expect(app.transactionById(txA.id)!.categoryId, topB.id);
    expect(app.transactionById(txA.id)!.subCategoryId, subA1.id);

    // 删除二级分类并迁移到同级分类。
    app.deleteCategory(subA1.id, migrateToId: subA2.id);
    expect(app.transactionById(txA.id)!.categoryId, topB.id);
    expect(app.transactionById(txA.id)!.subCategoryId, subA2.id);

    // 删除一级分类且不迁移：二级分类升为一级，账单跟随升级。
    final topC = app.addCategory(name: '丙类', type: TxType.expense);
    final subC = app.addCategory(
      name: '丙一',
      type: TxType.expense,
      parentId: topC.id,
    );
    final txC = _tx(
      app,
      accountId: cash.id,
      categoryId: topC.id,
      subCategoryId: subC.id,
    );
    app.addTransaction(txC);
    app.deleteCategory(topC.id);
    expect(app.categoryById(subC.id)!.parentId, isNull);
    expect(app.transactionById(txC.id)!.categoryId, subC.id);
    expect(app.transactionById(txC.id)!.subCategoryId, isNull);
  });

  test('周期计划校验依赖，删除分类时停用关联周期', () async {
    final app = await _makeApp();
    final acc = app.accountsForBook().first;
    expect(
      () => app.createRecurringPlan(
        name: '缺少分类',
        type: TxType.expense,
        amountCents: 1000,
        accountId: acc.id,
        frequency: Frequency.monthly,
        startDate: DateTime.now().add(const Duration(days: 1)),
      ),
      throwsArgumentError,
    );
    expect(
      () => app.createRecurringPlan(
        name: '同账户转账',
        type: TxType.transfer,
        amountCents: 1000,
        fromAccountId: acc.id,
        toAccountId: acc.id,
        frequency: Frequency.monthly,
        startDate: DateTime.now().add(const Duration(days: 1)),
      ),
      throwsArgumentError,
    );
    final cat = app.addCategory(name: '周期分类', type: TxType.expense);
    final plan = app.createRecurringPlan(
      name: '订阅',
      type: TxType.expense,
      amountCents: 1000,
      accountId: acc.id,
      categoryId: cat.id,
      frequency: Frequency.monthly,
      startDate: DateTime.now().add(const Duration(days: 2)),
    );
    app.deleteCategory(cat.id);
    final stored = app.recurringPlansForCurrentBook.firstWhere(
      (p) => p.id == plan.id,
    );
    expect(stored.isEnabled, isFalse);
  });

  test('重新启用已过期周期时推进到下一个未来时点，不补扣停用期间', () async {
    final app = await _makeApp();
    final acc = app.accountsForBook().first;
    final cat = app.addCategory(name: '重启周期分类', type: TxType.expense);
    final plan = app.createRecurringPlan(
      name: '会员',
      type: TxType.expense,
      amountCents: 1000,
      accountId: acc.id,
      categoryId: cat.id,
      frequency: Frequency.monthly,
      startDate: DateTime.now().add(const Duration(days: 3)),
    );
    final idx = app.data.recurringPlans.indexWhere((p) => p.id == plan.id);
    app.data.recurringPlans[idx] = app.data.recurringPlans[idx].copyWith(
      isEnabled: false,
      nextRunMs: app.nowMs() - const Duration(days: 30).inMilliseconds,
    );
    final before = app.transactionsForBook().length;
    app.toggleRecurringPlan(plan.id, true);
    final stored = app.data.recurringPlans[idx];
    expect(stored.isEnabled, isTrue);
    expect(stored.nextRunMs, greaterThan(app.nowMs()));
    expect(app.transactionsForBook().length, before);
  });

  test('智能预填使用账本币种，分类匹配按目标账本解析', () async {
    final app = await _makeApp();
    final usdBook = app.addBook(name: '美元账本', currency: 'USD');
    final pet = app.addCategory(
      name: '宠物',
      type: TxType.expense,
      bookId: usdBook.id,
    );
    app.switchBook(usdBook.id);
    final bill = const ParsedBill(
      type: TxType.expense,
      amountCents: 1200,
      title: '宠物洗澡',
      paymentMethod: '现金',
    );
    final draft = SmartPrefill.draftFromBill(
      appState: app,
      bill: bill,
      source: 'smart_text',
    );
    expect(draft.currency, 'USD');
    expect(draft.exchangeRate, 1.0);
    expect(draft.accountId, isNotNull);
    final match = app.resolveCategoryMatch(
      text: '宠物洗澡',
      type: TxType.expense,
      bookId: usdBook.id,
    );
    expect(match.top?.id, pet.id);
  });

  test('组合支付状态只对支出生效，切到收入不丢主账户', () {
    expect(editorCombinedActive(TxType.income, true), isFalse);
    expect(
      editorPrimaryAccountId(
        type: TxType.income,
        combined: true,
        accountId: 'acc-1',
      ),
      'acc-1',
    );
    expect(
      editorPrimaryAccountId(
        type: TxType.expense,
        combined: true,
        accountId: 'acc-1',
      ),
      isNull,
    );
    final err = validateEditorFields(
      type: TxType.expense,
      amountCents: 1000,
      hasCategory: true,
      accountId: null,
      fromAccountId: null,
      toAccountId: null,
      combined: true,
      partAmounts: [300, 300],
      partAccountIds: ['a', 'b'],
      discountCents: 0,
      feeCents: 0,
      hasDateTime: true,
      currency: 'USD',
    );
    expect(err, contains(r'$6.00'));
  });
}
