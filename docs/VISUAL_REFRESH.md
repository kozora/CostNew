# 视觉升级记录（2026-12-16，build-21）

用户反馈「界面太丑」后，联网取参考并重做视觉层。

## 参考来源

- TheSeeker Reference：Wallet App with Dark Green Balance Card and Transaction History（深绿余额卡 + 交易列表的首页语言）。
- iCost 记账 App Store 页（apps.apple.com/cn/app/icost记账）：绿色主色 + 简洁卡片的产品基调。
- 现代记账 App 通用语言：大渐变 hero 卡、装饰圆、胶囊月份切换、彩色功能入口、低饱和图表色板。

## 改动清单

### 全局主题（lib/core/theme.dart）

- 新增 token：`kHeroTop #2A9D72` / `kHeroBottom #14604A` / `kHeroAccent`、`kCardRadius 20`、`kCardShadowColor`、`kSoftShadow()`、`kQuickActionPalette`（紫/蓝/琥珀/玫红/青）。
- 卡片：16px 描边卡 → 20px 圆角无描边 + elevation 1 浅影。
- 底部导航：指示器改主色 14% 胶囊，标签 11px w600，高度 66。
- FAB：深绿圆钮 + elevation 4/8；chip 圆角 12 去描边。

### 首页（lib/features/home/home_page.dart）

- Hero 汇总卡：24px 圆角渐变 + 两个装饰半透明圆（ClipRRect 裁切）+ 外层投影；月份切换改 30px 圆形按钮；收/支加图标芯片（南西/东北箭头）；金额 24px w800；结余改半透明胶囊「本月结余」。
- 快捷入口：每入口独立配色，图标置 14% 透明度色圈，白卡柔影替代描边。
- 日分组：组头 w700；收/支合计改彩色小胶囊；分组容器 20px 圆角柔影；分隔线内缩 76、0.5px 半透明；滑删背景改品牌红。
- FAB 图标 28px；空状态图标入主色浅圈 + FilledButton CTA；预算进度条全圆角。

### 账单 tile（lib/widgets/transaction_tile.dart）

- 分类头像：实心白 icon → 浅色底（14% 透明度）+ 同色 icon，半径 21。
- 金额：titleMedium w700 + letterSpacing -0.2。

### 统计页（lib/features/stats/stats_page.dart）

- 月份切换：IconButton → 32px 圆形箭头芯片；「本月」→ 主色 12% 胶囊按钮。
- 图表色板：Material 原色 → 12 色低饱和现代色板。

## 验证

- `flutter analyze` 0 error / 0 warning（28 info 持平）。
- `flutter test` 129 全过（隐藏账户首页测试断言随新文案更新：查「本月结余」+ 三处 ¥0.00）。
- wasmdroid（Android 17 WASM）安装 build-21 APK：首页 hero 卡/彩色入口/日分组胶囊/tile 浅色头像/统计页胶囊切换全部生效，旧数据保留。
  截图：/root/rea/build21-home.png、/root/rea/build21-stats.png。
