import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:icost_clone/core/date_utils.dart';
import 'package:icost_clone/core/money.dart';
import 'package:icost_clone/data/data_store.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/services/export_service.dart';
import 'package:icost_clone/services/installment_calculator.dart';
import 'package:icost_clone/services/recurrence.dart';
import 'package:icost_clone/state/app_state.dart';

Future<AppState> makeApp() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final app = AppState();
  await app.init(store: MemoryDataStore());
  return app;
}

void main() {
  test('金额解析与格式化', () {
    expect(parseMoneyToCents('1,234.56'), 123456);
    expect(parseMoneyToCents('¥25'), 2500);
    expect(parseMoneyToCents('35.9元'), 3590);
    expect(parseMoneyToCents('-12.3'), isNull);
    expect(parseMoneyToCents('-12.3', allowNegative: true), -1230);
    expect(parseMoneyToCents('（12.3）', allowNegative: true), -1230);
    expect(parseMoneyToCents('abc'), isNull);
    expect(parseMoneyToCents(''), isNull);
    expect(parseMoneyToCents('0.005'), 1); // 四舍五入
    expect(parseSignedMoneyToCents('+10.5'), 1050);
    expect(parseSignedMoneyToCents('-10.5'), -1050);
    expect(formatMoney(123456), '¥1,234.56');
    expect(formatMoney(-123456, currency: 'USD'), '-\$1,234.56');
    expect(formatAmountOnly(10100), '101.00');
    expect(centsToEditable(10105), '101.05');
  });

  test('日期解析', () {
    final now = DateTime(2026, 12, 15, 10, 30);
    expect(parseFlexibleDate('2021.01.01', now: now), DateTime(2021, 1, 1));
    expect(
      parseFlexibleDate('2026-12-15 12:34', now: now),
      DateTime(2026, 12, 15, 12, 34),
    );
    expect(
      parseFlexibleDate('2026/12/15 12:34:56', now: now),
      DateTime(2026, 12, 15, 12, 34, 56),
    );
    expect(
      parseFlexibleDate('2026年12月15日 08:00', now: now),
      DateTime(2026, 12, 15, 8, 0),
    );
    expect(parseFlexibleDate('昨天', now: now), DateTime(2026, 12, 14));
    expect(
      parseFlexibleDate('12月1日 09:15', now: now),
      DateTime(2026, 12, 1, 9, 15),
    );
    expect(parseFlexibleDate('2026-02-30', now: now), isNull);
    expect(parseHourMinute('12:05'), (hour: 12, minute: 5));
    expect(parseHourMinute('24:00'), isNull);
    expect(parseHourMinute('9:5'), (hour: 9, minute: 5));
  });

  test('分期计算：本金/利息/尾期差额', () {
    final start = DateTime(2026, 1, 31, 8, 0);
    final plan = InstallmentPlan(
      id: 'p1',
      bookId: 'b1',
      name: '测试',
      type: InstallmentType.consumer,
      accountId: 'a1',
      principalCents: 120000,
      totalPeriods: 12,
      feeTotalCents: 1200,
      startDateMs: start.millisecondsSinceEpoch,
      createdAt: 0,
      updatedAt: 0,
    );
    final periods = buildInstallmentPeriods(plan, idGenerator: () => 'x');
    expect(periods.length, 12);
    expect(periods.every((p) => p.amountCents == 10100), true);
    expect(periods.fold<int>(0, (a, p) => a + p.principalPartCents), 120000);
    expect(periods.fold<int>(0, (a, p) => a + p.interestPartCents), 1200);
    final lastDue = DateTime.fromMillisecondsSinceEpoch(periods.last.dueDateMs);
    expect(lastDue, DateTime(2026, 12, 31, 8, 0));

    final plan2 = InstallmentPlan(
      id: 'p2',
      bookId: 'b1',
      name: '测试2',
      type: InstallmentType.consumer,
      accountId: 'a1',
      principalCents: 100000,
      totalPeriods: 3,
      annualRate: 0,
      feeTotalCents: 100,
      startDateMs: start.millisecondsSinceEpoch,
      createdAt: 0,
      updatedAt: 0,
    );
    final p2 = buildInstallmentPeriods(plan2, idGenerator: () => 'y');
    expect(p2.map((e) => e.principalPartCents).toList(), [33333, 33333, 33334]);
    expect(p2.map((e) => e.interestPartCents).toList(), [33, 33, 34]);
    expect(p2.fold<int>(0, (a, p) => a + p.amountCents), 100100);
    expect(totalInterestCents(plan2), 100);

    final plan3 = InstallmentPlan(
      id: 'p3',
      bookId: 'b1',
      name: '利率',
      type: InstallmentType.consumer,
      accountId: 'a1',
      principalCents: 120000,
      totalPeriods: 12,
      annualRate: 0.01,
      startDateMs: start.millisecondsSinceEpoch,
      createdAt: 0,
      updatedAt: 0,
    );
    expect(totalInterestCents(plan3), 1200); // 120000 * 0.01 * 12 / 12
  });

  test('周期下一次发生日期与月末钳制', () {
    final anchor = DateTime(2026, 1, 31, 8, 0);
    expect(
      occurrenceAt(anchor, Frequency.monthly, 1, 1),
      DateTime(2026, 2, 28, 8, 0),
    );
    expect(
      occurrenceAt(anchor, Frequency.monthly, 1, 2),
      DateTime(2026, 3, 31, 8, 0),
    );
    expect(
      occurrenceAt(anchor, Frequency.daily, 2, 3),
      DateTime(2026, 2, 6, 8, 0),
    );
    expect(
      occurrenceAt(anchor, Frequency.weekly, 1, 1),
      DateTime(2026, 2, 7, 8, 0),
    );
    expect(
      occurrenceAt(anchor, Frequency.yearly, 1, 1),
      DateTime(2027, 1, 31, 8, 0),
    );
    expect(
      nextOccurrenceAfter(
        anchor,
        Frequency.monthly,
        1,
        DateTime(2026, 2, 28, 8, 0),
      ),
      DateTime(2026, 3, 31, 8, 0),
    );
    expect(
      nextOccurrenceAfter(
        anchor,
        Frequency.daily,
        15,
        DateTime(2026, 3, 2, 8, 0),
      ),
      DateTime(2026, 3, 17, 8, 0),
    );
  });

  test('模板导入：CSV 解析、自动创建分类/账户、错误行提示', () async {
    final app = await makeApp();
    final dir = await Directory.systemTemp.createTemp('icost_import_test');
    final file = File('${dir.path}/template.csv');
    await file.writeAsString('''
日期,类型,一级分类,二级分类,账户1,账户2,备注,金额,货币,标签
2026-12-15 12:30,支出,餐饮,午餐,支付宝,,午饭,25.5,CNY,#外卖#工作日
2026-12-14,收入,工资,,银行卡,,发薪,8000,CNY,
2026-12-13 09:00,转账,转账,,支付宝,微信钱包,还钱,100,CNY,朋友
2026-12-12,未知类型,餐饮,,现金,,测试,10,CNY,
2026-12-12,支出,新分类,,新账户,,测试,12.5,CNY,
''');
    final parsed = await TemplateImportService.parseFile(file.path);
    expect(parsed.errors, isEmpty);
    expect(parsed.rows.length, 5);
    final result = TemplateImportService.importRows(parsed.rows, app);
    expect(result.imported, 4);
    expect(result.errors.length, 1);
    expect(result.errors.first, contains('类型必须是'));

    final list = app.transactionsForBook();
    expect(list.length, 4);
    final lunch = list.firstWhere((t) => t.note == '午饭');
    expect(lunch.amountCents, 2550);
    expect(lunch.type, TxType.expense);
    expect(lunch.accountId, app.findAccountByName('支付宝')!.id);
    final top = app.categoryById(lunch.categoryId)!;
    expect(top.name, '餐饮');
    expect(app.categoryById(lunch.subCategoryId)!.name, '午餐');
    expect(lunch.tags, ['外卖', '工作日']);
    final pay = list.firstWhere((t) => t.note == '发薪');
    expect(pay.type, TxType.income);
    expect(pay.amountCents, 800000);
    final transfer = list.firstWhere((t) => t.note == '还钱');
    expect(transfer.type, TxType.transfer);
    expect(transfer.fromAccountId, app.findAccountByName('支付宝')!.id);
    expect(transfer.toAccountId, app.findAccountByName('微信钱包')!.id);
    final created = list.firstWhere((t) => t.note == '测试');
    expect(app.categoryById(created.categoryId)!.name, '新分类');
    expect(app.accountById(created.accountId)!.name, '新账户');
    expect(app.accountById(created.accountId)!.type, AccountType.other);
    await dir.delete(recursive: true);
  });

  test('模板导入：缺少表头或非法日期', () async {
    final app = await makeApp();
    final dir = await Directory.systemTemp.createTemp('icost_import_test2');
    final file = File('${dir.path}/bad.csv');
    await file.writeAsString('日期,类型\n2026-12-15,支出');
    final parsed = await TemplateImportService.parseFile(file.path);
    expect(parsed.rows, isEmpty);
    expect(parsed.errors.first, contains('表头缺少字段'));

    final badDate = TemplateImportService.importRows([
      {'日期': 'not-a-date', '类型': '支出', '一级分类': '餐饮', '金额': '10'},
    ], app);
    expect(badDate.imported, 0);
    expect(badDate.errors.first, contains('日期格式不正确'));
    await dir.delete(recursive: true);
  });

  test('模板导入：重复导入被识别并跳过', () async {
    final app = await makeApp();
    final rows = [
      {
        '日期': '2026-12-15',
        '类型': '支出',
        '一级分类': '餐饮',
        '二级分类': '午餐',
        '账户1': '支付宝',
        '备注': '重复午饭',
        '金额': '25.5',
        '货币': 'CNY',
      },
      {
        '日期': '2026-12-15',
        '类型': '支出',
        '一级分类': '餐饮',
        '二级分类': '午餐',
        '账户1': '支付宝',
        '备注': '重复午饭',
        '金额': '25.5',
        '货币': 'CNY',
      },
    ];
    final first = TemplateImportService.importRows(rows, app);
    expect(first.imported, 1);
    expect(first.skippedDuplicates, 1);
    expect(app.transactionsForBook().length, 1);

    final second = TemplateImportService.importRows(rows, app);
    expect(second.imported, 0);
    expect(second.skippedDuplicates, 2);
    expect(app.transactionsForBook().length, 1);
  });

  test('重复指纹：同日同金额同账户同备注视为重复', () async {
    final app = await makeApp();
    final acc = app.accountsForBook().first;
    final now = DateTime(2026, 12, 15, 12, 30);
    TransactionRecord make() => TransactionRecord(
      id: app.newId(),
      bookId: app.currentBookId,
      type: TxType.expense,
      amountCents: 2550,
      currency: 'CNY',
      accountId: acc.id,
      note: '午饭',
      dateMs: now.millisecondsSinceEpoch,
      createdAt: app.nowMs(),
      updatedAt: app.nowMs(),
    );
    final first = make();
    expect(app.hasDuplicateTransaction(first), isFalse);
    app.addTransaction(first);
    expect(app.hasDuplicateTransaction(make()), isTrue);
  });
}
