// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'local_import.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// One service per Local Files library, so concurrent imports into the same
/// library share one folder. Null when that library no longer exists.

@ProviderFor(localImportService)
final localImportServiceProvider = LocalImportServiceFamily._();

/// One service per Local Files library, so concurrent imports into the same
/// library share one folder. Null when that library no longer exists.

final class LocalImportServiceProvider
    extends
        $FunctionalProvider<
          AsyncValue<LocalImportService?>,
          LocalImportService?,
          FutureOr<LocalImportService?>
        >
    with
        $FutureModifier<LocalImportService?>,
        $FutureProvider<LocalImportService?> {
  /// One service per Local Files library, so concurrent imports into the same
  /// library share one folder. Null when that library no longer exists.
  LocalImportServiceProvider._({
    required LocalImportServiceFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'localImportServiceProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$localImportServiceHash();

  @override
  String toString() {
    return r'localImportServiceProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<LocalImportService?> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<LocalImportService?> create(Ref ref) {
    final argument = this.argument as String;
    return localImportService(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is LocalImportServiceProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$localImportServiceHash() =>
    r'409bf1ae03fab439603ef63a42109315649d4395';

/// One service per Local Files library, so concurrent imports into the same
/// library share one folder. Null when that library no longer exists.

final class LocalImportServiceFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<LocalImportService?>, String> {
  LocalImportServiceFamily._()
    : super(
        retry: null,
        name: r'localImportServiceProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// One service per Local Files library, so concurrent imports into the same
  /// library share one folder. Null when that library no longer exists.

  LocalImportServiceProvider call(String sourceId) =>
      LocalImportServiceProvider._(argument: sourceId, from: this);

  @override
  String toString() => r'localImportServiceProvider';
}
