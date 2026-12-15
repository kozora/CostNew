import 'package:flutter_test/flutter_test.dart';
import 'package:icost_clone/features/smart/ocr_service.dart';
import 'package:icost_clone/features/smart/screenshot_parser.dart';
import 'package:icost_clone/models/models.dart';

void main() {
  group('ScreenshotParser 支付宝', () {
    const text = '''
账单详情
-50.00
瑞幸咖啡
交易成功
支付时间 2024年5月20日 12:30
付款方式 招商银行储蓄卡(4132)
商品说明 生椰拿铁
订单号 202405201230123456
支付宝
''';

    test('账单详情页：金额、商户、时间、支付方式、尾号', () {
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, 5000);
      expect(b.type, TxType.expense);
      expect(b.title, '生椰拿铁');
      expect(b.merchant, '瑞幸咖啡');
      expect(b.paymentMethod, '招商银行储蓄卡(4132)');
      expect(b.accountHint, '4132');
      expect(b.dateTime, DateTime(2024, 5, 20, 12, 30));
      expect(b.sourceApp, 'alipay');
      expect(b.isRefund, false);
      expect(b.confidence, greaterThan(0.5));
      expect(b.parserName, 'ScreenshotParser');
      expect(b.rawText, text);
    });

    test('支付成功页：使用余额宝支付', () {
      const t = '''
支付成功
¥38.00
星巴克咖啡
使用余额宝支付
支付宝
''';
      final b = ScreenshotParser.parse(ocrText: t);
      expect(b.amountCents, 3800);
      expect(b.paymentMethod, '余额宝');
      expect(b.accountHint, '余额宝');
      expect(b.merchant, '星巴克咖啡');
      expect(b.categoryHint, '餐饮');
    });
  });

  group('ScreenshotParser 微信支付', () {
    const text = '''
微信支付
账单详情
瑞幸咖啡
-35.00
当前状态 支付成功
支付时间 2024年5月20日 12:30:00
支付方式 招商银行信用卡(4132)
商户全称 瑞幸咖啡（上海）有限公司
交易单号 4200001234567890
''';

    test('微信账单详情', () {
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, 3500);
      expect(b.merchant, '瑞幸咖啡（上海）有限公司');
      expect(b.paymentMethod, '招商银行信用卡(4132)');
      expect(b.accountHint, '4132');
      expect(b.dateTime, DateTime(2024, 5, 20, 12, 30));
      expect(b.sourceApp, 'wechat');
      expect(b.type, TxType.expense);
    });
  });

  group('ScreenshotParser 云闪付', () {
    test('交易详情', () {
      const text = '''
云闪付
交易详情
交易金额 ¥128.60
商户名称 盒马鲜生
交易时间 2024-05-20 18:30:00
支付方式 云闪付
''';
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, 12860);
      expect(b.merchant, '盒马鲜生');
      expect(b.dateTime, DateTime(2024, 5, 20, 18, 30));
      expect(b.sourceApp, 'unionpay');
    });
  });

  group('ScreenshotParser 金额候选评分', () {
    test('订单金额 50 - 优惠 7 = 实付 43，选 43 并记录优惠', () {
      const text = '''
支付成功
¥43.00
订单金额 ¥50.00
优惠 ¥7.00
''';
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, 4300);
      expect(b.discountCents, 700);
    });

    test('排除余额、积分、红包等干扰候选', () {
      const text = '''
支付成功
¥25.00
账户余额 ¥1000.00
积分 300
红包 ¥5.00
''';
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, 2500);
    });

    test('满100减20 的满减优惠', () {
      const text = '''
支付成功
满100减20
¥80.00
''';
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, 8000);
      expect(b.discountCents, 2000);
    });

    test('大字金额（坐标框高度）优先', () {
      final lines = <OcrLine>[
        const OcrLine(text: '支付成功', left: 10, top: 10, right: 100, bottom: 30),
        const OcrLine(
          text: '¥42.50',
          left: 10,
          top: 50,
          right: 220,
          bottom: 110,
        ),
        const OcrLine(
          text: '瑞幸咖啡',
          left: 10,
          top: 120,
          right: 120,
          bottom: 140,
        ),
        const OcrLine(
          text: '优惠 ¥5.00',
          left: 10,
          top: 150,
          right: 150,
          bottom: 168,
        ),
      ];
      final b = ScreenshotParser.parse(
        ocrText: lines.map((e) => e.text).join('\n'),
        lines: lines,
      );
      expect(b.amountCents, 4250);
      expect(b.merchant, '瑞幸咖啡');
    });
  });

  group('ScreenshotParser 退款与失败', () {
    test('退款：识别为收入，取退款金额', () {
      const text = '''
退款详情
退款金额 ¥20.00
退款成功
原支付金额 ¥50.00
''';
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.isRefund, true);
      expect(b.type, TxType.income);
      expect(b.amountCents, 2000);
    });

    test('未识别到金额时返回 reason', () {
      const text = '''
支付成功
瑞幸咖啡
''';
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, isNull);
      expect(b.reason, contains('未识别到金额'));
      expect(b.confidence, lessThan(0.3));
    });

    test('OCR 文字为空', () {
      final b = ScreenshotParser.parse(ocrText: '   ');
      expect(b.amountCents, isNull);
      expect(b.reason, 'OCR 文字为空');
    });

    test('商品折叠 + 总价缺失：放弃解析', () {
      const text = '''
订单详情
瑞幸咖啡
生椰拿铁 等2件
查看全部商品
共2件
''';
      final b = ScreenshotParser.parse(ocrText: text);
      expect(b.amountCents, isNull);
      expect(b.abandonReason, contains('订单数据不完整'));
    });
  });

  group('ScreenshotParser 来源与日期', () {
    test('sourceApp 显式传入时优先', () {
      final b = ScreenshotParser.parse(
        ocrText: '¥10.00\n打车',
        sourceApp: 'wechat',
      );
      expect(b.sourceApp, 'wechat');
    });

    test('无年份的月日使用 now 的年份', () {
      final b = ScreenshotParser.parse(
        ocrText: '支付成功\n¥15.00\n瑞幸咖啡\n支付时间 5月20日 09:15',
        now: DateTime(2025, 1, 1),
      );
      expect(b.dateTime, DateTime(2025, 5, 20, 9, 15));
    });

    test('昨天 / 今天 相对日期', () {
      final b = ScreenshotParser.parse(
        ocrText: '支付成功\n¥15.00\n瑞幸咖啡\n昨天 12:30',
        now: DateTime(2025, 6, 10, 8),
      );
      expect(b.dateTime, DateTime(2025, 6, 9, 12, 30));
    });

    test('detectSourceApp', () {
      expect(ScreenshotParser.detectSourceApp('微信支付 账单'), 'wechat');
      expect(ScreenshotParser.detectSourceApp('支付宝 账单'), 'alipay');
      expect(ScreenshotParser.detectSourceApp('云闪付 账单'), 'unionpay');
      expect(ScreenshotParser.detectSourceApp('随便一个账单'), 'generic');
    });
  });
}
