// Makes the Gradle side of cargokit work with the toolchain this project
// builds with. cargokit ships inside two transitive packages
// (`irondash_engine_context` and `super_native_extensions`) and copies its
// Gradle plugin into the pub cache, so it can only be fixed by patching that
// copy:
//
//  * `Project.exec()` was removed in Gradle 9 (the wrapper runs 9.3.1). The
//    task already injects `ExecOperations`; this swaps the removed call for
//    the injected one.
//  * `compileSdkVersion.substring(8)` assumes a bare `android-<n>` string.
//    AGP 9 reports `android-37.0`, whose substring is not an integer, so pull
//    the leading digits out instead.
//
// Both edits are idempotent. Run after `flutter pub get`; CI does it before
// `flutter build apk`, and an Android build on a fresh machine needs it too.
//
// Delete this script once cargokit in a stable irondash/super_native_extensions
// release carries these fixes.
import 'dart:io';

const _packages = <String>[
  'irondash_engine_context',
  'super_native_extensions',
];

void main() {
  final cache = _pubCacheDir();
  final hosted = Directory('$cache/hosted/pub.dev');
  if (!hosted.existsSync()) {
    stderr.writeln(
      'No pub cache at ${hosted.path}; run flutter pub get first.',
    );
    exitCode = 1;
    return;
  }

  final copies = hosted
      .listSync()
      .whereType<Directory>()
      .where(
        (dir) => _packages.any((name) => _dirName(dir).startsWith('$name-')),
      )
      .map((dir) => File('${dir.path}/cargokit/gradle/plugin.gradle'))
      .where((file) => file.existsSync())
      .toList();

  if (copies.isEmpty) {
    stdout.writeln('No cargokit Gradle plugins found; nothing to patch.');
    return;
  }

  for (final file in copies) {
    final patched = _patch(file.readAsStringSync());
    if (patched == null) {
      stdout.writeln('Already patched: ${file.path}');
      continue;
    }
    file.writeAsStringSync(patched);
    stdout.writeln('Patched: ${file.path}');
  }
}

String _dirName(Directory dir) =>
    dir.path.split(RegExp(r'[\\/]')).lastWhere((segment) => segment.isNotEmpty);

String? _patch(String source) {
  var result = source;

  if (!result.contains('org.gradle.process.ExecOperations')) {
    result = result.replaceFirst(
      'import org.apache.tools.ant.taskdefs.condition.Os\n',
      'import org.apache.tools.ant.taskdefs.condition.Os\n'
          'import org.gradle.process.ExecOperations\n'
          'import javax.inject.Inject\n',
    );
  }

  if (!result.contains('abstract ExecOperations getExecOperations()')) {
    result = result.replaceFirst(
      'abstract class CargoKitBuildTask extends DefaultTask {\n',
      'abstract class CargoKitBuildTask extends DefaultTask {\n'
          '\n'
          '    @Inject\n'
          '    abstract ExecOperations getExecOperations()\n',
    );
  }

  result = result.replaceAll(
    RegExp(r'project\.exec\s*\{'),
    'execOperations.exec {',
  );
  result = result.replaceAll(
    'compileSdkVersion = '
        'plugin.project.android.compileSdkVersion.substring(8) as int',
    'compileSdkVersion = '
        '(plugin.project.android.compileSdkVersion =~ /[0-9]+/)[0] as int',
  );

  if (RegExp(r'project\.exec\s*\{').hasMatch(result)) {
    throw StateError('cargokit patch did not apply cleanly');
  }

  return result == source ? null : result;
}

String _pubCacheDir() {
  final fromEnv = Platform.environment['PUB_CACHE'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;

  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  if (home == null) {
    throw StateError('Cannot locate the pub cache; set PUB_CACHE.');
  }
  if (Platform.isWindows) {
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null) return '$localAppData\\Pub\\Cache';
  }
  return '$home/.pub-cache';
}
