import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../app/desktop.dart';
import '../l10n/nutriscan_strings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// NutriScan AI launch animation with synchronized automatic first-launch
/// cinematic SFX and preloaded zero-lag 60fps rendering.
class NutriLaunchIntro extends StatefulWidget {
  const NutriLaunchIntro({
    super.key,
    required this.fullSequence,
    required this.onWelcomeTarget,
    required this.onFinished,
  });

  final bool fullSequence;
  final bool onWelcomeTarget;
  final VoidCallback onFinished;

  static const Duration fullDuration = Duration(milliseconds: 7800);
  static const Duration quickDuration = Duration(milliseconds: 1450);

  @override
  State<NutriLaunchIntro> createState() => _NutriLaunchIntroState();
}

class _NutriLaunchIntroState extends State<NutriLaunchIntro>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // NutriScan AI core brand & welcome-harmonized palette.
  static const _deepNavy = Color(0xFF0B162C);
  static const _nutritionTeal = Color(0xFF0E9F8E);
  static const _deepTeal = Color(0xFF085E57);
  static const _warmGold = Color(0xFFE6B35A);
  static const _richGold = Color(0xFFC98A32);
  static const _softCream = Color(0xFFF7F4F0);
  static const _freshLeaf = Color(0xFF2E9D67);
  static const _terracotta = Color(0xFFD96B43);
  static const _berryPlum = Color(0xFF8F2D56);
  static const _oceanTeal = Color(0xFF0C7C8C);

  static const _precacheAssets = <String>[
    'assets/img/runner.png',
    'assets/food/mango.webp',
    'assets/food/pomegranate.webp',
    'assets/food/spinach.webp',
    'assets/food/okra.webp',
    'assets/food/broccoli.webp',
    'assets/food/yellow-lentils.webp',
    'assets/food/chickpeas.webp',
    'assets/food/turmeric.webp',
    'assets/food/naan.webp',
    'assets/food/avocado.webp',
    'assets/food/almonds.webp',
    'assets/food/oats.webp',
    'assets/food/ginger-root.webp',
    'assets/food/yogurt.webp',
    'assets/food/egg.webp',
  ];

  // Cached widget tree fragments so 60Hz ticks do not reallocate Image widgets.
  static final Widget _runnerAsset = Image.asset(
    'assets/img/runner.png',
    fit: BoxFit.contain,
    gaplessPlayback: true,
  );

  static final AudioContext _introAudioContext = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.notification,
      audioFocus: AndroidAudioFocus.gainTransientMayDuck,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.ambient,
      options: const {},
    ),
  );

  late final AnimationController _controller;
  AudioPlayer? _sfxPlayer;
  bool _started = false;
  bool _completed = false;
  bool _reducedMotion = false;
  bool _sfxStarted = false;
  bool _audioReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: widget.fullSequence ? NutriLaunchIntro.fullDuration : NutriLaunchIntro.quickDuration,
    )
      ..addListener(_syncAudioCues)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _finish();
      });

    if (widget.fullSequence) {
      unawaited(_preloadAudio());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable && !_reducedMotion) {
      _reducedMotion = true;
      _controller.duration = const Duration(milliseconds: 360);
    }
    if (!_started) {
      _started = true;
      for (final path in _precacheAssets) {
        precacheImage(AssetImage(path), context).catchError((_) {});
      }
      _controller.forward();
      _syncAudioCues();
    }
  }

  Future<void> _preloadAudio() async {
    try {
      final sfx = AudioPlayer();
      await sfx.setAudioContext(_introAudioContext);
      await sfx.setReleaseMode(ReleaseMode.stop);
      await sfx.setVolume(0.78);
      await sfx.setSource(AssetSource('audio/nutriscan_sfx.mp3'));
      if (_completed || !mounted) {
        await sfx.dispose();
        return;
      }
      _sfxPlayer = sfx;
      _audioReady = true;
      _syncAudioCues();
    } catch (_) {
      // Gracefully skip audio on unsupported/test environments without blocking UI.
    }
  }

  void _syncAudioCues() {
    if (!widget.fullSequence || !_audioReady || _completed || _reducedMotion) return;

    if (!_sfxStarted && _controller.isAnimating) {
      _sfxStarted = true;
      final elapsedMs = (_controller.value * NutriLaunchIntro.fullDuration.inMilliseconds).round();
      if (elapsedMs > 25) {
        unawaited(
          _sfxPlayer?.seek(Duration(milliseconds: elapsedMs)).then((_) => _sfxPlayer?.resume()).catchError((_) {}),
        );
      } else {
        unawaited(_sfxPlayer?.resume().catchError((_) {}));
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_completed) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_controller.isAnimating) _controller.stop(canceled: false);
      // Stop SFX on backgrounding so resuming never replays audio.
      unawaited(_sfxPlayer?.stop().catchError((_) {}));
    } else if (state == AppLifecycleState.resumed) {
      if (!_controller.isAnimating && _controller.value < 1.0) {
        _controller.forward();
      }
    }
  }

  void _finish() {
    if (_completed) return;
    _completed = true;
    unawaited(_sfxPlayer?.stop().catchError((_) {}));
    if (mounted) widget.onFinished();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_syncAudioCues);
    _controller.dispose();
    final sfx = _sfxPlayer;
    _sfxPlayer = null;
    if (sfx != null) unawaited(sfx.dispose().catchError((_) {}));
    super.dispose();
  }

  _StagePalette _paletteAt(double t, Color welcomeBg) {
    if (!widget.fullSequence) {
      if (t < 0.48) {
        return const _StagePalette(
          bg: _berryPlum,
          ring: _warmGold,
          ringHighlight: _softCream,
          emblemTop: _softCream,
          emblemBottom: _warmGold,
          emblemDepth: _deepNavy,
          filledDisc: false,
        );
      }
      return _StagePalette(
        bg: Color.lerp(_deepNavy, welcomeBg, ((t - 0.74) / 0.26).clamp(0.0, 1.0))!,
        ring: _nutritionTeal,
        ringHighlight: _warmGold,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepTeal,
        filledDisc: false,
      );
    }

    if (t < 0.300) {
      return const _StagePalette(
        bg: _deepNavy,
        ring: _nutritionTeal,
        ringHighlight: _warmGold,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepTeal,
        filledDisc: false,
      );
    }
    if (t < 0.332) {
      return const _StagePalette(
        bg: _warmGold,
        ring: _deepTeal,
        ringHighlight: _softCream,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepNavy,
        filledDisc: true,
      );
    }
    if (t < 0.378) {
      return const _StagePalette(
        bg: _freshLeaf,
        ring: _softCream,
        ringHighlight: _warmGold,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepTeal,
        filledDisc: false,
      );
    }
    if (t < 0.415) {
      return const _StagePalette(
        bg: _deepNavy,
        ring: _nutritionTeal,
        ringHighlight: _warmGold,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepTeal,
        filledDisc: true,
      );
    }
    if (t < 0.452) {
      return const _StagePalette(
        bg: _terracotta,
        ring: _softCream,
        ringHighlight: _warmGold,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepNavy,
        filledDisc: false,
      );
    }
    if (t < 0.485) {
      return const _StagePalette(
        bg: _nutritionTeal,
        ring: _warmGold,
        ringHighlight: _softCream,
        emblemTop: _deepNavy,
        emblemBottom: _deepTeal,
        emblemDepth: _richGold,
        filledDisc: true,
      );
    }
    if (t < 0.585) {
      return const _StagePalette(
        bg: _berryPlum,
        ring: _warmGold,
        ringHighlight: _softCream,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepNavy,
        filledDisc: false,
      );
    }
    if (t < 0.612) {
      return const _StagePalette(
        bg: _freshLeaf,
        ring: _deepNavy,
        ringHighlight: _nutritionTeal,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepTeal,
        filledDisc: true,
      );
    }
    if (t < 0.635) {
      return const _StagePalette(
        bg: _softCream,
        ring: _nutritionTeal,
        ringHighlight: _warmGold,
        emblemTop: _deepNavy,
        emblemBottom: _deepTeal,
        emblemDepth: _warmGold,
        filledDisc: false,
      );
    }
    if (t < 0.655) {
      return const _StagePalette(
        bg: _oceanTeal,
        ring: _warmGold,
        ringHighlight: _softCream,
        emblemTop: _deepNavy,
        emblemBottom: _deepTeal,
        emblemDepth: _richGold,
        filledDisc: true,
      );
    }
    if (t < 0.668) {
      return const _StagePalette(
        bg: _warmGold,
        ring: _deepNavy,
        ringHighlight: _softCream,
        emblemTop: _deepNavy,
        emblemBottom: _deepTeal,
        emblemDepth: _richGold,
        filledDisc: false,
      );
    }
    if (t < 0.680) {
      return const _StagePalette(
        bg: _terracotta,
        ring: _deepTeal,
        ringHighlight: _warmGold,
        emblemTop: _softCream,
        emblemBottom: _warmGold,
        emblemDepth: _deepNavy,
        filledDisc: true,
      );
    }
    final blendToWelcome = t >= 0.875 ? ((t - 0.875) / 0.125).clamp(0.0, 1.0) : 0.0;
    return _StagePalette(
      bg: Color.lerp(_deepNavy, welcomeBg, Curves.easeInOut.transform(blendToWelcome))!,
      ring: _nutritionTeal,
      ringHighlight: _warmGold,
      emblemTop: _softCream,
      emblemBottom: _warmGold,
      emblemDepth: _deepTeal,
      filledDisc: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final welcomeBg = context.gc.bg;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value.clamp(0.0, 1.0);
        if (_reducedMotion) {
          final opacity = (1.0 - Curves.easeOut.transform(t)).clamp(0.0, 1.0);
          return IgnorePointer(
            ignoring: t > 0.4,
            child: Opacity(opacity: opacity, child: const ColoredBox(color: _deepNavy)),
          );
        }

        final fadeStart = widget.fullSequence ? 0.915 : 0.74;
        final bgOpacity = t <= fadeStart
            ? 1.0
            : (1.0 - Curves.easeOutCubic.transform(((t - fadeStart) / (1.0 - fadeStart)).clamp(0.0, 1.0)));

        final palette = _paletteAt(t, welcomeBg);

        return IgnorePointer(
          ignoring: !widget.fullSequence || t >= fadeStart + 0.03,
          child: RepaintBoundary(
            child: LayoutBuilder(
              builder: (context, box) {
                final viewport = box.biggest;
                final center = Offset(viewport.width * 0.5, viewport.height * 0.5);
                final ringDiameter = (viewport.width * 0.62).clamp(196.0, 316.0);

                final inFlipBand = widget.fullSequence && t >= 0.705 && t <= 0.875;
                final hideBaseRingForEnding = widget.fullSequence && t > 0.895;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: bgOpacity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: palette.bg),
                          if (palette.bg == _deepNavy || (widget.fullSequence && t >= 0.875))
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment.center,
                                  radius: 0.85,
                                  colors: [
                                    _nutritionTeal.withValues(
                                        alpha: t >= 0.875 ? 0.10 * (1 - ((t - 0.875) / 0.125)) : 0.22),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          if (!inFlipBand && !hideBaseRingForEnding)
                            CustomPaint(
                              painter: _PortalRingPainter(
                                center: center,
                                diameter: ringDiameter,
                                palette: palette,
                                shimmerAngle: t * math.pi * 4.5,
                                showEmblem: !widget.fullSequence
                                    ? t >= 0.48
                                    : (t < 0.300 || t >= 0.680),
                              ),
                            ),
                          if (widget.fullSequence) ...[
                            _ActOneTextChoreography(
                              progress: t,
                              center: center,
                              ringDiameter: ringDiameter,
                              viewport: viewport,
                            ),
                            _PopArtFoodCuts(
                              progress: t,
                              center: center,
                              ringDiameter: ringDiameter,
                            ),
                            if (inFlipBand)
                              _DiagonalFlipPlate(
                                progress: t,
                                ringDiameter: ringDiameter,
                                palette: palette,
                              ),
                          ] else
                            _QuickSubLaunchCaption(progress: t, center: center, ringDiameter: ringDiameter),
                        ],
                      ),
                    ),
                    _ReferenceRunnerLayer(
                      progress: t,
                      fullSequence: widget.fullSequence,
                      onWelcomeTarget: widget.onWelcomeTarget,
                      viewport: viewport,
                      center: center,
                      ringDiameter: ringDiameter,
                      safeTop: MediaQuery.paddingOf(context).top,
                      safeBottom: MediaQuery.paddingOf(context).bottom,
                      runnerChild: _runnerAsset,
                    ),
                    if (widget.fullSequence && t > 0.04 && t < 0.90)
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 12,
                        right: 16,
                        child: Opacity(
                          opacity: _band(t, 0.04, 0.08, 0.86, 0.90),
                          child: TextButton(
                            onPressed: _finish,
                            style: TextButton.styleFrom(
                              foregroundColor: _softCream,
                              backgroundColor: _deepNavy.withValues(alpha: 0.42),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(100),
                                side: BorderSide(color: _warmGold.withValues(alpha: 0.55)),
                              ),
                            ),
                            child: Text(
                              NsCopy.introSkip,
                              style: AppTheme.f(
                                10.5,
                                weight: FontWeight.w800,
                                letterSpacing: 1.4,
                                color: _softCream,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _StagePalette {
  const _StagePalette({
    required this.bg,
    required this.ring,
    required this.ringHighlight,
    required this.emblemTop,
    required this.emblemBottom,
    required this.emblemDepth,
    required this.filledDisc,
  });

  final Color bg;
  final Color ring;
  final Color ringHighlight;
  final Color emblemTop;
  final Color emblemBottom;
  final Color emblemDepth;
  final bool filledDisc;
}

double _band(double t, double inStart, double inEnd, double outStart, double outEnd) {
  if (t <= inStart || t >= outEnd) return 0.0;
  if (t < inEnd) return Curves.easeOutCubic.transform((t - inStart) / (inEnd - inStart));
  if (t > outStart) return 1.0 - Curves.easeInCubic.transform((t - outStart) / (outEnd - outStart));
  return 1.0;
}

/// Caches the origin-centered `"N"` path by radius so 60Hz repaints allocate zero Path objects.
class _NPathCache {
  static double? _cachedRadius;
  static Path? _cachedPath;

  static Path forRadius(double radius) {
    if (_cachedRadius == radius && _cachedPath != null) return _cachedPath!;
    final halfW = radius * 0.35;
    final halfH = radius * 0.44;
    final bar = radius * 0.185;
    final p = Path()
      ..addPolygon([
        Offset(-halfW, -halfH),
        Offset(-halfW + bar, -halfH),
        Offset(-halfW + bar, halfH),
        Offset(-halfW, halfH),
      ], true)
      ..addPolygon([
        Offset(halfW - bar, -halfH),
        Offset(halfW, -halfH),
        Offset(halfW, halfH),
        Offset(halfW - bar, halfH),
      ], true)
      ..addPolygon([
        Offset(-halfW, -halfH),
        Offset(-halfW + bar, -halfH),
        Offset(halfW, halfH),
        Offset(halfW - bar, halfH),
      ], true);
    _cachedRadius = radius;
    _cachedPath = p;
    return p;
  }
}

class _PortalRingPainter extends CustomPainter {
  const _PortalRingPainter({
    required this.center,
    required this.diameter,
    required this.palette,
    required this.shimmerAngle,
    required this.showEmblem,
  });

  final Offset center;
  final double diameter;
  final _StagePalette palette;
  final double shimmerAngle;
  final bool showEmblem;

  static final Paint _softShadowPaint = Paint()..color = const Color(0x3D000000);
  static final Paint _rimInnerPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = const Color(0x52FFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = diameter / 2;
    final strokeW = (diameter * 0.042).clamp(7.0, 12.0);
    final ringRect = Rect.fromCircle(center: center, radius: radius);

    // Lightweight GPU-friendly dimensional drop shadow (no per-frame Gaussian blur allocation)
    canvas.drawCircle(
      center.translate(4, 9),
      radius,
      _softShadowPaint
        ..style = palette.filledDisc ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = strokeW + 4,
    );

    if (palette.filledDisc) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.35),
            radius: 1.0,
            colors: [
              Color.lerp(palette.ring, palette.ringHighlight, 0.25)!,
              palette.ring,
              Color.lerp(palette.ring, Colors.black, 0.22)!,
            ],
          ).createShader(ringRect),
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = palette.ringHighlight.withValues(alpha: 0.55),
      );
    } else {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..shader = SweepGradient(
            transform: GradientRotation(shimmerAngle),
            colors: [
              palette.ring,
              palette.ringHighlight,
              palette.ring,
              Color.lerp(palette.ring, Colors.black, 0.28)!,
              palette.ringHighlight,
              palette.ring,
            ],
          ).createShader(ringRect),
      );
      canvas.drawCircle(center, radius - strokeW * 0.36, _rimInnerPaint);
    }

    if (showEmblem) {
      _paint3dNEmblem(canvas, center, radius, palette);
    }
  }

  @override
  bool shouldRepaint(_PortalRingPainter old) =>
      old.center != center ||
      old.diameter != diameter ||
      old.shimmerAngle != shimmerAngle ||
      old.palette.bg != palette.bg ||
      old.palette.ring != palette.ring ||
      old.palette.emblemTop != palette.emblemTop ||
      old.showEmblem != showEmblem;
}

void _paint3dNEmblem(Canvas canvas, Offset center, double radius, _StagePalette palette) {
  final nPath = _NPathCache.forRadius(radius);
  final halfW = radius * 0.35;
  final halfH = radius * 0.44;
  final localRect = Rect.fromLTRB(-halfW, -halfH, halfW, halfH);

  canvas.save();
  canvas.translate(center.dx, center.dy);

  // Soft cast shadow (dual translucent layers, zero heavy GPU blur)
  canvas.save();
  canvas.translate(7, 11);
  canvas.drawPath(nPath, Paint()..color = const Color(0x36000000));
  canvas.translate(-2, -2);
  canvas.drawPath(nPath, Paint()..color = const Color(0x45000000));
  canvas.restore();

  // 3D extruded bevel depth layers
  for (var step = 5; step >= 1; step--) {
    final ratio = step / 5.0;
    canvas.save();
    canvas.translate(step * 0.95, step * 1.4);
    canvas.drawPath(nPath, Paint()..color = Color.lerp(palette.emblemDepth, Colors.black, 0.25 * ratio)!);
    canvas.restore();
  }

  // Front glossy bevel face
  canvas.drawPath(
    nPath,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          palette.emblemTop,
          palette.emblemBottom,
          Color.lerp(palette.emblemBottom, palette.emblemDepth, 0.28)!,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(localRect),
  );

  // Specular top-left edge highlight
  canvas.drawPath(
    nPath,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xB8FFFFFF), Color(0x00FFFFFF)],
      ).createShader(localRect),
  );

  canvas.restore();
}

class _ActOneTextChoreography extends StatelessWidget {
  const _ActOneTextChoreography({
    required this.progress,
    required this.center,
    required this.ringDiameter,
    required this.viewport,
  });

  final double progress;
  final Offset center;
  final double ringDiameter;
  final Size viewport;

  static const _word1 = 'NUTRISCAN';
  static const _word2 = 'NUTRISCAN AI';

  @override
  Widget build(BuildContext context) {
    if (progress < 0.035 || progress > 0.302) return const SizedBox.shrink();

    final textTop = center.dy + ringDiameter * 0.24;
    final fontSize = (viewport.width * 0.088).clamp(24.0, 42.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (progress >= 0.035 && progress < 0.175)
          _BlockWipeWord(
            progress: progress,
            word: _word1,
            topY: textTop,
            fontSize: fontSize,
          ),
        if (progress >= 0.125 && progress < 0.235)
          CustomPaint(
            painter: _KineticOrbsPainter(
              progress: progress,
              center: center,
              ringDiameter: ringDiameter,
            ),
          ),
        if (progress >= 0.145 && progress <= 0.300)
          _FallingAssemblingWord(
            progress: progress,
            word: _word2,
            targetY: textTop,
            dropStartOffset: -(center.dy + 120),
            dropExitOffset: viewport.height * 0.45,
            fontSize: fontSize * 0.90,
          ),
        if (progress >= 0.260 && progress <= 0.300)
          CustomPaint(
            painter: _ExitSparksPainter(
              progress: ((progress - 0.260) / 0.040).clamp(0.0, 1.0),
              center: center,
              ringDiameter: ringDiameter,
            ),
          ),
      ],
    );
  }
}

class _BlockWipeWord extends StatelessWidget {
  const _BlockWipeWord({
    required this.progress,
    required this.word,
    required this.topY,
    required this.fontSize,
  });

  final double progress;
  final String word;
  final double topY;
  final double fontSize;

  static const _shadows = [
    Shadow(color: Color(0xAA000000), offset: Offset(2, 4), blurRadius: 6),
  ];

  @override
  Widget build(BuildContext context) {
    final barT = ((progress - 0.035) / 0.025).clamp(0.0, 1.0);
    final scatterT = ((progress - 0.135) / 0.040).clamp(0.0, 1.0);

    return Positioned(
      left: 20,
      right: 20,
      top: topY,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < word.length; i++) _buildCharTile(i, scatterT),
              ],
            ),
          ),
          if (progress < 0.075)
            Container(
              width: 140 * Curves.easeOut.transform(barT),
              height: 4,
              color: const Color(0xFFE6B35A),
            ),
        ],
      ),
    );
  }

  Widget _buildCharTile(int i, double scatterT) {
    final start = 0.048 + i * 0.0055;
    final enter = Curves.bounceOut.transform(((progress - start) / 0.045).clamp(0.0, 1.0));
    final blockHide = ((progress - (start + 0.028)) / 0.020).clamp(0.0, 1.0);
    final dropDy = scatterT * (38.0 + (i % 3) * 26.0);
    final dropRot = scatterT * (i.isEven ? -0.35 : 0.42);
    final riseDy = (1.0 - enter) * (32.0 + (i % 2) * 14.0);

    return Opacity(
      opacity: (enter > 0.02 ? 1.0 : 0.0) * (1.0 - scatterT),
      child: Transform.translate(
        offset: Offset(0, riseDy + dropDy),
        child: Transform.rotate(
          angle: dropRot,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                word[i],
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontSize: fontSize,
                  fontWeight: FontWeight.w900,
                  color: const Color(0xFFF7F4F0),
                  height: 1.0,
                  shadows: _shadows,
                ),
              ),
              if (blockHide < 0.98)
                Opacity(
                  opacity: 1.0 - blockHide,
                  child: Container(
                    width: fontSize * 0.72,
                    height: fontSize * 0.96,
                    color: const Color(0xFFE6B35A),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FallingAssemblingWord extends StatelessWidget {
  const _FallingAssemblingWord({
    required this.progress,
    required this.word,
    required this.targetY,
    required this.dropStartOffset,
    required this.dropExitOffset,
    required this.fontSize,
  });

  final double progress;
  final String word;
  final double targetY;
  final double dropStartOffset;
  final double dropExitOffset;
  final double fontSize;

  static const _shadows = [
    Shadow(color: Color(0xB8040A16), offset: Offset(2.5, 4.5), blurRadius: 7),
  ];

  @override
  Widget build(BuildContext context) {
    final chars = word.split('');
    return Positioned(
      left: 20,
      right: 20,
      top: targetY,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < chars.length; i++) _buildFallingLetter(chars[i], i, chars.length),
          ],
        ),
      ),
    );
  }

  Widget _buildFallingLetter(String ch, int i, int total) {
    if (ch == ' ') {
      return SizedBox(width: fontSize * 0.34);
    }

    final fallStart = 0.145 + i * 0.0045;
    const fallDur = 0.048;
    final fallT = ((progress - fallStart) / fallDur).clamp(0.0, 1.0);
    final fallCurve = Curves.bounceOut.transform(fallT);

    final initialRotZ = ((i % 5) - 2) * 0.24 + (i.isEven ? -0.18 : 0.18);
    final settleRotZ = initialRotZ * (1.0 - Curves.easeOutCubic.transform(fallT));
    final tumbleRotX = (1.0 - Curves.easeOutCubic.transform(fallT)) * (i.isEven ? 0.85 : -0.85);

    final exitStart = 0.244 + (total - 1 - i) * 0.0028;
    final exitT = Curves.easeInQuad.transform(((progress - exitStart) / 0.036).clamp(0.0, 1.0));
    final exitRotZ = exitT * ((i % 2 == 0 ? 1 : -1) * (0.45 + (i % 3) * 0.22));
    final exitRotX = exitT * 0.9;
    final exitDx = exitT * ((i - total / 2) * 14.0);

    final dy = dropStartOffset * (1.0 - fallCurve) + dropExitOffset * exitT;
    final visible = fallT > 0.01 && exitT < 0.99;

    final circlePop = (i == 0 || i == 4 || i == 10 || i == 11) && progress >= 0.185 && progress <= 0.235
        ? 1.0 - ((progress - 0.185) / 0.050).clamp(0.0, 1.0)
        : 0.0;

    final isAi = i >= 10;
    final letterColor = isAi ? const Color(0xFFE6B35A) : const Color(0xFFF7F4F0);

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0022)
      ..rotateX(tumbleRotX + exitRotX)
      ..rotateZ(settleRotZ + exitRotZ);

    return Opacity(
      opacity: visible ? (1.0 - exitT * 0.85) : 0.0,
      child: Transform.translate(
        offset: Offset(exitDx, dy),
        child: Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (circlePop > 0.05)
                Transform.scale(
                  scale: 1.0 + (1.0 - circlePop) * 0.9,
                  child: Container(
                    width: fontSize * 1.05,
                    height: fontSize * 1.05,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFE6B35A).withValues(alpha: circlePop * 0.9),
                        width: 2.2,
                      ),
                    ),
                  ),
                ),
              Text(
                ch,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontSize: fontSize,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                  color: letterColor,
                  height: 1.0,
                  shadows: _shadows,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KineticOrbsPainter extends CustomPainter {
  const _KineticOrbsPainter({
    required this.progress,
    required this.center,
    required this.ringDiameter,
  });

  final double progress;
  final Offset center;
  final double ringDiameter;

  @override
  void paint(Canvas canvas, Size size) {
    final local = ((progress - 0.125) / 0.110).clamp(0.0, 1.0);
    final alpha = _band(local, 0.0, 0.25, 0.72, 1.0);
    if (alpha <= 0.01) return;

    final r = ringDiameter * 0.5;
    final s = 0.7 + 0.3 * alpha;
    canvas.drawCircle(
      Offset(center.dx - r * 0.65, center.dy + r * 0.85 - local * 160),
      22 * s,
      Paint()..color = const Color(0xFF0E9F8E).withValues(alpha: 0.88 * alpha),
    );
    canvas.drawCircle(
      Offset(center.dx + r * 0.68, center.dy + r * 0.75 - local * 195),
      24 * s,
      Paint()..color = const Color(0xFFE6B35A).withValues(alpha: 0.88 * alpha),
    );
    canvas.drawCircle(
      Offset(center.dx - r * 0.12, center.dy - r * 0.05 - local * 80),
      34 * s,
      Paint()..color = const Color(0xFFF7F4F0).withValues(alpha: 0.38 * alpha),
    );
    canvas.drawCircle(
      Offset(center.dx + r * 0.45, center.dy - r * 0.82 - local * 45),
      11 * s,
      Paint()..color = const Color(0xFFE6B35A).withValues(alpha: 0.88 * alpha),
    );
    canvas.drawCircle(
      Offset(center.dx - r * 0.45, center.dy - r * 0.88 - local * 35),
      10 * s,
      Paint()..color = const Color(0xFFF7F4F0).withValues(alpha: 0.88 * alpha),
    );
  }

  @override
  bool shouldRepaint(_KineticOrbsPainter old) => old.progress != progress;
}

class _ExitSparksPainter extends CustomPainter {
  const _ExitSparksPainter({
    required this.progress,
    required this.center,
    required this.ringDiameter,
  });

  final double progress;
  final Offset center;
  final double ringDiameter;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = 1.0 - progress;
    for (var i = 0; i < 4; i++) {
      final x = center.dx + (i - 1.5) * (ringDiameter * 0.34);
      final y = center.dy + ringDiameter * 0.5 - progress * 220 - i * 24;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: 7, height: 22),
          const Radius.circular(4),
        ),
        Paint()
          ..color = (i.isEven ? const Color(0xFFE6B35A) : const Color(0xFFF7F4F0)).withValues(alpha: 0.88 * alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_ExitSparksPainter old) => old.progress != progress;
}

class _PopArtFoodCuts extends StatelessWidget {
  const _PopArtFoodCuts({
    required this.progress,
    required this.center,
    required this.ringDiameter,
  });

  final double progress;
  final Offset center;
  final double ringDiameter;

  @override
  Widget build(BuildContext context) {
    if (progress < 0.300 || progress >= 0.680) return const SizedBox.shrink();

    if (progress < 0.332) {
      final u = ((progress - 0.300) / 0.032).clamp(0.0, 1.0);
      return _framedCut(
        assets: const ['assets/food/mango.webp', 'assets/food/pomegranate.webp'],
        u: u,
        title: NsCopy.introFoodFruitsTitle,
        badgeColor: const Color(0xFF0B162C),
        slideFrom: const Offset(-48, 22),
        spin: -0.14,
      );
    }
    if (progress < 0.378) {
      final u = ((progress - 0.332) / 0.046).clamp(0.0, 1.0);
      return _framedCut(
        assets: const ['assets/food/spinach.webp', 'assets/food/okra.webp', 'assets/food/broccoli.webp'],
        u: u,
        title: NsCopy.introFoodGreensTitle,
        badgeColor: const Color(0xFF0B162C),
        slideFrom: const Offset(50, 14),
        spin: 0.12,
      );
    }
    if (progress < 0.415) {
      final u = ((progress - 0.378) / 0.037).clamp(0.0, 1.0);
      return _framedCut(
        assets: const ['assets/food/yellow-lentils.webp', 'assets/food/chickpeas.webp', 'assets/food/turmeric.webp'],
        u: u,
        title: NsCopy.introFoodStaplesTitle,
        badgeColor: const Color(0xFF085E57),
        slideFrom: const Offset(0, -46),
        spin: 0.18,
      );
    }
    if (progress < 0.452) {
      final u = ((progress - 0.415) / 0.037).clamp(0.0, 1.0);
      return _ScannerPopCut(u: u, center: center, ringDiameter: ringDiameter);
    }
    if (progress < 0.485) {
      final u = ((progress - 0.452) / 0.033).clamp(0.0, 1.0);
      return _MacroBurstCut(u: u, center: center, ringDiameter: ringDiameter);
    }
    if (progress < 0.585) {
      return const SizedBox.shrink();
    }
    if (progress < 0.612) {
      final u = ((progress - 0.585) / 0.027).clamp(0.0, 1.0);
      return _framedCut(
        assets: const ['assets/food/almonds.webp', 'assets/food/oats.webp'],
        u: u,
        title: NsCopy.introKitchenTitle,
        badgeColor: const Color(0xFF0B162C),
        slideFrom: const Offset(-42, -24),
        spin: -0.18,
      );
    }
    if (progress < 0.635) {
      final u = ((progress - 0.612) / 0.023).clamp(0.0, 1.0);
      return _framedCut(
        assets: const ['assets/food/ginger-root.webp', 'assets/food/yogurt.webp'],
        u: u,
        title: NsCopy.introKitchenTag,
        badgeColor: const Color(0xFF0B162C),
        slideFrom: const Offset(44, 24),
        spin: 0.14,
      );
    }
    if (progress < 0.655) {
      final u = ((progress - 0.635) / 0.020).clamp(0.0, 1.0);
      return _framedCut(
        assets: const ['assets/food/egg.webp', 'assets/food/avocado.webp'],
        u: u,
        title: NsCopy.introFitnessTitle,
        badgeColor: const Color(0xFF0B162C),
        slideFrom: const Offset(0, 46),
        spin: -0.10,
      );
    }
    final u = ((progress - 0.655) / 0.025).clamp(0.0, 1.0);
    return Positioned(
      left: center.dx - ringDiameter * 0.55,
      top: center.dy - ringDiameter * 0.55,
      width: ringDiameter * 1.1,
      height: ringDiameter * 1.1,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Transform.scale(
            scale: 0.72 + 0.34 * Curves.easeOutBack.transform(u),
            child: SizedBox(
              width: ringDiameter * 0.72,
              height: 46,
              child: CustomPaint(painter: _PopPulsePainter(u: u)),
            ),
          ),
          const SizedBox(height: 16),
          const _PopLabelChip(text: NsCopy.introFitnessTitle, bg: Color(0xFF0B162C)),
        ],
      ),
    );
  }

  Widget _framedCut({
    required List<String> assets,
    required double u,
    required String title,
    required Color badgeColor,
    required Offset slideFrom,
    required double spin,
  }) {
    final pop = Curves.easeOutBack.transform((u / 0.58).clamp(0.0, 1.0));
    final dx = slideFrom.dx * (1.0 - pop);
    final dy = slideFrom.dy * (1.0 - pop);
    final angle = spin * (1.0 - pop);
    final itemSize = assets.length == 2 ? ringDiameter * 0.40 : ringDiameter * 0.30;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: center.dx - ringDiameter * 0.60,
          top: center.dy - ringDiameter * 0.60,
          width: ringDiameter * 1.20,
          height: ringDiameter * 1.20,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015)
              ..translateByDouble(dx, dy, 0, 1)
              ..rotateY((1.0 - pop) * 0.35)
              ..rotateZ(angle),
            child: Transform.scale(
              scale: 0.66 + 0.36 * pop,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < assets.length; i++)
                    Transform.translate(
                      offset: Offset(
                        (i - (assets.length - 1) / 2) * (1.0 - u) * 14.0,
                        (i.isOdd ? -14.0 : 12.0) * (1.0 - u),
                      ),
                      child: Transform.scale(
                        scale: i.isOdd ? 1.08 : 0.94,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: i.isOdd ? 0.34 : 0.22),
                                offset: Offset(i.isOdd ? 4 : 2, i.isOdd ? 10 : 6),
                                blurRadius: i.isOdd ? 14 : 8,
                              ),
                            ],
                          ),
                          child: Image.asset(
                            assets[i],
                            width: itemSize,
                            height: itemSize,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          top: center.dy + ringDiameter * 0.58,
          child: Center(
            child: Transform.scale(
              scale: 0.85 + 0.15 * pop,
              child: _PopLabelChip(text: title, bg: badgeColor),
            ),
          ),
        ),
      ],
    );
  }
}

class _ScannerPopCut extends StatelessWidget {
  const _ScannerPopCut({
    required this.u,
    required this.center,
    required this.ringDiameter,
  });

  final double u;
  final Offset center;
  final double ringDiameter;

  @override
  Widget build(BuildContext context) {
    final pop = Curves.easeOutBack.transform((u / 0.45).clamp(0.0, 1.0));
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: center.dx - ringDiameter * 0.44,
          top: center.dy - ringDiameter * 0.44,
          width: ringDiameter * 0.88,
          height: ringDiameter * 0.88,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: 0.72 + 0.30 * pop,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset('assets/food/naan.webp', width: ringDiameter * 0.34, fit: BoxFit.contain, gaplessPlayback: true),
                    Image.asset('assets/food/yellow-lentils.webp', width: ringDiameter * 0.34, fit: BoxFit.contain, gaplessPlayback: true),
                  ],
                ),
              ),
              CustomPaint(
                size: Size(ringDiameter * 0.88, ringDiameter * 0.88),
                painter: _PopScanPainter(u: u),
              ),
            ],
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          top: center.dy + ringDiameter * 0.58,
          child: const Center(
            child: _PopLabelChip(text: NsCopy.introScannerTitle, bg: Color(0xFF0B162C)),
          ),
        ),
      ],
    );
  }
}

class _PopScanPainter extends CustomPainter {
  const _PopScanPainter({required this.u});

  final double u;

  static final Paint _cornerPaint = Paint()
    ..color = const Color(0xFFF7F4F0)
    ..strokeWidth = 3.5
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  static final Paint _beamPaint = Paint()
    ..color = const Color(0xFFF7F4F0)
    ..strokeWidth = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    const c = 22.0;
    final r = Rect.fromLTWH(8, 8, size.width - 16, size.height - 16);
    void corner(Offset o, double dx, double dy) {
      canvas.drawLine(o, o.translate(dx * c, 0), _cornerPaint);
      canvas.drawLine(o, o.translate(0, dy * c), _cornerPaint);
    }

    corner(r.topLeft, 1, 1);
    corner(r.topRight, -1, 1);
    corner(r.bottomLeft, 1, -1);
    corner(r.bottomRight, -1, -1);

    final y = r.top + r.height * Curves.easeInOut.transform(u);
    final trail = Rect.fromLTRB(r.left, y - 16, r.right, y + 2);
    canvas.drawRect(
      trail,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0x73E6B35A)],
        ).createShader(trail),
    );
    canvas.drawLine(Offset(r.left, y), Offset(r.right, y), _beamPaint);
  }

  @override
  bool shouldRepaint(_PopScanPainter old) => old.u != u;
}

class _MacroBurstCut extends StatelessWidget {
  const _MacroBurstCut({
    required this.u,
    required this.center,
    required this.ringDiameter,
  });

  final double u;
  final Offset center;
  final double ringDiameter;

  @override
  Widget build(BuildContext context) {
    final pop = Curves.easeOutBack.transform((u / 0.55).clamp(0.0, 1.0));
    const pills = [
      NsCopy.introMacroKcal,
      NsCopy.introMacroProtein,
      NsCopy.introMacroCarbs,
      NsCopy.introMacroFiber,
    ];
    return Positioned(
      left: center.dx - ringDiameter * 0.52,
      top: center.dy - ringDiameter * 0.34,
      width: ringDiameter * 1.04,
      child: Transform.scale(
        scale: 0.72 + 0.30 * pop,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final p in pills) _PopLabelChip(text: p, bg: const Color(0xFF0B162C)),
          ],
        ),
      ),
    );
  }
}

class _PopPulsePainter extends CustomPainter {
  const _PopPulsePainter({required this.u});

  final double u;

  static final Paint _pulsePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = const Color(0xFFF7F4F0);

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * 0.55;
    final w = size.width;
    final path = Path()
      ..moveTo(0, y)
      ..lineTo(w * 0.25, y)
      ..lineTo(w * 0.36, y - 14)
      ..lineTo(w * 0.48, y + 14)
      ..lineTo(w * 0.60, y - 18)
      ..lineTo(w * 0.72, y + 8)
      ..lineTo(w * 0.80, y)
      ..lineTo(w, y);

    canvas.drawPath(path, _pulsePaint);
  }

  @override
  bool shouldRepaint(_PopPulsePainter old) => old.u != u;
}

class _PopLabelChip extends StatelessWidget {
  const _PopLabelChip({required this.text, required this.bg});

  final String text;
  final Color bg;

  static const _style = TextStyle(
    fontFamily: 'Archivo',
    fontSize: 12,
    fontWeight: FontWeight.w900,
    letterSpacing: 1.3,
    color: Color(0xFFF7F4F0),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x47000000),
            offset: Offset(0, 4),
            blurRadius: 10,
          ),
        ],
      ),
      child: Text(text, style: _style),
    );
  }
}

class _DiagonalFlipPlate extends StatelessWidget {
  const _DiagonalFlipPlate({
    required this.progress,
    required this.ringDiameter,
    required this.palette,
  });

  final double progress;
  final double ringDiameter;
  final _StagePalette palette;

  static final BoxDecoration _plateDecoration = BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF14B09E), Color(0xFF085E57)],
    ),
    border: Border.all(color: const Color(0xFFE6B35A), width: 2.2),
    boxShadow: const [
      BoxShadow(
        color: Color(0x7A000000),
        offset: Offset(4, 12),
        blurRadius: 20,
      ),
    ],
  );

  static const _plateTextStyle = TextStyle(
    fontFamily: 'Archivo',
    fontSize: 38,
    fontWeight: FontWeight.w900,
    letterSpacing: 1.2,
    color: Color(0xFFF7F4F0),
    height: 1.0,
    shadows: [
      Shadow(color: Color(0x88041A18), offset: Offset(0, 3), blurRadius: 6),
    ],
  );

  @override
  Widget build(BuildContext context) {
    late final bool showPlate;
    late final double rotY;
    late final double rotZ;

    if (progress < 0.760) {
      final f = ((progress - 0.705) / 0.055).clamp(0.0, 1.0);
      if (f < 0.5) {
        showPlate = false;
        final k = Curves.easeInCubic.transform(f * 2);
        rotY = k * (math.pi / 2);
        rotZ = -0.36 * k;
      } else {
        showPlate = true;
        final k = Curves.easeOutCubic.transform((f - 0.5) * 2);
        rotY = (1.0 - k) * (-math.pi / 2);
        rotZ = -0.36 * (1.0 - k);
      }
    } else if (progress < 0.825) {
      showPlate = true;
      rotY = 0.0;
      rotZ = 0.0;
    } else {
      final f = ((progress - 0.825) / 0.050).clamp(0.0, 1.0);
      if (f < 0.5) {
        showPlate = true;
        final k = Curves.easeInCubic.transform(f * 2);
        rotY = k * (math.pi / 2);
        rotZ = 0.34 * k;
      } else {
        showPlate = false;
        final k = Curves.easeOutCubic.transform((f - 0.5) * 2);
        rotY = (1.0 - k) * (-math.pi / 2);
        rotZ = 0.34 * (1.0 - k);
      }
    }

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0018)
      ..rotateZ(rotZ)
      ..rotateY(rotY);

    return Center(
      child: Transform(
        alignment: Alignment.center,
        transform: matrix,
        child: showPlate
            ? Container(
                width: ringDiameter * 1.18,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                decoration: _plateDecoration,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(NsCopy.introBrandFull, style: _plateTextStyle),
                ),
              )
            : SizedBox(
                width: ringDiameter,
                height: ringDiameter,
                child: CustomPaint(
                  painter: _PortalRingPainter(
                    center: Offset(ringDiameter / 2, ringDiameter / 2),
                    diameter: ringDiameter,
                    palette: palette,
                    shimmerAngle: progress * math.pi * 4.5,
                    showEmblem: true,
                  ),
                ),
              ),
      ),
    );
  }
}

class _QuickSubLaunchCaption extends StatelessWidget {
  const _QuickSubLaunchCaption({
    required this.progress,
    required this.center,
    required this.ringDiameter,
  });

  final double progress;
  final Offset center;
  final double ringDiameter;

  static final BoxDecoration _badgeDeco = BoxDecoration(
    color: const Color(0xFF0E9F8E),
    border: Border.all(color: const Color(0xFFE6B35A), width: 1.5),
  );

  static const _badgeStyle = TextStyle(
    fontFamily: 'Archivo',
    fontSize: 18,
    fontWeight: FontWeight.w900,
    letterSpacing: 1.4,
    color: Color(0xFFF7F4F0),
  );

  @override
  Widget build(BuildContext context) {
    if (progress < 0.48) return const SizedBox.shrink();
    final enter = Curves.easeOutBack.transform(((progress - 0.48) / 0.24).clamp(0.0, 1.0));
    return Positioned(
      left: 24,
      right: 24,
      top: center.dy + ringDiameter * 0.56,
      child: Center(
        child: Transform.scale(
          scale: 0.85 + 0.15 * enter,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: _badgeDeco,
            child: const Text(NsCopy.introBrandFull, style: _badgeStyle),
          ),
        ),
      ),
    );
  }
}

class _ReferenceRunnerLayer extends StatelessWidget {
  const _ReferenceRunnerLayer({
    required this.progress,
    required this.fullSequence,
    required this.onWelcomeTarget,
    required this.viewport,
    required this.center,
    required this.ringDiameter,
    required this.safeTop,
    required this.safeBottom,
    required this.runnerChild,
  });

  final double progress;
  final bool fullSequence;
  final bool onWelcomeTarget;
  final Size viewport;
  final Offset center;
  final double ringDiameter;
  final double safeTop;
  final double safeBottom;
  final Widget runnerChild;

  Offset _welcomeTargetCenter(double targetHeight) {
    if (!onWelcomeTarget) {
      return Offset(viewport.width * 0.5, viewport.height * 0.44);
    }
    final wide = DesktopScope.wideFor(viewport.width);
    if (wide) {
      final boxW = math.min(1080.0, viewport.width - 64);
      final boxH = math.min(660.0, viewport.height - 48);
      final leftColW = boxW * (5 / 11);
      final leftOriginX = (viewport.width - boxW) / 2;
      final topOriginY = (viewport.height - boxH) / 2;
      return Offset(
        leftOriginX + 44 + (leftColW - 68) * 0.28,
        topOriginY + boxH * 0.29,
      );
    }
    final contentTop = safeTop + 52.0 + 20.0;
    final contentBottom = viewport.height - safeBottom - 86.0 - 20.0;
    final availableH = math.max(360.0, contentBottom - contentTop);
    const estimatedWelcomeColH = 590.0;
    final colTop = contentTop + math.max(0.0, (availableH - estimatedWelcomeColH) / 2);
    return Offset(viewport.width * 0.5, colTop + targetHeight / 2);
  }

  @override
  Widget build(BuildContext context) {
    final wide = DesktopScope.wideFor(viewport.width);
    final welcomeHeight = onWelcomeTarget ? (wide ? 170.0 : 196.0) : 186.0;

    if (!fullSequence) {
      final move = Curves.easeOutCubic.transform((progress / 0.72).clamp(0.0, 1.0));
      final flip = progress < 0.48
          ? Curves.easeInOutCubic.transform((progress / 0.46).clamp(0.0, 1.0)) * (math.pi * 2)
          : math.pi * 2;
      final arcY = -math.sin((progress / 0.48).clamp(0.0, 1.0) * math.pi) * (ringDiameter * 0.34);
      final target = _welcomeTargetCenter(welcomeHeight);
      final start = Offset(center.dx - viewport.width * 0.42, center.dy + 20);
      final pos = Offset.lerp(start, target, move)! + Offset(0, arcY);
      final fadeOut = progress <= 0.76
          ? 1.0
          : 1.0 - Curves.easeOut.transform(((progress - 0.76) / 0.24).clamp(0.0, 1.0));
      final goldWeight = (1.0 - ((progress - 0.48) / 0.26).clamp(0.0, 1.0));

      return _runnerWithDepth(
        pos: pos,
        groundY: target.dy + welcomeHeight * 0.46,
        size: welcomeHeight * (0.95 + 0.05 * move),
        angle: flip,
        opacity: fadeOut,
        metallicWeight: goldWeight,
        impactBurst: 0.0,
        trailShift: (1.0 - move) * 28.0,
      );
    }

    if (progress >= 0.485 && progress < 0.585) {
      final u = ((progress - 0.485) / 0.100).clamp(0.0, 1.0);
      final runnerSize = ringDiameter * 1.12;
      final groundY = center.dy + runnerSize * 0.44;
      late final Offset pos;
      late final double angle;
      late final double scaleY;
      var impact = 0.0;
      var trail = 0.0;

      if (u < 0.28) {
        final k = Curves.easeOutCubic.transform(u / 0.28);
        pos = Offset(
          center.dx - viewport.width * 0.44 * (1.0 - k),
          center.dy + 14 - math.sin(k * math.pi * 2).abs() * 14,
        );
        angle = 0.08 * (1.0 - k);
        scaleY = 1.0;
        trail = 24.0 * (1.0 - k * 0.5);
      } else if (u < 0.78) {
        final k = (u - 0.28) / 0.50;
        pos = Offset(
          center.dx + math.sin(k * math.pi) * 16,
          center.dy + 14 - math.sin(k * math.pi) * (ringDiameter * 0.48),
        );
        angle = Curves.easeInOutCubic.transform(k) * (math.pi * 2);
        scaleY = 1.0;
        trail = math.sin(k * math.pi) * 20.0;
      } else {
        final k = (u - 0.78) / 0.22;
        final rebound = Curves.elasticOut.transform(k);
        pos = Offset(center.dx, center.dy + 22 * (1.0 - rebound * 0.4));
        angle = math.pi * 2 + 0.06 * (1.0 - rebound);
        scaleY = 0.86 + 0.14 * rebound;
        impact = (1.0 - k).clamp(0.0, 1.0);
      }

      return _runnerWithDepth(
        pos: pos,
        groundY: groundY,
        size: runnerSize,
        angle: angle,
        scaleY: scaleY,
        opacity: 1.0,
        metallicWeight: 0.92,
        impactBurst: impact,
        trailShift: trail,
      );
    }

    if (progress >= 0.875) {
      final u = ((progress - 0.875) / 0.125).clamp(0.0, 1.0);
      final move = Curves.easeOutCubic.transform((u / 0.76).clamp(0.0, 1.0));
      final target = _welcomeTargetCenter(welcomeHeight);
      final start = Offset(center.dx - viewport.width * 0.24, center.dy + 18);
      final strideLift = (1.0 - move) * math.sin(u * math.pi * 3).abs() * -12.0;
      final pos = Offset.lerp(start, target, move)! + Offset(0, strideLift);
      final size = ringDiameter * 0.76 + (welcomeHeight - ringDiameter * 0.76) * move;
      final fadeOut = u <= 0.72
          ? 1.0
          : 1.0 - Curves.easeOut.transform(((u - 0.72) / 0.28).clamp(0.0, 1.0));
      final fadeIn = Curves.easeOut.transform((u / 0.22).clamp(0.0, 1.0));

      return _runnerWithDepth(
        pos: pos,
        groundY: target.dy + welcomeHeight * 0.46,
        size: size,
        angle: (1.0 - move) * 0.08,
        opacity: fadeIn * fadeOut,
        metallicWeight: 0.60 * (1.0 - move),
        impactBurst: 0.0,
        trailShift: (1.0 - move) * 18.0,
      );
    }

    return const SizedBox.shrink();
  }

  Widget _runnerWithDepth({
    required Offset pos,
    required double groundY,
    required double size,
    required double angle,
    required double opacity,
    required double metallicWeight,
    required double impactBurst,
    required double trailShift,
    double scaleY = 1.0,
  }) {
    final heightAboveGround = math.max(0.0, groundY - (pos.dy + size * 0.36));
    final shadowScale = (1.0 - heightAboveGround / 260.0).clamp(0.38, 1.0);
    final shadowW = size * 0.56 * shadowScale;

    Widget buildRunnerImage(double weight) {
      final sized = SizedBox(height: size, child: runnerChild);
      if (weight <= 0.05) return sized;
      return ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (rect) => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFFF7F4F0).withValues(alpha: 0.88 * weight),
            const Color(0xFFE6B35A).withValues(alpha: 0.75 * weight),
            const Color(0xFF0E9F8E).withValues(alpha: 0.55 * weight),
            const Color(0xFFF7F4F0).withValues(alpha: 0.72 * weight),
          ],
          stops: const [0.0, 0.38, 0.72, 1.0],
        ).createShader(rect),
        child: sized,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: pos.dx - shadowW * 0.5,
          top: groundY - 6,
          width: shadowW,
          height: 14,
          child: Opacity(
            opacity: (opacity * 0.42 * shadowScale).clamp(0.0, 1.0),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(100),
                color: const Color(0x99000000),
              ),
            ),
          ),
        ),
        if (impactBurst > 0.02)
          CustomPaint(
            painter: _LandingImpactPainter(
              center: Offset(pos.dx, groundY),
              ringDiameter: ringDiameter,
              burst: impactBurst,
            ),
          ),
        // Lightweight single-pass ColorFiltered echo trail (avoids second ShaderMask saveLayer)
        if (trailShift > 1.5)
          Positioned(
            left: pos.dx - size * 0.5 - trailShift,
            top: pos.dy - size * 0.5 + 3,
            width: size,
            height: size,
            child: Opacity(
              opacity: (opacity * 0.22).clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: angle - 0.08,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.mode(Color(0x99E6B35A), BlendMode.srcATop),
                  child: SizedBox(height: size, child: runnerChild),
                ),
              ),
            ),
          ),
        Positioned(
          left: pos.dx - size * 0.5,
          top: pos.dy - size * 0.5,
          width: size,
          height: size,
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Transform.rotate(
              angle: angle,
              child: Transform.scale(
                scaleY: scaleY,
                child: buildRunnerImage(metallicWeight),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LandingImpactPainter extends CustomPainter {
  const _LandingImpactPainter({
    required this.center,
    required this.ringDiameter,
    required this.burst,
  });

  final Offset center;
  final double ringDiameter;
  final double burst;

  @override
  void paint(Canvas canvas, Size size) {
    final expand = 1.0 - burst;
    final rx = ringDiameter * (0.28 + 0.36 * expand);
    final ry = 10.0 + 10.0 * expand;
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * burst
        ..color = const Color(0xFFE6B35A).withValues(alpha: 0.85 * burst),
    );
  }

  @override
  bool shouldRepaint(_LandingImpactPainter old) => old.burst != burst || old.center != center;
}
