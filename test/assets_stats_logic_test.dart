import 'package:flutter_test/flutter_test.dart';

import 'package:icost_clone/features/budgets/budgets_page.dart';
import 'package:icost_clone/features/currencies/currencies_page.dart';
import 'package:icost_clone/features/stats/stats_page.dart';

void main() {
  group('stats 纯逻辑', () {
    test('statsBalanceCents 等于收入减支出', () {
      expect(statsBalanceCents(12345, 2345), 10000);
      expect(statsBalanceCents(0, 100), -100);
    });

    test('statsPercent 处理 0 与百分比', () {
      expect(statsPercent(50, 200), 25.0);
      expect(statsPercent(1, 3), closeTo(33.333, 0.01));
      expect(statsPercent(5, 0), 0.0);
    });

    test('sortExpenseBreakdown 按金额降序并过滤非正值', () {
      final list = sortExpenseBreakdown({'a': 300, 'b': 0, 'c': 100, 'd': -5});
      expect(list.map((e) => e.key).toList(), ['a', 'c']);
      expect(list.first.value, 300);
    });
  });

  group('budgets 纯逻辑', () {
    test('budgetProgressRatio', () {
      expect(budgetProgressRatio(50, 100), 0.5);
      expect(budgetProgressRatio(120, 100), 1.2);
      expect(budgetProgressRatio(1, 0), 0.0);
    });

    test('budgetIsOver 只有严格超过才算超支', () {
      expect(budgetIsOver(101, 100), true);
      expect(budgetIsOver(100, 100), false);
      expect(budgetIsOver(99, 100), false);
    });
  });

  group('currency rate formatting', () {
    test('formatRateValue 去掉尾部 0', () {
      expect(formatRateValue(7.2), '7.2');
      expect(formatRateValue(0.047), '0.047');
      expect(formatRateValue(1.0), '1');
      expect(formatRateValue(0.00045), '0.00045');
    });
  });
}
