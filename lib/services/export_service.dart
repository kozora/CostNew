import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/date_utils.dart';
import '../core/money.dart';
import '../models/models.dart';
import '../state/app_state.dart';

String _cellText(CellValue? v) {
  if (v == null) return '';
  if (v is TextCellValue) return v.value.text ?? '';
  if (v is IntCellValue) return v.value.toString();
  if (v is DoubleCellValue) return v.value.toString();
  if (v is BoolCellValue) return v.value.toString();
  if (v is DateCellValue) {
    return '${v.year}-${v.month.toString().padLeft(2, '0')}-${v.day.toString().padLeft(2, '0')}';
  }
  return v.toString();
}

class ExportService {
  static Future<Directory> _exportDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final out = Directory(p.join(dir.path, 'exports'));
    if (!await out.exists()) await out.create(recursive: true);
    return out;
  }

  static List<String> _headers() => const [
    '账单ID',
    '类型',
    '金额',
    '货币',
    '汇率',
    '本位币金额',
    '账本',
    '一级分类',
    '二级分类',
    '账户1',
    '账户2',
    '日期',
    '时间',
    '备注',
    '标签',
    '位置',
    '优惠',
    '手续费',
    '不计预算',
    '不计收支',
    '报销状态',
    '退款状态',
    '来源',
    '分期/周期计划ID',
  ];

  static List<CellValue?> _rowFor(TransactionRecord tx, AppState state) {
    final book = state.bookById(tx.bookId) ?? state.currentBook;
    final top = state.categoryById(tx.categoryId);
    final sub = state.categoryById(tx.subCategoryId);
    final dt = DateTime.fromMillisecondsSinceEpoch(tx.dateMs);
    var account1 = '';
    var account2 = '';
    if (tx.type == TxType.transfer) {
      account1 = state.accountById(tx.fromAccountId)?.name ?? '';
      account2 = state.accountById(tx.toAccountId)?.name ?? '';
    } else if (tx.paymentParts.isNotEmpty) {
      account1 = tx.paymentParts
          .map(
            (part) =>
                '${state.accountById(part.accountId)?.name ?? '未知账户'}:${formatAmountOnly(part.amountCents)}',
          )
          .join(' | ');
    } else {
      account1 = state.accountById(tx.accountId)?.name ?? '';
    }
    final refunded = state.refundedCentsFor(tx.id);
    final refundStatus = refunded <= 0
        ? '未退款'
        : (refunded >= state.txPaidCents(tx) ? '已全额退款' : '部分退款');
    final rate = tx.exchangeRate ?? state.rateOf(tx.currency, book.currency);
    final base = (state.txPaidCents(tx) * rate).round();
    final loc = tx.locationName == null
        ? ''
        : '${tx.locationName}#${tx.longitude ?? ''}#${tx.latitude ?? ''}';
    final cells = <CellValue?>[
      TextCellValue(tx.id),
      TextCellValue(tx.type.label),
      DoubleCellValue(tx.amountCents / 100.0),
      TextCellValue(tx.currency),
      DoubleCellValue(rate),
      DoubleCellValue(base / 100.0),
      TextCellValue(book.name),
      TextCellValue(top?.name ?? ''),
      TextCellValue(sub?.name ?? ''),
      TextCellValue(account1),
      TextCellValue(account2),
      TextCellValue(formatDate(dt)),
      TextCellValue(formatTime(dt)),
      TextCellValue(tx.note),
      TextCellValue(tx.tags.map((e) => '#$e').join()),
      TextCellValue(loc),
      DoubleCellValue(tx.discountCents / 100.0),
      DoubleCellValue(tx.feeCents / 100.0),
      TextCellValue(tx.noBudget ? '是' : '否'),
      TextCellValue(tx.noCount ? '是' : '否'),
      TextCellValue(tx.claimStatus.label),
      TextCellValue(refundStatus),
      TextCellValue(tx.source),
      TextCellValue(tx.installmentPlanId ?? tx.recurringPlanId ?? ''),
    ];
    return cells;
  }

  static Future<File> exportXlsx(
    AppState state, {
    List<TransactionRecord>? transactions,
    String? fileName,
  }) async {
    final txs = transactions ?? state.liveTransactions.toList();
    final sorted = [...txs]..sort((a, b) => a.dateMs.compareTo(b.dateMs));
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    final sheet = excel['账单'];
    if (defaultSheet != null && defaultSheet != '账单') {
      excel.delete(defaultSheet);
    }
    sheet.appendRow(_headers().map((e) => TextCellValue(e)).toList());
    for (final tx in sorted) {
      sheet.appendRow(_rowFor(tx, state));
    }
    final bytes = excel.encode();
    if (bytes == null) throw StateError('生成 XLSX 失败');
    final dir = await _exportDir();
    final name =
        fileName ?? 'icost_账单_${DateTime.now().millisecondsSinceEpoch}.xlsx';
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static String _csvEscape(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"' + value.replaceAll('"', '""') + '"';
    }
    return value;
  }

  static Future<File> exportCsv(
    AppState state, {
    List<TransactionRecord>? transactions,
    String? fileName,
  }) async {
    final txs = transactions ?? state.liveTransactions.toList();
    final sorted = [...txs]..sort((a, b) => a.dateMs.compareTo(b.dateMs));
    final buffer = StringBuffer();
    void addLine(List<String> cells) {
      buffer.writeln(cells.map(_csvEscape).join(','));
    }

    addLine(_headers());
    for (final tx in sorted) {
      final cells = _rowFor(tx, state).map((c) => _cellText(c)).toList();
      addLine(cells);
    }
    final dir = await _exportDir();
    final name =
        fileName ?? 'icost_账单_${DateTime.now().millisecondsSinceEpoch}.csv';
    final file = File(p.join(dir.path, name));
    // 加 BOM 便于 Excel 正确识别 UTF-8 中文
    await file.writeAsBytes([
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode(buffer.toString()),
    ], flush: true);
    return file;
  }

  static Future<File> writeTextFile(String content, String fileName) async {
    final dir = await _exportDir();
    final file = File(p.join(dir.path, fileName));
    await file.writeAsString(content, flush: true);
    return file;
  }
}

class TemplateParseResult {
  final List<Map<String, String>> rows;
  final List<String> errors;
  final List<String> headers;
  const TemplateParseResult({
    required this.rows,
    required this.errors,
    required this.headers,
  });
}

class TemplateImportResult {
  final int imported;
  final int skippedDuplicates;
  final List<String> errors;
  const TemplateImportResult({
    required this.imported,
    this.skippedDuplicates = 0,
    required this.errors,
  });
}

class TemplateImportService {
  static String _normalizeHeader(String s) => s
      .replaceAll('\uFEFF', '')
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .trim();

  static List<List<String>> _rowsFromCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    var field = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          row.add(field.toString());
          field = StringBuffer();
        } else if (ch == '\n') {
          row.add(field.toString());
          field = StringBuffer();
          rows.add(row);
          row = <String>[];
        } else if (ch == '\r') {
          // skip
        } else {
          field.write(ch);
        }
      }
    }
    row.add(field.toString());
    if (row.any((e) => e.trim().isNotEmpty)) rows.add(row);
    return rows;
  }

  static List<List<String>> _rowsFromXlsx(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) return const [];
    final firstKey = excel.tables.keys.first;
    final sheet = excel.tables[firstKey]!;
    final rows = <List<String>>[];
    for (final row in sheet.rows) {
      rows.add(row.map((d) => _cellText(d?.value)).toList());
    }
    return rows;
  }

  static Future<TemplateParseResult> parseFile(String path) async {
    final ext = p.extension(path).toLowerCase();
    List<List<String>> rawRows;
    if (ext == '.xlsx') {
      rawRows = _rowsFromXlsx(await File(path).readAsBytes());
    } else if (ext == '.csv') {
      final bytes = await File(path).readAsBytes();
      var text = utf8.decode(bytes, allowMalformed: true);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      rawRows = _rowsFromCsv(text);
    } else if (ext == '.xls') {
      return const TemplateParseResult(
        rows: [],
        errors: ['暂不支持旧版 .xls，请用 Excel/WPS 另存为 .xlsx 或 .csv 后重试'],
        headers: [],
      );
    } else {
      return const TemplateParseResult(
        rows: [],
        errors: ['不支持的文件格式，请选择 csv/xlsx'],
        headers: [],
      );
    }
    if (rawRows.isEmpty) {
      return const TemplateParseResult(rows: [], errors: ['文件为空'], headers: []);
    }
    final headers = rawRows.first.map(_normalizeHeader).toList();
    final required = ['日期', '类型', '金额'];
    final missing = required.where((h) => !headers.contains(h)).toList();
    if (missing.isNotEmpty) {
      return TemplateParseResult(
        rows: [],
        errors: [
          '表头缺少字段: ${missing.join('、')}（期望: 日期, 类型, 一级分类, 二级分类, 账户1, 账户2, 备注, 金额, 货币, 标签）',
        ],
        headers: headers,
      );
    }
    final rows = <Map<String, String>>[];
    final errors = <String>[];
    for (var i = 1; i < rawRows.length; i++) {
      final raw = rawRows[i];
      if (raw.every((e) => e.trim().isEmpty)) continue;
      final map = <String, String>{};
      for (var c = 0; c < headers.length; c++) {
        final key = headers[c];
        if (key.isEmpty) continue;
        map[key] = c < raw.length ? raw[c].trim() : '';
      }
      rows.add(map);
    }
    return TemplateParseResult(rows: rows, errors: errors, headers: headers);
  }

  static TemplateImportResult importRows(
    List<Map<String, String>> rows,
    AppState state, {
    bool skipDuplicates = true,
  }) {
    var imported = 0;
    var skippedDuplicates = 0;
    final errors = <String>[];
    final book = state.currentBook;
    final now = DateTime.now();
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final lineNo = i + 2;
      try {
        final dateStr = row['日期'] ?? '';
        final dt = parseFlexibleDate(dateStr, now: now);
        if (dt == null) throw ArgumentError('日期格式不正确: $dateStr');
        final typeStr = (row['类型'] ?? '').trim();
        final TxType type;
        if (typeStr == '支出') {
          type = TxType.expense;
        } else if (typeStr == '收入') {
          type = TxType.income;
        } else if (typeStr == '转账') {
          type = TxType.transfer;
        } else {
          throw ArgumentError('类型必须是 收入/支出/转账');
        }
        final amountCents = parseMoneyToCents(row['金额']);
        if (amountCents == null || amountCents <= 0) {
          throw ArgumentError('金额格式不正确');
        }
        final currencyRaw = (row['货币'] ?? '').trim().toUpperCase();
        final currency = currencyRaw.isEmpty ? book.currency : currencyRaw;
        if (!kSupportedCurrencies.contains(currency) &&
            currency != book.currency) {
          throw ArgumentError('不支持的货币: $currency');
        }
        final topName = (row['一级分类'] ?? '').trim();
        final subName = (row['二级分类'] ?? '').trim();
        String? topId;
        String? subId;
        if (type != TxType.transfer) {
          if (topName.isEmpty) throw ArgumentError('收支账单缺少一级分类');
          var cm = state.findCategoryByName(topName, type, bookId: book.id);
          Category? top = cm.top;
          if (top == null) {
            top = state.addCategory(name: topName, type: type, bookId: book.id);
          }
          topId = top.id;
          if (subName.isNotEmpty) {
            final existingSub = state
                .subCategoriesOf(top.id, includeArchived: true)
                .where((c) => c.name == subName)
                .toList();
            if (existingSub.isNotEmpty) {
              subId = existingSub.first.id;
            } else {
              final createdSub = state.addCategory(
                name: subName,
                type: type,
                parentId: top.id,
                bookId: book.id,
              );
              subId = createdSub.id;
            }
          }
        }
        String? findOrCreateAccount(String name) {
          final n = name.trim();
          if (n.isEmpty) return null;
          final found = state.findAccountByName(n, bookId: book.id);
          if (found != null) return found.id;
          final created = state.addAccount(
            name: n,
            type: AccountType.other,
            bookId: book.id,
            currency: book.currency,
          );
          return created.id;
        }

        String? account1Id;
        String? account2Id;
        if (type == TxType.transfer) {
          if ((row['账户1'] ?? '').trim().isEmpty ||
              (row['账户2'] ?? '').trim().isEmpty) {
            throw ArgumentError('转账账单需要账户1和账户2');
          }
          account1Id = findOrCreateAccount(row['账户1'] ?? '');
          account2Id = findOrCreateAccount(row['账户2'] ?? '');
          if (account1Id == account2Id) throw ArgumentError('转出与转入账户不能相同');
        } else {
          final a1 = (row['账户1'] ?? '').trim();
          if (a1.isNotEmpty) account1Id = findOrCreateAccount(a1);
        }
        final tags = <String>[];
        final tagStr = (row['标签'] ?? '').trim();
        if (tagStr.isNotEmpty) {
          for (final t in tagStr.split('#')) {
            final tt = t.trim();
            if (tt.isNotEmpty) tags.add(tt);
          }
        }
        final ts = state.nowMs();
        final tx = TransactionRecord(
          id: state.newId(),
          bookId: book.id,
          type: type,
          amountCents: amountCents,
          currency: currency,
          exchangeRate: state.rateOf(currency, book.currency),
          accountId: type == TxType.transfer ? null : account1Id,
          fromAccountId: type == TxType.transfer ? account1Id : null,
          toAccountId: type == TxType.transfer ? account2Id : null,
          categoryId: topId,
          subCategoryId: subId,
          note: (row['备注'] ?? '').trim(),
          tags: tags,
          dateMs: dt.millisecondsSinceEpoch,
          source: 'import',
          createdAt: ts,
          updatedAt: ts,
        );
        if (skipDuplicates && state.hasDuplicateTransaction(tx)) {
          skippedDuplicates++;
          continue;
        }
        state.addTransaction(tx);
        imported++;
      } catch (e) {
        final msg = e is ArgumentError
            ? (e.message?.toString() ?? '参数错误')
            : e.toString();
        errors.add('第$lineNo行: $msg');
      }
    }
    return TemplateImportResult(
      imported: imported,
      skippedDuplicates: skippedDuplicates,
      errors: errors,
    );
  }
}
