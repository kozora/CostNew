part of 'app_state.dart';

extension AppStateSmart on AppState {
  String _todayKey() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  int get aiRemainingToday {
    final today = _todayKey();
    if (aiUsageDate != today) return settings.aiDailyLimit;
    final r = settings.aiDailyLimit - aiUsageCount;
    return r < 0 ? 0 : r;
  }

  int get aiUsedToday {
    final today = _todayKey();
    return aiUsageDate == today ? aiUsageCount : 0;
  }

  bool get canUseAiNow =>
      settings.proUnlocked &&
      settings.useAiMatching &&
      aiApiKey.trim().isNotEmpty &&
      aiRemainingToday > 0;

  bool consumeAiQuota() {
    final today = _todayKey();
    if (aiUsageDate != today) {
      aiUsageDate = today;
      aiUsageCount = 0;
    }
    if (aiUsageCount >= settings.aiDailyLimit) return false;
    aiUsageCount++;
    try {
      _prefs?.setString('ai_usage_date', aiUsageDate);
      _prefs?.setInt('ai_usage_count', aiUsageCount);
    } catch (_) {}
    notify();
    return true;
  }

  void resetAiUsage() {
    aiUsageDate = _todayKey();
    aiUsageCount = 0;
    try {
      _prefs?.setString('ai_usage_date', aiUsageDate);
      _prefs?.setInt('ai_usage_count', aiUsageCount);
    } catch (_) {}
    notify();
  }

  // ---------------------------------------------------------------------------
  // 学习映射
  // ---------------------------------------------------------------------------

  List<LearnedMapping> get learnedMappingsForCurrentBook {
    final list = data.learnedMappings
        .where((m) => m.bookId == currentBookId)
        .toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  String? lookupMapping(String kind, String sourceText, {String? bookId}) {
    final key = sourceText.trim().toLowerCase();
    if (key.isEmpty) return null;
    final bId = bookId ?? currentBookId;
    final found = _firstWhereOrNull(
      data.learnedMappings,
      (m) =>
          m.kind == kind &&
          m.bookId == bId &&
          m.sourceText.trim().toLowerCase() == key,
    );
    return found?.targetId;
  }

  void learnSmartMapping({
    String? sourceText,
    String? categoryId,
    String? accountText,
    String? accountId,
  }) {
    final ts = nowMs();
    void upsert(String kind, String source, String target) {
      final s = source.trim();
      if (s.isEmpty || s.length > 100) return;
      final idx = data.learnedMappings.indexWhere(
        (m) =>
            m.kind == kind &&
            m.bookId == currentBookId &&
            m.sourceText.trim().toLowerCase() == s.toLowerCase(),
      );
      if (idx >= 0) {
        final old = data.learnedMappings[idx];
        data.learnedMappings[idx] = LearnedMapping(
          kind: kind,
          bookId: currentBookId,
          sourceText: old.sourceText,
          targetId: target,
          hitCount: old.hitCount + 1,
          updatedAt: ts,
        );
      } else {
        data.learnedMappings.add(
          LearnedMapping(
            kind: kind,
            bookId: currentBookId,
            sourceText: s,
            targetId: target,
            hitCount: 1,
            updatedAt: ts,
          ),
        );
      }
    }

    if (sourceText != null && categoryId != null) {
      upsert('category', sourceText, categoryId);
    }
    if (accountText != null && accountId != null) {
      upsert('account', _cleanPaymentText(accountText), accountId);
    }
    _changed();
  }

  void removeLearnedMapping(String kind, String bookId, String sourceText) {
    data.learnedMappings.removeWhere(
      (m) =>
          m.kind == kind &&
          m.bookId == bookId &&
          m.sourceText.toLowerCase() == sourceText.toLowerCase(),
    );
    _changed();
  }

  void clearLearnedMappings() {
    data.learnedMappings.removeWhere((m) => m.bookId == currentBookId);
    _changed();
  }

  // ---------------------------------------------------------------------------
  // 支付方式文本解析 / 账户自动匹配
  // ---------------------------------------------------------------------------

  String _cleanPaymentText(String raw) {
    var s = raw.trim();
    s = s.replaceAll(
      RegExp(r'^(付款方式|支付方式|扣款方式|支付账户|付款账户|收款方式|交易方式)[：:\s]*'),
      '',
    );
    s = s.replaceAll(RegExp(r'[>›→]+\s*$'), '');
    s = s.replaceAll(RegExp(r'^(使用|通过)\s*'), '');
    return s.trim();
  }

  Account? matchAccountForPayment({
    required String paymentText,
    String? bookId,
  }) {
    final bId = bookId ?? currentBookId;
    final raw = paymentText.trim();
    if (raw.isEmpty) return null;
    final cleaned = _cleanPaymentText(raw);
    if (cleaned.isEmpty) return null;
    // 与手动选择账户保持一致：归档账户及未开启显示时的隐藏账户不参与自动匹配。
    final accounts = accountsSelectable(bookId: bId);
    if (accounts.isEmpty) return null;

    // 1. 学习映射优先
    for (final key in [cleaned, raw]) {
      final learnedId = lookupMapping('account', key, bookId: bId);
      if (learnedId != null) {
        final acc = _firstWhereOrNull(accounts, (a) => a.id == learnedId);
        if (acc != null) return acc;
      }
    }

    // 2. 银行卡尾号匹配：括号 4 位 / 尾号 4-19 位 / ****1234
    final tails = <String>[];
    final patterns = [
      RegExp(r'[（(]\s*(\d{4})\s*[)）]'),
      RegExp(r'尾号\s*(\d{4,19})'),
      RegExp(r'[*＊]{2,}(\d{4})'),
    ];
    for (final re in patterns) {
      for (final m in re.allMatches(cleaned)) {
        var t = m.group(1)!;
        if (t.length > 4) t = t.substring(t.length - 4);
        if (!tails.contains(t)) tails.add(t);
      }
    }
    for (final tail in tails) {
      final candidates = accounts
          .where((a) => a.cardTail == tail || a.name.contains(tail))
          .toList();
      if (candidates.length == 1) return candidates.first;
      if (candidates.length > 1) return null; // 尾号重复，不静默选择
    }

    // 3. 账户名称与文本互相包含
    final direct = accounts
        .where(
          (a) =>
              a.name.isNotEmpty &&
              (a.name == cleaned ||
                  cleaned.contains(a.name) ||
                  a.name.contains(cleaned)),
        )
        .toList();
    if (direct.isNotEmpty) {
      final exact = direct.where((a) => a.name == cleaned).toList();
      if (exact.length == 1) return exact.first;
      if (direct.length == 1) return direct.first;
      // 取名称最长的唯一项；若仍有多个相同长度则放弃自动选择
      direct.sort((a, b) => b.name.length.compareTo(a.name.length));
      if (direct.first.name.length > direct[1].name.length) return direct.first;
      return null;
    }

    // 4. 支付方式关键词 -> 账户名称包含匹配
    const keywords = [
      '余额宝',
      '零钱通',
      '微信零钱',
      '支付宝余额',
      '蚂蚁花呗',
      '花呗',
      '京东白条',
      '白条',
      '信用卡',
      '储蓄卡',
      '银行卡',
      '云闪付',
      '支付宝',
      '微信',
      '现金',
      '余额',
      '零钱',
      '招商银行',
      '工商银行',
      '建设银行',
      '农业银行',
      '中国银行',
      '交通银行',
      '邮储银行',
      '浦发银行',
      '中信银行',
      '民生银行',
      '兴业银行',
      '平安银行',
      '光大银行',
      '华夏银行',
      '广发银行',
      '北京银行',
      '上海银行',
      '宁波银行',
    ];
    for (final kw in keywords) {
      if (!cleaned.contains(kw)) continue;
      final cand = accounts.where((a) => a.name.contains(kw)).toList();
      if (cand.length == 1) return cand.first;
      if (cand.length > 1) return null;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // 分类推荐
  // ---------------------------------------------------------------------------

  ({Category? top, Category? sub}) _topSubOf(Category c) {
    if (c.parentId == null) return (top: c, sub: null);
    final parent = categoryById(c.parentId);
    if (parent == null) return (top: c, sub: null);
    return (top: parent, sub: c);
  }

  ({Category? top, Category? sub}) resolveCategoryMatch({
    required String text,
    required TxType type,
    String? bookId,
  }) {
    if (type == TxType.transfer) return (top: null, sub: null);
    final bId = bookId ?? currentBookId;
    final clean = text.trim();
    if (clean.isEmpty) return (top: null, sub: null);
    final lower = clean.toLowerCase();

    // 1. 学习映射（以完整标题/商户名为 key）
    final learnedId = lookupMapping('category', clean, bookId: bId);
    if (learnedId != null) {
      final c = categoryById(learnedId);
      if (c != null && c.bookId == bId && c.type == type && !c.isArchived) {
        return _topSubOf(c);
      }
    }

    final cats =
        data.categories
            .where((c) => c.bookId == bId && c.type == type && !c.isArchived)
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    // 2. 分类名称直接出现（长名称优先，优先二级）
    final sorted = [...cats]
      ..sort((a, b) => b.name.length.compareTo(a.name.length));
    for (final c in sorted) {
      if (c.name.length < 2) continue;
      if (!lower.contains(c.name.toLowerCase())) continue;
      if (c.parentId != null) {
        return _topSubOf(c);
      }
      if (!settings.onlySubCategory) return (top: c, sub: null);
    }

    // 3. 关键词映射
    final map = type == TxType.income
        ? kIncomeCategoryKeywords
        : kCategoryKeywords;
    for (final entry in map.entries) {
      for (final kw in entry.value) {
        if (!lower.contains(kw.toLowerCase())) continue;
        final top = _firstWhereOrNull(
          cats.where((c) => c.parentId == null),
          (c) => c.name == entry.key,
        );
        if (top == null) continue;
        final sub = _firstWhereOrNull(
          cats.where((c) => c.parentId == top.id),
          (c) => c.name.length >= 2 && lower.contains(c.name.toLowerCase()),
        );
        if (settings.onlySubCategory) {
          if (sub != null) return (top: top, sub: sub);
          continue;
        }
        if (settings.preferSubCategory && sub != null) {
          return (top: top, sub: sub);
        }
        return (top: top, sub: null);
      }
    }

    if (settings.onlySubCategory) return (top: null, sub: null);
    final other = _firstWhereOrNull(
      cats.where((c) => c.parentId == null),
      (c) => c.name == '其他',
    );
    return (top: other, sub: null);
  }
}
