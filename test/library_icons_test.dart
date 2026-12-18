import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/widgets/library_icon.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every built-in provider ships an SVG mark', () async {
    for (final kind in LibraryKind.values) {
      if (kind == LibraryKind.plugin) {
        // A plugin's mark belongs to the installed plugin, not to the kind.
        expect(kind.iconAsset, isNull);
        continue;
      }
      final asset = kind.iconAsset;
      expect(asset, isNotNull, reason: '${kind.name} has no provider mark');
      // Loading through the real bundle also checks the pubspec declares the
      // folder: an unlisted asset fails here, not in a settings row.
      final svg = await rootBundle.loadString(asset!);
      expect(svg.trim(), startsWith('<svg'), reason: asset);
      expect(svg, contains('</svg>'), reason: asset);
    }
  });

  testWidgets('the built-in marks draw without a parse error', (tester) async {
    for (final kind in LibraryKind.values) {
      final asset = kind.iconAsset;
      if (asset == null) continue;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: LibraryIcon(asset: asset, fallback: kind.pickerIcon),
          ),
        ),
      );
      // The SVG is decoded outside the fake clock; give that one real turn.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: asset);
    }
  });
}
