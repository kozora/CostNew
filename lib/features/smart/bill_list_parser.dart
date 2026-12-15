import 'dart:math' as math;

import '../../models/models.dart';
import 'ocr_service.dart';
import 'screenshot_parser.dart';

class _Row {
  final List<OcrLine> parts;
  _Row(this.parts);

  String get text => parts
      .map((e) => e.text.trim())
      .where((e) => e.isNotEmpty)
      .join(' ')
      .trim();

  double get centerY {
    var sum = 0.0;
    for (final p in parts) {
      sum += (p.top + p.bottom) / 2;
    }
    return sum / parts.length;
  }

  double get top {
    var v = parts.first.top;
    for (final p in parts) {
      if (p.top < v) v = p.top;
    }
    return v;
  }
}

class _RowAmount {
  final int cents;
  final bool negative;
  final int start;
  final int end;

  _RowAmount(this.cents, this.negative, this.start, this.end);
}

/// 账单列表截图（支付宝 / 微信 / 云闪付 账单列表）的批量解析器。
class BillListParser {
  static const String parserName = 'BillListParser';

  static List<ParsedBill> parseList(OcrResult result, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final rows = _buildRows(result);
    if (rows.isEmpty) return const [];

    final source = ScreenshotParser.detectSourceApp(result.text);
    final bills = <ParsedBill>[];
    final seen = <String>{};

    for (var i = 0; i < rows.length; i++) {
      final rowText = rows[i].text;
      if (rowText.isEmpty) continue;
      final am = _findRowAmount(rowText);
      if (am == null) continue;
      if (_isNoiseRow(rowText)) continue;

      // 同一行去掉金额后剩下的文字
      final rest =
          '${rowText.substring(0, am.start)} ${rowText.substring(am.end)}'
              .trim();
      final restNoDate = _stripDateNoise(rest);

      DateTime? dateTime = ScreenshotParser.parseDateString(rest, now: n);
      if (dateTime == null) {
        for (final d in [1, -1, 2, -2]) {
          final j = i + d;
          if (j < 0 || j >= rows.length) continue;
          final r = rows[j].text;
          if (r.isEmpty || _isNoiseRow(r) || _findRowAmount(r) != null)
            continue;
          dateTime ??= ScreenshotParser.parseDateString(r, now: n);
          if (dateTime != null) break;
        }
      }

      String? title;
      if (restNoDate.length >= 2 && !_isNoiseRow(restNoDate)) {
        title = restNoDate;
      }
      if (title == null) {
        for (final d in [1, -1, 2, -2]) {
          final j = i + d;
          if (j < 0 || j >= rows.length) continue;
          final r = rows[j].text;
          if (r.isEmpty || _isNoiseRow(r) || _findRowAmount(r) != null)
            continue;
          final candidate = _stripDateNoise(r);
          if (candidate.length >= 2 && !_isNoiseRow(candidate)) {
            title = candidate;
            break;
          }
        }
      }

      var type = am.negative ? TxType.expense : TxType.income;
      var isRefund = false;
      if (RegExp(r'退款|已退|退回').hasMatch(rowText)) {
        isRefund = true;
        type = TxType.income;
      } else if (rowText.contains('转账')) {
        type = TxType.transfer;
      }

      var confidence = 0.55;
      if (title != null) confidence += 0.2;
      if (dateTime != null) confidence += 0.15;

      final key =
          '${am.cents}|${title ?? ''}|${dateTime?.millisecondsSinceEpoch ?? 0}';
      if (!seen.add(key)) continue;

      bills.add(
        ParsedBill(
          type: type,
          amountCents: am.cents,
          title: title,
          merchant: title,
          dateTime: dateTime,
          sourceApp: source,
          isRefund: isRefund,
          confidence: confidence.clamp(0.0, 1.0).toDouble(),
          parserName: parserName,
          rawText: rowText,
        ),
      );
    }

    return bills;
  }

  static List<_Row> _buildRows(OcrResult result) {
    final raw = result.lines.where((l) => l.text.trim().isNotEmpty).toList();
    if (raw.isEmpty) {
      // 无坐标数据时的顺序兜底：每行一条记录
      return result.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .map((e) => _Row([OcrLine(text: e)]))
          .toList();
    }

    final hasGeometry = raw.any(
      (l) => (l.bottom - l.top).abs() > 1 || (l.right - l.left).abs() > 1,
    );
    if (!hasGeometry) {
      return raw.map((e) => _Row([e])).toList();
    }

    final sorted = [...raw]
      ..sort((a, b) {
        final c = ((a.top + a.bottom) / 2).compareTo((b.top + b.bottom) / 2);
        if (c != 0) return c;
        return a.left.compareTo(b.left);
      });

    final heights =
        sorted.map((l) => (l.bottom - l.top).abs()).where((h) => h > 0).toList()
          ..sort();
    final median = heights.isEmpty ? 0.0 : heights[heights.length ~/ 2];
    final tolerance = math.max(6.0, median * 0.55);

    final rows = <_Row>[];
    for (final line in sorted) {
      final cy = (line.top + line.bottom) / 2;
      if (rows.isNotEmpty && (cy - rows.last.centerY).abs() <= tolerance) {
        rows.last.parts.add(line);
      } else {
        rows.add(_Row([line]));
      }
    }
    for (final r in rows) {
      r.parts.sort((a, b) => a.left.compareTo(b.left));
    }
    return rows;
  }

  static _RowAmount? _findRowAmount(String text) {
    final re = RegExp(
      r'(?:[¥￥]\s*)?([+\-−])\s*[¥￥]?\s*(\d[\d,]*(?:\.\d{1,2})?)\s*(?:元)?',
    );
    for (final m in re.allMatches(text)) {
      final cents = _toCents(m.group(2)!);
      if (cents == null || cents <= 0) continue;
      return _RowAmount(
        cents,
        (m.group(1) == '-' || m.group(1) == '−'),
        m.start,
        m.end,
      );
    }
    return null;
  }

  static int? _toCents(String token) {
    final s = token.replaceAll(',', '').replaceAll(' ', '').trim();
    final v = double.tryParse(s);
    if (v == null) return null;
    return (v * 100).round();
  }

  static bool _isNoiseRow(String text) {
    final s = text.replaceAll(RegExp(r'\s+'), '');
    if (s.isEmpty) return true;
    if (RegExp(r'^(全部账单|账单|账单明细|筛选|搜索|统计|收支统计|交易记录|全部|月份|收支)$').hasMatch(s)) {
      return true;
    }
    if (RegExp(r'^(合计|总计|小计|共\d+笔|共\d+条|共\d+项)').hasMatch(s)) return true;
    if (RegExp(r'^(收入|支出)(合计|总计|统计)?[:：]?').hasMatch(s)) return true;
    if (RegExp(r'^(19|20)\d{2}年\d{1,2}月$|^\d{1,2}月$|^(19|20)\d{2}[-/]\d{1,2}$')
        .hasMatch(s)) {
      return true;
    }
    if (RegExp(r'^微信支付$|^支付宝$|^云闪付$|^全部$').hasMatch(s)) return true;
    return false;
  }

  static String _stripDateNoise(String s) {
    var out = s;
    out = out.replaceAll(
      RegExp(r'\d{4}\s*[年\-/.]\s*\d{1,2}\s*[月\-/.]\s*\d{1,2}\s*日?'),
      ' ',
    );
    out = out.replaceAll(RegExp(r'\d{1,2}\s*月\s*\d{1,2}\s*日?'), ' ');
    out = out.replaceAll(
      RegExp(r'\d{1,2}\s*[:：]\s*\d{2}(?:\s*[:：]\s*\d{2})?'),
      ' ',
    );
    out = out.replaceAll(RegExp(r'今天|今日|昨天|昨日|前天'), ' ');
    out = out.replaceAll(RegExp(r'^[\s|·\-–—]+|[\s|·\-–—]+$'), '');
    return out.trim();
  }
}
