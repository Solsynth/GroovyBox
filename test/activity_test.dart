import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/activity.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('overlapping tasks keep the window busy until the last one ends', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final activity = container.read(globalActivityProvider.notifier);

    final first = activity.begin('first');
    final second = activity.begin('second');

    expect(container.read(globalActivityProvider).count, 2);
    expect(container.read(globalActivityProvider).label, 'second');

    activity.end(second);
    expect(container.read(globalActivityProvider).busy, isTrue);
    expect(container.read(globalActivityProvider).label, 'first');

    activity.end(first);
    expect(container.read(globalActivityProvider).busy, isFalse);
    expect(container.read(globalActivityProvider).label, isNull);
  });

  test('a failed task still releases its token', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final activity = container.read(globalActivityProvider.notifier);

    await expectLater(
      activity.track('work', () async => throw StateError('failed')),
      throwsStateError,
    );

    expect(container.read(globalActivityProvider).busy, isFalse);
  });
}
