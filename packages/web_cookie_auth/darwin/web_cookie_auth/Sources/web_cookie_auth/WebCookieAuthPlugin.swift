import Foundation
import WebKit

#if os(iOS)
import Flutter
import UIKit
#else
import FlutterMacOS
import AppKit
#endif

public class WebCookieAuthPlugin: NSObject, FlutterPlugin {
  private static var activeSession: WebCookieAuthSession?

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
    let messenger = registrar.messenger()
    #else
    let messenger = registrar.messenger
    #endif

    let channel = FlutterMethodChannel(
      name: "dev.solsynth.groovybox/web_cookie_auth",
      binaryMessenger: messenger
    )
    let instance = WebCookieAuthPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "signInAndGetCookies":
      guard let args = call.arguments as? [String: Any],
            let urlString = args["url"] as? String,
            let url = URL(string: urlString),
            let targetHost = args["targetHost"] as? String else {
        result(FlutterError(
          code: "INVALID_ARGS",
          message: "Missing url or targetHost",
          details: nil
        ))
        return
      }
      let requiredCookieNames = args["requiredCookieNames"] as? [String] ?? []
      let title = args["title"] as? String ?? "Sign In"
      let userAgent = (args["userAgent"] as? String).flatMap {
        $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
      }

      DispatchQueue.main.async {
        WebCookieAuthPlugin.activeSession?.cancel()
        let session = WebCookieAuthSession(
          url: url,
          targetHost: targetHost.lowercased(),
          requiredCookieNames: Set(requiredCookieNames),
          title: title,
          userAgent: userAgent
        ) { cookieHeader in
          WebCookieAuthPlugin.activeSession = nil
          result(cookieHeader)
        }
        WebCookieAuthPlugin.activeSession = session
        session.present()
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

private final class WebCookieAuthSession: NSObject, WKNavigationDelegate, WKUIDelegate {
  private let url: URL
  private let targetHost: String
  private let requiredCookieNames: Set<String>
  private let title: String
  private let userAgent: String
  private var completion: ((String?) -> Void)?

  private var webView: WKWebView?
  private var popupWebView: WKWebView?

  #if os(iOS)
  private var navController: UINavigationController?
  private var popupController: UIViewController?
  #else
  private var window: NSWindow?
  private var popupWindow: NSWindow?
  #endif

  init(
    url: URL,
    targetHost: String,
    requiredCookieNames: Set<String>,
    title: String,
    userAgent: String?,
    completion: @escaping (String?) -> Void
  ) {
    self.url = url
    self.targetHost = targetHost
    self.requiredCookieNames = requiredCookieNames
    self.title = title
    self.userAgent = userAgent ?? WebCookieAuthSession.safariUserAgent()
    self.completion = completion
    super.init()
  }

  /// WKWebView's stock User-Agent omits the `Version/… Safari/…` tokens, so
  /// sites like YouTube Music show a "browser not supported" page even though
  /// WebKit is perfectly capable. Build the equivalent Safari UA instead.
  private static func safariUserAgent() -> String {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let safariVersion = "\(version.majorVersion).\(max(version.minorVersion, 0))"

    #if os(macOS)
    // Safari on macOS reports a frozen Intel/10.15 platform token.
    return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
      + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
      + "Version/\(safariVersion) Safari/605.1.15"
    #else
    let osVersion = "\(version.majorVersion)_\(max(version.minorVersion, 0))"
    let prefix: String
    if UIDevice.current.userInterfaceIdiom == .pad {
      prefix = "Mozilla/5.0 (iPad; CPU OS \(osVersion) like Mac OS X)"
    } else {
      prefix = "Mozilla/5.0 (iPhone; CPU iPhone OS \(osVersion) like Mac OS X)"
    }
    return prefix
      + " AppleWebKit/605.1.15 (KHTML, like Gecko)"
      + " Version/\(safariVersion) Mobile/15E148 Safari/604.1"
    #endif
  }

  func present() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.preferences.javaScriptCanOpenWindowsAutomatically = true

    let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 520, height: 700), configuration: config)
    wv.customUserAgent = userAgent
    wv.navigationDelegate = self
    wv.uiDelegate = self
    self.webView = wv

    #if os(iOS)
    let vc = UIViewController()
    vc.title = title
    vc.view = wv
    vc.navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel,
      target: self,
      action: #selector(onCancelPressed)
    )
    let nav = UINavigationController(rootViewController: vc)
    nav.modalPresentationStyle = .formSheet
    nav.presentationController?.delegate = self
    self.navController = nav

    if let presenter = topViewController() {
      presenter.present(nav, animated: true)
    } else {
      finish(nil)
      return
    }
    #else
    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 700),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    win.title = title
    win.isReleasedWhenClosed = false
    win.contentView = wv
    win.center()
    win.delegate = self
    self.window = win
    win.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    #endif

    wv.load(URLRequest(url: url))
  }

  func cancel() {
    finish(nil)
  }

  #if os(iOS)
  @objc private func onCancelPressed() {
    finish(nil)
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
    var top = keyWindow?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
  #endif

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard webView === self.webView else { return }
    checkCookies(currentUrl: webView.url)
  }

  private func checkCookies(currentUrl: URL?) {
    guard let host = currentUrl?.host?.lowercased(), hostMatchesTarget(host) else {
      return
    }

    webView?.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
      guard let self, self.completion != nil else { return }

      let matching = cookies.filter { cookie in
        guard self.cookieDomainMatches(cookie.domain, host: host) else { return false }
        if cookie.isSecure && currentUrl?.scheme?.lowercased() != "https" {
          return false
        }
        return !cookie.value.isEmpty
      }

      if !self.requiredCookieNames.isEmpty {
        let hasRequired = matching.contains { self.requiredCookieNames.contains($0.name) }
        if !hasRequired { return }
      } else if matching.isEmpty {
        return
      }

      // Deduplicate by cookie name, preferring more specific domain matches.
      var byName: [String: HTTPCookie] = [:]
      for cookie in matching {
        if let existing = byName[cookie.name] {
          if cookie.domain.count > existing.domain.count {
            byName[cookie.name] = cookie
          }
        } else {
          byName[cookie.name] = cookie
        }
      }

      let header = byName.values
        .sorted { $0.name < $1.name }
        .map { "\($0.name)=\($0.value)" }
        .joined(separator: "; ")

      DispatchQueue.main.async {
        self.finish(header)
      }
    }
  }

  private func hostMatchesTarget(_ host: String) -> Bool {
    if targetHost.isEmpty { return true }
    return host == targetHost || host.hasSuffix(".\(targetHost)")
  }

  private func cookieDomainMatches(_ domain: String, host: String) -> Bool {
    let d = domain.lowercased()
    if d == host { return true }
    if d.hasPrefix(".") {
      let bare = String(d.dropFirst())
      return host == bare || host.hasSuffix(d)
    }
    return host.hasSuffix(".\(d)")
  }

  // MARK: - WKUIDelegate (popups for Google OAuth / 2FA)

  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    let popup = WKWebView(frame: CGRect(x: 0, y: 0, width: 500, height: 640), configuration: configuration)
    popup.customUserAgent = userAgent
    popup.uiDelegate = self
    self.popupWebView = popup

    #if os(iOS)
    let vc = UIViewController()
    vc.view = popup
    self.popupController = vc
    navController?.present(vc, animated: true)
    #else
    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 500, height: 640),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    win.isReleasedWhenClosed = false
    win.contentView = popup
    win.center()
    self.popupWindow = win
    win.makeKeyAndOrderFront(nil)
    #endif

    return popup
  }

  func webViewDidClose(_ webView: WKWebView) {
    if webView === popupWebView {
      closePopup()
    } else if webView === self.webView {
      finish(nil)
    }
  }

  private func closePopup() {
    #if os(iOS)
    popupController?.dismiss(animated: true)
    popupController = nil
    #else
    popupWindow?.close()
    popupWindow = nil
    #endif
    popupWebView = nil
  }

  private func finish(_ cookieHeader: String?) {
    guard let cb = completion else { return }
    completion = nil

    closePopup()
    webView?.navigationDelegate = nil
    webView?.uiDelegate = nil
    webView = nil

    #if os(iOS)
    navController?.dismiss(animated: true)
    navController = nil
    #else
    window?.delegate = nil
    window?.close()
    window = nil
    #endif

    cb(cookieHeader)
  }
}

#if os(macOS)
extension WebCookieAuthSession: NSWindowDelegate {
  func windowWillClose(_ notification: Notification) {
    if (notification.object as? NSWindow) === window {
      finish(nil)
    }
  }
}
#else
extension WebCookieAuthSession: UIAdaptivePresentationControllerDelegate {
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(nil)
  }
}
#endif
