# 功能代码审查报告

日期：2026-12-16
范围：lib/state、lib/models、lib/services、lib/features（交易编辑、智能截屏/解析、币种汇率、统计、预算、分期、周期等）
方法：flutter analyze（0 error / 0 warning / 26 info，均为 Flutter 3.50 的 flutter/material 弃用提示与风格 info）+ flutter test（115 项全过）+ 手工静态审查。

## 结论

核心记账链路结构清晰，账本/账户/分类/交易/预算/分期/周期/退款/报销/智能截屏的状态更新与持久化一致；未发现阻塞发布的问题。本轮顺带修复 6 个可复现的健壮性/可访问性问题，并新增 6 个单测。

## 已修复

| 级别 | 发现 | 位置 | 修复 |
|---|---|---|---|
| High | setCurrencyRate 接受 NaN/Infinity（`NaN <= 0` 为 false），会把汇率表污染成 NaN，后续所有换算变成 NaN | lib/state/app_state.dart setCurrencyRate；currencies_page 两个对话框 | 增加 `isFinite` 校验；CNY 固定为 1.0；测试覆盖 |
| High | 汇率只有内置静态默认值，没有在线更新入口 | lib/features/currencies/currencies_page.dart | 新增「在线汇率」卡片与「更新汇率」按钮；新增 ExchangeRateService：open.er-api.com（主，166 币种/无 key）→ frankfurter.dev（备，ECB）；反转 api 的 1 CNY = X 口径为 App 的 1 X = ? CNY 口径；失败提示 |
| Med | 汇率更新无时间/来源记录 | AppSettings + AppState.refreshCurrencyRates | 新增 currencyRatesUpdatedAt / currencyRatesSource，页面显示上次更新时间与来源 |
| Med | 颜色硬编码：black54 在深色 1.07:1、black45 在白色 3.35:1、white70 在 #2E7D5B 3.32:1，不达 iOS 4.5:1 | home/settings/data/app | 替换为 colorScheme.onSurfaceVariant / Colors.white / 摘要卡白字 |
| Med | 分类颜色选择块 28×28 < 44pt 触控目标；部分 bottom sheet 无 drag handle | categories_page.dart; home_page.dart | 外层 44×44 InkWell 包裹；showDragHandle: true |
| Low | 主题缺少统一字号/导航栏/dark 背景 | lib/core/theme.dart | 按 HIG 设 17/15/13/11 字号阶梯、NavigationBarTheme、语义 surface/outline、深色 scaffold 背景 |

## 未改但建议后续

- lib/features 内约 31 处 Colors.grey.shade600/700 仍只在浅色下可读；下轮统一换 onSurfaceVariant（本轮先修 4 个 P0 文件）。
- AppState.rateOf 对未知币种默认按 1.0 处理；建议设置页对缺失汇率显示「请先添加」。
- 文本字号仍有大量 inline fontSize: 12；建议用 ThemeData.textTheme 的 token。
- 无法在本地跑 iOS/Android 真机；发布走 GitHub Actions（ubuntu-latest + macos-15-intel 免费 runner）。

## 验证

- `flutter analyze`: 0 error, 0 warning, 27 info。
- `flutter test --concurrency=4`: 117 passed（新增 test/exchange_rate_service_test.dart 6 项：解析反转、主接口、fallback、AppState 写回、NaN 拒绝）。

## 2026-12-16 第二轮：重复导入修复

- 新增 AppState.transactionFingerprint / findDuplicateTransactions：同账本+同类型+同金额+同币种+同一天+同账户+同备注+优惠/手续费+标签相同视为重复。
- TemplateImportService.importRows 新增 skippedDuplicates 计数，重复行自动跳过；DataPage 确认框加重复判定说明，导入结果提示「跳过 N 条重复导入（已导入过）」。
- ScreenshotImportPage 导入前逐条查重，重复则跳过并提示「已导入 X 条，跳过 Y 条重复账单」；全部重复时显示「所选 N 条账单已导入过，未重复导入」。
- ScreenshotRecognizePage 单张截图保存时如发现重复，弹窗「可能重复导入 → 返回修改 / 仍要保存」。
- 新增 2 个回归测试，flutter test 117 passed。
- Android 发布改为持久签名：CI 从 GitHub Secrets 解码自签名 keystore（ANDROID_KEYSTORE_BASE64 / PASSWORD / ALIAS / KEY_PASSWORD），后续版本可直接覆盖安装；无 secret 的本地构建回退 debug 签名。