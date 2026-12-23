import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:material_ui/material_ui.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

import 'package:km1/km1.dart';
import 'package:km2/km2.dart' show Km2Colors, Km2Hue, Km2Tone, km2Family, km2Fallback;

export 'package:km1/km1.dart';

/// 色のトークン一式（ライト／ダーク）。KM2 の Km2Colors から作る（[FlPalette.fromKm2]）。
/// まだ KM1 の部品を使っている所にも同じ色が出るよう、Km1Colors の形にも詰め直して渡す。
class FlPalette {
  const FlPalette({
    required this.brightness,
    this.isGray = false,
    required this.km1,
    required this.km2,
    required this.wall,
    required this.side,
    required this.sidePane,
    required this.fg1,
    required this.fg2,
    required this.fg3,
    required this.fgDisabled,
    required this.bg1,
    required this.bg2,
    required this.bg3,
    required this.bg4,
    required this.bg5,
    required this.bg6,
    required this.stroke1,
    required this.stroke1Hover,
    required this.stroke2,
    required this.stroke3,
    required this.strokeAccessible,
    required this.brand,
    required this.brandHover,
    required this.brandPressed,
    required this.brandFg,
    required this.brandTint,
    required this.danger,
    required this.dangerLine,
    required this.warning,
    required this.success,
    required this.topBar,
    required this.subtleHover,
    required this.subtlePressed,
  });

  final Brightness brightness;
  final Color fg1, fg2, fg3, fgDisabled;
  final Color bg1, bg2, bg3, bg4, bg5, bg6;
  final Color stroke1, stroke1Hover, stroke2, stroke3, strokeAccessible;

  /// 塗り（ボタン・今日の丸など）に使うブランド色
  final Color brand, brandHover, brandPressed;

  /// 文字・アイコン・線に使うブランド色（ダークでは明るめ）
  final Color brandFg;

  /// 淡いブランド背景（選択中など）
  final Color brandTint;
  final Color danger, dangerLine, warning, success;
  /// グレーのテーマか（ライトとダークの間。明るさの扱いはライト）
  final bool isGray;

  /// 面の役割（どこに使うか）。
  /// wall: カレンダー本体の地（予定の帯が乗る壁）。side: 広い画面の左の列と全体の地。
  /// sidePane: To Do の枠。ライト・ダークは今までどおり bg1・bg3・bg2 と同じ色
  final Color wall, side, sidePane;
  final Color topBar;
  final Color subtleHover, subtlePressed;

  /// KM1 の意味づけトークン（Km1Colors）からパレットを作る。値の正は KM1 のパッケージ（package:km1）。
  /// アプリ独自の面（bg5・bg6・上部バーなど）だけここで足す。
  factory FlPalette.fromKm1(Km1Colors k, Brightness b,
      {bool gray = false, Color? wall, Color? side, Color? sidePane, required Color hair, required Km2Colors km2}) {
    return FlPalette(
      brightness: b,
      isGray: gray,
      km1: k,
      km2: km2,
      wall: wall ?? k.surface,
      side: side ?? k.surfaceMuted,
      sidePane: sidePane ?? k.surfaceSubtle,
      fg1: k.ink,
      fg2: k.inkSecondary,
      fg3: k.inkTertiary,
      fgDisabled: k.inkDisabled,
      bg1: k.surface,
      bg2: k.surfaceSubtle,
      bg3: k.surfaceMuted,
      bg4: k.surfaceSunken,
      bg5: k.surfaceSunken,
      bg6: k.surfaceSunken,
      stroke1: k.stroke,
      stroke1Hover: k.ink,
      stroke2: k.strokeSubtle,
      stroke3: hair,
      strokeAccessible: k.strokeStrong,
      brand: k.brand,
      brandHover: k.brandHover,
      brandPressed: k.brandPressed,
      brandFg: k.brandInk,
      brandTint: k.brandTint,
      danger: k.dangerInk,
      dangerLine: k.dangerInk,
      warning: k.warningInk,
      success: k.successInk,
      // 帯は、ライトでもダークでもアプリの色
      topBar: k.brand,
      subtleHover: k.surfaceHover,
      subtlePressed: k.surfacePressed,
    );
  }

  /// KM1 の色一式（まだ KM1 の部品を使っている所のため）
  final Km1Colors km1;

  /// KM2 の色一式（帯・メニュー・外枠）
  final Km2Colors km2;

  /// このアプリの色（KM2 では、アプリごとに 1 色を選ぶ）
  static const hue = Km2Hue.green;

  /// KM2 の色から作る。[wash] は面の明るさを下げるとき（やわらかめ・グレー）の、白に代わる色。
  /// 面はどれも色みのない灰色にして、色は帯・主な操作・予定だけに出す
  factory FlPalette.fromKm2(Km2Colors c, {Color? wash, Color? low, Color? sunk, Color? wall, Color? side, Color? sidePane, Color? ink3, Color? tint, Color? line, Color? edge, Color? brand, bool gray = false}) {
    final base = c.dark ? Km1Colors.dark : Km1Colors.light, white = wash ?? c.surface, sub = low ?? Color.alphaBlend(c.ink.withValues(alpha: .025), white), sunken = sunk ?? c.sunken;
    final field = brand ?? c.field, pick = tint ?? c.pale, stroke = line ?? c.line, strong = edge ?? c.edge;
    Color shade(double a) => Color.alphaBlend(c.ink.withValues(alpha: a), white);
    final hair = gray ? const Color(0xFFCDCFD2) : (c.dark ? c.hair : shade(.10));
    return FlPalette.fromKm1(
      base.copyWith(
        canvas: white, surface: white, surfaceSubtle: sub, surfaceMuted: white, surfaceSunken: sunken, surfaceHover: shade(.06), surfacePressed: shade(.12), fillNeutral: sunken,
        ink: c.ink, inkSecondary: c.dark ? const Color(0xFFDADADA) : const Color(0xFF333333), inkTertiary: ink3 ?? c.ink2, inkDisabled: c.dark ? const Color(0xFF7A7A7A) : const Color(0xFF9A9A9A),
        stroke: strong, strokeSubtle: stroke, strokeStrong: strong,
        // 絵の記号は、色の面を持たない 1 色の線にする
        iconInk: ink3 ?? c.ink2, iconTintStart: const Color(0x00000000), iconTintEnd: const Color(0x00000000),
        brand: field, brandHover: Color.lerp(field, Km2Colors.black, .14), brandPressed: Color.lerp(field, Km2Colors.black, .26), onBrand: Km2Colors.white, onBrandSubtle: Km2Colors.white,
        brandInk: brand ?? c.accent, brandTint: pick, brandStroke: strong, focusRing: c.ink, infoInk: brand ?? c.accent, infoTint: pick,
        // 期限が近い印。橙ではなく、KM2 の「からし」を深くした色
        warningInk: Km2Hue.mustard.at(c.dark ? .80 : (gray ? .36 : .45), .085), danger: c.danger, dangerInk: c.danger,
      ),
      c.dark ? Brightness.dark : Brightness.light,
      gray: gray, wall: wall, side: side, sidePane: sidePane, hair: hair,
      km2: c.onSurface(wall ?? white, sunken: sunken, edge: strong, line: stroke, hair: hair),
    );
  }

  static final light = FlPalette.fromKm2(Km2Colors.light(hue));

  /// ライトの「やわらかめ」: 白い面を薄い灰色に寄せて、まぶしさを抑える（目が疲れにくい）
  static final soft = FlPalette.fromKm2(Km2Colors.light(hue), wash: const Color(0xFFF6F6F5), sunk: const Color(0xFFE8E8E7), line: const Color(0xFFC4C4C3));

  /// グレー: 全体のトーンを下げるのではなく、場所で濃さを分けてコントラストを作る。
  /// - カレンダーの地（wall）は白のまぶしさを抑えた灰色、左の列（side）と To Do（sidePane）はさらに濃く、
  ///   カード・入力欄（bg1）はいちばん明るく残す
  static final gray = FlPalette.fromKm2(Km2Colors.light(hue),
      wash: const Color(0xFFF0F0EF), low: const Color(0xFFE9E9E8), sunk: const Color(0xFFD8D8D7), wall: const Color(0xFFE0E0DF), side: const Color(0xFFB6B7B6), sidePane: const Color(0xFFBFC0BF),
      ink3: const Color(0xFF3F3F3F), tint: const Color(0xFFBBD0C1), brand: hue.at(.37, .055), // 濃い地の上でも読めるよう、アプリの色も一段深くする
      line: const Color(0xFFADAEAD), edge: const Color(0xFF5E5F5E), gray: true);
  static final dark = FlPalette.fromKm2(Km2Colors.night(hue));
}

/// アプリ全体のテーマ設定（システムに合わせる／ライト／ダーク）
enum FlThemeMode { system, light, gray, dark }

extension FlThemeModeX on FlThemeMode {
  String get label => switch (this) {
        FlThemeMode.system => 'システムに合わせる',
        FlThemeMode.light => 'ライト',
        FlThemeMode.gray => 'グレー',
        FlThemeMode.dark => 'ダーク',
      };
}

/// Fluent 2 のデザイントークン。色は現在のパレット（ライト／ダーク）から返す。
class Fl {
  Fl._();

  static FlPalette _p = FlPalette.light;
  static FlPalette get palette => _p;
  static bool get isDark => _p.brightness == Brightness.dark;

  /// パレットを切り替える（呼び出し側で画面全体を再構築すること）
  static void use(Brightness b, {bool soft = false, bool gray = false}) =>
      _p = b == Brightness.dark
          ? FlPalette.dark
          : gray
              ? FlPalette.gray
              : (soft ? FlPalette.soft : FlPalette.light);

  static bool get isGray => _p.isGray;

  static Color get fg1 => _p.fg1;
  static Color get fg2 => _p.fg2;
  static Color get fg3 => _p.fg3;
  static Color get fgDisabled => _p.fgDisabled;
  static Color get bg1 => _p.bg1;
  static Color get wall => _p.wall;
  static Color get side => _p.side;
  static Color get sidePane => _p.sidePane;
  static Color get bg2 => _p.bg2;
  static Color get bg3 => _p.bg3;
  static Color get bg4 => _p.bg4;
  static Color get bg5 => _p.bg5;
  static Color get bg6 => _p.bg6;
  static Color get stroke1 => _p.stroke1;
  static Color get stroke1Hover => _p.stroke1Hover;
  static Color get stroke2 => _p.stroke2;
  static Color get stroke3 => _p.stroke3;
  static Color get strokeAccessible => _p.strokeAccessible;
  static Color get brand => _p.brand;
  static Color get brandHover => _p.brandHover;
  static Color get brandPressed => _p.brandPressed;
  static Color get brandFg => _p.brandFg;
  static Color get brandTint => _p.brandTint;
  static Color get danger => _p.danger;
  static Color get dangerLine => _p.dangerLine;
  static Color get warning => _p.warning;
  static Color get success => _p.success;
  static Color get topBar => _p.topBar;
  static Color get subtleHover => _p.subtleHover;
  static Color get subtlePressed => _p.subtlePressed;

  static Km1Colors get km1 => _p.km1;
  static Km2Colors get km2 => _p.km2;

  // ---- 操作領域（KM1-TOK-001-D）: 部品の高さは端末で切り替える ----
  /// タッチが主な端末か（iPhone・Android。Web でも端末の OS で決まる）
  static bool touchOverride = false;
  static bool get touch => touchOverride || Km1Theme.isTouch;

  /// 部品の高さ。Web は KM1 の決まりどおりタッチ 44px・マウス 32px、
  /// アプリでは Android 48dp・iOS 44pt・PC 32px
  static double get target => kIsWeb
      ? (touch ? Km1PlatformTarget.webTouch : Km1PlatformTarget.webMouse)
      : (touch && Km1Theme.targetFor(defaultTargetPlatform) < kKm1Target
          ? kKm1Target
          : Km1Theme.targetFor(defaultTargetPlatform));

  /// 小さいボタン（PC 24px。タッチでは押せる範囲を target まで広げる）
  static double get targetSmall => touch ? target : Km1Size.controlSm;

  // ---- Corner radius ----
  // KM2: 角は立てる（予定・印 1、ボタン・入力欄 2、大きな面 3）
  static const double r2 = 1;
  static const double r4 = 2;
  static const double r6 = 2;
  static const double r8 = 3;
  static const double r12 = 3;

  // ---- 重なる面。KM2 は影を使わず、灰色の枠で区切る ----
  static const List<BoxShadow> shadow2 = [], shadow4 = [], shadow8 = [], shadow16 = [], shadow64 = [];

  /// 本人が選んだ色（カレンダーの色）を、KM2 の明るさと鮮やかさに寄せたもの
  static Km2Tone tone(Color c) => _tones[(c.toARGB32(), isDark)] ??= Km2Tone.of(c, dark: isDark);
  static final _tones = <(int, bool), Km2Tone>{};

  /// 色の薄い塗り（予定の面など）。[alpha] を渡したときは、その濃さで地に混ぜる
  static Color tint(Color c, [double? alpha]) => alpha == null ? tone(c).face : Color.alphaBlend(c.withValues(alpha: alpha), bg1);
}

/// KM2 の文字の型。大きさは 12・14・20 の 3 つ、太さは 400 と 700 だけ。
/// 書体は KM2 Gothic（BIZ UDPGothic の「1」の幅を直した版）で、km2 のパッケージに同梱されている
class FlText {
  FlText._();

  static const family = km2Family;
  static const fallback = km2Fallback;

  static TextStyle _s(double size, double lineHeight, FontWeight w) =>
      TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: size,
        height: lineHeight / size,
        leadingDistribution: TextLeadingDistribution.even, // 文字を行の真ん中に置く
        fontWeight: w,
        color: Fl.fg1,
      );

  static TextStyle get caption2 => caption1;
  static TextStyle get caption1 => _s(12, 17, FontWeight.w400);
  static TextStyle get caption1Strong => _s(12, 17, FontWeight.w700);
  static TextStyle get body1 => _s(14, 20, FontWeight.w400);
  static TextStyle get body1Strong => _s(14, 20, FontWeight.w700);
  static TextStyle get body2 => body1;

  /// 入力欄の文字。タッチの Web では 16px（iPhone は 16px 未満の欄を押すと画面を拡大してしまう）
  static TextStyle get field => Fl.touch && kIsWeb ? _s(16, 22, FontWeight.w400) : body1;
  static TextStyle get subtitle2 => body1Strong;
  static TextStyle get subtitle1 => _s(20, 28, FontWeight.w700);
  static TextStyle get title3 => subtitle1;
}

/// 現在のパレット（[Fl.use] で選んだもの）から ThemeData を作る
ThemeData buildFluentTheme() {
  final scheme = ColorScheme.fromSeed(
          seedColor: Fl.brand, brightness: Fl.palette.brightness)
      .copyWith(
    primary: Fl.brand,
    onPrimary: Colors.white,
    primaryContainer: Fl.brandTint,
    onPrimaryContainer: Fl.brandFg,
    surface: Fl.bg1,
    onSurface: Fl.fg1,
    onSurfaceVariant: Fl.fg2,
    outline: Fl.stroke1,
    outlineVariant: Fl.stroke2,
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: Fl.bg1,
    surfaceContainerLow: Fl.bg2,
    surfaceContainer: Fl.bg3,
    surfaceContainerHigh: Fl.bg4,
    surfaceContainerHighest: Fl.bg5,
    error: Fl.danger,
  );

  final textTheme = TextTheme(
    displaySmall: FlText.title3,
    headlineSmall: FlText.title3,
    titleLarge: FlText.subtitle1,
    titleMedium: FlText.subtitle2,
    titleSmall: FlText.body1Strong,
    bodyLarge: FlText.body1,
    bodyMedium: FlText.body1,
    bodySmall: FlText.caption1,
    labelLarge: FlText.body1Strong,
    labelMedium: FlText.caption1Strong,
    labelSmall: FlText.caption2,
  );

  final r4 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Fl.r4));

  // KM1: キーボードのフォーカスは focus-ring 色の 2px の枠
  BorderSide? focusSide(Set<WidgetState> s) => s.contains(WidgetState.focused)
      ? BorderSide(color: Fl.km1.focusRing, width: 2)
      : null;

  Color? subtleBg(Set<WidgetState> s) {
    if (s.contains(WidgetState.pressed)) return Fl.subtlePressed;
    if (s.contains(WidgetState.hovered)) return Fl.subtleHover;
    return Colors.transparent;
  }

  return ThemeData(
    useMaterial3: true,
    brightness: Fl.palette.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: Fl.bg1,
    canvasColor: Fl.bg1,
    fontFamily: FlText.family,
    fontFamilyFallback: FlText.fallback,
    textTheme: textTheme,
    // KM1 の色（Km1BIcon などの KM1 の部品が使う）
    extensions: [Fl.km1],
    visualDensity: VisualDensity.standard,
    materialTapTargetSize:
        Fl.touch ? MaterialTapTargetSize.padded : MaterialTapTargetSize.shrinkWrap,
    // Fluent の入場モーション（短いフェード + わずかな上方向スライド）
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      TargetPlatform.android: _Km1PageTransitions(),
      TargetPlatform.iOS: _Km1PageTransitions(),
      TargetPlatform.macOS: _Km1PageTransitions(),
      TargetPlatform.windows: _Km1PageTransitions(),
      TargetPlatform.linux: _Km1PageTransitions(),
      TargetPlatform.fuchsia: _Km1PageTransitions(),
    }),
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    hoverColor: Fl.isDark ? Color(0x14FFFFFF) : Color(0x0A000000),
    highlightColor:
        Fl.isDark ? Color(0x1FFFFFFF) : Color(0x14000000),
    dividerTheme: DividerThemeData(
        color: Fl.stroke2, thickness: 1, space: 1),
    // プライマリ
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        elevation: WidgetStatePropertyAll(0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        minimumSize: WidgetStatePropertyAll(Size(64, Fl.target)),
        padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12)),
        shape: WidgetStatePropertyAll(r4),
        textStyle: WidgetStatePropertyAll(FlText.body1),
        overlayColor: WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? Fl.fgDisabled : Colors.white),
        iconColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? Fl.fgDisabled : Colors.white),
        backgroundColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.disabled)) return Fl.bg4;
          if (s.contains(WidgetState.pressed)) return Fl.brandPressed;
          if (s.contains(WidgetState.hovered)) return Fl.brandHover;
          return Fl.brand;
        }),
        side: WidgetStateProperty.resolveWith((s) =>
            focusSide(s) ??
            (s.contains(WidgetState.disabled)
                ? BorderSide(color: Fl.stroke2)
                : BorderSide(color: Fl.brand))),
      ),
    ),
    // セカンダリ（既定のボタン）
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        elevation: WidgetStatePropertyAll(0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        minimumSize: WidgetStatePropertyAll(Size(64, Fl.target)),
        padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12)),
        shape: WidgetStatePropertyAll(r4),
        textStyle: WidgetStatePropertyAll(FlText.body1),
        overlayColor: WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? Fl.fgDisabled : Fl.fg1),
        backgroundColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.pressed)) return Fl.subtlePressed;
          if (s.contains(WidgetState.hovered)) return Fl.subtleHover;
          return Fl.bg1;
        }),
        side: WidgetStateProperty.resolveWith((s) => focusSide(s) ?? BorderSide(
              color: s.contains(WidgetState.disabled)
                  ? Fl.stroke2
                  : (s.contains(WidgetState.hovered)
                      ? Fl.stroke1Hover
                      : Fl.stroke1),
            )),
      ),
    ),
    // サブトル（背景なし）
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        minimumSize: WidgetStatePropertyAll(Size(Fl.target, Fl.target)),
        padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10)),
        shape: WidgetStatePropertyAll(r4),
        textStyle: WidgetStatePropertyAll(FlText.body1),
        overlayColor: WidgetStatePropertyAll(Colors.transparent),
        // KM1: 文字だけのボタン（transparent）はブランド色の文字
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? Fl.fgDisabled : Fl.brandFg),
        backgroundColor: WidgetStateProperty.resolveWith(subtleBg),
        side: WidgetStateProperty.resolveWith(focusSide),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        minimumSize: WidgetStatePropertyAll(Size(Fl.target, Fl.target)),
        maximumSize: WidgetStatePropertyAll(
            Size(math.max(40, Fl.target), math.max(40, Fl.target))),
        padding: WidgetStatePropertyAll(EdgeInsets.all(6)),
        shape: WidgetStatePropertyAll(r4),
        iconSize: WidgetStatePropertyAll(20),
        overlayColor: WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? Fl.fgDisabled : Fl.fg2),
        backgroundColor: WidgetStateProperty.resolveWith(subtleBg),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Fl.r2)),
      side: WidgetStateBorderSide.resolveWith((s) =>
          s.contains(WidgetState.selected)
              ? BorderSide.none
              : BorderSide(color: Fl.fg3, width: 1)),
      fillColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Fl.brand : Colors.transparent),
      checkColor: WidgetStatePropertyAll(Colors.white),
      overlayColor: WidgetStatePropertyAll(Colors.transparent),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: Duration(milliseconds: 500),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      textStyle: FlText.caption1,
      decoration: BoxDecoration(
        color: Fl.bg1,
        borderRadius: BorderRadius.circular(Fl.r4),
        border: Border.all(color: Fl.strokeAccessible),
        boxShadow: Fl.shadow8,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Fl.bg1,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      textStyle: FlText.body1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fl.r4),
        side: BorderSide(color: Fl.strokeAccessible),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Fl.bg1,
      contentTextStyle: FlText.body1,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fl.r4),
        side: BorderSide(color: Fl.strokeAccessible),
      ),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: Fl.bg1,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fl.r8),
        side: BorderSide(color: Fl.strokeAccessible),
      ),
      headerBackgroundColor: Fl.bg1,
      headerForegroundColor: Fl.fg1,
      headerHeadlineStyle: FlText.subtitle1,
      headerHelpStyle: FlText.caption1,
      dividerColor: Fl.stroke2,
      weekdayStyle: FlText.caption1.copyWith(color: Fl.fg3),
      dayStyle: FlText.body1,
      yearStyle: FlText.body1,
      dayShape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Fl.r4)),
      ),
      dayOverlayColor: WidgetStatePropertyAll(
          Fl.isDark ? Color(0x14FFFFFF) : Color(0x0A000000)),
      dayForegroundColor: WidgetStateProperty.resolveWith((s) {
        if (s.contains(WidgetState.selected)) return Colors.white;
        if (s.contains(WidgetState.disabled)) return Fl.fgDisabled;
        return Fl.fg1;
      }),
      dayBackgroundColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Fl.brand : Colors.transparent),
      todayForegroundColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Colors.white : Fl.brandFg),
      todayBackgroundColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Fl.brand : Colors.transparent),
      todayBorder: BorderSide(color: Fl.brandFg),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: Fl.bg1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Fl.r8)),
    ),
  );
}

// ---------------------------------------------------------------------------
// 共通コンポーネント
// ---------------------------------------------------------------------------

/// 角丸 + 細い罫線の面（Outlook / Teams のパネル）
class FlPane extends StatelessWidget {
  const FlPane({super.key, required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? Fl.bg1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fl.r8),
        side: BorderSide(color: Fl.stroke2),
      ),
      child: child,
    );
  }
}

/// 絞り込みの候補。選んでいるものをアプリの色で塗る
class FlTabList extends StatelessWidget {
  const FlTabList({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.counts,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final List<int>? counts;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < labels.length; i++)
          Semantics(
            selected: i == selected,
            button: true,
            child: Material(
              color: i == selected ? Fl.brand : Fl.bg4,
              borderRadius: BorderRadius.circular(Fl.r4),
              child: InkWell(
                borderRadius: BorderRadius.circular(Fl.r4),
                onTap: () => onSelected(i),
                child: Container(
                  constraints: BoxConstraints(minHeight: Fl.touch ? 44 : 28),
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(labels[i], style: (i == selected ? FlText.body1Strong : FlText.body1).copyWith(color: i == selected ? Colors.white : Fl.fg1)),
                    if (counts != null && counts![i] > 0) ...[
                      SizedBox(width: 5),
                      Text('${counts![i]}', style: FlText.caption1.copyWith(color: i == selected ? Colors.white : Fl.fg3)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// 済みの印（四角）
class FlCheckCircle extends StatelessWidget {
  const FlCheckCircle({
    super.key,
    required this.checked,
    required this.onTap,
    this.size = 16,
  });

  final bool checked;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(8),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Fl.r2),
              color: checked ? Fl.brand : Colors.transparent,
              border: Border.all(color: checked ? Fl.brand : Fl.strokeAccessible),
            ),
            child: checked
                ? FlIcon(FluentIcons.checkmark_12_filled,
                    size: size * 0.6, color: Colors.white)
                : null,
          ),
        ),
      ),
    );
  }
}

/// 表の中に置く、小さな済みの印（四角）
class FlTaskMark extends StatelessWidget {
  const FlTaskMark({super.key, required this.done, this.size = 12});
  final bool done;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: done ? Fl.brand : null,
          borderRadius: BorderRadius.circular(Fl.r2),
          border: Border.all(color: done ? Fl.brand : Fl.strokeAccessible),
        ),
        child: done ? FlIcon(FluentIcons.checkmark_12_filled, size: size * .75, color: Colors.white) : null,
      );
}

/// 色つきの四角いチェックボックス（「マイカレンダー」）
class FlCheckRow extends StatelessWidget {
  const FlCheckRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.color,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: value ? (color ?? Fl.brand) : Colors.transparent,
                borderRadius: BorderRadius.circular(Fl.r2),
                border: Border.all(color: value ? (color ?? Fl.brand) : Fl.fg3),
              ),
              child: value
                  ? FlIcon(FluentIcons.checkmark_12_filled,
                      size: 11, color: Colors.white)
                  : null,
            ),
            SizedBox(width: 12),
            Expanded(child: Text(label, style: FlText.body1)),
          ],
        ),
      ),
    );
  }
}

class FlSwitch extends StatelessWidget {
  const FlSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: Duration(milliseconds: 150),
          width: 40,
          height: 20,
          padding: EdgeInsets.symmetric(horizontal: 3),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            color: value ? Fl.brand : Colors.transparent,
            borderRadius: BorderRadius.circular(Fl.r4),
            border: Border.all(color: value ? Fl.brand : Fl.strokeAccessible),
          ),
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Fl.r2),
              color: value ? Colors.white : Fl.strokeAccessible,
            ),
          ),
        ),
      ),
    );
  }
}

class FlSwitchTile extends StatelessWidget {
  const FlSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(Fl.r4),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            if (icon != null) ...[
              FlIcon(icon, size: 20, color: Fl.fg2),
              SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: FlText.body1),
                  if (subtitle != null)
                    Text(subtitle!,
                        style: FlText.caption1.copyWith(color: Fl.fg3)),
                ],
              ),
            ),
            SizedBox(width: 12),
            FlSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// 入力欄。枠は四辺とも同じで、選んでいるときはアプリの色の 2px
class FlTextField extends StatefulWidget {
  const FlTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.hint,
    this.minLines,
    this.maxLines = 1,
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
    this.leading,
    this.trailing,
    this.textInputAction,
    this.obscure = false,
    this.keyboardType,
    this.inputFormatters,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hint;
  final int? minLines;
  final int? maxLines;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Widget? leading;
  final Widget? trailing;
  final TextInputAction? textInputAction;

  /// パスワード入力など、文字を隠す
  final bool obscure;

  /// 数字だけの欄（PIN など）に使う
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;

  @override
  State<FlTextField> createState() => _FlTextFieldState();
}

class _FlTextFieldState extends State<FlTextField> {
  FocusNode? _own;
  bool _focused = false;
  bool _hover = false;

  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocus);
  }

  void _onFocus() {
    if (mounted) setState(() => _focused = _node.hasFocus);
  }

  @override
  void dispose() {
    _node.removeListener(_onFocus);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const none = InputBorder.none;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Fl.r4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Fl.bg1,
            borderRadius: BorderRadius.circular(Fl.r4),
          ),
          position: DecorationPosition.background,
          child: Stack(
            children: [
              Row(
                children: [
                  if (widget.leading != null)
                    Padding(
                      padding: EdgeInsets.only(left: 10),
                      child: widget.leading,
                    ),
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _node,
                      autofocus: widget.autofocus,
                      minLines: widget.minLines,
                      maxLines: widget.maxLines,
                      onSubmitted: widget.onSubmitted,
                      onChanged: widget.onChanged,
                      textInputAction: widget.textInputAction,
                      obscureText: widget.obscure,
                      keyboardType: widget.keyboardType,
                      inputFormatters: widget.inputFormatters,
                      cursorColor: Fl.brandFg,
                      // KM1: 入力中の文字はタッチ 16px（iPhone の自動拡大を防ぐ）、PC 14px
                      style: FlText.field,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        border: none,
                        enabledBorder: none,
                        focusedBorder: none,
                        hintText: widget.hint,
                        hintStyle: FlText.field.copyWith(color: Fl.fg3),
                        // 1行の欄の高さを部品の高さ（PC 32px・タッチ 44px）にそろえる
                        contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: (Fl.target - (Fl.touch ? 22 : 20)) / 2),
                      ),
                    ),
                  ),
                  if (widget.trailing != null) widget.trailing!,
                ],
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(Fl.r4),
                      border: Border.all(color: _focused ? Fl.brandFg : (_hover ? Fl.stroke1Hover : Fl.stroke1), width: _focused ? 2 : 1),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 入力欄の上に置くラベル
class FlField extends StatelessWidget {
  const FlField({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(label, style: FlText.body1Strong),
          ),
          child,
        ],
      ),
    );
  }
}

/// 日付・時刻などの選択ボタン（入力欄と同じ見た目）
class FlPickerField extends StatelessWidget {
  const FlPickerField({
    super.key,
    required this.icon,
    required this.text,
    required this.onTap,
    this.onClear,
    this.placeholder = false,
  });

  final IconData icon;
  final String text;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final bool placeholder;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Fl.bg1,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Fl.r4),
        side: BorderSide(color: Fl.stroke1),
      ),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: Fl.target,
          child: Row(
            children: [
              SizedBox(width: 10),
              FlIcon(icon, size: 16, color: Fl.fg2),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  overflow: TextOverflow.ellipsis,
                  style: FlText.body1
                      .copyWith(color: placeholder ? Fl.fg3 : Fl.fg1),
                ),
              ),
              if (onClear != null)
                InkWell(
                  onTap: onClear,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: FlIcon(FluentIcons.dismiss_12_regular,
                        size: 14, color: Fl.fg2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 横並びの切り替え（選択中はアプリの色で塗る）
class FlToggleGroup<T> extends StatelessWidget {
  const FlToggleGroup({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    required this.labelOf,
  });

  final List<T> items;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T) labelOf;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Fl.r4),
        border: Border.all(color: Fl.stroke1),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: Material(
                color: items[i] == value ? Fl.brand : Fl.bg1,
                child: InkWell(
                  onTap: () => onChanged(items[i]),
                  child: Container(
                    height: Fl.target - 2,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: i == 0
                          ? null
                          : Border(left: BorderSide(color: Fl.stroke1)),
                    ),
                    child: Text(
                      labelOf(items[i]),
                      style: items[i] == value
                          ? FlText.body1.copyWith(color: Colors.white)
                          : FlText.body1,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 中身がないとき。中身が入る場所に左寄せで、何がないかと次にあるものを書く
class FlEmpty extends StatelessWidget {
  const FlEmpty({super.key, required this.title, required this.body});
  final String title, body;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: FlText.body1Strong),
        SizedBox(height: 2),
        Text(body, style: FlText.body1),
      ]);
}

/// まとまり（設定・入力の区切り）。見出しの下に細い線を 1 本引く
class FlGroup extends StatelessWidget {
  const FlGroup({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          header: true,
          child: Container(
            padding: EdgeInsets.only(bottom: 5),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Fl.strokeAccessible))),
            child: Text(title, style: FlText.body1Strong),
          ),
        ),
        ...children,
      ]);
}

/// 設定の 1 行。左に名前と説明、右に操作。狭いときは操作を下に回す。
/// スイッチ（[switchValue]）の行は、行のどこを押しても切り替わる
class FlSettingRow extends StatelessWidget {
  const FlSettingRow({super.key, required this.title, this.description, this.control, this.switchValue, this.onSwitch})
      : assert((control == null) != (switchValue == null));
  final String title;
  final String? description;
  final Widget? control;
  final bool? switchValue;
  final ValueChanged<bool>? onSwitch;

  @override
  Widget build(BuildContext context) {
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, style: FlText.body1),
      if (description != null) Padding(padding: EdgeInsets.only(top: 2), child: Text(description!, style: FlText.caption1.copyWith(color: Fl.fg3))),
    ]);
    Widget body = LayoutBuilder(builder: (context, box) {
      if (switchValue != null) {
        return Row(children: [
          Expanded(child: text),
          SizedBox(width: 24),
          ExcludeSemantics(child: Text(switchValue! ? 'オン' : 'オフ', style: FlText.body1.copyWith(color: Fl.fg3))),
          SizedBox(width: 8),
          Semantics(toggled: switchValue, child: FlSwitch(value: switchValue!, onChanged: (v) => onSwitch?.call(v))),
        ]);
      }
      if (box.maxWidth < 480) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          text,
          SizedBox(height: 8),
          Align(alignment: AlignmentDirectional.centerStart, child: IntrinsicWidth(child: control!)),
        ]);
      }
      return Row(children: [Expanded(child: text), SizedBox(width: 24), IntrinsicWidth(child: control!)]);
    });
    body = Container(
      constraints: BoxConstraints(minHeight: Fl.target + 16),
      padding: EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Fl.stroke3))),
      alignment: AlignmentDirectional.centerStart,
      child: body,
    );
    if (switchValue == null) return body;
    return MergeSemantics(child: InkWell(onTap: onSwitch == null ? null : () => onSwitch!(!switchValue!), child: body));
  }
}

/// 編集ダイアログ（またはモバイルの全画面）の枠。
/// ヘッダー（タイトル + 閉じる）/ 本文 / フッター（主ボタンが左）の構成。
/// KM1 のボタンの並び（デジタル庁の配置）。
/// - PC: 右端にプライマリ、その左に「キャンセル」（文字だけのボタン）。[leading]（削除など）は左端
/// - スマホ（画面の幅 480px 未満）: 縦に積み、プライマリを一番上に
class FlActions extends StatelessWidget {
  const FlActions({
    super.key,
    required this.primary,
    this.onCancel,
    this.leading,
  });

  final Widget primary;

  /// 「キャンセル」を押したとき。null ならキャンセルを出さない
  final VoidCallback? onCancel;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final cancel = onCancel == null
        ? null
        : TextButton(onPressed: onCancel, child: Text('キャンセル'));
    if (MediaQuery.sizeOf(context).width < 480) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          primary,
          if (cancel != null) ...[SizedBox(height: 8), cancel],
          if (leading != null) ...[SizedBox(height: 8), leading!],
        ],
      );
    }
    return Row(
      children: [
        if (leading != null) leading!,
        Spacer(),
        if (cancel != null) ...[cancel, SizedBox(width: 8)],
        primary,
      ],
    );
  }
}

class FlEditorFrame extends StatelessWidget {
  const FlEditorFrame({
    super.key,
    required this.title,
    required this.children,
    required this.onSave,
    this.onDelete,
    this.error,
  });

  /// 保存できない理由。保存ボタンのすぐ上（スクロールしても常に見える位置）に出す
  final String? error;

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Fl.bg1,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(24, 16, 12, 4),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: FlText.subtitle1)),
                  IconButton(
                    tooltip: '閉じる',
                    icon: FlIcon(FluentIcons.dismiss_24_regular),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 16),
                children: children,
              ),
            ),
            Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Fl.stroke2)),
              ),
              padding: EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (error != null)
                    Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          FlIcon(FluentIcons.error_circle_16_filled,
                              size: 16, color: Fl.danger),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(error!,
                                style: FlText.body1.copyWith(color: Fl.danger)),
                          ),
                        ],
                      ),
                    ),
                  FlActions(
                    primary: FilledButton(onPressed: onSave, child: Text('保存')),
                    onCancel: () => Navigator.of(context).pop(),
                    leading: onDelete == null
                        ? null
                        : TextButton.icon(
                            onPressed: onDelete,
                            style: TextButton.styleFrom(foregroundColor: Fl.danger),
                            icon: FlIcon(FluentIcons.delete_24_regular, size: 18),
                            label: Text('削除'),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// KM1 の画面の出入り: 短いフェード + 下から 8px（動かしてよいのは 8px まで）。
/// OS の「動きを減らす」設定では動かさない
class _Km1PageTransitions extends PageTransitionsBuilder {
  const _Km1PageTransitions();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context,
      Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final a = CurvedAnimation(
        parent: animation, curve: Curves.decelerate, reverseCurve: Curves.easeIn);
    return FadeTransition(
      opacity: a,
      child: AnimatedBuilder(
        animation: a,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, 8 * (1 - a.value)), child: child),
        child: child,
      ),
    );
  }
}


/// アイコン。KM1 にある記号は KM1 のアイコン（B 案: 青みグレーの線 + 淡い面）で描き、
/// KM1 にない記号（動画・パソコンなど）だけ Fluent System Icons のまま描く（KM1 のアイコンに足す候補）。
/// 色を渡さないときは、ボタンなど部品の中ならその文字色に、それ以外は KM1 の icon-ink に従う。
class FlIcon extends StatelessWidget {
  const FlIcon(this.icon, {super.key, this.size, this.color, this.semanticLabel});

  final IconData? icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final s = _snap(size ?? theme.size ?? 20);
    final k = icon == null ? null : _km1IconMap[icon];
    if (k == null) {
      return Icon(icon, size: s, color: color, semanticLabel: semanticLabel);
    }
    final inherited = theme.color;
    // 部品（ボタン・選択中の項目など）が色を決めているときはそれに従う
    final inParent = inherited != null && inherited != Theme.of(context).iconTheme.color;
    return Km1BIcon(k.$1,
        size: s,
        filled: k.$2,
        color: color ?? (inParent ? inherited : null),
        semanticLabel: semanticLabel);
  }
}

/// KM1 のアイコンの大きさ（16・20・24・32px）にそろえる。14px 未満は部品の中の印
/// （チェックボックスのチェックなど）なのでそのまま
double _snap(double v) {
  if (v < 14) return v;
  const sizes = [16.0, 20.0, 24.0, 32.0];
  // 真ん中（18px など）は大きいほうへ（KM1 の標準は 20px）
  return sizes.reduce((a, b) => (v - a).abs() < (v - b).abs() ? a : b);
}

/// Fluent のアイコン → KM1 のアイコン（名前, 塗り）。
/// 1つの意味に1つの絵（KM1-ICO-001）。ここに無い Fluent のアイコンは KM1 にまだ無い意味で、
/// Fluent のまま描く（DESIGN.md「アイコン」に一覧。KM1 に足す候補）
final Map<IconData, (Km1BIconName, bool)> _km1IconMap = {
  FluentIcons.add_16_regular: (Km1BIconName.add, false),
  FluentIcons.add_24_regular: (Km1BIconName.add, false),
  FluentIcons.alert_16_regular: (Km1BIconName.notification, false),
  FluentIcons.alert_24_regular: (Km1BIconName.notification, false),
  // 「この端末で受け取る」がオンの状態 → 通知の塗りの形（以前はリマインダーの絵で意味がずれていた）
  FluentIcons.alert_on_24_regular: (Km1BIconName.notification, true),
  FluentIcons.alert_off_24_regular: (Km1BIconName.notificationOff, false),
  FluentIcons.arrow_repeat_all_24_regular: (Km1BIconName.repeatWeekly, false),
  FluentIcons.arrow_sync_24_regular: (Km1BIconName.sync, false),
  FluentIcons.calendar_add_24_regular: (Km1BIconName.calendarAdd, false),
  FluentIcons.calendar_cancel_24_regular: (Km1BIconName.canceled, false),
  // 予定に関連付ける → リンク
  FluentIcons.calendar_link_24_regular: (Km1BIconName.link, false),
  FluentIcons.calendar_ltr_16_regular: (Km1BIconName.calendar, false),
  FluentIcons.calendar_ltr_24_filled: (Km1BIconName.calendar, true),
  FluentIcons.calendar_ltr_24_regular: (Km1BIconName.calendar, false),
  // 空き時間を探す: KM1 に合う絵が無いので時刻（KM1 に足す候補）
  FluentIcons.calendar_search_20_regular: (Km1BIconName.clock, false),
  FluentIcons.checkmark_12_filled: (Km1BIconName.check, true),
  FluentIcons.checkmark_24_regular: (Km1BIconName.check, false),
  // 状態の記号（完了・お知らせ・注意・エラー）は KM1 の status-*
  FluentIcons.checkmark_circle_16_filled: (Km1BIconName.statusSuccess, true),
  FluentIcons.checkmark_circle_16_regular: (Km1BIconName.statusInfo, false),
  FluentIcons.checkmark_circle_48_regular: (Km1BIconName.statusSuccess, false),
  FluentIcons.error_circle_16_filled: (Km1BIconName.statusError, true),
  FluentIcons.info_16_regular: (Km1BIconName.statusInfo, false),
  FluentIcons.warning_16_regular: (Km1BIconName.statusWarning, false),
  FluentIcons.chevron_down_24_regular: (Km1BIconName.chevronDown, false),
  FluentIcons.chevron_left_24_regular: (Km1BIconName.chevronLeft, false),
  FluentIcons.chevron_right_24_regular: (Km1BIconName.chevronRight, false),
  FluentIcons.chevron_up_24_regular: (Km1BIconName.chevronUp, false),
  FluentIcons.clipboard_paste_24_filled: (Km1BIconName.paste, true),
  FluentIcons.clipboard_paste_24_regular: (Km1BIconName.paste, false),
  FluentIcons.clock_24_regular: (Km1BIconName.clock, false),
  FluentIcons.cloud_checkmark_24_regular: (Km1BIconName.cloud, false),
  FluentIcons.cloud_off_24_regular: (Km1BIconName.offline, false),
  FluentIcons.copy_24_regular: (Km1BIconName.copy, false),
  FluentIcons.delete_24_regular: (Km1BIconName.delete, false),
  FluentIcons.dismiss_12_regular: (Km1BIconName.dismiss, false),
  FluentIcons.dismiss_24_regular: (Km1BIconName.dismiss, false),
  // 中止の連絡 → 休講・中止
  FluentIcons.dismiss_circle_16_regular: (Km1BIconName.canceled, false),
  FluentIcons.edit_16_regular: (Km1BIconName.edit, false),
  FluentIcons.edit_24_regular: (Km1BIconName.edit, false),
  FluentIcons.flag_16_regular: (Km1BIconName.flag, false),
  FluentIcons.globe_24_regular: (Km1BIconName.globe, false),
  FluentIcons.link_16_regular: (Km1BIconName.link, false),
  FluentIcons.link_24_regular: (Km1BIconName.link, false),
  FluentIcons.location_24_regular: (Km1BIconName.location, false),
  FluentIcons.lock_closed_24_regular: (Km1BIconName.lock, false),
  FluentIcons.mail_24_regular: (Km1BIconName.mail, false),
  // 「その他の操作」は横の … に統一（1つの画面に縦と横が並ばないように）
  FluentIcons.more_horizontal_24_regular: (Km1BIconName.more, false),
  FluentIcons.more_vertical_24_regular: (Km1BIconName.more, false),
  FluentIcons.note_16_regular: (Km1BIconName.note, false),
  FluentIcons.note_24_regular: (Km1BIconName.note, false),
  FluentIcons.person_24_regular: (Km1BIconName.person, false),
  FluentIcons.person_circle_24_regular: (Km1BIconName.person, false),
  FluentIcons.search_24_regular: (Km1BIconName.search, false),
  FluentIcons.send_24_regular: (Km1BIconName.send, false),
  FluentIcons.settings_24_regular: (Km1BIconName.settings, false),
  FluentIcons.sign_out_24_regular: (Km1BIconName.signOut, false),
  FluentIcons.sparkle_24_regular: (Km1BIconName.sparkle, false),
  FluentIcons.star_24_filled: (Km1BIconName.star, true),
  FluentIcons.star_24_regular: (Km1BIconName.star, false),
  // タスク（以前はリストの絵だった）
  FluentIcons.task_list_ltr_24_filled: (Km1BIconName.taskList, true),
  FluentIcons.task_list_ltr_24_regular: (Km1BIconName.taskList, false),
  FluentIcons.weather_moon_24_regular: (Km1BIconName.darkMode, false),
  // グレーのテーマ（晴れと曇りの間）
  FluentIcons.weather_partly_cloudy_day_24_regular: (Km1BIconName.weather, false),
  FluentIcons.weather_sunny_24_regular: (Km1BIconName.lightMode, false),
  // 「詳しく入力」は別のタブで開くのではなく、入力欄を広げる操作
  FluentIcons.window_new_24_regular: (Km1BIconName.expand, false),
};
