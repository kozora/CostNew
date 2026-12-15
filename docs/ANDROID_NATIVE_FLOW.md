# iCost Android 原生层逆向技术报告

> 样本：`/root/icost/sample/iCost.apk`（sha256 `be50c5d1...`）
> 包名：`com.gostraight.smallAccountBook.fltandroid`，versionName 1.2.1 / versionCode 261205002
> minSdk 24 / targetSdk 36；ABI 仅 `arm64-v8a`
> 证据来源：JADX 反编译（`jadx_out/sources`、`resources/AndroidManifest.xml`）、APK 资产清单、`extract/lib/arm64-v8a/*.so` 的符号/字符串，以及 REA+Ghidra 对 `libpaddle_ocr_jni.so` 的伪代码与常量分析。

---

## 0. 原生库与关键类地图

| 原生库 | 用途 | 证据 |
|---|---|---|
| `libpaddle_ocr_jni.so` | Paddle OCR v5/v6 ONNX 推理 JNI（det/rec/cls） | 导出 4 个 JNI 符号，链接 `libonnxruntime.so`、`libopencv_java4.so` |
| `libonnxruntime.so` | ONNX Runtime 1.24.3（`OrtGetApiBase@VERS_1.24.3`） | `readelf -Ws` / 字符串 |
| `libopencv_java4.so` | OpenCV（resize / warpPerspective / threshold / findContours） | JNI 导入符号 |
| `libspeechengine.so` | 字节跳动 SpeechEngine（ASR 流式识别，`SpeechEngineBridge` JNI） | 仅 `lh.k3`（voice_quick_record 通道）使用 |
| `libaudioeffect.so` | SpeechEngine 依赖的音频/语音处理库（SAMI/tts/asr、Jukedeck DSP、oboe） | `libspeechengine.so` 的 `DT_NEEDED`；无 Java 直接引用 |
| `libicost_heif.so` / `libicost_heif_core.so` / `libkvazaar.so` | HEIF/HEVC 编码（`LibheifEncoder.encode(Bitmap,path,quality)`） | `image/LibheifEncoder.java` |
| `libflutter.so` / `libapp.so` / `libdartjni.so` | Flutter 引擎、AOT Dart 业务、dart:jni | 常规 Flutter 结构 |
| `libdatastore_shared_counter.so` | AndroidX DataStore 共享计数器 | 常规依赖 |

关键原生类（全部在 `com.gostraight.smallAccountBook` 下）：

- `autobookkeeping.AutoBookkeepingAccessibilityService`（10008 行，核心状态机/事件处理）
- `autobookkeeping.entry.OcrScanTileService` / `OcrScanTriggerActivity`（手动触发入口）
- `autobookkeeping.pipeline.PaddleOcrNative`（**声明了 native recognize 但无调用点、JNI 库也未导出对应符号，属死代码/遗留**）
- `uh.a0`（无障碍截屏、裁剪、OCR 调度）、`uh.q`（OCR 引擎封装、文本后处理）
- `com.example.paddle_ocr_flutter.PaddleOcrFlutterPlugin`（实际 OCR JNI 封装 + Flutter 通道 `paddle_ocr_flutter`）
- `autobookkeeping.overlay.b`（13859 行，原生悬浮窗 UI/交互/保存回调）
- `autobookkeeping.overlay.BillOverlayImagePickerActivity` / `BillOverlayImageGrid`
- `autobookkeeping.fallback.AutoBookkeepingFallbackService`（前台兜底服务 + AI-only 请求）
- `autobookkeeping.fallback.AutoBookkeepingBillReceiver`（`BILL_DETECTED` 广播 → 兜底服务）
- `autobookkeeping.fallback.a`（账单 JSON 解析、AI 请求/签名/加解密）
- `autobookkeeping.keepalive.KeepAliveHelper` / `KeepAliveReceiver`
- `mh.m` / `mh.s`（无障碍自动修复，使用 `WRITE_SECURE_SETTINGS`）
- `ShareReceiveActivity`、`MainActivity`、`ICostApplication`
- `widget.*`（10 个 AppWidgetProvider + 配置 Activity）、`autobookkeeping.keepalive`、`lh.k3`（语音记账）
- `com.gostraight.smallAccountBook.icost.MainActivity`：仅 `extends FlutterActivity` 的空壳，无业务。

---

## 1. 截图识别 / 自动记账的完整原生触发链路

### 1.1 总览（三条入口 + 一条兜底）

```
[A] 无障碍事件（自动）
 onAccessibilityEvent(TYPE_WINDOW_STATE_CHANGED=32 / TYPE_WINDOW_CONTENT_CHANGED=2048)
   -> W1() 过滤 -> l1() -> R2()/O2()
   -> K5()/L5() 防抖调度 -> M5() -> c1(false) -> b1(false) attemptScan
   -> 读无障碍节点文本 -> vh.b.e() 预解析 -> R4()/Q4()
   -> (无金额/空树) A2().C() 截屏 -> uh.a0 -> Paddle OCR -> C4(ocrText)
   -> R4()/Q4() -> L6()/N6() -> 原生悬浮窗 overlay.b.Qa() 或兜底服务

[B] 手动（控制中心磁贴 / 应用内触发 Activity）
 OcrScanTileService.onClick() / OcrScanTriggerActivity("scan") -> i7()
   -> l5() 收起控制中心 -> l7() 轮询(50ms, 最多1500ms) -> M4(pkg)
   -> J4(directOcr = SDK>=30, manual=true, ...) -> L4()
   -> o5() -> A2().C() 截屏 OCR (SDK<30 或无 OCR 时走无障碍文本)

[C] 分享 / 手动选图
 ShareReceiveActivity -> MainActivity -> Flutter
 BillOverlayImagePickerActivity -> overlay 添加图片

[D] 兜底
 无障碍服务广播 BILL_DETECTED / 主界面 showNativeFallbackOverlay
   -> AutoBookkeepingBillReceiver / AutoBookkeepingFallbackService.F.a()
   -> 前台服务 AutoBookkeepingFallbackService -> 复用 overlay.b 显示/保存
```

### 1.2 权限与开关

**Manifest 相关权限**（`AndroidManifest.xml`）：

- `READ_MEDIA_IMAGES`、`READ_MEDIA_VIDEO`、`READ_MEDIA_VISUAL_USER_SELECTED`、`READ_EXTERNAL_STORAGE(maxSdk=32)`
- `SYSTEM_ALERT_WINDOW`（悬浮窗）
- `FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE`、`POST_NOTIFICATIONS`、`WAKE_LOCK`、`RECEIVE_BOOT_COMPLETED`
- `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`、`WRITE_SECURE_SETTINGS`（无障碍自动修复）
- `RECORD_AUDIO`（语音记账）、`ACCESS_FINE/COARSE_LOCATION`（语音记账位置）、`INTERNET`、`ACCESS_NETWORK_STATE`、`ACCESS_WIFI_STATE`
- `USE_BIOMETRIC`、`USE_FINGERPRINT`、`MODIFY_AUDIO_SETTINGS`、`WRITE_EXTERNAL_STORAGE`

**开关/配置存储**：`SharedPreferences("auto_bookkeeping_prefs")`（`autobookkeeping.b` 常量）：

| key | 含义 | 读取方法 |
|---|---|---|
| `enabled` | 智能记账总开关 | `b.r(ctx)` |
| `auto_popup` | 自动弹出（默认 true） | `b.m(ctx)` |
| `control_button_recognition_enabled` | 控制中心按钮识别开关 | `b.p(ctx)` |
| `supported_packages` | 支持 App 包名集合 | `b.f(ctx)`（默认 9 个：微信/支付宝/云闪付/京东/京东金融/美团/美团外卖/抖音/拼多多） |
| `notification_status` | 通知权限/状态记录 | `b.s(ctx)` |
| `save_bill_screenshot` | 是否保留账单截图 | `b.I(ctx)` |
| `control_button_screenshot_user_delay_ms` | 手动截图用户延迟（0..5000，默认 50） | `b.d(ctx)` |
| `use_ai_matching` / `only_expense_income` / `only_sub_category` / `color_mode` 等 | 识别配置（由 Flutter `syncRecognitionConfig` 写入） | `b.M/L` |

**综合可用性判定**：

``java
// autobookkeeping.b
public final boolean i(Context ctx) { // 悬浮窗 + 无障碍均可用
    return Settings.canDrawOverlays(ctx) && a.f12076a.d(ctx);
}
public final boolean q(Context ctx) {
    return r(ctx) && j(ctx) && p(ctx) && i(ctx); // 总开关 + 用户权限 + 控制按钮开关 + 悬浮窗/无障碍
}
// a.f12076a.c(ctx): Settings.Secure "enabled_accessibility_services" 包含本服务
// a.f12076a.d(ctx): c(ctx) && e(ctx)（e = 服务实例 D1.a() != null）
// b.Q(ctx): 未登录→"请先登录"，非会员→"未检测到会员身份"，否则 null
```

无障碍配置 `res/xml/accessibility_service_config.xml`：

``xml
android:accessibilityEventTypes="typeWindowContentChanged|typeWindowStateChanged"
android:accessibilityFlags="flagRetrieveInteractiveWindows|flagIncludeNotImportantViews|flagDefault"
android:canRetrieveWindowContent="true"
android:canTakeScreenshot="true"
android:canPerformGestures="true"
android:isAccessibilityTool="true"
```

服务在 Manifest 中以伪装类名声明：

``xml
<service android:name="com.google.android.accessibility.selecttospeak.SelectToSpeakService"
    android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE"
    android:foregroundServiceType="specialUse" android:isAccessibilityTool="true" ...>
  <intent-filter><action android:name="android.accessibilityservice.AccessibilityService"/></intent-filter>
  <meta-data android:name="android.accessibilityservice" android:resource="@xml/accessibility_service_config"/>
  <property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE" android:value="business"/>
</service>
```

> 实际实现类为 `com.gostraight.smallAccountBook.autobookkeeping.AutoBookkeepingAccessibilityService`，但 Manifest 的 `android:name` 被写成 `com.google.android.accessibility.selecttospeak.SelectToSpeakService`（`autobookkeeping.a` 中硬编码同一字符串用于校验/修复）。`ICostApplication` 还会动态启用/禁用 `OcrScanTileService`（SDK>=30 启用，否则禁用）。

### 1.3 服务生命周期与保活

**AccessibilityService 生命周期**（`AutoBookkeepingAccessibilityService`）：

- `onServiceConnected()`：保存静态实例 `f11944d3`；`KeepAliveHelper.t(this)`；读取 `G=b.f(this)`（支持包）、`H=b.m(this)`（auto_popup）；`b.r(this)` 未开启则停用；否则 `K6()`（前台通知 + `startForeground(9527, f1())`，通知渠道 `auto_bookkeeping_keep_alive` 标题“智能记账后台运行”）、`a1()`、`KeepAliveHelper.H()`、`I6()`（10s watchdog `k`）、`W3()`、`v4(true)`，并延迟 2s 执行 `D4`。
- `onStartCommand` 返回 `START_STICKY(1)`；`onTaskRemoved` 在开启自动记账时重新 `K6()/a1()` 保活；`onUnbind/onDestroy` 清理 overlay、停止前景通知、注销监听、关闭截图/OCR 执行器。
- `K6()` 条件：`b.r() && !J && b.j() && b.s()`（通知状态允许）才 `startForeground(9527, f1())`，通知标题“智能记账：运行中 / 今日已识别 N 笔账单”，点击打开 App。

**KeepAliveHelper**（`autobookkeeping/keepalive/KeepAliveHelper.java`）：

- `AlarmManager.setAndAllowWhileIdle(..., elapsedRealtime+1800000, PendingIntent broadcast "KEEP_ALIVE_CHECK")` 每 30 分钟自检；
- `Handler` watchdog 每 300000ms 调 `C(ctx,"watchdog")` → `B()` 检查 `a.d(ctx)`，异常时尝试修复；
- 动态注册屏幕/时间广播（`SCREEN_OFF`→`overlay.o6()`+`service.z4()`；`SCREEN_ON` 3s 后自检；`USER_PRESENT` 1.5s 后自检；`TIME_SET/DATE_CHANGED/TIMEZONE_CHANGED`→`Z4()`）；
- `KeepAliveReceiver`（Manifest 中 `enabled="false"`，运行期由 `KeepAliveHelper.K()` 动态启用）：`BOOT_COMPLETED`/`MY_PACKAGE_REPLACED`/`KEEP_ALIVE_CHECK`/`REPAIR_ACCESSIBILITY`；
- 通知渠道 `auto_bookkeeping_status`（重要性 3），状态异常时发通知 id 9528，含“尝试修复”按钮（`REPAIR_ACCESSIBILITY` 广播）；
- `mh.m` + `mh.s` 修复状态机：检测 `WRITE_SECURE_SETTINGS` 是否已通过 ADB 授予；有权限时读取 `Settings.Secure "enabled_accessibility_services"`，移除自身条目再重新添加（`putString` + `accessibility_enabled=1`），重试延迟 1000/2000/3000ms，30 秒冷却，状态 `t`（RECOVERED/RUNNING/DISABLED/NO_PERMISSION/COOLDOWN/FAILED）。

**兜底服务**：

- `AutoBookkeepingBillReceiver`（exported=false，action `com.gostraight.smallAccountBook.BILL_DETECTED`）：`b.r(ctx)` 为真时 `startForegroundService(AutoBookkeepingFallbackService)` 并透传 extras。
- `AutoBookkeepingFallbackService`（Manifest `foregroundServiceType="specialUse"`，subtype `auto_bookkeeping_fallback_overlay`）：`onStartCommand` 校验 `user_identity_token` → 读取快照 `filesDir/auto_bookkeeping/fallback_snapshot.json` → 解析/展示 overlay 或执行 AI-only；`w0()` 调 `startForeground(9531, notification)`（渠道 `auto_bookkeeping_fallback`，标题“智能记账处理中”）。

### 1.4 关键状态字段与枚举

`AutoBookkeepingAccessibilityService`：

- `N` 手动模式；`O` 手动直接截图 OCR；`P` AI-only（手动）；`Q` 手动来源包名；`H` 自动弹出开关；`J` 服务已停用/用户关闭；`G` 支持包集合；`W` 当前窗口类名；`f11987f0` 当前包名；`B0` 当前截图路径；`E0` 是否已存截图；`F0` 用户身份 token；`M0` 支付流程模式枚举；`X/Y` 页面代际；`K` 服务代数；`T0/U0/V0` 原子序号（用于丢弃过期回调）。
- 枚举 `b`（延迟截图状态）：`HOLDING, RELEASED, HANDED_OFF, COMPLETED, DISCARDED`。
- 枚举 `c`（支付流程模式）：`NONE, WECHAT, ALIPAY_FAST, ALIPAY_FALLBACK`。
- 内部类 `d`（`StructuredBillDeferredPaymentPopup`）：保存 package/sourceClass/finalText/requestText/preResult/billFingerprint/screenshotPath/screenshotState/pendingSaveId 等。
- 内部类 `j` 实现 `uh.a0.a` 回调，桥接截屏/OCR 到服务（见 1.7）。

### 1.5 自动流程（无障碍事件）

`onAccessibilityEvent`：

``java
if (W1(accessibilityEvent)) return;
l1(accessibilityEvent);
int eventType = accessibilityEvent.getEventType();
if (eventType == 32) R2(accessibilityEvent);       // TYPE_WINDOW_STATE_CHANGED
else if (eventType == 2048) O2(accessibilityEvent); // TYPE_WINDOW_CONTENT_CHANGED
```

- `W1()`：过滤事件包（仅 `G` 支持包、服务可用、`H` 开启、非手动模式、无 pending/overlay、非当前支付页跳转等），并更新当前包/类/窗口 id、页面代际 `X++`；微信有 `[WX_AUTO]` 诊断抑制计数。
- `R2()`（窗口状态变化）：处理切换 App/Activity；对 `com.android.systemui` 等控制中心包名忽略；当窗口类变化时 `k6(pkg)`、重置 `N/O/P/Q`，若 `H` 为真且类变化则按包名延迟 `L5(...) `（`X6(pkg)` 计算延迟）或 `V5(...)` 走结构化账单解析。
- `O2()`（窗口内容变化）：同包内内容变化，去抖后延迟 `X6(pkg)`（如微信 40ms）执行 `Q2(...)`→`P2(...)`→`c1()`→`b1(false)`。
- `K5/L5` → `M5()`：延迟调度自动扫描；检查活动窗口、overlay、pending 状态，然后调用 `c1(service,false)` → `b1(false)`。
- `b1(boolean)`（核心 attemptScan）：读取当前活动窗口根节点文本（`C2().r(true)` 或 `getRootInActiveWindow`）；若文本不足或检测到 JD/美团账单详情页且无金额，会走 `A2().C()` 截图 OCR；否则用 `vh.b.e(...)` 本地预解析（金额/类型/分类/账户等），随后 `R4()` 进入下游。若节点树为空，`f12017t0=true`，由 `Z5()` 做 OCR 重试（最多 5 次，间隔 `min((1<<n)*500, 2000)ms`，`a6()` 再次 `c1(false)`→`b1(false)` attemptScan，必要时再降级截图）。
- `Z5()`（OCR 重试/降级）：JD 短树、账单 Activity 空树、WebView 空树时调用 `A2().C()`；超过 5 次则关闭 overlay。
- `b1` 中具体降级截图示例：

``java
if (m0.g(str9, "com.jingdong.app.mall") && p0.n3(strU4, "账单详情", ...) && !A2().u()) {
    X1("JD账单详情无金额，降级截图OCR");
    this.f12021v0 = false;
    A2().C();
    return;
}
if (m0.g(str9, "com.sankuai.meituan") && (账单详情/查看原订单/订单详情 ...) && !A2().u()) {
    A2().C(); return;
}
```

### 1.6 手动触发（控制中心磁贴 / 触发 Activity）

- `OcrScanTileService`（Manifest label “截屏记账”，Quick Settings Tile，`BIND_QUICK_SETTINGS_TILE`）：
  - `onClick()` 检查：`b.Q(ctx)` 用户权限 → `b.r` 总开关 → `b.p` 控制按钮开关 → 无障碍状态（非 `running` 时尝试 `mh.m.v(ctx,"tile_click",...)` 自动修复）→ `b.i` 权限 → `AutoBookkeepingAccessibilityService.D1.a().i7()`。
  - 无权限时 Toast “请先在iCost内开启控制中心调用”。
- `OcrScanTriggerActivity`（透明、noHistory、exported=false）：读取 `action` extra：
  - `"scan"`：服务在则 `service.i7()`，否则 Toast “请在软件内启用智能记账功能”；
  - `"show_error"`：仅显示同一 Toast；`onPostResume` 延迟 120ms `finish()`。
- `i7()` 手动入口：

``java
public final void i7() {
    String q = b.Q(this); if (q != null) { Toast...; return; }
    r5(this, 0L, 1, null);           // 记录触发时间 q5()
    String active = N1();
    l5(active, "直接收起", true);      // 发 CLOSE_SYSTEM_DIALOGS / performGlobalAction(15/1) 收起控制中心
    l7(System.currentTimeMillis(), this.K); // 轮询活动窗口直到控制中心收起（50ms 间隔，500ms/1500ms 阈值）
}
```

- `l7()` 在控制中心收起后调用 `M4(str)`：根据 SDK 版本选择“截图 OCR”或“无障碍文本”模式：

``java
if (Build.VERSION.SDK_INT < 30) {
    J4(false, true, str, 0L);  // 无障碍文本
} else {
    long delay = 150 + b.d(this); // 基础 150ms + 用户配置延迟
    J4(true, true, str, delay);   // 截图 OCR
}
```

- `J4(directOcr, manual, source, delayMs)`：清理旧状态，`N=true, O=directOcr, P=manual, Q=source`，`f12021v0=true`，`X++`，延迟后执行 `L4()`。`L4()` 在 `N` 为真时：非 directOcr → `b1(true)`；directOcr → `o5()`。
- `o5()`：等待控制中心窗口完全消失，记录 `Q`，然后 `Y1("请求截图", ...); A2().C();`。

### 1.7 截屏与 OCR 子流程（`uh.a0` + `uh.q`）

`AutoBookkeepingAccessibilityService` 通过懒加载创建 `A2() = uh.a0`：

``java
new a0(this, y2(), new j(), postToMain, 8000L, "AutoBookkeeping")
// y2() = uh.q（OCR 引擎封装），new j() = 回调，超时 8000ms
```

`uh.a0` 状态：`f39822g` 截屏中、`f39823h` 开始时间、`f39824i` 需要保存、`f39825j` 原始 Bitmap、`f39827l` 已关闭。

1. `C()` 发起截屏：
   ```java
   if (Build.VERSION.SDK_INT < 30) { callbacks.j(); return; } // 系统不支持
   D(); // 超时检查（>8000ms 重置）
   if (this.f39822g) return;
   if (!paddleOcr.l().e()) { callbacks.b("PP-OCR不可用(" + reason + ")"); ... return; }
   this.f39822g = true; this.f39823h = now;
   callbacks.h(); // 记录代际 Y=X, Z=K
   accessibilityService.takeScreenshot(0, executor, callback);
   ```
2. 回调 `e.onSuccess` → `A(ScreenshotResult)`：`HardwareBuffer` → `Bitmap.wrapHardwareBuffer` → `copy(ARGB_8888)`；`callbacks.i(w,h)`（记录 `f11975b0` 并写诊断“截图完成”）；`p(bitmap)` 裁剪状态栏；`callbacks.c()` 为真（`save_bill_screenshot` 或手动）时保留原图 `f39825j`；调用 `E(cropped, keepBitmap)`。
3. `p(bitmap)` 裁剪逻辑：
   ```java
   int statusBar = min(realStatusBarHeight, height/4);
   int remain = height - statusBar;
   Bitmap.createBitmap(bitmap, 0, statusBar, width, min(max(remain, height/2), remain));
   // 等价于去掉顶部状态栏区域：[0, statusBar, width, height-statusBar]
   ```
4. `y(bitmap)` 计算 OCR `maxSizeLen`：
   ```java
   int maxSide = max(w,h), minSide = min(w,h);
   if (minSide <= 0) return 960;
   return (int) min(max(ceil(maxSide * 640.0 / minSide), 960), 1440);
   ```
5. `E(bitmap, keep)`：`this.f39817b.A(bitmap, maxSizeLen, callbacks.a()/*manual*/, callback)`（`uh.q`）。
6. `uh.q.A()` → 单线程执行器 `PaddleOcrEngine` → `C()`：懒初始化 `PaddleOcrFlutterPlugin.t(threads, "models_v6_tiny", "labels/ppocrv6_tiny_keys.txt")`，调用 `PaddleOcrFlutterPlugin.E(bitmap, maxSizeLen, false)`，按 `manual` 决定文本组装方式（`w(list)` 复杂行合并去噪 / 简单换行拼接），回调 `G1<String>`。
7. 回调 `a0.F()`：写诊断“PP-OCR推理完成(...)”；成功则 `r(text,"PP-OCR")`：文本 >10 字或手动模式 → `callbacks.g(text)` → 服务 `C4(text)`；过短则 `callbacks.d()` → `Z5()` 重试；失败则 `callbacks.g("")` 或 `d()`。最后 `s()` 回收 Bitmap 并复位状态。
8. 截图保存 `G(bitmap, cacheDir)`（见第 5 节）；保存路径由 `H(cacheDir)` 取得，供 `F5()` / `I4()` 作为账单截图路径。

**回调 `j` 与服务状态映射**：

| 回调 | 服务行为 |
|---|---|
| `a()` | 返回 `N`（是否手动） |
| `b(msg)` | `X1(msg)` 写诊断日志并广播 `AUTO_BOOKKEEPING_DIAGNOSTIC_LOG` |
| `c()` | `b.I(this) || N`（是否保留原图） |
| `d()` | `Z5()`（OCR 失败/过短重试） |
| `e()` | `c1(this,false)` 继续扫描 |
| `f(reason)` | `G2(reason)`（OCR 不可用） |
| `g(ocrText)` | `C4(ocrText)`（OCR 结果主处理） |
| `h()` | `Y=X; Z=K`（记录截图前代际） |
| `i(w,h)` | `f11975b0=now`；写“截图完成”；`E6()` |
| `j()` | 清理状态并 `overlay.d6()`（SDK<30 等终止） |

### 1.8 OCR 结果与下游（`C4` → `R4/Q4` → `L6/N6`）

`C4(String str)`（OCR 文本主处理）：

- 选择来源：手动时用 `Q`，否则用当前包 `f11987f0`；检查 `b.r()`、用户权限 `b.Q()`、页面代际（`X==Y` 或手动豁免；截图时间早于页面切换且为微信时延迟重试）。
- 文本归一化 `u4(str)`；微信额外用 `U3()` 处理；按包名/关键词过滤列表页（“全部账单”“搜索我的订单”等），检测金额白名单 `nh.m.f31544a.i(...)`。
- 预解析 `vh.b.e(...)` 得到账单对象 `vh.b.a`（金额 `r()`、类型、商户、时间等）；若自动模式无金额 → `overlay.i6(...)` 提示并退出；若手动/直接 OCR → 继续。
- 最终 `R4(this, pkg, text, text, preResult, true, ...)`。

`R4`（合成方法）→ `Q4(...)`：

``java
// Q4 关键步骤
long now = System.currentTimeMillis();
this.f11993h0 = true; this.f12016s1 = now; this.C0 = now;
String fingerprint = j1(preResult, text);      // 账单指纹
String billDataJson = e1(text, text2, preResult); // 组装 billData JSON
String preJson = new JSONObject(preResult.w()).toString();
T5(); // 15s 超时保护
if (aiOnly) zL6 = N6(...); else zL6 = L6(billDataJson, ocrText, preJson, ..., screenshotPath, fingerprint, isOcrBased, forceAI, controlCenterStart);
if (zL6) { this.f11985e1 = duplicateCheck; }
```

`L6/N6`：

- `L6`：`c0.s(...)` 构造带 `billDataJson/ocrText/sourceApp/screenshotPath/billFingerprint/eventTimeMs/isOcrBased/forceAIMatching/controlCenterStartedAtMs` 的 map；读取快照 `c0.Z(this)`（`filesDir/auto_bookkeeping/fallback_snapshot.json`），`z6(snapshot, map)` 进行账本/分类/账户映射 → 调用 `overlay.b.Qa(...)` 显示原生悬浮窗。
- `N6`：AI-only 通道，调用 `AutoBookkeepingFallbackService.F.c(this, map, false)` 启动兜底服务（`skipNativeAI=false`）。
- `C6`（overlay 展示）：`overlay.b.Qa(billData, categories, accounts, ledgers, tags, ledgerPkey, colorMode, ... , screenshotPath, onDismiss, loadCategories)`；若 overlay 成功显示（`r8()==true`）返回 true，否则走兜底。

**关键点**：所有账单识别结果（无障碍文本或 OCR）最终都通过 `c0` 快照 + `overlay.b` 原生悬浮窗展示；只有 `includeScreenshot` 时截图才随账单保存，否则在保存后删除（见第 5 节）。

### 1.9 原生悬浮窗（overlay.b）

- 单例：`overlay.b.f12207o2.a()`。
- 窗口类型：`new WindowManager.LayoutParams(w, h, Build.VERSION.SDK_INT >= 26 ? 2032 : 2002, flags, PixelFormat.TRANSLUCENT)`（`2032 = TYPE_APPLICATION_OVERLAY`，`2002 = TYPE_PHONE`）；flags 如 `8 = FLAG_NOT_FOCUSABLE`，另有 `800` 等组合；需 `SYSTEM_ALERT_WINDOW`。
- 显示前检查 `mh.v2.f30555a.a(context)`：`PowerManager.isInteractive()` 且 `KeyguardManager.isKeyguardLocked()==false`（锁屏时不弹）。
- 主要入口：
  - `d7(Context)`：初始化 `f12227c`（WindowManager context）；
  - `Qa(...)`：展示账单编辑浮层（传入 billData、分类/账户/账本/标签、账本 pkey、主题、截图路径、回调等），并设置 `f12235e`（保存回调）、`f12239f`（取消回调）、`f12243g`（加载分类回调）；
  - `Hd(map)` / `updateBillOverlay`：Flutter 更新浮层账单数据；
  - `Od(path)`：设置/更新截图路径（`overlay.c` 保存当前截图上下文）；
  - `ib(ctx, map, onCancel, onConfirm)`：重复账单提示；
  - `hb(...)`/`gb(...)`：检测中/处理中提示；`da(ctx)`/`T7()`：AI 进度显示/隐藏；`mc(ctx,msg)`：无账单提示 Toast/浮层；
  - `Y5()`：关闭浮层并通知服务 `s5(true)`；`J6(true)`：静默移除 WindowManager View、清理所有子 View/状态。
- 保存流程：浮层内点击保存 → 调用 `f12235e.w(map)`（由 `MainActivity.o3` 设置）→ `MainActivity.o3` 组装 `billJson/includeScreenshot/screenshotPath/imagePaths` → `c0.G(ctx, billJson, screenshotPath, imagePaths, 0L)` 写入 `pending_native_saves.json` → 回调 Flutter 通道 `auto_bookkeeping` 的 `onPendingNativeOverlaySaves`；若 `includeScreenshot==false`，调用 `D3(screenshotPath)` 删除临时截图。
- 取消流程：`Y9`（`MainActivity.V2`）→ Flutter `onOverlayCancel`；`X9`（`MainActivity.W2`）→ Flutter `loadCategories` 方法调用。
- 图片选择：
  - `overlay.b.F3(activity)` / `Q8(activity, path, errorRes)` / `R8(activity)` / `n8(activity)` 管理一个覆盖在 Activity 上的图片选择界面（`BillOverlayImagePickerActivity`）；
  - `BillOverlayImagePickerActivity`：`source` extra 为 `"camera"` 或 `"gallery"`；相机用 `ACTION_IMAGE_CAPTURE` + `FileProvider`（authority `<pkg>.bill_overlay_file_provider`，路径 `cache-path/auto_bookkeeping_overlay_images`），相册用 `PICK_IMAGES`（SDK>=33）/ `OPEN_DOCUMENT`（带 OPENABLE）/ `GET_CONTENT`；结果复制/压缩到 `cacheDir/auto_bookkeeping_overlay_images/bill_image_*.ext`（JPEG 95 或原扩展名），用 `BitmapFactory.inJustDecodeBounds` 校验可读；通过 `FileProvider` 暴露给相机；`BillOverlayImageGrid` 是 3 列 RecyclerView，支持拖拽排序（`th.e0`），最多 3 张（`r0.O5(...,3)`）。

### 1.10 兜底服务（AutoBookkeepingFallbackService）

- 启动方式：
  1. `AutoBookkeepingBillReceiver` 收到 `BILL_DETECTED`；
  2. `MainActivity` 通道 `showNativeFallbackOverlay` → `AutoBookkeepingFallbackService.F.a(ctx, billDataJson, screenshotPath, skipNativeAI=true)`；
  3. `AutoBookkeepingAccessibilityService.N6()`（AI-only）；
  4. `MainActivity.o5(map)` → `F.c(ctx, map, false)`（直接以 map 启动，不要求先有 billDataJson）。
- `F.a/F.c` 检查 `b.r(ctx) && b.j(ctx)` 且 `user_identity_token` 非空，构造 Intent extras（`ocr_text/source_app/pre_result/screenshot_path/bill_fingerprint/event_time_ms/is_ocr_based/force_ai_matching/control_center_started_at_ms` 或 `bill_data_json`，以及 `require_foreground`、`skip_native_ai`、`user_identity_token`）。
- `onStartCommand`：`E(intent)` 提取参数；`H(token)` 校验 `e3.f30398a.b(token, b.h(this))`；读快照；`M(mapE)` 判断是否为 billDataJson 模式；`c0.s(mapE)` 构造 bill map → `q0()` → 显示 overlay 或 AI-only；无结果时 `p0("未识别到账单") / "当前账单需要打开 iCost 后继续处理"` 并 `stopSelf()`。
- 前台通知 id 9531（`startForeground(9531, ...)`，SDK>=34 带 type 1073741824 = `FOREGROUND_SERVICE_TYPE_SPECIAL_USE`）。
- AI-only（`A0` → 线程 `AutoBookkeepingFallbackAIOnly` → `B0` → `fallback.a.K`）：
  - 端点：`https://oneapi2.icostapp.com/v2/android/workflows/run`，超时 60000ms；
  - 请求头：`Content-Type: application/json`、`X-Date`（RFC1123 GMT）、`Authorization: hmac id="...", algorithm="hmac-sha1", headers="x-date", signature="..."`、`User-Agent: iCost/Android`；密钥/ID 来自本地解密常量（`fallback.a` 的 Base64 常量与 24 字节 key 数组 `f12155g`），并有 AES/IV 加解密工具；
  - 返回后合并分类/账户映射，结果通过 `overlay.b` 展示或 `c0` 保存。
- 广播 `NATIVE_OVERLAY_PENDING_SAVE_CHANGED` / `NATIVE_OVERLAY_CANCELLED`（`Z()/a0()`）由 MainActivity 的 `G0` 接收并转发 Flutter `onPendingNativeOverlaySaves` / `onOverlayCancel`。

### 1.11 原生 ↔ Flutter 通道汇总（MainActivity / 插件）

| 通道 | 方向 | 方法/事件 | 说明 |
|---|---|---|---|
| `com.gostraight.smallAccountBook/auto_bookkeeping` | Flutter→Native 方法 | `updateOverlayBillData`, `getNativeAIQuotaUsage`, `showNativeFallbackOverlay`, `syncUserEntitlement`, `syncDuplicateBillCache`, `syncSaveBillScreenshot`, `getPendingNativeOverlaySaves`, `dismissBillOverlay`, `showNoBillHint`, `removePendingNativeOverlaySave`, `syncSupportedApps`, `hideOverlayAIProgress`, `syncControlButtonRecognitionEnabled`, `syncDuplicateBillAction`, `syncAutoPopup`, `syncRecognitionConfig`, `syncOnlyExpenseIncome`, `showOverlayAIProgress`, `syncEnabled`, `isShareReturnUnsupportedDevice`, `showDuplicateBillPrompt`, `syncControlButtonScreenshotUserDelay`, `upsertDuplicateBillCacheEntry`, `updateBillOverlay`, `syncFallbackSnapshot`, `getAndroidSdkInt` | 配置同步、overlay 控制、快照 |
| 同上 | Native→Flutter 事件 | `onOverlayCancel`, `onPendingNativeOverlaySaves`, `onBillContextInvalidated`, `onAccessibilityPermissionChanged`, `onNativeDebugLog` | 来自广播接收器 / 浮层回调 |
| `com.gostraight.smallAccountBook/share_receive` | Flutter→Native | `getPendingSharedFile`, `clearPendingSharedImagePermissionRequest` | 分享文件取回/权限请求清理 |
| 同上 | Native→Flutter | `onSharedFileReceived`, `onSharedImagePermissionDenied` | 分享结果/权限被拒 |
| `com.gostraight.smallAccountBook/widget_action` | Flutter→Native | `getPendingAction` | 获取启动/小组件动作 |
| 同上 | Native→Flutter | `onWidgetAction` | `{action, ledger_id, ledger_name, template_pkey}` |
| `com.gostraight.smallAccountBook/widget` | Flutter→Native | `syncLedgerList`, `hasWidgetSnapshot`, `syncTrendData`, `syncSavingList`, `updateWidget`, `syncAllStatistics`, `syncTemplateList`, `refreshWidgets`, `updateWidgetStatistics`, `syncAssetData`, `syncCalendarData`, `generateWidgetPreviews` | 小组件数据/刷新 |
| `com.gostraight.smallAccountBook/permissions` | Flutter→Native | `checkAccessibilityState`, `openAccessibilitySettings`, `checkOverlayPermission`, `openOverlaySettings`, `requestNotificationPermission`, `checkNotificationPermission`, `openAutoStartSettings`, `getAccessibilityRepairInfo`, `repairAccessibility`, `requestScreenCapturePermission`, `checkScreenCapturePermission` 等（方法名由 `libapp.so` 字符串推断，部分实现位于 `MainActivity.c3`，JADX 反编译失败） | 权限与自动修复 |
| `paddle_ocr_flutter` | Flutter→Native 插件 | `init`(`threadNum`,`modelDir`,`labelPath`), `recognize`(`imagePath`,`maxSizeLen`,`runCls`), `release` | 见第 2 节 |
| `com.gostraight.smallAccountBook/voice_quick_record` | Flutter→Native | `startSpeech`, `stopSpeech`, `cancelSpeech`, `hasLocationPermission`, `getCurrentLocation` 等；Native→Flutter `onSpeechPartial`, `onSpeechFinal`, `onSpeechError` | `lh.k3`，使用 `libspeechengine.so` |
| `com.gostraight.smallAccountBook/device_capabilities` | Flutter→Native | `isFoldable` | 折叠屏判断 |
| `flutter/status_bar` / `back/desktop` | Flutter↔Native | `handleScrollToTop`, `backDesktop`, `returnToPreviousAppAfterRecord`, `clearReturnToPreviousAppSource` | 状态栏/返回 |
| `com.gostraight.smallAccountBook/system_font_weight` | Flutter→Native | `getFontWeightAdjustment` | 字体粗细 |
| `com.gostraight.smallAccountBook/snapshot_ocr` | Dart/OHOS 侧 | `onScreenshotCaptured` 等 | Android Java 中未找到注册点（见未确认点） |
| `com.gostraight.smallAccountBook/{album_saver, background_query, image_encoding, ...}` | Dart 侧其它插件通道 | — | 非本报告重点 |

**MainActivity 广播接收器**：

- `C0`：`com.gostraight.smallAccountBook.BILL_DETECTED` → 提取 `ocr_text/source_app/pre_result/screenshot_path/bill_fingerprint/event_time_ms/is_ocr_based/force_ai_matching/control_center_started_at_ms` → `o5(map)` → `AutoBookkeepingFallbackService.F.c(ctx,map,false)`。
- `D0`：`com.gostraight.smallAccountBook.BILL_CONTEXT_INVALIDATED` → Flutter `onBillContextInvalidated`。
- `E0`：`com.gostraight.smallAccountBook.ACCESSIBILITY_STATE_CHANGED` → Flutter `onAccessibilityPermissionChanged {enabled, state}`。
- `F0`：`com.gostraight.smallAccountBook.AUTO_BOOKKEEPING_DIAGNOSTIC_LOG` → 过滤 `[a11y-tree]` 噪声后转发 Flutter `onNativeDebugLog {source:"accessibility", message}`。
- `G0`：`NATIVE_OVERLAY_PENDING_SAVE_CHANGED` / `NATIVE_OVERLAY_CANCELLED` → Flutter `onPendingNativeOverlaySaves` / `onOverlayCancel`。

**诊断日志**（`ph.b`）：写 `filesDir/auto_bookkeeping_diag.log`（超过 120000 字符时截取最后 90000 字符），并广播 `AUTO_BOOKKEEPING_DIAGNOSTIC_LOG`。

---

## 2. Paddle OCR：初始化、模型、输入参数与输出格式

### 2.1 插件与通道

`com.example.paddle_ocr_flutter.PaddleOcrFlutterPlugin`：

- `onAttachedToEngine`：创建 `MethodChannel("paddle_ocr_flutter")`，保存 `applicationContext`；
- 方法分发 `b(j,result)`：
  - `"init"` → `n()`：`threadNum`（默认 2）、`modelDir`（默认 `"models"`）、`labelPath`（默认 `"labels/ppocrv6_tiny_keys.txt"`）；在单线程执行器 `"PaddleOcrPlugin"` 上执行 `t(threadNum, modelDir, labelPath)`；
  - `"recognize"` → `p()`：`imagePath` 必填，`maxSizeLen` 默认 960，`runCls` 默认 true；返回 `{results: [...], imageWidth, imageHeight}`；
  - `"release"` → `r()`：`nativeRelease(handle)`。
- `t()` 初始化细节：
  - `System.loadLibrary("paddle_ocr_jni")`（首次调用 `f9499k.b()`，失败抛 `RuntimeException("Load libpaddle_ocr_jni.so failed")`）；
  - 缓存目录：`new File(context.getCacheDir(), "paddle_ocr")`；
  - 三个 ONNX 资产路径（相对 `flutter_assets/packages/paddle_ocr_flutter/assets/`）：
    - `<modelDir>/det_v5.onnx`
    - `<modelDir>/rec_v5.onnx`
    - `<modelDir>/cls_v2.onnx`
  - `l(ctx, assetPath, cacheDir)` 把资产拷到缓存文件（文件名 `M()`：去掉前缀后把 `/` 替换为 `_`），已存在且长度等于 `available()` 时复用；
  - 字典 `w(ctx, "flutter_assets/packages/paddle_ocr_flutter/assets/" + labelPath)`：按行读 UTF-8，构建 `Vector<String> f9508i` = `["blank", 每一非空行..., " "]`（首尾各补一个特殊 token，最后一个是空格 `" "`）；
  - `long handle = nativeInit(detPath, recPath, clsPath, threadNum)`；为 0 抛 `IllegalStateException("Native init returned null pointer")`；
  - 返回 `{success:true, labelCount: labels.size()}`。
- 内置默认模型配置（`uh.q`）：`new c("PP-OCRv6 tiny", "models_v6_tiny", "labels/ppocrv6_tiny_keys.txt")`；仅允许 ABI `arm64-v8a`（`Build.SUPPORTED_ABIS` 包含 `arm64-v8a` 才可用）。

### 2.2 APK 内模型与字典位置

| 资产路径 | 大小 |
|---|---|
| `assets/flutter_assets/packages/paddle_ocr_flutter/assets/models_v6_tiny/det_v5.onnx` | 1,780,590 bytes |
| `assets/flutter_assets/packages/paddle_ocr_flutter/assets/models_v6_tiny/rec_v5.onnx` | 4,462,639 bytes |
| `assets/flutter_assets/packages/paddle_ocr_flutter/assets/models_v6_tiny/cls_v2.onnx` | 583,955 bytes |
| `assets/flutter_assets/packages/paddle_ocr_flutter/assets/labels/ppocrv6_tiny_keys.txt` | 27,156 bytes（6904 行） |

字典内容为字符级标签（首行 `!`，末行 `￥`），运行时再加 `blank` 和末尾空格。

### 2.3 初始化参数（Java 层）

- 自动记账路径 `uh.q.n()`：线程数 `m() = clamp(availableProcessors()/2, 2, 4)`；调用 `PaddleOcrFlutterPlugin.t(m(), "models_v6_tiny", "labels/ppocrv6_tiny_keys.txt")`。
- 插件默认 `threadNum=2`；JNI `nativeInit(det, rec, cls, threads)`。
- 自动记账识别时 `maxSizeLen` 由 `uh.a0.y(bitmap)` 动态计算为 960–1440（公式见 1.7）；`runCls` 在 `uh.q.C()` 中固定传 `false`（即自动记账路径不做 cls 方向分类）；Flutter 直接调用 `recognize` 时默认 `runCls=true`、`maxSizeLen=960`。

### 2.4 JNI 层参数（`libpaddle_ocr_jni.so`，REA/Ghidra 反编译结果）

导出符号仅 4 个（对应 `PaddleOcrFlutterPlugin` 的 native 方法）：

```
Java_com_example_paddle_1ocr_1flutter_PaddleOcrFlutterPlugin_nativeInit
Java_com_example_paddle_1ocr_1flutter_PaddleOcrFlutterPlugin_nativeForward
Java_com_example_paddle_1ocr_1flutter_PaddleOcrFlutterPlugin_nativeGetLastTiming
Java_com_example_paddle_1ocr_1flutter_PaddleOcrFlutterPlugin_nativeRelease
```

- `nativeInit(String detPath, String recPath, String clsPath, int threads)`：
  - 引擎对象 0xf8 字节；加载 det、rec ONNX 模型（日志 `"det model loaded: %s"`、`"rec model loaded: %s"`）；cls 延迟加载（`"cls model deferred: %s"`，失败非致命）；
  - ONNX Runtime 会话选项：`session.disable_prepacking`、`intra/inter op threads` 等；使用 ORT API v1.24.3；
  - 初始化失败返回 0 并打 `"OCR init failed: %d"`。
- `nativeForward(long handle, Bitmap bitmap, int maxSizeLen, int arg4=1, int runCls, int arg6=1)`（Java 调用为 `(handle, bitmap, maxSizeLen, 1, runCls?1:0, 1)`）：
  - 校验句柄/bitmap；`AndroidBitmap_getInfo/lockPixels` 取 RGBA_8888 像素（非 RGBA_8888 会在 Java 侧先 `copy(ARGB_8888,false)`）；
  - **det 检测**：
    - 输入缩放：若 `max(w,h) > maxSizeLen`，等比缩放到最长边 `maxSizeLen`；宽高各自向上取整到 32 的倍数（最小 32）；
    - 归一化：mean = `[0.485, 0.456, 0.406]`（float 位模式 0x3ef851ec/0x3ee978d5/0x3ecfdf3b），scale = `[1/0.229, 1/0.224, 1/0.225]` ≈ `[4.366812, 4.464285, 4.444444]`（0x408bbced/0x408edb6d/0x408e38e4）；
    - 概率图二值化阈值 `0.3`（`cv::threshold(..., 0.3, 1.0, ...)`）；
    - 轮廓/最小外接矩形/透视裁剪（OpenCV `findContours/minAreaRect/boxPoints/getPerspectiveTransform/warpPerspective`）。
  - **cls 方向分类**（仅 `runCls != 0` 时）：
    - 输入缩放：高度 48（伪代码中常量 48.0 已确认）、宽度按比例且上限 320（PP-OCR 常见默认值，全局变量值未逐字节确认）；
    - mean = `[0.5,0.5,0.5]`，scale = `[2.0,2.0,2.0]`；
    - 阈值 `0.9`（0x3f666666）；若预测标签为奇数且分数 > 0.9 则旋转 180°（`cv::rotate(..., 1)`）。
  - **rec 识别**：
    - 每个文本框裁剪后缩放到高度 48、宽度 `min(比例宽度, 320)`（320 为推断值，见未确认点）；
    - 支持批量推理（`rec batch`），不匹配时回退单张（日志 `"rec batch unsupported, fallback to single: %s"`）；
    - 输出按字典（`blank` 起始、空格结尾）解码为字符索引序列。
  - **返回值 `float[]` 布局**（与 Java `z()` 完全对应）：
    ```
    对每个检测框：
      [0] numPoints   (float，四舍五入为点数)
      [1] numChars    (float，字符索引个数)
      [2] confidence  (float)
      [3 .. 3+2*numPoints-1]  points: x0,y0,x1,y1,... (像素坐标)
      [... + numChars]        charIndices: 字典下标
      最后两个：clsLabel (float，取整)、clsScore (float)
    ```
  - 计时：`nativeGetLastTiming(handle)` 返回类似 `"infer=..ms, det={resize=.., preprocess=.., run=.., post=.., boxes=..}, rec={total=.., avgBox=.., runs=.., batches=.., fallbacks=.., crop=.., resize=.., preprocess=.., run=.., decode=..}"` 的字符串。
- `nativeRelease(handle)`：释放引擎/会话。

> 注意：`libpaddle_ocr_jni.so` 中**没有** `PaddleOcrNative.recognize` 的 JNI 导出；`autobookkeeping.pipeline.PaddleOcrNative` 在 JADX 中无任何调用点，属死代码。

### 2.5 Java 层输出与后处理

`PaddleOcrFlutterPlugin.E(bitmap, maxSizeLen, runCls)`：

1. 校验已初始化（否则 `IllegalStateException("Model not loaded, call initEngine first")`）；
2. Bitmap 非 `ARGB_8888` 时转换；
3. `float[] out = nativeForward(handle, bitmap, maxSizeLen, 1, runCls?1:0, 1)`；
4. `z(out)` 解析为 `List<Map<String,Object>>`，每项：
   - `text`：按字符索引拼接字典字符串；
   - `confidence`：float；
   - `points`：`[{x:int, y:int}, ...]`（四舍五入）；
   - `clsLabel`：int；`clsScore`：float；
5. 记录耗时字符串 `f9509j = "bitmapPrepare=..ms, nativeForward=..ms, parse=..ms" + nativeGetLastTiming()`（`uh.q` 会通过日志回调输出）。

`uh.q` 的文本后处理：

- `C()`：若 `manual` 为真调用 `w(list)`（按 y 坐标分组、行内按 x 排序、合并同一行、过滤单字符噪声、去重等），否则直接按 `"\n"` 连接每项 `text`。
- `I(String)`：去噪正则（`(^|\s)[A-Za-z](?=\s|$)`、`(^|\s)[①-⑳](?=\s|$)`、`园/圆/囗/口/回\s*(?=发起群收款)`、`^目(?=在此商户的交易)`）并折叠空白。
- `D()`/`x()`：过滤空文本行；`d` 内部类保存单行文本及 x/y 范围，供行合并。

**错误码**（插件）：`INIT_FAILED`、`RECOGNIZE_FAILED`、`RELEASE_FAILED`、`INVALID_ARGS`（缺 imagePath）、`ENGINE_CLOSED`（执行器已关闭）。

---

## 3. 分享图片接收（ShareReceiveActivity）→ Flutter

### 3.1 Manifest 中的入口

```xml
<activity android:name="com.gostraight.smallAccountBook.ShareReceiveActivity"
    android:exported="true" android:theme="@style/ShareReceiveTheme"
    android:taskAffinity="" android:excludeFromRecents="true" android:noHistory="true"
    android:autoRemoveFromRecents="true" android:resizeableActivity="false">
  <intent-filter> SEND + text/csv, text/comma-separated-values, application/csv </intent-filter>
  <intent-filter> SEND + application/vnd.ms-excel, application/vnd.openxmlformats-officedocument.spreadsheetml.sheet </intent-filter>
  <intent-filter android:label="@string/share_image_recognition_name"> SEND + image/* </intent-filter>
  <intent-filter android:label="@string/share_image_recognition_name"> SEND_MULTIPLE + image/* </intent-filter>
  <intent-filter> VIEW + DEFAULT + BROWSABLE + content/file + csv/xls/xlsx 五种 MIME </intent-filter>
</activity>
```

- 标签：`@string/share_image_recognition_name` = “AI 识别”。
- **没有** `text/plain` 过滤器，纯文本分享不会被接收；也没有 http/https 或 `icost://` 的 VIEW 过滤器。

### 3.2 处理流程 `p(Intent)`

`onCreate/onNewIntent` 都调用 `p(intent)` 后 `o()` 立即 `finishAndRemoveTask()`：

1. **快捷方式 URI**：若 `u(intent)` 为真（`intent.data` scheme = `icost` 且 host = `launcher-shortcut`）→ `l(intent)`：以原 action/data 转发给 `MainActivity`，复制 extras 但移除 `SHARE_SOURCE_PACKAGE`，flags `604045312`（`SINGLE_TOP|CLEAR_TOP|NO_ANIMATION`），然后 `finish`。
2. 复制 intent，清除 source bounds，移除旧 `SHARE_SOURCE_PACKAGE`；`D(intent)` 推导分享来源包：依次取 `getCallingPackage()`、`getCallingActivity()`、`android.intent.extra.REFERRER`（`android-app://<pkg>` 的 host）、`REFERRER_NAME`，排除自身与 `android/com.android.intentresolver/com.android.systemui/com.google.android.packageinstaller`。
3. `m(intent2,intent)`：若无 ClipData，则把 extras/data 里的首个 URI 包成 ClipData（`ClipData.newUri`）。
4. flags 处理：`intent2.setFlags(intent2.getFlags() & 195); intent2.addFlags(1);`（195=0xC3，保留 GRANT_READ/WRITE 等低位并清掉其它 flag；`1=FLAG_GRANT_READ_URI_PERMISSION`）。
5. `r(intent2)`：对每个 URI 调 `grantUriPermission(getPackageName(), uri, FLAG_GRANT_READ_URI_PERMISSION)`。
6. `z(intent2)`：仅当首个 URI 为 `content://` 时，打开输入流并读取元数据；成功则返回 `c(inputStream, safeName, mime, isImage)`：
   - 在 `I()`（启动 MainActivity 主入口，flags `268500992`=`NEW_TASK|NO_ANIMATION`）之后，后台线程 `g()`→`h()` 把流复制到：
     ```
     <cacheDir>/shared_imports/<System.currentTimeMillis()>_<safeName>
     ```
     使用 64KB 缓冲（`cl.a.k(..., 65536)`）；
   - 构造新 Intent（action 继承原 action 或默认 `SEND`，type = MIME），附加 extras：
     `SHARE_SOURCE_PACKAGE`、`SHARED_IMPORT_CACHED_PATH`、`SHARED_IMPORT_CACHED_NAME`、`SHARED_IMPORT_CACHED_MIME`、`SHARED_IMPORT_CACHED_IS_IMAGE`；
   - 回到主线程 `j(intent2)`：`intent2.setClass(this, MainActivity.class); addFlags(872480769); startActivity(...)`；
   - 872480769 = 0x34010001 = `NEW_TASK | SINGLE_TOP | CLEAR_TOP | NO_ANIMATION | GRANT_READ_URI_PERMISSION`。
7. 若 `z()` 失败：
   - `k(intent2)`：仅针对“单个 content:// 图片 URI”且 `x(intent,uri)` 为真（scheme=content 且 MIME 属于图片白名单或路径含 `/images/`）时，不复制文件，直接启动 MainActivity 并附带：
     `SHARED_IMPORT_PERMISSION_URI`、`SHARED_IMPORT_PERMISSION_MIME`、`SHARED_IMPORT_PERMISSION_NAME`、`SHARED_IMPORT_PERMISSION_IS_IMAGE=true`、`SHARE_SOURCE_PACKAGE`，flags `872480768`（同上去掉 GRANT_READ）。这条路径在 MainActivity 需要 READ_MEDIA_IMAGES 权限后再读取。
   - 否则：若 `s(intent2)` 为真（URI scheme 为 `file`）或 `H(intent2)` 为空 → `j(intent2)` 直接转发到 MainActivity；否则 `I()` 仅打开主界面。

### 3.3 文件名/MIME 规则

- `F(intent, uri)`：优先 `intent.getType()`（忽略 `*/*`、`application/octet-stream`）；否则 `ContentResolver.getType(uri)`。
- `n(mime)`：映射表：`text/csv|text/comma-separated-values|application/csv→csv`、`application/vnd.ms-excel→xls`、`application/vnd.openxmlformats-officedocument.spreadsheetml.sheet→xlsx`、`image/jpeg|image/jpg→jpg`、`image/png→png`、`image/webp→webp`、`image/heic→heic`、`image/heif→heif`、`image/avif→avif`、其它 `image/*→jpg`。
- `G(displayName, mime, uri)`：取 `_display_name`（失败取 last path segment），去路径，非法字符 `[\\/:*?"<>|\r\n]` 替换为 `_`，无合法扩展名时按 MIME 或路径推断，否则默认 `xlsx`；无文件名时用 `shared_import.<ext>`。
- 支持图片白名单：`image/*, image/jpg, image/jpeg, image/png, image/webp, image/heic, image/heif, image/avif`；扩展名白名单 `jpg,jpeg,png,webp,heic,heif,avif`；文档白名单 `csv,xls,xlsx`。

### 3.4 MainActivity 侧接收与传给 Flutter

- `onCreate/onNewIntent` → `Q2`（清 sourceBounds）→ `N2(intent)`：
  - `x4(intent)` 依次尝试：`s4()`（`SHARED_IMPORT_CACHED_PATH`，要求文件存在、是文件且在 `cacheDir/shared_imports` 内，`X3()` 规范化路径校验）、`v4()`（`SHARED_IMPORT_PERMISSION_URI`，要求 content:// 且图片，`requiresMediaPermission=true`）、`i5()`（通用 SEND/SEND_MULTIPLE/VIEW 的 URI 集合 + ClipData）。
  - 结果保存到 `this.f11837e1 = PendingSharedImport(uri, mimeType, sourceAction, sourcePackage, isImage, cachedPath, cachedName, displayName, requiresMediaPermission)`；
  - `f4(intent)`：生成新的 `ACTION_MAIN` Intent，清空 data/type/extras，避免重复处理。
- Flutter 侧通过通道 `com.gostraight.smallAccountBook/share_receive`：
  - `getPendingSharedFile`：若 `f11837e1 == null` 返回 null；若已有缓存路径（`!p()` 或已有媒体权限 `K3()`）则后台线程 `q3()`→`t3(bVar)`：
    - 若 `bVar.m()`（cachedPath）存在且合法 → 返回 `{path, name}`（`W4()` 生成安全显示名）；
    - 否则把 URI 内容复制到 `cacheDir/shared_imports/<ts>_<safeName>`（`file://` 用 `FileInputStream`，`content://` 用 `ContentResolver.openInputStream`，64KB 缓冲），返回 `{path, name}`；
    - 结果通过 `F3()` 以事件 `onSharedFileReceived` 发给 Flutter（Dart 收到 `{path, name}`）。
  - 若 `bVar.p()`（requiresMediaPermission）为真且尚无媒体权限（`K3()` 为假）→ `O4()` 请求 `READ_MEDIA_IMAGES`（SDK34+ 还请求 `READ_MEDIA_VISUAL_USER_SELECTED`；SDK33 只请求 `READ_MEDIA_IMAGES`；SDK<33 请求 `READ_EXTERNAL_STORAGE`），requestCode `1002`；此时本次调用返回 null。
  - 权限回调 `onRequestPermissionsResult(1002)`：授权则重新执行 `E3()`；拒绝则 `g4()` 发送事件 `onSharedImagePermissionDenied` 并 `R2()` 清除 pending。
  - `clearPendingSharedImagePermissionRequest`：`R2()` 清除 `f11837e1/f11840g1/f11838f1/B0`。

### 3.5 限制与边界

- **仅处理首个 URI**：`H(intent)` 收集 SEND 的 `EXTRA_STREAM`、ClipData 全部条目、`data`；但 `z()`、`k()`、`m()` 都只取 `r0.L2(list)`（第一个元素）。`SEND_MULTIPLE` 多张图片时其余会被丢弃（缓存路径只含第一张）。
- **Manifest 白名单限制**：只有 csv/xls/xlsx 与 image/*；纯文本、PDF、其它文件类型不会进入 ShareReceiveActivity。
- **缓存路径与权限路径二选一**：单 content URI 且可打开流 → 缓存复制（无需媒体权限）；否则仅对图片 content URI 走权限路径（需 READ_MEDIA_IMAGES，用户拒绝后失败）；`file://` URI 直接转发 MainActivity 并在 `t3()` 中复制。
- **缓存文件生命周期**：`cacheDir/shared_imports/` 中的文件**没有主动清理逻辑**（只有系统清缓存时回收）；`X3()` 仅做路径归属校验。
- **Activity 生命周期**：`noHistory=true`、`autoRemoveFromRecents=true`、`excludeFromRecents=true`、`taskAffinity=""`，处理完立即 finish；`ShareReceiveActivity` 自身不显示 UI（主题透明）。
- **MIME 不确定性**：无法判定 MIME 时默认扩展名 `xlsx`；`*/*`/`application/octet-stream` 会回退到 `ContentResolver.getType(uri)`。
- **超大文件**：原生层无显式大小上限（仅流式复制）；Dart 侧限制未确认。

---

## 4. URL Scheme / deep link / shortcuts / widget

### 4.1 Manifest 中的 scheme 与 deep link

- `MainActivity`：只有 `MAIN + LAUNCHER`，**没有** VIEW / BROWSABLE / http(s) / 自定义 scheme 过滤器。
- `ShareReceiveActivity`：VIEW 过滤器仅 `content://` 与 `file://`（配合 csv/xls/xlsx MIME），用于“用 iCost 打开文件”。
- `WXEntryActivity`（`com.gostraight.smallAccountBook.wxapi.WXEntryActivity`）：VIEW + scheme `wxd80ca18490b09465`（微信回调）。
- 微信支付/登录另有 `FluwxWXEntryActivity` 及 `WXEntryActivity`/`WXPayEntryActivity` 两个 activity-alias（target `com.jarvan.fluwx.wxapi.FluwxWXEntryActivity`）。
- **`icost://launcher-shortcut/...` 没有 Manifest intent-filter**：仅由静态 shortcuts 与小组件 PendingIntent 通过显式组件（`ShareReceiveActivity`）启动。
- 其他 scheme：`android-app` 仅用于解析 referrer 来源包；`tbopen` 在 `<queries>` 中声明（支付宝/淘宝相关包查询），不是入口。

### 4.2 静态快捷方式（`res/xml/shortcuts.xml`）

| shortcutId | 标签 | action / data | targetClass |
|---|---|---|---|
| `quick_add` | 记一笔账 | `VIEW` + `icost://launcher-shortcut/quick_add` | `ShareReceiveActivity` |
| `template_select` | 使用模板记账 | `VIEW` + `icost://launcher-shortcut/template_select` | `ShareReceiveActivity` |
| `open_asset` | 资产账户 | `VIEW` + `icost://launcher-shortcut/open_asset` | `ShareReceiveActivity` |
| `open_statistics` | 统计首页 | `VIEW` + `icost://launcher-shortcut/open_statistics` | `ShareReceiveActivity` |

调用链：Launcher 快捷方式 → `ShareReceiveActivity.p()`（`u()` 命中 `icost/launcher-shortcut`）→ `l()` 原样转发 `VIEW`+`data` 给 `MainActivity` → `MainActivity.I3(intent)`：

```java
Uri data = intent.getData();
String action = intent.getStringExtra("action");
if (action == null) action = j5(data); // 若 data 是 icost://launcher-shortcut/<seg> 且 seg ∈ {quick_add, template_add, template_select, open_asset, open_statistics}
if (action != null && f11846j1.contains(action)) {
    String ledgerId = intent.getStringExtra("ledger_id");
    String ledgerName = intent.getStringExtra("ledger_name");
    String templatePkey = intent.getStringExtra("template_pkey");
    Map map = {action, ledger_id, ledger_name, template_pkey};
    // 通过 widget_action 通道发 onWidgetAction（通道未就绪时暂存 f11844i1，getPendingAction 可取）
    intent.removeExtra("action");
    if (S3(data)) { intent.setData(null); }
}
```

### 4.3 Widget 入口

Manifest 中 10 个 `AppWidgetProvider`（均 exported=true，接收 `APPWIDGET_UPDATE` 与各自的刷新广播）及 7 个配置 Activity（`APPWIDGET_CONFIGURE`）：

| Provider | 刷新 action | 配置 Activity |
|---|---|---|
| `ICOutcomeWidgetProvider` | `com.gostraight.smallAccountBook.WIDGET_REFRESH` | `WidgetConfigActivity` |
| `ICAssetWidgetProvider` | `...ASSET_WIDGET_REFRESH` | `WidgetConfigActivity` |
| `ICQuickOpenWidgetProvider` | `...QUICK_OPEN_WIDGET_REFRESH` | `QuickOpenWidgetConfigActivity` |
| `ICBudgetWidgetProvider` | `...BUDGET_WIDGET_REFRESH` | `BudgetWidgetConfigActivity` |
| `ICOutcomeMediumWidgetProvider` | `...OUTCOME_MEDIUM_WIDGET_REFRESH` | `OutcomeMediumWidgetConfigActivity` |
| `ICTemplateWidgetProvider` | `...TEMPLATE_WIDGET_REFRESH` | `WidgetConfigActivity` |
| `ICTemplateLargeWidgetProvider` | `...TEMPLATE_LARGE_WIDGET_REFRESH` | — |
| `ICTrendChartWidgetProvider` | `...TREND_CHART_WIDGET_REFRESH` | `TrendChartWidgetConfigActivity` |
| `ICSavingMediumWidgetProvider` | `...SAVING_MEDIUM_WIDGET_REFRESH` | `SavingMediumWidgetConfigActivity` |
| `ICCalendarWidgetProvider` | `...CALENDAR_WIDGET_REFRESH` | `CalendarWidgetConfigActivity` |

**点击行为**（Provider 的 `onUpdate` 里创建 PendingIntent）：

- 目标统一为 `ShareReceiveActivity`（显式 Intent），`intent.setFlags(335544320)`（`NEW_TASK|CLEAR_TOP`），`PendingIntent.getActivity(ctx, appWidgetId, intent, 201326592)`（`FLAG_UPDATE_CURRENT|FLAG_IMMUTABLE`）。
- 附加参数：
  - `ICQuickOpenWidgetProvider`：`action="quick_add"`、`ledger_id=<id>`、`ledger_name=<name>`；
  - `ICTemplateWidgetProvider`：`action="template_add"`、`template_pkey=<pkey>`（每个模板槽位独立 requestCode `("template_"+appWidgetId+"_"+idx).hashCode()`）；
  - 其余 Provider 的整卡点击无额外参数，仅打开 App 主界面。
- 流转：`ShareReceiveActivity.p()` 无 URI → `j(intent2)` 转发 MainActivity（flags `872480769`）→ `MainActivity.I3` 读取 `action` extra → 发 `onWidgetAction` 到 `widget_action` 通道；Dart 也可调用 `getPendingAction` 取暂存值 `f11844i1`。
- 小组件配置存储：`SharedPreferences("icost_widget_config")`，键 `ledger_id_<id>`、`ledger_name_<id>`、`time_range_<id>`（day/week/month/year）、`theme_<id>`（auto/light/dark）、`amount_display_<id>`、`day_<id>` 等；配置 Activity 通过 `intent.putExtra("appWidgetId", id); setResult(RESULT_OK, intent)` 返回。
- 小组件数据存储：`SharedPreferences("icost_widget_data")`，键包括 `widget_data`、`statistics`、`trend_data`、`calendar_data`、`ledger_list`、`template_list`、`saving_list`、`asset_data` 等，由 Flutter 通过 `com.gostraight.smallAccountBook/widget` 通道同步；`ICostApplication.onConfigurationChanged` 会触发所有 widget `onUpdate`。

### 4.4 其他 Intent 入口

- `MainActivity.I3` 还处理 `action="auto_bookkeeping_bill"`（从通知/外部 Intent 直接带入 OCR 字段 → `o5()` / `a5()`）与 `action="keep_alive_recover"`（触发权限检查 `O3()`）。
- `OcrScanTriggerActivity`（exported=false，需显式组件启动）接受 `action="scan"|"show_error"`。
- 通知点击：`AutoBookkeepingAccessibilityService.g1()` 使用 `getLaunchIntentForPackage` 的 PendingIntent（requestCode 10021，`UPDATE_CURRENT|IMMUTABLE`），无自定义 scheme。

---

## 5. Android 上的截图保存 / 裁剪逻辑、路径与清理

### 5.1 截屏与裁剪

- API：`AccessibilityService.takeScreenshot(0, executor, callback)`（要求 API>=30 且 `canTakeScreenshot="true"`）；失败/不支持时返回失败码并回调 `callbacks.j()` 或 `b("截图失败(code=...)") `。
- 结果转换：`Bitmap.wrapHardwareBuffer(hardwareBuffer, colorSpace)` → `copy(Bitmap.Config.ARGB_8888, false)` → 释放 HardwareBuffer。
- 裁剪：仅去掉顶部状态栏：
  ```java
  int statusBar = min(realStatusBarHeight, height/4);
  Bitmap cropped = Bitmap.createBitmap(bitmap, 0, statusBar, width, height - statusBar);
  ```
- OCR 前缩放上限：`maxSizeLen = min(max(ceil(maxSide * 640 / minSide), 960), 1440)`，由 JNI det 阶段按最长边缩放并 32 对齐（不直接改 Bitmap 尺寸，除 cls/rec 内部 crop 外）。
- 手动模式与 `save_bill_screenshot` 开启时保留原始全屏 Bitmap（`f39825j`），否则只保留裁剪后的 Bitmap 供 OCR。

### 5.2 保存路径与格式

| 内容 | 路径 | 格式/质量 | 代码 |
|---|---|---|---|
| 自动记账截图 | `<cacheDir>/auto_bookkeeping_screenshots/bill_screenshot_<随机>.jpg` | JPEG，质量 85 | `uh.a0.G()`：`File.createTempFile("bill_screenshot_", ".jpg", new File(cacheDir,"auto_bookkeeping_screenshots"))` |
| 浮层附加图片（相册/相机） | `<cacheDir>/auto_bookkeeping_overlay_images/bill_image_<随机>.<ext>` | 原格式流复制；相机 Bitmap 压缩 JPEG 95 | `BillOverlayImagePickerActivity.k()/h()/n()` |
| 分享导入缓存 | `<cacheDir>/shared_imports/<ts>_<safeName>` | 原文件流复制（64KB 缓冲） | `ShareReceiveActivity.f()` / `MainActivity.t3()` |
| 快照/待保存队列 | `<filesDir>/auto_bookkeeping/{fallback_snapshot.json, native_auto_maps.json, pending_native_saves.json, duplicate_bill_cache.json}` | JSON | `rh.c0` |
| 诊断日志 | `<filesDir>/auto_bookkeeping_diag.log` | 文本，>120000 字符截取末 90000 字符 | `ph.b` |
| OCR 模型缓存 | `<cacheDir>/paddle_ocr/<modelDir>_det_v5.onnx` 等 | ONNX 资产复制 | `PaddleOcrFlutterPlugin.l()` |

- `FileProvider`：`com.gostraight.smallAccountBook.fltandroid.bill_overlay_file_provider`，仅暴露 `cache-path/auto_bookkeeping_overlay_images/`，用于相机 `ACTION_IMAGE_CAPTURE` 的 `output` URI（`FileProvider.h(...)` + `ClipData.newRawUri` + `addFlags(3)`）。
- 其他 FileProvider（image_picker、share_plus、fluwx）与本链路无直接关系。

### 5.3 自动清理逻辑

- `uh.a0.q(path)`：在 OCR 完成且 `f39827l`（服务关闭）为真时删除临时截图（`new File(path).delete()`）。
- `AutoBookkeepingAccessibilityService.R1(path, reason)`：仅当路径（`\`→`/` 规范化后）包含 `/auto_bookkeeping_screenshots/` 且以 `.jpg` 结尾时删除；调用点包括：
  - 账单流程状态清理 `s1()`（2925 行附近）；
  - 延迟账单被清理/重复回调/已被替代（3652/3658/3667/3674）；
  - 待保存账单队列失效（4142/4168）；
  - 原生弹窗未保存（`s5()` 4812）；
  - `F5()/I4()` 清理旧截图（5357 附近）。
- `MainActivity.D3(path)`：当浮层保存回调中 `includeScreenshot=false` 时删除当前截图（`mainActivity.f11868w0`），同样校验 `/auto_bookkeeping_screenshots/` + `.jpg`。
- `AutoBookkeepingFallbackService.A(path)`：兜底服务销毁/清理时按相同路径规则删除截图。
- 保存路径传递：`MainActivity.o3` 把 `screenshotPath` 与 `imagePaths` 写入 `pending_native_saves.json`（`c0.G`，字段 `id, userIdentityToken, billJson, screenshotPath, imagePaths(最多3), screenshotPendingUntil, createdAt`）；`getPendingNativeOverlaySaves` 返回仍有效且 token 匹配的条目，`removePendingNativeOverlaySave` 删除。
- 未主动清理的目录：`shared_imports/`、`auto_bookkeeping_overlay_images/`（依赖系统清理 cache）；`auto_bookkeeping_diag.log` 只做长度截断不删除。

---

## 6. 对轻量 Flutter 复刻的启发

### 6.1 必须走平台通道（Android 原生）的能力

| 能力 | 原因 | Android 实现要点 |
|---|---|---|
| 无障碍服务 + 事件/节点文本 | 读取微信/支付宝等第三方页面文本，Dart 无法直接访问 | `AccessibilityService` + `accessibility_service_config.xml`（windowState/ContentChanged，`canRetrieveWindowContent`） |
| 无障碍截屏 | `takeScreenshot` 仅系统 API 可用 | API>=30 `AccessibilityService.takeScreenshot` + HardwareBuffer→Bitmap；低版本降级为节点文本 |
| 悬浮窗 | 跨应用展示记账确认面板 | `SYSTEM_ALERT_WINDOW` + `WindowManager`（TYPE_APPLICATION_OVERLAY），或退化为应用内 BottomSheet/通知 |
| 前台服务/保活 | 维持无障碍服务与后台识别 | `FOREGROUND_SERVICE_SPECIAL_USE` + 常驻通知 + AlarmManager/WorkManager 自检（Android 14+ 需声明 subtype） |
| 控制中心磁贴 | 手动一键触发 | `TileService`（`BIND_QUICK_SETTINGS_TILE`） |
| 分享接收 | 从相册/微信/文件 App 分享图片/CSV | 透明 Activity + SEND/SEND_MULTIPLE/VIEW intent-filter，复制到 app cache 后交给 Flutter |
| 图片选择/相机 | 悬浮窗内添加账单图片 | `ACTION_IMAGE_CAPTURE` + FileProvider、`PICK_IMAGES`/`OPEN_DOCUMENT` |
| OCR 引擎 | Paddle ONNX 推理性能/模型体积 | JNI + ONNX Runtime + OpenCV；或改用 ML Kit/系统 OCR（需评估中文账单准确率） |
| 语音识别 | 语音记账（`lh.k3`） | 字节 SpeechEngine（流式 ASR）+ Android SpeechRecognizer 回退 |
| 静态快捷方式/小组件 | 桌面入口与数据展示 | `shortcuts.xml`、`AppWidgetProvider` + RemoteViews + SharedPreferences 数据同步 |
| 权限/自动修复 | 检测无障碍/悬浮窗/通知并跳转设置；ADB 授权后修复无障碍 | Settings.canDrawOverlays、Settings.Secure 读写（WRITE_SECURE_SETTINGS）、厂商自启动设置页 Intent |
| HEIF 编码 | 图片压缩/节省空间 | `LibheifEncoder`（libheif + kvazaar）或系统 `ImageDecoder/HeifWriter` |

### 6.2 iOS 对应建议

| Android 能力 | iOS 替代方案（建议） |
|---|---|
| AccessibilityService 读屏 + 截屏 | iOS 无跨应用读屏/截屏接口。改为：**Share Extension**（相册/文件/其他 App 分享图片到 iCost）、**App Intents / Shortcuts**（“记一笔”快捷指令，可接收图片/文本/剪贴板输入）、**Control Center Control Widget**（iOS 18+ 手动触发）、应用内相册/相机选择 + OCR。系统截屏无法自动监听，可在 App 回到前台时检查剪贴板/最近照片（需用户授权）作为近似替代。 |
| 悬浮窗 overlay | 不允许跨应用悬浮窗。用 Share Extension 自带 UI、App Intents 的短流程界面、通知 Action、或应用内确认页（可配合 Live Activity 展示进度）。 |
| 前台服务/保活 | 用 BGProcessingTask/BGAppRefreshTask 做有限后台任务；不做常驻保活。Share Extension 处理完立即把结果写入 App Group 容器，主 App 启动后读取（对应 `shared_imports` + `pendingSharedImport`）。 |
| 控制中心磁贴 | iOS 18 Control Widget（ControlWidget + App Intent）或主屏 App Shortcut；也可用锁屏/桌面小组件按钮。 |
| 静态快捷方式 / widget | **App Shortcuts / AppIntents**（支持参数与 `icost://` 式 URL 路由）、**WidgetKit**（TimelineProvider + Link/Button(intent:)）；数据放 App Group UserDefaults（对应 SharedPreferences）。 |
| 分享接收 | **Share Extension**（NSExtensionActivationRule 支持 image、csv、xlsx、file 等），把文件复制到 App Group 临时目录，通过 App Group / 自定义 URL 交给主 App；主 App 读取后清理。 |
| OCR | **Vision** `VNRecognizeTextRequest`（`recognitionLanguages=["zh-Hans","en-US"]`、`accurate`、`usesLanguageCorrection`），或 VisionKit `DataScannerViewController`（实时）；若需与 Android 完全一致的 PP-OCR 结果，可把 `det_v5/rec_v5/cls_v2.onnx` 转 CoreML/ONNX Runtime iOS，或复用同一 C++ 推理代码。 |
| 语音记账 | `Speech` 框架（`SFSpeechRecognizer` 流式识别，需用户授权）或继续用远端 ASR WebSocket（Dart 层直接发流式音频）；不再需要字节 SDK 的 iOS 版本。 |
| 权限跳转/修复 | iOS 无“无障碍自动修复”等价物；用 `UIApplication.openSettingsURLString` 引导用户，状态通过 `AVAudioSession`/`PHPhotoLibrary`/`SFSpeechRecognizer.authorizationStatus` 检查。 |
| 截图裁剪 | Dart 层（`image` 包）或原生 `CGImage` 裁剪均可；iOS 端由分享/选择进入的图片无需去状态栏，可按内容自动裁剪。 |

### 6.3 可在 Dart 层完成的部分

- 账单文本解析/正则/金额提取/列表页过滤（Android 当前在 `AutoBookkeepingAccessibilityService`、`vh.b`、`nh.m`、`fallback.a` 中大量硬编码；复刻时可移到 Dart，仅把“原始文本/截图路径/包名/时间”从平台通道传入）。
- 状态机与防抖/重试/代际（页面切换丢弃过期结果）、重复账单判断、账本/分类/账户映射（`u2`、`rh.e`、`c0` 快照）、AI 配额与远端请求（当前 Android 原生也在做，复刻可统一放 Dart）。
- 快照持久化（`fallback_snapshot.json`、`pending_native_saves.json`、`native_auto_maps.json`、`duplicate_bill_cache.json`）可改为 Dart 侧 JSON/Isar/Realm。
- 设置同步（`auto_bookkeeping_prefs` 的 sync* 方法）可合并为单一配置对象；平台侧只保留必要权限状态查询。
- UI：原生浮层复刻为 Flutter 页面/弹窗即可（Android 若保留跨应用浮层，可让原生只承载一个 `FlutterEngine` + `FlutterView` 的悬浮窗，或保留原生轻量 UI 仅做展示/回传数据）。
- OCR 后处理（行合并、噪声过滤）与裁剪参数计算可放 Dart（通过平台通道拿原始识别行及坐标）。
- 分享文件接收后的类型判断、文件名清洗、导入流程可在 Dart 完成；平台只负责把 URI/缓存路径安全地交给 Dart。

### 6.4 建议的最小平台通道契约

- `ocr`：`init(models, labels, threads)` / `recognize(imagePath|bytes, maxSizeLen, runCls)` → `{results:[{text, confidence, points, clsLabel, clsScore}], width, height, timing}` / `release`（Android 接 Paddle JNI，iOS 接 Vision）。
- `capture`：`takeScreenshot()` → `{path, width, height}`（Android 无障碍截屏；iOS 仅应用内/分享图片）。
- `share`：事件 `onSharedFileReceived({path, name, mime, isImage})`；方法 `getPendingSharedFile()`、`clearPending()`。
- `overlay`（Android）：`showBillOverlay(bill, screenshotPath)`、`dismissOverlay()`、事件 `onOverlaySave({billJson, includeScreenshot, screenshotPath, imagePaths})`、`onOverlayCancel`。
- `entry`：`onWidgetAction({action, ledger_id, ledger_name, template_pkey})`、`getPendingAction()`。
- `permissions`：查询/打开各权限设置页，返回状态；Android 额外提供 `repairAccessibility`。
- `speech`：`start/stop/cancel` + `onSpeechPartial/Final/Error`。

---

## 7. 未确认点 / 待进一步验证

1. **det 后处理阈值、unclip 参数与 rec 宽度上限 320**：已从 JNI 确认 det 二值化阈值 0.3、输入 32 对齐、mean/scale；但 box_thresh（常见 0.6）与 unclip_ratio（常见 1.5/1.6）在反编译伪代码中未直接出现，可能内联在 `FUN_00118cb0` 调用的辅助函数/立即数中，未逐条确认。
2. **`nativeForward` 第 4/6 个 int 参数语义**：Java 固定传 `1, runCls, 1`；从伪代码看第一个控制是否执行 det，第三个影响 det/rec 分支与返回内容，具体命名未确认。
3. **`PaddleOcrNative.recognize`**：`autobookkeeping.pipeline.PaddleOcrNative` 声明了 `native String recognize(Bitmap, String, String, String, String)`，但 JNI 库未导出该符号且全工程无调用点，判定为遗留/死代码。
4. **`com.gostraight.smallAccountBook/snapshot_ocr` 通道**：Dart 字符串中存在 `onScreenshotCaptured`、`snapshot_ocr` 及 `OHOS OCR` 字样，但 Android Java 层未找到对应 `MethodChannel` 注册（可能为 OHOS/其他平台实现，或仅在 Dart 侧注册由原生不存在的平台调用）。
5. **`MainActivity` 的 `permissions` 通道完整方法表**：`c3()` 方法 JADX 反编译失败（方法体 dump skipped），方法名仅从 `libapp.so` 字符串推断；每个方法的具体返回结构与实现细节需结合动态调用或 Dex 反汇编确认。
6. **`AutoBookkeepingAccessibilityService` 的完整业务规则**：10000+ 行中包含大量针对微信/支付宝/京东/美团/云闪付等 App 的页面结构解析、关键词表、状态机分支（`b1`/`K2`/`C4`/`M2` 等）；本报告聚焦触发链路与原生接口，未逐条穷举所有 App 适配规则。
7. **`fallback.a` 的 AI 请求/响应加解密细节**：确认端点、HMAC-SHA1 头、60s 超时及存在 AES/Base64 工具与 24 字节密钥常量，但请求体加密字段与响应解密流程未完整还原。
8. **延迟截图状态机（`d` + 枚举 `b`）**：`HOLDING/RELEASED/HANDED_OFF/COMPLETED/DISCARDED` 与 `J1/N5/O5/E4/K1` 的完整转换时序未逐分支验证；已确认用于“结构化账单延迟支付弹窗 + 延迟截图 + pendingSaveId”流程。
9. **overlay UI 内部细节**：`overlay.b` 的 13859 行包含大量自绘 View/动画/交互逻辑（金额键盘、分类选择、账户选择、标签、图片网格、AI 进度等）；本报告只覆盖入口、窗口类型、状态回调与保存/取消/图片选择链路。
10. **Dart 侧对分享文件的大小/类型限制、语音通道的豆包配置来源**：`libapp.so` 仅能读到字符串（`doubaoASRConfig`、`volc.bigasr.sauc.duration`、`wss://openspeech.bytedance.com`、`/api/v3/sauc/bigmodel` 等），具体参数与风控/降级逻辑需结合 Dart 反编译或动态验证。
11. **`WXEntryActivity`/`Fluwx` 支付回调与 URL scheme**：Manifest 与类仅确认存在，微信登录/支付业务逻辑未展开。
12. **HEIF 编码器**：`LibheifEncoder` 仅确认 JNI 方法与库依赖，实际调用点（Dart/图片保存链路）未在原生层定位。
