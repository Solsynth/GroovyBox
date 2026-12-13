#!/usr/bin/env dart

// Runs or builds GroovyBox with Mock Mode artwork available.
//
// Mock Mode's covers and avatars live in `assets/mock/`, which is deliberately
// absent from `pubspec.yaml`: a normal release must not ship demo artwork.
// This script adds those paths for one `flutter` invocation, then restores
// `pubspec.yaml` when the process exits (including Ctrl-C).
//
// Usage:
//   dart run tool/mock.dart run -d macos
//   dart run tool/mock.dart build macos --release
//
// Everything after the script name is passed straight to `flutter`.

import 'dart:async';
import 'dart:io';

const _mockDefine = '--dart-define=MOCK_MODE=true';
const _backupName = '.pubspec.mock.bak';
const _beginMarker =
    '    # BEGIN MOCK ASSETS (temporary, added by tool/mock.dart)';
const _endMarker = '    # END MOCK ASSETS';
const _anchor = '    - assets/images/providers/';
const _block =
    '''
$_beginMarker
    - assets/mock/covers/
    - assets/mock/avatars/
$_endMarker''';

Future<void> main(List<String> args) async {
  if (args.length == 1 && (args.first == '--help' || args.first == '-h')) {
    stdout.writeln(
      'Usage: dart run tool/mock.dart <flutter command> [flutter args]\n'
      'Example: dart run tool/mock.dart run -d macos\n'
      '         dart run tool/mock.dart build macos --release',
    );
    return;
  }

  final root = _projectRoot();
  final pubspec = File(_join(root.path, 'pubspec.yaml'));
  final backup = File(_join(root.path, _backupName));
  if (!pubspec.existsSync()) {
    stderr.writeln('mock: cannot find pubspec.yaml under ${root.path}');
    exitCode = 66;
    return;
  }

  // A previous run that was killed before its `finally` block leaves the
  // backup behind. Recover it before reading the (possibly patched) pubspec.
  if (backup.existsSync()) {
    backup.copySync(pubspec.path);
    backup.deleteSync();
  }

  final original = pubspec.readAsStringSync();
  final patched = _withMockAssets(original);
  if (patched == null) {
    stderr.writeln(
      'mock: could not find "$_anchor" in pubspec.yaml; '
      'update tool/mock.dart to match the asset section.',
    );
    exitCode = 65;
    return;
  }

  final flutterArgs = <String>[...args];
  if (flutterArgs.isEmpty) flutterArgs.add('run');
  if (!flutterArgs.any((arg) => arg.startsWith('--dart-define=MOCK_MODE='))) {
    flutterArgs.add(_mockDefine);
  }

  pubspec.writeAsStringSync(patched);
  backup.writeAsStringSync(original);

  var restored = false;
  void restore() {
    if (restored) return;
    restored = true;
    if (backup.existsSync()) {
      backup.copySync(pubspec.path);
      backup.deleteSync();
    } else {
      pubspec.writeAsStringSync(original);
    }
  }

  final subscriptions = <StreamSubscription<ProcessSignal>>[];
  if (!Platform.isWindows) {
    subscriptions.add(
      ProcessSignal.sigint.watch().listen((_) {
        restore();
        exit(130);
      }),
    );
    subscriptions.add(
      ProcessSignal.sigterm.watch().listen((_) {
        restore();
        exit(143);
      }),
    );
  }

  try {
    final process = await Process.start(
      Platform.isWindows ? 'flutter.bat' : 'flutter',
      flutterArgs,
      workingDirectory: root.path,
      mode: ProcessStartMode.inheritStdio,
      runInShell: Platform.isWindows,
    );
    exitCode = await process.exitCode;
  } on ProcessException catch (error) {
    stderr.writeln('mock: could not start flutter: ${error.message}');
    exitCode = 69;
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    restore();
  }
}

Directory _projectRoot() {
  final script = File.fromUri(Platform.script).absolute;
  final fromScript = script.parent.parent;
  if (File(_join(fromScript.path, 'pubspec.yaml')).existsSync()) {
    return fromScript;
  }
  return Directory.current;
}

/// Returns [pubspec] with the mock asset block inserted after the provider
/// marks, or null when the expected anchor is absent.
String? _withMockAssets(String pubspec) {
  if (pubspec.contains(_beginMarker)) return pubspec;
  final lines = pubspec.split('\n');
  final index = lines.indexWhere((line) => line.trimRight() == _anchor);
  if (index < 0) return null;
  lines.insert(index + 1, _block);
  return lines.join('\n');
}

String _join(String parent, String child) =>
    '$parent${Platform.pathSeparator}$child';
