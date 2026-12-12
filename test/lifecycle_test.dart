import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/lifecycle.dart';

void main() {
  testWidgets('a resume straight from hidden still counts', (tester) async {
    var resumes = 0;
    final listener = AppResumeListener(() => resumes++);
    addTearDown(listener.dispose);

    // The desktop shell re-dispatches `inactive` inside the `hidden`
    // notification, leaving a listener created after it on `hidden` when the
    // engine's next message is `resumed`.
    listener
      ..didChangeAppLifecycleState(AppLifecycleState.hidden)
      ..didChangeAppLifecycleState(AppLifecycleState.resumed);

    expect(resumes, 1);
  });

  testWidgets('hidden, inactive and paused are not resumes', (tester) async {
    var resumes = 0;
    final listener = AppResumeListener(() => resumes++);
    addTearDown(listener.dispose);

    listener
      ..didChangeAppLifecycleState(AppLifecycleState.inactive)
      ..didChangeAppLifecycleState(AppLifecycleState.hidden)
      ..didChangeAppLifecycleState(AppLifecycleState.paused);

    expect(resumes, 0);
  });

  testWidgets('a repeated resumed state only resumes once', (tester) async {
    var resumes = 0;
    final listener = AppResumeListener(() => resumes++);
    addTearDown(listener.dispose);

    listener
      ..didChangeAppLifecycleState(AppLifecycleState.inactive)
      ..didChangeAppLifecycleState(AppLifecycleState.resumed)
      ..didChangeAppLifecycleState(AppLifecycleState.resumed);

    expect(resumes, 1);
  });
}
