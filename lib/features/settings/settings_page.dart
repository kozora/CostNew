import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../books/books_page.dart';
import '../budgets/budgets_page.dart';
import '../categories/categories_page.dart';
import '../claims/claims_page.dart';
import '../currencies/currencies_page.dart';
import '../data/data_page.dart';
import '../installments/installments_page.dart';
import '../map/map_page.dart';
import '../recurring/recurring_page.dart';
import '../savings/savings_page.dart';
import '../smart/screenshot_import_page.dart';
import '../smart/smart_accounting_settings_page.dart';
import '../smart/smart_text_page.dart';
import '../smart/voice_record_page.dart';
import '../templates/templates_page.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _toggleBiometric(
    BuildContext context,
    AppState app,
    bool value,
  ) async {
    if (!value) {
      await app.updateSettings(app.settings.copyWith(biometricLock: false));
      return;
    }
    final auth = LocalAuthentication();
    try {
      final supported = await auth.isDeviceSupported();
      final can = await auth.canCheckBiometrics;
      if (!supported || !can) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('此设备不支持面容 ID / 指纹识别')));
        }
        return;
      }
      final ok = await auth.authenticate(localizedReason: '验证身份以开启生物识别解锁');
      if (!ok) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('验证未通过，未开启应用锁')));
        }
        return;
      }
      await app.updateSettings(app.settings.copyWith(biometricLock: true));
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('生物识别不可用：$e')));
      }
    }
  }

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _tile(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.settings;
    final book = app.currentBook;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: Color(book.color).withValues(alpha: 0.15),
                child: Icon(Icons.book, color: Color(book.color)),
              ),
              title: Text(book.name),
              subtitle: Text('当前账本 · 本位币 ${book.currency}'),
              trailing: FilledButton.tonal(
                onPressed: () => _push(context, const BooksPage()),
                child: const Text('切换账本'),
              ),
            ),
          ),
          _sectionTitle(context, '账本与资产'),
          Card(
            child: Column(
              children: [
                _tile(
                  context,
                  Icons.library_books_outlined,
                  '账本管理',
                  '多账本、复制、归档、默认账本',
                  () => _push(context, const BooksPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.category_outlined,
                  '分类管理',
                  '一级/二级分类、图标与颜色',
                  () => _push(context, const CategoriesPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.currency_exchange,
                  '多币种与汇率',
                  '汇率维护、添加币种',
                  () => _push(context, const CurrenciesPage()),
                ),
              ],
            ),
          ),
          _sectionTitle(context, '智能记账（Pro 重点）'),
          Card(
            child: Column(
              children: [
                _tile(
                  context,
                  Icons.auto_awesome,
                  '智能记账设置',
                  '截屏/文本/语音、AI 识别、账户匹配规则、已学习映射',
                  () => _push(context, const SmartAccountingSettingsPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.photo_library_outlined,
                  '截图导入（账单列表批量）',
                  '支付宝/微信/云闪付账单列表截图一次解析多条',
                  () => _push(context, const ScreenshotImportPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.edit_note,
                  '智能文本记账',
                  '输入“午饭 25 支付宝”自动生成账单',
                  () => _push(context, const SmartTextPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.mic_none,
                  '智能语音记账',
                  '语音转文字后解析，预填记账页',
                  () => _push(context, const VoiceRecordPage()),
                ),
                const Divider(),
                SwitchListTile(
                  secondary: const Icon(Icons.screenshot_monitor_outlined),
                  title: const Text('截图识别'),
                  subtitle: const Text('允许分享图片到本 App 并识别账单'),
                  value: s.smartScreenshotEnabled,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(smartScreenshotEnabled: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.collections_outlined),
                  title: const Text('保存识别截图到账单'),
                  subtitle: const Text('开启后，将识别用的截图保存为账单图片'),
                  value: s.saveScreenshotToBill,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(saveScreenshotToBill: v)),
                ),
              ],
            ),
          ),
          _sectionTitle(context, '记账效率（Pro）'),
          Card(
            child: Column(
              children: [
                _tile(
                  context,
                  Icons.bolt,
                  '模板快捷记账',
                  '常用账单模板一键记账',
                  () => _push(context, const TemplatesPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.repeat,
                  '周期入账',
                  '每天/每周/每月/每年自动生成账单',
                  () => _push(context, const RecurringPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.pie_chart_outline,
                  '分类预算',
                  '月预算、结转、超支进度',
                  () => _push(context, const BudgetsPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.calendar_month_outlined,
                  '消费分期 / 账单分期',
                  '分期计划、每期入账',
                  () => _push(context, const InstallmentsPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.receipt_long_outlined,
                  '报销管理',
                  '待报销、部分/超额报销、取消报销',
                  () => _push(context, const ClaimsPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.savings_outlined,
                  '存钱打卡',
                  '存钱目标、打卡记录',
                  () => _push(context, const SavingsPage()),
                ),
                const Divider(),
                _tile(
                  context,
                  Icons.map_outlined,
                  '记账地图',
                  '按账单位置展示地图标记',
                  () => _push(context, const MapPage()),
                ),
              ],
            ),
          ),
          _sectionTitle(context, '数据与自动化（Pro）'),
          Card(
            child: Column(
              children: [
                _tile(
                  context,
                  Icons.file_download_outlined,
                  '数据与导出',
                  'Excel/CSV 导出、模板导入、JSON 备份恢复、URL Scheme 说明',
                  () => _push(context, const DataPage()),
                ),
                const Divider(),
                SwitchListTile(
                  secondary: const Icon(Icons.flash_on_outlined),
                  title: const Text('秒开模式'),
                  subtitle: const Text('打开 App 直接进入记账界面'),
                  value: s.quickOpen,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(quickOpen: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint),
                  title: const Text('面容 ID / Touch ID 解锁'),
                  subtitle: const Text('启动或从后台恢复时验证身份'),
                  value: s.biometricLock,
                  onChanged: (v) => _toggleBiometric(context, app, v),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: const Text('显示隐藏账户'),
                  subtitle: const Text('关闭后，隐藏账户及其账单不在首页/资产中展示'),
                  value: s.showHiddenAccounts,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(showHiddenAccounts: v)),
                ),
              ],
            ),
          ),
          _sectionTitle(context, '外观与权益'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: const Text('深色模式'),
                  value: s.darkMode,
                  onChanged: (v) => app.updateSettings(s.copyWith(darkMode: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.workspace_premium_outlined),
                  title: const Text('Pro 权益（复刻版）'),
                  subtitle: Text(
                    s.proUnlocked ? '已解锁全部 Pro 功能（本地模拟，无内购）' : '免费模式（仅用于测试门禁）',
                  ),
                  value: s.proUnlocked,
                  onChanged: (v) =>
                      app.updateSettings(s.copyWith(proUnlocked: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Text(
              'iCost 复刻 · 本地优先记账\n反汇编参考：libapp.so (Flutter/Dart AOT) + Android 原生层',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
