// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'connectivity.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The platform's connectivity watcher.
///
/// Null by default so tests and the mini player's second engine never touch a
/// platform channel they did not ask for. `main` overrides this with the real
/// singleton before the first frame.

@ProviderFor(connectivity)
final connectivityProvider = ConnectivityProvider._();

/// The platform's connectivity watcher.
///
/// Null by default so tests and the mini player's second engine never touch a
/// platform channel they did not ask for. `main` overrides this with the real
/// singleton before the first frame.

final class ConnectivityProvider
    extends $FunctionalProvider<Connectivity?, Connectivity?, Connectivity?>
    with $Provider<Connectivity?> {
  /// The platform's connectivity watcher.
  ///
  /// Null by default so tests and the mini player's second engine never touch a
  /// platform channel they did not ask for. `main` overrides this with the real
  /// singleton before the first frame.
  ConnectivityProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'connectivityProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$connectivityHash();

  @$internal
  @override
  $ProviderElement<Connectivity?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Connectivity? create(Ref ref) {
    return connectivity(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Connectivity? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Connectivity?>(value),
    );
  }
}

String _$connectivityHash() => r'ae9d1c33db22d6bf243b8446210cac22c374e920';

/// Whether the device has a network path, as a plain synchronous answer.
///
/// [initial] is the state the first frame draws with. `main` reads the platform
/// once before building the container, so a launch with no network starts in
/// offline mode rather than flashing the online dashboard for one frame.

@ProviderFor(NetworkStatus)
final networkStatusProvider = NetworkStatusProvider._();

/// Whether the device has a network path, as a plain synchronous answer.
///
/// [initial] is the state the first frame draws with. `main` reads the platform
/// once before building the container, so a launch with no network starts in
/// offline mode rather than flashing the online dashboard for one frame.
final class NetworkStatusProvider
    extends $NotifierProvider<NetworkStatus, bool> {
  /// Whether the device has a network path, as a plain synchronous answer.
  ///
  /// [initial] is the state the first frame draws with. `main` reads the platform
  /// once before building the container, so a launch with no network starts in
  /// offline mode rather than flashing the online dashboard for one frame.
  NetworkStatusProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'networkStatusProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$networkStatusHash();

  @$internal
  @override
  NetworkStatus create() => NetworkStatus();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$networkStatusHash() => r'cca2c2d30775817810695865f11a5e08c9768210';

/// Whether the device has a network path, as a plain synchronous answer.
///
/// [initial] is the state the first frame draws with. `main` reads the platform
/// once before building the container, so a launch with no network starts in
/// offline mode rather than flashing the online dashboard for one frame.

abstract class _$NetworkStatus extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
