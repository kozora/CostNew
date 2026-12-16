import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/date_utils.dart';
import '../core/money.dart';
import '../core/seed_data.dart';
import '../data/data_store.dart';
import '../models/models.dart';
import '../services/exchange_rate_service.dart';
import '../services/installment_calculator.dart';
import '../services/recurrence.dart';
import 'app_settings.dart';

part 'app_state_business.dart';
part 'app_state_smart.dart';

class DeepLinkOutcome {
  final String action;
  final bool success;
  final String? message;
  final String? route;
  final Map<String, dynamic> args;

  const DeepLinkOutcome({
    required this.action,
    required this.success,
    this.message,
    this.route,
    this.args = const {},
  });
}

class AppState extends ChangeNotifier {
  AppData data = AppData.empty();
  AppSettings settings = const AppSettings();
  String currentBookId = '';
  bool initialized = false;
  String? lastError;

  String aiApiKey = '';
  String aiUsageDate = '';
  int aiUsageCount = 0;

  final Uuid _uuid = const Uuid();
  final ValueNotifier<DeepLinkOutcome?> navRequest = ValueNotifier(null);
  DataStore? _store;
  SharedPreferences? _prefs;
  Future<void> _saveChain = Future<void>.value();
  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  // ---------------------------------------------------------------------------
  // 基础生命周期
  // ---------------------------------------------------------------------------

  String newId() => _uuid.v4();
  int nowMs() => DateTime.now().millisecondsSinceEpoch;

  Future<void> init({DataStore? store}) async {
    _store = store ?? FileDataStore();
    try {
      final loaded = await _store!.load();
      data = loaded ?? AppData.empty();
    } catch (e) {
      lastError = '读取本地数据失败: $e';
      data = AppData.empty();
    }
    try {
      _prefs = await SharedPreferences.getInstance();
      final rawSettings = _prefs!.getString('app_settings_v1');
      if (rawSettings != null && rawSettings.isNotEmpty) {
        settings = AppSettings.fromJson(
          Map<String, dynamic>.from(jsonDecode(rawSettings) as Map),
        );
      }
      final savedBook = _prefs!.getString('current_book_id') ?? '';
      if (data.books.any((b) => b.id == savedBook)) currentBookId = savedBook;
      aiUsageDate = _prefs!.getString('ai_usage_date') ?? '';
      aiUsageCount = _prefs!.getInt('ai_usage_count') ?? 0;
    } catch (e) {
      lastError = '读取设置失败: $e';
    }
    try {
      aiApiKey = await _secure.read(key: 'ai_api_key') ?? '';
    } catch (_) {}
    if (aiApiKey.isEmpty) {
      aiApiKey = _prefs?.getString('ai_api_key_fallback') ?? '';
    }

    if (data.currencyRatesToCny.isEmpty) {
      data.currencyRatesToCny.addAll(AppData.defaultRatesToCny);
    }
    // 保证基础币种存在
    data.currencyRatesToCny.putIfAbsent('CNY', () => 1.0);

    if (data.books.isEmpty) {
      _seedInitialData();
    }
    if (currentBookId.isEmpty ||
        !data.books.any((b) => b.id == currentBookId)) {
      final def = data.books.where((b) => b.isDefault).toList();
      currentBookId = def.isNotEmpty ? def.first.id : data.books.first.id;
    }
    // 对已有账本补齐默认分类/账户（仅当完全没有时）
    for (final b in data.books) {
      if (!data.categories.any((c) => c.bookId == b.id)) {
        data.categories.addAll(buildDefaultCategories(b.id));
      }
      if (!data.accounts.any((a) => a.bookId == b.id)) {
        data.accounts.addAll(buildDefaultAccounts(b.id, b.currency));
      }
    }

    // 自动补账
    try {
      final changed =
          AppStateBusiness(this)._processDueRecurring() |
          AppStateBusiness(this)._processDueInstallments();
      if (changed) _scheduleSave();
    } catch (e) {
      lastError = '周期/分期补账失败: $e';
    }

    initialized = true;
    notifyListeners();
  }

  void _seedInitialData() {
    final now = DateTime.now();
    final ts = now.millisecondsSinceEpoch;
    final book = Book(
      id: _uuid.v4(),
      name: '默认账本',
      icon: 'book',
      color: 0xFF2E7D5B,
      currency: 'CNY',
      isDefault: true,
      createdAt: ts,
      updatedAt: ts,
    );
    data.books.add(book);
    data.categories.addAll(buildDefaultCategories(book.id, now: now));
    data.accounts.addAll(
      buildDefaultAccounts(book.id, book.currency, now: now),
    );
    currentBookId = book.id;
  }

  void _scheduleSave() {
    final store = _store;
    if (store == null) return;
    _saveChain = _saveChain
        .catchError((_) {})
        .then((_) => store.save(data))
        .catchError((e) {
          lastError = '保存失败: $e';
        });
  }

  Future<void> flush() async {
    try {
      await _saveChain;
    } catch (_) {}
  }

  void notify() => notifyListeners();

  void _changed({bool save = true}) {
    notifyListeners();
    if (save) _scheduleSave();
  }

  Future<void> updateSettings(AppSettings next) async {
    settings = next;
    try {
      await _prefs?.setString('app_settings_v1', jsonEncode(next.toJson()));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setAiApiKey(String key) async {
    aiApiKey = key.trim();
    try {
      if (aiApiKey.isEmpty) {
        await _secure.delete(key: 'ai_api_key');
      } else {
        await _secure.write(key: 'ai_api_key', value: aiApiKey);
      }
    } catch (_) {}
    try {
      if (aiApiKey.isEmpty) {
        await _prefs?.remove('ai_api_key_fallback');
      } else {
        await _prefs?.setString('ai_api_key_fallback', aiApiKey);
      }
    } catch (_) {}
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 查询：账本 / 账户 / 分类
  // ---------------------------------------------------------------------------

  List<Book> get sortedBooks {
    final list = [...data.books];
    list.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return a.createdAt.compareTo(b.createdAt);
    });
    return list;
  }

  List<Book> get activeBooks =>
      sortedBooks.where((b) => !b.isArchived).toList();

  Book get currentBook {
    if (data.books.isEmpty) {
      // 极早期防御，确保不会抛出异常
      return Book(id: '', name: '默认账本', createdAt: 0, updatedAt: 0);
    }
    return data.books.firstWhere(
      (b) => b.id == currentBookId,
      orElse: () => data.books.first,
    );
  }

  Book? bookById(String? id) {
    if (id == null) return null;
    for (final b in data.books) {
      if (b.id == id) return b;
    }
    return null;
  }

  List<Account> accountsForBook([String? bookId]) {
    final id = bookId ?? currentBookId;
    final list = data.accounts.where((a) => a.bookId == id).toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  List<Account> accountsSelectable({
    bool? includeHidden,
    bool includeArchived = false,
    String? bookId,
  }) {
    final showHidden = includeHidden ?? settings.showHiddenAccounts;
    return accountsForBook(bookId)
        .where(
          (a) =>
              (includeArchived || !a.isArchived) && (showHidden || !a.isHidden),
        )
        .toList();
  }

  /// 账单是否引用了处于“隐藏”状态的账户。
  bool transactionUsesHiddenAccount(TransactionRecord tx) {
    final ids = <String>{
      if (tx.accountId != null) tx.accountId!,
      if (tx.fromAccountId != null) tx.fromAccountId!,
      if (tx.toAccountId != null) tx.toAccountId!,
      ...tx.paymentParts.map((p) => p.accountId),
    };
    return ids.any((id) => accountById(id)?.isHidden ?? false);
  }

  Account? accountById(String? id) {
    if (id == null) return null;
    for (final a in data.accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  List<Category> categoriesForBook([String? bookId]) {
    final id = bookId ?? currentBookId;
    final list = data.categories.where((c) => c.bookId == id).toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  Category? categoryById(String? id) {
    if (id == null) return null;
    for (final c in data.categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Category> topCategories(TxType type, {bool includeArchived = false}) {
    return categoriesForBook()
        .where(
          (c) =>
              c.type == type &&
              c.parentId == null &&
              (includeArchived || !c.isArchived),
        )
        .toList();
  }

  List<Category> subCategoriesOf(
    String? parentId, {
    bool includeArchived = false,
  }) {
    if (parentId == null) return const [];
    return categoriesForBook()
        .where(
          (c) => c.parentId == parentId && (includeArchived || !c.isArchived),
        )
        .toList();
  }

  String categoryDisplayName(TransactionRecord tx) {
    final cat = categoryById(tx.categoryId);
    final sub = categoryById(tx.subCategoryId);
    if (cat == null && sub == null) return tx.isTransfer ? '转账' : '未分类';
    if (sub != null && cat != null) return '${cat.name} / ${sub.name}';
    return (sub?.name ?? cat?.name ?? '未分类');
  }

  String accountDisplayName(String? id) => accountById(id)?.name ?? '未选择账户';

  // ---------------------------------------------------------------------------
  // 汇率 / 金额换算
  // ---------------------------------------------------------------------------

  double rateOf(String from, String to) {
    final a = from.toUpperCase();
    final b = to.toUpperCase();
    if (a == b) return 1.0;
    final fromCny = data.currencyRatesToCny[a] ?? 1.0;
    final toCny = data.currencyRatesToCny[b] ?? 1.0;
    if (toCny == 0) return 1.0;
    return fromCny / toCny;
  }

  int convertCents(int cents, String from, String to) {
    if (from.toUpperCase() == to.toUpperCase()) return cents;
    return (cents * rateOf(from, to)).round();
  }

  double exchangeRateFor(String from, String to) => rateOf(from, to);

  int txBaseCents(TransactionRecord tx) {
    final book = bookById(tx.bookId) ?? currentBook;
    final rate = tx.exchangeRate ?? rateOf(tx.currency, book.currency);
    return (tx.amountCents * rate).round();
  }

  int txPaidCents(TransactionRecord tx) {
    if (tx.type == TxType.expense) {
      return math.max(0, tx.amountCents - tx.discountCents);
    }
    if (tx.type == TxType.transfer) {
      return math.max(0, tx.amountCents + tx.feeCents - tx.discountCents);
    }
    return tx.amountCents;
  }

  int _txPartBaseToCurrency(
    TransactionRecord tx,
    int cents,
    String targetCurrency,
  ) {
    final book = bookById(tx.bookId) ?? currentBook;
    final rate = tx.exchangeRate ?? rateOf(tx.currency, book.currency);
    final base = (cents * rate).round();
    return convertCents(base, book.currency, targetCurrency);
  }

  // ---------------------------------------------------------------------------
  // 余额 / 统计
  // ---------------------------------------------------------------------------

  int accountBalanceCents(Account acc, {DateTime? asOf}) {
    var balance = acc.initialBalanceCents;
    final limit = asOf?.millisecondsSinceEpoch;
    for (final tx in data.transactions) {
      if (tx.deletedAt != null || tx.bookId != acc.bookId) continue;
      if (limit != null && tx.dateMs > limit) continue;
      if (tx.type == TxType.transfer) {
        final paid = txPaidCents(tx);
        if (tx.fromAccountId == acc.id) {
          balance -= _txPartBaseToCurrency(tx, paid, acc.currency);
        }
        if (tx.toAccountId == acc.id) {
          final incoming = tx.transferAmountCents ?? tx.amountCents;
          balance += _txPartBaseToCurrency(tx, incoming, acc.currency);
        }
        continue;
      }
      final paid = txPaidCents(tx);
      if (tx.type == TxType.expense) {
        if (tx.paymentParts.isNotEmpty) {
          for (final p in tx.paymentParts) {
            if (p.accountId == acc.id) {
              balance -= _txPartBaseToCurrency(tx, p.amountCents, acc.currency);
            }
          }
        } else if (tx.accountId == acc.id) {
          balance -= _txPartBaseToCurrency(tx, paid, acc.currency);
        }
      } else if (tx.type == TxType.income) {
        if (tx.accountId == acc.id) {
          balance += _txPartBaseToCurrency(tx, paid, acc.currency);
        }
      }
    }
    return balance;
  }

  ({int assets, int liabilities, int net}) netWorth() {
    var assets = 0;
    var liabilities = 0;
    final book = currentBook;
    final includeHidden = settings.showHiddenAccounts;
    for (final acc in accountsForBook()) {
      if (acc.isArchived) continue;
      if (acc.isHidden && !includeHidden) continue;
      final bal = accountBalanceCents(acc);
      final base = convertCents(bal, acc.currency, book.currency);
      if (base >= 0) {
        assets += base;
      } else {
        liabilities += -base;
      }
    }
    return (
      assets: assets,
      liabilities: liabilities,
      net: assets - liabilities,
    );
  }

  Iterable<TransactionRecord> get liveTransactions =>
      data.transactions.where((t) => t.deletedAt == null);

  List<TransactionRecord> transactionsForBook([String? bookId]) {
    final id = bookId ?? currentBookId;
    final list = liveTransactions.where((t) => t.bookId == id).toList();
    list.sort((a, b) => b.dateMs.compareTo(a.dateMs));
    return list;
  }

  List<TransactionRecord> transactionsInRange(
    DateTime start,
    DateTime end, {
    String? bookId,
  }) {
    final id = bookId ?? currentBookId;
    final s = start.millisecondsSinceEpoch;
    final e = end.millisecondsSinceEpoch;
    final list = liveTransactions
        .where((t) => t.bookId == id && t.dateMs >= s && t.dateMs <= e)
        .toList();
    list.sort((a, b) => b.dateMs.compareTo(a.dateMs));
    return list;
  }

  List<TransactionRecord> transactionsInMonth(
    DateTime month, {
    String? bookId,
  }) => transactionsInRange(
    monthRange(month).start,
    monthRange(month).end,
    bookId: bookId,
  );

  Iterable<TransactionRecord> _transactionsInRangeAll(
    DateTime start,
    DateTime end,
  ) sync* {
    final s = start.millisecondsSinceEpoch;
    final e = end.millisecondsSinceEpoch;
    for (final t in liveTransactions) {
      if (t.dateMs >= s && t.dateMs <= e) yield t;
    }
  }

  /// 本月/指定月份的收入和支出（本位币分）。退款冲减支出，不计入收入。
  ({int income, int expense}) monthSummary(
    DateTime month, {
    String? bookId,
    bool excludeHiddenAccounts = false,
  }) {
    final id = bookId ?? currentBookId;
    final book = bookById(id) ?? currentBook;
    final range = monthRange(month);
    var income = 0;
    var expense = 0;
    for (final tx in _transactionsInRangeAll(range.start, range.end)) {
      if (tx.bookId != id || tx.noCount) continue;
      if (excludeHiddenAccounts && transactionUsesHiddenAccount(tx)) continue;
      final rate = tx.exchangeRate ?? rateOf(tx.currency, book.currency);
      if (tx.type == TxType.expense) {
        expense += (txPaidCents(tx) * rate).round();
      } else if (tx.type == TxType.income) {
        final base = (tx.amountCents * rate).round();
        if (tx.source == 'refund') {
          final orig = transactionById(tx.linkedTransactionId);
          if (orig != null && orig.type == TxType.expense) {
            expense -= base;
          }
        } else {
          income += base;
        }
      }
    }
    if (expense < 0) expense = 0;
    return (income: income, expense: expense);
  }

  String _resolveTopCategoryId(TransactionRecord tx) {
    final cat = categoryById(tx.categoryId);
    if (cat == null) return 'uncategorized';
    if (cat.parentId != null) return cat.parentId!;
    return cat.id;
  }

  /// 分类支出统计（用于饼图、预算）。包含退款冲减。
  Map<String, int> categoryExpenseBreakdown(
    DateTime start,
    DateTime end, {
    String? bookId,
    bool excludeNoBudget = false,
    bool excludeHiddenAccounts = false,
  }) {
    final id = bookId ?? currentBookId;
    final book = bookById(id) ?? currentBook;
    final map = <String, int>{};
    final refunds = <String, int>{};
    final originals = <String, TransactionRecord>{};

    for (final tx in _transactionsInRangeAll(start, end)) {
      if (tx.bookId != id || tx.noCount) continue;
      if (excludeHiddenAccounts && transactionUsesHiddenAccount(tx)) continue;
      if (tx.type == TxType.expense) {
        if (excludeNoBudget && tx.noBudget) continue;
        final rate = tx.exchangeRate ?? rateOf(tx.currency, book.currency);
        final base = (txPaidCents(tx) * rate).round();
        final key = _resolveTopCategoryId(tx);
        map[key] = (map[key] ?? 0) + base;
        originals[tx.id] = tx;
      } else if (tx.source == 'refund') {
        final rate = tx.exchangeRate ?? rateOf(tx.currency, book.currency);
        final base = (tx.amountCents * rate).round();
        final linked = tx.linkedTransactionId;
        if (linked != null) refunds[linked] = (refunds[linked] ?? 0) + base;
      }
    }
    // 退款可能出现在本月但原账单在更早月份
    for (final entry in refunds.entries) {
      var orig = originals[entry.key] ?? transactionById(entry.key);
      if (orig == null || orig.type != TxType.expense) continue;
      if (excludeNoBudget && orig.noBudget) continue;
      if (excludeHiddenAccounts && transactionUsesHiddenAccount(orig)) continue;
      final key = _resolveTopCategoryId(orig);
      map[key] = (map[key] ?? 0) - entry.value;
    }
    map.removeWhere((k, v) => v <= 0);
    return map;
  }

  /// 最近 n 个月的收支汇总（按时间正序）
  List<({DateTime month, int income, int expense})> monthlyTrend(
    int months, {
    String? bookId,
  }) {
    final now = DateTime.now();
    final result = <({DateTime month, int income, int expense})>[];
    for (var i = months - 1; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i, 1);
      final s = monthSummary(m, bookId: bookId);
      result.add((month: m, income: s.income, expense: s.expense));
    }
    return result;
  }

  TransactionRecord? transactionById(String? id) {
    if (id == null) return null;
    for (final t in data.transactions) {
      if (t.id == id) return t;
    }
    return null;
  }

  int indexOfTransaction(String id) =>
      data.transactions.indexWhere((t) => t.id == id);

  // ---------------------------------------------------------------------------
  // 账本 CRUD
  // ---------------------------------------------------------------------------

  Book addBook({
    required String name,
    String currency = 'CNY',
    String icon = 'book',
    int color = 0xFF2E7D5B,
  }) {
    final ts = nowMs();
    final book = Book(
      id: newId(),
      name: name.trim().isEmpty ? '未命名账本' : name.trim(),
      icon: icon,
      color: color,
      currency: currency,
      isDefault: data.books.isEmpty,
      createdAt: ts,
      updatedAt: ts,
    );
    data.books.add(book);
    data.categories.addAll(buildDefaultCategories(book.id));
    data.accounts.addAll(buildDefaultAccounts(book.id, currency));
    _changed();
    return book;
  }

  void updateBook(Book book) {
    final idx = data.books.indexWhere((b) => b.id == book.id);
    if (idx < 0) return;
    data.books[idx] = book.copyWith(updatedAt: nowMs());
    _changed();
  }

  void setDefaultBook(String id) {
    for (var i = 0; i < data.books.length; i++) {
      data.books[i] = data.books[i].copyWith(isDefault: data.books[i].id == id);
    }
    currentBookId = id;
    _prefs?.setString('current_book_id', id);
    _changed();
  }

  void switchBook(String id) {
    if (!data.books.any((b) => b.id == id)) return;
    currentBookId = id;
    _prefs?.setString('current_book_id', id);
    processDuePlans();
    _changed(save: false);
  }

  /// 应用启动/恢复/切换账本时，对到期的周期计划与分期计划补账。
  void processDuePlans() {
    final changed =
        AppStateBusiness(this)._processDueRecurring() |
        AppStateBusiness(this)._processDueInstallments();
    if (changed) _scheduleSave();
  }

  void archiveBook(String id, bool archived) {
    final idx = data.books.indexWhere((b) => b.id == id);
    if (idx < 0) return;
    if (data.books[idx].isDefault && archived) return;
    data.books[idx] = data.books[idx].copyWith(
      isArchived: archived,
      updatedAt: nowMs(),
    );
    if (archived && currentBookId == id) {
      final next = activeBooks.isNotEmpty
          ? activeBooks.first
          : sortedBooks.first;
      switchBook(next.id);
    }
    _changed();
  }

  void deleteBook(String id) {
    final book = bookById(id);
    if (book == null || book.isDefault) return;
    data.books.removeWhere((b) => b.id == id);
    data.accounts.removeWhere((a) => a.bookId == id);
    data.categories.removeWhere((c) => c.bookId == id);
    data.transactions.removeWhere((t) => t.bookId == id);
    data.templates.removeWhere((t) => t.bookId == id);
    data.budgets.removeWhere((b) => b.bookId == id);
    final planIds = data.installmentPlans
        .where((p) => p.bookId == id)
        .map((p) => p.id)
        .toSet();
    data.installmentPlans.removeWhere((p) => p.bookId == id);
    data.installmentPeriods.removeWhere((p) => planIds.contains(p.planId));
    data.recurringPlans.removeWhere((r) => r.bookId == id);
    final goalIds = data.savingsGoals
        .where((g) => g.bookId == id)
        .map((g) => g.id)
        .toSet();
    data.savingsGoals.removeWhere((g) => g.bookId == id);
    data.savingsCheckIns.removeWhere((c) => goalIds.contains(c.goalId));
    data.learnedMappings.removeWhere((m) => m.bookId == id);
    if (currentBookId == id) {
      currentBookId =
          (data.books.where((b) => b.isDefault).isNotEmpty
                  ? data.books.where((b) => b.isDefault).first
                  : data.books.first)
              .id;
      _prefs?.setString('current_book_id', currentBookId);
    }
    _changed();
  }

  /// 复制账本（复制分类、账户、模板、预算以及账单）
  Book? copyBook(String sourceId, {String? newName}) {
    final src = bookById(sourceId);
    if (src == null) return null;
    final ts = nowMs();
    final book = Book(
      id: newId(),
      name: (newName == null || newName.trim().isEmpty)
          ? '${src.name} 副本'
          : newName.trim(),
      icon: src.icon,
      color: src.color,
      currency: src.currency,
      isDefault: false,
      createdAt: ts,
      updatedAt: ts,
    );
    data.books.add(book);

    // 提前生成 ID 映射，避免并发修改与父分类顺序问题
    final sourceCats = data.categories
        .where((c) => c.bookId == sourceId)
        .toList();
    final sourceAccounts = data.accounts
        .where((a) => a.bookId == sourceId)
        .toList();
    final sourceTemplates = data.templates
        .where((t) => t.bookId == sourceId)
        .toList();
    final sourceBudgets = data.budgets
        .where((b) => b.bookId == sourceId)
        .toList();
    final sourceTxs = data.transactions
        .where((t) => t.bookId == sourceId && t.deletedAt == null)
        .toList();

    final catMap = <String, String>{for (final c in sourceCats) c.id: newId()};
    final accMap = <String, String>{
      for (final a in sourceAccounts) a.id: newId(),
    };
    final txIdMap = <String, String>{for (final t in sourceTxs) t.id: newId()};

    for (final c in sourceCats) {
      data.categories.add(
        Category(
          id: catMap[c.id]!,
          bookId: book.id,
          parentId: c.parentId == null ? null : catMap[c.parentId],
          name: c.name,
          type: c.type,
          icon: c.icon,
          color: c.color,
          isArchived: c.isArchived,
          sortOrder: c.sortOrder,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
    }
    for (final a in sourceAccounts) {
      data.accounts.add(
        Account(
          id: accMap[a.id]!,
          bookId: book.id,
          name: a.name,
          type: a.type,
          currency: a.currency,
          initialBalanceCents: a.initialBalanceCents,
          creditLimitCents: a.creditLimitCents,
          billingDay: a.billingDay,
          icon: a.icon,
          color: a.color,
          cardTail: a.cardTail,
          isArchived: a.isArchived,
          isHidden: a.isHidden,
          sortOrder: a.sortOrder,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
    }
    for (final t in sourceTemplates) {
      data.templates.add(
        Template(
          id: newId(),
          bookId: book.id,
          name: t.name,
          type: t.type,
          amountCents: t.amountCents,
          currency: t.currency,
          accountId: t.accountId == null ? null : accMap[t.accountId],
          fromAccountId: t.fromAccountId == null
              ? null
              : accMap[t.fromAccountId],
          toAccountId: t.toAccountId == null ? null : accMap[t.toAccountId],
          categoryId: t.categoryId == null ? null : catMap[t.categoryId],
          subCategoryId: t.subCategoryId == null
              ? null
              : catMap[t.subCategoryId],
          note: t.note,
          tags: [...t.tags],
          discountCents: t.discountCents,
          noBudget: t.noBudget,
          noCount: t.noCount,
          claim: t.claim,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
    }
    for (final b in sourceBudgets) {
      data.budgets.add(
        CategoryBudget(
          id: newId(),
          bookId: book.id,
          categoryId: b.categoryId == null ? null : catMap[b.categoryId],
          amountCents: b.amountCents,
          currency: b.currency,
          rollover: b.rollover,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
    }
    for (final tx in sourceTxs) {
      final json = tx.toJson();
      json['id'] = txIdMap[tx.id];
      json['bookId'] = book.id;
      json['accountId'] = tx.accountId == null ? null : accMap[tx.accountId];
      json['fromAccountId'] = tx.fromAccountId == null
          ? null
          : accMap[tx.fromAccountId];
      json['toAccountId'] = tx.toAccountId == null
          ? null
          : accMap[tx.toAccountId];
      json['categoryId'] = tx.categoryId == null ? null : catMap[tx.categoryId];
      json['subCategoryId'] = tx.subCategoryId == null
          ? null
          : catMap[tx.subCategoryId];
      json['paymentParts'] = tx.paymentParts
          .where((p) => accMap.containsKey(p.accountId))
          .map(
            (p) => {
              'accountId': accMap[p.accountId],
              'amountCents': p.amountCents,
            },
          )
          .toList();
      json['linkedTransactionId'] = tx.linkedTransactionId == null
          ? null
          : txIdMap[tx.linkedTransactionId];
      // 周期/分期计划不在复制范围内，清除指向原账本计划的关联，避免跨账本悬挂引用。
      json['installmentPlanId'] = null;
      json['installmentPeriodNo'] = null;
      json['recurringPlanId'] = null;
      json['createdAt'] = ts;
      json['updatedAt'] = ts;
      data.transactions.add(TransactionRecord.fromJson(json));
    }
    _changed();
    return book;
  }

  // ---------------------------------------------------------------------------
  // 账户 CRUD
  // ---------------------------------------------------------------------------

  Account addAccount({
    required String name,
    AccountType type = AccountType.cash,
    String? bookId,
    String? currency,
    int initialBalanceCents = 0,
    int? creditLimitCents,
    int? billingDay,
    String icon = 'account_balance_wallet',
    int color = 0xFF2196F3,
    String cardTail = '',
    bool isHidden = false,
  }) {
    final ts = nowMs();
    final bId = bookId ?? currentBookId;
    final book = bookById(bId) ?? currentBook;
    final acc = Account(
      id: newId(),
      bookId: bId,
      name: name.trim().isEmpty ? '未命名账户' : name.trim(),
      type: type,
      currency: (currency == null || currency.isEmpty)
          ? book.currency
          : currency,
      initialBalanceCents: initialBalanceCents,
      creditLimitCents: creditLimitCents,
      billingDay: billingDay,
      icon: icon,
      color: color,
      cardTail: cardTail.trim(),
      isHidden: isHidden,
      sortOrder: data.accounts.where((a) => a.bookId == bId).length,
      createdAt: ts,
      updatedAt: ts,
    );
    data.accounts.add(acc);
    _changed();
    return acc;
  }

  void updateAccount(Account account) {
    final idx = data.accounts.indexWhere((a) => a.id == account.id);
    if (idx < 0) return;
    data.accounts[idx] = account.copyWith(updatedAt: nowMs());
    _changed();
  }

  void deleteAccount(String id, {bool deleteTransactions = false}) {
    final acc = accountById(id);
    if (acc == null) return;
    if (deleteTransactions) {
      data.transactions.removeWhere(
        (t) =>
            t.accountId == id ||
            t.fromAccountId == id ||
            t.toAccountId == id ||
            t.paymentParts.any((p) => p.accountId == id),
      );
      data.recurringPlans.removeWhere(
        (r) =>
            r.accountId == id || r.fromAccountId == id || r.toAccountId == id,
      );
      data.templates.removeWhere(
        (t) =>
            t.accountId == id || t.fromAccountId == id || t.toAccountId == id,
      );
    } else {
      for (var i = 0; i < data.transactions.length; i++) {
        final t = data.transactions[i];
        if (t.accountId == id ||
            t.fromAccountId == id ||
            t.toAccountId == id ||
            t.paymentParts.any((p) => p.accountId == id)) {
          final json = t.toJson();
          if (json['accountId'] == id) json['accountId'] = null;
          if (json['fromAccountId'] == id) json['fromAccountId'] = null;
          if (json['toAccountId'] == id) json['toAccountId'] = null;
          json['paymentParts'] = t.paymentParts
              .where((p) => p.accountId != id)
              .map((p) => p.toJson())
              .toList();
          data.transactions[i] = TransactionRecord.fromJson(json);
        }
      }
    }
    data.accounts.removeWhere((a) => a.id == id);
    // 依赖该账户的周期计划停用；分期计划归档，避免继续生成挂空账户的账单。
    for (var i = 0; i < data.recurringPlans.length; i++) {
      final r = data.recurringPlans[i];
      if (r.accountId == id || r.fromAccountId == id || r.toAccountId == id) {
        data.recurringPlans[i] = r.copyWith(
          isEnabled: false,
          updatedAt: nowMs(),
        );
      }
    }
    for (var i = 0; i < data.installmentPlans.length; i++) {
      final p = data.installmentPlans[i];
      if (p.accountId == id || p.settleAccountId == id) {
        final json = p.toJson();
        json['isArchived'] = true;
        json['updatedAt'] = nowMs();
        data.installmentPlans[i] = InstallmentPlan.fromJson(json);
      }
    }
    _changed();
  }

  void setAccountArchived(String id, bool archived) {
    final idx = data.accounts.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    data.accounts[idx] = data.accounts[idx].copyWith(
      isArchived: archived,
      updatedAt: nowMs(),
    );
    if (archived) {
      // 归档后该账户不应继续自动产生新账单。
      for (var i = 0; i < data.recurringPlans.length; i++) {
        final r = data.recurringPlans[i];
        if (r.accountId == id || r.fromAccountId == id || r.toAccountId == id) {
          data.recurringPlans[i] = r.copyWith(
            isEnabled: false,
            updatedAt: nowMs(),
          );
        }
      }
      for (var i = 0; i < data.installmentPlans.length; i++) {
        final p = data.installmentPlans[i];
        if (!p.isArchived && (p.accountId == id || p.settleAccountId == id)) {
          final json = p.toJson();
          json['isArchived'] = true;
          json['updatedAt'] = nowMs();
          data.installmentPlans[i] = InstallmentPlan.fromJson(json);
        }
      }
    }
    _changed();
  }

  void setAccountHidden(String id, bool hidden) {
    final idx = data.accounts.indexWhere((a) => a.id == id);
    if (idx < 0) return;
    data.accounts[idx] = data.accounts[idx].copyWith(
      isHidden: hidden,
      updatedAt: nowMs(),
    );
    _changed();
  }

  // ---------------------------------------------------------------------------
  // 分类 CRUD
  // ---------------------------------------------------------------------------

  Category addCategory({
    required String name,
    required TxType type,
    String? parentId,
    String icon = 'category',
    int color = 0xFF607D8B,
    String? bookId,
  }) {
    final ts = nowMs();
    final cat = Category(
      id: newId(),
      bookId: bookId ?? currentBookId,
      parentId: parentId,
      name: name.trim().isEmpty ? '未命名分类' : name.trim(),
      type: type,
      icon: icon,
      color: color,
      sortOrder: data.categories
          .where((c) => c.bookId == (bookId ?? currentBookId))
          .length,
      createdAt: ts,
      updatedAt: ts,
    );
    data.categories.add(cat);
    _changed();
    return cat;
  }

  void updateCategory(Category category) {
    final idx = data.categories.indexWhere((c) => c.id == category.id);
    if (idx < 0) return;
    data.categories[idx] = category.copyWith(updatedAt: nowMs());
    _changed();
  }

  void deleteCategory(String id, {String? migrateToId}) {
    final cat = categoryById(id);
    if (cat == null) return;
    final requested = migrateToId == null ? null : categoryById(migrateToId);
    final target =
        requested != null &&
            requested.id != id &&
            requested.bookId == cat.bookId &&
            requested.type == cat.type &&
            !requested.isArchived &&
            (cat.parentId == null
                ? requested.parentId == null
                : requested.parentId == cat.parentId)
        ? requested
        : null;

    for (var i = 0; i < data.transactions.length; i++) {
      final t = data.transactions[i];
      if (t.categoryId != id && t.subCategoryId != id) continue;
      final json = t.toJson();
      if (cat.parentId == null) {
        final sub = t.subCategoryId == null
            ? null
            : categoryById(t.subCategoryId);
        if (t.subCategoryId == id) json['subCategoryId'] = null;
        if (sub != null && sub.id != id && sub.parentId == id) {
          if (target != null) {
            // 二级分类挂到新的一级分类下，账单保持两级结构。
            json['categoryId'] = target.id;
            json['subCategoryId'] = sub.id;
          } else {
            // 二级分类升为一级，账单也随之落到一级分类。
            json['categoryId'] = sub.id;
            json['subCategoryId'] = null;
          }
        } else if (t.categoryId == id) {
          json['categoryId'] = target?.id;
        }
      } else {
        if (t.subCategoryId == id) {
          if (target != null) {
            json['categoryId'] = target.parentId;
            json['subCategoryId'] = target.id;
          } else {
            json['categoryId'] = cat.parentId;
            json['subCategoryId'] = null;
          }
        }
        if (t.categoryId == id) {
          // 容错：历史数据把二级分类 id 存进了 categoryId。
          if (t.subCategoryId != null && t.subCategoryId != id) {
            json['categoryId'] = cat.parentId;
          } else if (target != null) {
            json['categoryId'] = target.parentId;
            json['subCategoryId'] = target.id;
          } else {
            json['categoryId'] = cat.parentId;
            json['subCategoryId'] = null;
          }
        }
      }
      data.transactions[i] = TransactionRecord.fromJson(json);
    }
    if (cat.parentId == null) {
      // 子分类迁移到新的一级父分类，或升为一级分类。
      for (var i = 0; i < data.categories.length; i++) {
        final c = data.categories[i];
        if (c.parentId == id) {
          data.categories[i] = c.copyWith(
            parentId: target?.id,
            clearParent: target == null,
            updatedAt: nowMs(),
          );
        }
      }
    }
    data.categories.removeWhere((c) => c.id == id);
    data.budgets.removeWhere((b) => b.categoryId == id);
    data.templates.removeWhere(
      (t) => t.categoryId == id || t.subCategoryId == id,
    );
    // 依赖已删除分类的周期计划自动停用，避免继续生成无分类账单。
    for (var i = 0; i < data.recurringPlans.length; i++) {
      final p = data.recurringPlans[i];
      if (p.categoryId == id || p.subCategoryId == id) {
        data.recurringPlans[i] = p.copyWith(
          isEnabled: false,
          updatedAt: nowMs(),
        );
      }
    }
    // 分期计划的分类是可选字段，清除失效引用即可。
    for (var i = 0; i < data.installmentPlans.length; i++) {
      final p = data.installmentPlans[i];
      if (p.categoryId == id) {
        final json = p.toJson();
        json['categoryId'] = null;
        json['updatedAt'] = nowMs();
        data.installmentPlans[i] = InstallmentPlan.fromJson(json);
      }
    }
    _changed();
  }

  // ---------------------------------------------------------------------------
  // 交易 CRUD
  // ---------------------------------------------------------------------------

  /// 重复导入判定的指纹：同一账本、同类型、同金额、同币种、同一天、同账户、同备注。
  static String transactionFingerprint(TransactionRecord t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t.dateMs);
    final day =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    String norm(String? s) =>
        (s ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final accounts = t.type == TxType.transfer
        ? '${t.fromAccountId ?? ''}>${t.toAccountId ?? ''}'
        : (t.accountId ?? '');
    final tags = [...t.tags]..sort();
    return [
      t.bookId,
      t.type.name,
      t.amountCents,
      t.currency,
      day,
      accounts,
      norm(t.note),
      norm(t.merchant),
      t.discountCents,
      t.feeCents,
      tags.join(','),
    ].join('|');
  }

  /// 返回 live 交易中与 candidate 指纹相同的已存在账单。
  List<TransactionRecord> findDuplicateTransactions(
    TransactionRecord candidate,
  ) {
    final fp = transactionFingerprint(candidate);
    return liveTransactions
        .where((t) => transactionFingerprint(t) == fp)
        .toList();
  }

  bool hasDuplicateTransaction(TransactionRecord candidate) =>
      findDuplicateTransactions(candidate).isNotEmpty;

  void addTransaction(TransactionRecord tx) {
    data.transactions.add(tx);
    _changed();
  }

  void updateTransaction(TransactionRecord tx) {
    final idx = indexOfTransaction(tx.id);
    if (idx < 0) return;
    data.transactions[idx] = tx.copyWith(updatedAt: nowMs());
    _changed();
  }

  void deleteTransaction(String id) {
    final idx = indexOfTransaction(id);
    if (idx < 0) return;
    final tx = data.transactions[idx];
    data.transactions[idx] = tx.copyWith(
      updatedAt: nowMs(),
      deletedAt: nowMs(),
    );
    // 如果是被退款/报销关联的原账单，保留子记录会变成孤立记录；这里同时软删除子记录
    for (var i = 0; i < data.transactions.length; i++) {
      final t = data.transactions[i];
      if (t.linkedTransactionId == id && t.deletedAt == null) {
        data.transactions[i] = t.copyWith(
          updatedAt: nowMs(),
          deletedAt: nowMs(),
        );
      }
    }
    _changed();
  }

  void restoreTransaction(String id) {
    final idx = indexOfTransaction(id);
    if (idx < 0) return;
    data.transactions[idx] = data.transactions[idx].copyWith(
      updatedAt: nowMs(),
      clearDeletedAt: true,
    );
    _changed();
  }

  // ---------------------------------------------------------------------------
  // 模板 CRUD
  // ---------------------------------------------------------------------------

  Template addTemplate({
    required String name,
    TxType type = TxType.expense,
    int amountCents = 0,
    String? currency,
    String? accountId,
    String? fromAccountId,
    String? toAccountId,
    String? categoryId,
    String? subCategoryId,
    String note = '',
    List<String> tags = const [],
    int discountCents = 0,
    bool noBudget = false,
    bool noCount = false,
    bool claim = false,
  }) {
    final ts = nowMs();
    final t = Template(
      id: newId(),
      bookId: currentBookId,
      name: name.trim().isEmpty ? '未命名模板' : name.trim(),
      type: type,
      amountCents: amountCents,
      currency: currency ?? currentBook.currency,
      accountId: accountId,
      fromAccountId: fromAccountId,
      toAccountId: toAccountId,
      categoryId: categoryId,
      subCategoryId: subCategoryId,
      note: note,
      tags: tags,
      discountCents: discountCents,
      noBudget: noBudget,
      noCount: noCount,
      claim: claim,
      createdAt: ts,
      updatedAt: ts,
    );
    data.templates.add(t);
    _changed();
    return t;
  }

  void updateTemplate(Template template) {
    final idx = data.templates.indexWhere((t) => t.id == template.id);
    if (idx < 0) return;
    data.templates[idx] = Template(
      id: template.id,
      bookId: template.bookId,
      name: template.name,
      type: template.type,
      amountCents: template.amountCents,
      currency: template.currency,
      accountId: template.accountId,
      fromAccountId: template.fromAccountId,
      toAccountId: template.toAccountId,
      categoryId: template.categoryId,
      subCategoryId: template.subCategoryId,
      note: template.note,
      tags: template.tags,
      discountCents: template.discountCents,
      noBudget: template.noBudget,
      noCount: template.noCount,
      claim: template.claim,
      createdAt: template.createdAt,
      updatedAt: nowMs(),
    );
    _changed();
  }

  void deleteTemplate(String id) {
    data.templates.removeWhere((t) => t.id == id);
    _changed();
  }

  List<Template> get templatesForCurrentBook {
    final list = data.templates
        .where((t) => t.bookId == currentBookId)
        .toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  TransactionRecord? instantiateTemplate(Template t) {
    if (t.bookId != currentBookId) return null;
    final ts = nowMs();
    final tx = TransactionRecord(
      id: newId(),
      bookId: currentBookId,
      type: t.type,
      amountCents: t.amountCents,
      currency: t.currency,
      exchangeRate: rateOf(t.currency, currentBook.currency),
      accountId: t.accountId,
      fromAccountId: t.fromAccountId,
      toAccountId: t.toAccountId,
      categoryId: t.categoryId,
      subCategoryId: t.subCategoryId,
      note: t.note,
      tags: [...t.tags],
      dateMs: ts,
      discountCents: t.discountCents,
      noBudget: t.noBudget,
      noCount: t.noCount,
      claimStatus: t.claim ? ClaimStatus.pending : ClaimStatus.none,
      source: 'template',
      createdAt: ts,
      updatedAt: ts,
    );
    addTransaction(tx);
    return tx;
  }

  // ---------------------------------------------------------------------------
  // 预算
  // ---------------------------------------------------------------------------

  List<CategoryBudget> get budgetsForCurrentBook {
    final list = data.budgets.where((b) => b.bookId == currentBookId).toList();
    list.sort((a, b) {
      if (a.categoryId == null && b.categoryId != null) return -1;
      if (a.categoryId != null && b.categoryId == null) return 1;
      return (categoryById(a.categoryId)?.sortOrder ?? 0).compareTo(
        categoryById(b.categoryId)?.sortOrder ?? 0,
      );
    });
    return list;
  }

  void setBudget({
    String? categoryId,
    required int amountCents,
    bool rollover = true,
  }) {
    final ts = nowMs();
    final idx = data.budgets.indexWhere(
      (b) => b.bookId == currentBookId && b.categoryId == categoryId,
    );
    if (idx >= 0) {
      data.budgets[idx] = CategoryBudget(
        id: data.budgets[idx].id,
        bookId: currentBookId,
        categoryId: categoryId,
        amountCents: amountCents,
        currency: currentBook.currency,
        rollover: rollover,
        createdAt: data.budgets[idx].createdAt,
        updatedAt: ts,
      );
    } else {
      data.budgets.add(
        CategoryBudget(
          id: newId(),
          bookId: currentBookId,
          categoryId: categoryId,
          amountCents: amountCents,
          currency: currentBook.currency,
          rollover: rollover,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
    }
    _changed();
  }

  void removeBudget(String id) {
    data.budgets.removeWhere((b) => b.id == id);
    _changed();
  }

  /// 本月已用预算（本位币分）
  int budgetSpentCents(
    CategoryBudget budget,
    DateTime month, {
    bool excludeHiddenAccounts = false,
  }) {
    final range = monthRange(month);
    final breakdown = categoryExpenseBreakdown(
      range.start,
      range.end,
      bookId: budget.bookId,
      excludeNoBudget: true,
      excludeHiddenAccounts: excludeHiddenAccounts,
    );
    if (budget.categoryId == null) {
      return breakdown.values.fold(0, (a, b) => a + b);
    }
    return breakdown[budget.categoryId] ?? 0;
  }

  /// 预算额度（含结转）。结转会把过去最多 12 个月的未用额度带入。
  int budgetEffectiveLimitCents(
    CategoryBudget budget,
    DateTime month, {
    bool excludeHiddenAccounts = false,
  }) {
    var limit = budget.amountCents;
    if (!budget.rollover) return limit;
    final created = DateTime.fromMillisecondsSinceEpoch(budget.createdAt);
    final createdMonth = DateTime(created.year, created.month, 1);
    for (var i = 1; i <= 12; i++) {
      final prev = DateTime(month.year, month.month - i, 1);
      // 预算创建之前的月份不参与结转
      if (prev.isBefore(createdMonth)) break;
      final spent = budgetSpentCents(
        budget,
        prev,
        excludeHiddenAccounts: excludeHiddenAccounts,
      );
      final leftover = budget.amountCents - spent;
      if (leftover > 0) limit += leftover;
    }
    return limit;
  }

  // ---------------------------------------------------------------------------
  // 设置 / 汇率
  // ---------------------------------------------------------------------------

  void setCurrencyRate(String currency, double rateToCny) {
    if (!rateToCny.isFinite || rateToCny <= 0) return;
    final code = currency.toUpperCase();
    data.currencyRatesToCny[code] = code == 'CNY' ? 1.0 : rateToCny;
    _changed();
  }

  /// 从免费在线接口获取最新汇率并写入 data.currencyRatesToCny。
  ///
  /// 主接口 open.er-api.com；失败后自动回退 frankfurter.dev。
  Future<ExchangeRateQuote> refreshCurrencyRates({
    ExchangeRateService? service,
  }) async {
    final quote = await (service ?? const ExchangeRateService()).fetchLatest();
    for (final e in quote.ratesToCny.entries) {
      if (!e.value.isFinite || e.value <= 0) continue;
      data.currencyRatesToCny[e.key] = e.key == 'CNY' ? 1.0 : e.value;
    }
    data.currencyRatesToCny['CNY'] = 1.0;
    await updateSettings(
      settings.copyWith(
        currencyRatesUpdatedAt: quote.updatedAt.millisecondsSinceEpoch,
        currencyRatesSource: quote.source,
      ),
    );
    _changed();
    return quote;
  }

  void resetCurrencyRates() {
    data.currencyRatesToCny
      ..clear()
      ..addAll(AppData.defaultRatesToCny);
    settings = settings.copyWith(
      currencyRatesUpdatedAt: 0,
      currencyRatesSource: '',
    );
    updateSettings(settings);
    _changed();
  }

  /// 仅替换整个数据（备份恢复用）
  void replaceData(AppData next) {
    data = next;
    if (data.currencyRatesToCny.isEmpty) {
      data.currencyRatesToCny.addAll(AppData.defaultRatesToCny);
    }
    if (data.books.isEmpty) {
      _seedInitialData();
    }
    if (!data.books.any((b) => b.id == currentBookId)) {
      final def = data.books.where((b) => b.isDefault).toList();
      currentBookId = def.isNotEmpty ? def.first.id : data.books.first.id;
      _prefs?.setString('current_book_id', currentBookId);
    }
    _changed();
  }
}
