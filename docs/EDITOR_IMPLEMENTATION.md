# 账单编辑与账单列表项 UI 实现说明（EDITOR）

## 文件清单

| 文件 | 内容 |
|---|---|
| `lib/widgets/pickers.dart` | `AccountPick`、`pickAccountSheet`、`pickCategorySheet`、`pickCurrencySheet` 共享选择器（Material 3 底部弹窗 + 搜索） |
| `lib/features/transactions/transaction_editor_page.dart` | `TransactionEditorPage({super.key, this.initial})` 账单编辑页（新建 / 编辑 / 新建预填） |
| `lib/features/transactions/transaction_editor_logic.dart` | 编辑页纯逻辑：`validateEditorFields`、`editorPaidCents`、`combinedPartsSumCents`、`parseTagInput`、`mergeTags` |
| `lib/features/transactions/transaction_filters.dart` | 可选：`TransactionFilter` 列表筛选纯逻辑 |
| `lib/widgets/transaction_tile.dart` | `TransactionTile({super.key, required this.tx, this.onTap, this.showBook = false})` 账单列表项 |
| `test/transaction_editor_logic_test.dart` | 编辑页校验逻辑单测 |
| `test/transaction_editor_page_test.dart` | 编辑页 widget 冒烟测试（新建/预填/编辑已有） |
| `test/transaction_tile_test.dart` | TransactionTile 前缀/颜色 + 无分类显示单测 |
| `test/transaction_filter_test.dart` | 可选筛选逻辑单测 |

## 关键约定

- `initial == null`：新建空白（`type=expense`，币种默认账本币种，日期时间默认当前）。
- `initial.id.isNotEmpty`：编辑已有 —— 保存走 `appState.updateTransaction`，并用
  `initial.toJson()` 合并全部字段 + `TransactionRecord.fromJson` 重建（copyWith 不能改 id、不能清空，所以不走 copyWith）。
- `initial.id.isEmpty`：新建预填 —— 用预填字段填充，保存时 `app.newId()` 生成新 id 并 `addTransaction`。
- 保存成功统一 `Navigator.pop(context, true)`；删除确认后 `appState.deleteTransaction` 并 pop(true)。
- 时区：`timezoneOffsetMinutes = _dateTime.timeZoneOffset.inMinutes`。
- 汇率：币种 != 账本币种时显示汇率提示，保存 `exchangeRate = appState.exchangeRateFor(currency, book.currency)`。
- 组合支付（仅支出）：`SwitchListTile「组合支付」` → 多行 账户 + 金额，可增删；
  校验分项合计 == 实付金额（`amountCents - discountCents`），保存到 `paymentParts`；
  开启组合支付时 `accountId=null`，与单账户互斥。
- 退款（仅已存在未删除的支出账单）：显示已退/可退金额；「退款」对话框
  （金额默认剩余可退、退款账户、日期时间、备注）→ `appState.addRefund`（捕获 ArgumentError 显示 message）；
  有退款记录时展示列表 +「取消全部退款」→ `appState.cancelRefunds`；
  有退款时整页表单 `IgnorePointer` + 提示「退款已入账，取消退款后可修改」，但退款区仍可操作。
- 报销（同上范围）：显示已报销金额，内联「报销」对话框 → `appState.addReimbursement`（可部分/超额），
  「取消报销」→ `appState.cancelReimbursements`。
- 待报销开关：`ClaimStatus.pending/none`；`claimStatus == done` 或已有报销记录时禁用。
- 图片最多 3 张：image_picker 相册/拍照 → 复制到应用文档目录 `bill_images/` 记录路径；
  可删；已有路径 Image.file 缩略图（errorBuilder 兜底）。
- 位置：geolocator 获取当前位置（服务/权限失败 SnackBar 提示），
  位置名称可编辑、可清除；保存 latitude/longitude/locationName。
- 另有：日期 showDatePicker + showTimePicker；备注/商户/标签（逗号或回车分隔 chips）；
  noBudget / noCount Switch；存为模板（appState.addTemplate）。
- TransactionTile：分类圆底图标、分类名/备注/商户、账户名（转账 A → B）、时间、
  金额（支出红 -、收入绿 +、转账蓝）、徽章（退款/已退款/待报销/已报销/分期/周期/图 n/位置/组合支付/showBook）、
  标签 chips；分类缺失显示「未分类」。

## 验证结果（2026-12-15）

- `flutter analyze lib/widgets/pickers.dart lib/widgets/transaction_tile.dart lib/features/transactions/`:
  仅 `package:flutter/material.dart` 弃用 info（与现有 core/theme.dart、icon_map.dart 一致），无 error/warning。
- `flutter test test/transaction_editor_logic_test.dart`：14 项全过。
- `flutter test test/transaction_editor_page_test.dart`：3 项 widget 冒烟全过。
- `flutter test test/transaction_tile_test.dart`：3 项全过。
- `flutter test test/transaction_filter_test.dart`：2 项全过。

## 遗留

- 依赖其他代理的 `AppState` / `models` 为已提供版本，未修改任何共享文件。
- 未与 `main.dart` 的 Provider 接线（主代理负责）；页面通过 `context.watch<AppState>()` / `context.read<AppState>()` 读取。
- 无外部网络依赖；定位/相册/相机在无权限时按失败提示处理。
