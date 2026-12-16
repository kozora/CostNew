import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'features/assets/assets_page.dart';
import 'features/home/home_page.dart';
import 'features/settings/settings_page.dart';
import 'features/smart/screenshot_recognize_page.dart';
import 'features/smart/smart_text_page.dart';
import 'features/stats/stats_page.dart';
import 'features/transactions/transaction_editor_page.dart';
import 'state/app_state.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
const MethodChannel _shareChannel = MethodChannel('icost_clone/share');

class IcostApp extends StatelessWidget {
  const IcostApp({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return MaterialApp(
      title: 'iCost 复刻',
      debugShowCheckedModeBanner: false,
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appScaffoldMessengerKey,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: app.settings.darkMode ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const _RootGate(),
    );
  }
}

class _RootGate extends StatefulWidget {
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> with WidgetsBindingObserver {
  bool _setupStarted = false;
  bool _unlocked = false;
  bool _authInProgress = false;
  bool _quickOpenDone = false;
  bool _hadExternalIntent = false;
  Uri? _pendingUri;
  Map<String, dynamic>? _pendingShared;
  StreamSubscription<Uri>? _linkSub;
  AppState? _boundApp;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
    _boundApp?.navRequest.removeListener(_onNavRequest);
    _shareChannel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _setup() async {
    final app = context.read<AppState>();
    _boundApp = app;
    app.navRequest.addListener(_onNavRequest);
    _hadExternalIntent = false;

    // Deep links (icost://...)：应用锁未解开前先暂存，解锁后再处理。
    try {
      final links = AppLinks();
      final initial = await links.getInitialLink();
      if (initial != null) _handleIncomingUri(initial);
      _linkSub = links.uriLinkStream.listen(_handleIncomingUri);
    } catch (_) {}

    // Android 分享图片/文本
    _shareChannel.setMethodCallHandler((call) async {
      if (call.method == 'onShared' && call.arguments is Map) {
        _handleShared(Map<dynamic, dynamic>.from(call.arguments as Map));
      }
      return null;
    });
    try {
      final initialShared = await _shareChannel.invokeMethod<dynamic>(
        'getInitialShared',
      );
      if (initialShared is Map && initialShared.isNotEmpty) {
        _handleShared(Map<dynamic, dynamic>.from(initialShared));
      }
    } catch (_) {}

    if (app.settings.biometricLock) {
      _unlocked = false;
      await _tryUnlock();
    } else {
      _unlocked = true;
      _flushPendingExternal();
      _maybeQuickOpen();
    }
  }

  void _handleIncomingUri(Uri uri) {
    _hadExternalIntent = true;
    if (!_unlocked) {
      _pendingUri = uri;
      return;
    }
    context.read<AppState>().handleDeepLink(uri);
  }

  void _handleShared(Map<dynamic, dynamic> map) {
    _hadExternalIntent = true;
    if (!_unlocked) {
      _pendingShared = Map<String, dynamic>.from(map);
      return;
    }
    _handleSharedNow(map);
  }

  /// 解锁后补处理锁屏期间收到的外部唤起（链接、分享）。
  void _flushPendingExternal() {
    if (!_unlocked) return;
    final app = context.read<AppState>();
    final uri = _pendingUri;
    _pendingUri = null;
    if (uri != null) {
      _hadExternalIntent = true;
      app.handleDeepLink(uri);
    }
    final shared = _pendingShared;
    _pendingShared = null;
    if (shared != null) {
      _hadExternalIntent = true;
      _handleSharedNow(shared);
    }
  }

  void _handleSharedNow(Map<dynamic, dynamic> map) {
    final app = context.read<AppState>();
    final imagePath = map['imagePath']?.toString() ?? '';
    final text = map['text']?.toString() ?? '';
    final nav = appNavigatorKey.currentState;
    if (nav == null) return;
    if (imagePath.isNotEmpty) {
      if (!app.settings.smartScreenshotEnabled ||
          !app.settings.shareImageEnabled) {
        _showMessage('截图识别未开启，请在智能记账设置中开启');
        return;
      }
      nav.push(
        MaterialPageRoute(
          builder: (_) =>
              ScreenshotRecognizePage(imagePath: imagePath, fromShare: true),
        ),
      );
    } else if (text.trim().isNotEmpty) {
      nav.push(
        MaterialPageRoute(builder: (_) => SmartTextPage(initialText: text)),
      );
    }
  }

  void _showMessage(String message) {
    if (message.trim().isEmpty) return;
    appScaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _onNavRequest() {
    final app = context.read<AppState>();
    final outcome = app.navRequest.value;
    if (outcome == null) return;
    app.navRequest.value = null;
    if (outcome.message != null && outcome.message!.trim().isNotEmpty) {
      _showMessage(outcome.message!);
    }
    final route = outcome.route;
    if (route == null) return;
    final nav = appNavigatorKey.currentState;
    if (nav == null) return;
    Widget? page;
    switch (route) {
      case 'quick_record':
        page = const TransactionEditorPage();
      case 'assets':
        page = const AssetsPage();
      case 'stats':
        page = const StatsPage();
      case 'smart_text':
        page = SmartTextPage(
          initialText: outcome.args['text']?.toString() ?? '',
        );
      case 'screenshot_recognize':
        final path = outcome.args['path']?.toString() ?? '';
        if (path.isNotEmpty) {
          page = ScreenshotRecognizePage(imagePath: path);
        }
    }
    if (page != null) {
      nav.push(MaterialPageRoute(builder: (_) => page!));
    }
  }

  void _maybeQuickOpen() {
    if (_quickOpenDone || _hadExternalIntent) return;
    final app = context.read<AppState>();
    if (!app.settings.quickOpen) return;
    if (app.settings.biometricLock && !_unlocked) return;
    _quickOpenDone = true;
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      appNavigatorKey.currentState?.push(
        MaterialPageRoute(builder: (_) => const TransactionEditorPage()),
      );
    });
  }

  Future<void> _tryUnlock() async {
    if (_authInProgress) return;
    _authInProgress = true;
    try {
      final auth = LocalAuthentication();
      final supported = await auth.isDeviceSupported();
      final can = await auth.canCheckBiometrics;
      if (!supported || !can) {
        _showMessage('设备不支持生物识别，可在锁屏页关闭应用锁');
        return;
      }
      final ok = await auth.authenticate(localizedReason: '验证身份以解锁 iCost');
      if (ok) {
        if (mounted) {
          setState(() => _unlocked = true);
          _flushPendingExternal();
          _maybeQuickOpen();
        }
      }
    } catch (e) {
      _showMessage('生物识别不可用：$e');
    } finally {
      _authInProgress = false;
    }
  }

  Future<void> _disableLock() async {
    final app = context.read<AppState>();
    await app.updateSettings(app.settings.copyWith(biometricLock: false));
    if (!mounted) return;
    setState(() => _unlocked = true);
    _flushPendingExternal();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final app = context.read<AppState>();
    if (state == AppLifecycleState.paused) {
      if (app.settings.biometricLock && mounted) {
        setState(() => _unlocked = false);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (app.initialized) app.processDuePlans();
      if (app.settings.biometricLock && !_unlocked) _tryUnlock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.initialized) {
      return const _SplashScreen();
    }
    if (!_setupStarted) {
      _setupStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _setup());
    }
    if (app.settings.biometricLock && !_unlocked) {
      return _LockScreen(
        onUnlock: _tryUnlock,
        onDisableLock: _disableLock,
        inProgress: _authInProgress,
      );
    }
    return const MainShell();
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              size: 56,
              color: AppTheme.seed,
            ),
            SizedBox(height: 14),
            Text(
              'iCost 复刻',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 18),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _LockScreen extends StatelessWidget {
  final Future<void> Function() onUnlock;
  final Future<void> Function() onDisableLock;
  final bool inProgress;
  const _LockScreen({
    required this.onUnlock,
    required this.onDisableLock,
    required this.inProgress,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 64, color: AppTheme.seed),
                const SizedBox(height: 16),
                const Text(
                  'iCost 已锁定',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  '请验证面容 ID / Touch ID / 设备密码后继续',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: inProgress ? null : onUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: Text(inProgress ? '正在验证…' : '验证身份解锁'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onDisableLock,
                  child: const Text('无法验证？关闭应用锁并进入'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [HomeTab(), StatsPage(), AssetsPage(), SettingsPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: '明细',
          ),
          NavigationDestination(
            icon: Icon(Icons.pie_chart_outline),
            selectedIcon: Icon(Icons.pie_chart),
            label: '统计',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: '资产',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }
}
