# iCost 复刻 · Apple Design 审计（依据 apple-design-skill）

依据：dickwu/apple-design-skill（本地克隆 /root/icost/apple-design-skill）
已阅读：SKILL.md；references/hig/{accessibility,typography,color,layout,designing-for-ios,lists-and-tables,tab-bars,buttons,sheets,settings,dark-mode}.md；references/cross-platform.md；references/tokens.md；并运行 scripts/contrast.mjs 测算对比度。
模式：Review（代码审计）；本轮只出审计与整改清单，不改 UI 代码，避免改动已验证的 IPA 源码基线。

## 总体判断

- 结构方向符合 HIG：顶部 AppBar 视作导航栏、底部 4 个 tab 的 NavigationBar（≤5 个、常驻、有文字标签）、主操作 FilledButton、设置页分组 + SwitchListTile、模态用 bottom sheet。
- 跨平台定位符合 cross-platform.md：一套 Material 3 共享设计，对 iOS 上的 Tab bar / sheet / 返回按 Flutter 约定实现，不强套 Cupertino 外观。
- 色彩非唯一信息载体：金额有 +/- 号 + 颜色、状态有徽章文字、分类有图标 + 名称，符合 accessibility.md“Nothing is conveyed by color alone”。
- 主要短板：存在硬编码颜色（深色模式对比度不达标）、正文小字号与大字版式未校验、部分点按目标 <44pt、部分卡片/背景在深色下未语义化。

## 主要问题与整改（按优先级）

### P0 · 深色模式硬编码颜色对比度失败
证据（contrast.mjs）：
- Colors.black54（rgba(0,0,0,.54)）在 #121212 深色背景 = 1.07:1（需 4.5:1）
- Colors.black45（rgba(0,0,0,.45)）在 #FFFFFF = 3.35:1（<4.5:1）
- Colors.white70（rgba(255,255,255,.70)）在 #2E7D5B 摘要卡 = 3.32:1（<4.5:1）
位置：lib/features/home/home_page.dart、features/settings/settings_page.dart、features/data/data_page.dart、app.dart（grep Colors.black54/black45 共 11 处）；摘要卡 Colors.white70 2 处。
依据：references/hig/accessibility.md › Vision（文字≤17pt ≥4.5:1）；references/hig/color.md › Inclusive color。
整改：一律改 Theme.of(context).colorScheme.onSurfaceVariant（或用 ColorScheme 的 secondary/tertiary 语义色）；摘要卡改用 onPrimary 且容器对比度满足 4.5:1；深色模式做一遍逐页检查（app 已提供深色模式开关）。

### P1 · 正文/辅助文字字号偏小
现状：fontSize 12 出现 45 次，13 出现 12 次，11 出现 12 次（lib 全局 grep）。列表主文案 13–14pt。
依据：references/hig/typography.md › Specifications：iOS 正文默认 17pt，最小 11pt；accessibility.md 默认 17pt。12pt 可作 caption，但不该作为主行文案。
整改：将 ListTile 标题/主金额用 textTheme.bodyLarge/titleMedium（17/15–17），次要信息用 bodySmall；不要靠全屏 12px；统一从 ThemeData.textTheme 取值而不是散落 hardcode。

### P1 · 点按目标 44×44pt 未保证
现状：分类管理页的颜色选择圆点 28×28、图标选择格 30×30（features/categories/categories_page.dart），快速操作磁贴 78 宽但高度约 50 可接受；部分小 IconButton 的 padding 6。
依据：references/hig/accessibility.md › Mobility：iOS 默认 44×44pt，最小 28×28pt。
整改：为颜色/图标选择格外层加 44×44 不可见 SizedBox / InkWell padding；小图标按钮 set constraints: BoxConstraints(minWidth:44,minHeight:44)。

### P1 · Dynamic Type / 大字号未验证
现状：Flutter Text 会随 MediaQuery.textScaler 缩放，但没有大字号测试；摘要卡/金额使用 FittedBox（缩字而非换行/重排）；摘要行内 “支出/收入/结余” 在 200% 字号可能溢出。
依据：references/hig/accessibility.md › Vision（支持至少 200% 文本放大）；typography.md › Supporting Dynamic Type。
整改：加 widget 测试 textScaleFactor=2.0 / 3.0 核心页面无溢出；减少 FittedBox 用于重要金额（改用 AutoSize 之上允许换行或 Flexible）；给 Row 中文本用 Expanded/Wrap；不要关闭 textScaler。

### P1 · 深色模式卡片/背景与输入框有硬编码
现状：多处 Card 默认白、部分 Container 白底仅适配浅色；AppTheme.dark 只是 ColorScheme.fromSeed(brightness: dark)，app.dart themeMode 跟随设置但许多固定颜色不会切换。
依据：references/hig/dark-mode.md › Dark Mode colors；color.md › Semantic color.
整改：所有背景 via colorScheme.surface / surfaceContainerHighest；不写 Colors.white 当背景；给 dark theme 设置 scaffoldBackgroundColor。

### P2 · 分组列表的节奏与密度
现状：卡片 + divider 的列表（HomeTab、Settings、DataPage）已分组；卡片 margin 16，radius 16，间距偏 Material 风。
依据：references/hig/lists-and-tables.md › Style；layout.md › Visual hierarchy。
整改：更接近 inset grouped：左右 16、组间距 28、组内 separator 不缩进或统一 16、radius 12–16、去掉过重阴影；顶部大标题 + 副标题的层次参照 designing-for-ios.md › Best practices。

### P2 · Tab bar / sheets / buttons 的平台习惯
现状：4 个底部 tab（明细/统计/资产/设置）常驻且带文字——符合 tab-bars.md；showModalBottomSheet 无 grabber/多 detent——iOS 可加 showDragHandle: true；FilledButton/OutlinedButton/TextButton 角色清楚。
依据：references/hig/tab-bars.md › Best practices；sheets.md › Anatomy；buttons.md › Role。
整改：showModalBottomSheet 统一 showDragHandle: true + useSafeArea: true；删除确认用 destructive(红) role（已部分做）；按钮文案用动词（保存/删除/取消 已符合）。

### P2 · 无障碍标签与语义
现状：许多 IconButton 带 tooltip（语义标签可读）；但自定义 QuickAction InkWell 卡片没有 Semantics(button: true,label:)，纯图标行、颜色圆点没有 label；字号可读性另见上条。
依据：references/hig/accessibility.md › Vision（每个 icon-only 控件都有屏幕阅读器文本标签）。
整改：为 QuickAction/颜色选择/图标选择 add Semantics(label:...) + MergeSemantics；为 SwitchListTile 保持 title 即可。

## 建议的下一迭代顺序
1. P0 硬编码颜色语义化 + 深色模式逐页验（contrast.mjs 复测）。
2. 字号 token 化（17/15/13/11 四档），Widget 测试 textScale 2.0。
3. 44×44 触控目标 + Semantics。
4. lists / sheets 的 HIG polish。
（本轮不动 UI 代码：当前 release 的 IPA 来自已成功构建的 build-10 源码；Android 恢复构建不改变 iOS 包。）
## 整改状态（2026-12-16）

本轮已落地 P0/P1 的一部分：
- 已修：4 个文件的 black54/black45/white70 硬编码颜色 → colorScheme.onSurfaceVariant / Colors.white；contrast.mjs 复测通过。
- 已修：分类颜色选择块改为 44×44 触控区；首页 2 个 bottom sheet 加 showDragHandle: true。
- 已修：Theme 字号阶梯 17/15/13/11、NavigationBarTheme、深色 scaffold 背景、card divider 语义色。
- 待做：其余页 Colors.grey.shade600/700 语义化、Dynamic Type 2.0 全页验证、Semantics label 补齐。
