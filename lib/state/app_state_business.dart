part of 'app_state.dart';

T? _firstWhereOrNull<T>(Iterable<T> list, bool Function(T) test) {
  for (final item in list) {
    if (test(item)) return item;
  }
  return null;
}

extension AppStateBusiness on AppState {
  // ---------------------------------------------------------------------------
  // 退款
  // ---------------------------------------------------------------------------

  List<TransactionRecord> refundsFor(String txId) {
    final list = liveTransactions
        .where((t) => t.source == 'refund' && t.linkedTransactionId == txId)
        .toList();
    list.sort((a, b) => a.dateMs.compareTo(b.dateMs));
    return list;
  }

  int refundedCentsFor(String txId) {
    final orig = transactionById(txId);
    if (orig == null) return 0;
    var total = 0;
    for (final r in refundsFor(txId)) {
      total += r.currency == orig.currency
          ? r.amountCents
          : convertCents(r.amountCents, r.currency, orig.currency);
    }
    return total;
  }

  int remainingRefundableCents(TransactionRecord tx) {
    if (tx.type != TxType.expense) return 0;
    final refunded = refundedCentsFor(tx.id);
    final paid = txPaidCents(tx);
    final remain = paid - refunded;
    return remain < 0 ? 0 : remain;
  }

  Category? _incomeCategoryNamed(String bookId, String name) =>
      _firstWhereOrNull(
        data.categories.where(
          (c) =>
              c.bookId == bookId &&
              c.type == TxType.income &&
              c.parentId == null &&
              !c.isArchived,
        ),
        (c) => c.name == name,
      );

  TransactionRecord addRefund({
    required String originalId,
    required int amountCents,
    required String accountId,
    required int dateMs,
    String note = '',
  }) {
    final original = transactionById(originalId);
    if (original == null || original.deletedAt != null) {
      throw ArgumentError('原账单不存在或已删除');
    }
    if (original.type != TxType.expense) {
      throw ArgumentError('只能对支出账单退款');
    }
    if (amountCents <= 0) throw ArgumentError('退款金额必须大于 0');
    final remaining = remainingRefundableCents(original);
    if (amountCents > remaining) {
      throw ArgumentError(
        '退款金额不能超过可退金额 ${formatMoney(remaining, currency: original.currency)}',
      );
    }
    if (dateMs < original.dateMs) {
      throw ArgumentError('退款时间不能早于原账单时间');
    }
    final acc = accountById(accountId);
    if (acc == null) throw ArgumentError('请选择退款入账账户');
    final ts = nowMs();
    final refundCat = _incomeCategoryNamed(original.bookId, '退款');
    final refund = TransactionRecord(
      id: newId(),
      bookId: original.bookId,
      type: TxType.income,
      amountCents: amountCents,
      currency: original.currency,
      exchangeRate:
          original.exchangeRate ??
          rateOf(
            original.currency,
            (bookById(original.bookId) ?? currentBook).currency,
          ),
      accountId: accountId,
      categoryId: refundCat?.id,
      note: note.trim().isEmpty
          ? '退款：${original.note.isEmpty ? '消费退款' : original.note}'
          : note.trim(),
      dateMs: dateMs,
      source: 'refund',
      linkedTransactionId: originalId,
      createdAt: ts,
      updatedAt: ts,
    );
    addTransaction(refund);
    return refund;
  }

  void cancelRefunds(String originalId) {
    data.transactions.removeWhere(
      (t) => t.source == 'refund' && t.linkedTransactionId == originalId,
    );
    _changed();
  }

  // ---------------------------------------------------------------------------
  // 报销
  // ---------------------------------------------------------------------------

  List<TransactionRecord> reimbursementsFor(String txId) {
    final list = liveTransactions
        .where(
          (t) => t.source == 'reimbursement' && t.linkedTransactionId == txId,
        )
        .toList();
    list.sort((a, b) => a.dateMs.compareTo(b.dateMs));
    return list;
  }

  int reimbursedCentsFor(String txId) {
    final orig = transactionById(txId);
    if (orig == null) return 0;
    var total = 0;
    for (final r in reimbursementsFor(txId)) {
      total += r.currency == orig.currency
          ? r.amountCents
          : convertCents(r.amountCents, r.currency, orig.currency);
    }
    return total;
  }

  void setClaimPending(String txId, bool pending) {
    final tx = transactionById(txId);
    if (tx == null || tx.deletedAt != null) return;
    if (tx.type != TxType.expense) return;
    if (reimbursementsFor(txId).isNotEmpty) return;
    updateTransaction(
      tx.copyWith(
        claimStatus: pending ? ClaimStatus.pending : ClaimStatus.none,
        claimAmountCents: 0,
      ),
    );
  }

  TransactionRecord addReimbursement({
    required String originalId,
    required int amountCents,
    required String accountId,
    required int dateMs,
    String note = '',
  }) {
    final original = transactionById(originalId);
    if (original == null || original.deletedAt != null) {
      throw ArgumentError('原账单不存在或已删除');
    }
    if (original.type != TxType.expense) {
      throw ArgumentError('只能对支出账单报销');
    }
    if (amountCents <= 0) throw ArgumentError('报销金额必须大于 0');
    final remaining = original.amountCents - reimbursedCentsFor(originalId);
    if (remaining <= 0) throw ArgumentError('该账单已全额报销');
    if (amountCents > remaining) {
      throw ArgumentError(
        '报销金额不能超过剩余可报销金额 ${formatMoney(remaining, currency: original.currency)}',
      );
    }
    if (dateMs < original.dateMs) throw ArgumentError('报销时间不能早于原始账单时间');
    final acc = accountById(accountId);
    if (acc == null) throw ArgumentError('请选择报销入账账户');
    final ts = nowMs();
    final claimCat = _incomeCategoryNamed(original.bookId, '报销');
    final claim = TransactionRecord(
      id: newId(),
      bookId: original.bookId,
      type: TxType.income,
      amountCents: amountCents,
      currency: original.currency,
      exchangeRate:
          original.exchangeRate ??
          rateOf(
            original.currency,
            (bookById(original.bookId) ?? currentBook).currency,
          ),
      accountId: accountId,
      categoryId: claimCat?.id,
      note: note.trim().isEmpty
          ? '报销：${original.note.isEmpty ? '费用报销' : original.note}'
          : note.trim(),
      dateMs: dateMs,
      source: 'reimbursement',
      linkedTransactionId: originalId,
      createdAt: ts,
      updatedAt: ts,
    );
    data.transactions.add(claim);
    final total = reimbursedCentsFor(originalId);
    final status = total >= original.amountCents
        ? ClaimStatus.done
        : ClaimStatus.pending;
    final idx = indexOfTransaction(originalId);
    if (idx >= 0) {
      data.transactions[idx] = original.copyWith(
        claimStatus: status,
        claimAmountCents: total,
        claimAccountId: accountId,
        claimDateMs: dateMs,
        claimNote: note,
        updatedAt: ts,
      );
    }
    _changed();
    return claim;
  }

  void cancelReimbursements(String originalId) {
    final orig = transactionById(originalId);
    data.transactions.removeWhere(
      (t) => t.source == 'reimbursement' && t.linkedTransactionId == originalId,
    );
    if (orig != null) {
      final json = orig.toJson();
      json['claimStatus'] =
          (orig.claimStatus == ClaimStatus.none
                  ? ClaimStatus.none
                  : ClaimStatus.pending)
              .name;
      json['claimAmountCents'] = 0;
      json['claimAccountId'] = null;
      json['claimDateMs'] = null;
      json['claimNote'] = null;
      json['updatedAt'] = nowMs();
      final idx = indexOfTransaction(originalId);
      if (idx >= 0) data.transactions[idx] = TransactionRecord.fromJson(json);
    }
    _changed();
  }

  // ---------------------------------------------------------------------------
  // 分期
  // ---------------------------------------------------------------------------

  List<InstallmentPlan> get activeInstallmentPlans {
    final list = data.installmentPlans
        .where((p) => p.bookId == currentBookId && !p.isArchived)
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<InstallmentPeriod> periodsForPlan(String planId) {
    final list = data.installmentPeriods
        .where((p) => p.planId == planId)
        .toList();
    list.sort((a, b) => a.periodNo.compareTo(b.periodNo));
    return list;
  }

  InstallmentPlan createInstallmentPlan({
    required String name,
    required InstallmentType type,
    required String accountId,
    String? settleAccountId,
    String? categoryId,
    required int principalCents,
    required int totalPeriods,
    double annualRate = 0,
    int feeTotalCents = 0,
    required int startDateMs,
    int billingDay = 1,
    String note = '',
  }) {
    final acc = accountById(accountId);
    if (acc == null) throw ArgumentError('请选择分期账户');
    if (principalCents <= 0) throw ArgumentError('分期本金必须大于 0');
    if (totalPeriods <= 0) throw ArgumentError('分期期数必须大于 0');
    if (!annualRate.isFinite || annualRate < 0) {
      throw ArgumentError('年化利率必须为非负数');
    }
    if (feeTotalCents < 0) throw ArgumentError('总手续费不能为负');
    if (type == InstallmentType.bill) {
      if (settleAccountId == null || settleAccountId.isEmpty) {
        throw ArgumentError('账单分期需要选择还款账户');
      }
      if (accountById(settleAccountId) == null) throw ArgumentError('还款账户不存在');
      if (settleAccountId == accountId) {
        throw ArgumentError('还款账户不能与信用账户相同');
      }
    }
    final ts = nowMs();
    final plan = InstallmentPlan(
      id: newId(),
      bookId: currentBookId,
      name: name.trim().isEmpty ? '${type.label}计划' : name.trim(),
      type: type,
      accountId: accountId,
      settleAccountId: settleAccountId,
      categoryId: categoryId,
      principalCents: principalCents,
      totalPeriods: totalPeriods,
      annualRate: annualRate,
      feeTotalCents: feeTotalCents,
      startDateMs: startDateMs,
      billingDay: billingDay,
      note: note.trim(),
      createdAt: ts,
      updatedAt: ts,
    );
    data.installmentPlans.add(plan);
    data.installmentPeriods.addAll(
      buildInstallmentPeriods(plan, idGenerator: newId),
    );
    _processDueInstallments();
    _changed();
    return plan;
  }

  /// 生成某期对应的账单（可能是一笔或两笔：本金转账+利息支出）
  List<TransactionRecord> _createInstallmentTransactions(
    InstallmentPlan plan,
    InstallmentPeriod period,
  ) {
    final book = bookById(plan.bookId) ?? currentBook;
    final ts = nowMs();
    final created = <TransactionRecord>[];
    if (plan.type == InstallmentType.consumer) {
      final noteText = plan.note.isEmpty
          ? '${plan.name} 第${period.periodNo}/${plan.totalPeriods}期'
          : '${plan.note} · ${plan.name} 第${period.periodNo}/${plan.totalPeriods}期';
      final tx = TransactionRecord(
        id: newId(),
        bookId: plan.bookId,
        type: TxType.expense,
        amountCents: period.amountCents,
        currency: book.currency,
        exchangeRate: 1.0,
        accountId: plan.accountId,
        categoryId: plan.categoryId,
        note: noteText,
        dateMs: period.dueDateMs,
        source: 'installment',
        installmentPlanId: plan.id,
        installmentPeriodNo: period.periodNo,
        createdAt: ts,
        updatedAt: ts,
      );
      data.transactions.add(tx);
      created.add(tx);
    } else {
      final baseNote = '${plan.name} 第${period.periodNo}/${plan.totalPeriods}期';
      final transfer = TransactionRecord(
        id: newId(),
        bookId: plan.bookId,
        type: TxType.transfer,
        amountCents: period.principalPartCents,
        currency: book.currency,
        exchangeRate: 1.0,
        fromAccountId: plan.settleAccountId,
        toAccountId: plan.accountId,
        note: plan.note.isEmpty ? baseNote : '${plan.note} · $baseNote',
        dateMs: period.dueDateMs,
        source: 'installment',
        installmentPlanId: plan.id,
        installmentPeriodNo: period.periodNo,
        createdAt: ts,
        updatedAt: ts,
      );
      data.transactions.add(transfer);
      created.add(transfer);
      if (period.interestPartCents > 0) {
        final interest = TransactionRecord(
          id: newId(),
          bookId: plan.bookId,
          type: TxType.expense,
          amountCents: period.interestPartCents,
          currency: book.currency,
          exchangeRate: 1.0,
          accountId: plan.settleAccountId,
          categoryId: plan.categoryId,
          note: '$baseNote 利息',
          dateMs: period.dueDateMs,
          source: 'installment',
          installmentPlanId: plan.id,
          installmentPeriodNo: period.periodNo,
          createdAt: ts,
          updatedAt: ts,
        );
        data.transactions.add(interest);
        created.add(interest);
      }
    }
    return created;
  }

  bool _processDueInstallments() {
    final now = nowMs();
    var changed = false;
    for (var i = 0; i < data.installmentPeriods.length; i++) {
      final period = data.installmentPeriods[i];
      if (period.isPosted || period.dueDateMs > now) continue;
      final plan = _firstWhereOrNull(
        data.installmentPlans,
        (p) => p.id == period.planId,
      );
      if (plan == null || plan.isArchived) continue;
      final credit = accountById(plan.accountId);
      if (credit == null || credit.bookId != plan.bookId || credit.isArchived) {
        continue;
      }
      if (plan.type == InstallmentType.bill) {
        final settle = accountById(plan.settleAccountId);
        if (settle == null ||
            settle.bookId != plan.bookId ||
            settle.isArchived ||
            settle.id == credit.id) {
          continue;
        }
      }
      final created = _createInstallmentTransactions(plan, period);
      data.installmentPeriods[i] = period.copyWith(
        isPosted: true,
        transactionId: created.isNotEmpty ? created.first.id : null,
      );
      changed = true;
    }
    if (changed) _changed();
    return changed;
  }

  void postInstallmentPeriod(String planId, String periodId) {
    final plan = _firstWhereOrNull(
      data.installmentPlans,
      (p) => p.id == planId,
    );
    if (plan == null) throw ArgumentError('分期计划不存在');
    final idx = data.installmentPeriods.indexWhere((p) => p.id == periodId);
    if (idx < 0) throw ArgumentError('分期期数不存在');
    final period = data.installmentPeriods[idx];
    if (period.planId != planId) throw ArgumentError('分期期数与计划不匹配');
    if (plan.isArchived) {
      throw ArgumentError('已归档的分期计划不能入账，请先取消归档');
    }
    if (period.isPosted) return;
    final credit = accountById(plan.accountId);
    if (credit == null || credit.bookId != plan.bookId) {
      throw ArgumentError('分期信用账户不存在，请删除该计划');
    }
    if (credit.isArchived) {
      throw ArgumentError('信用账户已归档，不能入账');
    }
    if (plan.type == InstallmentType.bill) {
      final settle = accountById(plan.settleAccountId);
      if (settle == null || settle.bookId != plan.bookId) {
        throw ArgumentError('账单分期缺少有效的还款账户');
      }
      if (settle.isArchived) {
        throw ArgumentError('还款账户已归档，不能入账');
      }
      if (settle.id == credit.id) {
        throw ArgumentError('还款账户不能与信用账户相同');
      }
    }
    final created = _createInstallmentTransactions(plan, period);
    data.installmentPeriods[idx] = period.copyWith(
      isPosted: true,
      transactionId: created.isNotEmpty ? created.first.id : null,
    );
    _changed();
  }

  void postNextInstallmentPeriod(String planId) {
    final periods = periodsForPlan(planId).where((p) => !p.isPosted).toList();
    if (periods.isEmpty) return;
    postInstallmentPeriod(planId, periods.first.id);
  }

  void archiveInstallmentPlan(String planId, bool archived) {
    final idx = data.installmentPlans.indexWhere((p) => p.id == planId);
    if (idx < 0) return;
    final p = data.installmentPlans[idx];
    data.installmentPlans[idx] = InstallmentPlan(
      id: p.id,
      bookId: p.bookId,
      name: p.name,
      type: p.type,
      accountId: p.accountId,
      settleAccountId: p.settleAccountId,
      categoryId: p.categoryId,
      principalCents: p.principalCents,
      totalPeriods: p.totalPeriods,
      annualRate: p.annualRate,
      feeTotalCents: p.feeTotalCents,
      startDateMs: p.startDateMs,
      billingDay: p.billingDay,
      note: p.note,
      isArchived: archived,
      createdAt: p.createdAt,
      updatedAt: nowMs(),
    );
    _changed();
  }

  void deleteInstallmentPlan(String planId, {bool deleteTransactions = true}) {
    if (deleteTransactions) {
      data.transactions.removeWhere((t) => t.installmentPlanId == planId);
    } else {
      // 保留已生成账单，仅解除关联
      for (var i = 0; i < data.transactions.length; i++) {
        final t = data.transactions[i];
        if (t.installmentPlanId == planId) {
          final json = t.toJson();
          json['installmentPlanId'] = null;
          json['installmentPeriodNo'] = null;
          data.transactions[i] = TransactionRecord.fromJson(json);
        }
      }
    }
    data.installmentPeriods.removeWhere((p) => p.planId == planId);
    data.installmentPlans.removeWhere((p) => p.id == planId);
    _changed();
  }

  // ---------------------------------------------------------------------------
  // 周期入账
  // ---------------------------------------------------------------------------

  List<RecurringPlan> get recurringPlansForCurrentBook {
    final list = data.recurringPlans
        .where((r) => r.bookId == currentBookId)
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  RecurringPlan createRecurringPlan({
    required String name,
    required TxType type,
    required int amountCents,
    String? currency,
    String? accountId,
    String? fromAccountId,
    String? toAccountId,
    String? categoryId,
    String? subCategoryId,
    String note = '',
    List<String> tags = const [],
    int discountCents = 0,
    int feeCents = 0,
    bool noBudget = false,
    bool noCount = false,
    required Frequency frequency,
    int interval = 1,
    required DateTime startDate,
    DateTime? endDate,
    int hour = 8,
    int minute = 0,
  }) {
    if (amountCents <= 0) throw ArgumentError('金额必须大于 0');
    if (discountCents < 0) throw ArgumentError('优惠金额不能为负');
    if (feeCents < 0) throw ArgumentError('手续费不能为负');
    if (type == TxType.expense && discountCents > amountCents) {
      throw ArgumentError('优惠金额不能超过支出金额');
    }
    if (type == TxType.transfer) {
      if (fromAccountId == null ||
          toAccountId == null ||
          accountById(fromAccountId) == null ||
          accountById(toAccountId) == null) {
        throw ArgumentError('请选择有效的转出与转入账户');
      }
      if (fromAccountId == toAccountId) {
        throw ArgumentError('转出账户与转入账户不能相同');
      }
    } else {
      if (accountId == null || accountById(accountId) == null) {
        throw ArgumentError('请选择有效的账户');
      }
      final cat = categoryById(categoryId);
      if (cat == null || cat.bookId != currentBookId || cat.type != type) {
        throw ArgumentError('请选择有效的分类');
      }
    }
    final anchor = DateTime(
      startDate.year,
      startDate.month,
      startDate.day,
      hour.clamp(0, 23),
      minute.clamp(0, 59),
    );
    final ts = nowMs();
    final plan = RecurringPlan(
      id: newId(),
      bookId: currentBookId,
      name: name.trim().isEmpty ? '${type.label}周期计划' : name.trim(),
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
      feeCents: feeCents,
      noBudget: noBudget,
      noCount: noCount,
      frequency: frequency,
      interval: interval <= 0 ? 1 : interval,
      startDateMs: anchor.millisecondsSinceEpoch,
      endDateMs: endDate == null
          ? null
          : DateTime(
              endDate.year,
              endDate.month,
              endDate.day,
              23,
              59,
              59,
            ).millisecondsSinceEpoch,
      hour: hour.clamp(0, 23),
      minute: minute.clamp(0, 59),
      nextRunMs: anchor.millisecondsSinceEpoch,
      isEnabled: true,
      createdAt: ts,
      updatedAt: ts,
    );
    data.recurringPlans.add(plan);
    _processDueRecurring();
    _changed();
    final idx = data.recurringPlans.indexWhere((p) => p.id == plan.id);
    return idx >= 0 ? data.recurringPlans[idx] : plan;
  }

  void updateRecurringPlan(RecurringPlan plan) {
    final idx = data.recurringPlans.indexWhere((p) => p.id == plan.id);
    if (idx < 0) return;
    final anchor = DateTime.fromMillisecondsSinceEpoch(plan.startDateMs);
    final normalized = RecurringPlan(
      id: plan.id,
      bookId: plan.bookId,
      name: plan.name,
      type: plan.type,
      amountCents: plan.amountCents,
      currency: plan.currency,
      accountId: plan.accountId,
      fromAccountId: plan.fromAccountId,
      toAccountId: plan.toAccountId,
      categoryId: plan.categoryId,
      subCategoryId: plan.subCategoryId,
      note: plan.note,
      tags: plan.tags,
      discountCents: plan.discountCents,
      feeCents: plan.feeCents,
      noBudget: plan.noBudget,
      noCount: plan.noCount,
      frequency: plan.frequency,
      interval: plan.interval <= 0 ? 1 : plan.interval,
      startDateMs: DateTime(
        anchor.year,
        anchor.month,
        anchor.day,
        plan.hour,
        plan.minute,
      ).millisecondsSinceEpoch,
      endDateMs: plan.endDateMs,
      hour: plan.hour,
      minute: plan.minute,
      nextRunMs: plan.nextRunMs,
      isEnabled: plan.isEnabled,
      createdAt: plan.createdAt,
      updatedAt: nowMs(),
    );
    data.recurringPlans[idx] = normalized;
    _changed();
  }

  void deleteRecurringPlan(String id) {
    data.recurringPlans.removeWhere((p) => p.id == id);
    _changed();
  }

  void toggleRecurringPlan(String id, bool enabled) {
    final idx = data.recurringPlans.indexWhere((p) => p.id == id);
    if (idx < 0) return;
    var plan = data.recurringPlans[idx];
    // 停用期间不补扣；重新启用时，将已经过期的“下次执行”推进到下一个未来时点。
    if (enabled && plan.nextRunMs <= nowMs()) {
      final anchor = DateTime.fromMillisecondsSinceEpoch(plan.startDateMs);
      final next = nextOccurrenceAfter(
        anchor,
        plan.frequency,
        plan.interval,
        DateTime.fromMillisecondsSinceEpoch(nowMs()),
      );
      plan = plan.copyWith(nextRunMs: next.millisecondsSinceEpoch);
    }
    data.recurringPlans[idx] = plan.copyWith(
      isEnabled: enabled,
      updatedAt: nowMs(),
    );
    _changed();
  }

  bool _processDueRecurring() {
    final now = nowMs();
    var changed = false;
    for (var i = 0; i < data.recurringPlans.length; i++) {
      var plan = data.recurringPlans[i];
      if (!plan.isEnabled) continue;
      final anchor = DateTime.fromMillisecondsSinceEpoch(plan.startDateMs);
      var next = DateTime.fromMillisecondsSinceEpoch(plan.nextRunMs);
      var guard = 0;
      var localChanged = false;
      while (!next.isAfter(DateTime.fromMillisecondsSinceEpoch(now)) &&
          guard < 500) {
        if (plan.endDateMs != null &&
            next.millisecondsSinceEpoch > plan.endDateMs!) {
          plan = plan.copyWith(isEnabled: false, updatedAt: nowMs());
          localChanged = true;
          break;
        }
        // 依赖失效时跳过该计划，避免生成脏数据
        if (plan.type == TxType.transfer) {
          final from = accountById(plan.fromAccountId);
          final to = accountById(plan.toAccountId);
          if (from == null ||
              to == null ||
              from.bookId != plan.bookId ||
              to.bookId != plan.bookId ||
              from.isArchived ||
              to.isArchived) {
            plan = plan.copyWith(isEnabled: false, updatedAt: nowMs());
            localChanged = true;
            break;
          }
        } else {
          final acc = accountById(plan.accountId);
          final cat = categoryById(plan.categoryId);
          if (acc == null ||
              acc.bookId != plan.bookId ||
              acc.isArchived ||
              cat == null ||
              cat.bookId != plan.bookId ||
              cat.isArchived ||
              cat.type != plan.type) {
            plan = plan.copyWith(isEnabled: false, updatedAt: nowMs());
            localChanged = true;
            break;
          }
        }
        final ts = nowMs();
        final tx = TransactionRecord(
          id: newId(),
          bookId: plan.bookId,
          type: plan.type,
          amountCents: plan.amountCents,
          currency: plan.currency,
          exchangeRate: rateOf(
            plan.currency,
            (bookById(plan.bookId) ?? currentBook).currency,
          ),
          accountId: plan.accountId,
          fromAccountId: plan.fromAccountId,
          toAccountId: plan.toAccountId,
          categoryId: plan.categoryId,
          subCategoryId:
              plan.subCategoryId != null &&
                  categoryById(plan.subCategoryId) != null
              ? plan.subCategoryId
              : null,
          note: plan.note.isEmpty ? plan.name : '${plan.note} · ${plan.name}',
          tags: [...plan.tags],
          dateMs: next.millisecondsSinceEpoch,
          discountCents: plan.discountCents,
          feeCents: plan.feeCents,
          noBudget: plan.noBudget,
          noCount: plan.noCount,
          source: 'recurring',
          recurringPlanId: plan.id,
          createdAt: ts,
          updatedAt: ts,
        );
        data.transactions.add(tx);
        next = nextOccurrenceAfter(anchor, plan.frequency, plan.interval, next);
        plan = plan.copyWith(
          nextRunMs: next.millisecondsSinceEpoch,
          updatedAt: nowMs(),
        );
        guard++;
        localChanged = true;
      }
      if (localChanged) {
        data.recurringPlans[i] = plan;
        changed = true;
      }
    }
    if (changed) _changed();
    return changed;
  }

  // ---------------------------------------------------------------------------
  // 存钱打卡
  // ---------------------------------------------------------------------------

  List<SavingsGoal> get savingsGoalsForCurrentBook {
    final list = data.savingsGoals
        .where((g) => g.bookId == currentBookId && !g.isArchived)
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  SavingsGoal createSavingsGoal({
    required String name,
    required String accountId,
    required int targetCents,
    int initialCents = 0,
    int monthlyPlanCents = 0,
  }) {
    if (targetCents <= 0) throw ArgumentError('目标金额必须大于 0');
    if (initialCents < 0) throw ArgumentError('初始金额不能为负');
    if (monthlyPlanCents < 0) throw ArgumentError('月度计划不能为负');
    if (accountById(accountId) == null) throw ArgumentError('请选择存钱账户');
    final ts = nowMs();
    final goal = SavingsGoal(
      id: newId(),
      bookId: currentBookId,
      name: name.trim().isEmpty ? '存钱目标' : name.trim(),
      accountId: accountId,
      targetCents: targetCents,
      initialCents: initialCents,
      monthlyPlanCents: monthlyPlanCents,
      createdAt: ts,
      updatedAt: ts,
    );
    data.savingsGoals.add(goal);
    _changed();
    return goal;
  }

  void deleteSavingsGoal(String id) {
    data.savingsGoals.removeWhere((g) => g.id == id);
    data.savingsCheckIns.removeWhere((c) => c.goalId == id);
    _changed();
  }

  List<SavingsCheckIn> checkInsForGoal(String goalId) {
    final list = data.savingsCheckIns.where((c) => c.goalId == goalId).toList();
    list.sort((a, b) => b.dateMs.compareTo(a.dateMs));
    return list;
  }

  int savedCentsForGoal(SavingsGoal goal) {
    var total = goal.initialCents;
    for (final c in data.savingsCheckIns.where((c) => c.goalId == goal.id)) {
      total += c.amountCents;
    }
    return total;
  }

  SavingsCheckIn addSavingsCheckIn({
    required String goalId,
    required int amountCents,
    String note = '',
    String? fromAccountId,
  }) {
    if (amountCents <= 0) throw ArgumentError('存入金额必须大于 0');
    final goal = _firstWhereOrNull(data.savingsGoals, (g) => g.id == goalId);
    if (goal == null) throw ArgumentError('存钱计划不存在');
    final book = bookById(goal.bookId) ?? currentBook;
    final ts = nowMs();
    TransactionRecord? tx;
    if (fromAccountId != null && fromAccountId.isNotEmpty) {
      final target = accountById(goal.accountId);
      if (target == null) throw ArgumentError('存钱账户不存在，请重新选择计划账户');
      if (fromAccountId == target.id) {
        throw ArgumentError('转出账户不能与存钱账户相同');
      }
      final source = accountById(fromAccountId);
      if (source == null || source.bookId != goal.bookId) {
        throw ArgumentError('转出账户不存在');
      }
      tx = TransactionRecord(
        id: newId(),
        bookId: goal.bookId,
        type: TxType.transfer,
        amountCents: amountCents,
        currency: book.currency,
        exchangeRate: 1.0,
        fromAccountId: source.id,
        toAccountId: target.id,
        note: note.trim().isEmpty ? '存钱打卡：${goal.name}' : note.trim(),
        dateMs: ts,
        source: 'savings',
        createdAt: ts,
        updatedAt: ts,
      );
      data.transactions.add(tx);
    }
    final checkIn = SavingsCheckIn(
      id: newId(),
      goalId: goalId,
      amountCents: amountCents,
      dateMs: ts,
      note: note.trim(),
      transactionId: tx?.id,
    );
    data.savingsCheckIns.add(checkIn);
    _changed();
    return checkIn;
  }

  // ---------------------------------------------------------------------------
  // 主数据查找（URL Scheme 用）
  // ---------------------------------------------------------------------------

  Book? findBookByName(String? name) {
    final n = (name ?? '').trim();
    if (n.isEmpty) return null;
    return _firstWhereOrNull(data.books, (b) => b.name == n) ??
        _firstWhereOrNull(
          data.books,
          (b) => b.name.toLowerCase() == n.toLowerCase(),
        );
  }

  Account? findAccountByName(String? name, {String? bookId}) {
    final n = (name ?? '').trim();
    if (n.isEmpty) return null;
    final bId = bookId ?? currentBookId;
    final list = data.accounts.where((a) => a.bookId == bId && !a.isArchived);
    return _firstWhereOrNull(list, (a) => a.name == n) ??
        _firstWhereOrNull(list, (a) => a.name.toLowerCase() == n.toLowerCase());
  }

  ({Category? top, Category? sub}) findCategoryByName(
    String? name,
    TxType type, {
    String? bookId,
  }) {
    final n = (name ?? '').trim();
    if (n.isEmpty) return (top: null, sub: null);
    final bId = bookId ?? currentBookId;
    final cats = data.categories
        .where((c) => c.bookId == bId && c.type == type && !c.isArchived)
        .toList();
    // 优先匹配二级分类（完全同名）
    final sub = _firstWhereOrNull(
      cats.where((c) => c.parentId != null),
      (c) => c.name == n,
    );
    if (sub != null) {
      return (top: categoryById(sub.parentId), sub: sub);
    }
    final top = _firstWhereOrNull(
      cats.where((c) => c.parentId == null),
      (c) => c.name == n,
    );
    if (top != null) return (top: top, sub: null);
    return (top: null, sub: null);
  }

  // ---------------------------------------------------------------------------
  // URL Scheme
  // ---------------------------------------------------------------------------

  static bool _flag(String? v) {
    if (v == null) return false;
    final s = v.trim().toLowerCase();
    return s == '1' || s == 'true' || s == 'yes' || s == 'on';
  }

  DeepLinkOutcome _emit(DeepLinkOutcome outcome) {
    navRequest.value = outcome;
    return outcome;
  }

  DeepLinkOutcome handleDeepLink(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'icost' && scheme != 'icostclone') {
      return _emit(
        DeepLinkOutcome(
          action: '',
          success: false,
          message: '不支持的 URL 协议: $scheme',
        ),
      );
    }
    final host = uri.host.toLowerCase();
    final q = uri.queryParameters;
    switch (host) {
      case 'quick_record':
        return _emit(
          const DeepLinkOutcome(
            action: 'quick_record',
            success: true,
            route: 'quick_record',
          ),
        );
      case 'asset_main':
        return _emit(
          const DeepLinkOutcome(
            action: 'asset_main',
            success: true,
            route: 'assets',
          ),
        );
      case 'chart_main':
        return _emit(
          const DeepLinkOutcome(
            action: 'chart_main',
            success: true,
            route: 'stats',
          ),
        );
      case 'smart':
        return _emit(
          DeepLinkOutcome(
            action: 'smart',
            success: true,
            route: 'smart_text',
            args: {'text': q['text'] ?? '', 'imagePath': q['image']},
          ),
        );
      case 'screenshot':
        return _emit(
          DeepLinkOutcome(
            action: 'screenshot',
            success: true,
            route: 'screenshot_recognize',
            args: {'path': q['path'] ?? ''},
          ),
        );
      case 'expense':
      case 'income':
      case 'transfer':
        try {
          final tx = _createTransactionFromUrl(host, q);
          return _emit(
            DeepLinkOutcome(
              action: host,
              success: true,
              message:
                  '已通过 URL Scheme 记一笔：${categoryDisplayName(tx)} ${formatMoney(tx.amountCents, currency: tx.currency)}',
              args: {'transactionId': tx.id},
            ),
          );
        } catch (e) {
          final msg = e is ArgumentError
              ? (e.message?.toString() ?? '参数错误')
              : e.toString();
          return _emit(
            DeepLinkOutcome(
              action: host,
              success: false,
              message: 'URL Scheme 入账失败：$msg',
            ),
          );
        }
      default:
        // 兼容内部 launcher-shortcut（仅打开首页）
        if (host == 'launcher-shortcut') {
          return _emit(
            const DeepLinkOutcome(
              action: 'launcher-shortcut',
              success: true,
              route: 'home',
            ),
          );
        }
        return _emit(
          DeepLinkOutcome(
            action: host,
            success: false,
            message: '未知的 URL 动作: $host',
          ),
        );
    }
  }

  TransactionRecord _createTransactionFromUrl(
    String action,
    Map<String, String> q,
  ) {
    final Book book;
    if (q['book'] != null && q['book']!.trim().isNotEmpty) {
      final found = findBookByName(q['book']);
      if (found == null) throw ArgumentError('未找到账本: ${q['book']}');
      book = found;
    } else {
      book = currentBook;
    }
    final amountText = q['amount'];
    if (amountText == null || amountText.trim().isEmpty) {
      throw ArgumentError('缺少必填参数 amount');
    }
    final amountCents = parseMoneyToCents(amountText);
    if (amountCents == null || amountCents <= 0) {
      throw ArgumentError('amount 格式不正确');
    }
    final currency = (q['currency'] ?? book.currency).trim().toUpperCase();
    if (currency.isEmpty) throw ArgumentError('currency 不正确');
    final fee = q['fee'] == null ? 0 : (parseMoneyToCents(q['fee']) ?? -1);
    if (fee < 0) throw ArgumentError('fee 格式不正确');
    final discount = q['discount'] == null
        ? 0
        : (parseMoneyToCents(q['discount']) ?? -1);
    if (discount < 0) throw ArgumentError('discount 格式不正确');

    final now = DateTime.now();
    DateTime? parsedDate;
    if (q['date'] != null && q['date']!.trim().isNotEmpty) {
      parsedDate = parseFlexibleDate(q['date']);
      if (parsedDate == null) throw ArgumentError('date 格式不正确，应为 yyyy.MM.dd');
    }
    ({int hour, int minute})? hm;
    if (q['time'] != null && q['time']!.trim().isNotEmpty) {
      hm = parseHourMinute(q['time']);
      if (hm == null) throw ArgumentError('time 格式不正确，应为 HH:mm');
    }
    final DateTime dateTime;
    if (parsedDate == null) {
      dateTime = DateTime(
        now.year,
        now.month,
        now.day,
        hm?.hour ?? now.hour,
        hm?.minute ?? now.minute,
      );
    } else {
      dateTime = DateTime(
        parsedDate.year,
        parsedDate.month,
        parsedDate.day,
        hm?.hour ?? 0,
        hm?.minute ?? 0,
      );
    }

    String? locName;
    double? lat;
    double? lng;
    if (q['location'] != null && q['location']!.trim().isNotEmpty) {
      final parts = q['location']!.split('#');
      locName = parts[0].trim().isEmpty ? null : parts[0].trim();
      if (parts.length >= 3) {
        lng = double.tryParse(parts[1].trim());
        lat = double.tryParse(parts[2].trim());
      }
    }
    final tags = <String>[];
    if (q['tag'] != null) {
      for (final t in q['tag']!.split('#')) {
        final tt = t.trim();
        if (tt.isNotEmpty) tags.add(tt);
      }
    }
    final ts = nowMs();
    final exchangeRate = rateOf(currency, book.currency);
    final common = (
      bookId: book.id,
      currency: currency,
      exchangeRate: exchangeRate,
      dateMs: dateTime.millisecondsSinceEpoch,
      tags: tags,
      locationName: locName,
      latitude: lat,
      longitude: lng,
      discountCents: discount,
      feeCents: fee,
      noBudget: _flag(q['noBudget']),
      noCount: _flag(q['noCount']),
      note: q['remark'] ?? '',
    );

    TransactionRecord tx;
    if (action == 'transfer') {
      final fromName = q['from_account'];
      final toName = q['to_account'];
      if (fromName == null || fromName.trim().isEmpty)
        throw ArgumentError('缺少必填参数 from_account');
      if (toName == null || toName.trim().isEmpty)
        throw ArgumentError('缺少必填参数 to_account');
      final from = findAccountByName(fromName, bookId: book.id);
      if (from == null) throw ArgumentError('未找到转出账户: $fromName');
      final to = findAccountByName(toName, bookId: book.id);
      if (to == null) throw ArgumentError('未找到转入账户: $toName');
      if (from.id == to.id) throw ArgumentError('转出账户与转入账户不能相同');
      tx = TransactionRecord(
        id: newId(),
        bookId: common.bookId,
        type: TxType.transfer,
        amountCents: amountCents,
        currency: common.currency,
        exchangeRate: common.exchangeRate,
        fromAccountId: from.id,
        toAccountId: to.id,
        note: common.note,
        tags: common.tags,
        dateMs: common.dateMs,
        locationName: common.locationName,
        latitude: common.latitude,
        longitude: common.longitude,
        discountCents: common.discountCents,
        feeCents: common.feeCents,
        noBudget: common.noBudget,
        noCount: common.noCount,
        source: 'url',
        createdAt: ts,
        updatedAt: ts,
      );
    } else {
      final type = action == 'income' ? TxType.income : TxType.expense;
      final categoryName = q['category'];
      if (categoryName == null || categoryName.trim().isEmpty) {
        throw ArgumentError('缺少必填参数 category');
      }
      final cm = findCategoryByName(categoryName, type, bookId: book.id);
      if (cm.top == null && cm.sub == null) {
        throw ArgumentError('未找到$categoryName账本分类: $categoryName');
      }
      Account? acc;
      if (q['account'] != null && q['account']!.trim().isNotEmpty) {
        acc = findAccountByName(q['account'], bookId: book.id);
        if (acc == null) throw ArgumentError('未找到账户: ${q['account']}');
      }
      tx = TransactionRecord(
        id: newId(),
        bookId: common.bookId,
        type: type,
        amountCents: amountCents,
        currency: common.currency,
        exchangeRate: common.exchangeRate,
        accountId: acc?.id,
        categoryId: cm.top?.id,
        subCategoryId: cm.sub?.id,
        note: common.note,
        tags: common.tags,
        dateMs: common.dateMs,
        locationName: common.locationName,
        latitude: common.latitude,
        longitude: common.longitude,
        discountCents: type == TxType.expense ? common.discountCents : 0,
        noBudget: common.noBudget,
        noCount: common.noCount,
        claimStatus: _flag(q['claim']) ? ClaimStatus.pending : ClaimStatus.none,
        source: 'url',
        createdAt: ts,
        updatedAt: ts,
      );
    }
    addTransaction(tx);
    return tx;
  }

  // ---------------------------------------------------------------------------
  // 备份导出 / 恢复
  // ---------------------------------------------------------------------------

  String exportJsonString() =>
      const JsonEncoder.withIndent('  ').convert(data.toJson());

  void importFromJsonString(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final imported = AppData.fromJson(map);
      replaceData(imported);
    } catch (e) {
      throw ArgumentError('备份文件解析失败: $e');
    }
  }
}
