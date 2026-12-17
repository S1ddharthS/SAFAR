// SAFAR design system: palette, typography and component themes from the
// original SAFAR mobile design (v1), reused for v2.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session.dart';

const kSerif = 'SafarSerif';

/// Curated SAFAR visual presets inspired by ThreeUI WebGL shaders.
enum SafarThemePreset {
  classic(
    title: 'SAFAR Classic',
    subtitle: 'Original cream, ink and warm orange',
    preferredMode: ThemeMode.system,
    shaderMode: 0,
    swatchBg: Color(0xFFF5F2EA),
    swatchCard: Color(0xFFFFFFFF),
    swatchAccent: Color(0xFFC24D0A),
    swatchSecondary: Color(0xFF0B7A6F),
  ),
  editorial(
    title: 'Warm Editorial',
    subtitle: 'Cream paper, ink & sculpted topo relief',
    preferredMode: ThemeMode.system,
    shaderMode: 0,
    swatchBg: Color(0xFFF5F2EA),
    swatchCard: Color(0xFF171612),
    swatchAccent: Color(0xFFC24D0A),
    swatchSecondary: Color(0xFF0B7A6F),
  ),
  obsidian(
    title: 'Midnight Obsidian',
    subtitle: 'Orbital starfield glass & molten amber',
    preferredMode: ThemeMode.dark,
    shaderMode: 1,
    swatchBg: Color(0xFF07080C),
    swatchCard: Color(0xFF141722),
    swatchAccent: Color(0xFFF5A623),
    swatchSecondary: Color(0xFFFF7A59),
  ),
  emerald(
    title: 'Emerald Horizon',
    subtitle: 'Tropical canopy & Lumina aurora glow',
    preferredMode: ThemeMode.dark,
    shaderMode: 2,
    swatchBg: Color(0xFF061310),
    swatchCard: Color(0xFF0E231E),
    swatchAccent: Color(0xFF34D399),
    swatchSecondary: Color(0xFF2DD4BF),
  ),
  coastal(
    title: 'Coastal Slate',
    subtitle: 'Arctic cyan mist & ribbon halftone waves',
    preferredMode: ThemeMode.light,
    shaderMode: 3,
    swatchBg: Color(0xFFECF3F7),
    swatchCard: Color(0xFF0F1D2B),
    swatchAccent: Color(0xFF0284C7),
    swatchSecondary: Color(0xFF0D9488),
  ),
  velvetBell(
    title: 'Velvet Bronze',
    subtitle: 'Deep patina pine & harmonic bronze waves',
    preferredMode: ThemeMode.dark,
    shaderMode: 4,
    swatchBg: Color(0xFF080E0D),
    swatchCard: Color(0xFF111C1A),
    swatchAccent: Color(0xFFD89B3F),
    swatchSecondary: Color(0xFF4E9B8A),
  ),
  sakura(
    title: 'Kyoto Sakura',
    subtitle: 'Blossom silk & crimson temple dusk',
    preferredMode: ThemeMode.light,
    shaderMode: 5,
    swatchBg: Color(0xFFFBF3F5),
    swatchCard: Color(0xFF2B121B),
    swatchAccent: Color(0xFFDB3A6B),
    swatchSecondary: Color(0xFFF59E0B),
  ),
  neonPrism(
    title: 'Neon Prism',
    subtitle: 'Ultraviolet night & electric cyan-magenta',
    preferredMode: ThemeMode.dark,
    shaderMode: 3,
    swatchBg: Color(0xFF090716),
    swatchCard: Color(0xFF14102B),
    swatchAccent: Color(0xFF22D3EE),
    swatchSecondary: Color(0xFFEC4899),
  ),
  sahara(
    title: 'Sahara Dune',
    subtitle: 'Sunlit sandstone, saffron gold & oasis teal',
    preferredMode: ThemeMode.light,
    shaderMode: 7,
    swatchBg: Color(0xFFF6EDDC),
    swatchCard: Color(0xFF261A0C),
    swatchAccent: Color(0xFFC76D00),
    swatchSecondary: Color(0xFF0F766E),
  );

  const SafarThemePreset({
    required this.title,
    required this.subtitle,
    required this.preferredMode,
    required this.shaderMode,
    required this.swatchBg,
    required this.swatchCard,
    required this.swatchAccent,
    required this.swatchSecondary,
  });

  final String title;
  final String subtitle;
  final ThemeMode preferredMode;
  final double shaderMode;
  final Color swatchBg;
  final Color swatchCard;
  final Color swatchAccent;
  final Color swatchSecondary;
}

@immutable
class SafarPalette extends ThemeExtension<SafarPalette> {
  const SafarPalette({
    required this.paper,
    required this.surface,
    required this.raised,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.line,
    required this.ember,
    required this.emberSoft,
    required this.jade,
    required this.jadeSoft,
    required this.rose,
    required this.shadow,
    this.preset = SafarThemePreset.editorial,
    this.isDark = false,
    this.accentAlt = const Color(0xFFF0A34A),
    this.glow = const Color(0xFFC24D0A),
    this.glass = const Color(0xE6FFFFFF),
    this.glassRim = const Color(0xB3FFFFFF),
    this.gradientStart = const Color(0xFFC24D0A),
    this.gradientEnd = const Color(0xFF0B7A6F),
  });

  final Color paper;
  final Color surface;
  final Color raised;
  final Color ink;
  final Color muted;
  final Color faint;
  final Color line;
  final Color ember;
  final Color emberSoft;
  final Color jade;
  final Color jadeSoft;
  final Color rose;
  final Color shadow;
  final SafarThemePreset preset;
  final bool isDark;
  final Color accentAlt;
  final Color glow;
  final Color glass;
  final Color glassRim;
  final Color gradientStart;
  final Color gradientEnd;

  /// Readable foreground when placed directly on top of [ember].
  Color get onEmber => ember.computeLuminance() > 0.36 ? const Color(0xFF0D1110) : Colors.white;

  /// Readable foreground when placed directly on top of [jade].
  Color get onJade => jade.computeLuminance() > 0.36 ? const Color(0xFF0D1110) : Colors.white;

  static const light = SafarPalette(
    paper: Color(0xFFF5F2EA),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFEEEAE0),
    ink: Color(0xFF171612),
    muted: Color(0xFF5A5448),
    faint: Color(0xFF766E5F),
    line: Color(0xFFE5DFD2),
    ember: Color(0xFFC24D0A),
    emberSoft: Color(0xFFFDF0E4),
    jade: Color(0xFF0B7A6F),
    jadeSoft: Color(0xFFE2F4F0),
    rose: Color(0xFFB91C1C),
    shadow: Color(0xFF2E2414),
    preset: SafarThemePreset.editorial,
    isDark: false,
    accentAlt: Color(0xFFE07A2E),
    glow: Color(0xFFC24D0A),
    glass: Color(0xEBFFFFFF),
    glassRim: Color(0xD9FFFFFF),
    gradientStart: Color(0xFFC24D0A),
    gradientEnd: Color(0xFFF0A34A),
  );

  static const dark = SafarPalette(
    paper: Color(0xFF0E0D0B),
    surface: Color(0xFF191814),
    raised: Color(0xFF23211C),
    ink: Color(0xFFF6F1E7),
    muted: Color(0xFFB3ABA0),
    faint: Color(0xFF938B7E),
    line: Color(0xFF312D25),
    ember: Color(0xFFF3A74E),
    emberSoft: Color(0xFF392714),
    jade: Color(0xFF4FDAC5),
    jadeSoft: Color(0xFF11302B),
    rose: Color(0xFFF87171),
    shadow: Color(0xFF000000),
    preset: SafarThemePreset.editorial,
    isDark: true,
    accentAlt: Color(0xFFFFC982),
    glow: Color(0xFFF3A74E),
    glass: Color(0xCC191814),
    glassRim: Color(0x3DFFFFFF),
    gradientStart: Color(0xFFF3A74E),
    gradientEnd: Color(0xFFE06D3B),
  );

  static const obsidianDark = SafarPalette(
    paper: Color(0xFF07080C),
    surface: Color(0xFF12141D),
    raised: Color(0xFF1B1E2B),
    ink: Color(0xFFF8F4EC),
    muted: Color(0xFFB5B0A6),
    faint: Color(0xFF847E73),
    line: Color(0xFF272B3B),
    ember: Color(0xFFF5A623),
    emberSoft: Color(0xFF2F210B),
    jade: Color(0xFF4FDAC5),
    jadeSoft: Color(0xFF0E2924),
    rose: Color(0xFFFB7185),
    shadow: Color(0xFF000000),
    preset: SafarThemePreset.obsidian,
    isDark: true,
    accentAlt: Color(0xFFFFD580),
    glow: Color(0xFFF5A623),
    glass: Color(0xCC131621),
    glassRim: Color(0x4DFFE2AD),
    gradientStart: Color(0xFFF5A623),
    gradientEnd: Color(0xFFFF6B57),
  );

  static const obsidianLight = SafarPalette(
    paper: Color(0xFFF4F1EA),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFE9E4D8),
    ink: Color(0xFF13141A),
    muted: Color(0xFF56534D),
    faint: Color(0xFF7B766C),
    line: Color(0xFFDCD6C8),
    ember: Color(0xFFC97808),
    emberSoft: Color(0xFFFDF2DF),
    jade: Color(0xFF0B7A6F),
    jadeSoft: Color(0xFFE2F4F0),
    rose: Color(0xFFBE123C),
    shadow: Color(0xFF1C1912),
    preset: SafarThemePreset.obsidian,
    isDark: false,
    accentAlt: Color(0xFFE69D2E),
    glow: Color(0xFFC97808),
    glass: Color(0xEDFFFFFF),
    glassRim: Color(0xE0FFFFFF),
    gradientStart: Color(0xFFC97808),
    gradientEnd: Color(0xFFF59E0B),
  );

  static const emeraldDark = SafarPalette(
    paper: Color(0xFF061310),
    surface: Color(0xFF0D201B),
    raised: Color(0xFF142D26),
    ink: Color(0xFFEDF8F4),
    muted: Color(0xFF9AC2B5),
    faint: Color(0xFF6B9488),
    line: Color(0xFF1D3E35),
    ember: Color(0xFF34D399),
    emberSoft: Color(0xFF0E3326),
    jade: Color(0xFF2DD4BF),
    jadeSoft: Color(0xFF0D2F2D),
    rose: Color(0xFFFB7185),
    shadow: Color(0xFF000705),
    preset: SafarThemePreset.emerald,
    isDark: true,
    accentAlt: Color(0xFFA7F3D0),
    glow: Color(0xFF10B981),
    glass: Color(0xCC0D211C),
    glassRim: Color(0x476EE7B7),
    gradientStart: Color(0xFF10B981),
    gradientEnd: Color(0xFF2DD4BF),
  );

  static const emeraldLight = SafarPalette(
    paper: Color(0xFFEDF6F2),
    surface: Color(0xFFFAFEFC),
    raised: Color(0xFFDFEFE8),
    ink: Color(0xFF0C2019),
    muted: Color(0xFF426357),
    faint: Color(0xFF65877B),
    line: Color(0xFFC9E0D7),
    ember: Color(0xFF059669),
    emberSoft: Color(0xFFDEF7EC),
    jade: Color(0xFF0D9488),
    jadeSoft: Color(0xFFD9F5F2),
    rose: Color(0xFFBE123C),
    shadow: Color(0xFF0D2B22),
    preset: SafarThemePreset.emerald,
    isDark: false,
    accentAlt: Color(0xFF10B981),
    glow: Color(0xFF059669),
    glass: Color(0xE8F8FEFC),
    glassRim: Color(0xDBFFFFFF),
    gradientStart: Color(0xFF059669),
    gradientEnd: Color(0xFF0D9488),
  );

  static const coastalLight = SafarPalette(
    paper: Color(0xFFECF3F7),
    surface: Color(0xFFFAFCFE),
    raised: Color(0xFFDEE9F1),
    ink: Color(0xFF0F1D2B),
    muted: Color(0xFF485E73),
    faint: Color(0xFF6B8196),
    line: Color(0xFFCDDCE7),
    ember: Color(0xFF0284C7),
    emberSoft: Color(0xFFE0F2FE),
    jade: Color(0xFF0D9488),
    jadeSoft: Color(0xFFDCF5F2),
    rose: Color(0xFFDC2626),
    shadow: Color(0xFF13293D),
    preset: SafarThemePreset.coastal,
    isDark: false,
    accentAlt: Color(0xFF38BDF8),
    glow: Color(0xFF0EA5E9),
    glass: Color(0xEBFAFCFE),
    glassRim: Color(0xE0FFFFFF),
    gradientStart: Color(0xFF0284C7),
    gradientEnd: Color(0xFF06B6D4),
  );

  static const coastalDark = SafarPalette(
    paper: Color(0xFF08111B),
    surface: Color(0xFF101D2B),
    raised: Color(0xFF17283A),
    ink: Color(0xFFEAF3FA),
    muted: Color(0xFF9CB2C7),
    faint: Color(0xFF6E879E),
    line: Color(0xFF21364B),
    ember: Color(0xFF22D3EE),
    emberSoft: Color(0xFF0C2C3D),
    jade: Color(0xFF34D399),
    jadeSoft: Color(0xFF0E2C26),
    rose: Color(0xFFF87171),
    shadow: Color(0xFF02060B),
    preset: SafarThemePreset.coastal,
    isDark: true,
    accentAlt: Color(0xFF7DD3FC),
    glow: Color(0xFF06B6D4),
    glass: Color(0xCC101E2E),
    glassRim: Color(0x4D7DD3FC),
    gradientStart: Color(0xFF22D3EE),
    gradientEnd: Color(0xFF3B82F6),
  );

  static const velvetBellDark = SafarPalette(
    paper: Color(0xFF080E0D),
    surface: Color(0xFF111C1A),
    raised: Color(0xFF192926),
    ink: Color(0xFFEFE9DC),
    muted: Color(0xFFB3B4A7),
    faint: Color(0xFF7C857D),
    line: Color(0xFF243934),
    ember: Color(0xFFD89B3F),
    emberSoft: Color(0xFF2D2310),
    jade: Color(0xFF4E9B8A),
    jadeSoft: Color(0xFF102A25),
    rose: Color(0xFFE06C75),
    shadow: Color(0xFF000000),
    preset: SafarThemePreset.velvetBell,
    isDark: true,
    accentAlt: Color(0xFFF0D49B),
    glow: Color(0xFFD89B3F),
    glass: Color(0xCC111C1A),
    glassRim: Color(0x4DEFE9DC),
    gradientStart: Color(0xFFD89B3F),
    gradientEnd: Color(0xFF4E9B8A),
  );

  static const velvetBellLight = SafarPalette(
    paper: Color(0xFFEFEDE5),
    surface: Color(0xFFFAF9F4),
    raised: Color(0xFFE3DFD3),
    ink: Color(0xFF121C19),
    muted: Color(0xFF4B5953),
    faint: Color(0xFF6F7D77),
    line: Color(0xFFD2CEC0),
    ember: Color(0xFFB0751C),
    emberSoft: Color(0xFFF6EBD4),
    jade: Color(0xFF2C7566),
    jadeSoft: Color(0xFFDDF0EB),
    rose: Color(0xFFB91C1C),
    shadow: Color(0xFF1C2622),
    preset: SafarThemePreset.velvetBell,
    isDark: false,
    accentAlt: Color(0xFFD89B3F),
    glow: Color(0xFFB0751C),
    glass: Color(0xEBFAF9F4),
    glassRim: Color(0xD9FFFFFF),
    gradientStart: Color(0xFFB0751C),
    gradientEnd: Color(0xFF2C7566),
  );

  static const sakuraLight = SafarPalette(
    paper: Color(0xFFFBF3F5),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFF5E6EB),
    ink: Color(0xFF241118),
    muted: Color(0xFF6D4956),
    faint: Color(0xFF926D7A),
    line: Color(0xFFEBD3DB),
    ember: Color(0xFFDB3A6B),
    emberSoft: Color(0xFFFDE8EF),
    jade: Color(0xFFD97706),
    jadeSoft: Color(0xFFFEF3DF),
    rose: Color(0xFFB91C1C),
    shadow: Color(0xFF401524),
    preset: SafarThemePreset.sakura,
    isDark: false,
    accentAlt: Color(0xFFF472B6),
    glow: Color(0xFFDB3A6B),
    glass: Color(0xEDFFFFFF),
    glassRim: Color(0xE0FFFFFF),
    gradientStart: Color(0xFFDB3A6B),
    gradientEnd: Color(0xFFF59E0B),
  );

  static const sakuraDark = SafarPalette(
    paper: Color(0xFF150A10),
    surface: Color(0xFF22111B),
    raised: Color(0xFF2E1825),
    ink: Color(0xFFFDF2F6),
    muted: Color(0xFFCFA7B6),
    faint: Color(0xFF9A7181),
    line: Color(0xFF402232),
    ember: Color(0xFFFB7185),
    emberSoft: Color(0xFF3E1829),
    jade: Color(0xFFFBBF24),
    jadeSoft: Color(0xFF33230C),
    rose: Color(0xFFFCA5A5),
    shadow: Color(0xFF070205),
    preset: SafarThemePreset.sakura,
    isDark: true,
    accentAlt: Color(0xFFF9A8D4),
    glow: Color(0xFFFB7185),
    glass: Color(0xCC22111B),
    glassRim: Color(0x4DFBCFE8),
    gradientStart: Color(0xFFFB7185),
    gradientEnd: Color(0xFFC084FC),
  );

  static const neonPrismDark = SafarPalette(
    paper: Color(0xFF090716),
    surface: Color(0xFF121028),
    raised: Color(0xFF1C183B),
    ink: Color(0xFFF3F4FF),
    muted: Color(0xFFA9ABDA),
    faint: Color(0xFF7678A8),
    line: Color(0xFF2B2752),
    ember: Color(0xFF22D3EE),
    emberSoft: Color(0xFF0E2B3F),
    jade: Color(0xFFEC4899),
    jadeSoft: Color(0xFF381332),
    rose: Color(0xFFFB7185),
    shadow: Color(0xFF02010A),
    preset: SafarThemePreset.neonPrism,
    isDark: true,
    accentAlt: Color(0xFFA855F7),
    glow: Color(0xFF22D3EE),
    glass: Color(0xCC13102B),
    glassRim: Color(0x5267E8F9),
    gradientStart: Color(0xFF22D3EE),
    gradientEnd: Color(0xFFEC4899),
  );

  static const neonPrismLight = SafarPalette(
    paper: Color(0xFFF2F3FC),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFE5E6F8),
    ink: Color(0xFF12102B),
    muted: Color(0xFF4C4E78),
    faint: Color(0xFF71739C),
    line: Color(0xFFD2D4EE),
    ember: Color(0xFF0891B2),
    emberSoft: Color(0xFFE0F7FA),
    jade: Color(0xFFDB2777),
    jadeSoft: Color(0xFFFCE7F3),
    rose: Color(0xFFDC2626),
    shadow: Color(0xFF1D1847),
    preset: SafarThemePreset.neonPrism,
    isDark: false,
    accentAlt: Color(0xFF7C3AED),
    glow: Color(0xFF0891B2),
    glass: Color(0xEDFFFFFF),
    glassRim: Color(0xD9FFFFFF),
    gradientStart: Color(0xFF0891B2),
    gradientEnd: Color(0xFF9333EA),
  );

  static const saharaLight = SafarPalette(
    paper: Color(0xFFF6EDDC),
    surface: Color(0xFFFFFDF8),
    raised: Color(0xFFECE0C8),
    ink: Color(0xFF241A0E),
    muted: Color(0xFF68553D),
    faint: Color(0xFF8A7559),
    line: Color(0xFFDFCFAF),
    ember: Color(0xFFC76D00),
    emberSoft: Color(0xFFFEF0D6),
    jade: Color(0xFF0F766E),
    jadeSoft: Color(0xFFDDF4F0),
    rose: Color(0xFFB91C1C),
    shadow: Color(0xFF3B2810),
    preset: SafarThemePreset.sahara,
    isDark: false,
    accentAlt: Color(0xFFF59E0B),
    glow: Color(0xFFC76D00),
    glass: Color(0xEEFFFDF8),
    glassRim: Color(0xE0FFFFFF),
    gradientStart: Color(0xFFD97706),
    gradientEnd: Color(0xFF0F766E),
  );

  static const saharaDark = SafarPalette(
    paper: Color(0xFF140F08),
    surface: Color(0xFF20180D),
    raised: Color(0xFF2C2113),
    ink: Color(0xFFFAF1E2),
    muted: Color(0xFFC8B69B),
    faint: Color(0xFF948268),
    line: Color(0xFF3E301D),
    ember: Color(0xFFFBBF24),
    emberSoft: Color(0xFF3B2809),
    jade: Color(0xFF2DD4BF),
    jadeSoft: Color(0xFF0D2E2A),
    rose: Color(0xFFF87171),
    shadow: Color(0xFF050301),
    preset: SafarThemePreset.sahara,
    isDark: true,
    accentAlt: Color(0xFFF59E0B),
    glow: Color(0xFFFBBF24),
    glass: Color(0xCC21180D),
    glassRim: Color(0x4DFDE68A),
    gradientStart: Color(0xFFF59E0B),
    gradientEnd: Color(0xFF14B8A6),
  );

  bool get isClassic => preset == SafarThemePreset.classic;

  static SafarPalette forPreset(SafarThemePreset preset, Brightness brightness) {
    final darkMode = brightness == Brightness.dark;
    return switch (preset) {
      SafarThemePreset.classic => (darkMode ? dark : light).copyWith(preset: preset),
      SafarThemePreset.editorial => darkMode ? dark : light,
      SafarThemePreset.obsidian => darkMode ? obsidianDark : obsidianLight,
      SafarThemePreset.emerald => darkMode ? emeraldDark : emeraldLight,
      SafarThemePreset.coastal => darkMode ? coastalDark : coastalLight,
      SafarThemePreset.velvetBell => darkMode ? velvetBellDark : velvetBellLight,
      SafarThemePreset.sakura => darkMode ? sakuraDark : sakuraLight,
      SafarThemePreset.neonPrism => darkMode ? neonPrismDark : neonPrismLight,
      SafarThemePreset.sahara => darkMode ? saharaDark : saharaLight,
    };
  }

  /// Accent per itinerary day (map pins, timeline dots).
  Color day(int n) {
    final colors = [ember, jade, const Color(0xFF4F5BD5), const Color(0xFFB8860B), const Color(0xFF8E3FA8), rose, const Color(0xFF00838F)];
    return colors[(n - 1).abs() % colors.length];
  }

  @override
  SafarPalette copyWith({
    Color? paper,
    Color? surface,
    Color? raised,
    Color? ink,
    Color? muted,
    Color? faint,
    Color? line,
    Color? ember,
    Color? emberSoft,
    Color? jade,
    Color? jadeSoft,
    Color? rose,
    Color? shadow,
    SafarThemePreset? preset,
    bool? isDark,
    Color? accentAlt,
    Color? glow,
    Color? glass,
    Color? glassRim,
    Color? gradientStart,
    Color? gradientEnd,
  }) =>
      SafarPalette(
        paper: paper ?? this.paper,
        surface: surface ?? this.surface,
        raised: raised ?? this.raised,
        ink: ink ?? this.ink,
        muted: muted ?? this.muted,
        faint: faint ?? this.faint,
        line: line ?? this.line,
        ember: ember ?? this.ember,
        emberSoft: emberSoft ?? this.emberSoft,
        jade: jade ?? this.jade,
        jadeSoft: jadeSoft ?? this.jadeSoft,
        rose: rose ?? this.rose,
        shadow: shadow ?? this.shadow,
        preset: preset ?? this.preset,
        isDark: isDark ?? this.isDark,
        accentAlt: accentAlt ?? this.accentAlt,
        glow: glow ?? this.glow,
        glass: glass ?? this.glass,
        glassRim: glassRim ?? this.glassRim,
        gradientStart: gradientStart ?? this.gradientStart,
        gradientEnd: gradientEnd ?? this.gradientEnd,
      );

  @override
  SafarPalette lerp(covariant SafarPalette? other, double t) {
    if (other == null) return this;
    return SafarPalette(
      paper: Color.lerp(paper, other.paper, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      faint: Color.lerp(faint, other.faint, t)!,
      line: Color.lerp(line, other.line, t)!,
      ember: Color.lerp(ember, other.ember, t)!,
      emberSoft: Color.lerp(emberSoft, other.emberSoft, t)!,
      jade: Color.lerp(jade, other.jade, t)!,
      jadeSoft: Color.lerp(jadeSoft, other.jadeSoft, t)!,
      rose: Color.lerp(rose, other.rose, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      preset: t < 0.5 ? preset : other.preset,
      isDark: t < 0.5 ? isDark : other.isDark,
      accentAlt: Color.lerp(accentAlt, other.accentAlt, t)!,
      glow: Color.lerp(glow, other.glow, t)!,
      glass: Color.lerp(glass, other.glass, t)!,
      glassRim: Color.lerp(glassRim, other.glassRim, t)!,
      gradientStart: Color.lerp(gradientStart, other.gradientStart, t)!,
      gradientEnd: Color.lerp(gradientEnd, other.gradientEnd, t)!,
    );
  }
}

extension SafarThemeContext on BuildContext {
  SafarPalette get safar => Theme.of(this).extension<SafarPalette>() ?? SafarPalette.light;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get texts => Theme.of(this).textTheme;
}

class SafarTheme {
  static ThemeData light([SafarThemePreset preset = SafarThemePreset.editorial]) =>
      _build(brightness: Brightness.light, palette: SafarPalette.forPreset(preset, Brightness.light));

  static ThemeData dark([SafarThemePreset preset = SafarThemePreset.editorial]) =>
      _build(brightness: Brightness.dark, palette: SafarPalette.forPreset(preset, Brightness.dark));

  static ThemeData build(SafarThemePreset preset, Brightness brightness) =>
      _build(brightness: brightness, palette: SafarPalette.forPreset(preset, brightness));

  static ThemeData _build({required Brightness brightness, required SafarPalette palette}) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: palette.ink,
      onPrimary: palette.surface,
      primaryContainer: palette.emberSoft,
      onPrimaryContainer: palette.ink,
      secondary: palette.ember,
      onSecondary: palette.surface,
      secondaryContainer: palette.emberSoft,
      onSecondaryContainer: palette.ink,
      tertiary: palette.jade,
      onTertiary: palette.surface,
      tertiaryContainer: palette.jadeSoft,
      onTertiaryContainer: palette.ink,
      error: palette.rose,
      onError: palette.surface,
      surface: palette.paper,
      onSurface: palette.ink,
      surfaceContainerHighest: palette.raised,
      surfaceContainerHigh: palette.raised,
      surfaceContainer: palette.surface,
      outline: palette.line,
      outlineVariant: palette.line,
      shadow: palette.shadow,
      scrim: palette.ink,
      inverseSurface: palette.ink,
      onInverseSurface: palette.surface,
      inversePrimary: palette.surface,
    );

    final text = _textTheme(palette);
    const stadium = StadiumBorder();
    final buttonRadius = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.paper,
      canvasColor: palette.paper,
      textTheme: text,
      extensions: [palette],
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.paper,
        foregroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: kSerif,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.35,
          color: palette.ink,
        ),
        iconTheme: IconThemeData(color: palette.ink, size: 22),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.ink,
          foregroundColor: palette.surface,
          disabledBackgroundColor: palette.line,
          disabledForegroundColor: palette.faint,
          minimumSize: const Size(44, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: buttonRadius,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.1),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.ink,
          side: BorderSide(color: palette.line),
          minimumSize: const Size(44, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: buttonRadius,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.ink,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: palette.ink, minimumSize: const Size(44, 44)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: palette.ink,
        foregroundColor: palette.surface,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.raised,
        hintStyle: TextStyle(color: palette.faint, fontSize: 14),
        labelStyle: TextStyle(color: palette.muted, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: field(palette.line),
        enabledBorder: field(palette.line),
        focusedBorder: field(palette.ember, 1.5),
        errorBorder: field(palette.rose),
        focusedErrorBorder: field(palette.rose, 1.5),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.surface,
        selectedColor: palette.emberSoft,
        disabledColor: palette.raised,
        checkmarkColor: palette.ember,
        side: BorderSide(color: palette.line),
        shape: stadium,
        labelStyle: TextStyle(color: palette.muted, fontSize: 12.5, fontWeight: FontWeight.w500),
        secondaryLabelStyle: TextStyle(color: palette.ink, fontSize: 12.5, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dividerTheme: DividerThemeData(color: palette.line, thickness: 1, space: 1),
      listTileTheme: ListTileThemeData(iconColor: palette.muted, textColor: palette.ink),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.emberSoft,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 21,
            color: states.contains(WidgetState.selected) ? palette.ember : palette.muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? palette.ink : palette.muted,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: palette.line,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.ink,
        contentTextStyle: TextStyle(color: palette.surface, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: palette.ember, linearTrackColor: palette.line),
      sliderTheme: SliderThemeData(
        activeTrackColor: palette.ink,
        inactiveTrackColor: palette.line,
        thumbColor: palette.ink,
        overlayColor: palette.ember.withValues(alpha: 0.12),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? palette.surface : palette.faint,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? palette.ink : palette.line,
        ),
      ),
    );
  }

  static TextTheme _textTheme(SafarPalette palette) {
    TextStyle serif(double size, double height, FontWeight weight) => TextStyle(
          fontFamily: kSerif,
          fontSize: size,
          height: height / size,
          fontWeight: weight,
          letterSpacing: -0.3,
          color: palette.ink,
        );

    return TextTheme(
      displayLarge: serif(38, 44, FontWeight.w500),
      displayMedium: serif(30, 36, FontWeight.w500),
      displaySmall: serif(25, 31, FontWeight.w500),
      headlineLarge: serif(23, 29, FontWeight.w600),
      headlineMedium: serif(20, 26, FontWeight.w600),
      headlineSmall: serif(18, 24, FontWeight.w600),
      titleLarge: serif(17, 22, FontWeight.w600),
      titleMedium: TextStyle(fontSize: 15.5, height: 22 / 15.5, fontWeight: FontWeight.w600, color: palette.ink, letterSpacing: -0.1),
      titleSmall: TextStyle(fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w600, color: palette.ink),
      bodyLarge: TextStyle(fontSize: 16, height: 1.5, color: palette.ink),
      bodyMedium: TextStyle(fontSize: 14, height: 21 / 14, color: palette.ink),
      bodySmall: TextStyle(fontSize: 12.5, height: 19 / 12.5, color: palette.muted),
      labelLarge: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.1),
      labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.02, color: palette.muted),
      labelSmall: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: 0.04, color: palette.faint),
    );
  }
}

// ---------------------------------------------------------------- theme mode

class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  @override
  ThemeMode build() {
    final saved = ref.read(prefsProvider).getString(_key);
    return ThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(prefsProvider).setString(_key, mode.name);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemePresetNotifier extends Notifier<SafarThemePreset> {
  static const _key = 'theme_preset';

  @override
  SafarThemePreset build() {
    final saved = ref.read(prefsProvider).getString(_key);
    return SafarThemePreset.values.firstWhere((p) => p.name == saved, orElse: () => SafarThemePreset.editorial);
  }

  Future<void> set(SafarThemePreset preset, {bool applyPreferredMode = false}) async {
    state = preset;
    await ref.read(prefsProvider).setString(_key, preset.name);
    if (applyPreferredMode) {
      await ref.read(themeModeProvider.notifier).set(preset.preferredMode);
    }
  }
}

final themePresetProvider = NotifierProvider<ThemePresetNotifier, SafarThemePreset>(ThemePresetNotifier.new);
