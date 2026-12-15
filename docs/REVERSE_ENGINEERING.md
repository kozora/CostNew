# 逆向工程摘要（iCost Android APK）

## 样本

- 文件：`iCost安卓.apk`，sha256 `be50c5d1d08f89902d120a3cfe0bdd687d210503894a51499aa5643e18e01cc8`
- 包名：`com.gostraight.smallAccountBook.fltandroid`，versionName 1.2.1，versionCode 261205002
- Flutter/Dart AOT：libflutter.so 标明 Dart 3.12.2；`identify_flutter_build`（REA Evidence `ev_4134bc7e...`）给出 snapshot hash `ace654289f5abc240509fc941453ebc5`，arm64-v8a。
- 主要原生库：`libapp.so`（22MB，Dart 业务与 AOT 代码）、`libflutter.so`、`libpaddle_ocr_jni.so`、`libonnxruntime.so`、`libopencv_java4.so`、`libspeechengine.so`、`libaudioeffect.so`、HEIF 编解码库。

## 方法与工具

1. **REA**：open_binary + inspect_artifact（APK 成员清单）、identify_flutter_build、inspect_byte_entropy 等；REA Android 工具因缺少调用方 JADX MCP JAR 未直接使用（按技能恢复建议记录了 blocker）。
2. **JADX 1.5.6 CLI**（/root/rea/tools/jadx + JDK 21）：反编译 classes*.dex 与资源，得到 AndroidManifest、MainActivity、AutoBookkeepingAccessibilityService、pipeline、fallback、overlay、entry、ShareReceiveActivity、PaddleOcrFlutterPlugin 等。
3. **Blutter**（worawit/blutter，构建 Dart 3.12.2 Android arm64 运行时；对旧 ICU 常量与 std::format 做兼容补丁后成功）：
   - 输出 `blutter_out/asm/*.dart`（Dart AOT 反汇编）、`pp.txt`（Object Pool 字符串）、`objs.txt`。
   - 类名/函数名已混淆（如 LCs.dart），但 object pool 中 28k+ 字符串可读；提取干净字符串表 `dart_strings_clean.txt`。
   - 据字符串确认：`LocalParser` 多策略、`SnapshotAlipay 金额锚点`、`SnapshotImport 解析器`、`AlipayParser`、`PaddleOcrFlutter PP-OCRv6 tiny`、`oneapi2.icostapp.com/v3/workflows/run`、AI 每日用量键、账户匹配与学习映射日志、分期/周期/预算/退款/报销等中文规则提示。
4. **网页文档**：抓取 help.icostapp.com 相关页并整理为 `PRO_FEATURES_SPEC.md`。

## 关键结论（APK 行为）

- 智能记账 Android 入口三类：无障碍自动弹出、控制中心磁贴、截图分享；辅助 OCR 为自研 PaddleOCR PP-OCRv6 tiny（det_v5/rec_v5/cls_v2 ONNX）。
- ShareReceiveActivity 接收 image/* 与 csv/xls/xlsx，仅取首个 URI，复制到 cacheDir/shared_imports 后交给 Flutter（`share_receive` 通道）。
- 账户自动匹配：尾号 4 位正则 + 支付方式关键词包含；多个候选不唯一匹配；可配置兜底账户。
- 截图解析细节：
  - LocalParser 金额策略 1-4（带符号行/关键词/逐行/日期前后段）+ 候选评分；
  - 支付宝具有“金额锚点/时间坐标锚点”与附近行评分；
  - “订单数据不完整(商品折叠+总价缺失)”时放弃解析；
  - 支付方式解析支持“付款方式/支付方式/使用xx支付”等行。
- AI：截图识别/分享图片识别可走云端 workflow，需登录/会员状态与加密请求参数，受每日配额限制，上限由服务端配置；本复刻未使用该接口，改用本地规则 + 可配置 OpenAI 兼容 API。

## 产物位置

- JADX 反编译：`/root/icost/jadx_out/`
- Blutter 输出：`/root/icost/blutter_out/`（asm、pp.txt、objs.txt、blutter_frida.js）
- 提取的 libapp.so / libflutter.so 等：`/root/icost/extract/lib/arm64-v8a/`
- 详细报告：`/root/icost/specs/ANDROID_NATIVE_FLOW.md`、`PRO_FEATURES_SPEC.md`、`SMART_IMPLEMENTATION.md`、`EDITOR_IMPLEMENTATION.md`
