import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import 'ai_bill_parser.dart';
import 'screenshot_parser.dart';
import 'smart_prefill.dart';
import 'text_parser.dart';
import '../transactions/transaction_editor_page.dart';

/// 智能文本记账：输入自然语言 -> 本地解析（或 AI）-> 预填记账页。
class SmartTextPage extends StatefulWidget {
  final String? initialText;

  const SmartTextPage({super.key, this.initialText});

  @override
  State<SmartTextPage> createState() => _SmartTextPageState();
}

class _SmartTextPageState extends State<SmartTextPage> {
  late final TextEditingController _textCtrl;
  bool _aiLoading = false;
  bool _opening = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialText ?? '');
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _parseLocal() async {
    if (_opening) return;
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _message = '请输入记账文本');
      return;
    }
    final bill = TextBillParser.parse(text, now: DateTime.now());
    await _handleBill(bill);
  }

  Future<void> _handleBill(ParsedBill bill) async {
    if (!mounted || _opening) return;
    if (!bill.hasAmount) {
      setState(() => _message = bill.reason ?? '记账文本需包含金额和记账商品的描述');
      return;
    }
    setState(() {
      _message = null;
      _opening = true;
    });
    final appState = context.read<AppState>();
    final draft = SmartPrefill.draftFromBill(
      appState: appState,
      bill: bill,
      source: 'smart_text',
    );
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => TransactionEditorPage(initial: draft)),
    );
    if (!mounted) return;
    setState(() => _opening = false);
    if (saved == true) {
      _snack('已保存');
      if (context.read<AppState>().settings.autoReturnAfterSmartBookkeeping) {
        Navigator.of(context).pop(true);
      }
    }
  }

  Future<void> _runAi() async {
    if (_aiLoading || _opening) return;
    final text = _textCtrl.text.trim();
    if (text.isEmpty) {
      setState(() => _message = '请输入记账文本');
      return;
    }
    final appState = context.read<AppState>();
    if (!appState.canUseAiNow) {
      final msg = appState.aiRemainingToday <= 0
          ? '今日 AI 识别次数已用完，明天可继续使用'
          : '未开启 AI 识别或未配置 API Key，请到智能记账设置中配置';
      _snack(msg);
      return;
    }
    if (!appState.consumeAiQuota()) {
      _snack('今日 AI 识别次数已用完，明天可继续使用');
      return;
    }
    setState(() {
      _aiLoading = true;
      _message = null;
    });
    try {
      final parser = AiBillParser(
        baseUrl: appState.settings.aiBaseUrl,
        apiKey: appState.aiApiKey,
        model: appState.settings.aiModel,
      );
      final bill = await parser.parse(text);
      if (!mounted) return;
      setState(() => _aiLoading = false);
      await _handleBill(bill);
    } on AiBillParserException catch (e) {
      if (!mounted) return;
      setState(() {
        _aiLoading = false;
        _message = e.message;
      });
      _snack(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiLoading = false;
        _message = 'AI 识别失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('智能文本记账')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _textCtrl,
            autofocus: widget.initialText == null,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: '例如：午饭 25 支付宝',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '文本需包含金额和记账商品的描述，例如：午饭 25 支付宝',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final e in TextBillParser.examples)
                ActionChip(
                  label: Text(e),
                  onPressed: () {
                    _textCtrl.text = e;
                    _textCtrl.selection = TextSelection.collapsed(
                      offset: _textCtrl.text.length,
                    );
                    setState(() => _message = null);
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _aiLoading || _opening ? null : _parseLocal,
                  child: const Text('解析并记账'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _aiLoading || _opening ? null : _runAi,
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
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!, style: const TextStyle(color: Colors.orange)),
          ],
          const SizedBox(height: 16),
          Text(
            '今日 AI 剩余次数：${appState.aiRemainingToday} / ${appState.settings.aiDailyLimit}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
