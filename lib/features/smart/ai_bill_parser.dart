import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart'
    as http; // ignore: depend_on_referenced_packages

import '../../core/date_utils.dart' as date_utils;
import '../../models/models.dart';
import 'screenshot_parser.dart';

/// AI 解析异常，message 为可直接展示的中文。
class AiBillParserException implements Exception {
  final String message;
  const AiBillParserException(this.message);

  @override
  String toString() => message;
}

/// 智能识别（BETA）：用 OpenAI 兼容 /chat/completions 对 OCR 文本做结构化抽取。
///
/// 注意：本类不消费每日配额，调用方应先调用 AppState.consumeAiQuota()。
class AiBillParser {
  final String baseUrl;
  final String apiKey;
  final String model;
  final http.Client? client;
  final Duration timeout;

  AiBillParser({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.client,
    this.timeout = const Duration(seconds: 30),
  });

  static const String systemPrompt = '''
你是一个中文记账助手。请从用户提供的支付/账单截图的 OCR 文本中提取一笔账单，严格且仅返回一个 JSON 对象，不要输出 Markdown 代码块、解释或多余文字。
JSON 字段固定为：
- type: "expense" | "income" | "transfer"
- amount: 数字，单位为元（实付金额，已扣优惠）
- discount: 数字，优惠金额，没有则为 0
- title: 商品或消费描述
- merchant: 商户名称
- payment_method: 支付方式（如 "招商银行储蓄卡(4132)"、"花呗"）
- date: 日期时间，格式 "YYYY-MM-DD HH:mm"，无法确定则为 null
- category_hint: 分类提示（如 餐饮 / 交通 / 购物）
无法确定的字段用 null 或空字符串。''';

  Uri _endpoint() {
    var base = baseUrl.trim();
    if (base.isEmpty) base = 'https://api.openai.com/v1';
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    if (base.endsWith('/chat/completions')) return Uri.parse(base);
    final uri = Uri.tryParse(base);
    if (uri != null && (uri.path.isEmpty || uri.path == '/')) {
      base = '$base/v1';
    }
    return Uri.parse('$base/chat/completions');
  }

  /// 调用 AI 并把 OCR 文本解析为 ParsedBill。失败抛出中文 [AiBillParserException]。
  Future<ParsedBill> parse(String ocrText) async {
    final text = ocrText.trim();
    if (text.isEmpty) {
      throw const AiBillParserException('OCR 文字为空，无法进行 AI 识别');
    }
    if (apiKey.trim().isEmpty) {
      throw const AiBillParserException('未配置 AI API Key，请先在智能记账设置中配置');
    }
    if (model.trim().isEmpty) {
      throw const AiBillParserException('未配置 AI 模型名称，请先在智能记账设置中配置');
    }

    final body = jsonEncode({
      'model': model,
      'temperature': 0,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        {'role': 'user', 'content': 'OCR 文本：\n$text'},
      ],
    });

    final ownClient = client == null;
    final http.Client c = client ?? http.Client();
    http.Response resp;
    try {
      resp = await c
          .post(
            _endpoint(),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${apiKey.trim()}',
            },
            body: body,
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const AiBillParserException('AI 识别请求超时，请检查网络后重试');
    } catch (e) {
      throw AiBillParserException('AI 网络异常，请检查网络后重试（$e）');
    } finally {
      if (ownClient) c.close();
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final snippet = resp.body.length > 200
          ? resp.body.substring(0, 200)
          : resp.body;
      throw AiBillParserException(
        'AI 接口返回错误（HTTP ${resp.statusCode}）：$snippet',
      );
    }

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(resp.body);
      data = Map<String, dynamic>.from(decoded as Map);
    } catch (_) {
      throw const AiBillParserException('AI 接口返回内容不是有效 JSON');
    }

    String? content;
    final choices = data['choices'];
    if (choices is List && choices.isNotEmpty) {
      final first = choices.first;
      if (first is Map) {
        final message = first['message'];
        if (message is Map) {
          content = message['content']?.toString();
        }
      }
    }
    if (content == null || content.trim().isEmpty) {
      throw const AiBillParserException('AI 返回内容为空，请重试');
    }

    final bill = parseAiJson(content, rawText: ocrText);
    if (bill == null) {
      throw const AiBillParserException('AI 返回内容无法解析为账单 JSON，请重试');
    }
    if (bill.amountCents == null || bill.amountCents! <= 0) {
      throw const AiBillParserException('AI 未能识别出有效金额');
    }
    return bill;
  }

  /// 解析 AI 返回的 JSON 文本（容错 Markdown 代码围栏）。
  /// 无法解析或没有有效字段时返回 null。
  static ParsedBill? parseAiJson(
    String content, {
    String rawText = '',
    DateTime? now,
  }) {
    final map = extractJsonObject(content);
    if (map == null) return null;

    final typeRaw = (map['type'] ?? '').toString().toLowerCase();
    TxType type;
    if (typeRaw.contains('income') || typeRaw.contains('收入')) {
      type = TxType.income;
    } else if (typeRaw.contains('transfer') || typeRaw.contains('转账')) {
      type = TxType.transfer;
    } else {
      type = TxType.expense;
    }

    final amountCents = _toCents(map['amount']);
    final discountCents = _toCents(map['discount']);

    String? str(dynamic v) {
      if (v == null) return null;
      final s = v.toString().trim();
      if (s.isEmpty || s.toLowerCase() == 'null') return null;
      return s;
    }

    final payment = str(map['payment_method']) ?? str(map['paymentMethod']);
    DateTime? dt;
    final dateStr = str(map['date']);
    if (dateStr != null) {
      dt = date_utils.parseFlexibleDate(dateStr, now: now);
    }

    final isRefund =
        map['is_refund'] == true ||
        map['isRefund'] == true ||
        (str(map['is_refund']) ?? '').toLowerCase() == 'true';

    final confidence = (map['confidence'] is num)
        ? (map['confidence'] as num).toDouble()
        : 0.8;

    return ParsedBill(
      type: type,
      amountCents: amountCents,
      discountCents: discountCents,
      title: str(map['title']),
      merchant: str(map['merchant']),
      note: str(map['note']),
      paymentMethod: payment,
      accountHint: payment == null ? null : (_tailOf(payment) ?? payment),
      dateTime: dt,
      sourceApp: str(map['source_app']) ?? str(map['sourceApp']),
      categoryHint: str(map['category_hint']) ?? str(map['categoryHint']),
      isRefund: isRefund,
      confidence: confidence.clamp(0.0, 1.0).toDouble(),
      parserName: 'AiBillParser',
      rawText: rawText,
    );
  }

  /// 从带围栏/解释性文字的 AI 回复中提取第一个 JSON 对象。
  static Map<String, dynamic>? extractJsonObject(String content) {
    var s = content.trim();
    if (s.isEmpty) return null;

    // 去掉 Markdown 代码围栏
    s = s.replaceAll(RegExp(r'^```[a-zA-Z0-9_]*\s*'), '');
    s = s.replaceAll(RegExp(r'\s*```\s*$'), '');

    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    final candidate = s.substring(start, end + 1);
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // 继续尝试下一种方式
    }

    // 有些模型会返回转义字符串
    try {
      final decoded = jsonDecode('"$candidate"');
      if (decoded is String) {
        final inner = jsonDecode(decoded);
        if (inner is Map) return Map<String, dynamic>.from(inner);
      }
    } catch (_) {}

    return null;
  }

  static int? _toCents(dynamic v) {
    if (v == null) return null;
    if (v is num) return (v.toDouble() * 100).round();
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    final cleaned = s
        .replaceAll(RegExp(r'[¥￥,\s]'), '')
        .replaceAll('元', '')
        .replaceAll('+', '');
    final d = double.tryParse(cleaned);
    if (d == null) return null;
    return (d * 100).round();
  }

  static String? _tailOf(String text) {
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
}
