import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var ocrChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // 原生 Vision OCR 通道：iOS 上主链路使用 Vision（支持简体/繁体中文），
    // 避免 ML Kit Flutter 插件 iOS 端仅支持拉丁字符的问题。
    let channel = FlutterMethodChannel(
      name: "icost_clone/ocr",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleOcr(call: call, result: result)
    }
    ocrChannel = channel
  }

  private func handleOcr(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "recognizeImage" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String,
          !path.isEmpty else {
      result(FlutterError(code: "bad_args", message: "缺少图片路径", details: nil))
      return
    }
    guard let image = UIImage(contentsOfFile: path), let cgImage = image.cgImage else {
      result(FlutterError(code: "load_failed", message: "无法加载图片，请重新选择截图", details: nil))
      return
    }

    let request = VNRecognizeTextRequest { req, error in
      if let error = error {
        DispatchQueue.main.async {
          result(FlutterError(code: "ocr_failed", message: "文字识别失败：\(error.localizedDescription)", details: nil))
        }
        return
      }
      let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
      // Vision 坐标原点在左下角；按视觉上的从上到下、从左到右排序
      let sorted = observations.sorted { a, b in
        let dy = abs(a.boundingBox.midY - b.boundingBox.midY)
        if dy > 0.01 {
          return a.boundingBox.midY > b.boundingBox.midY
        }
        return a.boundingBox.minX < b.boundingBox.minX
      }
      let width = Double(cgImage.width)
      let height = Double(cgImage.height)
      var lines: [[String: Any]] = []
      for obs in sorted {
        guard let candidate = obs.topCandidates(1).first else { continue }
        let box = obs.boundingBox
        let left = Double(box.minX) * width
        let right = Double(box.maxX) * width
        let top = (1.0 - Double(box.maxY)) * height
        let bottom = (1.0 - Double(box.minY)) * height
        lines.append([
          "text": candidate.string,
          "left": left,
          "top": top,
          "right": right,
          "bottom": bottom,
          "confidence": Double(candidate.confidence),
        ])
      }
      let text = lines.compactMap { $0["text"] as? String }.joined(separator: "\n")
      DispatchQueue.main.async {
        result([
          "text": text,
          "lines": lines,
          "width": width,
          "height": height,
        ])
      }
    }
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try handler.perform([request])
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "ocr_failed", message: "文字识别失败：\(error.localizedDescription)", details: nil))
        }
      }
    }
  }
}
