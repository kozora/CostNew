import 'package:flutter_test/flutter_test.dart';
import 'package:icost_clone/features/smart/ai_bill_parser.dart';
import 'package:icost_clone/models/models.dart';

void main() {
  group('AiBillParser.parseAiJson', () {
    test('纯 JSON', () {
      const content = '''
{"type":"expense","amount":43,"discount":7,"title":"生椰拿铁","merchant":"瑞幸咖啡","payment_method":"招商银行储蓄卡(4132)","date":"2024-05-20 12:30","category_hint":"餐饮"}
''';
      final b = AiBillParser.parseAiJson(content, rawText: 'ocr');
      expect(b, isNotNull);
      expect(b!.amountCents, 4300);
      expect(b.discountCents, 700);
      expect(b.type, TxType.expense);
      expect(b.title, '生椰拿铁');
      expect(b.merchant, '瑞幸咖啡');
      expect(b.paymentMethod, '招商银行储蓄卡(4132)');
      expect(b.accountHint, '4132');
      expect(b.dateTime, DateTime(2024, 5, 20, 12, 30));
      expect(b.categoryHint, '餐饮');
      expect(b.parserName, 'AiBillParser');
      expect(b.rawText, 'ocr');
    });

    test('Markdown 代码围栏', () {
      const content =
          '好的，结果如下：\n'
          '\u0060\u0060\u0060json\n'
          '{"type":"income","amount":"8000.00","title":"工资"}\n'
          '\u0060\u0060\u0060\n';
      final b = AiBillParser.parseAiJson(content);
      expect(b, isNotNull);
      expect(b!.type, TxType.income);
      expect(b.amountCents, 800000);
      expect(b.title, '工资');
    });

    test('中文类型与 null 字段', () {
      const content =
          '{"type":"转账","amount":100,"title":null,"merchant":"","date":null}';
      final b = AiBillParser.parseAiJson(content);
      expect(b!.type, TxType.transfer);
      expect(b.amountCents, 10000);
      expect(b.title, isNull);
      expect(b.dateTime, isNull);
    });

    test('非法内容返回 null', () {
      expect(AiBillParser.parseAiJson('not json at all'), isNull);
      expect(AiBillParser.parseAiJson(''), isNull);
    });

    test('extractJsonObject 容错', () {
      final m = AiBillParser.extractJsonObject(
        'prefix \u0060\u0060\u0060json\n{"a":1}\n\u0060\u0060\u0060 suffix',
      );
      expect(m, isNotNull);
      expect(m!['a'], 1);
    });
  });
}
