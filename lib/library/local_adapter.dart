import 'package:flutter/foundation.dart';

import 'http_cache.dart';
import 'models.dart';
import 'source.dart';

/// The Local Files "provider".
///
/// There is nothing to sign in to and no server to reach, but a local library
/// is created and managed like any other: the setup picker offers this kind,
/// and the library's own page uses it to draw the row. The source itself is
/// built by `localLibrariesProvider`, which has the database this adapter does
/// not; [sourceFor] therefore never runs for a local config.
class LocalAdapter implements LibraryAdapter {
  const LocalAdapter();

  @override
  LibraryKind get kind => LibraryKind.local;

  /// Web has no filesystem to copy music into.
  @override
  bool get isAvailable => !kIsWeb;

  /// A local library has no credentials; the setup form asks for a folder
  /// instead.
  @override
  bool get needsCredentials => false;

  @override
  Future<SourceConfig> connect({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    throw const LibraryException(
      'Local libraries are created from a folder, not a server address.',
    );
  }

  @override
  LibrarySource sourceFor(SourceConfig config, {ResponseCache? cache}) {
    throw UnsupportedError(
      'Local libraries are built by localLibrariesProvider with a database.',
    );
  }
}
