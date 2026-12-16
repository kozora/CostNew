import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../state/app_state.dart';
import 'ai_bill_parser.dart';
import 'screenshot_parser.dart';
import 'smart_prefill.dart';
import 'smart_text_page.dart';
import 'text_parser.dart';
import '../transactions/transaction_editor_page.dart';

/// 语音记账：speech_to_text 语音转文本 -> 本地/AI 解析 -> 预填记账页。
class VoiceRecordPage extends StatefulWidget {
  const VoiceRecordPage({super.key});

  @override
  State<VoiceRecordPage> createState() => _VoiceRecordPageState();
}

class _VoiceRecordPageState extends State<VoiceRecordPage> {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _initialized = false;
  bool _listening = false;
  bool _aiLoading = false;
  bool _opening = false;
  String _text = '';
  String? _error;
  String? _localeId;

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  @override
  void dispose() {
    _speech.cancel();
    super.dispose();
  }

  Future<void> _initSpeech() async {
    try {
      final ok = await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => _error = '语音识别不可用，请检查麦克风权限');
        return;
      }
      String? id;
      try {
        final locales = await _speech.locales();
        for (final want in const ['zh_CN', 'zh_Hans_CN']) {
          for (final l in locales) {
            if (l.localeId == want) {
              id = want;
              break;
            }
          }
          if (id != null) break;
        }
        if (id == null) {
          for (final l in locales) {
            if (l.localeId.toLowerCase().contains('zh')) {
              id = l.localeId;
              break;
            }
          }
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _initialized = true;
        _localeId = id ?? 'zh_CN';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '语音识别启动失败，请重试');
    }
  }

  void _onStatus(String status) {
    if (!mounted) return;
    if (status == 'done' || status == 'notListening') {
      if (_listening) setState(() => _listening = false);
    }
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted) return;
    setState(() {
      _listening = false;
      _error = '语音识别失败：${e.errorMsg}';
    });
  }

  void _onResult(SpeechRecognitionResult result) {
    if (!mounted) return;
    setState(() => _text = result.recognizedWords);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _toggle() async {
    if (!_initialized) {
      _snack('语音识别尚未就绪，请稍候重试');
      return;
    }
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    setState(() {
      _error = null;
      _text = '';
    });
    try {
      await _speech.listen(
        onResult: _onResult,
        listenOptions: stt.SpeechListenOptions(
          localeId: _localeId,
          partialResults: true,
          listenFor: const Duration(seconds: 60),
          cancelOnError: true,
        ),
      );
      if (!mounted) return;
      setState(() => _listening = _speech.isListening);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _error = '语音识别启动失败，请重试';
      });
    }
  }

  Future<void> _parseAndOpen() async {
    if (_opening || _aiLoading) return;
    final text = _text.trim();
    if (text.isEmpty) {
      setState(() => _error = '未识别到语音内容，请重试');
      return;
    }
    final bill = TextBillParser.parse(text, now: DateTime.now());
    if (!bill.hasAmount) {
      setState(() => _error = bill.reason ?? '请补充金额和记账商品的描述');
      final appState = context.read<AppState>();
      if (appState.canUseAiNow) await _runAi();
      return;
    }
    await _openEditor(bill);
  }

  Future<void> _openEditor(ParsedBill bill) async {
    if (_opening) return;
    _opening = true;
    final appState = context.read<AppState>();
    final draft = SmartPrefill.draftFromBill(
      appState: appState,
      bill: bill,
      source: 'smart_voice',
    );
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => TransactionEditorPage(initial: draft)),
    );
    if (!mounted) return;
    _opening = false;
    if (saved == true) {
      _snack('已保存');
      if (context.read<AppState>().settings.autoReturnAfterSmartBookkeeping) {
        Navigator.of(context).pop(true);
      }
    }
  }

  Future<void> _runAi() async {
    if (_aiLoading || _opening) return;
    final text = _text.trim();
    if (text.isEmpty) {
      setState(() => _error = '未识别到语音内容，请重试');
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
      _error = null;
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
      await _openEditor(bill);
    } on AiBillParserException catch (e) {
      if (!mounted) return;
      setState(() {
        _aiLoading = false;
        _error = e.message;
      });
      _snack(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiLoading = false;
        _error = 'AI 识别失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('语音记账')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 8),
          Center(
            child: IconButton.filled(
              iconSize: 56,
              onPressed: _toggle,
              icon: Icon(_listening ? Icons.stop : Icons.mic),
            ),
          ),
          const SizedBox(height: 8),
          Center(child: Text(_listening ? '正在聆听，请说话...' : '点击麦克风开始说话')),
          if (_localeId != null)
            Center(
              child: Text(
                '识别语言：$_localeId',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.orange)),
          ],
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '识别文本',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(_text.isEmpty ? '（识别文本将显示在这里）' : _text),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _aiLoading || _opening || _text.trim().isEmpty
                      ? null
                      : _parseAndOpen,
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
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SmartTextPage(initialText: _text.trim()),
              ),
            ),
            child: const Text('改用手动输入（智能文本记账）'),
          ),
          const SizedBox(height: 16),
          Text(
            '今日 AI 剩余次数：${appState.aiRemainingToday} / ${appState.settings.aiDailyLimit}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const Text(
            '语音输入同样需要包含金额和记账商品的描述。',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
