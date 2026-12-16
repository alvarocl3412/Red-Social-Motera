import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../widgets/rodada_logo.dart';
import '../data/auth_service.dart';
import 'login_screen.dart';
import 'main_shell.dart';

/// 5-second opening cinematic: a real mountain-pass photo with a slow
/// camera zoom, a light running along the curve and the logo at the end.
/// When it finishes (or on tap) it moves on to the login screen.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  static const Duration duration = Duration(seconds: 5);

  /// Comprueba si ya hay sesión para saltarse el login (los tests la cambian).
  static Future<bool> Function() resume = resumeSession;
  static const String photo = 'assets/images/intro_mountain_pass.jpg';

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen>
    with SingleTickerProviderStateMixin {
  // The scene is laid out on the design's 390x844 phone frame and scaled
  // to cover the real screen.
  static const Size _frame = Size(390, 844);
  static const Size _photoSize = Size(1500, 844);

  late final AnimationController _controller;
  late final Animation<double> _camera;
  late final Animation<double> _light;
  late final Animation<double> _shade;
  late final Animation<double> _logo;
  bool _left = false;

  /// Se lanza al empezar, mientras corre la cinemática.
  late final Future<bool> _signedIn = IntroScreen.resume();

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: IntroScreen.duration)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) _goToLogin();
          });

    _camera = CurvedAnimation(
      parent: _controller,
      curve: const Cubic(.35, .05, .25, 1),
    );
    // Light: starts at 0.3 s and lasts 3 s.
    _light = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.06, 0.66),
    );
    // Darkening: starts at 3 s and lasts 1.2 s.
    _shade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.60, 0.84, curve: Curves.ease),
    );
    // Logo: starts at 3.1 s and lasts 0.9 s.
    _logo = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.62, 0.80, curve: Cubic(.2, .8, .2, 1)),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Start once the photo is decoded so the zoom never starts on a blank frame.
    precacheImage(
      const AssetImage(IntroScreen.photo),
      context,
    ).whenComplete(() {
      if (mounted && !_controller.isAnimating && !_left) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Al acabar la cinemática (o al tocar): a la app si ya había sesión,
  /// si no al login.
  Future<void> _goToLogin() async {
    if (_left || !mounted) return;
    _left = true;
    final signedIn = await _signedIn;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (_, __, ___) =>
            signedIn ? const MainShell() : const LoginScreen(),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _goToLogin,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => _buildScene(context),
          ),
        ),
      ),
    );
  }

  Widget _buildScene(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cam = _camera.value;
    final dx = _lerp(-640, -488, cam);
    final dy = _lerp(-40, -287, cam);
    final scale = _lerp(1.06, 1.35, cam);
    final logo = _logo.value;

    // Logo and bar keep the design size on phones and grow a little on
    // tablets, instead of scaling with the photo.
    final size = MediaQuery.sizeOf(context);
    final ui = (size.shortestSide / _frame.width).clamp(0.9, 1.35);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.hardEdge,
      children: [
        // Real photo moving like a camera: the 390x844 design frame is
        // scaled to cover any screen, whatever its size or shape.
        FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(
            size: _frame,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  width: _photoSize.width,
                  height: _photoSize.height,
                  child: Transform(
                    transform: Matrix4.identity()
                      ..translate(dx, dy)
                      ..scale(scale),
                    child: Stack(
                      children: [
                        Image.asset(
                          IntroScreen.photo,
                          width: _photoSize.width,
                          height: _photoSize.height,
                          fit: BoxFit.cover,
                          semanticLabel:
                              'Moto tomando una curva en un puerto de montaña',
                        ),
                        CustomPaint(
                          size: _photoSize,
                          painter: _CurveLightPainter(_light.value),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Darken top and bottom so the logo reads well.
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x8C0F1115),
                  Color(0x000F1115),
                  Color(0x000F1115),
                  Color(0xEB0F1115),
                ],
                stops: [0, .26, .52, 1],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ColoredBox(
            color: AppColors.background.withValues(alpha: .35 * _shade.value),
          ),
        ),
        // Logo.
        Positioned(
          left: 0,
          right: 0,
          bottom: bottomInset + 128 * ui,
          child: Opacity(
            opacity: logo.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 18 * (1 - logo)),
              child: Transform.scale(
                scale: _lerp(.96, 1, logo) * ui,
                alignment: Alignment.bottomCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const RodadaLogo(
                      size: 64,
                      radius: 18,
                      iconSize: 38,
                      glow: true,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'MOTOVERSE',
                      style: textTheme.displaySmall?.copyWith(
                        fontSize: 44,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 44 * .14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'La red social de los moteros',
                      style: textTheme.bodyMedium?.copyWith(
                        fontSize: 15,
                        color: const Color(0xFFC9CDD4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // 5-second progress bar.
        Positioned(
          left: size.width > 520 ? (size.width - 440) / 2 : 40,
          right: size.width > 520 ? (size.width - 440) / 2 : 40,
          bottom: bottomInset + 96 * ui,
          height: 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: ColoredBox(color: Color(0x26FFFFFF)),
                ),
                FractionallySizedBox(
                  widthFactor: _controller.value,
                  heightFactor: 1,
                  child: const ColoredBox(color: AppColors.accent),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// A short glowing stroke that travels along the white line of the curve,
/// from the bottom of the photo up to the motorbike.
class _CurveLightPainter extends CustomPainter {
  _CurveLightPainter(this.t);

  /// Linear progress of the light, 0..1.
  final double t;

  static const double _dash = 150;
  static const Color _color = Color(0xFFFFE3CC);

  // Path from the design, in 1500x844 photo coordinates.
  static final Path _curve = Path()
    ..moveTo(450, 844)
    ..cubicTo(580, 790, 720, 710, 820, 640)
    ..cubicTo(920, 570, 880, 560, 840, 535)
    ..cubicTo(800, 510, 720, 508, 600, 503)
    ..lineTo(545, 501);

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;

    final opacity = t < .08 ? t / .08 : (t > .85 ? (1 - t) / .15 : 1.0);
    final eased = const Cubic(.45, 0, .3, 1).transform(t);
    // The dash head moves from -150 to 800 along the path.
    final start = -_dash + (800 + _dash) * eased;

    final metric = _curve.computeMetrics().first;
    final from = math.max(0.0, start);
    final to = math.min(metric.length, start + _dash);
    if (to <= from) return;
    final segment = metric.extractPath(from, to);

    final color = _color.withValues(alpha: opacity.clamp(0.0, 1.0));
    final glow = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    final core = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;

    canvas
      ..drawPath(segment, glow)
      ..drawPath(segment, glow)
      ..drawPath(segment, core);
  }

  @override
  bool shouldRepaint(_CurveLightPainter oldDelegate) => oldDelegate.t != t;
}
