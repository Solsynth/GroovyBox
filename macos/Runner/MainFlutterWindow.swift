import Cocoa
import FlutterMacOS
import multiview_desktop

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    // One engine, many views: the plugin owns the engine so every OS window is
    // a FlutterView on the same isolate. The mini player is a view in this app,
    // not a second engine with its own copy of the native singletons.
    let engine = FlutterEngine(
      name: "main_flutter_engine",
      project: nil,
      allowHeadlessExecution: true
    )
    MultiviewDesktopPlugin.prepareEngine(engine, window: self)

    let flutterViewController = FlutterViewController(
      engine: engine,
      nibName: nil,
      bundle: nil
    )
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: false)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerJapaneseRomanizerChannel(messenger: engine.binaryMessenger)

    super.awakeFromNib()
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
