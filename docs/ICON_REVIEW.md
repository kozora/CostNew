# 图标审查报告（2026-12-16）

范围：启动图标（Android / iOS）、内建图标映射表、图标选择器、图标资源引用与测试覆盖。
审查方式：静态检查资源树与 `icon_map.dart`、PNG 尺寸/色彩模式校验、全量 `flutter analyze` / `flutter test`。

## 审查结论（修复前）

| 级别 | 发现 | 证据 | 影响 |
|---|---|---|---|
| P1 | Android/iOS 启动图标仍是 Flutter 模板默认蓝色 Logo | `mipmap-*/ic_launcher.png`、`Icon-App-1024x1024@1x.png` 视觉检查均为 Flutter 标志；文件时间/尺寸也是模板默认值 | 桌面与设置里显示 Flutter 图标，缺少产品识别 |
| P1 | Android 缺自适应图标与圆形图标 | res 下只有 legacy mipmap PNG，无 `mipmap-anydpi-v26`；AndroidManifest 只有 `android:icon`、无 `roundIcon` | Android 8+ 无自适应/主题图标，圆形启动器无独立资源 |
| P2 | 图标选择器不完整：`kIconMap` 48 个键，`kSelectableIcons` 39 个 | 差集：attach_money、currency_exchange、directions_subway、flight、help_outline、house、menu、train、wallet | 这些图标存在但用户在分类/账户/账本里选不到 |
| P2 | 部分图标选择格触控面积 < 44×44 | 分类图标格约 30×30（padding 6 + icon 18）；账本图标格 36×36 | 手指难点中，易误触相邻图标 |
| P3 | 未知图标名静默回退为 category，缺少别名兼容 | `iconFor(name) => kIconMap[name] ?? Icons.category` | 旧备份或导入数据中的常见别名会显示成通用图标 |
| N/A | 所有代码内 `Icons.xxx` 常量都存在 | `flutter analyze` 0 error；无编译期缺失 | 无缺失的内建 Material 图标 |

## 已修复

1. **品牌启动图标（自绘）**：生成脚本 `scripts/generate_app_icons.py`，设计为绿色渐变底、白色账本与金色 ¥ 硬币。
   - iOS：写入 `AppIcon.appiconset` 的全部 15 个 PNG（Contents.json 中的尺寸逐一校验；1024 为 RGB、无透明通道）。
   - Android legacy：`mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`（48/72/96/144/192），新增 round 版本。
   - Android adaptive：各密度 `ic_launcher_foreground.png`（108dp 基准）+ `mipmap-anydpi-v26/ic_launcher.xml` / `ic_launcher_round.xml` + `drawable/ic_launcher_background.xml`；Manifest 增加 `android:roundIcon`。
   - 安全区校验：foreground alpha 包围盒 (122,110)-(332,327) 位于 432×432 画布中央，圆形遮罩预览完整。
2. **补齐图标选择器**：`kSelectableIcons` 与 `kIconMap` 现在完全一致（48 = 48），9 个漏选项已补入。
3. **图标别名与回退**：新增 `kIconAliases`（food→restaurant、cash→payments、bank→account_balance 等 15 个常见旧名），`iconFor(name, fallback: ...)` 支持指定缺省图标；未知值回退 category，不再静默丢图标。
4. **触控面积**：分类图标格、账本图标格统一放大到 44×44。
5. **回归测试**：新增 `test/icon_map_test.dart` 4 项：选择器覆盖全部映射、默认分类/账户图标全部可解析、别名/未知回退、Android/iOS 图标文件齐全。

## 验证

- 资源尺寸校验脚本：Android 15 个 PNG 尺寸全部符合 mdpi/hdpi/xhdpi/xxhdpi/xxxhdpi；iOS 15 个 AppIcon 尺寸全部符合 Contents.json，1024 为 RGB。
- `flutter analyze`：0 error、0 warning、27 info。
- `flutter test`：**121 passed**（原 117 + 图标 4）。
- 预览图：docs/assets/app_icon_preview.png
