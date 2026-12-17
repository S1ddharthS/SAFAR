// Native Flutter + GLSL shader recreation of @designcodeio/threeui:
// - Real GPU fragment shaders (threeui_bg.frag, threeui_portal.frag) with crisp
//   CustomPainter fallbacks for frame-0 & headless tests
// - Sculpted 3D ThreeUI buttons: ThreeIgnitionButton, ThreeLiquidMetalButton,
//   ThreeGradientBeamButton, ThreeTactileButton, ThreeGlassButton
// - Frosted specular glass surfaces & floating dock
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'theme.dart';
import 'widgets.dart' show SafarCard;

// ----------------------------------------------------------------- shader loader

class _ThreeShaderCache {
  static Future<ui.FragmentProgram?>? _bgFuture;
  static Future<ui.FragmentProgram?>? _portalFuture;

  static Future<ui.FragmentProgram?> loadBg() =>
      _bgFuture ??= _safeLoad('shaders/threeui_bg.frag');

  static Future<ui.FragmentProgram?> loadPortal() =>
      _portalFuture ??= _safeLoad('shaders/threeui_portal.frag');

  static Future<ui.FragmentProgram?> _safeLoad(String asset) async {
    try {
      return await ui.FragmentProgram.fromAsset(asset);
    } catch (_) {
      return null;
    }
  }
}

/// Mixin providing smooth continuous elapsed-seconds animation when device
/// animations are enabled, cleanly pausing when [disableAnimations] is true.
mixin _ContinuousPhaseMixin<T extends StatefulWidget> on State<T>
    implements TickerProvider {
  Ticker? _ticker;
  double _time = 0.25;
  Duration? _lastElapsed;
  bool _animDisabled = true;

  double get phaseSeconds => _time;

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = context.safar.isClassic || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (disabled != _animDisabled) {
      _animDisabled = disabled;
      if (disabled) {
        _ticker?.stop();
        _ticker?.dispose();
        _ticker = null;
      } else {
        _startTicker();
      }
    }
  }

  void _startTicker() {
    if (_ticker != null || !mounted) return;
    _lastElapsed = null;
    _ticker = createTicker((elapsed) {
      final dt = _lastElapsed == null
          ? 0.016
          : ((elapsed - _lastElapsed!).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
      _lastElapsed = elapsed;
      if (mounted) {
        setState(() => _time += dt);
      }
    })
      ..start();
  }

  @override
  void dispose() {
    _ticker?.stop();
    _ticker?.dispose();
    super.dispose();
  }
}

// ----------------------------------------------------------------- backdrop

enum ThreeUiBackdropIntensity { subtle, rich }

/// Live shader-driven ThreeUI atmospheric background with pointer parallax.
class ThreeUiBackdrop extends StatefulWidget {
  const ThreeUiBackdrop({
    super.key,
    this.child,
    this.intensity = ThreeUiBackdropIntensity.subtle,
    this.presetOverride,
  });

  final Widget? child;
  final ThreeUiBackdropIntensity intensity;
  final SafarThemePreset? presetOverride;

  @override
  State<ThreeUiBackdrop> createState() => _ThreeUiBackdropState();
}

class _ThreeUiBackdropState extends State<ThreeUiBackdrop>
    with _ContinuousPhaseMixin {
  ui.FragmentProgram? _program;
  Offset _pointer = const Offset(0.5, 0.35);

  @override
  void initState() {
    super.initState();
    _ThreeShaderCache.loadBg().then((prog) {
      if (mounted && prog != null) setState(() => _program = prog);
    });
  }

  void _updatePointer(Offset local, Size size) {
    if (size.isEmpty) return;
    final next = Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
    if ((next - _pointer).distance > 0.01) {
      setState(() => _pointer = Offset.lerp(_pointer, next, 0.35)!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) return widget.child ?? const SizedBox.expand();
    final preset = widget.presetOverride ?? palette.preset;
    final inten = widget.intensity == ThreeUiBackdropIntensity.rich ? 1.0 : 0.78;

    final canvas = RepaintBoundary(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _program != null
              ? _ShaderBackdropPainter(
                  program: _program!,
                  time: phaseSeconds,
                  mode: preset.shaderMode,
                  pointer: _pointer,
                  palette: palette,
                  intensity: inten,
                )
              : _FallbackBackdropPainter(
                  time: phaseSeconds,
                  pointer: _pointer,
                  palette: palette,
                  preset: preset,
                  intensity: inten,
                ),
          size: Size.infinite,
        ),
      ),
    );

    if (widget.child == null) return Positioned.fill(child: canvas);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerHover: (e) => _updatePointer(e.localPosition, size),
          onPointerMove: (e) => _updatePointer(e.localPosition, size),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(child: canvas),
              widget.child!,
            ],
          ),
        );
      },
    );
  }
}

class _ShaderBackdropPainter extends CustomPainter {
  const _ShaderBackdropPainter({
    required this.program,
    required this.time,
    required this.mode,
    required this.pointer,
    required this.palette,
    required this.intensity,
  });

  final ui.FragmentProgram program;
  final double time;
  final double mode;
  final Offset pointer;
  final SafarPalette palette;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final s = program.fragmentShader();
    // u_size (0,1)
    s.setFloat(0, size.width);
    s.setFloat(1, size.height);
    // u_time (2), u_mode (3)
    s.setFloat(2, time);
    s.setFloat(3, mode);
    // u_pointer (4,5)
    s.setFloat(4, pointer.dx);
    s.setFloat(5, pointer.dy);
    // u_bg (6,7,8,9)
    s.setFloat(6, palette.paper.r);
    s.setFloat(7, palette.paper.g);
    s.setFloat(8, palette.paper.b);
    s.setFloat(9, palette.isDark ? 1.0 : 0.0);
    // u_a (10,11,12,13)
    s.setFloat(10, palette.ember.r);
    s.setFloat(11, palette.ember.g);
    s.setFloat(12, palette.ember.b);
    s.setFloat(13, intensity);
    // u_b (14,15,16,17)
    s.setFloat(14, palette.jade.r);
    s.setFloat(15, palette.jade.g);
    s.setFloat(16, palette.jade.b);
    s.setFloat(17, 1.0);

    canvas.drawRect(Offset.zero & size, Paint()..shader = s);
  }

  @override
  bool shouldRepaint(covariant _ShaderBackdropPainter old) =>
      old.time != time ||
      old.mode != mode ||
      old.pointer != pointer ||
      old.palette != palette ||
      old.intensity != intensity ||
      old.program != program;
}

class _FallbackBackdropPainter extends CustomPainter {
  const _FallbackBackdropPainter({
    required this.time,
    required this.pointer,
    required this.palette,
    required this.preset,
    required this.intensity,
  });

  final double time;
  final Offset pointer;
  final SafarPalette palette;
  final SafarThemePreset preset;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final drift = Offset((pointer.dx - 0.5) * 44, (pointer.dy - 0.5) * 44);

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.paper,
            Color.lerp(palette.paper, palette.raised, palette.isDark ? 0.65 : 0.42)!,
            palette.paper,
          ],
        ).createShader(rect),
    );

    void orb(Offset baseCenter, Color c, double rScale, double alpha) {
      final center = baseCenter + drift;
      final r = math.max(size.width, size.height) * rScale;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [c.withValues(alpha: alpha * intensity), c.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    orb(
      Offset(size.width * (0.18 + 0.06 * math.cos(time * 0.4)), size.height * 0.14),
      palette.glow,
      0.56,
      palette.isDark ? 0.34 : 0.22,
    );
    orb(
      Offset(size.width * 0.85, size.height * (0.82 + 0.06 * math.sin(time * 0.35))),
      palette.jade,
      0.52,
      palette.isDark ? 0.28 : 0.17,
    );

    // Sculpted layered curves across viewport
    final stroke = Paint()..style = PaintingStyle.stroke;
    for (int i = 0; i < 6; i++) {
      final frac = i / 5.0;
      final baseY = size.height * (0.2 + frac * 0.66);
      final path = Path()..moveTo(0, baseY);
      for (int s = 0; s <= 24; s++) {
        final x = (s / 24) * size.width;
        final wave = math.sin(s * 0.34 + i * 0.9 + time * 0.55) * (20 + i * 3);
        path.lineTo(x, baseY + wave);
      }
      stroke
        ..strokeWidth = 2.0 - frac * 0.6
        ..color = Color.lerp(palette.ember, palette.jade, frac)!
            .withValues(alpha: (palette.isDark ? 0.22 : 0.15) * intensity);
      canvas.drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _FallbackBackdropPainter old) =>
      old.time != time ||
      old.pointer != pointer ||
      old.palette != palette ||
      old.preset != preset ||
      old.intensity != intensity;
}

// ----------------------------------------------------------------- shared motion

class _ThreeButtonMotion extends StatefulWidget {
  const _ThreeButtonMotion({
    required this.onPressed,
    required this.borderRadius,
    required this.builder,
    this.onHoverChanged,
    this.onPressedPulse,
  });

  final VoidCallback? onPressed;
  final BorderRadius borderRadius;
  final Widget Function(BuildContext context, bool pressed, bool hovered) builder;
  final ValueChanged<bool>? onHoverChanged;
  final VoidCallback? onPressedPulse;

  @override
  State<_ThreeButtonMotion> createState() => _ThreeButtonMotionState();
}

class _ThreeButtonMotionState extends State<_ThreeButtonMotion> {
  bool _pressed = false;
  bool _hovered = false;

  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHoverChanged?.call(true);
      },
      onExit: (_) {
        setState(() {
          _hovered = false;
          _pressed = false;
        });
        widget.onHoverChanged?.call(false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
        onTap: _enabled
            ? () {
                widget.onPressedPulse?.call();
                widget.onPressed?.call();
              }
            : null,
        child: Semantics(
          button: true,
          enabled: _enabled,
          child: AnimatedScale(
            scale: _pressed ? 0.978 : (_hovered && _enabled ? 1.015 : 1.0),
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: widget.builder(context, _pressed, _hovered),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- 1. Ignition Portal CTA

/// ThreeUI IgnitionButton: machined brushed-metal outer bezel housing a live
/// starfield-warp portal GPU shader window.
class ThreeIgnitionButton extends StatefulWidget {
  const ThreeIgnitionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon = Icons.arrow_forward_rounded,
    this.loading = false,
    this.expand = true,
    this.height = 58,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final bool expand;
  final double height;

  @override
  State<ThreeIgnitionButton> createState() => _ThreeIgnitionButtonState();
}

class _ThreeIgnitionButtonState extends State<ThreeIgnitionButton>
    with _ContinuousPhaseMixin {
  ui.FragmentProgram? _program;
  bool _hovered = false;
  double _warp = 0.15;
  double _flash = 0.0;

  @override
  void initState() {
    super.initState();
    _ThreeShaderCache.loadPortal().then((prog) {
      if (mounted && prog != null) setState(() => _program = prog);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      return _classicButton(
        label: widget.label, icon: widget.icon, trailingIcon: widget.trailingIcon,
        onPressed: widget.onPressed, loading: widget.loading,
        expand: widget.expand, height: widget.height,
      );
    }
    final enabled = widget.onPressed != null && !widget.loading;
    final outerRadius = BorderRadius.circular(20);
    final innerRadius = BorderRadius.circular(14);
    final targetWarp = _hovered && enabled ? 0.95 : 0.18;
    _warp = _warp + (targetWarp - _warp) * 0.18;
    _flash *= 0.86;

    final btn = _ThreeButtonMotion(
      onPressed: enabled ? widget.onPressed : null,
      borderRadius: outerRadius,
      onHoverChanged: (h) => setState(() => _hovered = h),
      onPressedPulse: () => setState(() => _flash = 0.85),
      builder: (_, pressed, hovered) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: widget.height,
          padding: const EdgeInsets.all(5),
          transform: Matrix4.translationValues(0, pressed ? 2.0 : (hovered && enabled ? -1.5 : 0), 0),
          decoration: BoxDecoration(
            borderRadius: outerRadius,
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.0, 0.52, 1.0],
              colors: [Color(0xFF4C505C), Color(0xFF16181D), Color(0xFF2E323A)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 1.0),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 22,
                      offset: const Offset(0, 12),
                    ),
                    BoxShadow(
                      color: palette.glow.withValues(alpha: hovered ? 0.44 : 0.24),
                      blurRadius: hovered ? 32 : 20,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: innerRadius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _PortalButtonPainter(
                    program: _program,
                    time: phaseSeconds * (hovered ? 1.9 : 0.7),
                    warp: _warp,
                    flash: _flash,
                    core: const Color(0xFF0A0910),
                    glow: palette.ember,
                  ),
                ),
                // Inner top glass reflection & bottom shadow vignette
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: innerRadius,
                    border: Border.all(color: palette.glassRim.withValues(alpha: 0.35), width: 0.9),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: 0.14),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.32),
                      ],
                    ),
                  ),
                ),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _ButtonRow(
                      label: widget.label,
                      color: enabled ? const Color(0xFFFDF8F0) : const Color(0xFF8C8D96),
                      icon: widget.icon,
                      trailingIcon: widget.trailingIcon,
                      loading: widget.loading,
                      fontSize: 14.5,
                      letterSpacing: 0.4,
                      glowColor: palette.ember,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (widget.expand) return SizedBox(width: double.infinity, child: btn);
    return IntrinsicWidth(child: btn);
  }
}

class _PortalButtonPainter extends CustomPainter {
  const _PortalButtonPainter({
    required this.program,
    required this.time,
    required this.warp,
    required this.flash,
    required this.core,
    required this.glow,
  });

  final ui.FragmentProgram? program;
  final double time;
  final double warp;
  final double flash;
  final Color core;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (program != null) {
      final s = program!.fragmentShader();
      s.setFloat(0, size.width);
      s.setFloat(1, size.height);
      s.setFloat(2, time);
      s.setFloat(3, warp);
      s.setFloat(4, flash);
      s.setFloat(5, core.r);
      s.setFloat(6, core.g);
      s.setFloat(7, core.b);
      s.setFloat(8, 1.0);
      s.setFloat(9, glow.r);
      s.setFloat(10, glow.g);
      s.setFloat(11, glow.b);
      s.setFloat(12, 1.0);
      canvas.drawRect(Offset.zero & size, Paint()..shader = s);
      return;
    }

    // Crisp fallback when running before shader async decode or in tests
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = core);
    canvas.drawCircle(
      rect.center,
      size.width * 0.48,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glow.withValues(alpha: 0.36 + warp * 0.24),
            glow.withValues(alpha: 0.08),
            Colors.transparent,
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _PortalButtonPainter old) =>
      old.time != time ||
      old.warp != warp ||
      old.flash != flash ||
      old.glow != glow ||
      old.program != program;
}

// ----------------------------------------------------------------- 2. LiquidMetal CTA

/// ThreeUI LiquidMetalButton: flowing mercury chrome bezel wrapping a dark
/// obsidian core with specular highlight rim & layered shadow pool.
class ThreeLiquidMetalButton extends StatefulWidget {
  const ThreeLiquidMetalButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon = Icons.arrow_forward_rounded,
    this.loading = false,
    this.expand = true,
    this.height = 54,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final bool expand;
  final double height;

  @override
  State<ThreeLiquidMetalButton> createState() => _ThreeLiquidMetalButtonState();
}

class _ThreeLiquidMetalButtonState extends State<ThreeLiquidMetalButton>
    with _ContinuousPhaseMixin {
  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      return _classicButton(
        label: widget.label, icon: widget.icon, trailingIcon: widget.trailingIcon,
        onPressed: widget.onPressed, loading: widget.loading,
        expand: widget.expand, height: widget.height,
      );
    }
    final enabled = widget.onPressed != null && !widget.loading;
    final radius = BorderRadius.circular(999);

    final inner = _ThreeButtonMotion(
      onPressed: enabled ? widget.onPressed : null,
      borderRadius: radius,
      builder: (_, pressed, hovered) {
        final angle = phaseSeconds * (hovered ? 1.8 : 0.7);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: widget.height,
          padding: const EdgeInsets.all(2.6),
          transform: Matrix4.translationValues(0, pressed ? 1.5 : (hovered ? -1.5 : 0), 0),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: SweepGradient(
              transform: GradientRotation(angle),
              stops: const [0.0, 0.14, 0.28, 0.48, 0.64, 0.80, 1.0],
              colors: [
                const Color(0xFF1F222A),
                Colors.white.withValues(alpha: 0.96),
                palette.accentAlt,
                const Color(0xFF282C36),
                Colors.white.withValues(alpha: 0.85),
                palette.ember.withValues(alpha: 0.85),
                const Color(0xFF1F222A),
              ],
            ),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 20,
                      offset: const Offset(0, 12),
                    ),
                    BoxShadow(
                      color: palette.glow.withValues(alpha: hovered ? 0.36 : 0.18),
                      blurRadius: hovered ? 28 : 16,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.16, 0.6, 1.0],
                colors: pressed
                    ? [const Color(0xFF101216), const Color(0xFF0A0B0E), const Color(0xFF07080A), const Color(0xFF0D0E12)]
                    : [const Color(0xFF343844), const Color(0xFF191B22), const Color(0xFF0B0C10), const Color(0xFF14161D)],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 0.8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Center(
                child: _ButtonRow(
                  label: widget.label,
                  color: enabled ? const Color(0xFFF8F6F0) : const Color(0xFF7D808A),
                  icon: widget.icon,
                  trailingIcon: widget.trailingIcon,
                  loading: widget.loading,
                  fontSize: 14.5,
                  glowColor: palette.accentAlt,
                ),
              ),
            ),
          ),
        );
      },
    );

    if (widget.expand) return SizedBox(width: double.infinity, child: inner);
    return IntrinsicWidth(child: inner);
  }
}

// ----------------------------------------------------------------- 3. GradientBeam CTA

/// ThreeUI GradientBeamCta: high-contrast orbiting border beam enclosing a dark
/// dotted core with an illuminated lower radial bloom.
class ThreeGradientBeamButton extends StatefulWidget {
  const ThreeGradientBeamButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon = Icons.arrow_forward_rounded,
    this.loading = false,
    this.expand = false,
    this.height = 50,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final bool expand;
  final double height;

  @override
  State<ThreeGradientBeamButton> createState() => _ThreeGradientBeamButtonState();
}

class _ThreeGradientBeamButtonState extends State<ThreeGradientBeamButton>
    with _ContinuousPhaseMixin {
  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      return _classicButton(
        label: widget.label, icon: widget.icon, trailingIcon: widget.trailingIcon,
        onPressed: widget.onPressed, loading: widget.loading,
        expand: widget.expand, height: widget.height,
      );
    }
    final enabled = widget.onPressed != null && !widget.loading;
    final radius = BorderRadius.circular(999);

    final inner = _ThreeButtonMotion(
      onPressed: enabled ? widget.onPressed : null,
      borderRadius: radius,
      builder: (_, pressed, hovered) {
        final angle = phaseSeconds * (hovered ? 2.2 : 1.15);
        return Container(
          height: widget.height,
          padding: const EdgeInsets.all(1.6),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: enabled
                ? SweepGradient(
                    transform: GradientRotation(angle),
                    stops: const [0.0, 0.72, 0.88, 0.97, 1.0],
                    colors: [
                      palette.line.withValues(alpha: 0.35),
                      palette.line.withValues(alpha: 0.35),
                      palette.gradientStart,
                      Colors.white,
                      palette.gradientEnd.withValues(alpha: 0.4),
                    ],
                  )
                : null,
            color: enabled ? null : palette.line,
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: palette.glow.withValues(alpha: hovered ? 0.44 : 0.24),
                      blurRadius: hovered ? 26 : 16,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: enabled
                          ? [
                              Color.lerp(const Color(0xFF1F212A), palette.gradientStart, 0.14)!,
                              const Color(0xFF0A0B10),
                            ]
                          : [palette.raised, palette.raised],
                    ),
                  ),
                ),
                if (enabled)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _DotMatrixPainter(
                        offset: (phaseSeconds * 10) % 12,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                  ),
                if (enabled)
                  Positioned(
                    bottom: -widget.height * 0.38,
                    left: 16,
                    right: 16,
                    height: widget.height * 0.75,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            palette.ember.withValues(alpha: hovered ? 0.52 : 0.32),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Center(
                    child: _ButtonRow(
                      label: widget.label,
                      color: enabled ? Colors.white : palette.faint,
                      icon: widget.icon,
                      trailingIcon: widget.trailingIcon,
                      loading: widget.loading,
                      glowColor: palette.ember,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (widget.expand) return SizedBox(width: double.infinity, child: inner);
    return IntrinsicWidth(child: inner);
  }
}

/// Alias preserved for callers expecting [ThreeGradientPillButton].
typedef ThreeGradientPillButton = ThreeGradientBeamButton;

class _DotMatrixPainter extends CustomPainter {
  const _DotMatrixPainter({required this.offset, required this.color});
  final double offset;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const step = 10.0;
    for (double x = -step + offset; x < size.width + step; x += step) {
      for (double y = -step + offset; y < size.height + step; y += step) {
        canvas.drawCircle(Offset(x, y), 0.9, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotMatrixPainter old) =>
      old.offset != offset || old.color != color;
}

// ----------------------------------------------------------------- 4. 3D Tactile Launch CTA

/// ThreeUI LaunchButton / TactileButton: physical 3D extruded keycap with
/// recessed bezel, ambient bottom aura bloom, and inner top luminance.
class ThreeTactileButton extends StatelessWidget {
  const ThreeTactileButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon,
    this.loading = false,
    this.expand = true,
    this.accent,
    this.height = 54,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final bool expand;
  final Color? accent;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      return _classicButton(
        label: label, icon: icon, trailingIcon: trailingIcon,
        onPressed: onPressed, loading: loading,
        expand: expand, height: height,
      );
    }
    final enabled = onPressed != null && !loading;
    final fill = enabled ? (accent ?? palette.ember) : palette.line;
    final fg = enabled
        ? (fill == palette.ember
            ? palette.onEmber
            : fill.computeLuminance() > 0.36
                ? const Color(0xFF10110F)
                : Colors.white)
        : palette.faint;
    final topColor = Color.lerp(fill, Colors.white, palette.isDark ? 0.24 : 0.16)!;
    final bottomColor = Color.lerp(fill, Colors.black, 0.16)!;
    final lipColor = Color.lerp(fill, Colors.black, 0.45)!;
    final radius = BorderRadius.circular(18);

    final inner = _ThreeButtonMotion(
      onPressed: enabled ? onPressed : null,
      borderRadius: radius,
      builder: (_, pressed, hovered) {
        final lipHeight = pressed ? 1.5 : 4.5;
        final dy = pressed ? 3.0 : (hovered && enabled ? -1.0 : 0.0);
        return Container(
          height: height,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: enabled ? Colors.black.withValues(alpha: palette.isDark ? 0.45 : 0.08) : Colors.transparent,
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: fill.withValues(alpha: hovered ? 0.42 : 0.24),
                      blurRadius: hovered ? 26 : 16,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.only(bottom: lipHeight, top: math.max(0, dy)),
            decoration: BoxDecoration(
              borderRadius: radius,
              color: enabled ? lipColor : palette.line,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.35, 1.0],
                  colors: [topColor, fill, bottomColor],
                ),
                border: Border.all(
                  color: enabled ? Colors.white.withValues(alpha: 0.4) : palette.line,
                  width: 1.0,
                ),
              ),
              child: Stack(
                children: [
                  if (enabled)
                    Positioned(
                      top: 2,
                      left: 16,
                      right: 16,
                      height: 10,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.white.withValues(alpha: 0.26), Colors.transparent],
                          ),
                        ),
                      ),
                    ),
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _ButtonRow(
                        label: label,
                        color: fg,
                        icon: icon,
                        trailingIcon: trailingIcon,
                        loading: loading,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (expand) return SizedBox(width: double.infinity, child: inner);
    return IntrinsicWidth(child: inner);
  }
}

// ----------------------------------------------------------------- 5. Glassmorphism CTA

/// ThreeUI GlassmorphismCta: blurred frosted glass capsule with specular
/// sweeping beam & subtle rotating border glow.
class ThreeGlassButton extends StatefulWidget {
  const ThreeGlassButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon,
    this.spinningBorder = false,
    this.loading = false,
    this.expand = false,
    this.height = 46,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool spinningBorder;
  final bool loading;
  final bool expand;
  final double height;

  @override
  State<ThreeGlassButton> createState() => _ThreeGlassButtonState();
}

class _ThreeGlassButtonState extends State<ThreeGlassButton>
    with _ContinuousPhaseMixin {
  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      return _classicButton(
        label: widget.label, icon: widget.icon, trailingIcon: widget.trailingIcon,
        onPressed: widget.onPressed, loading: widget.loading,
        expand: widget.expand, height: widget.height, outlined: true
      );
    }
    final enabled = widget.onPressed != null && !widget.loading;
    final radius = BorderRadius.circular(999);

    final inner = _ThreeButtonMotion(
      onPressed: enabled ? widget.onPressed : null,
      borderRadius: radius,
      builder: (_, pressed, hovered) {
        final angle = phaseSeconds * (hovered ? 2.0 : 0.8);
        return Container(
          height: widget.height,
          padding: EdgeInsets.all(widget.spinningBorder ? 1.5 : 1.0),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: widget.spinningBorder && enabled
                ? SweepGradient(
                    transform: GradientRotation(angle),
                    colors: [
                      palette.line.withValues(alpha: 0.35),
                      palette.ember,
                      Colors.white.withValues(alpha: 0.9),
                      palette.jade,
                      palette.line.withValues(alpha: 0.35),
                    ],
                  )
                : null,
            border: widget.spinningBorder && enabled ? null : Border.all(color: palette.line),
            boxShadow: hovered && enabled
                ? [
                    BoxShadow(
                      color: palette.glow.withValues(alpha: palette.isDark ? 0.25 : 0.14),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      pressed ? palette.raised : palette.glass,
                      Color.lerp(palette.glass, palette.raised, 0.3)!,
                    ],
                  ),
                  border: Border.all(color: palette.glassRim.withValues(alpha: 0.45), width: 0.7),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Center(
                    child: _ButtonRow(
                      label: widget.label,
                      color: enabled ? palette.ink : palette.faint,
                      icon: widget.icon,
                      trailingIcon: widget.trailingIcon,
                      loading: widget.loading,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    if (widget.expand) return SizedBox(width: double.infinity, child: inner);
    return IntrinsicWidth(child: inner);
  }
}

Widget _classicButton({
  required String label,
  required IconData? icon,
  required IconData? trailingIcon,
  required VoidCallback? onPressed,
  required bool loading,
  required bool expand,
  required double height,
  bool outlined = false,
}) {
  final content = Builder(
    builder: (context) => _ButtonRow(
      label: label,
      icon: icon,
      trailingIcon: trailingIcon,
      loading: loading,
      color: DefaultTextStyle.of(context).style.color ?? context.safar.ink,
    ),
  );
  final action = loading ? null : onPressed;
  return SizedBox(
    width: expand ? double.infinity : null,
    height: height,
    child: outlined
        ? OutlinedButton(onPressed: action, child: content)
        : FilledButton(onPressed: action, child: content),
  );
}

class _ButtonRow extends StatelessWidget {
  const _ButtonRow({
    required this.label,
    required this.color,
    this.icon,
    this.trailingIcon,
    this.loading = false,
    this.fontSize = 14,
    this.letterSpacing = 0.15,
    this.glowColor,
  });

  final String label;
  final Color color;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool loading;
  final double fontSize;
  final double letterSpacing;
  final Color? glowColor;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2.2, color: color),
      );
    }
    final shadows = glowColor != null
        ? [Shadow(color: glowColor!.withValues(alpha: 0.55), blurRadius: 12)]
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              letterSpacing: letterSpacing,
              shadows: shadows,
            ),
          ),
        ),
        if (trailingIcon != null) ...[
          const SizedBox(width: 7),
          Icon(trailingIcon, size: 16, color: color.withValues(alpha: 0.92)),
        ],
      ],
    );
  }
}

// ----------------------------------------------------------------- glass surface

/// Specular glass panel with rim reflection & ambient depth glow.
class ThreeGlassCard extends StatelessWidget {
  const ThreeGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 22,
    this.onTap,
    this.enableBlur = false,
    this.glowBorder = false,
    this.accent,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final bool enableBlur;
  final bool glowBorder;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    if (palette.isClassic) {
      return SafarCard(
        padding: padding, radius: radius, onTap: onTap,
        borderColor: glowBorder ? accent ?? palette.ember : null,
        child: child,
      );
    }
    final br = BorderRadius.circular(radius);
    final borderColor = glowBorder
        ? (accent ?? palette.ember).withValues(alpha: palette.isDark ? 0.58 : 0.42)
        : (palette.isDark ? palette.glassRim.withValues(alpha: 0.25) : palette.line);

    Widget card = Container(
      decoration: BoxDecoration(
        borderRadius: br,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.glass,
            Color.lerp(palette.surface, palette.raised, palette.isDark ? 0.45 : 0.22)!
                .withValues(alpha: palette.isDark ? 0.82 : 0.90),
          ],
        ),
        border: Border.all(color: borderColor, width: glowBorder ? 1.25 : 1.0),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: palette.isDark ? 0.34 : 0.08),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
          if (glowBorder)
            BoxShadow(
              color: (accent ?? palette.glow).withValues(alpha: palette.isDark ? 0.24 : 0.12),
              blurRadius: 28,
              offset: const Offset(0, 6),
            ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: radius * 0.65,
            right: radius * 0.65,
            child: IgnorePointer(
              child: Container(
                height: 1.4,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      palette.glassRim.withValues(alpha: palette.isDark ? 0.65 : 0.95),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Material(
            color: Colors.transparent,
            borderRadius: br,
            child: InkWell(
              onTap: onTap,
              borderRadius: br,
              child: Padding(padding: padding, child: child),
            ),
          ),
        ],
      ),
    );

    if (enableBlur) {
      card = ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: card,
        ),
      );
    }
    return card;
  }
}

// ----------------------------------------------------------------- floating dock

class ThreeDockItem {
  const ThreeDockItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Floating frosted dock inspired by ThreeUI's AnimatedTopDock.
class ThreeFloatingDock extends StatelessWidget {
  const ThreeFloatingDock({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelected,
  });

  final List<ThreeDockItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, math.max(bottom, 10)),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  color: palette.glass,
                  border: Border.all(
                    color: palette.isDark ? palette.glassRim.withValues(alpha: 0.45) : palette.line,
                    width: 1.1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: palette.shadow.withValues(alpha: palette.isDark ? 0.5 : 0.14),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                    BoxShadow(
                      color: palette.glow.withValues(alpha: palette.isDark ? 0.14 : 0.06),
                      blurRadius: 24,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    for (int i = 0; i < items.length; i++)
                      Expanded(
                        child: _DockButton(
                          item: items[i],
                          selected: i == currentIndex,
                          onTap: () => onSelected(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ThreeDockItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      palette.ember.withValues(alpha: palette.isDark ? 0.34 : 0.2),
                      palette.jade.withValues(alpha: palette.isDark ? 0.2 : 0.1),
                    ],
                  )
                : null,
            border: selected
                ? Border.all(color: palette.ember.withValues(alpha: palette.isDark ? 0.55 : 0.32))
                : Border.all(color: Colors.transparent),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: selected ? 1.12 : 1.0,
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  selected ? item.selectedIcon : item.icon,
                  size: 20,
                  color: selected ? palette.ember : palette.muted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? palette.ink : palette.muted,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- theme badge

/// Compact interactive pill showing the active theme preset; opens Theme Studio on tap.
class ThreeThemePill extends StatelessWidget {
  const ThreeThemePill({super.key, required this.onTap, this.compact = false});

  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return ThreeGlassButton(
      label: compact ? palette.preset.title : palette.preset.title,
      icon: Icons.palette_outlined,
      spinningBorder: true,
      height: 38,
      onPressed: onTap,
    );
  }
}
