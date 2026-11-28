import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Opens a native WebView window to sign in to a web service and returns
/// the resulting `Cookie` header string (including `HttpOnly` cookies).
class WebCookieAuth {
  static const MethodChannel _channel = MethodChannel(
    'dev.solsynth.groovybox/web_cookie_auth',
  );

  /// Whether native WebView cookie sign-in is supported on this platform.
  static bool get isSupported {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.iOS ||
      TargetPlatform.android ||
      TargetPlatform.windows ||
      TargetPlatform.linux => true,
      _ => false,
    };
  }

  /// Presents a WebView at [url] and waits until a page on [targetHost]
  /// finishes loading with at least one cookie from [requiredCookieNames].
  ///
  /// [userAgent] overrides the browser User-Agent. When omitted, the native
  /// side uses a Safari UA, because embedded WebViews otherwise report a
  /// browser token that some sites (YouTube Music, Google sign-in) reject.
  ///
  /// Returns the formatted `Cookie` header string (`name=value; ...`), or
  /// `null` if the user closed/cancelled the window or the platform is
  /// unsupported.
  static Future<String?> signInAndGetCookies({
    required String url,
    required String targetHost,
    required List<String> requiredCookieNames,
    String title = 'Sign In',
    String? userAgent,
  }) async {
    if (!isSupported) return null;
    try {
      final result = await _channel.invokeMethod<String>(
        'signInAndGetCookies',
        <String, dynamic>{
          'url': url,
          'targetHost': targetHost,
          'requiredCookieNames': requiredCookieNames,
          'title': title,
          'userAgent': userAgent,
        },
      );
      if (result == null || result.trim().isEmpty) return null;
      return result.trim();
    } on MissingPluginException {
      return null;
    }
  }
}
