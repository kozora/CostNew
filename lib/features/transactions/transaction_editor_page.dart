import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/icon_map.dart';
import '../../core/money.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../widgets/pickers.dart';
import 'transaction_editor_logic.dart';

/// 账单编辑页。
///
/// - initial == null：新建空白账单
/// - initial.id.isNotEmpty：编辑已有账单（appState.updateTransaction）
/// - initial.id.isEmpty：新建预填（用 initial 字段填充，保存时生成新 id 并 addTransaction）
class TransactionEditorPage extends StatefulWidget {
  final TransactionRecord? initial;

  const TransactionEditorPage({super.key, this.initial});

  @override
  State<TransactionEditorPage> createState() => _TransactionEditorPageState();
}

class _PartRow {
  String? accountId;
  final TextEditingController amountCtrl;

  _PartRow({this.accountId, String amount = ''})
    : amountCtrl = TextEditingController(text: amount);

  void dispose() => amountCtrl.dispose();
}

class _TransactionEditorPageState extends State<TransactionEditorPage> {
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _discountCtrl = TextEditingController();
  final TextEditingController _feeCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _merchantCtrl = TextEditingController();
  final TextEditingController _tagCtrl = TextEditingController();
  final TextEditingController _locationNameCtrl = TextEditingController();

  late TxType _type;
  late String _currency;
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  String? _categoryId;
  String? _subCategoryId;
  DateTime _dateTime = DateTime.now();
  List<String> _tags = [];
  List<String> _imagePaths = [];
  double? _latitude;
  double? _longitude;
  bool _noBudget = false;
  bool _noCount = false;
  ClaimStatus _claimStatus = ClaimStatus.none;
  bool _combined = false;
  bool _submitted = false;
  final List<_PartRow> _partRows = [];

  bool get _isExisting =>
      widget.initial != null && widget.initial!.id.isNotEmpty;

  /// 只有支出才支持组合支付；切换类型后不能沿用残留的 `_combined`。
  bool get _isCombinedExpense => editorCombinedActive(_type, _combined);

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    final init = widget.initial;
    _type = init?.type ?? TxType.expense;
    _currency = (init != null && init.currency.isNotEmpty)
        ? init.currency
        : app.currentBook.currency;
    if (init != null) {
      if (init.amountCents > 0) {
        _amountCtrl.text = centsToEditable(init.amountCents);
      }
      if (init.discountCents > 0) {
        _discountCtrl.text = centsToEditable(init.discountCents);
      }
      if (init.feeCents > 0) _feeCtrl.text = centsToEditable(init.feeCents);
      _noteCtrl.text = init.note;
      _merchantCtrl.text = init.merchant ?? '';
      _locationNameCtrl.text = init.locationName ?? '';
      _tags = List<String>.from(init.tags);
      _imagePaths = List<String>.from(init.imagePaths);
      _latitude = init.latitude;
      _longitude = init.longitude;
      _noBudget = init.noBudget;
      _noCount = init.noCount;
      _claimStatus = init.claimStatus;
      _dateTime = DateTime.fromMillisecondsSinceEpoch(init.dateMs);
      _accountId = init.accountId;
      _fromAccountId = init.fromAccountId;
      _toAccountId = init.toAccountId;
      _categoryId = init.categoryId;
      _subCategoryId = init.subCategoryId;
      if (init.paymentParts.isNotEmpty) {
        _combined = true;
        for (final p in init.paymentParts) {
          _partRows.add(
            _PartRow(
              accountId: p.accountId,
              amount: centsToEditable(p.amountCents),
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _discountCtrl.dispose();
    _feeCtrl.dispose();
    _noteCtrl.dispose();
    _merchantCtrl.dispose();
    _tagCtrl.dispose();
    _locationNameCtrl.dispose();
    for (final r in _partRows) {
      r.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 小工具
  // ---------------------------------------------------------------------------

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _errText(Object e, String fallback) {
    if (e is ArgumentError) {
      final msg = e.message?.toString() ?? '';
      if (msg.isNotEmpty) return msg;
    }
    return '$fallback：$e';
  }

  void _flushTagInput() {
    if (_tagCtrl.text.trim().isNotEmpty) {
      _tags = mergeTags(_tags, _tagCtrl.text);
      _tagCtrl.clear();
    }
  }

  Future<DateTime?> _pickDateTimeDialog(
    BuildContext context,
    DateTime initial,
  ) async {
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null) return null;
    if (!context.mounted) return null;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  // ---------------------------------------------------------------------------
  // 选择器回调
  // ---------------------------------------------------------------------------

  Future<void> _pickCurrency() async {
    final result = await pickCurrencySheet(context, _currency);
    if (!mounted || result == null) return;
    setState(() => _currency = result);
  }

  Future<void> _pickCategory() async {
    final result = await pickCategorySheet(
      context,
      _type,
      selectedTopId: _categoryId,
      selectedSubId: _subCategoryId,
    );
    if (!mounted || result == null) return;
    setState(() {
      _categoryId = result.top?.id;
      _subCategoryId = result.sub?.id;
    });
  }

  Future<void> _pickAccount() async {
    final result = await pickAccountSheet(
      context,
      selectedId: _accountId,
      allowNone: true,
    );
    if (!mounted || result == null) return;
    setState(() => _accountId = result.id);
  }

  Future<void> _pickFromAccount() async {
    final result = await pickAccountSheet(context, selectedId: _fromAccountId);
    if (!mounted || result == null) return;
    setState(() => _fromAccountId = result.id);
  }

  Future<void> _pickToAccount() async {
    final result = await pickAccountSheet(context, selectedId: _toAccountId);
    if (!mounted || result == null) return;
    setState(() => _toAccountId = result.id);
  }

  Future<void> _pickPartAccount(int index) async {
    final result = await pickAccountSheet(
      context,
      selectedId: _partRows[index].accountId,
    );
    if (!mounted || result == null) return;
    setState(() => _partRows[index].accountId = result.id);
  }

  void _addPartRow() {
    setState(() => _partRows.add(_PartRow()));
  }

  void _removePartRow(int index) {
    setState(() {
      final row = _partRows.removeAt(index);
      row.dispose();
    });
  }

  void _toggleCombined(bool value) {
    setState(() {
      _combined = value;
      if (value) {
        if (_partRows.isEmpty) {
          final amount = parseMoneyToCents(_amountCtrl.text) ?? 0;
          final discount = parseMoneyToCents(_discountCtrl.text) ?? 0;
          final paid = editorPaidCents(amount, discount);
          _partRows.add(
            _PartRow(
              accountId: _accountId,
              amount: paid > 0 ? centsToEditable(paid) : '',
            ),
          );
        }
      } else {
        if (_accountId == null) {
          for (final row in _partRows) {
            if (row.accountId != null) {
              _accountId = row.accountId;
              break;
            }
          }
        }
      }
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateTime,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateTime = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _dateTime.hour,
        _dateTime.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dateTime),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateTime = DateTime(
        _dateTime.year,
        _dateTime.month,
        _dateTime.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  void _addTagsFromInput(String raw) {
    setState(() {
      _tags = mergeTags(_tags, raw);
      _tagCtrl.clear();
    });
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_imagePaths.length >= 3) {
      _snack('最多添加 3 张图片');
      return;
    }
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(source: source, imageQuality: 85);
      if (file == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final billsDir = Directory('${dir.path}/bill_images');
      if (!await billsDir.exists()) {
        await billsDir.create(recursive: true);
      }
      final dest =
          '${billsDir.path}/${DateTime.now().millisecondsSinceEpoch}_${file.name}';
      await File(file.path).copy(dest);
      if (!mounted) return;
      setState(() => _imagePaths.add(dest));
    } catch (e) {
      _snack('选择图片失败：$e');
    }
  }

  Future<void> _getLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _snack('定位服务未开启');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _snack('定位权限被拒绝');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() {
        _latitude = pos.latitude;
        _longitude = pos.longitude;
        if (_locationNameCtrl.text.trim().isEmpty) {
          _locationNameCtrl.text =
              '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}';
        }
      });
    } catch (e) {
      _snack('定位失败：$e');
    }
  }

  void _clearLocation() {
    setState(() {
      _latitude = null;
      _longitude = null;
      _locationNameCtrl.clear();
    });
  }

  // ---------------------------------------------------------------------------
  // 保存 / 删除 / 模板
  // ---------------------------------------------------------------------------

  void _save() {
    if (_submitted) return;
    final app = context.read<AppState>();
    final init = widget.initial;
    if (_isExisting &&
        (app.refundsFor(init!.id).isNotEmpty ||
            app.reimbursementsFor(init.id).isNotEmpty)) {
      _snack('退款或报销已入账，取消退款/报销后可修改');
      return;
    }
    _flushTagInput();
    final amountCents = parseMoneyToCents(_amountCtrl.text);
    final discount = _type == TxType.expense
        ? (parseMoneyToCents(_discountCtrl.text) ?? 0)
        : 0;
    final fee = _type == TxType.transfer
        ? (parseMoneyToCents(_feeCtrl.text) ?? 0)
        : 0;
    final err = validateEditorFields(
      type: _type,
      amountCents: amountCents,
      hasCategory: _categoryId != null,
      accountId: _accountId,
      fromAccountId: _fromAccountId,
      toAccountId: _toAccountId,
      combined: _isCombinedExpense,
      partAmounts: _partRows
          .map((r) => parseMoneyToCents(r.amountCtrl.text) ?? 0)
          .toList(),
      partAccountIds: _partRows.map((r) => r.accountId).toList(),
      discountCents: discount,
      feeCents: fee,
      hasDateTime: true,
      currency: _currency,
    );
    if (err != null) {
      _snack(err);
      return;
    }
    _submitted = true;
    final rec = _buildRecord(app);
    if (_isExisting) {
      app.updateTransaction(rec);
    } else {
      app.addTransaction(rec);
    }
    Navigator.of(context).pop(true);
  }

  TransactionRecord _buildRecord(AppState app) {
    final init = widget.initial;
    final json = init == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(init.toJson());
    final book = app.bookById(init?.bookId) ?? app.currentBook;
    final now = app.nowMs();
    final amountCents = parseMoneyToCents(_amountCtrl.text) ?? 0;
    final discount = _type == TxType.expense
        ? (parseMoneyToCents(_discountCtrl.text) ?? 0)
        : 0;
    final fee = _type == TxType.transfer
        ? (parseMoneyToCents(_feeCtrl.text) ?? 0)
        : 0;
    final sameCurrencyAsInitial =
        init != null && init.currency.toUpperCase() == _currency.toUpperCase();
    final rate = _currency.toUpperCase() == book.currency.toUpperCase()
        ? 1.0
        : (sameCurrencyAsInitial &&
                  init.exchangeRate != null &&
                  init.exchangeRate! > 0
              ? init.exchangeRate!
              : app.exchangeRateFor(_currency, book.currency));
    final locText = _locationNameCtrl.text.trim();
    final hasCoords = _latitude != null && _longitude != null;

    json['id'] = _isExisting ? init!.id : app.newId();
    json['bookId'] = (init != null && init.bookId.isNotEmpty)
        ? init.bookId
        : app.currentBookId;
    json['type'] = _type.name;
    json['amountCents'] = amountCents;
    json['currency'] = _currency;
    json['exchangeRate'] = rate;
    json['accountId'] = editorPrimaryAccountId(
      type: _type,
      combined: _combined,
      accountId: _accountId,
    );
    json['fromAccountId'] = _type == TxType.transfer ? _fromAccountId : null;
    json['toAccountId'] = _type == TxType.transfer ? _toAccountId : null;
    if (_type != TxType.transfer) json['transferAmountCents'] = null;
    json['categoryId'] = _type == TxType.transfer ? null : _categoryId;
    json['subCategoryId'] = _type == TxType.transfer ? null : _subCategoryId;
    json['note'] = _noteCtrl.text.trim();
    json['merchant'] = _merchantCtrl.text.trim().isEmpty
        ? null
        : _merchantCtrl.text.trim();
    json['tags'] = List<String>.from(_tags);
    json['dateMs'] = _dateTime.millisecondsSinceEpoch;
    json['timezoneOffsetMinutes'] = _dateTime.timeZoneOffset.inMinutes;
    json['locationName'] = locText.isEmpty
        ? (hasCoords ? '已定位位置' : null)
        : locText;
    json['latitude'] = _latitude;
    json['longitude'] = _longitude;
    json['imagePaths'] = List<String>.from(_imagePaths);
    json['paymentParts'] = _isCombinedExpense
        ? _partRows
              .map(
                (r) => {
                  'accountId': r.accountId,
                  'amountCents': parseMoneyToCents(r.amountCtrl.text) ?? 0,
                },
              )
              .toList()
        : <Map<String, dynamic>>[];
    json['discountCents'] = discount;
    json['feeCents'] = fee;
    json['noBudget'] = _noBudget;
    json['noCount'] = _noCount;
    json['claimStatus'] =
        (_type == TxType.expense ? _claimStatus : ClaimStatus.none).name;
    json['source'] = (init != null && init.source.isNotEmpty)
        ? init.source
        : 'manual';
    json['createdAt'] = _isExisting ? init!.createdAt : now;
    json['updatedAt'] = now;

    return TransactionRecord.fromJson(json);
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除账单'),
        content: const Text('确定删除这笔账单吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final app = context.read<AppState>();
    app.deleteTransaction(widget.initial!.id);
    Navigator.of(context).pop(true);
  }

  Future<void> _saveAsTemplate() async {
    if (_isCombinedExpense) {
      _snack('组合支付账单不能直接存为模板，请先关闭组合支付后再试');
      return;
    }
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('存为模板'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '模板名称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    if (!mounted) return;
    final app = context.read<AppState>();
    _flushTagInput();
    app.addTemplate(
      name: name.trim(),
      type: _type,
      amountCents: parseMoneyToCents(_amountCtrl.text) ?? 0,
      currency: _currency,
      accountId: _type == TxType.transfer ? null : _accountId,
      fromAccountId: _type == TxType.transfer ? _fromAccountId : null,
      toAccountId: _type == TxType.transfer ? _toAccountId : null,
      categoryId: _type == TxType.transfer ? null : _categoryId,
      subCategoryId: _type == TxType.transfer ? null : _subCategoryId,
      note: _noteCtrl.text.trim(),
      tags: List<String>.from(_tags),
      discountCents: _type == TxType.expense
          ? (parseMoneyToCents(_discountCtrl.text) ?? 0)
          : 0,
      noBudget: _noBudget,
      noCount: _noCount,
      claim: _claimStatus == ClaimStatus.pending,
    );
    _snack('已存为模板');
  }
  // ---------------------------------------------------------------------------
  // 退款 / 报销 对话框
  // ---------------------------------------------------------------------------

  Future<void> _openRefundDialog(AppState app, TransactionRecord tx) async {
    final remaining = app.remainingRefundableCents(tx);
    if (remaining <= 0) {
      _snack('已无剩余可退金额');
      return;
    }
    final amountCtrl = TextEditingController(text: centsToEditable(remaining));
    final noteCtrl = TextEditingController();
    String? accountId;
    DateTime dateTime = DateTime.now();
    String? error;

    final result =
        await showDialog<
          ({int amountCents, String accountId, int dateMs, String note})
        >(
          context: context,
          builder: (dialogCtx) => StatefulBuilder(
            builder: (ctx, setDialogState) => AlertDialog(
              title: const Text('退款'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '剩余可退金额 ${formatMoney(remaining, currency: tx.currency)}',
                      ),
                    ),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: '退款金额'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () async {
                        final picked = await pickAccountSheet(
                          ctx,
                          selectedId: accountId,
                          title: '退款入账账户',
                        );
                        if (picked != null && picked.id != null) {
                          setDialogState(() => accountId = picked.id);
                        }
                      },
                      child: Text(
                        accountId == null
                            ? '选择退款入账账户'
                            : app.accountDisplayName(accountId),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final picked = await _pickDateTimeDialog(ctx, dateTime);
                        if (picked != null) {
                          setDialogState(() => dateTime = picked);
                        }
                      },
                      child: Text('退款时间：${formatDateTime(dateTime)}'),
                    ),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(labelText: '备注'),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    final cents = parseMoneyToCents(amountCtrl.text);
                    if (cents == null || cents <= 0) {
                      setDialogState(() => error = '请输入大于 0 的退款金额');
                      return;
                    }
                    if (cents > remaining) {
                      setDialogState(() => error = '退款金额不能超过可退金额');
                      return;
                    }
                    if (accountId == null) {
                      setDialogState(() => error = '请选择退款入账账户');
                      return;
                    }
                    Navigator.of(dialogCtx).pop((
                      amountCents: cents,
                      accountId: accountId!,
                      dateMs: dateTime.millisecondsSinceEpoch,
                      note: noteCtrl.text.trim(),
                    ));
                  },
                  child: const Text('确认退款'),
                ),
              ],
            ),
          ),
        );

    amountCtrl.dispose();
    noteCtrl.dispose();
    if (result == null) return;
    try {
      app.addRefund(
        originalId: tx.id,
        amountCents: result.amountCents,
        accountId: result.accountId,
        dateMs: result.dateMs,
        note: result.note,
      );
      _snack('退款已入账');
    } catch (e) {
      _snack(_errText(e, '退款失败'));
    }
  }

  Future<void> _openReimbursementDialog(
    AppState app,
    TransactionRecord tx,
  ) async {
    final already = app.reimbursedCentsFor(tx.id);
    final remaining = tx.amountCents - already;
    if (remaining <= 0) {
      _snack('该账单已全额报销，无需重复报销');
      return;
    }
    final amountCtrl = TextEditingController(text: centsToEditable(remaining));
    final noteCtrl = TextEditingController();
    String? accountId;
    DateTime dateTime = DateTime.now();
    String? error;

    final result =
        await showDialog<
          ({int amountCents, String accountId, int dateMs, String note})
        >(
          context: context,
          builder: (dialogCtx) => StatefulBuilder(
            builder: (ctx, setDialogState) => AlertDialog(
              title: const Text('报销'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '已报销金额 ${formatMoney(already, currency: tx.currency)}',
                      ),
                    ),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: '报销金额'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () async {
                        final picked = await pickAccountSheet(
                          ctx,
                          selectedId: accountId,
                          title: '报销入账账户',
                        );
                        if (picked != null && picked.id != null) {
                          setDialogState(() => accountId = picked.id);
                        }
                      },
                      child: Text(
                        accountId == null
                            ? '选择报销入账账户'
                            : app.accountDisplayName(accountId),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final picked = await _pickDateTimeDialog(ctx, dateTime);
                        if (picked != null) {
                          setDialogState(() => dateTime = picked);
                        }
                      },
                      child: Text('报销时间：${formatDateTime(dateTime)}'),
                    ),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(labelText: '备注'),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    final cents = parseMoneyToCents(amountCtrl.text);
                    if (cents == null || cents <= 0) {
                      setDialogState(() => error = '请输入大于 0 的报销金额');
                      return;
                    }
                    if (cents > remaining) {
                      setDialogState(
                        () => error =
                            '报销金额不能超过剩余可报销金额 ${formatMoney(remaining, currency: tx.currency)}',
                      );
                      return;
                    }
                    if (accountId == null) {
                      setDialogState(() => error = '请选择报销入账账户');
                      return;
                    }
                    Navigator.of(dialogCtx).pop((
                      amountCents: cents,
                      accountId: accountId!,
                      dateMs: dateTime.millisecondsSinceEpoch,
                      note: noteCtrl.text.trim(),
                    ));
                  },
                  child: const Text('确认报销'),
                ),
              ],
            ),
          ),
        );

    amountCtrl.dispose();
    noteCtrl.dispose();
    if (result == null) return;
    try {
      app.addReimbursement(
        originalId: tx.id,
        amountCents: result.amountCents,
        accountId: result.accountId,
        dateMs: result.dateMs,
        note: result.note,
      );
      _snack('报销已入账');
    } catch (e) {
      _snack(_errText(e, '报销失败'));
    }
  }

  Future<void> _confirmCancelRefunds(AppState app, String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('取消全部退款'),
        content: const Text('确定取消该账单的全部退款吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    app.cancelRefunds(id);
    _snack('已取消全部退款');
  }

  Future<void> _confirmCancelReimbursements(AppState app, String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('取消报销'),
        content: const Text('确定取消该账单的报销吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    app.cancelReimbursements(id);
    _snack('已取消报销');
  }

  // ---------------------------------------------------------------------------
  // UI 构建
  // ---------------------------------------------------------------------------

  Widget _card(String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }

  Widget _lockedBanner(String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
      ),
    );
  }

  Widget _buildTypeSelector() {
    return SegmentedButton<TxType>(
      segments: const [
        ButtonSegment<TxType>(
          value: TxType.expense,
          label: Text('支出'),
          icon: Icon(Icons.remove_circle_outline),
        ),
        ButtonSegment<TxType>(
          value: TxType.income,
          label: Text('收入'),
          icon: Icon(Icons.add_circle_outline),
        ),
        ButtonSegment<TxType>(
          value: TxType.transfer,
          label: Text('转账'),
          icon: Icon(Icons.swap_horiz),
        ),
      ],
      selected: <TxType>{_type},
      onSelectionChanged: (selection) {
        setState(() {
          _type = selection.first;
          if (_type != TxType.expense) _claimStatus = ClaimStatus.none;
        });
      },
    );
  }

  Widget _buildAmountCard(AppState app, Book book) {
    final amount = parseMoneyToCents(_amountCtrl.text) ?? 0;
    final discount = parseMoneyToCents(_discountCtrl.text) ?? 0;
    final rate = app.exchangeRateFor(_currency, book.currency);
    final converted = (amount * rate).round();
    return _card('金额', [
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: '金额',
                prefixText: '${currencySymbol(_currency)} ',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: _pickCurrency, child: Text(_currency)),
        ],
      ),
      if (_currency.toUpperCase() != book.currency.toUpperCase())
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '汇率 1 $_currency = ${rate.toStringAsFixed(4)} ${book.currency}，折合 ${formatMoney(converted, currency: book.currency)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      if (_type == TxType.expense) ...[
        const SizedBox(height: 8),
        TextField(
          controller: _discountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: '优惠'),
          onChanged: (_) => setState(() {}),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '实付 ${formatMoney(editorPaidCents(amount, discount), currency: _currency)}',
          ),
        ),
      ],
      if (_type == TxType.transfer) ...[
        const SizedBox(height: 8),
        TextField(
          controller: _feeCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: '手续费'),
          onChanged: (_) => setState(() {}),
        ),
      ],
    ]);
  }

  Widget _buildCategoryCard(AppState app) {
    if (_type == TxType.transfer) return const SizedBox.shrink();
    final top = app.categoryById(_categoryId);
    final sub = app.categoryById(_subCategoryId);
    final title = top == null
        ? '请选择分类'
        : (sub == null ? top.name : '${top.name} / ${sub.name}');
    return _card('分类', [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: top == null
              ? Colors.grey.shade300
              : Color(top.color),
          child: Icon(
            iconFor(top?.icon),
            color: top == null ? null : Colors.white,
            size: 20,
          ),
        ),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
        onTap: _pickCategory,
      ),
      if (top != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() {
              _categoryId = null;
              _subCategoryId = null;
            }),
            child: const Text('清除分类'),
          ),
        ),
    ]);
  }

  Widget _accountTile(
    AppState app,
    String label,
    String? accountId,
    VoidCallback onTap,
  ) {
    final acc = app.accountById(accountId);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: acc == null ? Colors.grey.shade300 : Color(acc.color),
        child: Icon(
          iconFor(acc?.icon),
          color: acc == null ? null : Colors.white,
          size: 20,
        ),
      ),
      title: Text(label),
      subtitle: Text(acc?.name ?? '未选择'),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  Widget _buildAccountCard(AppState app) {
    if (_type == TxType.transfer) {
      return _card('转账账户', [
        _accountTile(app, '转出账户', _fromAccountId, _pickFromAccount),
        _accountTile(app, '转入账户', _toAccountId, _pickToAccount),
      ]);
    }
    return _card('账户', [
      if (!_isCombinedExpense)
        _accountTile(app, '账户', _accountId, _pickAccount),
      if (_type == TxType.expense)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('组合支付'),
          subtitle: const Text('多个账户分摊同一笔支出'),
          value: _combined,
          onChanged: _toggleCombined,
        ),
      if (_isCombinedExpense) ..._buildCombinedRows(app),
    ]);
  }

  List<Widget> _buildCombinedRows(AppState app) {
    final amount = parseMoneyToCents(_amountCtrl.text) ?? 0;
    final discount = parseMoneyToCents(_discountCtrl.text) ?? 0;
    final paid = editorPaidCents(amount, discount);
    final sum = combinedPartsSumCents(
      _partRows.map((r) => parseMoneyToCents(r.amountCtrl.text) ?? 0),
    );
    final ok = sum == paid;
    return [
      for (var i = 0; i < _partRows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickPartAccount(i),
                  child: Text(
                    _partRows[i].accountId == null
                        ? '选择账户 ${i + 1}'
                        : app.accountDisplayName(_partRows[i].accountId),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 100,
                child: TextField(
                  controller: _partRows[i].amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: '金额'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => _removePartRow(i),
              ),
            ],
          ),
        ),
      Row(
        children: [
          TextButton.icon(
            onPressed: _addPartRow,
            icon: const Icon(Icons.add),
            label: const Text('添加分项'),
          ),
          const Spacer(),
          Text(
            '合计 ${formatMoney(sum, currency: _currency)} / 实付 ${formatMoney(paid, currency: _currency)}',
            style: TextStyle(
              color: ok ? null : Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ),
    ];
  }

  Widget _buildDateTimeCard() {
    return _card('日期时间', [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.calendar_today),
        title: const Text('日期'),
        subtitle: Text(formatDate(_dateTime)),
        onTap: _pickDate,
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.access_time),
        title: const Text('时间'),
        subtitle: Text(formatTime(_dateTime)),
        onTap: _pickTime,
      ),
    ]);
  }

  Widget _buildDetailsCard() {
    return _card('备注', [
      TextField(
        controller: _noteCtrl,
        maxLines: 2,
        decoration: const InputDecoration(labelText: '备注'),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _merchantCtrl,
        decoration: const InputDecoration(labelText: '商户'),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _tagCtrl,
        decoration: const InputDecoration(labelText: '标签', hintText: '逗号或回车分隔'),
        textInputAction: TextInputAction.done,
        onSubmitted: _addTagsFromInput,
      ),
      if (_tags.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in _tags)
                InputChip(
                  label: Text(tag),
                  onDeleted: () => setState(() => _tags.remove(tag)),
                ),
            ],
          ),
        ),
    ]);
  }

  Widget _buildImageCard() {
    return _card('图片（${_imagePaths.length}/3）', [
      if (_imagePaths.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final path in _imagePaths) _imageThumb(path)],
        ),
      const SizedBox(height: 8),
      Row(
        children: [
          OutlinedButton.icon(
            onPressed: _imagePaths.length >= 3
                ? null
                : () => _pickImage(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('相册'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _imagePaths.length >= 3
                ? null
                : () => _pickImage(ImageSource.camera),
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('拍照'),
          ),
        ],
      ),
    ]);
  }

  Widget _imageThumb(String path) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(
            File(path),
            width: 76,
            height: 76,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              width: 76,
              height: 76,
              color: Colors.black12,
              child: const Icon(Icons.broken_image),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: InkWell(
            onTap: () => setState(() => _imagePaths.remove(path)),
            child: const CircleAvatar(
              radius: 10,
              child: Icon(Icons.close, size: 12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLocationCard() {
    return _card('位置', [
      TextField(
        controller: _locationNameCtrl,
        decoration: const InputDecoration(labelText: '位置名称'),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          OutlinedButton.icon(
            onPressed: _getLocation,
            icon: const Icon(Icons.my_location),
            label: const Text('获取当前位置'),
          ),
          if (_latitude != null) ...[
            const SizedBox(width: 8),
            TextButton(onPressed: _clearLocation, child: const Text('清除位置')),
          ],
        ],
      ),
      if (_latitude != null && _longitude != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '经度 ${_longitude!.toStringAsFixed(6)} · 纬度 ${_latitude!.toStringAsFixed(6)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
    ]);
  }

  Widget _buildSwitchCard(AppState app, List<TransactionRecord> reimbs) {
    final claimDisabled = _claimStatus == ClaimStatus.done || reimbs.isNotEmpty;
    final claimValue =
        _claimStatus == ClaimStatus.pending || _claimStatus == ClaimStatus.done;
    return _card('其他', [
      if (_type == TxType.expense)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('待报销'),
          subtitle: Text(
            _claimStatus == ClaimStatus.done
                ? '已报销，不能修改'
                : (reimbs.isNotEmpty ? '已有报销记录' : '标记为待报销'),
          ),
          value: claimValue,
          onChanged: claimDisabled
              ? null
              : (v) => setState(() {
                  _claimStatus = v ? ClaimStatus.pending : ClaimStatus.none;
                }),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('不计预算'),
        value: _noBudget,
        onChanged: (v) => setState(() => _noBudget = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('不计收支'),
        value: _noCount,
        onChanged: (v) => setState(() => _noCount = v),
      ),
    ]);
  }

  Widget _buildRefundCard(
    AppState app,
    TransactionRecord tx,
    List<TransactionRecord> refunds,
  ) {
    final refunded = app.refundedCentsFor(tx.id);
    final remaining = app.remainingRefundableCents(tx);
    return _card('退款', [
      Text(
        '已退金额 ${formatMoney(refunded, currency: tx.currency)} · 可退金额 ${formatMoney(remaining, currency: tx.currency)}',
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          FilledButton.tonal(
            onPressed: remaining > 0 ? () => _openRefundDialog(app, tx) : null,
            child: const Text('退款'),
          ),
          if (refunds.isNotEmpty) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => _confirmCancelRefunds(app, tx.id),
              child: const Text('取消全部退款'),
            ),
          ],
        ],
      ),
      for (final r in refunds)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('退款 ${formatMoney(r.amountCents, currency: r.currency)}'),
          subtitle: Text(
            '${formatDateTime(DateTime.fromMillisecondsSinceEpoch(r.dateMs))} · ${app.accountDisplayName(r.accountId)}${r.note.isEmpty ? '' : ' · ${r.note}'}',
          ),
        ),
    ]);
  }

  Widget _buildReimbursementCard(
    AppState app,
    TransactionRecord tx,
    List<TransactionRecord> reimbs,
  ) {
    final reimbursed = app.reimbursedCentsFor(tx.id);
    final remaining = tx.amountCents - reimbursed;
    return _card('报销', [
      Text('已报销金额 ${formatMoney(reimbursed, currency: tx.currency)}'),
      const SizedBox(height: 6),
      Row(
        children: [
          if (remaining > 0)
            FilledButton.tonal(
              onPressed: () => _openReimbursementDialog(app, tx),
              child: const Text('报销'),
            )
          else
            Text(
              '已全额报销',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          if (reimbs.isNotEmpty) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => _confirmCancelReimbursements(app, tx.id),
              child: const Text('取消报销'),
            ),
          ],
        ],
      ),
      for (final r in reimbs)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('报销 ${formatMoney(r.amountCents, currency: r.currency)}'),
          subtitle: Text(
            '${formatDateTime(DateTime.fromMillisecondsSinceEpoch(r.dateMs))} · ${app.accountDisplayName(r.accountId)}${r.note.isEmpty ? '' : ' · ${r.note}'}',
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final init = widget.initial;
    final isExisting = _isExisting;
    final curTx = isExisting ? (app.transactionById(init!.id) ?? init) : null;
    final refunds = isExisting
        ? app.refundsFor(init!.id)
        : const <TransactionRecord>[];
    final reimbs = isExisting
        ? app.reimbursementsFor(init!.id)
        : const <TransactionRecord>[];
    final lockedByRefund =
        isExisting && (refunds.isNotEmpty || reimbs.isNotEmpty);
    final showClaimOps =
        isExisting &&
        curTx != null &&
        curTx.deletedAt == null &&
        curTx.type == TxType.expense;
    final book = app.bookById(init?.bookId) ?? app.currentBook;

    return Scaffold(
      appBar: AppBar(
        title: Text(isExisting ? '编辑账单' : '记账'),
        actions: [
          IconButton(
            tooltip: '存为模板',
            icon: const Icon(Icons.bookmark_add_outlined),
            onPressed: _saveAsTemplate,
          ),
          if (isExisting)
            IconButton(
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (lockedByRefund)
            _lockedBanner(
              refunds.isNotEmpty && reimbs.isNotEmpty
                  ? '退款与报销已入账，取消退款/报销后可修改'
                  : (reimbs.isNotEmpty ? '报销已入账，取消报销后可修改' : '退款已入账，取消退款后可修改'),
            ),
          IgnorePointer(
            ignoring: lockedByRefund,
            child: Column(
              children: [
                _buildTypeSelector(),
                const SizedBox(height: 12),
                _buildAmountCard(app, book),
                _buildCategoryCard(app),
                _buildAccountCard(app),
                _buildDateTimeCard(),
                _buildDetailsCard(),
                _buildImageCard(),
                _buildLocationCard(),
                _buildSwitchCard(app, reimbs),
              ],
            ),
          ),
          if (showClaimOps) _buildRefundCard(app, curTx, refunds),
          if (showClaimOps) _buildReimbursementCard(app, curTx, reimbs),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              if (isExisting)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _confirmDelete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('删除'),
                  ),
                ),
              if (isExisting) const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: lockedByRefund ? null : _save,
                  child: const Text('保存'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
