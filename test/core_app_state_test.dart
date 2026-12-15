import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:icost_clone/data/data_store.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

Future<AppState> makeApp() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final store = MemoryDataStore();
  final app = AppState();
  await app.init(store: store);
  return app;
}

TransactionRecord mkTx(
  AppState app, {
  required TxType type,
  required int amountCents,
  String? accountId,
  String? fromAccountId,
  String? toAccountId,
  String? categoryId,
  String? subCategoryId,
  int? dateMs,
  String note = '',
  int discountCents = 0,
  int feeCents = 0,
  List<PaymentPart> parts = const [],
  bool noCount = false,
  bool noBudget = false,
}) {
  final ts = app.nowMs();
  return TransactionRecord(
    id: app.newId(),
    bookId: app.currentBookId,
    type: type,
    amountCents: amountCents,
    currency: app.currentBook.currency,
    exchangeRate: 1.0,
    accountId: accountId,
    fromAccountId: fromAccountId,
    toAccountId: toAccountId,
    categoryId: categoryId,
    subCategoryId: subCategoryId,
    note: note,
    dateMs: dateMs ?? ts,
    discountCents: discountCents,
    feeCents: feeCents,
    paymentParts: parts,
    noCount: noCount,
    noBudget: noBudget,
    createdAt: ts,
    updatedAt: ts,
  );
}

Account accByName(AppState app, String name) =>
    app.accountsForBook().firstWhere((a) => a.name == name);

Category catByName(AppState app, String name, {TxType type = TxType.expense}) =>
    app.topCategories(type).firstWhere((c) => c.name == name);

void main() {
  test('初始化生成默认账本、账户和分类', () async {
    final app = await makeApp();
    expect(app.initialized, true);
    expect(app.data.books.length, 1);
    expect(app.currentBook.name, '默认账本');
    expect(app.accountsForBook().any((a) => a.name == '微信钱包'), true);
    expect(app.topCategories(TxType.expense).any((c) => c.name == '餐饮'), true);
    final food = app
        .topCategories(TxType.expense)
        .firstWhere((c) => c.name == '餐饮');
    expect(app.subCategoriesOf(food.id).any((c) => c.name == '午餐'), true);
  });

  test('支出/优惠/退款 对余额与月统计的影响', () async {
    final app = await makeApp();
    final wechat = accByName(app, '微信钱包');
    final food = catByName(app, '餐饮');
    final now = DateTime.now().millisecondsSinceEpoch;
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 10000,
        accountId: wechat.id,
        categoryId: food.id,
        discountCents: 1000,
        dateMs: now,
      ),
    );
    expect(app.accountBalanceCents(wechat), -9000);
    var s = app.monthSummary(DateTime.now());
    expect(s.expense, 9000);
    expect(s.income, 0);
    expect(app.remainingRefundableCents(app.transactionsForBook().first), 9000);

    final original = app.transactionsForBook().first;
    app.addRefund(
      originalId: original.id,
      amountCents: 4000,
      accountId: wechat.id,
      dateMs: now,
      note: '部分退款',
    );
    expect(app.accountBalanceCents(wechat), -5000);
    expect(app.refundedCentsFor(original.id), 4000);
    expect(app.remainingRefundableCents(original), 5000);
    s = app.monthSummary(DateTime.now());
    expect(s.expense, 5000);
    expect(s.income, 0);

    expect(
      () => app.addRefund(
        originalId: original.id,
        amountCents: 6000,
        accountId: wechat.id,
        dateMs: now,
      ),
      throwsArgumentError,
    );

    app.cancelRefunds(original.id);
    expect(app.refundedCentsFor(original.id), 0);
    expect(app.accountBalanceCents(wechat), -9000);
    expect(app.monthSummary(DateTime.now()).expense, 9000);
  });

  test('组合支付按分项扣减各账户余额', () async {
    final app = await makeApp();
    final wechat = accByName(app, '微信钱包');
    final alipay = accByName(app, '支付宝');
    final food = catByName(app, '餐饮');
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 10000,
        categoryId: food.id,
        parts: [
          PaymentPart(accountId: wechat.id, amountCents: 6000),
          PaymentPart(accountId: alipay.id, amountCents: 4000),
        ],
      ),
    );
    expect(app.accountBalanceCents(wechat), -6000);
    expect(app.accountBalanceCents(alipay), -4000);
    expect(app.monthSummary(DateTime.now()).expense, 10000);
  });

  test('不计收支影响统计但保留账户余额；不计预算不占预算', () async {
    final app = await makeApp();
    final wechat = accByName(app, '微信钱包');
    final food = catByName(app, '餐饮');
    final now = DateTime.now();
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 10000,
        accountId: wechat.id,
        categoryId: food.id,
        dateMs: now.millisecondsSinceEpoch,
      ),
    );
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 5000,
        accountId: wechat.id,
        categoryId: food.id,
        noCount: true,
      ),
    );
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 2000,
        accountId: wechat.id,
        categoryId: food.id,
        noBudget: true,
      ),
    );
    expect(app.monthSummary(now).expense, 12000);
    expect(app.accountBalanceCents(wechat), -17000);

    app.setBudget(categoryId: food.id, amountCents: 50000);
    final budget = app.budgetsForCurrentBook.first;
    expect(
      app.budgetSpentCents(budget, now),
      10000,
    ); // noCount 与 noBudget 均不占预算
  });

  test('分类预算统计与退款冲减', () async {
    final app = await makeApp();
    final wechat = accByName(app, '微信钱包');
    final food = catByName(app, '餐饮');
    final now = DateTime.now().millisecondsSinceEpoch;
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 30000,
        accountId: wechat.id,
        categoryId: food.id,
        dateMs: now,
      ),
    );
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 5000,
        accountId: wechat.id,
        categoryId: food.id,
        noBudget: true,
        dateMs: now,
      ),
    );
    app.setBudget(categoryId: food.id, amountCents: 100000);
    final budget = app.budgetsForCurrentBook.first;
    expect(app.budgetSpentCents(budget, DateTime.now()), 30000);
    final original = app.transactionsForBook().firstWhere(
      (t) => t.amountCents == 30000,
    );
    app.addRefund(
      originalId: original.id,
      amountCents: 5000,
      accountId: wechat.id,
      dateMs: now,
    );
    expect(app.budgetSpentCents(budget, DateTime.now()), 25000);
    expect(
      app.monthSummary(DateTime.now()).expense,
      30000,
    ); // 30000 + 5000 - 5000
  });

  test('报销：部分报销保持待报销，补齐后完成，取消后恢复', () async {
    final app = await makeApp();
    final wechat = accByName(app, '微信钱包');
    final food = catByName(app, '餐饮');
    final bonus = catByName(app, '报销', type: TxType.income);
    final now = DateTime.now().millisecondsSinceEpoch;
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 10000,
        accountId: wechat.id,
        categoryId: food.id,
        dateMs: now,
      ),
    );
    final orig = app.transactionsForBook().first;
    app.setClaimPending(orig.id, true);
    expect(app.transactionById(orig.id)!.claimStatus, ClaimStatus.pending);

    app.addReimbursement(
      originalId: orig.id,
      amountCents: 4000,
      accountId: wechat.id,
      dateMs: now,
    );
    expect(app.reimbursedCentsFor(orig.id), 4000);
    expect(app.transactionById(orig.id)!.claimStatus, ClaimStatus.pending);
    expect(app.accountBalanceCents(wechat), -6000);
    expect(app.monthSummary(DateTime.now()).income, 4000);
    expect(app.reimbursementsFor(orig.id).first.categoryId, bonus.id);

    app.addReimbursement(
      originalId: orig.id,
      amountCents: 6000,
      accountId: wechat.id,
      dateMs: now,
    );
    expect(app.reimbursedCentsFor(orig.id), 10000);
    expect(app.transactionById(orig.id)!.claimStatus, ClaimStatus.done);
    expect(app.accountBalanceCents(wechat), 0);

    app.cancelReimbursements(orig.id);
    expect(app.reimbursementsFor(orig.id), isEmpty);
    expect(app.transactionById(orig.id)!.claimStatus, ClaimStatus.pending);
    expect(app.accountBalanceCents(wechat), -10000);
  });

  test('账户匹配：尾号、文本包含、多个候选与学习映射', () async {
    final app = await makeApp();
    app.addAccount(name: '支付宝花呗账户', type: AccountType.credit);
    app.addAccount(name: '招商银行4132', type: AccountType.debit);
    expect(app.matchAccountForPayment(paymentText: '花呗')?.name, '支付宝花呗账户');
    expect(app.matchAccountForPayment(paymentText: '付款方式：余额宝')?.name, isNull);
    expect(
      app.matchAccountForPayment(paymentText: '招商银行(4132)')?.name,
      '招商银行4132',
    );
    app.addAccount(name: '另一张4132卡', type: AccountType.debit);
    expect(app.matchAccountForPayment(paymentText: '招商银行(4132)'), isNull);
    final learned = app.addAccount(name: '自定义支付账户', type: AccountType.debit);
    app.learnSmartMapping(accountText: '自定义支付', accountId: learned.id);
    expect(app.matchAccountForPayment(paymentText: '自定义支付')?.id, learned.id);
  });

  test('分类推荐与学习映射', () async {
    final app = await makeApp();
    final food = catByName(app, '餐饮');
    final traffic = catByName(app, '交通');
    final m = app.resolveCategoryMatch(text: '午饭 麦当劳', type: TxType.expense);
    expect(m.top?.id, food.id);
    app.learnSmartMapping(sourceText: '某神秘商户', categoryId: traffic.id);
    final learned = app.resolveCategoryMatch(
      text: '某神秘商户',
      type: TxType.expense,
    );
    expect(learned.top?.id, traffic.id);
    final income = app.resolveCategoryMatch(
      text: '这个月工资到账',
      type: TxType.income,
    );
    expect(income.top?.name, '工资');
  });

  test('分期计划生成与手动入账', () async {
    final app = await makeApp();
    final alipay = accByName(app, '支付宝');
    final cash = accByName(app, '现金');
    final food = catByName(app, '餐饮');
    final future = DateTime.now().add(const Duration(days: 30));
    final plan = app.createInstallmentPlan(
      name: '手机分期',
      type: InstallmentType.consumer,
      accountId: alipay.id,
      categoryId: food.id,
      principalCents: 120000,
      totalPeriods: 12,
      feeTotalCents: 1200,
      startDateMs: future.millisecondsSinceEpoch,
    );
    final periods = app.periodsForPlan(plan.id);
    expect(periods.length, 12);
    expect(periods.every((p) => p.amountCents == 10100), true);
    expect(periods.fold<int>(0, (a, p) => a + p.principalPartCents), 120000);
    expect(periods.fold<int>(0, (a, p) => a + p.interestPartCents), 1200);
    expect(
      app.transactionsForBook().where((t) => t.source == 'installment'),
      isEmpty,
    );

    app.postNextInstallmentPeriod(plan.id);
    final posted = app
        .transactionsForBook()
        .where((t) => t.source == 'installment')
        .toList();
    expect(posted.length, 1);
    expect(posted.first.amountCents, 10100);
    expect(posted.first.accountId, alipay.id);
    expect(app.accountBalanceCents(alipay), -10100);
    expect(app.periodsForPlan(plan.id).first.isPosted, true);

    // 账单分期：本金转账 + 利息支出
    final billPlan = app.createInstallmentPlan(
      name: '账单分期',
      type: InstallmentType.bill,
      accountId: alipay.id,
      settleAccountId: cash.id,
      categoryId: food.id,
      principalCents: 100000,
      totalPeriods: 10,
      feeTotalCents: 10000,
      startDateMs: future.millisecondsSinceEpoch,
    );
    app.postNextInstallmentPeriod(billPlan.id);
    final billTxs = app
        .transactionsForBook()
        .where(
          (t) =>
              t.source == 'installment' && t.installmentPlanId == billPlan.id,
        )
        .toList();
    expect(billTxs.length, 2);
    expect(
      billTxs.any((t) => t.type == TxType.transfer && t.amountCents == 10000),
      true,
    );
    expect(
      billTxs.any((t) => t.type == TxType.expense && t.amountCents == 1000),
      true,
    );
    expect(app.accountBalanceCents(cash), -11000);
    expect(app.accountBalanceCents(alipay), -100); // -10100 + 10000（利息支出记在现金账户）
  });

  test('周期入账补账与下次执行时间', () async {
    final app = await makeApp();
    final wechat = accByName(app, '微信钱包');
    final food = catByName(app, '餐饮');
    final now = DateTime.now();
    final plan = app.createRecurringPlan(
      name: '房租',
      type: TxType.expense,
      amountCents: 200000,
      accountId: wechat.id,
      categoryId: food.id,
      frequency: Frequency.monthly,
      startDate: DateTime(now.year, now.month - 2, 1),
      hour: 8,
      minute: 0,
    );
    final generated = app
        .transactionsForBook()
        .where((t) => t.source == 'recurring')
        .toList();
    expect(generated.length, 3);
    expect(
      generated.every(
        (t) => t.amountCents == 200000 && t.recurringPlanId == plan.id,
      ),
      true,
    );
    final stored = app.recurringPlansForCurrentBook.firstWhere(
      (p) => p.id == plan.id,
    );
    final next = DateTime.fromMillisecondsSinceEpoch(stored.nextRunMs);
    expect(next.isAfter(now), true);
    expect(next.day, 1);
  });

  test('URL Scheme：支出、转账、快捷入口与错误处理', () async {
    final app = await makeApp();
    final uri = Uri(
      scheme: 'icost',
      host: 'expense',
      queryParameters: {
        'amount': '3000',
        'currency': 'CNY',
        'account': '微信钱包',
        'category': '餐饮',
        'book': '默认账本',
        'date': '2026.12.15',
        'time': '12:00',
        'claim': '1',
        'remark': '玩具车',
        'tag': '冲动消费#京东',
        'discount': '1.5',
        'location': '广州市天河区#113.3#23.1',
      },
    );
    final out = app.handleDeepLink(uri);
    expect(out.success, true);
    final tx = app.transactionsForBook().firstWhere((t) => t.note == '玩具车');
    expect(tx.amountCents, 300000);
    expect(tx.discountCents, 150);
    expect(tx.claimStatus, ClaimStatus.pending);
    expect(tx.tags, ['冲动消费', '京东']);
    expect(tx.locationName, '广州市天河区');
    expect(tx.latitude, 23.1);
    expect(tx.longitude, 113.3);
    expect(tx.accountId, accByName(app, '微信钱包').id);
    expect(tx.categoryId, catByName(app, '餐饮').id);
    final dt = DateTime.fromMillisecondsSinceEpoch(tx.dateMs);
    expect(dt.year, 2026);
    expect(dt.month, 12);
    expect(dt.day, 15);
    expect(dt.hour, 12);
    expect(dt.minute, 0);

    final transferUri = Uri(
      scheme: 'icost',
      host: 'transfer',
      queryParameters: {
        'amount': '100',
        'from_account': '支付宝',
        'to_account': '微信钱包',
        'fee': '0.1',
        'remark': '转账测试',
      },
    );
    final transferOut = app.handleDeepLink(transferUri);
    expect(transferOut.success, true);
    final ttx = app.transactionsForBook().firstWhere((t) => t.note == '转账测试');
    expect(ttx.type, TxType.transfer);
    expect(ttx.feeCents, 10);
    expect(app.accountBalanceCents(accByName(app, '支付宝')), -10010);
    expect(
      app.accountBalanceCents(accByName(app, '微信钱包')),
      -289850,
    ); // 支出(300000-优惠150)+转账10000

    final qr = app.handleDeepLink(Uri.parse('icost://quick_record'));
    expect(qr.route, 'quick_record');
    expect(app.navRequest.value?.route, 'quick_record');
    app.navRequest.value = null;

    final smart = app.handleDeepLink(
      Uri(
        scheme: 'icost',
        host: 'smart',
        queryParameters: {'text': '午饭 25 支付宝'},
      ),
    );
    expect(smart.route, 'smart_text');
    expect(smart.args['text'], '午饭 25 支付宝');

    final bad = app.handleDeepLink(
      Uri(
        scheme: 'icost',
        host: 'transfer',
        queryParameters: {
          'amount': '10',
          'from_account': '支付宝',
          'to_account': '不存在的账户',
        },
      ),
    );
    expect(bad.success, false);
    expect(bad.message, contains('未找到转入账户'));
  });

  test('AI 每日配额', () async {
    final app = await makeApp();
    final limit = app.settings.aiDailyLimit;
    expect(app.aiRemainingToday, limit);
    expect(app.consumeAiQuota(), true);
    expect(app.aiRemainingToday, limit - 1);
    for (var i = 1; i < limit; i++) {
      app.consumeAiQuota();
    }
    expect(app.aiRemainingToday, 0);
    expect(app.consumeAiQuota(), false);
    app.resetAiUsage();
    expect(app.aiRemainingToday, limit);
  });

  test('账本、备份与复制', () async {
    final app = await makeApp();
    final food = catByName(app, '餐饮');
    final wechat = accByName(app, '微信钱包');
    app.addTransaction(
      mkTx(
        app,
        type: TxType.expense,
        amountCents: 1000,
        accountId: wechat.id,
        categoryId: food.id,
      ),
    );
    final copy = app.addBook(name: '旅行账本', currency: 'JPY');
    expect(app.data.books.length, 2);
    expect(app.categoriesForBook(copy.id).isNotEmpty, true);
    expect(app.accountsForBook(copy.id).isNotEmpty, true);

    final copied = app.copyBook(app.currentBookId, newName: '默认副本');
    expect(copied, isNotNull);
    expect(
      app.accountsForBook(copied!.id).length,
      app.accountsForBook().length,
    );
    expect(app.transactionsForBook(copied.id).length, 1);
    expect(
      app.transactionsForBook(copied.id).first.id !=
          app.transactionsForBook().first.id,
      true,
    );

    final json = app.exportJsonString();
    final app2 = await makeApp();
    app2.importFromJsonString(json);
    expect(app2.data.books.length, app.data.books.length);
    expect(app2.liveTransactions.length, app.liveTransactions.length);
  });
}
