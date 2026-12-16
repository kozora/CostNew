import '../../models/models.dart';
import '../../state/app_state.dart';
import 'screenshot_parser.dart';

/// 把 ParsedBill 转为可编辑的预填 TransactionRecord（id 为空表示新建预填）。
class SmartPrefill {
  static ({Category? top, Category? sub}) matchCategory(
    AppState appState,
    ParsedBill bill,
  ) {
    if (bill.type == TxType.transfer) return (top: null, sub: null);
    final texts = <String>[
      if (bill.title != null) bill.title!,
      if (bill.merchant != null && bill.merchant != bill.title) bill.merchant!,
      if (bill.categoryHint != null) bill.categoryHint!,
    ];
    for (final t in texts) {
      final s = t.trim();
      if (s.isEmpty) continue;
      final m = appState.resolveCategoryMatch(text: s, type: bill.type);
      if (m.top != null) return m;
    }
    return (top: null, sub: null);
  }

  static Account? matchAccount(AppState appState, ParsedBill bill) {
    final hint = (bill.accountHint ?? '').trim();
    if (hint.isNotEmpty) {
      final a = appState.matchAccountForPayment(paymentText: hint);
      if (a != null) return a;
    }
    final pm = (bill.paymentMethod ?? '').trim();
    if (pm.isNotEmpty) {
      final a = appState.matchAccountForPayment(paymentText: pm);
      if (a != null) return a;
    }
    return null;
  }

  static List<String> splitTags(String text) {
    return text
        .split(RegExp(r'[,，\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  /// 新建预填：id = ''，source 按场景传入（smart_text / smart_voice / smart_screenshot 等）。
  static TransactionRecord draftFromBill({
    required AppState appState,
    required ParsedBill bill,
    required String source,
    int? amountCents,
  }) {
    var effective = bill;
    if (appState.settings.onlyExpenseIncome &&
        effective.type == TxType.transfer) {
      effective = effective.copyWith(type: TxType.expense);
    }
    final match = matchCategory(appState, effective);
    final acc = matchAccount(appState, effective);
    final dt = effective.dateTime ?? DateTime.now();
    final title = effective.title ?? effective.merchant;
    return TransactionRecord(
      id: '',
      bookId: appState.currentBookId,
      type: effective.type,
      currency: appState.currentBook.currency,
      exchangeRate: 1.0,
      // ParsedBill.amountCents 是实付金额；TransactionRecord.amountCents 是优惠前金额
      amountCents:
          amountCents ??
          ((effective.amountCents ?? 0) + (effective.discountCents ?? 0)),
      discountCents: effective.discountCents ?? 0,
      categoryId: match.top?.id,
      subCategoryId: match.sub?.id,
      accountId: effective.type == TxType.transfer ? null : acc?.id,
      note: effective.note ?? title ?? '',
      merchant: effective.merchant ?? effective.title,
      dateMs: dt.millisecondsSinceEpoch,
      timezoneOffsetMinutes: dt.timeZoneOffset.inMinutes,
      source: source,
      createdAt: appState.nowMs(),
      updatedAt: appState.nowMs(),
    );
  }
}
