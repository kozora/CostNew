import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// OCR 识别出的一行文字及其在图片中的像素坐标。
class OcrLine {
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final double? confidence;

  const OcrLine({
    required this.text,
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
    this.confidence,
  });

  double get height => bottom - top;
  double get width => right - left;
  double get centerY => (top + bottom) / 2;

  Map<String, dynamic> toJson() => {
    'text': text,
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
    'confidence': confidence,
  };

  factory OcrLine.fromJson(Map<String, dynamic> j) => OcrLine(
    text: j['text'] as String? ?? '',
    left: (j['left'] as num?)?.toDouble() ?? 0,
    top: (j['top'] as num?)?.toDouble() ?? 0,
    right: (j['right'] as num?)?.toDouble() ?? 0,
    bottom: (j['bottom'] as num?)?.toDouble() ?? 0,
    confidence: (j['confidence'] as num?)?.toDouble(),
  );
}

/// 一次 OCR 的完整结果。
class OcrResult {
  final String text;
  final List<OcrLine> lines;
  final double width;
  final double height;

  const OcrResult({
    required this.text,
    this.lines = const [],
    this.width = 0,
    this.height = 0,
  });

  bool get isEmpty => text.trim().isEmpty && lines.isEmpty;

  factory OcrResult.fromText(
    String text, {
    List<OcrLine> lines = const [],
    double width = 0,
    double height = 0,
  }) => OcrResult(text: text, lines: lines, width: width, height: height);
}

/// OCR 服务异常（消息为可直接展示的中文）。
class OcrException implements Exception {
  final String message;
  const OcrException(this.message);

  @override
  String toString() => message;
}

/// 基于 google_mlkit_text_recognition 的本地 OCR 服务。
///
/// 用法：
///   final ocr = OcrService();
///   final result = await ocr.recognizeImage(path);
///   await ocr.dispose();
class OcrService {
  TextRecognizer? _recognizer;
  bool _disposed = false;

  TextRecognizer _ensureRecognizer() {
    final existing = _recognizer;
    if (existing != null) return existing;
    // 中文脚本（简繁兼容）。
    final created = TextRecognizer(script: TextRecognitionScript.chinese);
    _recognizer = created;
    return created;
  }

  /// 识别一张图片中的文字。失败时抛出 [OcrException]（中文可读）。
  Future<OcrResult> recognizeImage(String imagePath) async {
    if (_disposed) {
      throw const OcrException('OCR 服务已释放，请重新创建');
    }
    final path = imagePath.trim();
    if (path.isEmpty) {
      throw const OcrException('图片路径为空');
    }
    final file = File(path);
    if (!await file.exists()) {
      throw const OcrException('图片文件不存在或已删除');
    }
    // iOS 使用原生 Vision OCR（支持简体/繁体中文）；Android 使用 ML Kit 中文识别。
    if (Platform.isIOS) {
      return _recognizeWithVision(path);
    }
    try {
      final recognized = await _ensureRecognizer().processImage(
        InputImage.fromFilePath(path),
      );
      final lines = <OcrLine>[];
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final box = line.boundingBox;
          lines.add(
            OcrLine(
              text: line.text,
              left: box.left.toDouble(),
              top: box.top.toDouble(),
              right: box.right.toDouble(),
              bottom: box.bottom.toDouble(),
              confidence: line.confidence,
            ),
          );
        }
      }
      var width = 0.0;
      var height = 0.0;
      for (final line in lines) {
        width = math.max(width, line.right);
        height = math.max(height, line.bottom);
      }
      return OcrResult(
        text: recognized.text,
        lines: lines,
        width: width,
        height: height,
      );
    } on OcrException {
      rethrow;
    } catch (e) {
      throw OcrException('文字识别失败：$e');
    }
  }

  static const MethodChannel _visionChannel = MethodChannel('icost_clone/ocr');

  Future<OcrResult> _recognizeWithVision(String path) async {
    try {
      final raw = await _visionChannel.invokeMethod<dynamic>('recognizeImage', {
        'path': path,
      });
      if (raw is! Map) {
        throw const OcrException('文字识别失败：原生 OCR 未返回结果');
      }
      final map = Map<String, dynamic>.from(raw);
      final lines = <OcrLine>[];
      for (final item in (map['lines'] as List? ?? const [])) {
        if (item is Map) {
          lines.add(OcrLine.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      final text = (map['text'] as String?) ?? '';
      return OcrResult(
        text: text,
        lines: lines,
        width: (map['width'] as num?)?.toDouble() ?? 0,
        height: (map['height'] as num?)?.toDouble() ?? 0,
      );
    } on OcrException {
      rethrow;
    } on PlatformException catch (e) {
      throw OcrException(e.message ?? '文字识别失败');
    } on MissingPluginException {
      throw const OcrException('原生 OCR 通道未注册，请重新构建 App');
    } catch (e) {
      throw OcrException('文字识别失败：$e');
    }
  }

  /// 一次性识别（内部创建并释放 TextRecognizer）。
  static Future<OcrResult> recognizeImageFile(String imagePath) async {
    final service = OcrService();
    try {
      return await service.recognizeImage(imagePath);
    } finally {
      await service.dispose();
    }
  }

  /// 释放 OCR 引擎资源。
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final r = _recognizer;
    _recognizer = null;
    if (r != null) {
      try {
        await r.close();
      } catch (_) {
        // 释放失败不阻断页面退出。
      }
    }
  }
}
