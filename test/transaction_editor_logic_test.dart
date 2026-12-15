import 'package:flutter_test/flutter_test.dart';
import 'package:icost_clone/features/transactions/transaction_editor_logic.dart';
import 'package:icost_clone/models/models.dart';

void main() {
  group('editorPaidCents', () {
    test('支出实付 = 金额 - 优惠', () {
      expect(editorPaidCents(1000, 100), 900);
    });
    test('优惠超过金额时返回 0', () {
      expect(editorPaidCents(100, 500), 0);
    });
  });

  group('combinedPartsSumCents', () {
    test('求和', () {
      expect(combinedPartsSumCents([100, 200, 300]), 600);
      expect(combinedPartsSumCents([]), 0);
    });
  });

  group('parseTagInput / mergeTags', () {
    test('中英文逗号和换行分隔', () {
      expect(parseTagInput('a,b，c\nd'), ['a', 'b', 'c', 'd']);
      expect(parseTagInput('  '), isEmpty);
    });
    test('合并去重', () {
      expect(mergeTags(['a'], 'a, b, b'), ['a', 'b']);
    });
  });

  group('validateEditorFields', () {
    String? validate({
      TxType type = TxType.expense,
      int? amountCents = 1000,
      bool hasCategory = true,
      String? accountId = 'acc1',
      String? fromAccountId,
      String? toAccountId,
      bool combined = false,
      List<int> partAmounts = const [],
      List<String?> partAccountIds = const [],
      int discountCents = 0,
      int feeCents = 0,
      bool hasDateTime = true,
    }) => validateEditorFields(
      type: type,
      amountCents: amountCents,
      hasCategory: hasCategory,
      accountId: accountId,
      fromAccountId: fromAccountId,
      toAccountId: toAccountId,
      combined: combined,
      partAmounts: partAmounts,
      partAccountIds: partAccountIds,
      discountCents: discountCents,
      feeCents: feeCents,
      hasDateTime: hasDateTime,
    );

    test('合法支出', () {
      expect(validate(), isNull);
    });

    test('金额必须大于 0', () {
      expect(validate(amountCents: null), '请输入大于 0 的金额');
      expect(validate(amountCents: 0), '请输入大于 0 的金额');
    });

    test('收支必须选择分类', () {
      expect(validate(hasCategory: false), '请选择分类');
    });

    test('支出未选账户', () {
      expect(validate(accountId: null), '请选择账户');
    });

    test('优惠不能超过支出金额', () {
      expect(validate(discountCents: 5000), '优惠金额不能超过支出金额');
    });

    test('转账账户校验', () {
      expect(
        validate(type: TxType.transfer, fromAccountId: null, toAccountId: 'b'),
        '请选择转出账户',
      );
      expect(
        validate(type: TxType.transfer, fromAccountId: 'a', toAccountId: null),
        '请选择转入账户',
      );
      expect(
        validate(type: TxType.transfer, fromAccountId: 'a', toAccountId: 'a'),
        '转出账户与转入账户不能相同',
      );
      expect(
        validate(type: TxType.transfer, fromAccountId: 'a', toAccountId: 'b'),
        isNull,
      );
    });

    test('组合支付分项校验', () {
      expect(
        validate(combined: true, partAmounts: [1000], partAccountIds: ['a']),
        '组合支付至少需要两个账户',
      );
      expect(
        validate(
          combined: true,
          partAmounts: [500, 400],
          partAccountIds: ['a', 'b'],
        ),
        contains('不一致'),
      );
      expect(
        validate(
          combined: true,
          partAmounts: [1000, 500],
          partAccountIds: [null, 'b'],
        ),
        contains('分项账户'),
      );
      expect(
        validate(
          combined: true,
          partAmounts: [0, 1000],
          partAccountIds: ['a', 'b'],
        ),
        contains('分项金额'),
      );
      expect(
        validate(
          combined: true,
          partAmounts: [600, 400],
          partAccountIds: ['a', 'b'],
        ),
        isNull,
      );
    });

    test('组合支付分项合计按实付金额（金额 - 优惠）校验', () {
      expect(
        validate(
          combined: true,
          discountCents: 100,
          partAmounts: [500, 400],
          partAccountIds: ['a', 'b'],
        ),
        isNull,
      );
    });

    test('日期时间必填', () {
      expect(validate(hasDateTime: false), '请选择日期时间');
    });
  });
}
