import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/date_utils.dart';
import '../../models/models.dart';
import '../../services/export_service.dart';
import '../../state/app_state.dart';

import 'package:provider/provider.dart';

class DataPage extends StatefulWidget {
  const DataPage({super.key});

  @override
  State<DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<DataPage> {
  bool _currentBookOnly = true;
  DateTimeRange? _range;
  bool _busy = false;

  List<TransactionRecord> _filtered(AppState app) {
    var list = app.liveTransactions.toList();
    if (_currentBookOnly) {
      list = list.where((t) => t.bookId == app.currentBookId).toList();
    }
    if (_range != null) {
      final s = startOfDay(_range!.start).millisecondsSinceEpoch;
      final e = endOfDay(_range!.end).millisecondsSinceEpoch;
      list = list.where((t) => t.dateMs >= s && t.dateMs <= e).toList();
    }
    return list;
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5),
      initialDateRange:
          _range ??
          DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: DateTime(now.year, now.month, now.day),
          ),
    );
    if (picked != null) setState(() => _range = picked);
  }

  Future<void> _export(bool xlsx) async {
    final app = context.read<AppState>();
    setState(() => _busy = true);
    try {
      final txs = _filtered(app);
      if (txs.isEmpty) {
        _snack('所选范围内没有账单记录');
        return;
      }
      final file = xlsx
          ? await ExportService.exportXlsx(app, transactions: txs)
          : await ExportService.exportCsv(app, transactions: txs);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'iCost 账单导出（${txs.length} 笔）',
        ),
      );
      _snack('已导出 ${txs.length} 笔账单：${file.path}');
    } catch (e) {
      _snack('导出失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importTemplate() async {
    final app = context.read<AppState>();
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['csv', 'xlsx', 'xls'],
      );
      if (picked == null) return;
      final path = picked.path;
      if (path == null) {
        _snack('无法读取所选文件');
        return;
      }
      final parsed = await TemplateImportService.parseFile(path);
      if (!mounted) return;
      if (parsed.rows.isEmpty) {
        _dialog(
          '导入模板解析结果',
          parsed.errors.isEmpty ? '文件中没有数据行' : parsed.errors.join('\n'),
        );
        return;
      }
      final preview = parsed.rows
          .take(5)
          .map((r) {
            return '${r['日期'] ?? ''} | ${r['类型'] ?? ''} | ${r['一级分类'] ?? ''} ${r['二级分类'] ?? ''} | ${r['账户1'] ?? ''} | ${r['金额'] ?? ''} ${r['货币'] ?? ''} | ${r['备注'] ?? ''}';
          })
          .join('\n');
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认导入模板账单'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '共 ${parsed.rows.length} 行，将导入当前账本「${app.currentBook.name}」。',
                ),
                const SizedBox(height: 4),
                Text(
                  '若某行与已有账单同一天、同类型、同金额、同账户、同备注，将自动跳过并提示重复导入。',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (parsed.errors.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '解析提示：${parsed.errors.join('；')}',
                    style: const TextStyle(color: Colors.red),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  '前 5 行预览：',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(preview, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('导入'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      final result = TemplateImportService.importRows(parsed.rows, app);
      final detail = StringBuffer('成功导入 ${result.imported} 笔账单。');
      if (result.skippedDuplicates > 0) {
        detail.write('\n跳过 ${result.skippedDuplicates} 条重复导入（已导入过）。');
      }
      if (result.errors.isNotEmpty) {
        detail.write(
          '\n\n失败 ${result.errors.length} 条：\n${result.errors.take(20).join('\n')}',
        );
      }
      _dialog('导入完成', detail.toString());
    } catch (e) {
      _snack('模板导入失败：$e');
    }
  }

  Future<void> _exportBackup() async {
    final app = context.read<AppState>();
    try {
      final ts = DateTime.now();
      final name =
          'icost_backup_${ts.year}${ts.month.toString().padLeft(2, '0')}${ts.day.toString().padLeft(2, '0')}_${ts.hour.toString().padLeft(2, '0')}${ts.minute.toString().padLeft(2, '0')}.json';
      final file = await ExportService.writeTextFile(
        app.exportJsonString(),
        name,
      );
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: 'iCost 全量数据备份'),
      );
      _snack('备份已生成：${file.path}');
    } catch (e) {
      _snack('备份失败：$e');
    }
  }

  Future<void> _importBackup() async {
    final app = context.read<AppState>();
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked == null) return;
      final path = picked.path;
      if (path == null) {
        _snack('无法读取所选文件');
        return;
      }
      final raw = await File(path).readAsString();
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('恢复 JSON 备份'),
          content: const Text('导入备份将会覆盖本地全部数据，此操作不可撤销。建议先导出当前备份。是否继续？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('覆盖并恢复'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      app.importFromJsonString(raw);
      _snack('备份恢复完成');
    } catch (e) {
      final msg = e is ArgumentError
          ? (e.message?.toString() ?? e.toString())
          : e.toString();
      _snack('恢复失败：$msg');
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _dialog(String title, String content) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(content)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('好的'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final count = _filtered(app).length;
    return Scaffold(
      appBar: AppBar(title: const Text('数据与导出')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '账单导出（Excel / CSV）',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '导出仅用于数据分析，不包含可直接恢复的关联信息；数据迁移请使用 JSON 备份。',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('仅当前账本'),
                    subtitle: Text(app.currentBook.name),
                    value: _currentBookOnly,
                    onChanged: (v) => setState(() => _currentBookOnly = v),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('时间范围'),
                    subtitle: Text(
                      _range == null
                          ? '全部时间'
                          : '${formatDate(_range!.start)} 至 ${formatDate(_range!.end)}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_range != null)
                          IconButton(
                            tooltip: '清除范围',
                            onPressed: () => setState(() => _range = null),
                            icon: const Icon(Icons.clear),
                          ),
                        TextButton(
                          onPressed: _pickRange,
                          child: const Text('选择'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '将导出 $count 笔账单',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : () => _export(true),
                          icon: const Icon(Icons.table_chart_outlined),
                          label: const Text('导出 XLSX'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _export(false),
                          icon: const Icon(Icons.text_snippet_outlined),
                          label: const Text('导出 CSV'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.upload_file_outlined),
                  title: const Text('模板导入账单'),
                  subtitle: const Text(
                    '字段：日期、类型、一级分类、二级分类、账户1、账户2、备注、金额、货币、标签',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _importTemplate,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('导出 JSON 备份'),
                  subtitle: const Text('含账本、账户、账单、预算、分期、周期、映射等全量数据'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _exportBackup,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.restore_outlined),
                  title: const Text('恢复 JSON 备份'),
                  subtitle: const Text('会覆盖本地全部数据'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _importBackup,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              leading: const Icon(Icons.link_outlined),
              title: const Text('URL Scheme 使用说明'),
              subtitle: const Text('iCost:// 快捷记账、快捷指令与自动化'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                const Text(
                  '支持动作：asset_main、chart_main、quick_record、expense、income、transfer；本复刻扩展：smart、screenshot。参数中的中文与 # 需 URL 编码。',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                _urlExample(
                  context,
                  '添加支出',
                  'iCost://expense?amount=3000&currency=CNY&account=微信钱包&category=餐饮&book=默认账本&date=2026.12.15&time=12:00&claim=1&remark=午饭&tag=%E5%8D%88%E9%A5%AD',
                ),
                _urlExample(
                  context,
                  '添加收入',
                  'iCost://income?amount=100&currency=CNY&account=支付宝&category=红包&remark=红包领取',
                ),
                _urlExample(
                  context,
                  '添加转账',
                  'iCost://transfer?amount=100&currency=CNY&from_account=支付宝&to_account=微信钱包&remark=转账&fee=0.1',
                ),
                _urlExample(context, '打开记账页', 'iCost://quick_record'),
                _urlExample(
                  context,
                  '打开资产/统计',
                  'iCost://asset_main\n  iCost://chart_main',
                ),
                _urlExample(
                  context,
                  '智能文本记账（快捷指令 OCR 后调用）',
                  'iCost://smart?text=%E5%8D%88%E9%A5%AD%2025%20%E6%94%AF%E4%BB%98%E5%AE%9D',
                ),
                const SizedBox(height: 8),
                Text(
                  'iOS 快捷指令示例：截屏 → 从图像中提取文本 → 打开 URL（将文本作为 text 参数）。Android 也可用系统分享面板把图片分享到本 App。',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _urlExample(BuildContext context, String title, String url) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                SelectableText(url, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
          IconButton(
            tooltip: '复制',
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
              }
            },
          ),
        ],
      ),
    );
  }
}
