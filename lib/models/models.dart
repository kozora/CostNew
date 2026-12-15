import 'dart:convert';

/// 账本
class Book {
  final String id;
  final String name;
  final String icon;
  final int color;
  final String currency;
  final bool isDefault;
  final bool isArchived;
  final int createdAt;
  final int updatedAt;

  const Book({
    required this.id,
    required this.name,
    this.icon = 'book',
    this.color = 0xFF4CAF50,
    this.currency = 'CNY',
    this.isDefault = false,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    'color': color,
    'currency': currency,
    'isDefault': isDefault,
    'isArchived': isArchived,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory Book.fromJson(Map<String, dynamic> j) => Book(
    id: j['id'] as String,
    name: j['name'] as String? ?? '未命名账本',
    icon: j['icon'] as String? ?? 'book',
    color: (j['color'] as num?)?.toInt() ?? 0xFF4CAF50,
    currency: j['currency'] as String? ?? 'CNY',
    isDefault: j['isDefault'] as bool? ?? false,
    isArchived: j['isArchived'] as bool? ?? false,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );

  Book copyWith({
    String? name,
    String? icon,
    int? color,
    String? currency,
    bool? isDefault,
    bool? isArchived,
    int? updatedAt,
  }) => Book(
    id: id,
    name: name ?? this.name,
    icon: icon ?? this.icon,
    color: color ?? this.color,
    currency: currency ?? this.currency,
    isDefault: isDefault ?? this.isDefault,
    isArchived: isArchived ?? this.isArchived,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

enum AccountType { cash, debit, credit, investment, receivable, payable, other }

extension AccountTypeX on AccountType {
  String get label => switch (this) {
    AccountType.cash => '现金',
    AccountType.debit => '储蓄卡',
    AccountType.credit => '信用卡',
    AccountType.investment => '投资',
    AccountType.receivable => '应收',
    AccountType.payable => '应付',
    AccountType.other => '其他',
  };

  bool get isLiability =>
      this == AccountType.credit || this == AccountType.payable;

  static AccountType parse(String? v) => AccountType.values.firstWhere(
    (e) => e.name == v,
    orElse: () => AccountType.cash,
  );
}

/// 资产账户
class Account {
  final String id;
  final String bookId;
  final String name;
  final AccountType type;
  final String currency;
  final int initialBalanceCents;
  final int? creditLimitCents;
  final int? billingDay;
  final String icon;
  final int color;
  final String cardTail;
  final bool isArchived;
  final bool isHidden;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;

  const Account({
    required this.id,
    required this.bookId,
    required this.name,
    this.type = AccountType.cash,
    this.currency = 'CNY',
    this.initialBalanceCents = 0,
    this.creditLimitCents,
    this.billingDay,
    this.icon = 'account_balance_wallet',
    this.color = 0xFF2196F3,
    this.cardTail = '',
    this.isArchived = false,
    this.isHidden = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'name': name,
    'type': type.name,
    'currency': currency,
    'initialBalanceCents': initialBalanceCents,
    'creditLimitCents': creditLimitCents,
    'billingDay': billingDay,
    'icon': icon,
    'color': color,
    'cardTail': cardTail,
    'isArchived': isArchived,
    'isHidden': isHidden,
    'sortOrder': sortOrder,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory Account.fromJson(Map<String, dynamic> j) => Account(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    name: j['name'] as String? ?? '未命名账户',
    type: AccountTypeX.parse(j['type'] as String?),
    currency: j['currency'] as String? ?? 'CNY',
    initialBalanceCents: (j['initialBalanceCents'] as num?)?.toInt() ?? 0,
    creditLimitCents: (j['creditLimitCents'] as num?)?.toInt(),
    billingDay: (j['billingDay'] as num?)?.toInt(),
    icon: j['icon'] as String? ?? 'account_balance_wallet',
    color: (j['color'] as num?)?.toInt() ?? 0xFF2196F3,
    cardTail: j['cardTail'] as String? ?? '',
    isArchived: j['isArchived'] as bool? ?? false,
    isHidden: j['isHidden'] as bool? ?? false,
    sortOrder: (j['sortOrder'] as num?)?.toInt() ?? 0,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );

  Account copyWith({
    String? bookId,
    String? name,
    AccountType? type,
    String? currency,
    int? initialBalanceCents,
    int? creditLimitCents,
    int? billingDay,
    String? icon,
    int? color,
    String? cardTail,
    bool? isArchived,
    bool? isHidden,
    int? sortOrder,
    int? updatedAt,
  }) => Account(
    id: id,
    bookId: bookId ?? this.bookId,
    name: name ?? this.name,
    type: type ?? this.type,
    currency: currency ?? this.currency,
    initialBalanceCents: initialBalanceCents ?? this.initialBalanceCents,
    creditLimitCents: creditLimitCents ?? this.creditLimitCents,
    billingDay: billingDay ?? this.billingDay,
    icon: icon ?? this.icon,
    color: color ?? this.color,
    cardTail: cardTail ?? this.cardTail,
    isArchived: isArchived ?? this.isArchived,
    isHidden: isHidden ?? this.isHidden,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

enum TxType { expense, income, transfer }

extension TxTypeX on TxType {
  String get label => switch (this) {
    TxType.expense => '支出',
    TxType.income => '收入',
    TxType.transfer => '转账',
  };

  static TxType parse(String? v) => TxType.values.firstWhere(
    (e) => e.name == v,
    orElse: () => TxType.expense,
  );
}

/// 分类（parentId 为空时是一级分类）
class Category {
  final String id;
  final String bookId;
  final String? parentId;
  final String name;
  final TxType type;
  final String icon;
  final int color;
  final bool isArchived;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;

  const Category({
    required this.id,
    required this.bookId,
    this.parentId,
    required this.name,
    required this.type,
    this.icon = 'category',
    this.color = 0xFF607D8B,
    this.isArchived = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'parentId': parentId,
    'name': name,
    'type': type.name,
    'icon': icon,
    'color': color,
    'isArchived': isArchived,
    'sortOrder': sortOrder,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory Category.fromJson(Map<String, dynamic> j) => Category(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    parentId: j['parentId'] as String?,
    name: j['name'] as String? ?? '未命名分类',
    type: TxTypeX.parse(j['type'] as String?),
    icon: j['icon'] as String? ?? 'category',
    color: (j['color'] as num?)?.toInt() ?? 0xFF607D8B,
    isArchived: j['isArchived'] as bool? ?? false,
    sortOrder: (j['sortOrder'] as num?)?.toInt() ?? 0,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );

  Category copyWith({
    String? parentId,
    bool clearParent = false,
    String? name,
    TxType? type,
    String? icon,
    int? color,
    bool? isArchived,
    int? sortOrder,
    int? updatedAt,
  }) => Category(
    id: id,
    bookId: bookId,
    parentId: clearParent ? null : (parentId ?? this.parentId),
    name: name ?? this.name,
    type: type ?? this.type,
    icon: icon ?? this.icon,
    color: color ?? this.color,
    isArchived: isArchived ?? this.isArchived,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// 组合支付中的一个账户分摊
class PaymentPart {
  final String accountId;
  final int amountCents;

  const PaymentPart({required this.accountId, required this.amountCents});

  Map<String, dynamic> toJson() => {
    'accountId': accountId,
    'amountCents': amountCents,
  };

  factory PaymentPart.fromJson(Map<String, dynamic> j) => PaymentPart(
    accountId: j['accountId'] as String? ?? '',
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
  );
}

enum ClaimStatus { none, pending, done }

extension ClaimStatusX on ClaimStatus {
  String get label => switch (this) {
    ClaimStatus.none => '未报销',
    ClaimStatus.pending => '待报销',
    ClaimStatus.done => '已报销',
  };
  static ClaimStatus parse(String? v) => ClaimStatus.values.firstWhere(
    (e) => e.name == v,
    orElse: () => ClaimStatus.none,
  );
}

/// 账单记录
class TransactionRecord {
  final String id;
  final String bookId;
  final TxType type;
  final int amountCents;
  final String currency;
  final double? exchangeRate; // 1 单位账单币种 = ? 本位币

  final String? accountId;
  final String? fromAccountId;
  final String? toAccountId;
  final int? transferAmountCents; // 跨币种转账时，转入账户实际到账金额

  final String? categoryId;
  final String? subCategoryId;
  final String note;
  final String? merchant;
  final List<String> tags;
  final int dateMs;
  final int timezoneOffsetMinutes;

  final String? locationName;
  final double? latitude;
  final double? longitude;

  final List<String> imagePaths;
  final List<PaymentPart> paymentParts;

  final int discountCents;
  final int feeCents;
  final bool noBudget;
  final bool noCount;

  final ClaimStatus claimStatus;
  final int claimAmountCents;
  final String? claimAccountId;
  final int? claimDateMs;
  final String? claimNote;

  final String source; // manual/template/url/smart_screenshot/smart_text/smart_voice/recurring/installment/refund/reimbursement/import
  final String? linkedTransactionId; // 退款/报销/分期来源关联
  final String? installmentPlanId;
  final int? installmentPeriodNo;
  final String? recurringPlanId;
  final String? combinedGroupId;

  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  const TransactionRecord({
    required this.id,
    required this.bookId,
    required this.type,
    required this.amountCents,
    this.currency = 'CNY',
    this.exchangeRate,
    this.accountId,
    this.fromAccountId,
    this.toAccountId,
    this.transferAmountCents,
    this.categoryId,
    this.subCategoryId,
    this.note = '',
    this.merchant,
    this.tags = const [],
    required this.dateMs,
    this.timezoneOffsetMinutes = 480,
    this.locationName,
    this.latitude,
    this.longitude,
    this.imagePaths = const [],
    this.paymentParts = const [],
    this.discountCents = 0,
    this.feeCents = 0,
    this.noBudget = false,
    this.noCount = false,
    this.claimStatus = ClaimStatus.none,
    this.claimAmountCents = 0,
    this.claimAccountId,
    this.claimDateMs,
    this.claimNote,
    this.source = 'manual',
    this.linkedTransactionId,
    this.installmentPlanId,
    this.installmentPeriodNo,
    this.recurringPlanId,
    this.combinedGroupId,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isExpense => type == TxType.expense;
  bool get isIncome => type == TxType.income;
  bool get isTransfer => type == TxType.transfer;
  bool get isRefund => source == 'refund';
  bool get isReimbursement => source == 'reimbursement';
  bool get isCombined => paymentParts.length > 1;
  bool get hasLocation =>
      latitude != null && longitude != null && locationName != null;
  bool get isDeleted => deletedAt != null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'type': type.name,
    'amountCents': amountCents,
    'currency': currency,
    'exchangeRate': exchangeRate,
    'accountId': accountId,
    'fromAccountId': fromAccountId,
    'toAccountId': toAccountId,
    'transferAmountCents': transferAmountCents,
    'categoryId': categoryId,
    'subCategoryId': subCategoryId,
    'note': note,
    'merchant': merchant,
    'tags': tags,
    'dateMs': dateMs,
    'timezoneOffsetMinutes': timezoneOffsetMinutes,
    'locationName': locationName,
    'latitude': latitude,
    'longitude': longitude,
    'imagePaths': imagePaths,
    'paymentParts': paymentParts.map((e) => e.toJson()).toList(),
    'discountCents': discountCents,
    'feeCents': feeCents,
    'noBudget': noBudget,
    'noCount': noCount,
    'claimStatus': claimStatus.name,
    'claimAmountCents': claimAmountCents,
    'claimAccountId': claimAccountId,
    'claimDateMs': claimDateMs,
    'claimNote': claimNote,
    'source': source,
    'linkedTransactionId': linkedTransactionId,
    'installmentPlanId': installmentPlanId,
    'installmentPeriodNo': installmentPeriodNo,
    'recurringPlanId': recurringPlanId,
    'combinedGroupId': combinedGroupId,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'deletedAt': deletedAt,
  };

  factory TransactionRecord.fromJson(
    Map<String, dynamic> j,
  ) => TransactionRecord(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    type: TxTypeX.parse(j['type'] as String?),
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    currency: j['currency'] as String? ?? 'CNY',
    exchangeRate: (j['exchangeRate'] as num?)?.toDouble(),
    accountId: j['accountId'] as String?,
    fromAccountId: j['fromAccountId'] as String?,
    toAccountId: j['toAccountId'] as String?,
    transferAmountCents: (j['transferAmountCents'] as num?)?.toInt(),
    categoryId: j['categoryId'] as String?,
    subCategoryId: j['subCategoryId'] as String?,
    note: j['note'] as String? ?? '',
    merchant: j['merchant'] as String?,
    tags: ((j['tags'] as List?) ?? const []).map((e) => e.toString()).toList(),
    dateMs: (j['dateMs'] as num?)?.toInt() ?? 0,
    timezoneOffsetMinutes: (j['timezoneOffsetMinutes'] as num?)?.toInt() ?? 480,
    locationName: j['locationName'] as String?,
    latitude: (j['latitude'] as num?)?.toDouble(),
    longitude: (j['longitude'] as num?)?.toDouble(),
    imagePaths: ((j['imagePaths'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
    paymentParts: ((j['paymentParts'] as List?) ?? const [])
        .map((e) => PaymentPart.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    discountCents: (j['discountCents'] as num?)?.toInt() ?? 0,
    feeCents: (j['feeCents'] as num?)?.toInt() ?? 0,
    noBudget: j['noBudget'] as bool? ?? false,
    noCount: j['noCount'] as bool? ?? false,
    claimStatus: ClaimStatusX.parse(j['claimStatus'] as String?),
    claimAmountCents: (j['claimAmountCents'] as num?)?.toInt() ?? 0,
    claimAccountId: j['claimAccountId'] as String?,
    claimDateMs: (j['claimDateMs'] as num?)?.toInt(),
    claimNote: j['claimNote'] as String?,
    source: j['source'] as String? ?? 'manual',
    linkedTransactionId: j['linkedTransactionId'] as String?,
    installmentPlanId: j['installmentPlanId'] as String?,
    installmentPeriodNo: (j['installmentPeriodNo'] as num?)?.toInt(),
    recurringPlanId: j['recurringPlanId'] as String?,
    combinedGroupId: j['combinedGroupId'] as String?,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    deletedAt: (j['deletedAt'] as num?)?.toInt(),
  );

  TransactionRecord copyWith({
    String? bookId,
    TxType? type,
    int? amountCents,
    String? currency,
    double? exchangeRate,
    String? accountId,
    bool clearAccount = false,
    String? fromAccountId,
    String? toAccountId,
    int? transferAmountCents,
    bool clearTransferAmount = false,
    String? categoryId,
    bool clearCategory = false,
    String? subCategoryId,
    bool clearSubCategory = false,
    String? note,
    String? merchant,
    List<String>? tags,
    int? dateMs,
    String? locationName,
    bool clearLocation = false,
    double? latitude,
    double? longitude,
    List<String>? imagePaths,
    List<PaymentPart>? paymentParts,
    int? discountCents,
    int? feeCents,
    bool? noBudget,
    bool? noCount,
    ClaimStatus? claimStatus,
    int? claimAmountCents,
    String? claimAccountId,
    int? claimDateMs,
    String? claimNote,
    String? source,
    String? linkedTransactionId,
    String? installmentPlanId,
    int? installmentPeriodNo,
    String? recurringPlanId,
    String? combinedGroupId,
    int? updatedAt,
    int? deletedAt,
    bool clearDeletedAt = false,
  }) => TransactionRecord(
    id: id,
    bookId: bookId ?? this.bookId,
    type: type ?? this.type,
    amountCents: amountCents ?? this.amountCents,
    currency: currency ?? this.currency,
    exchangeRate: exchangeRate ?? this.exchangeRate,
    accountId: clearAccount ? null : (accountId ?? this.accountId),
    fromAccountId: fromAccountId ?? this.fromAccountId,
    toAccountId: toAccountId ?? this.toAccountId,
    transferAmountCents: clearTransferAmount
        ? null
        : (transferAmountCents ?? this.transferAmountCents),
    categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
    subCategoryId: clearSubCategory
        ? null
        : (subCategoryId ?? this.subCategoryId),
    note: note ?? this.note,
    merchant: merchant ?? this.merchant,
    tags: tags ?? this.tags,
    dateMs: dateMs ?? this.dateMs,
    timezoneOffsetMinutes: timezoneOffsetMinutes,
    locationName: clearLocation ? null : (locationName ?? this.locationName),
    latitude: clearLocation ? null : (latitude ?? this.latitude),
    longitude: clearLocation ? null : (longitude ?? this.longitude),
    imagePaths: imagePaths ?? this.imagePaths,
    paymentParts: paymentParts ?? this.paymentParts,
    discountCents: discountCents ?? this.discountCents,
    feeCents: feeCents ?? this.feeCents,
    noBudget: noBudget ?? this.noBudget,
    noCount: noCount ?? this.noCount,
    claimStatus: claimStatus ?? this.claimStatus,
    claimAmountCents: claimAmountCents ?? this.claimAmountCents,
    claimAccountId: claimAccountId ?? this.claimAccountId,
    claimDateMs: claimDateMs ?? this.claimDateMs,
    claimNote: claimNote ?? this.claimNote,
    source: source ?? this.source,
    linkedTransactionId: linkedTransactionId ?? this.linkedTransactionId,
    installmentPlanId: installmentPlanId ?? this.installmentPlanId,
    installmentPeriodNo: installmentPeriodNo ?? this.installmentPeriodNo,
    recurringPlanId: recurringPlanId ?? this.recurringPlanId,
    combinedGroupId: combinedGroupId ?? this.combinedGroupId,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
  );
}

/// 快捷记账模板
class Template {
  final String id;
  final String bookId;
  final String name;
  final TxType type;
  final int amountCents;
  final String currency;
  final String? accountId;
  final String? fromAccountId;
  final String? toAccountId;
  final String? categoryId;
  final String? subCategoryId;
  final String note;
  final List<String> tags;
  final int discountCents;
  final bool noBudget;
  final bool noCount;
  final bool claim;
  final int createdAt;
  final int updatedAt;

  const Template({
    required this.id,
    required this.bookId,
    required this.name,
    this.type = TxType.expense,
    this.amountCents = 0,
    this.currency = 'CNY',
    this.accountId,
    this.fromAccountId,
    this.toAccountId,
    this.categoryId,
    this.subCategoryId,
    this.note = '',
    this.tags = const [],
    this.discountCents = 0,
    this.noBudget = false,
    this.noCount = false,
    this.claim = false,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'name': name,
    'type': type.name,
    'amountCents': amountCents,
    'currency': currency,
    'accountId': accountId,
    'fromAccountId': fromAccountId,
    'toAccountId': toAccountId,
    'categoryId': categoryId,
    'subCategoryId': subCategoryId,
    'note': note,
    'tags': tags,
    'discountCents': discountCents,
    'noBudget': noBudget,
    'noCount': noCount,
    'claim': claim,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory Template.fromJson(Map<String, dynamic> j) => Template(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    name: j['name'] as String? ?? '未命名模板',
    type: TxTypeX.parse(j['type'] as String?),
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    currency: j['currency'] as String? ?? 'CNY',
    accountId: j['accountId'] as String?,
    fromAccountId: j['fromAccountId'] as String?,
    toAccountId: j['toAccountId'] as String?,
    categoryId: j['categoryId'] as String?,
    subCategoryId: j['subCategoryId'] as String?,
    note: j['note'] as String? ?? '',
    tags: ((j['tags'] as List?) ?? const []).map((e) => e.toString()).toList(),
    discountCents: (j['discountCents'] as num?)?.toInt() ?? 0,
    noBudget: j['noBudget'] as bool? ?? false,
    noCount: j['noCount'] as bool? ?? false,
    claim: j['claim'] as bool? ?? false,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );
}

/// 分类预算
class CategoryBudget {
  final String id;
  final String bookId;
  final String? categoryId; // 为空表示总预算
  final int amountCents;
  final String currency;
  final bool rollover;
  final int createdAt;
  final int updatedAt;

  const CategoryBudget({
    required this.id,
    required this.bookId,
    this.categoryId,
    required this.amountCents,
    this.currency = 'CNY',
    this.rollover = true,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'categoryId': categoryId,
    'amountCents': amountCents,
    'currency': currency,
    'rollover': rollover,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory CategoryBudget.fromJson(Map<String, dynamic> j) => CategoryBudget(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    categoryId: j['categoryId'] as String?,
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    currency: j['currency'] as String? ?? 'CNY',
    rollover: j['rollover'] as bool? ?? true,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );
}

enum InstallmentType { consumer, bill }

extension InstallmentTypeX on InstallmentType {
  String get label => this == InstallmentType.consumer ? '消费分期' : '账单分期';
  static InstallmentType parse(String? v) => InstallmentType.values.firstWhere(
    (e) => e.name == v,
    orElse: () => InstallmentType.consumer,
  );
}

class InstallmentPlan {
  final String id;
  final String bookId;
  final String name;
  final InstallmentType type;
  final String accountId;
  final String? settleAccountId; // 账单分期的还款账户
  final String? categoryId;
  final int principalCents;
  final int totalPeriods;
  final double annualRate;
  final int feeTotalCents;
  final int startDateMs;
  final int billingDay;
  final String note;
  final bool isArchived;
  final int createdAt;
  final int updatedAt;

  const InstallmentPlan({
    required this.id,
    required this.bookId,
    required this.name,
    this.type = InstallmentType.consumer,
    required this.accountId,
    this.settleAccountId,
    this.categoryId,
    required this.principalCents,
    required this.totalPeriods,
    this.annualRate = 0,
    this.feeTotalCents = 0,
    required this.startDateMs,
    this.billingDay = 1,
    this.note = '',
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'name': name,
    'type': type.name,
    'accountId': accountId,
    'settleAccountId': settleAccountId,
    'categoryId': categoryId,
    'principalCents': principalCents,
    'totalPeriods': totalPeriods,
    'annualRate': annualRate,
    'feeTotalCents': feeTotalCents,
    'startDateMs': startDateMs,
    'billingDay': billingDay,
    'note': note,
    'isArchived': isArchived,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory InstallmentPlan.fromJson(Map<String, dynamic> j) => InstallmentPlan(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    name: j['name'] as String? ?? '分期计划',
    type: InstallmentTypeX.parse(j['type'] as String?),
    accountId: j['accountId'] as String? ?? '',
    settleAccountId: j['settleAccountId'] as String?,
    categoryId: j['categoryId'] as String?,
    principalCents: (j['principalCents'] as num?)?.toInt() ?? 0,
    totalPeriods: (j['totalPeriods'] as num?)?.toInt() ?? 0,
    annualRate: (j['annualRate'] as num?)?.toDouble() ?? 0,
    feeTotalCents: (j['feeTotalCents'] as num?)?.toInt() ?? 0,
    startDateMs: (j['startDateMs'] as num?)?.toInt() ?? 0,
    billingDay: (j['billingDay'] as num?)?.toInt() ?? 1,
    note: j['note'] as String? ?? '',
    isArchived: j['isArchived'] as bool? ?? false,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );
}

class InstallmentPeriod {
  final String id;
  final String planId;
  final int periodNo;
  final int amountCents;
  final int principalPartCents;
  final int interestPartCents;
  final int dueDateMs;
  final bool isPosted;
  final String? transactionId;

  const InstallmentPeriod({
    required this.id,
    required this.planId,
    required this.periodNo,
    required this.amountCents,
    required this.principalPartCents,
    required this.interestPartCents,
    required this.dueDateMs,
    this.isPosted = false,
    this.transactionId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'planId': planId,
    'periodNo': periodNo,
    'amountCents': amountCents,
    'principalPartCents': principalPartCents,
    'interestPartCents': interestPartCents,
    'dueDateMs': dueDateMs,
    'isPosted': isPosted,
    'transactionId': transactionId,
  };

  factory InstallmentPeriod.fromJson(Map<String, dynamic> j) =>
      InstallmentPeriod(
        id: j['id'] as String,
        planId: j['planId'] as String? ?? '',
        periodNo: (j['periodNo'] as num?)?.toInt() ?? 0,
        amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
        principalPartCents: (j['principalPartCents'] as num?)?.toInt() ?? 0,
        interestPartCents: (j['interestPartCents'] as num?)?.toInt() ?? 0,
        dueDateMs: (j['dueDateMs'] as num?)?.toInt() ?? 0,
        isPosted: j['isPosted'] as bool? ?? false,
        transactionId: j['transactionId'] as String?,
      );

  InstallmentPeriod copyWith({bool? isPosted, String? transactionId}) =>
      InstallmentPeriod(
        id: id,
        planId: planId,
        periodNo: periodNo,
        amountCents: amountCents,
        principalPartCents: principalPartCents,
        interestPartCents: interestPartCents,
        dueDateMs: dueDateMs,
        isPosted: isPosted ?? this.isPosted,
        transactionId: transactionId ?? this.transactionId,
      );
}

enum Frequency { daily, weekly, monthly, yearly }

extension FrequencyX on Frequency {
  String get label => switch (this) {
    Frequency.daily => '每天',
    Frequency.weekly => '每周',
    Frequency.monthly => '每月',
    Frequency.yearly => '每年',
  };
  static Frequency parse(String? v) => Frequency.values.firstWhere(
    (e) => e.name == v,
    orElse: () => Frequency.monthly,
  );
}

class RecurringPlan {
  final String id;
  final String bookId;
  final String name;
  final TxType type;
  final int amountCents;
  final String currency;
  final String? accountId;
  final String? fromAccountId;
  final String? toAccountId;
  final String? categoryId;
  final String? subCategoryId;
  final String note;
  final List<String> tags;
  final int discountCents;
  final int feeCents;
  final bool noBudget;
  final bool noCount;
  final Frequency frequency;
  final int interval;
  final int startDateMs;
  final int? endDateMs;
  final int hour;
  final int minute;
  final int nextRunMs;
  final bool isEnabled;
  final int createdAt;
  final int updatedAt;

  const RecurringPlan({
    required this.id,
    required this.bookId,
    required this.name,
    required this.type,
    required this.amountCents,
    this.currency = 'CNY',
    this.accountId,
    this.fromAccountId,
    this.toAccountId,
    this.categoryId,
    this.subCategoryId,
    this.note = '',
    this.tags = const [],
    this.discountCents = 0,
    this.feeCents = 0,
    this.noBudget = false,
    this.noCount = false,
    required this.frequency,
    this.interval = 1,
    required this.startDateMs,
    this.endDateMs,
    this.hour = 8,
    this.minute = 0,
    required this.nextRunMs,
    this.isEnabled = true,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'name': name,
    'type': type.name,
    'amountCents': amountCents,
    'currency': currency,
    'accountId': accountId,
    'fromAccountId': fromAccountId,
    'toAccountId': toAccountId,
    'categoryId': categoryId,
    'subCategoryId': subCategoryId,
    'note': note,
    'tags': tags,
    'discountCents': discountCents,
    'feeCents': feeCents,
    'noBudget': noBudget,
    'noCount': noCount,
    'frequency': frequency.name,
    'interval': interval,
    'startDateMs': startDateMs,
    'endDateMs': endDateMs,
    'hour': hour,
    'minute': minute,
    'nextRunMs': nextRunMs,
    'isEnabled': isEnabled,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory RecurringPlan.fromJson(Map<String, dynamic> j) => RecurringPlan(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    name: j['name'] as String? ?? '周期计划',
    type: TxTypeX.parse(j['type'] as String?),
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    currency: j['currency'] as String? ?? 'CNY',
    accountId: j['accountId'] as String?,
    fromAccountId: j['fromAccountId'] as String?,
    toAccountId: j['toAccountId'] as String?,
    categoryId: j['categoryId'] as String?,
    subCategoryId: j['subCategoryId'] as String?,
    note: j['note'] as String? ?? '',
    tags: ((j['tags'] as List?) ?? const []).map((e) => e.toString()).toList(),
    discountCents: (j['discountCents'] as num?)?.toInt() ?? 0,
    feeCents: (j['feeCents'] as num?)?.toInt() ?? 0,
    noBudget: j['noBudget'] as bool? ?? false,
    noCount: j['noCount'] as bool? ?? false,
    frequency: FrequencyX.parse(j['frequency'] as String?),
    interval: (j['interval'] as num?)?.toInt() ?? 1,
    startDateMs: (j['startDateMs'] as num?)?.toInt() ?? 0,
    endDateMs: (j['endDateMs'] as num?)?.toInt(),
    hour: (j['hour'] as num?)?.toInt() ?? 8,
    minute: (j['minute'] as num?)?.toInt() ?? 0,
    nextRunMs: (j['nextRunMs'] as num?)?.toInt() ?? 0,
    isEnabled: j['isEnabled'] as bool? ?? true,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );

  RecurringPlan copyWith({bool? isEnabled, int? nextRunMs, int? updatedAt}) =>
      RecurringPlan(
        id: id,
        bookId: bookId,
        name: name,
        type: type,
        amountCents: amountCents,
        currency: currency,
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
        interval: interval,
        startDateMs: startDateMs,
        endDateMs: endDateMs,
        hour: hour,
        minute: minute,
        nextRunMs: nextRunMs ?? this.nextRunMs,
        isEnabled: isEnabled ?? this.isEnabled,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}

class SavingsGoal {
  final String id;
  final String bookId;
  final String name;
  final String accountId;
  final int targetCents;
  final int initialCents;
  final int monthlyPlanCents;
  final bool isArchived;
  final int createdAt;
  final int updatedAt;

  const SavingsGoal({
    required this.id,
    required this.bookId,
    required this.name,
    required this.accountId,
    required this.targetCents,
    this.initialCents = 0,
    this.monthlyPlanCents = 0,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookId': bookId,
    'name': name,
    'accountId': accountId,
    'targetCents': targetCents,
    'initialCents': initialCents,
    'monthlyPlanCents': monthlyPlanCents,
    'isArchived': isArchived,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory SavingsGoal.fromJson(Map<String, dynamic> j) => SavingsGoal(
    id: j['id'] as String,
    bookId: j['bookId'] as String? ?? '',
    name: j['name'] as String? ?? '存钱目标',
    accountId: j['accountId'] as String? ?? '',
    targetCents: (j['targetCents'] as num?)?.toInt() ?? 0,
    initialCents: (j['initialCents'] as num?)?.toInt() ?? 0,
    monthlyPlanCents: (j['monthlyPlanCents'] as num?)?.toInt() ?? 0,
    isArchived: j['isArchived'] as bool? ?? false,
    createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );
}

class SavingsCheckIn {
  final String id;
  final String goalId;
  final int amountCents;
  final int dateMs;
  final String note;
  final String? transactionId;

  const SavingsCheckIn({
    required this.id,
    required this.goalId,
    required this.amountCents,
    required this.dateMs,
    this.note = '',
    this.transactionId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'goalId': goalId,
    'amountCents': amountCents,
    'dateMs': dateMs,
    'note': note,
    'transactionId': transactionId,
  };

  factory SavingsCheckIn.fromJson(Map<String, dynamic> j) => SavingsCheckIn(
    id: j['id'] as String,
    goalId: j['goalId'] as String? ?? '',
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    dateMs: (j['dateMs'] as num?)?.toInt() ?? 0,
    note: j['note'] as String? ?? '',
    transactionId: j['transactionId'] as String?,
  );
}

class LearnedMapping {
  final String kind; // category / account
  final String bookId;
  final String sourceText;
  final String targetId;
  final int hitCount;
  final int updatedAt;

  const LearnedMapping({
    required this.kind,
    required this.bookId,
    required this.sourceText,
    required this.targetId,
    this.hitCount = 1,
    required this.updatedAt,
  });

  String get key => '$kind|$bookId|${sourceText.toLowerCase()}';

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'bookId': bookId,
    'sourceText': sourceText,
    'targetId': targetId,
    'hitCount': hitCount,
    'updatedAt': updatedAt,
  };

  factory LearnedMapping.fromJson(Map<String, dynamic> j) => LearnedMapping(
    kind: j['kind'] as String? ?? 'category',
    bookId: j['bookId'] as String? ?? '',
    sourceText: j['sourceText'] as String? ?? '',
    targetId: j['targetId'] as String? ?? '',
    hitCount: (j['hitCount'] as num?)?.toInt() ?? 1,
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
  );
}

/// 全量本地数据（JSON 持久化）
class AppData {
  static const int schemaVersion = 1;

  final List<Book> books;
  final List<Account> accounts;
  final List<Category> categories;
  final List<TransactionRecord> transactions;
  final List<Template> templates;
  final List<CategoryBudget> budgets;
  final List<InstallmentPlan> installmentPlans;
  final List<InstallmentPeriod> installmentPeriods;
  final List<RecurringPlan> recurringPlans;
  final List<SavingsGoal> savingsGoals;
  final List<SavingsCheckIn> savingsCheckIns;
  final List<LearnedMapping> learnedMappings;
  final Map<String, double> currencyRatesToCny;

  AppData({
    required this.books,
    required this.accounts,
    required this.categories,
    required this.transactions,
    required this.templates,
    required this.budgets,
    required this.installmentPlans,
    required this.installmentPeriods,
    required this.recurringPlans,
    required this.savingsGoals,
    required this.savingsCheckIns,
    required this.learnedMappings,
    required this.currencyRatesToCny,
  });

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'books': books.map((e) => e.toJson()).toList(),
    'accounts': accounts.map((e) => e.toJson()).toList(),
    'categories': categories.map((e) => e.toJson()).toList(),
    'transactions': transactions.map((e) => e.toJson()).toList(),
    'templates': templates.map((e) => e.toJson()).toList(),
    'budgets': budgets.map((e) => e.toJson()).toList(),
    'installmentPlans': installmentPlans.map((e) => e.toJson()).toList(),
    'installmentPeriods': installmentPeriods.map((e) => e.toJson()).toList(),
    'recurringPlans': recurringPlans.map((e) => e.toJson()).toList(),
    'savingsGoals': savingsGoals.map((e) => e.toJson()).toList(),
    'savingsCheckIns': savingsCheckIns.map((e) => e.toJson()).toList(),
    'learnedMappings': learnedMappings.map((e) => e.toJson()).toList(),
    'currencyRatesToCny': currencyRatesToCny,
  };

  static List<Map<String, dynamic>> _list(dynamic v) =>
      ((v as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  factory AppData.fromJson(Map<String, dynamic> j) => AppData(
    books: _list(j['books']).map(Book.fromJson).toList(),
    accounts: _list(j['accounts']).map(Account.fromJson).toList(),
    categories: _list(j['categories']).map(Category.fromJson).toList(),
    transactions: _list(j['transactions'])
        .map(TransactionRecord.fromJson)
        .toList(),
    templates: _list(j['templates']).map(Template.fromJson).toList(),
    budgets: _list(j['budgets']).map(CategoryBudget.fromJson).toList(),
    installmentPlans: _list(j['installmentPlans'])
        .map(InstallmentPlan.fromJson)
        .toList(),
    installmentPeriods: _list(j['installmentPeriods'])
        .map(InstallmentPeriod.fromJson)
        .toList(),
    recurringPlans: _list(j['recurringPlans'])
        .map(RecurringPlan.fromJson)
        .toList(),
    savingsGoals: _list(j['savingsGoals']).map(SavingsGoal.fromJson).toList(),
    savingsCheckIns: _list(j['savingsCheckIns'])
        .map(SavingsCheckIn.fromJson)
        .toList(),
    learnedMappings: _list(j['learnedMappings'])
        .map(LearnedMapping.fromJson)
        .toList(),
    currencyRatesToCny: {
      for (final e in ((j['currencyRatesToCny'] as Map?) ?? const {}).entries)
        e.key.toString(): (e.value as num).toDouble(),
    },
  );

  factory AppData.empty() => AppData(
    books: [],
    accounts: [],
    categories: [],
    transactions: [],
    templates: [],
    budgets: [],
    installmentPlans: [],
    installmentPeriods: [],
    recurringPlans: [],
    savingsGoals: [],
    savingsCheckIns: [],
    learnedMappings: [],
    currencyRatesToCny: Map<String, double>.from(defaultRatesToCny),
  );

  static const Map<String, double> defaultRatesToCny = {
    'CNY': 1.0,
    'USD': 7.2,
    'EUR': 7.8,
    'JPY': 0.047,
    'HKD': 0.92,
    'TWD': 0.22,
    'KRW': 0.0052,
    'GBP': 9.1,
    'MOP': 0.89,
    'AUD': 4.7,
    'THB': 0.21,
    'CAD': 5.25,
    'NZD': 4.3,
    'SGD': 5.35,
    'AED': 1.96,
    'MYR': 1.62,
    'INR': 0.086,
    'IDR': 0.00045,
    'RUB': 0.075,
    'PHP': 0.125,
    'VND': 0.00028,
    'CHF': 8.1,
    'SEK': 0.68,
    'DKK': 1.04,
    'NOK': 0.67,
    'MXN': 0.38,
    'XAF': 0.012,
    'HUF': 0.019,
    'KES': 0.056,
    'RWF': 0.0055,
    'NGN': 0.0045,
    'TRY': 0.2,
    'PLN': 1.8,
    'UAH': 0.17,
    'BDT': 0.061,
    'PKR': 0.026,
    'QAR': 1.98,
    'EGP': 0.15,
    'RSD': 0.066,
    'RON': 1.57,
    'SAR': 1.92,
    'BRL': 1.3,
    'ZAR': 0.4,
  };
}

String encodeAppData(AppData data) => jsonEncode(data.toJson());
