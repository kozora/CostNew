import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/money.dart';

/// 汇率服务异常。
class ExchangeRateException implements Exception {
  final String message;

  const ExchangeRateException(this.message);

  @override
  String toString() => message;
}

/// 一次成功获取的汇率快照。
///
/// ratesToCny: 1 单位该币种 = ? CNY（应用程序内部统一使用的口径）。
class ExchangeRateQuote {
  final Map<String, double> ratesToCny;
  final DateTime updatedAt;
  final String source;

  const ExchangeRateQuote({
    required this.ratesToCny,
    required this.updatedAt,
    required this.source,
  });

  int get updatedAtMs => updatedAt.millisecondsSinceEpoch;
}

/// 免费、无需 API Key 的实时汇率接口适配器。
///
/// 主接口：https://open.er-api.com/v6/latest/CNY
///   （ExchangeRate-API 的开放免费端点，166 种币种，每天更新一次，带更新时间）
/// 备用接口：https://api.frankfurter.dev/v1/latest?base=CNY
///   （ECB 参考汇率，约 30 种币种）
///
/// 两个接口均返回「1 CNY = X 外币」，本服务会反转成 App 的
/// currencyRatesToCny 口径「1 外币 = Y CNY」。
class ExchangeRateService {
  static const String openErApiUrl = 'https://open.er-api.com/v6/latest/CNY';
  static const String frankfurterUrl =
      'https://api.frankfurter.dev/v1/latest?base=CNY';

  final http.Client? client;
  final Duration timeout;

  const ExchangeRateService({
    this.client,
    this.timeout = const Duration(seconds: 15),
  });

  /// 获取最新汇率。主接口失败时自动回退到 Frankfurter。
  Future<ExchangeRateQuote> fetchLatest() async {
    final c = client ?? http.Client();
    try {
      Object? primaryError;
      try {
        final json = await _getJson(c, openErApiUrl);
        return parseOpenErApi(json);
      } catch (e) {
        primaryError = e;
      }
      try {
        final json = await _getJson(c, frankfurterUrl);
        return parseFrankfurter(json);
      } catch (e) {
        throw ExchangeRateException('更新汇率失败：$primaryError；备用接口：$e');
      }
    } finally {
      if (client == null) c.close();
    }
  }

  Future<Map<String, dynamic>> _getJson(http.Client c, String url) async {
    final resp = await c.get(Uri.parse(url)).timeout(timeout);
    if (resp.statusCode != 200) {
      throw ExchangeRateException('HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is! Map) {
      throw const ExchangeRateException('响应不是 JSON 对象');
    }
    return Map<String, dynamic>.from(decoded);
  }

  /// 解析 open.er-api.com 的 /v6/latest/CNY 响应。
  static ExchangeRateQuote parseOpenErApi(Map<String, dynamic> json) {
    if ((json['result'] ?? '') != 'success') {
      throw ExchangeRateException(
        '接口返回失败：${json['error-type'] ?? json['result']}',
      );
    }
    final base = (json['base_code'] ?? '').toString().toUpperCase();
    if (base.isNotEmpty && base != 'CNY') {
      throw ExchangeRateException('接口基准币种不是 CNY：$base');
    }
    final raw = json['rates'];
    if (raw is! Map) throw const ExchangeRateException('响应缺少 rates');
    final rates = _invertToCny(raw);
    if (rates.length < 10) {
      throw const ExchangeRateException('接口返回的币种数量过少');
    }
    final ts = (json['time_last_update_unix'] as num?)?.toInt();
    final updatedAt = ts == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true).toLocal();
    return ExchangeRateQuote(
      ratesToCny: rates,
      updatedAt: updatedAt,
      source: 'open.er-api.com',
    );
  }

  /// 解析 api.frankfurter.dev 的 /v1/latest?base=CNY 响应。
  static ExchangeRateQuote parseFrankfurter(Map<String, dynamic> json) {
    final base = (json['base'] ?? '').toString().toUpperCase();
    if (base.isNotEmpty && base != 'CNY') {
      throw ExchangeRateException('接口基准币种不是 CNY：$base');
    }
    final raw = json['rates'];
    if (raw is! Map) throw const ExchangeRateException('响应缺少 rates');
    final rates = _invertToCny(raw);
    if (rates.length < 10) {
      throw const ExchangeRateException('接口返回的币种数量过少');
    }
    final date = json['date']?.toString();
    final parsed = date == null ? null : DateTime.tryParse('${date}T00:00:00Z');
    return ExchangeRateQuote(
      ratesToCny: rates,
      updatedAt: (parsed ?? DateTime.now()).toLocal(),
      source: 'frankfurter.dev',
    );
  }

  static Map<String, double> _invertToCny(Map raw) {
    final out = <String, double>{'CNY': 1.0};
    for (final code in kSupportedCurrencies) {
      if (code == 'CNY') continue;
      final v = raw[code];
      if (v is num && v.isFinite && v > 0) {
        // 1 CNY = v code  →  1 code = 1 / v CNY
        final inverted = 1 / v.toDouble();
        if (inverted.isFinite && inverted > 0) out[code] = inverted;
      }
    }
    return out;
  }
}
