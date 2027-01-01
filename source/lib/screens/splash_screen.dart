import 'package:flutter/material.dart';
import '../db/db_helper.dart';
import '../utils/page_transitions.dart';
import '../utils/theme.dart';
import 'home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _textController;
  late final Animation<double> _fadeIn;
  late final Animation<double> _scaleIn;

  late final AnimationController _flyController;
  late final AnimationController _sloganController;

  bool _paused = false;

  static const int _waitSeconds = 2;
  static const String _slogan = 'Auto-organize aircraft part photos and generate emails automatically';

  @override
  void initState() {
    super.initState();
    // Pre-warm SQLite database during splash so HomeScreen & ID entry are instant
    DBHelper.instance.database;
    _textController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _fadeIn = CurvedAnimation(parent: _textController, curve: Curves.easeOut);
    _scaleIn = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _textController, curve: Curves.easeOutBack),
    );
    _textController.forward();

    // Aircraft icon grows and flies left-to-right across the 5 second wait.
    // Handing off to Home is tied to this same controller reaching the end
    // (rather than a separate fixed timer), so tapping the icon to pause it
    // also holds the app on the splash screen instead of moving on
    // underneath the frozen icon.
    _flyController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: _waitSeconds),
    );
    _flyController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        Navigator.of(context).pushReplacement(fadeSlideRoute(const HomeScreen()));
      }
    });
    _flyController.forward();

    // Slogan types itself out letter-by-letter, starting just after the
    // logo/title finish fading in, then holds (with a blinking cursor)
    // for the rest of the splash wait.
    _sloganController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted && !_paused) _sloganController.forward();
    });
  }

  /// Tapping the aircraft icon toggles pause: the icon freezes exactly
  /// where it is (and the slogan typing pauses too), and the automatic
  /// hand-off to Home holds until it's tapped again to resume.
  void _toggleIconPause() {
    setState(() {
      _paused = !_paused;
      if (_paused) {
        _flyController.stop();
        _sloganController.stop();
      } else {
        _flyController.forward();
        _sloganController.forward();
      }
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    _flyController.dispose();
    _sloganController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F6),
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeIn,
          child: ScaleTransition(
            scale: _scaleIn,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Image.asset('assets/branding/splash_uuds_logo.png', height: 130, fit: BoxFit.contain),
                  const SizedBox(height: 20),
                  const Text(
                    'UUDS',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kPrimary, fontSize: 48, fontWeight: FontWeight.w900, letterSpacing: 1),
                  ),
                  const Text(
                    'Aircraft Parts',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kPrimary, fontSize: 26, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Receiving & Despatching\nRecords',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF3A3A3A), fontSize: 19, fontWeight: FontWeight.w600, height: 1.3),
                  ),
                  const SizedBox(height: 12),
                  // Stylish animated slogan: types itself out, then blinks
                  // a cursor, framed with a soft amber accent underline.
                  AnimatedBuilder(
                    animation: _sloganController,
                    builder: (context, child) {
                      final t = _sloganController.value.clamp(0.0, 1.0);
                      final visibleChars = (_slogan.length * t).round();
                      final visibleText = _slogan.substring(0, visibleChars);
                      final done = visibleChars >= _slogan.length;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Column(
                          children: [
                            RichText(
                              textAlign: TextAlign.center,
                              text: TextSpan(
                                style: const TextStyle(
                                  color: kAccent,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  fontStyle: FontStyle.italic,
                                  letterSpacing: 0.3,
                                  height: 1.35,
                                ),
                                children: [
                                  TextSpan(text: visibleText),
                                  if (!done)
                                    const TextSpan(
                                      text: '▎',
                                      style: TextStyle(fontWeight: FontWeight.w900, fontStyle: FontStyle.normal),
                                    ),
                                ],
                              ),
                            ),
                            if (done) ...[
                              const SizedBox(height: 6),
                              Container(
                                width: 46,
                                height: 2,
                                decoration: BoxDecoration(
                                  color: kAccent.withOpacity(0.6),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  // Hero illustration: the workshop hangar artwork, framed as
                  // a soft card (rounded corners, hairline border, subtle
                  // shadow, small caption) so it reads as a designed part of
                  // the page rather than a plain dropped-in photo. Sized
                  // responsively to the illustration's own aspect ratio so it
                  // fills whatever space is available on the device.
                  Expanded(
                    child: Center(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          const aspect = 1408 / 768; // width / height of the artwork
                          double w = constraints.maxWidth;
                          double h = w / aspect;
                          if (h > constraints.maxHeight) {
                            h = constraints.maxHeight;
                            w = h * aspect;
                          }
                          return Container(
                            width: w,
                            height: h,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: kPrimary.withOpacity(0.12)),
                              boxShadow: [
                                BoxShadow(
                                  color: kPrimary.withOpacity(0.16),
                                  blurRadius: 16,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.asset(
                                    'assets/branding/splash_hangar_workshop.jpg',
                                    fit: BoxFit.cover,
                                  ),
                                  // Faint accent underline caption, echoing
                                  // the amber accent used in the slogan above.
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            Colors.transparent,
                                            Colors.black.withOpacity(0.35),
                                          ],
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: const Text(
                                        'UUDS DXB WORKSHOP',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.4,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Loading indicator: a large aircraft icon that grows and
                  // flies from left to right as the wait progresses, with a faint smoke trail.
                  SizedBox(
                    height: 84,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return AnimatedBuilder(
                          animation: _flyController,
                          builder: (context, child) {
                            final t = Curves.easeInOut.transform(_flyController.value.clamp(0.0, 1.0));
                            const minSize = 38.0;
                            const maxSize = 76.0;
                            final size = minSize + (maxSize - minSize) * t;
                            final maxX = constraints.maxWidth - size;
                            final aircraftLeft = maxX * t;
                            return Stack(
                              children: [
                                // Smoke trail dots behind the aircraft
                                for (int i = 1; i <= 3; i++) ...[
                                  Positioned(
                                    left: aircraftLeft - (size * 0.55 * i) - (12 * t),
                                    top: (84 - size * 0.3) / 2 + (size * 0.22),
                                    child: Opacity(
                                      opacity: 0.4 - (i * 0.1),
                                      child: Container(
                                        width: size * (0.55 - i * 0.12),
                                        height: size * (0.55 - i * 0.12),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.withOpacity(0.5 - i * 0.12),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                                Positioned(
                                  left: aircraftLeft,
                                  top: (84 - size) / 2,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _toggleIconPause,
                                    child: Transform.rotate(
                                      // Icons.flight points straight up (nose north) by
                                      // default, so +45deg only angled it up-and-right.
                                      // +90deg (clockwise) turns the nose fully to the
                                      // right/east so it flies level, left-to-right.
                                      angle: 1.5707963268, // +90°
                                      child: Icon(Icons.flight, size: size, color: kPrimary),
                                    ),
                                  ),
                                ),
                                if (_paused)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: Center(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.black87,
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: const Text(
                                          'Paused - tap the aircraft to continue',
                                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: Color(0xFFD8D8D8)),
                  const SizedBox(height: 10),
                  const Text(
                    'Designed & Developed by Khurram Munir Basra',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF555555), fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Image.asset('assets/branding/splash_kmb_logo.png', height: 46, fit: BoxFit.contain),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
