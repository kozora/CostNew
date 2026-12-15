import '../../models/models.dart';
import 'ocr_service.dart';

/// 从 OCR 文本中解析出的一笔账单（字段可为空，由确认页补全）。
class ParsedBill {
  final TxType type;
  final int? amountCents;
  final int? discountCents;
  final String? title;
  final String? merchant;
  final String? note;
  final String? paymentMethod;
  final String? accountHint;
  final DateTime? dateTime;
  final String? sourceApp;
  final String? categoryHint;
  final bool isRefund;
  final double confidence;
  final String? parserName;
  final String rawText;

  /// 解析失败时的人类可读原因（如“未识别到金额，解析终止”）。
  final String? reason;

  /// 已知的“放弃解析”原因（如订单数据不完整）。
  final String? abandonReason;

  const ParsedBill({
    this.type = TxType.expense,
    this.amountCents,
    this.discountCents,
    this.title,
    this.merchant,
    this.note,
    this.paymentMethod,
    this.accountHint,
    this.dateTime,
    this.sourceApp,
    this.categoryHint,
    this.isRefund = false,
    this.confidence = 0,
    this.parserName,
    this.rawText = '',
    this.reason,
    this.abandonReason,
  });

  bool get hasAmount => amountCents != null && amountCents! > 0;

  /// 是否足以生成一条可保存的账单。
  bool get isValid => hasAmount;

  ParsedBill copyWith({
    TxType? type,
    int? amountCents,
    int? discountCents,
    String? title,
    String? merchant,
    String? note,
    String? paymentMethod,
    String? accountHint,
    DateTime? dateTime,
    String? sourceApp,
    String? categoryHint,
    bool? isRefund,
    double? confidence,
    String? parserName,
    String? rawText,
    String? reason,
    String? abandonReason,
  }) => ParsedBill(
    type: type ?? this.type,
    amountCents: amountCents ?? this.amountCents,
    discountCents: discountCents ?? this.discountCents,
    title: title ?? this.title,
    merchant: merchant ?? this.merchant,
    note: note ?? this.note,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    accountHint: accountHint ?? this.accountHint,
    dateTime: dateTime ?? this.dateTime,
    sourceApp: sourceApp ?? this.sourceApp,
    categoryHint: categoryHint ?? this.categoryHint,
    isRefund: isRefund ?? this.isRefund,
    confidence: confidence ?? this.confidence,
    parserName: parserName ?? this.parserName,
    rawText: rawText ?? this.rawText,
    reason: reason ?? this.reason,
    abandonReason: abandonReason ?? this.abandonReason,
  );
}

class _AmountCand {
  final int cents;
  final int lineIndex;
  final String line;
  double score;

  _AmountCand({
    required this.cents,
    required this.lineIndex,
    required this.line,
    required this.score,
  });
}

/// 单笔账单截图（支付宝 / 微信支付 / 云闪付 / 通用）的本地解析器。
///
/// 只做纯字符串启发式解析，不依赖网络，便于单元测试。
class ScreenshotParser {
  static const String parserName = 'ScreenshotParser';

  static ParsedBill parse({
    required String ocrText,
    List<OcrLine> lines = const [],
    String? sourceApp,
    DateTime? now,
  }) {
    final n = now ?? DateTime.now();
    final rawText = ocrText;
    final fromLines = lines.isNotEmpty;
    final source = sourceApp != null && sourceApp.trim().isNotEmpty
        ? _normalizeSourceApp(sourceApp)
        : _detectSourceApp(ocrText);

    final normalizedLines = <String>[];
    if (fromLines) {
      for (final l in lines) {
        final t = _normalizeText(l.text).trim();
        if (t.isNotEmpty) normalizedLines.add(t);
      }
    } else {
      for (final l in _normalizeText(ocrText).split('\n')) {
        final t = l.trim();
        if (t.isNotEmpty) normalizedLines.add(t);
      }
    }

    if (normalizedLines.isEmpty) {
      return ParsedBill(
        type: TxType.expense,
        sourceApp: source,
        parserName: parserName,
        rawText: rawText,
        confidence: 0,
        reason: 'OCR 文字为空',
      );
    }

    final allText = normalizedLines.join('\n');

    final isRefund = _detectRefund(allText);
    final type = _detectType(allText, isRefund: isRefund);
    final discount = _extractDiscount(normalizedLines);

    // ---- 金额候选收集与打分 -------------------------------------------------
    final heights = <double>[];
    if (fromLines) {
      for (final l in lines) {
        heights.add((l.bottom - l.top).abs());
      }
    }
    final cands = _collectAmountCandidates(normalizedLines, heights);
    if (cands.isNotEmpty) {
      final maxH = heights.isEmpty
          ? 0.0
          : heights.reduce((a, b) => a > b ? a : b);
      if (maxH > 0) {
        for (final c in cands) {
          final h = c.lineIndex < heights.length ? heights[c.lineIndex] : 0.0;
          c.score += 1.2 * (h / maxH).clamp(0.0, 1.0);
        }
      }
      if (discount != null && discount > 0) {
        // 有优惠时，看“订单金额/原价 - 优惠”是否落在某个候选上。
        for (final c in cands) {
          if (RegExp(r'订单金额|商品总价|订单总价|原价|门市价').hasMatch(c.line)) {
            final expected = c.cents - discount;
            if (expected <= 0) continue;
            for (final other in cands) {
              if (other.cents == expected) other.score += 4.0;
            }
          }
        }
      }
      if (isRefund) {
        for (final c in cands) {
          if (c.line.contains('退款金额') ||
              (c.line.contains('退款') && !c.line.contains('原价'))) {
            c.score += 6.0;
          }
        }
      }
      cands.sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return a.lineIndex.compareTo(b.lineIndex);
      });
    }

    final top = cands.isNotEmpty && cands.first.score > 0 ? cands.first : null;
    final amountCents = top?.cents;

    // ---- 时间 ----------------------------------------------------------------
    final dateTime = _extractDateTime(normalizedLines, n);

    // ---- 支付方式 / 账户提示 -----------------------------------------------
    final pay = _extractPayment(normalizedLines);
    final paymentMethod = pay.paymentMethod;
    final accountHint = pay.accountHint;

    // ---- 商户 / 标题 ---------------------------------------------------------
    final titleLabel = _extractLabeledValue(normalizedLines, const [
      '商品说明',
      '商品名称',
      '商品信息',
      '服务名称',
      '商品',
    ]);
    final merchantLabel = _extractLabeledValue(normalizedLines, const [
      '商户全称',
      '商户名称',
      '收款方',
      '收款商户',
      '商家名称',
      '商家',
    ]);
    final candidate = _pickCandidateText(
      normalizedLines,
      amountIndex: top?.lineIndex ?? -1,
    );
    final merchant = merchantLabel ?? candidate;
    final title = titleLabel ?? candidate ?? merchant;
    final categoryHint = _guessCategoryHint(allText);

    // ---- 缺失与放弃 ---------------------------------------------------------
    String? reason;
    String? abandonReason;

    if (amountCents == null) {
      if (_looksIncomplete(allText)) {
        abandonReason = '订单数据不完整（商品折叠+总价缺失）';
        reason = '未识别到金额，解析终止';
      } else {
        reason = '未识别到金额，解析终止';
      }
    }

    // ---- confidence ---------------------------------------------------------
    var conf = 0.25;
    if (amountCents != null) conf += 0.4;
    if (dateTime != null) conf += 0.1;
    if (merchant != null || title != null) conf += 0.15;
    if (paymentMethod != null) conf += 0.05;
    if (source != 'generic') conf += 0.05;
    if (top != null && cands.length > 1) {
      final margin = top.score - cands[1].score;
      if (margin >= 1.0) conf += 0.1;
    }
    if (isRefund) conf += 0.05;
    if (amountCents == null) conf = 0.15;
    conf = conf.clamp(0.0, 1.0).toDouble();

    return ParsedBill(
      type: type,
      amountCents: amountCents,
      discountCents: discount,
      title: title,
      merchant: merchant,
      note: _extractNote(normalizedLines),
      paymentMethod: paymentMethod,
      accountHint: accountHint,
      dateTime: dateTime,
      sourceApp: source,
      categoryHint: categoryHint,
      isRefund: isRefund,
      confidence: conf,
      parserName: parserName,
      rawText: rawText,
      reason: reason,
      abandonReason: abandonReason,
    );
  }

  /// 供其他解析器复用的日期解析（无年份时使用 [now] 的年份）。
  static DateTime? parseDateString(String text, {DateTime? now}) =>
      _tryParseDateString(text, now ?? DateTime.now());

  /// 从整段 OCR 文本猜测来源 App。
  static String detectSourceApp(String text) => _detectSourceApp(text);
}

String _normalizeSourceApp(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.contains('alipay') || s.contains('支付宝')) return 'alipay';
  if (s.contains('wechat') || s.contains('wx') || s.contains('微信'))
    return 'wechat';
  if (s.contains('union') || s.contains('云闪付') || s.contains('银联'))
    return 'unionpay';
  if (s.isEmpty) return 'generic';
  return 'generic';
}

String _detectSourceApp(String text) {
  if (text.contains('微信')) return 'wechat';
  if (text.contains('支付宝') ||
      text.contains('蚂蚁') ||
      text.contains('余额宝') ||
      text.contains('花呗')) {
    return 'alipay';
  }
  if (text.contains('云闪付') || text.contains('银联')) return 'unionpay';
  return 'generic';
}

String _normalizeText(String input) {
  final sb = StringBuffer();
  for (final r in input.runes) {
    if (r >= 0xFF10 && r <= 0xFF19) {
      sb.writeCharCode(r - 0xFF10 + 0x30);
    } else if (r == 0x3000) {
      sb.write(' ');
    } else if (r == 0x2212) {
      sb.write('-');
    } else if (r == 0xFFE5) {
      sb.write('¥');
    } else {
      sb.writeCharCode(r);
    }
  }
  var out = sb.toString().replaceAll('\u00A0', ' ');
  out = out.replaceAllMapped(RegExp(r'(?<=[0-9])\s+(?=[0-9])'), (_) => '');
  out = out.replaceAllMapped(
    RegExp(r'(?<=[0-9])\s*([.,])\s*(?=[0-9])'),
    (m) => m.group(1)!,
  );
  return out;
}

bool _detectRefund(String text) {
  return text.contains('退款') || text.contains('已退回') || text.contains('退回原');
}

TxType _detectType(String text, {required bool isRefund}) {
  if (isRefund) return TxType.income;
  if (text.contains('转账')) return TxType.transfer;
  if (RegExp(r'收款成功|已收款|收款到账|收入|到账|收到').hasMatch(text)) {
    return TxType.income;
  }
  return TxType.expense;
}

bool _looksIncomplete(String text) {
  final collapsed =
      text.contains('查看全部商品') ||
      text.contains('商品折叠') ||
      text.contains('收起') ||
      RegExp(r'共\s*\d+\s*件').hasMatch(text);
  if (!collapsed) return false;
  // 只要存在总价/实付/合计等锚点，就不算“总价缺失”。
  return !RegExp(r'实付|合计|总计|支付金额|付款金额|订单金额').hasMatch(text);
}

int? _toCents(String token) {
  final s = token.replaceAll(',', '').replaceAll(' ', '').trim();
  if (s.isEmpty) return null;
  final v = double.tryParse(s);
  if (v == null) return null;
  return (v * 100).round();
}

bool _skipForAmount(String line) {
  if (RegExp(r'\d+\s*[年月日]').hasMatch(line)) return true;
  if (line.contains('时间') || line.contains('日期')) return true;
  if (RegExp(r'单号|编号|卡号|手机号|电话|验证码').hasMatch(line)) return true;
  if (RegExp(r'^\d{1,2}[:：]\d{2}').hasMatch(line)) return true;
  if (line.contains('尾号')) return true;
  return false;
}

double _anchorBonus(String line) {
  var best = 0.0;
  void take(String kw, double v) {
    if (line.contains(kw) && v > best) best = v;
  }

  take('实际支付', 5.0);
  take('实付', 5.0);
  take('支付金额', 4.5);
  take('付款金额', 4.5);
  take('交易金额', 4.5);
  take('消费金额', 4.0);
  take('订单金额', 3.0);
  take('商品总价', 3.0);
  take('订单总价', 3.0);
  take('合计', 2.0);
  take('总计', 2.0);
  take('共计', 1.5);
  take('金额', 2.0);
  return best;
}

double _penalty(String line) {
  var p = 0.0;
  for (final kw in const [
    '优惠',
    '立减',
    '减免',
    '折扣',
    '红包',
    '抵扣',
    '积分',
    '满减',
    '返现',
    '已省',
    '省了',
  ]) {
    if (line.contains(kw)) p -= 8;
  }
  if (line.contains('余额') || line.contains('可用')) p -= 6;
  if (line.contains('原价') || line.contains('门市价')) p -= 2;
  if (line.contains('最高') || line.contains('奖励') || line.contains('抽奖')) p -= 4;
  return p;
}

List<_AmountCand> _collectAmountCandidates(
  List<String> lines,
  List<double> heights,
) {
  final found = <String, _AmountCand>{};

  void put(
    int idx,
    int? cents, {
    required bool hasSymbol,
    required bool hasYuan,
    required bool wholeLine,
    required bool signed,
  }) {
    if (cents == null || cents <= 0) return;
    final line = lines[idx];
    var score = 1.0;
    if (hasSymbol) score += 0.8;
    if (hasYuan) score += 0.8;
    if (wholeLine) score += 0.7;
    if (signed) score += 0.25;
    score += _anchorBonus(line);
    score += _penalty(line);
    final key = '$idx:$cents';
    final prev = found[key];
    if (prev == null || score > prev.score) {
      found[key] = _AmountCand(
        cents: cents,
        lineIndex: idx,
        line: line,
        score: score,
      );
    }
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;
    if (_skipForAmount(line)) continue;

    // 1) 整行只有金额（可带 +/- 与 ¥）
    final whole = RegExp(
      r'^([+\-]?)\s*[¥￥]?\s*(\d[\d,]*(?:\.\d{1,2})?)\s*(元)?$',
    ).firstMatch(line);
    if (whole != null) {
      put(
        i,
        _toCents(whole.group(2)!),
        hasSymbol: line.contains('¥') || line.contains('￥'),
        hasYuan: whole.group(3) != null,
        wholeLine: true,
        signed: whole.group(1)!.isNotEmpty,
      );
    }

    // 2) 带货币符号的金额
    for (final m in RegExp(
      r'[¥￥]\s*([+\-]?)\s*(\d[\d,]*(?:\.\d{1,2})?)',
    ).allMatches(line)) {
      put(
        i,
        _toCents(m.group(2)!),
        hasSymbol: true,
        hasYuan: false,
        wholeLine: false,
        signed: (m.group(1) ?? '').isNotEmpty,
      );
    }

    // 3) 带“元”的金额
    for (final m in RegExp(
      r'([+\-]?)\s*(\d[\d,]*(?:\.\d{1,2})?)\s*元',
    ).allMatches(line)) {
      put(
        i,
        _toCents(m.group(2)!),
        hasSymbol: false,
        hasYuan: true,
        wholeLine: false,
        signed: (m.group(1) ?? '').isNotEmpty,
      );
    }

    // 4) 有金额锚点的行：抓行里的数字
    if (_anchorBonus(line) > 0) {
      for (final m in RegExp(
        r'([+\-]?)\s*(\d[\d,]*(?:\.\d{1,2})?)',
      ).allMatches(line)) {
        put(
          i,
          _toCents(m.group(2)!),
          hasSymbol: false,
          hasYuan: false,
          wholeLine: false,
          signed: (m.group(1) ?? '').isNotEmpty,
        );
      }
    }
  }

  return found.values.toList();
}

int? _extractDiscount(List<String> lines) {
  final values = <int>[];
  for (final line in lines) {
    final full = RegExp(r'满\s*(\d+(?:\.\d+)?)\s*减\s*(\d+(?:\.\d+)?)')
        .firstMatch(line);
    if (full != null) {
      final c = _toCents(full.group(2)!);
      if (c != null && c > 0) values.add(c);
      continue;
    }
    if (!RegExp(r'优惠|立减|减免|折扣|红包|抵扣|满减|返现|已省').hasMatch(line)) {
      continue;
    }
    for (final m in RegExp(r'(\d[\d,]*(?:\.\d{1,2})?)').allMatches(line)) {
      final c = _toCents(m.group(1)!);
      if (c != null && c > 0) values.add(c);
    }
  }
  if (values.isEmpty) return null;
  values.sort();
  return values.last;
}

DateTime? _tryParseDateString(String text, DateTime now) {
  final t = text.replaceAll('\u00A0', ' ');

  DateTime? build(int y, int mo, int d, int h, int mi, int se) {
    if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || se > 59) {
      return null;
    }
    final dt = DateTime(y, mo, d, h, mi, se);
    if (dt.year != y || dt.month != mo || dt.day != d) return null;
    return dt;
  }

  final full = RegExp(
    r'(\d{4})\s*[年\-/.]\s*(\d{1,2})\s*[月\-/.]\s*(\d{1,2})\s*日?(?:\s*(\d{1,2})\s*[:：]\s*(\d{1,2})(?:\s*[:：]\s*(\d{1,2}))?)?',
  ).firstMatch(t);
  if (full != null) {
    final r = build(
      int.parse(full.group(1)!),
      int.parse(full.group(2)!),
      int.parse(full.group(3)!),
      int.tryParse(full.group(4) ?? '') ?? 0,
      int.tryParse(full.group(5) ?? '') ?? 0,
      int.tryParse(full.group(6) ?? '') ?? 0,
    );
    if (r != null) return r;
  }

  final md = RegExp(
    r'(?<!\d)(\d{1,2})\s*月\s*(\d{1,2})\s*日?(?:\s*(\d{1,2})\s*[:：]\s*(\d{1,2})(?:\s*[:：]\s*(\d{1,2}))?)?',
  ).firstMatch(t);
  if (md != null) {
    final r = build(
      now.year,
      int.parse(md.group(1)!),
      int.parse(md.group(2)!),
      int.tryParse(md.group(3) ?? '') ?? 0,
      int.tryParse(md.group(4) ?? '') ?? 0,
      int.tryParse(md.group(5) ?? '') ?? 0,
    );
    if (r != null) return r;
  }

  final numericMd = RegExp(
    r'(?<!\d)(\d{1,2})[\-/](\d{1,2})\s+(\d{1,2})[:：](\d{1,2})',
  ).firstMatch(t);
  if (numericMd != null) {
    final r = build(
      now.year,
      int.parse(numericMd.group(1)!),
      int.parse(numericMd.group(2)!),
      int.parse(numericMd.group(3)!),
      int.parse(numericMd.group(4)!),
      0,
    );
    if (r != null) return r;
  }

  const relative = {'今天': 0, '今日': 0, '昨天': 1, '昨日': 1, '前天': 2};
  for (final e in relative.entries) {
    if (!t.contains(e.key)) continue;
    final tm = RegExp(r'(\d{1,2})\s*[:：]\s*(\d{2})(?:\s*[:：]\s*(\d{2}))?')
        .firstMatch(t);
    final h = tm == null ? 0 : int.parse(tm.group(1)!);
    final mi = tm == null ? 0 : int.parse(tm.group(2)!);
    final se = tm == null ? 0 : int.tryParse(tm.group(3) ?? '') ?? 0;
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: e.value));
    return DateTime(day.year, day.month, day.day, h, mi, se);
  }

  final tm = RegExp(r'(?<!\d)(\d{1,2})\s*[:：]\s*(\d{2})(?:\s*[:：]\s*(\d{2}))?')
      .firstMatch(t);
  if (tm != null) {
    final h = int.parse(tm.group(1)!);
    final mi = int.parse(tm.group(2)!);
    if (h <= 23 && mi <= 59) {
      return DateTime(
        now.year,
        now.month,
        now.day,
        h,
        mi,
        int.tryParse(tm.group(3) ?? '') ?? 0,
      );
    }
  }

  return null;
}

DateTime? _extractDateTime(List<String> lines, DateTime now) {
  // 先看带有“时间”锚点的行
  for (final line in lines) {
    if (!RegExp(r'时间|日期').hasMatch(line)) continue;
    final dt = _tryParseDateString(line, now);
    if (dt != null) return dt;
  }
  for (final line in lines) {
    final dt = _tryParseDateString(line, now);
    if (dt != null) return dt;
  }
  return null;
}

({String? paymentMethod, String? accountHint}) _extractPayment(
  List<String> lines,
) {
  String? payment;
  for (final line in lines) {
    final m = RegExp(r'^(?:付款方式|支付方式|扣款方式|支付账户|付款账户|收款方式|交易方式)\s*[：:]?\s*(.+)$')
        .firstMatch(line.trim());
    if (m != null) {
      var v = m.group(1)!.trim();
      v = v.replaceAll(RegExp(r'[>›→]+\s*$'), '').trim();
      if (v.isNotEmpty) {
        payment = v;
        break;
      }
    }
  }
  if (payment == null) {
    for (final line in lines) {
      final m = RegExp(r'(?:已)?使用\s*(.+?)\s*(?:支付|付款)').firstMatch(line);
      if (m != null) {
        final v = m.group(1)!.trim();
        if (v.isNotEmpty) {
          payment = v;
          break;
        }
      }
    }
  }
  if (payment == null) {
    const cards = ['余额宝', '零钱通', '微信零钱', '花呗', '白条', '云闪付'];
    for (final line in lines) {
      if (line.length > 30) continue;
      for (final c in cards) {
        if (line.contains(c)) {
          payment = c;
          break;
        }
      }
      if (payment != null) break;
    }
  }

  String? tail;
  if (payment != null) {
    tail = _extractTail(payment);
  }
  if (payment == null) return (paymentMethod: null, accountHint: null);
  return (paymentMethod: payment, accountHint: tail ?? payment);
}

String? _extractTail(String text) {
  final m1 = RegExp(r'尾号\s*(\d{4,19})').firstMatch(text);
  if (m1 != null) {
    final v = m1.group(1)!;
    return v.length > 4 ? v.substring(v.length - 4) : v;
  }
  final m2 = RegExp(r'[（(]\s*(\d{4})\s*[)）]').firstMatch(text);
  if (m2 != null) return m2.group(1);
  final m3 = RegExp(r'[*＊]{2,}\s*(\d{4})').firstMatch(text);
  if (m3 != null) return m3.group(1);
  return null;
}

String? _extractLabeledValue(List<String> lines, List<String> keys) {
  final sorted = [...keys]..sort((a, b) => b.length.compareTo(a.length));
  for (final line in lines) {
    final t = line.trim();
    for (final k in sorted) {
      if (!t.contains(k)) continue;
      var v = t.substring(t.indexOf(k) + k.length).trim();
      v = v.replaceFirst(RegExp(r'^[：:]\s*'), '').trim();
      if (v.isEmpty) continue;
      if (v.length > 60) continue;
      return v;
    }
  }
  return null;
}

const _noiseExact = <String>{
  '账单详情',
  '交易详情',
  '订单详情',
  '支付成功',
  '支付失败',
  '交易成功',
  '交易失败',
  '付款成功',
  '已支付',
  '支付完成',
  '查看账单',
  '查看详情',
  '查看更多',
  '更多',
  '完成',
  '返回',
  '关闭',
  '微信支付',
  '支付宝',
  '云闪付',
  '全部账单',
  '账单',
  '当前状态',
  '交易状态',
  '支付状态',
  '交易类型',
  '商品说明',
  '备注',
  '评价',
  '账单服务',
};

bool _isNoiseText(String t) {
  final s = t.trim();
  if (s.isEmpty) return true;
  if (_noiseExact.contains(s)) return true;
  if (RegExp(r'^[+\-]?\s*[¥￥]?\s*[\d,.]+\s*元?$').hasMatch(s)) return true;
  if (RegExp(r'^[\d\s:：\-./年月日]+$').hasMatch(s)) return true;
  if (RegExp(
    r'时间|日期|单号|编号|订单号|交易号|流水号|方式|状态|成功|失败|详情|账单|查看|返回|关闭|商户全称|商户名称|收款方|收款商户|商家名称|商品说明|商品名称|商品信息|服务名称',
  ).hasMatch(s)) {
    return true;
  }
  if (s.length > 40) return true;
  return false;
}

String? _pickCandidateText(List<String> lines, {required int amountIndex}) {
  String? best;
  var bestScore = 0.0;
  for (var i = 0; i < lines.length; i++) {
    if (i == amountIndex) continue;
    final t = lines[i].trim();
    if (_isNoiseText(t)) continue;
    var score = 1.0;
    if ((i - amountIndex).abs() == 1) score += 3.0;
    if (RegExp(r'公司|店|超市|咖啡|餐厅|饭店|药房|银行|科技|工作室|商场|商城').hasMatch(t)) {
      score += 1.5;
    }
    if (t.length < 2) score -= 2;
    if (score > bestScore) {
      bestScore = score;
      best = t;
    }
  }
  return best;
}

String? _extractNote(List<String> lines) {
  for (final line in lines) {
    final m = RegExp(r'^(?:订单号|交易单号|商户单号)\s*[：:]?\s*(.+)$').firstMatch(line);
    if (m != null) return m.group(1)!.trim();
  }
  return null;
}

String? _guessCategoryHint(String text) {
  const map = <String, List<String>>{
    '餐饮': [
      '餐',
      '饭',
      '早餐',
      '午餐',
      '晚餐',
      '外卖',
      '星巴克',
      '瑞幸',
      '奶茶',
      '咖啡',
      '火锅',
      '烧烤',
    ],
    '交通': ['打车', '滴滴', '地铁', '公交', '高铁', '机票', '加油', '停车', '单车'],
    '购物': ['淘宝', '天猫', '京东', '拼多多', '超市', '商城', '购物'],
    '娱乐': ['电影', '游戏', '视频', '会员', '酒店', '旅游', '健身'],
    '医疗': ['医院', '药', '门诊', '体检', '诊所'],
    '教育': ['课程', '学费', '培训', '书店'],
    '通讯': ['话费', '流量', '宽带', '充值'],
  };
  for (final e in map.entries) {
    for (final kw in e.value) {
      if (text.contains(kw)) return e.key;
    }
  }
  return null;
}
