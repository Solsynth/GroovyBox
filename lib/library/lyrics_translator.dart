/// Translating lyric lines through Pulsar's `/lyrics/translate` endpoint.
///
/// Every translation goes through the signed-in account's Solar Network
/// server. Pulsar owns the prompt, the batching and the AI call, which it makes
/// over Persona's gRPC contract; the app only sends lines and a target
/// language. There is no second engine to fall back to: when Pulsar or the
/// account's model refuses, the stored words stay readable without a
/// translation rather than being sent to Google.
library;

import 'package:dio/dio.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../core/identity.dart';
import '../solarpass/models.dart';
import '../solarpass/providers.dart';

/// What the enricher needs from a translator, so the enrichment pass can be
/// tested and used without a live account.
abstract class LineTranslator {
  /// Translates [lines] into [targetLanguage] (`'en'`, `'zh-CN'`).
  ///
  /// The result is index-aligned with [lines]: a line the service skipped is
  /// null. Throws when the service refuses or cannot be reached, so the caller
  /// can keep the layer it already had.
  Future<List<String?>> translate(List<String> lines, String targetLanguage);
}

/// [LineTranslator] over Pulsar's line-translation API.
///
/// The request carries no model and no chat messages: those are server
/// concerns, and keeping them there means the app never needs to know which AI
/// provider or gateway answered.
class PulsarLineTranslator implements LineTranslator {
  PulsarLineTranslator({required this.baseUrl, required this.session, Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              // A whole page in one server-side pass: slower than a chat
              // turn, so the receive timeout is the generous half.
              receiveTimeout: const Duration(seconds: 90),
            ),
          );

  /// The Solar Network server the account is signed in to.
  final String baseUrl;
  final OAuthSession session;

  final Dio _dio;

  String get _issuer => baseUrl.replaceAll(RegExp(r'/+$'), '');

  @override
  Future<List<String?>> translate(
    List<String> lines,
    String targetLanguage,
  ) async {
    if (lines.isEmpty) return const [];
    final response = await _dio.post<Map<String, dynamic>>(
      '$_issuer/pulsar/lyrics/translate',
      data: {'language': targetLanguage, 'lines': lines},
      options: Options(
        contentType: Headers.jsonContentType,
        responseType: ResponseType.json,
        headers: {
          'Accept': 'application/json',
          'User-Agent': appUserAgent,
          'Authorization': '${session.tokenType} ${session.accessToken}',
        },
      ),
    );

    final raw = response.data?['lines'];
    if (raw is! List || raw.length != lines.length) {
      throw const LyricsTranslationException('malformed reply');
    }
    var produced = 0;
    final results = <String?>[];
    for (final entry in raw) {
      final text = entry?.toString().trim();
      if (text == null || text.isEmpty) {
        results.add(null);
        continue;
      }
      results.add(text);
      produced++;
    }
    if (produced == 0) {
      throw const LyricsTranslationException('empty reply');
    }
    return results;
  }
}

/// Thrown when the service answered but with nothing a translation could be
/// read from. Distinct from a transport failure only so the caller's log says
/// which half went wrong.
class LyricsTranslationException implements Exception {
  const LyricsTranslationException(this.message);
  final String message;

  @override
  String toString() => 'LyricsTranslationException: $message';
}

/// The translator for the signed-in account, or null when signed out — there
/// is no unauthenticated engine any more, so a missing session simply means no
/// translation.
///
/// Resolved per lookup rather than once: signing in mid-session must give the
/// next translation an account, and the session's token is refreshed
/// underneath a long-lived resolver.
final lyricsLineTranslatorProvider = FutureProvider<LineTranslator?>((
  ref,
) async {
  final session = await ref.watch(solarpassSessionProvider.future);
  if (session == null) return null;
  final config = ref.watch(solarpassConfigProvider);
  return PulsarLineTranslator(baseUrl: config.serverUrl, session: session);
});
