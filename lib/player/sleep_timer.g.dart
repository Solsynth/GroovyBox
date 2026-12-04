// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sleep_timer.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Arms, retires and counts down the sleep timer.
///
/// The countdown ticks once a second so a menu item can print what is left;
/// the fade and the final pause go through the transport, whose own state
/// decides what a fade can actually reach.

@ProviderFor(SleepTimer)
final sleepTimerProvider = SleepTimerProvider._();

/// Arms, retires and counts down the sleep timer.
///
/// The countdown ticks once a second so a menu item can print what is left;
/// the fade and the final pause go through the transport, whose own state
/// decides what a fade can actually reach.
final class SleepTimerProvider
    extends $NotifierProvider<SleepTimer, SleepTimerState?> {
  /// Arms, retires and counts down the sleep timer.
  ///
  /// The countdown ticks once a second so a menu item can print what is left;
  /// the fade and the final pause go through the transport, whose own state
  /// decides what a fade can actually reach.
  SleepTimerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sleepTimerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sleepTimerHash();

  @$internal
  @override
  SleepTimer create() => SleepTimer();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SleepTimerState? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SleepTimerState?>(value),
    );
  }
}

String _$sleepTimerHash() => r'58a9e269d30146fe042cbc3d11289c2cc85eab41';

/// Arms, retires and counts down the sleep timer.
///
/// The countdown ticks once a second so a menu item can print what is left;
/// the fade and the final pause go through the transport, whose own state
/// decides what a fade can actually reach.

abstract class _$SleepTimer extends $Notifier<SleepTimerState?> {
  SleepTimerState? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SleepTimerState?, SleepTimerState?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SleepTimerState?, SleepTimerState?>,
              SleepTimerState?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
