# 智能记账模块实现说明

负责范围：`lib/features/smart/**` 与 `test/smart_*.dart`。
所有实现仅依赖现有 AppState API，不修改共享文件。

## 文件清单

| 文件 | 说明 |
|---|---|
| `lib/features/smart/ocr_service.dart` | OcrLine / OcrResult / OcrService（google_mlkit_text_recognition，中文脚本），错误中文可读，dispose 释放 |
| `lib/features/smart/screenshot_parser.dart` | ParsedBill 模型 + ScreenshotParser.parse：支付宝/微信/云闪付/通用单笔账单截图本地解析 |
| `lib/features/smart/bill_list_parser.dart` | BillListParser.parseList(OcrResult)：账单列表截图批量解析（按坐标聚行，无坐标时顺序兜底，去重） |
| `lib/features/smart/text_parser.dart` | TextBillParser.parse(String text, {DateTime? now})：智能文本记账自然语言解析 |
| `lib/features/smart/ai_bill_parser.dart` | AiBillParser：OpenAI 兼容 /chat/completions 调用 + 严格 JSON 解析（含代码围栏容错） |
| `lib/features/smart/smart_prefill.dart` | ParsedBill -> 预填 TransactionRecord 的公共 helper（分类/账户匹配、标签拆分） |
| `lib/features/smart/screenshot_recognize_page.dart` | ScreenshotRecognizePage(imagePath, fromShare)：OCR → 本地解析 →（可选 AI）→ 可编辑表单 → 保存 |
| `lib/features/smart/screenshot_import_page.dart` | ScreenshotImportPage：批量截图导入（pickMultiImage → OCR → BillListParser → 勾选清单 → 导入） |
| `lib/features/smart/smart_accounting_settings_page.dart` | SmartAccountingSettingsPage：全部开关、AI 配置、匹配规则说明、已学习映射、四个入口 |
| `lib/features/smart/smart_text_page.dart` | SmartTextPage(initialText)：文本输入 + 示例 chips → 解析 → TransactionEditorPage 预填 |
| `lib/features/smart/voice_record_page.dart` | VoiceRecordPage：speech_to_text 语音转文本 → 本地/AI 解析 → TransactionEditorPage 预填 |
| `test/smart_screenshot_parser_test.dart` | 16 组截图解析测试 |
| `test/smart_bill_list_parser_test.dart` | 7 组列表截图解析测试 |
| `test/smart_text_parser_test.dart` | 14 组智能文本测试 |
| `test/smart_ai_bill_parser_test.dart` | 5 组 AI JSON 解析测试 |

## ParsedBill 字段约定

```dart
ParsedBill {
  TxType type;            // expense / income / transfer；isRefund 时为 income
  int? amountCents;       // 实付金额（分），已扣优惠
  int? discountCents;     // 优惠金额（分）
  String? title;          // 商品/消费描述
  String? merchant;       // 商户名称
  String? note;           // 补充信息（如订单号）
  String? paymentMethod;  // 支付方式原文
  String? accountHint;    // 尾号（4 位）或支付方式文本，交给 AppState.matchAccountForPayment
  DateTime? dateTime;
  String? sourceApp;      // alipay / wechat / unionpay / generic
  String? categoryHint;   // 关键词分类提示（非强制）
  bool isRefund;
  double confidence;
  String? parserName;
  String rawText;
  String? reason;         // 失败原因（如“未识别到金额，解析终止”）
  String? abandonReason;  // 放弃解析原因（如“订单数据不完整（商品折叠+总价缺失）”）
}
```

**特别注意**：`ParsedBill.amountCents` 是**实付金额**；而 `TransactionRecord.amountCents` 的语义是
优惠前金额（`AppState.txPaidCents(tx) = amountCents - discountCents`）。
因此预填表单/草稿时用 `amountCents + discountCents` 填入“金额”字段，`discountCents` 填入“优惠”字段。

## ScreenshotParser 解析策略（纯 Dart，可单测）

1. 归一化全角数字/符号，合并 OCR 数字内空格。
2. 来源 App：`sourceApp` 显式传入优先；否则文案含 微信→wechat，支付宝/蚂蚁/花呗/余额宝→alipay，云闪付/银联→unionpay，否则 generic。
3. 金额候选：对每行收集 ¥/￥ 金额、X元、整行金额、锚点行数字四类候选，逐项打分：
   - 正锚点：实付 5.0 / 支付金额 4.5 / 订单金额 3.0 / 合计 2.0 / 金额 2.0
   - 负锚点：优惠、立减、红包、抵扣、积分、余额等大幅扣分
   - 有坐标时：bbox 高度（字号）越大加分；存在“订单金额 - 优惠 = 候选人”时给实付候选加权。
   - 退款：含“退款金额”行加权；类型 income，isRefund=true。
4. 时间：优先“时间/日期”锚点行；支持 2024年5月20日 12:30、2024-05-20 12:30:00、5月20日 09:15、今天/昨天/前天、仅 HH:mm。
5. 商户/标题：标签（商户全称/商户名称/收款方、商品说明/商品名称…）优先，否则取金额行上下相邻的最像商户的一行。
6. 支付方式：付款方式/支付方式/扣款方式/支付账户等标签行；“使用xx支付”；常见钱包关键词；尾号 via 尾号1234 / (4132) / **4132。
7. 失败：未识别到金额 → amountCents=null + `reason='未识别到金额，解析终止'`；检测到商品折叠/共N件 且无总价 → `abandonReason='订单数据不完整（商品折叠+总价缺失）'`。
8. confidence 由命中字段加权得出（0~1）。

## BillListParser 策略

- 有坐标：按 y 中心、容差 (median height × 0.55，至少 6) 聚成行，行内按 left 排序；
  行文本含带符号金额（`-18.00` / `+8000.00`）才视为金额行；带 + 为收入，- 为支出。
- 标题/日期：同行残留文字优先，否则前后 ±1~2 行找（跳过噪声行）；日期复用 ScreenshotParser.parseDateString。
- 噪声：全部账单、筛选、搜索、2024年5月、合计/总计、收支统计、微信支付、支付宝、云闪付等；
  合计行（`合计 -43.50`）会被跳过。
- 无坐标：按文本行顺序兜底（上一行标题、下一行日期）。
- 去重：amountCents|title|dateTime 完全相同只保留一条。
- 输出 `sourceApp` 按整段文本检测，`parserName='BillListParser'`。

## TextBillParser 策略

- 输入示例：`午饭 25 支付宝` / `打车 32.5 微信` / `工资 8000` / `昨天 超市 128.6 招行尾号4132` / `星巴克 38 花呗`。
- 日期：今天/昨天/前天、YYYY年M月D日、M月D日、YYYY-MM-DD、HH:mm；`now` 可注入。
- 类型：退款→income+isRefund；转账语义→transfer；工资/奖金/收入等→income；默认 expense。
- 金额：¥ 前缀 > X元 > 金额/实付标签 > 纯数字；先处理 满x减y（amount=x-y，discount=y）与 优惠N。
- 账户：`尾号` 4 位（accountHint=4132）、支付宝/微信/花呗/余额宝/信用卡/储蓄卡等关键词 → paymentMethod+accountHint。
- 描述：清掉日期/金额/账户词/动作词后的剩余文本。
- 缺金额 / 缺描述 → amountCents=null 或 title=null，`reason` 给出提示文案；文本为空 → reason=请输入记账文本。
- categoryHint 复用 seed_data 的 kCategoryKeywords/kIncomeCategoryKeywords。
- `TextBillParser.examples` 供 UI chips 使用。

## AiBillParser

- `AiBillParser(baseUrl, apiKey, model).parse(ocrText)`：POST `{baseUrl}/chat/completions`（自动补 /v1、/chat/completions），
  OpenAI chat messages 结构，temperature=0，systemPrompt 要求严格 JSON 字段：
  type, amount, discount, title, merchant, payment_method, date, category_hint。
- 响应取 choices[0].message.content → `parseAiJson`（`extractJsonObject` 容错 Markdown 代码围栏/前后说明文字）。
- 错误全部抛出 `AiBillParserException`（中文：未配置 API Key、超时、网络异常、HTTP 状态、非 JSON、无有效金额…）。
- 不消费配额：调用方必须先 `appState.consumeAiQuota()` 成功后再调。
- 可注入 `client` 便于测试（static parseAiJson 纯函数已测）。

## 页面行为

### ScreenshotRecognizePage
- initState → postFrame：`_imageSize` 宽高比 > 6 → “检测到截图过长，请使用正常屏幕尺寸截图后重新选择” (不 OCR)。
- OCR → `ScreenshotParser.parse`；无金额且 `appState.canUseAiNow` → 自动 `consumeAiQuota()` 后 AI。
- 可编辑：类型 ChoiceChip（onlyExpenseIncome 时隐藏转账，转换类型）、金额、优惠、一级/二级分类 dropdown、
  账户 dropdown（transfer 时转出/转入）、日期时间（日期+时间 picker）、标题、商户、备注、标签、待报销开关、保存截图到账单开关。
- 匹配：`SmartPrefill.matchCategory`（appState.resolveCategoryMatch）、`SmartPrefill.matchAccount`（appState.matchAccountForPayment）。
- 保存：`parseMoneyToCents` 校验 → 如开启保存截图复制到 `getApplicationDocumentsDirectory()/bill_images/smart_<ms><ext>` → 构造 TransactionRecord
  （source='smart_screenshot'，imagePaths 最多 3，claimStatus pending/none）→ `addTransaction` → `learnSmartMapping(sourceText, categoryId, accountText, accountId)` → SnackBar → pop(true)。
- AI 按钮（AppBar）可手动重试 AI。
- 保存时折扣：金额输入=优惠前金额，优惠=discountCents。

### ScreenshotImportPage
- 空态 → 选择图片（image_picker.pickMultiImage）→ 解析中（进度）→ 可勾选列表：
  每条可编辑金额/标题/日期（showDatePicker），顶部可选目标账本 + 统一账户 override（下拉），全选/取消。
- 底部“导入 N 条账单”→ 逐条 addTransaction（source='screenshot_import'，可能用 resolveCategoryMatch 自动分分类）→ pop(true)。
- 失败提示：未识别到账单 → SnackBar；有图片失败 → 显示消息。

### SmartAccountingSettingsPage
- 开关（updateSettings）：smartScreenshotEnabled、shareImageEnabled、saveScreenshotToBill、useAiMatching、
  onlyExpenseIncome、preferSubCategory、onlySubCategory。
- AI 配置：baseUrl/model/API key/dailyLimit 输入，今日已用/剩余，重置计数（resetAiUsage）。
- 账户匹配规则说明（尾号匹配/文本包含匹配，带官方示例文案）。
- 已学习映射列表（learnedMappingsForCurrentBook，删除单条 removeLearnedMapping / 清空 clearLearnedMappings）。
- 入口：截图识别（pickImage → ScreenshotRecognizePage）、截图导入、智能文本、语音记账；平台触发说明卡片。

### SmartTextPage / VoiceRecordPage
- SmartTextPage：示例 chips 填充 → `TextBillParser.parse` → 有金额 → `SmartPrefill.draftFromBill(source:'smart_text')` → TransactionEditorPage(initial: draft)
  → 返回 true 显示已保存（可 autoReturnAfterSmartBookkeeping 时 pop）。
- AI 按钮：`appState.canUseAiNow` 检查 → `consumeAiQuota()` → `AiBillParser.parse`。
- VoiceRecordPage：speech_to_text.initialize（onStatus/onError），尝试 locale zh_CN / zh_Hans_CN / 任意 zh；
  开始/停止录音，实时显示 recognizedWords；转写后本地解析（必要时 AI）→ TransactionEditorPage 预填；
  失败提示（未授权/无识别内容/识别失败）；手动输入入口 push SmartTextPage(initialText: 语音文本)。

## 验证

```
/root/icost/toolchains/flutter/bin/flutter analyze lib/features/smart   # No issues found
/root/icost/toolchains/flutter/bin/flutter test test/smart_*_test.dart  # 42 tests passed
```

## 已接入点（由主代理写入，不改动）
- `lib/app.dart`：ScreenshotRecognizePage(imagePath:..., fromShare: true) / SmartTextPage(initialText:...)
- `lib/features/settings/settings_page.dart`、`lib/features/home/home_page.dart`：四个入口常量与类名一致。
- `lib/features/transactions/transaction_editor_page.dart`：`TransactionEditorPage({super.key, this.initial})`，initial.id=='' 新建预填。

## 遗留 / 注意
- AI 调用为真实网络请求，需要用户在智能记账设置里填写 baseUrl/model/API key。
- OCR 依赖 google_mlkit_text_recognition 原生插件，单元测试只覆盖纯 Dart 解析；OcrService 仅在真机/模拟器可跑。
- 页面 UI 未写 widget test（需要 provider 与插件）；解析器逻辑覆盖充分。
- ParsedBill.amountCents（实付）与 TransactionRecord.amountCents（优惠前）语义不同，页面已做换算。


## 平台补充（主代理集成）
- Android：OcrService 使用 google_mlkit_text_recognition + `com.google.mlkit:text-recognition-chinese:16.0.1`（已在 android/app/build.gradle.kts 添加），TextRecognitionScript.chinese。
- iOS：ML Kit Flutter 插件的 iOS 端仅支持拉丁字符，因此 OcrService 在 `Platform.isIOS` 时通过 MethodChannel `icost_clone/ocr` 调用 AppDelegate.swift 中的原生 Vision OCR（VNRecognizeTextRequest，zh-Hans/zh-Hant/en-US），返回与 ML Kit 同构的 OcrResult。iOS 部署目标提升为 16.0。
- Android 分享：MainActivity（FlutterFragmentActivity，兼容 local_auth）接收 ACTION_SEND image/* 与 text/plain，暂存 cacheDir/shared_images 并经 `icost_clone/share` 通道传给 Flutter。
