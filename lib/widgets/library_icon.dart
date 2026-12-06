import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// A library provider's mark, from an asset or from a plugin's own SVG.
///
/// One widget rather than an `Icon` at each call site: the setup picker, the
/// settings rows and the source filter all name the same providers, and a
/// built-in's shipped asset and a plugin's inline SVG have to look alike in
/// each of them. [fallback] is what a provider with no mark of its own draws,
/// and what an unreadable SVG falls back to instead of throwing inside a row.
class LibraryIcon extends StatelessWidget {
  const LibraryIcon({
    super.key,
    this.asset,
    this.svg,
    required this.fallback,
    this.size = 24,
    this.color,
  });

  /// A bundled SVG, for the kinds the app ships.
  final String? asset;

  /// A plugin's SVG text, already read by the plugin host from its install
  /// folder or inline manifest.
  final String? svg;

  /// The Material symbol a provider without a mark uses.
  final IconData fallback;

  final double size;

  /// The tint for [fallback] and for any `currentColor` in [svg]. Null takes
  /// the surrounding icon colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectiveColor = color ?? theme.colorScheme.onSurfaceVariant;
    Widget fallbackIcon() => Icon(fallback, size: size, color: effectiveColor);

    Widget picture(Widget Function() build) {
      try {
        return build();
      } catch (_) {
        // Building an SVG that cannot even be parsed should lose the icon,
        // not the row: the caller is often a settings ListTile.
        return fallbackIcon();
      }
    }

    if (svg case final source?) {
      return picture(
        () => SvgPicture.string(
          source,
          width: size,
          height: size,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          theme: SvgTheme(currentColor: effectiveColor),
          placeholderBuilder: (_) => SizedBox.square(dimension: size),
          errorBuilder: (_, _, _) => fallbackIcon(),
        ),
      );
    }
    if (asset case final path?) {
      return picture(
        () => SvgPicture.asset(
          path,
          width: size,
          height: size,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          theme: SvgTheme(currentColor: effectiveColor),
          placeholderBuilder: (_) => SizedBox.square(dimension: size),
          errorBuilder: (_, _, _) => fallbackIcon(),
        ),
      );
    }
    return fallbackIcon();
  }
}
