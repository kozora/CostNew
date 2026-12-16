# iCost Pro 功能复刻（Flutter）

基于 iCost 安卓版（`iCost安卓.apk`，sha256 `be50c5d1d08f89902d120a3cfe0bdd687d210503894a51499aa5643e18e01cc8`）的逆向分析，使用 Flutter 轻量复刻 iCost 付费（Pro）功能，重点实现**智能截屏记账**。

- 应用源码：`/root/icost/app`
- 逆向证据与规格：`/root/icost/app/docs/`（原始报告在 `/root/icost/specs/`）
- 逆向工作目录：`/root/icost/`（JADX 反编译、Blutter Dart AOT 反汇编、Dart 字符串池等）

## 1. 功能覆盖（对应 iCost 会员对比表）

| Pro 功能 | 状态 | 实现位置/说明 |
|---|---|---|
| 多账本 | ✅ | `features/books/books_page.dart`，账本切换、添加/编辑、默认、归档、复制、删除；数据按账本隔离 |
| 多币种记录 | ✅ | 账单编辑可选币种并记录汇率快照；`features/currencies/currencies_page.dart` 维护对 CNY 汇率，并支持一键在线刷新（open.er-api.com 主 / frankfurter.dev 备） |
| 模板快捷记账 | ✅ | `features/templates/templates_page.dart`，首页模板 Chips，金额为 0 时打开补录 |
| 账单 Excel 导出 | ✅ | `services/export_service.dart` + `features/data/data_page.dart`，支持 XLSX/CSV、时间/账本过滤、分享文件 |
| 账户归档/隐藏 | ✅ | 资产页归档、隐藏、显示隐藏账户开关；隐藏账户账单默认从首页过滤 |
| URL Scheme | ✅ | `state/app_state_business.dart` 解析 `icost://expense|income|transfer|quick_record|asset_main|chart_main`，另扩展 `smart`、`screenshot` |
| 秒开模式 | ✅ | 设置开关；App 启动后直接进入记账页（外部 URL/分享启动时跳过） |
| 面容 ID / Touch ID 解锁 | ✅ | 设置中验证后开启；App 启动/从后台恢复时由 `local_auth` 验证，锁屏不展示数据 |
| 账单位置标记 | ✅ | 账单编辑页获取定位并保存位置名/经纬度 |
| 智能截屏记账 | ✅ | 见第 2 节（Android ML Kit 中文 OCR / iOS Vision OCR + 多级本地解析 + 可选 AI + 账户/分类匹配 + 确认页 + 保存截图） |
| 智能文本记账 | ✅ | `features/smart/text_parser.dart` + `smart_text_page.dart`，支持“午饭 25 支付宝”等 |
| 智能语音记账 | ✅ | `features/smart/voice_record_page.dart`，speech_to_text 中文转写后复用文本解析 |
| 组合支付 | ✅ | 账单编辑页多账户分摊，校验分项合计 = 实付金额；余额按分项扣减 |
| 账单图片 | ✅ | 账单编辑页最多 3 张（相册/拍照），复制到应用文档 `bill_images/` |
| 记账地图 | ✅ | `features/map/map_page.dart`，flutter_map + OpenStreetMap 展示有坐标的账单 |
| 消费分期 | ✅ | `features/installments/installments_page.dart` + `services/installment_calculator.dart`，每期本金+利息，尾期差额 |
| 账单分期 | ✅ | 同上，支持信用账户 + 还款账户，每期本金转账 + 利息支出 |
| 周期入账 | ✅ | `features/recurring/recurring_page.dart`，日/周/月/年 + 间隔，启动自动补账 |
| 分类预算 | ✅ | `features/budgets/budgets_page.dart`，总预算/分类预算、结转、不计预算排除、超支进度 |
| 账单退款 | ✅ | 账单编辑页内发起部分/全额退款、退款账户/时间校验、取消全部退款；统计冲减支出 |
| 存钱打卡 | ✅ | `features/savings/savings_page.dart`，目标、打卡、自动生成转账 |
| 标签功能 | ✅ | 账单编辑页多标签 Chips；不限制数量（Pro 已解锁） |
| 报销管理（免费） | ✅ | `features/claims/claims_page.dart` + 账单编辑页，待报销/部分/超额/取消 |
| 截图导入（免费） | ✅ | `features/smart/screenshot_import_page.dart`，支付宝/微信/云闪付账单列表截图批量解析 |

未包含（不在本次 Pro 重点或依赖系统服务）：灵动岛/小组件、iCloud 同步、第三方平台原始账单（微信/支付宝 XLSX）导入（已实现通用模板 CSV/XLSX 导入）、Android 无障碍自动弹出悬浮窗、iOS Share Extension。

## 2. 智能截屏记账（重点）

### 2.1 处理链路

```
选择截图/相册/拍照/相机（App 内）
  └ 或 Android 分享面板（ACTION_SEND image/* → MainActivity → MethodChannel）
  └ 或 iOS 快捷指令（截屏 → 提取文本 → icost://smart?text=...）
        ↓
OCR：Android 使用 google_mlkit_text_recognition + ML Kit 中文模型（text-recognition-chinese）；iOS 使用原生 Vision OCR（VNRecognizeTextRequest，zh-Hans/zh-Hant/en-US），避免 ML Kit Flutter 插件 iOS 端仅支持拉丁字符的问题
        ↓
本地解析 ScreenshotParser
  · 来源识别：支付宝 / 微信 / 云闪付 / 通用
  · 金额：多级候选打分（带符号行、关键词行、逐行扫描、日期前后段、锚点行）
  · 排除干扰：优惠/红包/立减/余额/退款/积分等
  · 字段：实付金额、优惠、商户/商品、时间、付款方式、类型、退款
        ↓
若本地无法识别金额且开启 AI：AiBillParser（OpenAI 兼容 /chat/completions）
  · 受每日配额 aiDailyLimit 限制（默认 20，AppState.consumeAiQuota）
        ↓
账户匹配（AppState.matchAccountForPayment）
  · 银行卡尾号：招商银行(4132) → 名称含 4132 的账户；多个候补不自动选
  · 文本包含：余额/花呗/零钱通 → 名称包含关键词的账户（如 支付宝花呗账户）
  · 支持学习映射（learnSmartMapping）
        ↓
分类推荐（AppState.resolveCategoryMatch）
  · 学习映射优先 → 分类名包含 → 关键词表 → “其他”；可配置优先/仅二级分类
        ↓
识别结果确认页（可改类型/金额/优惠/分类/账户/时间/备注/待报销/保存截图）
        ↓
保存：TransactionRecord(source: smart_screenshot) + 学习映射 + 可选复制截图到 bill_images/
```

### 2.2 两种“截图”入口的区别

- **智能截屏记账（单笔）**：支付成功页/账单详情页截图；识别后打开确认页。
- **截图导入（批量）**：支付宝/微信/云闪付“账单列表”截图；`BillListParser` 按坐标聚行，一次解析多条，勾选后导入。

### 2.3 平台触发方式

**Android（已实现原生桥接）**
- 截图后系统分享面板选择「iCost 复刻」→ `MainActivity` 复制 content URI 到 cache → Flutter 打开 `ScreenshotRecognizePage`。
- App 内：首页「智能截图」→ 相册选择/拍摄，或 Settings → 智能记账设置。
- 分享文本到 App 会打开 `SmartTextPage` 预填。
- 说明：iCost 原版 Android 还使用 AccessibilityService 自动读取支付页面并弹原生悬浮窗，本复刻未实现该辅助功能服务（需大量原生适配与悬浮窗权限），改用系统分享与 App 内入口。

**iOS（通过 URL Scheme + 系统快捷指令实现接近原版的自动触发）**
1. 把「智能截屏记账」作为一个快捷指令：
   - （可选）先截屏：添加「截屏」操作；或「选择照片」选最近截图。
   - 添加系统自带「从图像中提取文本」。
   - 添加「URL 编码」，输入为上一步文本，变量名为 `EncodedText`。
   - 添加文本：`icost://smart?text="EncodedText"`。
   - 添加「打开 URL」，输入上述文本。
2. 将快捷指令绑定到「轻点背面」（设置 → 辅助功能 → 触控 → 轻点背面 → 双击/三击）或 Action Button（iPhone 15 Pro 及以上）。
3. 触发后本 App 通过 `app_links` 收到 URL，打开智能文本识别页（本地解析/可选 AI）并进入记账确认页。

> 说明：iOS 上第三方 App 无法后台监听截屏；iCost 原版同样依赖快捷指令触发。App 内“智能截图”入口则直接对相册截图做 OCR（Android ML Kit 中文模型 / iOS 原生 Vision，均支持中文）。iOS 原生 Share Extension 未包含，使用上述快捷指令或 App 内选择即可覆盖同场景。

**AI 可选配置**：设置 → 智能记账设置 → 开启「AI 智能识别」，填入 OpenAI 兼容的 Base URL、模型名、API Key（存 Keychain/Keystore，不写入代码）。不配置时全部走本地规则，不会访问 iCost 的服务器；本项目不调用 iCost 的 `oneapi2.icostapp.com` 加解密接口。

## 3. 构建与运行

环境：Flutter 3.50.3 / Dart 3.14.3（本机路径 `/root/icost/toolchains/flutter`），Xcode（iOS）或 Android SDK。

```bash
cd /root/icost/app
flutter pub get
flutter analyze
flutter test
```

- **iOS**：`cd ios && pod install`（如使用 CocoaPods 插件），然后用 Xcode 打开 `ios/Runner.xcworkspace`，设置自己的 Team/Bundle ID 后签名运行。`Info.plist` 已配置 URL Scheme `icost`、相册/相机/麦克风/语音/定位/Face ID 权限文案与 DeepLinking 关闭（交由 app_links 处理）。Google ML Kit 通过 Swift Package Manager 引入，Flutter 3.50 新工程默认启用。
- **Android**：`cd android && ./gradlew assembleDebug` 或 `flutter build apk --debug`。MainActivity 已实现图片/文本分享接收；Manifest 已配置 `icost://`、分享 Intent Filter 与所需权限。
- 本环境为 Linux，无法本地编译 iOS/Android 原生壳；Dart 层已通过 `flutter analyze`（0 error）与全部 129 项测试。

## 4. 代码结构

```
lib/
  main.dart / app.dart            Provider 根、主题、锁屏、深链/分享/秒开协调
  models/models.dart              Book/Account/Category/TransactionRecord/Template/预算/分期/周期/存钱/映射
  data/data_store.dart            JSON 原子写入本地存储（MemoryDataStore 供测试）
  state/
    app_state.dart                查询、余额、统计、账本/账户/分类/账单/模板/预算 CRUD
    app_state_business.dart       退款、报销、分期、周期、存钱、URL Scheme、备份
    app_state_smart.dart          AI 配额、账户自动匹配、分类推荐、学习映射
  core/                           金额/日期/图标/默认分类/主题
  services/                       Excel/CSV 导出、模板导入、分期计算、周期日期
  widgets/                        共享选择器、账单列表项
  features/
    home/ transactions/ stats/ assets/ settings/
    smart/                         OCR、截屏解析、列表解析、文本解析、AI、确认/导入/设置/语音页
    books/ templates/ budgets/ installments/ recurring/ claims/ savings/ currencies/ map/ categories/ data/
```

## 5. 逆向与规格证据

- `app/docs/PRO_FEATURES_SPEC.md`：Pro 功能对比、字段、URL Scheme、导入/导出、退款/报销/分期/周期/预算规则、优先级与待确认问题。
- `app/docs/ANDROID_NATIVE_FLOW.md`：JADX 反编译 Android 原生层：Accessibility 自动记账链路、Paddle OCR PP-OCRv6 tiny/JNI 参数、ShareReceiveActivity、快捷入口、截图保存路径。
- `app/docs/SMART_IMPLEMENTATION.md`：智能模块解析策略、字段、测试与 UI 行为。
- `app/docs/EDITOR_IMPLEMENTATION.md`：账单编辑页、组合支付、退款/报销内联、图片/位置、模板保存。
- `app/docs/REVERSE_ENGINEERING.md`：逆向方法摘要（REA + JADX + Blutter）。

关键逆向结论（与 APK 对照）：
- 包名 `com.gostraight.smallAccountBook.fltandroid`，Flutter/Dart AOT（Dart 3.12.2、snapshot hash `ace654289f5abc240509fc941453ebc5`），Businness 逻辑在 `libapp.so`，代码符号已混淆但字符串可读。
- OCR：PaddleOCR Flutter，PP-OCRv6 tiny，det/rec/cls ONNX + `labels/ppocrv6_tiny_keys.txt`；JNI 输入 mean/scale/阈值等见原生报告。
- 账户匹配：尾号 4 位匹配 + 支付方式文本包含；分类映射按账本隔离并学习。
- AI：`oneapi2.icostapp.com/v3/workflows/run`，BETA 每日限额由服务端下发；本复刻改用本地规则 + 用户自配 OpenAI 兼容接口，默认不联网。
- 支付宝/微信/云闪付截图解析线索（金额锚点/时间坐标锚点/LocalParser 多策略/订单不完整放弃）已体现于 `ScreenshotParser`。

## 6. 验证记录

- `flutter analyze`：0 error（仅 Flutter 3.50 弃用提示等 info）。
- `flutter test`：129 项测试全部通过（AppState 核心、URL Scheme、退款/报销/分期/周期/预算、模板导入、全部页面 smoke、智能解析/文本/列表/AI JSON 解析）。
- 典型测试覆盖：账款余额与优惠/退款/组合支付、部分报销/补齐/取消、分期本金利息尾期差额、账单分期本金转账+利息支出、周期补账、分类预算与退款冲减、账户尾号/文本匹配与学习映射、URL 参数解析与错误处理、CSV 模板导入自动建分类/账户。

## 7. 已知限制与后续建议

1. 未实现 iCost 原生 Android 无障碍自动弹窗/悬浮窗、iOS Share Extension、灵动岛、小组件、iCloud 同步与第三方原始账单导入。
2. OCR 使用 Android ML Kit 中文模型 / iOS Vision，而非复刻 PaddleOCR PP-OCRv6 tiny；如需更高中文截图精度，可将 PaddleOCR 作为可选平台通道接入，解析层可直接复用。
3. AI 提示词/接口由用户自配；不同模型返回结构可能不同，`AiBillParser` 已做 JSON 围栏容错，但联网识别质量依赖所选模型。
4. 记账地图使用 OSM 公共瓦片，仅供个人轻量使用；生产分发建议自建/商用瓦片服务。
5. iOS/Android 原生壳未在 Linux 环境编译验证；首次在 Mac/Android Studio 构建时如遇依赖版本问题，以 `flutter pub get` + Pod/Gradle 提示为准。

## 生成 IPA（未签名，签名由你完成）

IPA 的编译链由 macOS + Xcode 提供；本工程已附带一键脚本与 CI 工作流，两种方式都会产出 `build/ios/ipa/iCostClone-unsigned.ipa`：

### macOS 本机（推荐）
```bash
cd /root/icost/app        # 或你拷贝到 Mac 后的工程目录
bash scripts/build_unsigned_ipa.sh
# 产物：build/ios/ipa/iCostClone-unsigned.ipa
```

脚本会执行：`flutter pub get` → `pod install` → `flutter build ios --release --no-codesign` → 打包 `Payload/Runner.app` 为未签名 IPA。

### GitHub Actions 远程构建
1. 把整个 `app` 目录推到 GitHub 仓库（默认分支 `main` 或 `master`）。
2. 仓库 Actions 中运行 `Build unsigned iOS IPA`（或 push 自动触发）。
3. 在运行记录的 Artifacts 下载 `iCostClone-unsigned-ipa`，解压得到 `iCostClone-unsigned.ipa`。

工作流见 `.github/workflows/build-release.yml`：push 默认构建 Android APK 并复用最近 Release 的 IPA 一起发布；需要重建 iOS 时通过 workflow_dispatch 勾选 build_ios（GitHub 免费标准 runner macos-15-intel）。

### 签名安装
- 你有自己的 Apple 开发者证书与描述文件时，用 Xcode 打开 `ios/Runner.xcworkspace`，配置 Runner 的 Team/Bundle ID，Product → Archive → Distribute App（Ad Hoc/Development），或
- 对已生成的未签名 IPA 使用 zsign 等重签工具，嵌入你的 `.mobileprovision` 与 `.p12` 后安装。

注意：iOS 端需要 iOS 16.0+；Xcode 15.3+；首次构建会通过 Swift Package Manager 拉取 Google ML Kit，保持网络畅通。


## Apple Design 审计

设计审计见 `docs/APPLE_DESIGN_AUDIT.md`（依据 apple-design-skill：HIG 可访问性、排版、颜色对比度、列表/标签栏/表单规范）。


## 在线汇率（免费接口）

- 设置 → 多币种与汇率 → 「更新汇率」按钮。
- 主接口：https://open.er-api.com/v6/latest/CNY（免费、无 API Key、166 币种、每日更新、带 time_last_update_unix）。
- 备用接口：https://api.frankfurter.dev/v1/latest?base=CNY（ECB 参考汇率，自动 fallback）。
- 口径反转：接口返回 1 CNY = X 外币 → App 使用 1 外币 = 1/X CNY；仅写入 kSupportedCurrencies。
- 更新后记录 currencyRatesUpdatedAt / currencyRatesSource；测试见 test/exchange_rate_service_test.dart。
- 代码审查：docs/CODE_REVIEW.md
- 重复导入保护：模板导入/截图批量导入自动跳过重复行并提示；单张截图保存遇到可能重复会弹窗确认。
- Android 签名：GitHub Actions 使用持久 release keystore（存在仓库 Secrets），同一签名可覆盖升级；本地 debug 构建仍回退 debug key。
- 图标审查与修复见 docs/ICON_REVIEW.md：补全品牌启动图标（Android adaptive/round + iOS AppIcon）、图标别名兼容、48 个图标全部可在选择器选中。

- 全功能交互逻辑审查见 docs/INTERACTION_REVIEW.md：隐藏账户口径、组合支付状态、模板/周期/分期校验、超额报销、截图币种与账户校验、应用锁外部唤起等 19 项修复，129 项测试通过。
