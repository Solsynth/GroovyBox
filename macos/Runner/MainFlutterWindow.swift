import Cocoa
import FlutterMacOS
import multiview_desktop

/// Registrar that restores the pre-multiview `view`/`viewController` contract.
///
/// `FlutterEngineRegistrar.view` resolves view identifier 0, but once
/// `enableMultiView()` is active the engine registers the first
/// `FlutterViewController` under identifier 1. Every plugin that reads
/// `registrar.view` therefore got nil; the `irondash_engine_context` view
/// lookup that `super_native_extensions` uses for context menus failed with
/// `invalid engine handle` and every later menu threw `platformContextNotFound`.
private final class MainViewPluginRegistrar: NSObject, FlutterPluginRegistrar {
  private let base: FlutterPluginRegistrar
  private let mainView: NSView?
  private let mainViewController: NSViewController?

  init(
    base: FlutterPluginRegistrar,
    view: NSView?,
    viewController: NSViewController?
  ) {
    self.base = base
    self.mainView = view
    self.mainViewController = viewController
  }

  var engineIdentifier: Int64 { base.engineIdentifier }
  var messenger: FlutterBinaryMessenger { base.messenger }
  var textures: FlutterTextureRegistry { base.textures }
  var view: NSView? { mainView ?? base.view }
  var viewController: NSViewController? { mainViewController ?? base.viewController }

  func addMethodCallDelegate(_ delegate: FlutterPlugin, channel: FlutterMethodChannel) {
    base.addMethodCallDelegate(delegate, channel: channel)
  }

  func addApplicationDelegate(_ delegate: FlutterAppLifecycleDelegate) {
    base.addApplicationDelegate(delegate)
  }

  func register(_ factory: FlutterPlatformViewFactory, withId factoryId: String) {
    base.register(factory, withId: factoryId)
  }

  func publish(_ value: NSObject) {
    base.publish(value)
  }

  func valuePublished(byPlugin pluginKey: String) -> NSObject? {
    base.valuePublished(byPlugin: pluginKey)
  }

  func lookupKey(forAsset asset: String) -> String {
    base.lookupKey(forAsset: asset)
  }

  func lookupKey(forAsset asset: String, fromPackage package: String) -> String {
    base.lookupKey(forAsset: asset, fromPackage: package)
  }
}

/// Forwards plugin registration to the FlutterViewController's engine while
/// giving each registrar the main window's inner FlutterView.
private final class MainViewPluginRegistry: NSObject, FlutterPluginRegistry {
  private let base: FlutterPluginRegistry
  private let mainView: NSView?
  private let mainViewController: NSViewController?

  init(
    base: FlutterPluginRegistry,
    view: NSView?,
    viewController: NSViewController?
  ) {
    self.base = base
    self.mainView = view
    self.mainViewController = viewController
  }

  func registrar(forPlugin pluginKey: String) -> FlutterPluginRegistrar {
    MainViewPluginRegistrar(
      base: base.registrar(forPlugin: pluginKey),
      view: mainView,
      viewController: mainViewController
    )
  }

  func valuePublished(byPlugin pluginKey: String) -> NSObject? {
    base.valuePublished(byPlugin: pluginKey)
  }
}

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

    // `enableMultiView()` leaves FlutterEngineRegistrar.view nil, and
    // FlutterViewController.view is a wrapper view rather than the inner
    // FlutterView that receives mouse events. Supply the inner FlutterView so
    // irondash/super_native_extensions (context menus, drag contexts) and
    // pickers resolve the same view AppKit delivers events to.
    let mainFlutterView =
      (flutterViewController.value(forKey: "flutterView") as? NSView)
      ?? flutterViewController.view
    RegisterGeneratedPlugins(
      registry: MainViewPluginRegistry(
        base: flutterViewController,
        view: mainFlutterView,
        viewController: flutterViewController
      )
    )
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
