import 'package:groovy_box/core/app.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Font family presets for the floating desktop lyrics window.
enum DesktopLyricsFont {
  nunito,
  system,
  serif,
  monospace;

  String? get fontFamily => switch (this) {
    DesktopLyricsFont.nunito => 'Nunito',
    DesktopLyricsFont.system => null,
    DesktopLyricsFont.serif => 'Georgia',
    DesktopLyricsFont.monospace => 'Menlo',
  };

  List<String>? get fontFamilyFallback => switch (this) {
    DesktopLyricsFont.nunito => null,
    DesktopLyricsFont.system => null,
    DesktopLyricsFont.serif => const ['Times New Roman', 'serif'],
    DesktopLyricsFont.monospace => const ['Consolas', 'monospace'],
  };
}

/// Weight presets for the floating desktop lyrics text.
enum DesktopLyricsWeight {
  regular(FontWeight.w400),
  medium(FontWeight.w600),
  bold(FontWeight.w700);

  final FontWeight value;

  const DesktopLyricsWeight(this.value);
}

/// Horizontal text alignment inside the floating desktop lyrics window.
enum DesktopLyricsAlign {
  left(TextAlign.left, CrossAxisAlignment.start),
  center(TextAlign.center, CrossAxisAlignment.center),
  right(TextAlign.right, CrossAxisAlignment.end);

  final TextAlign textAlign;
  final CrossAxisAlignment crossAxisAlignment;

  const DesktopLyricsAlign(this.textAlign, this.crossAxisAlignment);
}

/// Drop shadow intensity behind the floating desktop lyrics text.
enum DesktopLyricsShadow {
  none,
  soft,
  strong;

  List<Shadow> get primaryShadows => switch (this) {
    DesktopLyricsShadow.none => const [],
    DesktopLyricsShadow.soft => const [
      Shadow(color: Color(0xCC000000), blurRadius: 4, offset: Offset(0, 1)),
      Shadow(color: Color(0x80000000), blurRadius: 10, offset: Offset(0, 2)),
    ],
    DesktopLyricsShadow.strong => const [
      Shadow(color: Color(0xF2000000), blurRadius: 3, offset: Offset(0, 1)),
      Shadow(color: Color(0xD9000000), blurRadius: 10, offset: Offset(0, 2)),
      Shadow(color: Color(0xB3000000), blurRadius: 20, offset: Offset(0, 3)),
    ],
  };

  List<Shadow> get secondaryShadows => switch (this) {
    DesktopLyricsShadow.none => const [],
    DesktopLyricsShadow.soft => const [
      Shadow(color: Color(0xBF000000), blurRadius: 3, offset: Offset(0, 1)),
      Shadow(color: Color(0x73000000), blurRadius: 8, offset: Offset(0, 1.5)),
    ],
    DesktopLyricsShadow.strong => const [
      Shadow(color: Color(0xE6000000), blurRadius: 3, offset: Offset(0, 1)),
      Shadow(color: Color(0xCC000000), blurRadius: 12, offset: Offset(0, 2)),
    ],
  };

  /// [secondaryShadows] as decoration shadows.
  ///
  /// Non-text marks such as the interlude dots are small like the secondary
  /// lyric line, so they share its shadow intensity and stay legible over
  /// arbitrary desktop content.
  List<BoxShadow> get secondaryBoxShadows => [
    for (final shadow in secondaryShadows)
      BoxShadow(
        color: shadow.color,
        blurRadius: shadow.blurRadius,
        offset: shadow.offset,
      ),
  ];
}

/// Curated text color presets for desktop lyrics.
///
/// `accent` follows the app's dynamic/theme primary color.
enum DesktopLyricsColor {
  white(Color(0xFFFFFFFF)),
  accent(null),
  cream(Color(0xFFFFF3D6)),
  sky(Color(0xFFA8DCFF)),
  mint(Color(0xFFA7F3D0)),
  rose(Color(0xFFFECDD3)),
  amber(Color(0xFFFDE68A));

  final Color? fixedColor;

  const DesktopLyricsColor(this.fixedColor);

  Color resolve(ColorScheme scheme) => fixedColor ?? scheme.primary;
}

/// Visual preferences for the floating desktop lyrics window.
class DesktopLyricsStyle {
  static const double minFontSize = 14;
  static const double maxFontSize = 40;
  static const double defaultFontSize = 22;

  final double fontSize;
  final DesktopLyricsFont font;
  final DesktopLyricsWeight weight;
  final DesktopLyricsAlign align;
  final DesktopLyricsColor color;
  final DesktopLyricsShadow shadow;

  const DesktopLyricsStyle({
    this.fontSize = defaultFontSize,
    this.font = DesktopLyricsFont.nunito,
    this.weight = DesktopLyricsWeight.bold,
    this.align = DesktopLyricsAlign.center,
    this.color = DesktopLyricsColor.white,
    this.shadow = DesktopLyricsShadow.soft,
  });

  DesktopLyricsStyle copyWith({
    double? fontSize,
    DesktopLyricsFont? font,
    DesktopLyricsWeight? weight,
    DesktopLyricsAlign? align,
    DesktopLyricsColor? color,
    DesktopLyricsShadow? shadow,
  }) => DesktopLyricsStyle(
    fontSize: (fontSize ?? this.fontSize).clamp(minFontSize, maxFontSize),
    font: font ?? this.font,
    weight: weight ?? this.weight,
    align: align ?? this.align,
    color: color ?? this.color,
    shadow: shadow ?? this.shadow,
  );

  TextStyle primaryTextStyle(ColorScheme scheme) => TextStyle(
    color: color.resolve(scheme),
    fontSize: fontSize,
    fontFamily: font.fontFamily,
    fontFamilyFallback: font.fontFamilyFallback,
    fontWeight: weight.value,
    height: 1.22,
    letterSpacing: -0.2,
    shadows: shadow.primaryShadows,
  );

  TextStyle secondaryTextStyle(ColorScheme scheme) => TextStyle(
    color: color.resolve(scheme).withValues(alpha: 0.88),
    fontSize: (fontSize * 0.62).clamp(11.0, 22.0),
    fontFamily: font.fontFamily,
    fontFamilyFallback: font.fontFamilyFallback,
    fontWeight: FontWeight.w500,
    height: 1.2,
    shadows: shadow.secondaryShadows,
  );

  @override
  bool operator ==(Object other) =>
      other is DesktopLyricsStyle &&
      other.fontSize == fontSize &&
      other.font == font &&
      other.weight == weight &&
      other.align == align &&
      other.color == color &&
      other.shadow == shadow;

  @override
  int get hashCode => Object.hash(fontSize, font, weight, align, color, shadow);
}

const _kFontSizeKey = 'desktop_lyrics_font_size';
const _kFontKey = 'desktop_lyrics_font';
const _kWeightKey = 'desktop_lyrics_weight';
const _kAlignKey = 'desktop_lyrics_align';
const _kColorKey = 'desktop_lyrics_color';
const _kShadowKey = 'desktop_lyrics_shadow';

class DesktopLyricsStyleNotifier extends Notifier<DesktopLyricsStyle> {
  @override
  DesktopLyricsStyle build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final savedSize = prefs.getDouble(_kFontSizeKey);
    final savedFont = prefs.getString(_kFontKey);
    final savedWeight = prefs.getString(_kWeightKey);
    final savedAlign = prefs.getString(_kAlignKey);
    final savedColor = prefs.getString(_kColorKey);
    final savedShadow = prefs.getString(_kShadowKey);

    return DesktopLyricsStyle(
      fontSize:
          (savedSize ?? DesktopLyricsStyle.defaultFontSize).clamp(
            DesktopLyricsStyle.minFontSize,
            DesktopLyricsStyle.maxFontSize,
          ),
      font: DesktopLyricsFont.values.firstWhere(
        (v) => v.name == savedFont,
        orElse: () => DesktopLyricsFont.nunito,
      ),
      weight: DesktopLyricsWeight.values.firstWhere(
        (v) => v.name == savedWeight,
        orElse: () => DesktopLyricsWeight.bold,
      ),
      align: DesktopLyricsAlign.values.firstWhere(
        (v) => v.name == savedAlign,
        orElse: () => DesktopLyricsAlign.center,
      ),
      color: DesktopLyricsColor.values.firstWhere(
        (v) => v.name == savedColor,
        orElse: () => DesktopLyricsColor.white,
      ),
      shadow: DesktopLyricsShadow.values.firstWhere(
        (v) => v.name == savedShadow,
        orElse: () => DesktopLyricsShadow.soft,
      ),
    );
  }

  Future<void> update(DesktopLyricsStyle next) async {
    state = next;
    final prefs = ref.read(sharedPreferencesProvider);
    await Future.wait([
      prefs.setDouble(_kFontSizeKey, next.fontSize),
      prefs.setString(_kFontKey, next.font.name),
      prefs.setString(_kWeightKey, next.weight.name),
      prefs.setString(_kAlignKey, next.align.name),
      prefs.setString(_kColorKey, next.color.name),
      prefs.setString(_kShadowKey, next.shadow.name),
    ]);
  }

  Future<void> reset() => update(const DesktopLyricsStyle());
}

final desktopLyricsStyleProvider =
    NotifierProvider<DesktopLyricsStyleNotifier, DesktopLyricsStyle>(
      DesktopLyricsStyleNotifier.new,
    );
