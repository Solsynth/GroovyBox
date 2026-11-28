import Foundation
import WebKit

#if os(iOS)
import Flutter
import UIKit
#else
import FlutterMacOS
import AppKit
#endif

extension MusicKitPlugin {
  private static var activeWebAuth: MusicKitWebAuthSession?

  func authorizeViaWeb(
    developerToken: String,
    appName: String,
    appBuild: String,
    result: @escaping FlutterResult
  ) {
    guard !developerToken.isEmpty else {
      result(FlutterError(
        code: "ERR_NO_DEVELOPER_TOKEN",
        message: "Apple Music developer token is required for Web MusicKit JS sign-in.",
        details: nil
      ))
      return
    }

    DispatchQueue.main.async {
      MusicKitPlugin.activeWebAuth?.cancel()
      let session = MusicKitWebAuthSession(
        developerToken: developerToken,
        appName: appName,
        appBuild: appBuild
      ) { outcome in
        MusicKitPlugin.activeWebAuth = nil
        switch outcome {
        case .success(let token):
          result(token)
        case .failure(let error):
          result(error)
        }
      }
      MusicKitPlugin.activeWebAuth = session
      session.present()
    }
  }
}

private final class MusicKitWebAuthSession: NSObject, WKScriptMessageHandler, WKUIDelegate {
  enum Outcome {
    case success(String?)
    case failure(FlutterError)
  }

  private let developerToken: String
  private let appName: String
  private let appBuild: String
  private var completion: ((Outcome) -> Void)?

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
    developerToken: String,
    appName: String,
    appBuild: String,
    completion: @escaping (Outcome) -> Void
  ) {
    self.developerToken = developerToken
    self.appName = appName
    self.appBuild = appBuild
    self.completion = completion
    super.init()
  }

  func present() {
    let contentController = WKUserContentController()
    contentController.add(self, name: "musicKitWebAuth")

    let config = WKWebViewConfiguration()
    config.userContentController = contentController
    config.preferences.javaScriptCanOpenWindowsAutomatically = true

    let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 520, height: 680), configuration: config)
    wv.uiDelegate = self
    self.webView = wv

    #if os(iOS)
    let vc = UIViewController()
    vc.title = "Apple Music"
    vc.view = wv
    vc.navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel,
      target: self,
      action: #selector(onCancelPressed)
    )
    let nav = UINavigationController(rootViewController: vc)
    nav.modalPresentationStyle = .formSheet
    self.navController = nav

    if let presenter = topViewController() {
      presenter.present(nav, animated: true)
    } else {
      finish(.failure(FlutterError(code: "ERR_NO_VIEW_CONTROLLER", message: "Unable to present Apple Music web sign-in.", details: nil)))
      return
    }
    #else
    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    win.title = "Apple Music Sign-In (Web)"
    win.isReleasedWhenClosed = false
    win.contentView = wv
    win.center()
    win.delegate = self
    self.window = win
    win.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    #endif

    wv.loadHTMLString(buildAuthHtml(), baseURL: URL(string: "https://music.apple.com")!)
  }

  func cancel() {
    finish(.success(nil))
  }

  #if os(iOS)
  @objc private func onCancelPressed() {
    finish(.success(nil))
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

  func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    guard message.name == "musicKitWebAuth" else { return }
    guard let body = message.body as? [String: Any] else { return }

    if let token = body["token"] as? String, !token.isEmpty {
      finish(.success(token))
      return
    }
    if let errMsg = body["error"] as? String {
      finish(.failure(FlutterError(code: "ERR_WEB_AUTH", message: errMsg, details: nil)))
      return
    }
    finish(.success(nil))
  }

  // Apple ID sign-in opens a popup window (`authorize.music.apple.com`) that
  // communicates back via `window.opener.postMessage`.
  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    let popup = WKWebView(frame: CGRect(x: 0, y: 0, width: 500, height: 640), configuration: configuration)
    popup.uiDelegate = self
    self.popupWebView = popup

    #if os(iOS)
    let vc = UIViewController()
    vc.view = popup
    vc.modalPresentationStyle = .formSheet
    self.popupController = vc
    navController?.present(vc, animated: true)
    #else
    let popWin = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 500, height: 640),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    popWin.title = "Sign in with Apple"
    popWin.isReleasedWhenClosed = false
    popWin.contentView = popup
    popWin.center()
    self.popupWindow = popWin
    popWin.makeKeyAndOrderFront(nil)
    #endif

    return popup
  }

  func webViewDidClose(_ webView: WKWebView) {
    if webView === popupWebView {
      closePopup()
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

  private func finish(_ outcome: Outcome) {
    guard let callback = completion else { return }
    completion = nil

    closePopup()
    webView?.configuration.userContentController.removeScriptMessageHandler(forName: "musicKitWebAuth")
    webView = nil

    #if os(iOS)
    navController?.dismiss(animated: true)
    navController = nil
    #else
    window?.delegate = nil
    window?.close()
    window = nil
    #endif

    callback(outcome)
  }

  private func buildAuthHtml() -> String {
    let devJson = jsonEscape(developerToken)
    let nameJson = jsonEscape(appName)
    let buildJson = jsonEscape(appBuild)
    return """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1.0" />
      <title>Apple Music Sign-In</title>
      <style>
        body {
          margin: 0;
          height: 100vh;
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          gap: 16px;
          background: #1c1c1e;
          color: #f5f5f7;
          font-family: -apple-system, BlinkMacSystemFont, sans-serif;
          text-align: center;
          padding: 24px;
          box-sizing: border-box;
        }
        button {
          background: #fa243c;
          color: #fff;
          border: none;
          border-radius: 10px;
          padding: 12px 24px;
          font-size: 16px;
          font-weight: 600;
          cursor: pointer;
        }
        button:disabled { opacity: 0.5; cursor: default; }
        p { opacity: 0.78; font-size: 14px; max-width: 360px; }
      </style>
      <script src="https://js-cdn.music.apple.com/musickit/v3/musickit.js" async></script>
    </head>
    <body>
      <h2>Apple Music Web Sign-In</h2>
      <p id="status">Loading Apple MusicKit JS…</p>
      <button id="btn" disabled>Continue to Apple Music</button>
      <script>
        (function () {
          const btn = document.getElementById('btn');
          const status = document.getElementById('status');
          let music = null;

          function post(payload) {
            window.webkit.messageHandlers.musicKitWebAuth.postMessage(payload);
          }

          async function startAuth() {
            if (!music) return;
            btn.disabled = true;
            status.textContent = 'Opening Apple Music sign-in…';
            try {
              const token = await music.authorize();
              post({ token: token || music.musicUserToken || '' });
            } catch (err) {
              btn.disabled = false;
              status.textContent = 'Sign-in cancelled or failed. Click to retry.';
              post({ error: (err && err.message) ? err.message : String(err) });
            }
          }

          async function init() {
            try {
              music = await window.MusicKit.configure({
                developerToken: \(devJson),
                app: { name: \(nameJson), build: \(buildJson) }
              });
              if (music.isAuthorized && music.musicUserToken) {
                post({ token: music.musicUserToken });
                return;
              }
              btn.disabled = false;
              status.textContent = 'Click below to sign in with your Apple Account.';
              btn.addEventListener('click', startAuth);
              startAuth();
            } catch (err) {
              status.textContent = 'Failed to initialize MusicKit JS: ' + err;
              post({ error: String(err) });
            }
          }

          if (window.MusicKit) {
            init();
          } else {
            document.addEventListener('musickitloaded', init);
          }
        })();
      </script>
    </body>
    </html>
    """
  }

  private func jsonEscape(_ value: String) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
          let str = String(data: data, encoding: .utf8),
          str.count >= 2 else {
      return "\"\""
    }
    return String(str.dropFirst().dropLast())
  }
}

#if os(macOS)
extension MusicKitWebAuthSession: NSWindowDelegate {
  func windowWillClose(_ notification: Notification) {
    finish(.success(nil))
  }
}
#endif
