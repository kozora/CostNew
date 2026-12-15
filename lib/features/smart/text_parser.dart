import '../../core/seed_data.dart';
import '../../models/models.dart';
import 'screenshot_parser.dart';

/// 智能文本记账：自然语言 -> ParsedBill。
///
/// 示例：午饭 25 支付宝 / 打车 32.5 微信 / 工资 8000 / 昨天 超市 128.6 招行尾号4132
class TextBillParser {
  static const String parserName = 'TextBillParser';

  static const List<String> examples = [
    '午饭 25 支付宝',
    '打车 32.5 微信',
    '工资 8000',
    '昨天 超市 128.6 招行尾号4132',
    '星巴克 38 花呗',
  ];

  static ParsedBill parse(String text, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final raw = text.trim();
    if (raw.isEmpty) {
      return const ParsedBill(
        parserName: parserName,
        reason: '请输入记账文本',
      ).copyWith(rawText: text);
    }

    var work = raw;
    final dateHit = _takeDate(work, n);
    DateTime? dateTime = dateHit.$1;
    work = dateHit.$2;

    // ---- 账户 / 支付方式 -----------------------------------------------------
    String? paymentMethod;
    String? accountHint;

    final tailMatch = RegExp(r'[\u4e00-\u9fa5A-Za-z]{0,6}尾号\s*\d{4,19}')
        .firstMatch(work);
    if (tailMatch != null) {
      final phrase = tailMatch.group(0)!.trim();
      final digits = RegExp(r'\d{4,19}').firstMatch(phrase)!.group(0)!;
      accountHint = digits.length > 4
          ? digits.substring(digits.length - 4)
          : digits;
      paymentMethod = phrase;
      work = work.replaceRange(tailMatch.start, tailMatch.end, ' ');
    }

    if (paymentMethod == null) {
      const accountWords = [
        '支付宝余额',
        '微信零钱',
        '微信支付',
        '微信钱包',
        '蚂蚁花呗',
        '京东白条',
        '零钱通',
        '余额宝',
        '花呗',
        '白条',
        '信用卡',
        '储蓄卡',
        '银行卡',
        '云闪付',
        '支付宝',
        '微信',
        '现金',
        '零钱',
        '余额',
      ];
      for (final w in accountWords) {
        if (!work.contains(w)) continue;
        paymentMethod = w;
        accountHint = w;
        work = work.replaceAll(w, ' ');
        break;
      }
    }

    // ---- 优惠 ---------------------------------------------------------------
    int? discountCents;
    int? discountFullCents;
    final manjian = RegExp(r'满\s*(\d+(?:\.\d+)?)\s*减\s*(\d+(?:\.\d+)?)')
        .firstMatch(work);
    if (manjian != null) {
      discountFullCents = _toCents(manjian.group(1)!);
      discountCents = _toCents(manjian.group(2)!);
      work = work.replaceRange(manjian.start, manjian.end, ' ');
    } else {
      final dm = RegExp(r'(?:优惠|优惠了|立减|减免|红包|抵扣)[：:\s]*[¥￥]?\s*(\d+(?:\.\d+)?)')
          .firstMatch(work);
      if (dm != null) {
        discountCents = _toCents(dm.group(1)!);
        work = work.replaceRange(dm.start, dm.end, ' ');
      }
    }

    // ---- 金额 ---------------------------------------------------------------
    int? amountCents = _findAmount(work);
    if (amountCents == null &&
        discountFullCents != null &&
        discountCents != null) {
      amountCents = discountFullCents - discountCents;
    }

    // ---- 类型 ---------------------------------------------------------------
    final isRefund = raw.contains('退款');
    TxType type;
    if (isRefund) {
      type = TxType.income;
    } else if (RegExp(r'转账|转给|转到|转入|转出').hasMatch(raw)) {
      type = TxType.transfer;
    } else if (RegExp(r'工资|薪水|薪资|奖金|收入|进账|到账|利息|分红|报销|收到|返现').hasMatch(raw)) {
      type = TxType.income;
    } else {
      type = TxType.expense;
    }

    // ---- 描述 ---------------------------------------------------------------
    var desc = work;
    desc = desc.replaceAll(RegExp(r'[¥￥]'), ' ');
    desc = desc.replaceAll(RegExp(r'\d[\d,]*(?:\.\d{1,2})?'), ' ');
    desc = desc.replaceAll('元', ' ').replaceAll('块', ' ');
    desc = desc.replaceAll(RegExp(r'^(?:的|了|在|用|花)\s*|\s*(?:的|了)$'), ' ');
    desc = desc.replaceAll(RegExp(r'[\s,，。.、:：;；!！?？~～\-—_]+'), ' ').trim();
    final description = desc.isEmpty ? null : desc;

    String? reason;
    if (amountCents == null) {
      reason = '记账文本需包含金额和记账商品的描述';
    } else if (description == null) {
      reason = '请补充记账商品的描述';
    }

    final categoryHint = _categoryHint(raw, type);

    var confidence = 0.2;
    if (amountCents != null) confidence += 0.45;
    if (description != null) confidence += 0.2;
    if (dateTime != null) confidence += 0.05;
    if (paymentMethod != null) confidence += 0.05;
    if (reason != null) confidence = 0.1;

    return ParsedBill(
      type: type,
      amountCents: amountCents,
      discountCents: discountCents,
      title: description,
      merchant: description,
      paymentMethod: paymentMethod,
      accountHint: accountHint,
      dateTime: dateTime,
      categoryHint: categoryHint,
      isRefund: isRefund,
      confidence: confidence.clamp(0.0, 1.0).toDouble(),
      parserName: parserName,
      rawText: text,
      reason: reason,
    );
  }

  static int? _toCents(String token) {
    final s = token.replaceAll(',', '').trim();
    final v = double.tryParse(s);
    if (v == null) return null;
    return (v * 100).round();
  }

  static int? _findAmount(String work) {
    var m = RegExp(r'[¥￥]\s*(\d[\d,]*(?:\.\d{1,2})?)').firstMatch(work);
    if (m != null) return _toCents(m.group(1)!);
    m = RegExp(r'(\d[\d,]*(?:\.\d{1,2})?)\s*(?:元|块|块钱)').firstMatch(work);
    if (m != null) return _toCents(m.group(1)!);
    m = RegExp(r'(?:金额|实付|付款|支付)\s*[:：]?\s*(\d[\d,]*(?:\.\d{1,2})?)')
        .firstMatch(work);
    if (m != null) return _toCents(m.group(1)!);
    for (final mm in RegExp(r'\d[\d,]*(?:\.\d{1,2})?').allMatches(work)) {
      final v = _toCents(mm.group(0)!);
      if (v != null && v > 0) return v;
    }
    return null;
  }

  static (DateTime?, String) _takeDate(String text, DateTime now) {
    DateTime? built(int y, int mo, int d, int h, int mi, int se) {
      if (mo < 1 ||
          mo > 12 ||
          d < 1 ||
          d > 31 ||
          h > 23 ||
          mi > 59 ||
          se > 59) {
        return null;
      }
      final dt = DateTime(y, mo, d, h, mi, se);
      if (dt.year != y || dt.month != mo || dt.day != d) return null;
      return dt;
    }

    final full = RegExp(
      r'(\d{4})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})\s*[日号]?(?:\s*(\d{1,2})\s*[:：]\s*(\d{1,2})(?:\s*[:：]\s*(\d{1,2}))?)?',
    ).firstMatch(text);
    if (full != null) {
      final dt = built(
        int.parse(full.group(1)!),
        int.parse(full.group(2)!),
        int.parse(full.group(3)!),
        int.tryParse(full.group(4) ?? '') ?? 0,
        int.tryParse(full.group(5) ?? '') ?? 0,
        int.tryParse(full.group(6) ?? '') ?? 0,
      );
      if (dt != null) {
        return (dt, text.replaceRange(full.start, full.end, ' '));
      }
    }

    final md = RegExp(
      r'(?<!\d)(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]?(?:\s*(\d{1,2})\s*[:：]\s*(\d{1,2})(?:\s*[:：]\s*(\d{1,2}))?)?',
    ).firstMatch(text);
    if (md != null) {
      final dt = built(
        now.year,
        int.parse(md.group(1)!),
        int.parse(md.group(2)!),
        int.tryParse(md.group(3) ?? '') ?? 0,
        int.tryParse(md.group(4) ?? '') ?? 0,
        int.tryParse(md.group(5) ?? '') ?? 0,
      );
      if (dt != null) {
        return (dt, text.replaceRange(md.start, md.end, ' '));
      }
    }

    const relative = {'今天': 0, '今日': 0, '昨天': 1, '昨日': 1, '前天': 2};
    for (final e in relative.entries) {
      if (!text.contains(e.key)) continue;
      final tm = RegExp(r'(\d{1,2})\s*[:：]\s*(\d{2})(?:\s*[:：]\s*(\d{2}))?')
          .firstMatch(text);
      final h = tm == null ? 0 : int.parse(tm.group(1)!);
      final mi = tm == null ? 0 : int.parse(tm.group(2)!);
      final se = tm == null ? 0 : int.tryParse(tm.group(3) ?? '') ?? 0;
      final day = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: e.value));
      var rest = text.replaceFirst(e.key, ' ');
      if (tm != null) {
        rest = rest.replaceFirst(tm.group(0)!, ' ');
      }
      return (DateTime(day.year, day.month, day.day, h, mi, se), rest);
    }

    final tm = RegExp(
      r'(?<!\d)(\d{1,2})\s*[:：]\s*(\d{2})(?:\s*[:：]\s*(\d{2}))?',
    ).firstMatch(text);
    if (tm != null) {
      final h = int.parse(tm.group(1)!);
      final mi = int.parse(tm.group(2)!);
      if (h <= 23 && mi <= 59) {
        final dt = DateTime(
          now.year,
          now.month,
          now.day,
          h,
          mi,
          int.tryParse(tm.group(3) ?? '') ?? 0,
        );
        return (dt, text.replaceRange(tm.start, tm.end, ' '));
      }
    }

    return (null, text);
  }

  static String? _categoryHint(String text, TxType type) {
    final map = type == TxType.income
        ? kIncomeCategoryKeywords
        : kCategoryKeywords;
    for (final e in map.entries) {
      for (final kw in e.value) {
        if (text.contains(kw)) return e.key;
      }
    }
    return null;
  }
}
