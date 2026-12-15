import 'package:flutter_test/flutter_test.dart';
import 'package:icost_clone/features/smart/text_parser.dart';
import 'package:icost_clone/models/models.dart';

void main() {
  final now = DateTime(2025, 6, 10, 8, 0);

  group('TextBillParser 示例', () {
    test('午饭 25 支付宝', () {
      final b = TextBillParser.parse('午饭 25 支付宝', now: now);
      expect(b.amountCents, 2500);
      expect(b.title, '午饭');
      expect(b.paymentMethod, '支付宝');
      expect(b.accountHint, '支付宝');
      expect(b.type, TxType.expense);
      expect(b.categoryHint, '餐饮');
      expect(b.reason, isNull);
    });

    test('打车 32.5 微信', () {
      final b = TextBillParser.parse('打车 32.5 微信', now: now);
      expect(b.amountCents, 3250);
      expect(b.title, '打车');
      expect(b.paymentMethod, '微信');
      expect(b.categoryHint, '交通');
    });

    test('工资 8000 -> 收入', () {
      final b = TextBillParser.parse('工资 8000', now: now);
      expect(b.amountCents, 800000);
      expect(b.type, TxType.income);
      expect(b.categoryHint, '工资');
      expect(b.title, '工资');
    });

    test('昨天 超市 128.6 招行尾号4132', () {
      final b = TextBillParser.parse('昨天 超市 128.6 招行尾号4132', now: now);
      expect(b.amountCents, 12860);
      expect(b.title, '超市');
      expect(b.dateTime, DateTime(2025, 6, 9));
      expect(b.accountHint, '4132');
      expect(b.paymentMethod, contains('尾号4132'));
    });

    test('星巴克 38 花呗', () {
      final b = TextBillParser.parse('星巴克 38 花呗', now: now);
      expect(b.amountCents, 3800);
      expect(b.paymentMethod, '花呗');
      expect(b.title, '星巴克');
    });
  });

  group('TextBillParser 日期与优惠', () {
    test('具体日期', () {
      final b = TextBillParser.parse('2024年5月20日 午饭 25', now: now);
      expect(b.dateTime, DateTime(2024, 5, 20));
    });

    test('时间', () {
      final b = TextBillParser.parse('今天 12:30 午饭 25', now: now);
      expect(b.dateTime, DateTime(2025, 6, 10, 12, 30));
    });

    test('满100减20', () {
      final b = TextBillParser.parse('满100减20 午饭', now: now);
      expect(b.amountCents, 8000);
      expect(b.discountCents, 2000);
    });

    test('优惠5', () {
      final b = TextBillParser.parse('午饭 25 优惠5', now: now);
      expect(b.amountCents, 2500);
      expect(b.discountCents, 500);
    });
  });

  group('TextBillParser 类型与缺失', () {
    test('退款 20 -> 收入 + isRefund', () {
      final b = TextBillParser.parse('退款 20', now: now);
      expect(b.type, TxType.income);
      expect(b.isRefund, true);
      expect(b.amountCents, 2000);
    });

    test('转账', () {
      final b = TextBillParser.parse('给张三 转账 100', now: now);
      expect(b.type, TxType.transfer);
      expect(b.amountCents, 10000);
    });

    test('缺金额', () {
      final b = TextBillParser.parse('午饭 支付宝', now: now);
      expect(b.amountCents, isNull);
      expect(b.reason, contains('需包含金额'));
    });

    test('缺描述', () {
      final b = TextBillParser.parse('25', now: now);
      expect(b.amountCents, 2500);
      expect(b.title, isNull);
      expect(b.reason, contains('描述'));
    });

    test('空文本', () {
      final b = TextBillParser.parse('   ', now: now);
      expect(b.amountCents, isNull);
      expect(b.reason, isNotNull);
    });
  });
}
