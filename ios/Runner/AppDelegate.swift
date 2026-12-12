import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    do {
      try AVAudioSession.sharedInstance().setCategory(
        .playback,
        mode: .default,
        options: [.allowAirPlay, .allowBluetooth, .allowBluetoothA2DP]
      )
      try AVAudioSession.sharedInstance().setActive(true)
    } catch {
      print("[AppDelegate] Failed to set AVAudioSession category: \(error)")
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "JapaneseRomanizer")?.messenger() {
      registerJapaneseRomanizerChannel(messenger: messenger)
    }
  }
}

private func registerJapaneseRomanizerChannel(messenger: FlutterBinaryMessenger) {
  let channel = FlutterMethodChannel(
    name: "dev.solsynth.groovybox/romanizer",
    binaryMessenger: messenger
  )
  channel.setMethodCallHandler { call, result in
    guard call.method == "romanizeJapaneseBatch",
      let lines = call.arguments as? [String]
    else {
      result(FlutterMethodNotImplemented)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let output = lines.map(romanizeJapaneseLine)
      DispatchQueue.main.async {
        result(output)
      }
    }
  }
}

private func romanizeJapaneseLine(_ text: String) -> String {
  let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
  if trimmed.isEmpty { return "" }
  let cfText = trimmed as CFString
  let range = CFRange(location: 0, length: CFStringGetLength(cfText))
  let locale = Locale(identifier: "ja") as CFLocale
  guard
    let tokenizer = CFStringTokenizerCreate(
      kCFAllocatorDefault,
      cfText,
      range,
      kCFStringTokenizerUnitWord,
      locale
    )
  else {
    return trimmed
  }
  var tokens: [String] = []
  var tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
  while !tokenType.isEmpty {
    if let latin = CFStringTokenizerCopyCurrentTokenAttribute(
      tokenizer,
      kCFStringTokenizerAttributeLatinTranscription
    ) as? String, !latin.isEmpty {
      tokens.append(latin)
    } else {
      let tokenRange = CFStringTokenizerGetCurrentTokenRange(tokenizer)
      if tokenRange.location != kCFNotFound, tokenRange.length > 0,
        let sub = CFStringCreateWithSubstring(kCFAllocatorDefault, cfText, tokenRange) as String?
      {
        let piece = sub.trimmingCharacters(in: .whitespacesAndNewlines)
        if !piece.isEmpty {
          tokens.append(piece)
        }
      }
    }
    tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
  }
  return tokens.joined(separator: " ")
}
