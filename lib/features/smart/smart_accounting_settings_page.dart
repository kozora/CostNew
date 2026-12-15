import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../state/app_settings.dart';
import 'screenshot_import_page.dart';
import 'screenshot_recognize_page.dart';
import 'smart_text_page.dart';
import 'voice_record_page.dart';

/// 智能记账设置页：开关、AI 配置、账户匹配规则、已学习映射、各入口。
class SmartAccountingSettingsPage extends StatefulWidget {
  const SmartAccountingSettingsPage({super.key});

  @override
  State<SmartAccountingSettingsPage> createState() =>
      _SmartAccountingSettingsPageState();
}

class _SmartAccountingSettingsPageState
    extends State<SmartAccountingSettingsPage> {
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _limitCtrl;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>().settings;
    _baseUrlCtrl = TextEditingController(text: s.aiBaseUrl);
    _modelCtrl = TextEditingController(text: s.aiModel);
    _apiKeyCtrl = TextEditingController();
    _limitCtrl = TextEditingController(text: '${s.aiDailyLimit}');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final key = context.read<AppState>().aiApiKey;
    if (_apiKeyCtrl.text.isEmpty && key.isNotEmpty) {
      _apiKeyCtrl.text = key;
    }
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _limitCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _update(AppSettings Function(AppSettings) f) async {
    final appState = context.read<AppState>();
    await appState.updateSettings(f(appState.settings));
  }

  Future<void> _saveAiConfig() async {
    final appState = context.read<AppState>();
    final s = appState.settings;
    final limit = int.tryParse(_limitCtrl.text.trim());
    final next = s.copyWith(
      aiBaseUrl: _baseUrlCtrl.text.trim().isEmpty
          ? s.aiBaseUrl
          : _baseUrlCtrl.text.trim(),
      aiModel: _modelCtrl.text.trim().isEmpty
          ? s.aiModel
          : _modelCtrl.text.trim(),
      aiDailyLimit: (limit == null || limit < 1) ? s.aiDailyLimit : limit,
    );
    await appState.updateSettings(next);
    await appState.setAiApiKey(_apiKeyCtrl.text.trim());
    if (!mounted) return;
    _snack('AI 配置已保存');
  }

  Future<void> _pickScreenshot() async {
    final picker = ImagePicker();
    XFile? file;
    try {
      file = await picker.pickImage(source: ImageSource.gallery);
    } catch (e) {
      _snack('选择图片失败：$e');
      return;
    }
    if (file == null || !mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ScreenshotRecognizePage(imagePath: file!.path),
      ),
    );
  }

  Future<void> _confirmClearMappings() async {
    final appState = context.read<AppState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空已学习映射'),
        content: const Text('确定清空当前账本的所有已学习分类/账户映射吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      appState.clearLearnedMappings();
      _snack('已清空已学习映射');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final s = appState.settings;
    final mappings = appState.learnedMappingsForCurrentBook;

    return Scaffold(
      appBar: AppBar(title: const Text('智能记账')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionTitle('智能记账入口'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.screenshot_monitor),
                  title: const Text('截图识别记账'),
                  subtitle: const Text('选择一张账单截图，OCR 识别后预填记账'),
                  onTap: _pickScreenshot,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.receipt_long),
                  title: const Text('截图导入'),
                  subtitle: const Text('一次选择多张账单列表截图，批量解析多条'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ScreenshotImportPage(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.text_fields),
                  title: const Text('智能文本记账'),
                  subtitle: const Text('输入一句话，例如：午饭 25 支付宝'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SmartTextPage()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.mic_none),
                  title: const Text('语音记账'),
                  subtitle: const Text('说话记账，自动转文本并解析'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const VoiceRecordPage()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          _sectionTitle('智能识别开关'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('智能截图记账'),
                  subtitle: const Text('开启后，可使用截图识别记账'),
                  value: s.smartScreenshotEnabled,
                  onChanged: (v) =>
                      _update((x) => x.copyWith(smartScreenshotEnabled: v)),
                ),
                SwitchListTile(
                  title: const Text('分享图片识别'),
                  subtitle: const Text('从系统分享面板将图片分享到本 App 时识别'),
                  value: s.shareImageEnabled,
                  onChanged: (v) =>
                      _update((x) => x.copyWith(shareImageEnabled: v)),
                ),
                SwitchListTile(
                  title: const Text('保存截图到账单'),
                  subtitle: const Text('开启后，将识别用的截图保存到账单中（最多 3 张）'),
                  value: s.saveScreenshotToBill,
                  onChanged: (v) =>
                      _update((x) => x.copyWith(saveScreenshotToBill: v)),
                ),
                SwitchListTile(
                  title: const Text('智能识别（BETA）'),
                  subtitle: const Text('开启后，将使用智能模型匹配分类/时间/备注等，需要更多执行时间'),
                  value: s.useAiMatching,
                  onChanged: (v) =>
                      _update((x) => x.copyWith(useAiMatching: v)),
                ),
                SwitchListTile(
                  title: const Text('仅识别收支'),
                  subtitle: const Text('开启后账单仅识别为收入或支出，转账识别结果改为收支'),
                  value: s.onlyExpenseIncome,
                  onChanged: (v) =>
                      _update((x) => x.copyWith(onlyExpenseIncome: v)),
                ),
                SwitchListTile(
                  title: const Text('优先识别二级分类'),
                  subtitle: const Text('优先匹配二级分类，未命中再匹配一级分类'),
                  value: s.preferSubCategory,
                  onChanged: (v) =>
                      _update((x) => x.copyWith(preferSubCategory: v)),
                ),
                SwitchListTile(
                  title: const Text('仅识别二级分类'),
                  subtitle: const Text('开启后一级分类不参与识别'),
                  value: s.onlySubCategory,
                  onChanged: (v) =>
                      _update((x) => x.copyWith(onlySubCategory: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          _sectionTitle('AI 识别配置（BETA）'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '今日已用 ${appState.aiUsedToday} 次 · 剩余 ${appState.aiRemainingToday} 次 · 每日上限 ${s.aiDailyLimit} 次',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _baseUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Base URL',
                      hintText: 'https://api.openai.com/v1',
                    ),
                  ),
                  TextField(
                    controller: _modelCtrl,
                    decoration: const InputDecoration(labelText: 'Model'),
                  ),
                  TextField(
                    controller: _apiKeyCtrl,
                    obscureText: _obscureKey,
                    decoration: InputDecoration(
                      labelText: 'API Key',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureKey
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                  ),
                  TextField(
                    controller: _limitCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '每日次数上限'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: _saveAiConfig,
                          child: const Text('保存 AI 配置'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          context.read<AppState>().resetAiUsage();
                          _snack('已重置今日 AI 使用次数');
                        },
                        child: const Text('重置计数'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '智能识别 BETA 阶段每日上限可配置；AI 识别次数每天重置。使用前请先开启“智能识别（BETA）”。',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          _sectionTitle('账户自动匹配规则'),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '银行卡支付 · 尾号匹配',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 4),
                  Text('示例：截图支付方式为“招商银行(4132)”，App 内存在名称包含“4132”的资产账户，则匹配该账户。'),
                  SizedBox(height: 12),
                  Text(
                    '非银行卡支付 · 文本包含匹配',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '示例：截图支付方式为“余额/花呗/零钱通”，App 内账户名称包含对应关键词即匹配，如“支付宝花呗账户”匹配“花呗”。',
                  ),
                  SizedBox(height: 8),
                  Text(
                    '存在多个候选账户时不会自动选择，请在记账页手动选择。',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              _sectionTitle('已学习映射（${mappings.length}）'),
              const Spacer(),
              if (mappings.isNotEmpty)
                TextButton(
                  onPressed: _confirmClearMappings,
                  child: const Text('清空'),
                ),
            ],
          ),
          Card(
            child: mappings.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      '暂无已学习映射。保存智能记账账单后会自动学习分类/账户映射。',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : Column(
                    children: [
                      for (final m in mappings)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            m.kind == 'category'
                                ? Icons.category_outlined
                                : Icons.account_balance_wallet_outlined,
                          ),
                          title: Text(
                            '${m.kind == 'category' ? '分类映射' : '账户映射'} · ${m.sourceText}',
                          ),
                          subtitle: Text(
                            '→ ${m.kind == 'category' ? (appState.categoryById(m.targetId)?.name ?? '已删除') : (appState.accountById(m.targetId)?.name ?? '已删除')} · 命中 ${m.hitCount} 次',
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => appState.removeLearnedMapping(
                              m.kind,
                              m.bookId,
                              m.sourceText,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 16),

          _sectionTitle('平台触发说明'),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('iOS：通过快捷指令（轻点背面/侧边按钮）、分享面板或相册选择截图触发；'),
                  SizedBox(height: 4),
                  Text('Android：通过系统分享面板或相册选择截图触发；'),
                  SizedBox(height: 4),
                  Text('本复刻：在 App 内的“智能记账”入口中选择截图进行识别。'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
  );
}
