import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import 'ai_bill_parser.dart';
import 'ocr_service.dart';
import 'screenshot_parser.dart';
import 'smart_prefill.dart';

/// 单笔截图识别记账页：OCR -> 本地解析（可选 AI）-> 可编辑表单 -> 保存。
class ScreenshotRecognizePage extends StatefulWidget {
  final String imagePath;
  final bool fromShare;

  const ScreenshotRecognizePage({
    super.key,
    required this.imagePath,
    this.fromShare = false,
  });

  @override
  State<ScreenshotRecognizePage> createState() =>
      _ScreenshotRecognizePageState();
}

class _ScreenshotRecognizePageState extends State<ScreenshotRecognizePage> {
  late final OcrService _ocr = OcrService();

  bool _loading = true;
  bool _aiLoading = false;
  String? _error;
  String? _aiError;
  String? _statusText = '正在识别，请稍候...';

  OcrResult? _ocrResult;
  ParsedBill? _bill;

  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _discountCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _merchantCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _tagsCtrl = TextEditingController();

  TxType _type = TxType.expense;
  String? _categoryId;
  String? _subCategoryId;
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  DateTime _date = DateTime.now();
  bool _claimPending = false;
  bool _saveImage = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _start();
    });
  }

  @override
  void dispose() {
    _ocr.dispose();
    _amountCtrl.dispose();
    _discountCtrl.dispose();
    _titleCtrl.dispose();
    _merchantCtrl.dispose();
    _noteCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  Future<ui.Size?> _imageSize(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final size = ui.Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.image.dispose();
      codec.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }

  Future<void> _start() async {
    if (!mounted) return;
    final appState = context.read<AppState>();
    setState(() {
      _loading = true;
      _error = null;
      _aiError = null;
      _statusText = '正在识别，请稍候...';
    });

    final size = await _imageSize(widget.imagePath);
    if (!mounted) return;
    if (size != null && size.width > 0 && size.height / size.width > 6) {
      setState(() {
        _loading = false;
        _error = '检测到截图过长，请使用正常屏幕尺寸截图后重新选择';
      });
      return;
    }

    try {
      final result = await _ocr.recognizeImage(widget.imagePath);
      if (!mounted) return;
      _ocrResult = result;
      if (result.text.trim().isEmpty) {
        setState(() {
          _loading = false;
          _error = '未识别到文字，请重新选择截图';
        });
        return;
      }
      final bill = ScreenshotParser.parse(
        ocrText: result.text,
        lines: result.lines,
      );
      _applyBill(bill, appState);
      setState(() {
        _loading = false;
        _bill = bill;
        _statusText = '识别完成';
      });
      if (!bill.hasAmount && appState.canUseAiNow) {
        await _runAi();
      }
    } on OcrException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '识别失败：$e';
      });
    }
  }

  void _applyBill(ParsedBill bill, AppState appState) {
    _bill = bill;
    var t = bill.type;
    if (appState.settings.onlyExpenseIncome && t == TxType.transfer) {
      t = bill.isRefund ? TxType.income : TxType.expense;
    }
    _type = t;
    final discount = bill.discountCents ?? 0;
    _amountCtrl.text = bill.amountCents == null
        ? ''
        : centsToEditable(bill.amountCents! + (discount > 0 ? discount : 0));
    _discountCtrl.text = discount > 0 ? centsToEditable(discount) : '';
    _titleCtrl.text = bill.title ?? '';
    _merchantCtrl.text = bill.merchant ?? '';
    _noteCtrl.text = bill.note ?? '';
    _tagsCtrl.text = '';

    final effBill = bill.copyWith(type: _type);
    final match = SmartPrefill.matchCategory(appState, effBill);
    _categoryId = match.top?.id;
    _subCategoryId = match.sub?.id;
    _accountId = SmartPrefill.matchAccount(appState, bill)?.id;
    _fromAccountId = null;
    _toAccountId = null;
    _date = bill.dateTime ?? DateTime.now();
    _claimPending = false;
    _saveImage = appState.settings.saveScreenshotToBill;
  }

  Future<void> _runAi() async {
    if (_aiLoading || _loading) return;
    final appState = context.read<AppState>();
    if (!appState.canUseAiNow) {
      final msg = appState.aiRemainingToday <= 0
          ? '今日 AI 识别次数已用完，明天可继续使用'
          : '未开启 AI 识别或未配置 API Key，请到智能记账设置中配置';
      _snack(msg);
      return;
    }
    final text = _ocrResult?.text ?? '';
    if (text.trim().isEmpty) {
      _snack('OCR 文字为空，无法进行 AI 识别');
      return;
    }
    if (!appState.consumeAiQuota()) {
      _snack('今日 AI 识别次数已用完，明天可继续使用');
      return;
    }
    setState(() {
      _aiLoading = true;
      _aiError = null;
    });
    try {
      final parser = AiBillParser(
        baseUrl: appState.settings.aiBaseUrl,
        apiKey: appState.aiApiKey,
        model: appState.settings.aiModel,
      );
      final bill = await parser.parse(text);
      if (!mounted) return;
      setState(() {
        _applyBill(bill, appState);
        _aiLoading = false;
      });
    } on AiBillParserException catch (e) {
      if (!mounted) return;
      setState(() {
        _aiLoading = false;
        _aiError = e.message;
      });
      _snack(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiLoading = false;
        _aiError = 'AI 识别失败：$e';
      });
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickDateTime() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (!mounted) return;
    setState(() {
      _date = DateTime(
        d.year,
        d.month,
        d.day,
        t?.hour ?? _date.hour,
        t?.minute ?? _date.minute,
      );
    });
  }

  Future<String?> _persistScreenshot() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'bill_images'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = p.extension(widget.imagePath);
    final name =
        'smart_${DateTime.now().millisecondsSinceEpoch}${ext.isEmpty ? '.jpg' : ext}';
    final dest = p.join(dir.path, name);
    final copied = await File(widget.imagePath).copy(dest);
    return copied.path;
  }

  Future<void> _save() async {
    if (_saving) return;
    final appState = context.read<AppState>();
    final amount = parseMoneyToCents(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      _snack('请输入正确的金额');
      return;
    }
    final discountText = _type == TxType.expense
        ? _discountCtrl.text.trim()
        : '';
    final discount = discountText.isEmpty ? 0 : parseMoneyToCents(discountText);
    if (discount == null || discount < 0) {
      _snack('请输入正确的优惠金额');
      return;
    }
    if (_type == TxType.expense && discount > amount) {
      _snack('优惠金额不能大于金额');
      return;
    }
    if (_type != TxType.transfer && _categoryId == null) {
      _snack('请选择分类');
      return;
    }
    if (_type != TxType.transfer && _accountId == null) {
      _snack('请选择账户');
      return;
    }
    if (_type == TxType.transfer) {
      if (_fromAccountId == null || _toAccountId == null) {
        _snack('请选择转出和转入账户');
        return;
      }
      if (_fromAccountId == _toAccountId) {
        _snack('转出和转入账户不能相同');
        return;
      }
    }

    setState(() => _saving = true);
    List<String> imagePaths = <String>[];
    if (_saveImage) {
      try {
        final saved = await _persistScreenshot();
        if (saved != null) imagePaths = [saved];
      } catch (e) {
        if (mounted) setState(() => _saving = false);
        _snack('保存截图失败：$e');
        return;
      }
    }
    if (!mounted) return;

    final now = appState.nowMs();
    final tx = TransactionRecord(
      id: appState.newId(),
      bookId: appState.currentBookId,
      type: _type,
      amountCents: amount,
      currency: appState.currentBook.currency,
      exchangeRate: 1.0,
      discountCents: discount,
      categoryId: _type == TxType.transfer ? null : _categoryId,
      subCategoryId: _type == TxType.transfer ? null : _subCategoryId,
      accountId: _type == TxType.transfer ? null : _accountId,
      fromAccountId: _type == TxType.transfer ? _fromAccountId : null,
      toAccountId: _type == TxType.transfer ? _toAccountId : null,
      note: _noteCtrl.text.trim(),
      merchant: _merchantCtrl.text.trim().isEmpty
          ? null
          : _merchantCtrl.text.trim(),
      tags: SmartPrefill.splitTags(_tagsCtrl.text),
      dateMs: _date.millisecondsSinceEpoch,
      timezoneOffsetMinutes: _date.timeZoneOffset.inMinutes,
      imagePaths: imagePaths.take(3).toList(),
      claimStatus: _claimPending && _type == TxType.expense
          ? ClaimStatus.pending
          : ClaimStatus.none,
      source: 'smart_screenshot',
      createdAt: now,
      updatedAt: now,
    );
    final duplicates = appState.findDuplicateTransactions(tx);
    if (duplicates.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('可能重复导入'),
          content: Text('已存在 ${duplicates.length} 条同日、同金额、同账户的账单。仍要继续保存吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('返回修改'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('仍要保存'),
            ),
          ],
        ),
      );
      if (proceed != true) {
        // 用户取消保存：清理刚才为本次保存复制的截图，避免遗留孤儿文件
        for (final path in imagePaths) {
          try {
            await File(path).delete();
          } catch (_) {}
        }
        if (mounted) setState(() => _saving = false);
        return;
      }
    }
    appState.addTransaction(tx);
    final sourceText = _titleCtrl.text.trim().isNotEmpty
        ? _titleCtrl.text.trim()
        : _merchantCtrl.text.trim();
    appState.learnSmartMapping(
      sourceText: sourceText.isEmpty ? null : sourceText,
      categoryId: _categoryId,
      accountText: _bill?.paymentMethod ?? _bill?.accountHint,
      accountId: _accountId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已保存')));
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final tops = appState.topCategories(_type);
    final subs = _categoryId == null
        ? <Category>[]
        : appState.subCategoriesOf(_categoryId);
    final accounts = appState.accountsSelectable();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.fromShare ? '分享图片识别记账' : '截图识别记账'),
        actions: [
          if (_bill != null && !_loading)
            TextButton.icon(
              onPressed: _aiLoading ? null : _runAi,
              icon: _aiLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome),
              label: Text(_aiLoading ? 'AI 识别中' : 'AI 识别'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildImagePreview(),
          const SizedBox(height: 12),
          if (_loading) _buildLoading(),
          if (_error != null && !_loading) _buildError(),
          if (_bill != null && !_loading)
            ..._buildForm(appState, tops, subs, accounts),
        ],
      ),
    );
  }

  Widget _buildImagePreview() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 200,
        color: Colors.black12,
        child: Image.file(
          File(widget.imagePath),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) =>
              const Center(child: Icon(Icons.broken_image_outlined, size: 48)),
        ),
      ),
    );
  }

  Widget _buildLoading() {
    return Column(
      children: [
        const SizedBox(height: 12),
        const CircularProgressIndicator(),
        const SizedBox(height: 8),
        Text(_statusText ?? '正在识别，请稍候...'),
      ],
    );
  }

  Widget _buildError() {
    return Card(
      color: const Color(0xFFFFF3E0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            const SizedBox(height: 8),
            FilledButton.tonal(onPressed: _start, child: const Text('重新识别')),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 76, child: Text(label)),
          Expanded(child: child),
        ],
      ),
    );
  }

  List<Widget> _buildForm(
    AppState appState,
    List<Category> tops,
    List<Category> subs,
    List<Account> accounts,
  ) {
    final b = _bill!;
    final paid =
        (parseMoneyToCents(_amountCtrl.text) ?? 0) -
        (parseMoneyToCents(_discountCtrl.text) ?? 0);
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '识别成功 · 来源 ${b.sourceApp ?? 'generic'} · 置信度 ${(b.confidence * 100).round()}%',
                    ),
                  ),
                ],
              ),
              if (b.reason != null && !b.hasAmount)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    b.reason!,
                    style: const TextStyle(color: Colors.orange),
                  ),
                ),
              if (b.abandonReason != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    b.abandonReason!,
                    style: const TextStyle(color: Colors.orange),
                  ),
                ),
              if (_aiError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _aiError!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      _row(
        '类型',
        Wrap(
          spacing: 8,
          children: [
            for (final t in [TxType.expense, TxType.income, TxType.transfer])
              if (!(appState.settings.onlyExpenseIncome &&
                  t == TxType.transfer))
                ChoiceChip(
                  label: Text(t.label),
                  selected: _type == t,
                  onSelected: (_) => setState(() {
                    _type = t;
                    _categoryId = null;
                    _subCategoryId = null;
                  }),
                ),
          ],
        ),
      ),
      _row(
        '金额',
        TextField(
          controller: _amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '0.00', suffixText: '元'),
          onChanged: (_) => setState(() {}),
        ),
      ),
      if (_type == TxType.expense)
        _row(
          '优惠',
          TextField(
            controller: _discountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: '0',
              suffixText: '元',
              helperText: paid >= 0
                  ? '实付 ${(paid / 100).toStringAsFixed(2)} 元'
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
      if (_type != TxType.transfer) ...[
        _row(
          '分类',
          DropdownButton<String>(
            value: _categoryId,
            isExpanded: true,
            hint: const Text('选择一级分类'),
            items: tops
                .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                .toList(),
            onChanged: (v) => setState(() {
              _categoryId = v;
              _subCategoryId = null;
            }),
          ),
        ),
        if (subs.isNotEmpty)
          _row(
            '二级分类',
            DropdownButton<String>(
              value: _subCategoryId,
              isExpanded: true,
              hint: const Text('可选二级分类'),
              items: subs
                  .map(
                    (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _subCategoryId = v),
            ),
          ),
        _row(
          '账户',
          DropdownButton<String>(
            value: _accountId,
            isExpanded: true,
            hint: const Text('选择账户'),
            items: accounts
                .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name)))
                .toList(),
            onChanged: (v) => setState(() => _accountId = v),
          ),
        ),
      ] else ...[
        _row(
          '转出账户',
          DropdownButton<String>(
            value: _fromAccountId,
            isExpanded: true,
            hint: const Text('选择转出账户'),
            items: accounts
                .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name)))
                .toList(),
            onChanged: (v) => setState(() => _fromAccountId = v),
          ),
        ),
        _row(
          '转入账户',
          DropdownButton<String>(
            value: _toAccountId,
            isExpanded: true,
            hint: const Text('选择转入账户'),
            items: accounts
                .map((a) => DropdownMenuItem(value: a.id, child: Text(a.name)))
                .toList(),
            onChanged: (v) => setState(() => _toAccountId = v),
          ),
        ),
      ],
      _row(
        '日期时间',
        InkWell(
          onTap: _pickDateTime,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')} ${_date.hour.toString().padLeft(2, '0')}:${_date.minute.toString().padLeft(2, '0')}',
            ),
          ),
        ),
      ),
      _row(
        '标题',
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(hintText: '商品/标题'),
        ),
      ),
      _row('商户', TextField(controller: _merchantCtrl)),
      _row('备注', TextField(controller: _noteCtrl)),
      _row(
        '标签',
        TextField(
          controller: _tagsCtrl,
          decoration: const InputDecoration(hintText: '逗号分隔'),
        ),
      ),
      SwitchListTile(
        value: _claimPending,
        onChanged: _type == TxType.expense
            ? (v) => setState(() => _claimPending = v)
            : null,
        title: const Text('待报销'),
        contentPadding: EdgeInsets.zero,
      ),
      SwitchListTile(
        value: _saveImage,
        onChanged: (v) => setState(() => _saveImage = v),
        title: const Text('保存截图到账单'),
        subtitle: const Text('开启后，将识别用的截图保存到账单中（最多 3 张）'),
        contentPadding: EdgeInsets.zero,
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存账单'),
        ),
      ),
      const SizedBox(height: 24),
    ];
  }
}
