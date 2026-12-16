import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import 'bill_list_parser.dart';
import 'ocr_service.dart';
import 'screenshot_parser.dart';

class _ImportRow {
  final ParsedBill bill;
  bool selected = true;
  late final TextEditingController amountCtrl;
  late final TextEditingController titleCtrl;
  DateTime? dateTime;
  String? sourcePath;

  _ImportRow(this.bill) {
    amountCtrl = TextEditingController(
      text: bill.amountCents == null ? '' : centsToEditable(bill.amountCents!),
    );
    titleCtrl = TextEditingController(text: bill.title ?? bill.merchant ?? '');
    dateTime = bill.dateTime;
  }

  void dispose() {
    amountCtrl.dispose();
    titleCtrl.dispose();
  }
}

/// 账单列表截图批量导入：多选图片 -> OCR -> BillListParser -> 勾选列表 -> 导入。
class ScreenshotImportPage extends StatefulWidget {
  const ScreenshotImportPage({super.key});

  @override
  State<ScreenshotImportPage> createState() => _ScreenshotImportPageState();
}

class _ScreenshotImportPageState extends State<ScreenshotImportPage> {
  final OcrService _ocr = OcrService();
  final ImagePicker _picker = ImagePicker();
  final List<_ImportRow> _rows = [];

  bool _processing = false;
  String _progress = '';
  String? _message;
  String? _bookId;
  String? _accountOverride;

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _ocr.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    if (_processing) return;
    List<XFile> files;
    try {
      files = await _picker.pickMultiImage();
    } catch (e) {
      if (mounted) _snack('选择图片失败：$e');
      return;
    }
    if (files.isEmpty || !mounted) return;
    setState(() {
      _processing = true;
      _progress = '正在识别 1/${files.length}...';
      _message = null;
    });

    final newRows = <_ImportRow>[];
    var failed = 0;
    for (var i = 0; i < files.length; i++) {
      if (!mounted) return;
      setState(() => _progress = '正在识别 ${i + 1}/${files.length}...');
      try {
        final result = await _ocr.recognizeImage(files[i].path);
        if (result.text.trim().isEmpty) {
          failed++;
          continue;
        }
        final bills = BillListParser.parseList(result);
        for (final b in bills) {
          final row = _ImportRow(b);
          row.sourcePath = files[i].path;
          newRows.add(row);
        }
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() {
      _processing = false;
      _progress = '';
      _rows.addAll(newRows);
      if (_rows.isEmpty) {
        _message = '未识别到账单记录，请换一张账单列表截图重试';
      } else if (failed > 0) {
        _message = '有 $failed 张图片未识别出内容';
      }
    });
    if (_rows.isEmpty) _snack('未识别到账单记录，请换一张账单列表截图重试');
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickDate(_ImportRow row) async {
    final now = row.dateTime ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      row.dateTime = DateTime(
        picked.year,
        picked.month,
        picked.day,
        now.hour,
        now.minute,
      );
    });
  }

  Future<void> _importSelected() async {
    final appState = context.read<AppState>();
    final selected = _rows.where((r) => r.selected).toList();
    if (selected.isEmpty) {
      _snack('请先勾选要导入的账单');
      return;
    }
    final bookId = _bookId ?? appState.currentBookId;
    final book = appState.bookById(bookId) ?? appState.currentBook;
    // 先整体校验，避免只导入一部分后把无效行静默丢弃。
    for (var i = 0; i < _rows.length; i++) {
      final row = _rows[i];
      if (!row.selected) continue;
      final amount = parseMoneyToCents(row.amountCtrl.text);
      if (amount == null || amount <= 0) {
        final msg = '第 ${i + 1} 条账单金额为空或无效，请修改后再导入';
        setState(() => _message = msg);
        _snack(msg);
        return;
      }
      if (row.bill.type == TxType.transfer) {
        const msg = '截图导入暂不支持转账账单，请取消勾选后手动记账';
        setState(() => _message = msg);
        _snack(msg);
        return;
      }
      final accId =
          _accountOverride ??
          appState
              .matchAccountForPayment(
                paymentText:
                    row.bill.accountHint ?? row.bill.paymentMethod ?? '',
                bookId: bookId,
              )
              ?.id;
      if (accId == null || appState.accountById(accId) == null) {
        const msg = '有账单未匹配到账户，请在上方选择「统一账户」后再导入';
        setState(() => _message = msg);
        _snack(msg);
        return;
      }
    }
    var count = 0;
    var duplicateCount = 0;
    for (final row in selected) {
      final amount = parseMoneyToCents(row.amountCtrl.text) ?? 0;
      final title = row.titleCtrl.text.trim();
      final dt = row.dateTime ?? DateTime.now();

      String? accId = _accountOverride;
      accId ??= appState
          .matchAccountForPayment(
            paymentText: row.bill.accountHint ?? row.bill.paymentMethod ?? '',
            bookId: bookId,
          )
          ?.id;

      Category? top;
      Category? sub;
      if (row.bill.type != TxType.transfer) {
        final m = appState.resolveCategoryMatch(
          text: title.isNotEmpty ? title : (row.bill.merchant ?? ''),
          type: row.bill.type,
          bookId: bookId,
        );
        top = m.top;
        sub = m.sub;
      }

      final ts = appState.nowMs();
      final candidate = TransactionRecord(
        id: appState.newId(),
        bookId: bookId,
        type: row.bill.type,
        amountCents: amount,
        currency: book.currency,
        exchangeRate: 1.0,
        discountCents: row.bill.discountCents ?? 0,
        categoryId: top?.id,
        subCategoryId: sub?.id,
        accountId: row.bill.type == TxType.transfer ? null : accId,
        note: title,
        merchant: row.bill.merchant ?? (title.isEmpty ? null : title),
        dateMs: dt.millisecondsSinceEpoch,
        timezoneOffsetMinutes: dt.timeZoneOffset.inMinutes,
        source: 'screenshot_import',
        createdAt: ts,
        updatedAt: ts,
      );
      if (appState.hasDuplicateTransaction(candidate)) {
        duplicateCount++;
        continue;
      }
      appState.addTransaction(candidate);
      count++;
    }
    if (count == 0) {
      if (duplicateCount > 0) {
        setState(() => _message = '所选 $duplicateCount 条账单已导入过，未重复导入');
        _snack('所选 $duplicateCount 条账单已导入过，未重复导入');
      } else {
        _snack('没有可导入的账单');
      }
      return;
    }
    if (duplicateCount > 0) {
      _snack('已导入 $count 条，跳过 $duplicateCount 条重复账单');
    } else {
      _snack('已导入 $count 条账单');
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final bookId = _bookId ?? appState.currentBookId;
    final books = appState.activeBooks;
    final accounts = appState.accountsSelectable(bookId: bookId);
    final selectedCount = _rows.where((r) => r.selected).length;
    final allSelected = _rows.isNotEmpty && selectedCount == _rows.length;

    return Scaffold(
      appBar: AppBar(title: const Text('截图导入')),
      body: _processing
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(_progress),
                ],
              ),
            )
          : _rows.isEmpty
          ? _buildEmpty()
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _message!,
                      style: const TextStyle(color: Colors.orange),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<String>(
                        value: bookId,
                        isExpanded: true,
                        items: books
                            .map(
                              (b) => DropdownMenuItem(
                                value: b.id,
                                child: Text('账本：${b.name}'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() {
                          _bookId = v;
                          _accountOverride = null;
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButton<String>(
                        value: _accountOverride,
                        isExpanded: true,
                        hint: const Text('统一账户（可选）'),
                        items: accounts
                            .map(
                              (a) => DropdownMenuItem(
                                value: a.id,
                                child: Text(a.name),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _accountOverride = v),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Checkbox(
                      value: allSelected,
                      onChanged: (v) => setState(() {
                        for (final r in _rows) {
                          r.selected = v ?? false;
                        }
                      }),
                    ),
                    const Text('全选'),
                    const Spacer(),
                    Text('已选 $selectedCount / ${_rows.length}'),
                  ],
                ),
                for (var i = 0; i < _rows.length; i++) _buildRow(i, _rows[i]),
                const SizedBox(height: 72),
              ],
            ),
      bottomNavigationBar: _rows.isEmpty || _processing
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: selectedCount == 0 ? null : _importSelected,
                    child: Text('导入 $selectedCount 条账单'),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.receipt_long_outlined,
              size: 64,
              color: Colors.grey,
            ),
            const SizedBox(height: 12),
            const Text(
              '还没有选择图片',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              '选择支付宝 / 微信 / 云闪付的账单列表截图，可一次解析多条账单',
              textAlign: TextAlign.center,
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: const TextStyle(color: Colors.orange)),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _pickImages,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('选择账单列表截图'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(int index, _ImportRow row) {
    final d = row.dateTime;
    final dateText = d == null
        ? '未识别日期（默认当前）'
        : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: row.selected,
              onChanged: (v) => setState(() => row.selected = v ?? false),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '第 ${index + 1} 条 · ${row.bill.type.label}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: row.titleCtrl,
                          decoration: const InputDecoration(labelText: '标题'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: row.amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(labelText: '金额'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: () => _pickDate(row),
                    icon: const Icon(Icons.event, size: 16),
                    label: Text(dateText),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
