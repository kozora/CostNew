class AppSettings {
  final bool biometricLock;
  final bool quickOpen;
  final bool smartScreenshotEnabled;
  final bool shareImageEnabled;
  final bool saveScreenshotToBill;
  final bool useAiMatching;
  final bool onlyExpenseIncome;
  final bool preferSubCategory;
  final bool onlySubCategory;
  final bool proUnlocked;
  final bool showHiddenAccounts;
  final bool autoReturnAfterSmartBookkeeping;
  final String aiBaseUrl;
  final String aiModel;
  final int aiDailyLimit;
  final bool darkMode;
  final int currencyRatesUpdatedAt;
  final String currencyRatesSource;

  const AppSettings({
    this.biometricLock = false,
    this.quickOpen = false,
    this.smartScreenshotEnabled = true,
    this.shareImageEnabled = true,
    this.saveScreenshotToBill = true,
    this.useAiMatching = false,
    this.onlyExpenseIncome = false,
    this.preferSubCategory = false,
    this.onlySubCategory = false,
    this.proUnlocked = true,
    this.showHiddenAccounts = false,
    this.autoReturnAfterSmartBookkeeping = false,
    this.aiBaseUrl = 'https://api.openai.com/v1',
    this.aiModel = 'gpt-4o-mini',
    this.aiDailyLimit = 20,
    this.darkMode = false,
    this.currencyRatesUpdatedAt = 0,
    this.currencyRatesSource = '',
  });

  Map<String, dynamic> toJson() => {
    'biometricLock': biometricLock,
    'quickOpen': quickOpen,
    'smartScreenshotEnabled': smartScreenshotEnabled,
    'shareImageEnabled': shareImageEnabled,
    'saveScreenshotToBill': saveScreenshotToBill,
    'useAiMatching': useAiMatching,
    'onlyExpenseIncome': onlyExpenseIncome,
    'preferSubCategory': preferSubCategory,
    'onlySubCategory': onlySubCategory,
    'proUnlocked': proUnlocked,
    'showHiddenAccounts': showHiddenAccounts,
    'autoReturnAfterSmartBookkeeping': autoReturnAfterSmartBookkeeping,
    'aiBaseUrl': aiBaseUrl,
    'aiModel': aiModel,
    'aiDailyLimit': aiDailyLimit,
    'darkMode': darkMode,
    'currencyRatesUpdatedAt': currencyRatesUpdatedAt,
    'currencyRatesSource': currencyRatesSource,
  };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
    biometricLock: j['biometricLock'] as bool? ?? false,
    quickOpen: j['quickOpen'] as bool? ?? false,
    smartScreenshotEnabled: j['smartScreenshotEnabled'] as bool? ?? true,
    shareImageEnabled: j['shareImageEnabled'] as bool? ?? true,
    saveScreenshotToBill: j['saveScreenshotToBill'] as bool? ?? true,
    useAiMatching: j['useAiMatching'] as bool? ?? false,
    onlyExpenseIncome: j['onlyExpenseIncome'] as bool? ?? false,
    preferSubCategory: j['preferSubCategory'] as bool? ?? false,
    onlySubCategory: j['onlySubCategory'] as bool? ?? false,
    proUnlocked: j['proUnlocked'] as bool? ?? true,
    showHiddenAccounts: j['showHiddenAccounts'] as bool? ?? false,
    autoReturnAfterSmartBookkeeping:
        j['autoReturnAfterSmartBookkeeping'] as bool? ?? false,
    aiBaseUrl: j['aiBaseUrl'] as String? ?? 'https://api.openai.com/v1',
    aiModel: j['aiModel'] as String? ?? 'gpt-4o-mini',
    aiDailyLimit: (j['aiDailyLimit'] as num?)?.toInt() ?? 20,
    darkMode: j['darkMode'] as bool? ?? false,
    currencyRatesUpdatedAt: (j['currencyRatesUpdatedAt'] as num?)?.toInt() ?? 0,
    currencyRatesSource: j['currencyRatesSource'] as String? ?? '',
  );

  AppSettings copyWith({
    bool? biometricLock,
    bool? quickOpen,
    bool? smartScreenshotEnabled,
    bool? shareImageEnabled,
    bool? saveScreenshotToBill,
    bool? useAiMatching,
    bool? onlyExpenseIncome,
    bool? preferSubCategory,
    bool? onlySubCategory,
    bool? proUnlocked,
    bool? showHiddenAccounts,
    bool? autoReturnAfterSmartBookkeeping,
    String? aiBaseUrl,
    String? aiModel,
    int? aiDailyLimit,
    bool? darkMode,
    int? currencyRatesUpdatedAt,
    String? currencyRatesSource,
  }) => AppSettings(
    biometricLock: biometricLock ?? this.biometricLock,
    quickOpen: quickOpen ?? this.quickOpen,
    smartScreenshotEnabled:
        smartScreenshotEnabled ?? this.smartScreenshotEnabled,
    shareImageEnabled: shareImageEnabled ?? this.shareImageEnabled,
    saveScreenshotToBill: saveScreenshotToBill ?? this.saveScreenshotToBill,
    useAiMatching: useAiMatching ?? this.useAiMatching,
    onlyExpenseIncome: onlyExpenseIncome ?? this.onlyExpenseIncome,
    preferSubCategory: preferSubCategory ?? this.preferSubCategory,
    onlySubCategory: onlySubCategory ?? this.onlySubCategory,
    proUnlocked: proUnlocked ?? this.proUnlocked,
    showHiddenAccounts: showHiddenAccounts ?? this.showHiddenAccounts,
    autoReturnAfterSmartBookkeeping:
        autoReturnAfterSmartBookkeeping ?? this.autoReturnAfterSmartBookkeeping,
    aiBaseUrl: aiBaseUrl ?? this.aiBaseUrl,
    aiModel: aiModel ?? this.aiModel,
    aiDailyLimit: aiDailyLimit ?? this.aiDailyLimit,
    darkMode: darkMode ?? this.darkMode,
    currencyRatesUpdatedAt:
        currencyRatesUpdatedAt ?? this.currencyRatesUpdatedAt,
    currencyRatesSource: currencyRatesSource ?? this.currencyRatesSource,
  );
}
