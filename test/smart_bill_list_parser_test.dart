import 'package:flutter_test/flutter_test.dart';
import 'package:icost_clone/features/smart/bill_list_parser.dart';
import 'package:icost_clone/features/smart/ocr_service.dart';
import 'package:icost_clone/models/models.dart';

OcrLine _line(
  String text,
  double top, {
  double left = 10,
  double right = 300,
}) => OcrLine(text: text, left: left, top: top, right: right, bottom: top + 20);

void main() {
  group('BillListParser 有坐标', () {
    test('微信账单列表：聚行 + 配对标题/日期', () {
      final lines = <OcrLine>[
        _line('微信支付', 0),
        _line('账单', 30),
        _line('2024年5月', 60),
        _line('瑞幸咖啡', 90),
        _line('-18.00', 90, left: 300, right: 380),
        _line('5月20日 09:15', 120),
        _line('美团外卖', 150),
        _line('-25.50', 150, left: 300, right: 380),
        _line('5月19日 20:10', 180),
        _line('合计 -43.50', 210),
      ];
      final result = OcrResult(
        text: lines.map((e) => e.text).join('\n'),
        lines: lines,
      );
      final bills = BillListParser.parseList(result, now: DateTime(2025, 6, 1));
      expect(bills.length, 2);
      expect(bills[0].amountCents, 1800);
      expect(bills[0].title, '瑞幸咖啡');
      expect(bills[0].dateTime, DateTime(2025, 5, 20, 9, 15));
      expect(bills[0].type, TxType.expense);
      expect(bills[0].sourceApp, 'wechat');
      expect(bills[1].amountCents, 2550);
      expect(bills[1].title, '美团外卖');
      expect(bills[1].dateTime, DateTime(2025, 5, 19, 20, 10));
    });

    test('标题与金额同一行', () {
      final lines = <OcrLine>[
        _line('星巴克 -38.00', 20),
        _line('5月20日 09:15', 50),
      ];
      final result = OcrResult(
        text: lines.map((e) => e.text).join('\n'),
        lines: lines,
      );
      final bills = BillListParser.parseList(result, now: DateTime(2025, 6, 1));
      expect(bills.length, 1);
      expect(bills[0].amountCents, 3800);
      expect(bills[0].title, '星巴克');
    });
  });

  group('BillListParser 无坐标顺序兜底', () {
    test('按行顺序配对', () {
      const text = '''
微信支付
账单
瑞幸咖啡
-18.00
5月20日 09:15
美团外卖
-25.50
5月19日 20:10
合计 -43.50
''';
      final bills = BillListParser.parseList(
        const OcrResult(text: text),
        now: DateTime(2025, 6, 1),
      );
      expect(bills.length, 2);
      expect(bills[0].title, '瑞幸咖啡');
      expect(bills[0].amountCents, 1800);
      expect(bills[1].title, '美团外卖');
      expect(bills[1].amountCents, 2550);
    });

    test('重复记录去重', () {
      const text = '''
瑞幸咖啡
-18.00
5月20日 09:15
瑞幸咖啡
-18.00
5月20日 09:15
''';
      final bills = BillListParser.parseList(
        const OcrResult(text: text),
        now: DateTime(2025, 6, 1),
      );
      expect(bills.length, 1);
    });

    test('+ 号为收入；含退款标记为退款收入', () {
      const text = '''
工资
+8000.00
5月20日 09:15
瑞幸咖啡
-18.00 已退款
5月20日 09:15
''';
      final bills = BillListParser.parseList(
        const OcrResult(text: text),
        now: DateTime(2025, 6, 1),
      );
      expect(bills.length, 2);
      expect(bills[0].type, TxType.income);
      expect(bills[0].amountCents, 800000);
      expect(bills[1].isRefund, true);
      expect(bills[1].type, TxType.income);
    });

    test('表头/筛选/月份噪声不产生账单', () {
      const text = '''
全部账单
筛选
2024年5月
搜索
收支统计
''';
      final bills = BillListParser.parseList(const OcrResult(text: text));
      expect(bills, isEmpty);
    });

    test('空结果', () {
      expect(BillListParser.parseList(const OcrResult(text: '')), isEmpty);
      expect(
        BillListParser.parseList(const OcrResult(text: '', lines: [])),
        isEmpty,
      );
    });
  });
}
