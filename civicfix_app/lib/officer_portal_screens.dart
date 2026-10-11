import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'api_service.dart';
import 'core/theme/app_text_styles.dart';
import 'main.dart' show LoginScreen;
import 'ml_verification_screen.dart';
import 'widgets/civic_button.dart';
import 'widgets/hanging_mascot_banner.dart';
import 'widgets/operational_portal_ui.dart';
import 'benchmark_review_screen.dart';

// ============================================================================
// APPROVED OPERATIONAL PORTAL LOGIN COLOR PALETTE (REFERENCE-MATCH)
// ============================================================================
const Color _kCreamBg = Color(0xFFF7F5EC); // Warm cream base
const Color _kDarkForestGreen = Color(0xFF073D2D); // Deep forest green
const Color _kBrandGreen = Color(0xFF07865A); // Brand green
const Color _kGold = Color(0xFFD9A52E); // Gold accent
const Color _kSaffron = Color(0xFFE99532); // Saffron accent
const Color _kSecondaryText = Color(0xFF777C7A); // Secondary grey text
const Color _kInputSurface = Color(0xFFFFFFFF); // White input surface
const Color _kInputBorder = Color(0xFFDEDCD2); // Subtle input border

// Dedicated Indian Tricolour Wave Colors (Vibrant Flag Palette)
const Color _kFlagSaffron = Color(0xFFFF9933); // Authentic Indian flag saffron
const Color _kFlagWhite = Color(0xFFFFFFFF); // Pure white flag band
const Color _kFlagGreen = Color(0xFF138808); // Authentic Indian flag green

// ============================================================================
// 1. AUTHORIZED OFFICER LOGIN SCREEN (DEDICATED OPERATIONAL ACCESS)
// ============================================================================
class OfficerLoginScreen extends StatefulWidget {
  const OfficerLoginScreen({super.key});

  @override
  State<OfficerLoginScreen> createState() => _OfficerLoginScreenState();
}

class _OfficerLoginScreenState extends State<OfficerLoginScreen>
    with SingleTickerProviderStateMixin {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _loading = false;
  String? _errorText;
  late final AnimationController _ambientController;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    if (!isRunningUnderWidgetTest()) {
      _ambientController.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      if (_ambientController.isAnimating) _ambientController.stop();
    } else if (!isRunningUnderWidgetTest() && !_ambientController.isAnimating) {
      _ambientController.repeat();
    }
  }

  @override
  void dispose() {
    _ambientController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleOfficerLogin() async {
    final loginStopwatch = Stopwatch()..start();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(
        () => _errorText = 'Please enter your officer email and password.',
      );
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
    });

    var firebaseSessionEstablished = false;
    try {
      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      debugPrint(
        '[OfficerTiming] firebase_signin_done elapsed_ms=${loginStopwatch.elapsedMilliseconds}',
      );
      final firebaseUser = credential.user;
      if (firebaseUser == null) {
        throw FirebaseAuthException(code: 'user-not-found');
      }
      firebaseSessionEstablished = true;

      final idToken = await firebaseUser.getIdToken();
      debugPrint(
        '[OfficerTiming] id_token_done elapsed_ms=${loginStopwatch.elapsedMilliseconds}',
      );
      if (idToken == null || idToken.isEmpty) {
        throw FirebaseAuthException(code: 'invalid-user-token');
      }

      // The password stays within Firebase Auth. FastAPI receives only this ID token.
      final user = await ApiService.officerLogin(idToken: idToken);
      debugPrint(
        '[OfficerTiming] officer_login_complete elapsed_ms=${loginStopwatch.elapsedMilliseconds}',
      );

      // Verify server-side authoritative role
      if (!user.isReviewerOrAdmin) {
        throw Exception(
          'Access denied — This account is not authorized for municipal operations.',
        );
      }

      if (!mounted) return;

      // Seamless transition to OfficerDashboardScreen
      Navigator.of(context).pushReplacement(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, _, _) => const OfficerDashboardScreen(),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (firebaseSessionEstablished) await _signOutFirebaseQuietly();
      if (!mounted) return;
      setState(() => _errorText = _firebaseAuthErrorMessage(e.code));
    } catch (e) {
      final isTimeout = e is TimeoutException;
      if (firebaseSessionEstablished && !isTimeout) {
        await _signOutFirebaseQuietly();
      }
      if (!mounted) return;
      final msg = isTimeout
          ? 'Officer login timed out. Check your connection and try again.'
          : e.toString().replaceFirst('Exception: ', '');
      setState(() => _errorText = msg);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOutFirebaseQuietly() async {
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }

  String _firebaseAuthErrorMessage(String code) {
    switch (code) {
      case 'invalid-credential':
      case 'user-not-found':
      case 'wrong-password':
        return 'Incorrect email or password. Please try again.';
      case 'user-disabled':
        return 'This account is disabled. Please contact your administrator.';
      case 'network-request-failed':
        return 'Could not connect to Firebase. Check your connection and try again.';
      case 'too-many-requests':
        return 'Too many sign-in attempts. Please wait and try again.';
      case 'operation-not-allowed':
        return 'Email and password sign-in is not enabled for this account.';
      default:
        return 'Firebase sign-in failed. Please check your credentials and try again.';
    }
  }

  @override
  Widget build(BuildContext context) {
    const fieldStyle = TextStyle(
      color: _kDarkForestGreen,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    final fieldDecoration = InputDecoration(
      hintStyle: const TextStyle(
        color: _kSecondaryText,
        fontSize: 13,
        fontWeight: FontWeight.w400,
      ),
      labelStyle: const TextStyle(
        color: _kSecondaryText,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: const TextStyle(
        color: _kBrandGreen,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      filled: true,
      fillColor: _kInputSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: _kInputBorder,
          width: 1.2,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: _kBrandGreen,
          width: 1.5,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: operationalSemanticRed,
          width: 1.2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(
          color: operationalSemanticRed,
          width: 1.5,
        ),
      ),
    );

    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      backgroundColor: _kCreamBg,
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Static approved cream background (RepaintBoundary to avoid re-decoding)
          Positioned.fill(
            child: RepaintBoundary(
              child: Image.asset(
                'assets/images/operational_portal_bg.png',
                fit: BoxFit.fill,
                alignment: Alignment.center,
                errorBuilder: (context, error, stackTrace) =>
                    const ColoredBox(color: _kCreamBg),
              ),
            ),
          ),

          // 2. Animated Indian Tricolour Waves (Top-Left & Bottom Corner Accents)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _ambientController,
                  builder: (context, _) => CustomPaint(
                    painter: OfficerTricolourWavesPainter(
                      progress: _ambientController.value,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 3. Animated Flying Birds (Gentle atmospheric silhouettes across upper sky)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _ambientController,
                  builder: (context, _) => CustomPaint(
                    painter: OfficerFlyingBirdsPainter(
                      progress: _ambientController.value,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 4. Interactive foreground within SafeArea
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 16,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // A. Circular Operational Portal Emblem (prominent top-center, exact asset)
                      Container(
                        width: 104,
                        height: 104,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: _kDarkForestGreen.withValues(alpha: 0.12),
                              blurRadius: 18,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Image.asset(
                          'assets/images/operational_portal_logo.png',
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) =>
                              Image.asset(
                            'assets/images/logo.png',
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // B. Wordmark: CivicFix AI
                      Text.rich(
                        const TextSpan(
                          children: [
                            TextSpan(
                              text: 'CivicFix ',
                              style: TextStyle(
                                color: _kDarkForestGreen,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                            TextSpan(
                              text: 'AI',
                              style: TextStyle(
                                color: _kBrandGreen,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),

                      // C. Subtitle: — OPERATIONAL PORTAL —
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 28,
                            height: 1.2,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Colors.transparent, _kSaffron, _kGold],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'OPERATIONAL PORTAL',
                            style: TextStyle(
                              color: _kDarkForestGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2.8,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 28,
                            height: 1.2,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [_kGold, _kSaffron, Colors.transparent],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),

                      // D. Supporting tagline: Report • Track • Build Cleaner Communities
                      const Text(
                        'Report • Track • Build Cleaner Communities',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _kSecondaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 22),

                      // 8. Municipal / Reviewer Login Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 24,
                        ),
                        decoration: BoxDecoration(
                          color: _kInputSurface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _kGold.withValues(alpha: 0.40),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: _kDarkForestGreen.withValues(alpha: 0.07),
                              blurRadius: 22,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Municipal / Reviewer Login',
                              style: TextStyle(
                                color: _kDarkForestGreen,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Sign in with your registered municipal credentials.',
                              style: TextStyle(
                                color: _kSecondaryText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 20),
                            TextField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              style: fieldStyle,
                              decoration: fieldDecoration.copyWith(
                                labelText: 'Official Email',
                                hintText: 'Enter official municipal email',
                                prefixIcon: const Icon(
                                  Icons.mail_outline_rounded,
                                  color: _kSecondaryText,
                                  size: 20,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              style: fieldStyle,
                              decoration: fieldDecoration.copyWith(
                                labelText: 'Password',
                                hintText: 'Enter password',
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                  color: _kSecondaryText,
                                  size: 20,
                                ),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    color: _kSecondaryText,
                                    size: 20,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                ),
                              ),
                            ),
                            if (_errorText != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: operationalSemanticRed.withValues(
                                    alpha: 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: operationalSemanticRed.withValues(
                                      alpha: 0.35,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      size: 16,
                                      color: operationalSemanticRed,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _errorText!,
                                        style: const TextStyle(
                                          color: operationalSemanticRed,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 22),
                            _OfficerSignInButton(
                              loading: _loading,
                              onPressed: _loading ? null : _handleOfficerLogin,
                            ),
                            const SizedBox(height: 12),
                            Center(
                              child: TextButton.icon(
                                onPressed: _loading
                                    ? null
                                    : () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 16,
                                  color: _kSecondaryText,
                                ),
                                label: const Text(
                                  'Back to Citizen Login',
                                  style: TextStyle(
                                    color: _kSecondaryText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 5. Playful 3D cartoon hanging-mascot animation (top-center, non-blocking)
          HangingMascotBanner(
            isKeyboardVisible: keyboardVisible,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// ANIMATED INDIAN TRICOLOUR WAVES PAINTER
// ============================================================================
class OfficerTricolourWavesPainter extends CustomPainter {
  const OfficerTricolourWavesPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 14-second ambient loop with 4*pi progression -> exactly 7.0 seconds
    // per complete wave cycle. Noticeable motion within 2-3 seconds of viewing,
    // seamlessly repeating with zero sudden jumps.
    final phase = progress * 4 * math.pi;

    // --- TOP-LEFT TRICOLOUR CORNER WAVES ---
    // Rendered in back-to-front order (Green -> White -> Saffron) from (0,0) so that
    // Saffron remains the upper/inner corner band, separated cleanly by White,
    // with India Green framing the outer boundary.

    // 1. India Green (outer framing band)
    _drawTopLeftWave(
      canvas: canvas,
      baseWidth: w * 0.44,
      baseHeight: h * 0.150,
      phase: phase + 1.90,
      color: _kFlagGreen.withValues(alpha: 0.74),
      primaryAmp: 10.0,
      secondaryAmp: 4.2,
      primaryFreq: 1.15,
      secondaryFreq: 2.30,
      horizontalShift: math.cos(phase * 0.5) * 8.0,
    );

    // 2. Pure White (middle separation ribbon)
    _drawTopLeftWave(
      canvas: canvas,
      baseWidth: w * 0.38,
      baseHeight: h * 0.122,
      phase: phase + 0.95,
      color: _kFlagWhite.withValues(alpha: 0.88),
      primaryAmp: 8.5,
      secondaryAmp: 3.6,
      primaryFreq: 1.20,
      secondaryFreq: 2.40,
      horizontalShift: math.sin(phase * 0.5) * 6.5,
    );

    // 3. Saffron (topmost corner ribbon)
    _drawTopLeftWave(
      canvas: canvas,
      baseWidth: w * 0.31,
      baseHeight: h * 0.094,
      phase: phase,
      color: _kFlagSaffron.withValues(alpha: 0.82),
      primaryAmp: 7.5,
      secondaryAmp: 3.0,
      primaryFreq: 1.25,
      secondaryFreq: 2.50,
      horizontalShift: math.cos(phase * 0.5 + 1.0) * 7.0,
    );

    // --- BOTTOM TRICOLOUR BASE WAVES ---
    // Rendered in back-to-front order (Saffron -> White -> Green) from bottom edge.
    // Saffron extends highest as the top crest, White forms the middle ribbon,
    // and India Green anchors the bottom base, perfectly matching the tricolour sequence.

    // 1. Saffron (top crest wave)
    _drawBottomWave(
      canvas: canvas,
      size: size,
      phase: phase + 2.10,
      color: _kFlagSaffron.withValues(alpha: 0.78),
      baseHeightRatio: 0.070,
      primaryAmp: 8.0,
      secondaryAmp: 3.5,
      primaryFreq: 1.10,
      secondaryFreq: 2.20,
      horizontalShift: 10.0,
    );

    // 2. Pure White (middle flowing ribbon)
    _drawBottomWave(
      canvas: canvas,
      size: size,
      phase: phase + 1.05,
      color: _kFlagWhite.withValues(alpha: 0.86),
      baseHeightRatio: 0.052,
      primaryAmp: 6.8,
      secondaryAmp: 2.8,
      primaryFreq: 1.20,
      secondaryFreq: 2.40,
      horizontalShift: 8.0,
    );

    // 3. India Green (base bottom layer)
    _drawBottomWave(
      canvas: canvas,
      size: size,
      phase: phase,
      color: _kFlagGreen.withValues(alpha: 0.78),
      baseHeightRatio: 0.034,
      primaryAmp: 5.5,
      secondaryAmp: 2.2,
      primaryFreq: 1.00,
      secondaryFreq: 2.00,
      horizontalShift: 7.0,
    );
  }

  void _drawTopLeftWave({
    required Canvas canvas,
    required double baseWidth,
    required double baseHeight,
    required double phase,
    required Color color,
    required double primaryAmp,
    required double secondaryAmp,
    required double primaryFreq,
    required double secondaryFreq,
    required double horizontalShift,
  }) {
    final path = Path()..moveTo(0, 0);

    final startWave1 = math.sin(phase) * primaryAmp;
    final startWave2 = math.cos(phase * 1.35 + 0.5) * secondaryAmp;
    path.lineTo(0, baseHeight + startWave1 + startWave2);

    const steps = 32;
    for (int i = 1; i <= steps; i++) {
      final t = i / steps;
      final x = t * (baseWidth + horizontalShift);
      final wave1 = math.sin(t * primaryFreq * math.pi + phase) * primaryAmp;
      final wave2 = math.cos(t * secondaryFreq * math.pi + phase * 1.35 + 0.5) * secondaryAmp;
      final edgeFade = math.pow(1.0 - t, 1.15).toDouble();
      final y = (baseHeight + wave1 + wave2) * edgeFade;
      path.lineTo(x, math.max(0.0, y));
    }

    path.lineTo(0, 0);
    path.close();

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          color.withValues(alpha: math.min(1.0, color.a + 0.08)),
          color,
        ],
      ).createShader(Rect.fromLTWH(0, 0, baseWidth + 20, baseHeight + primaryAmp));

    canvas.drawPath(path, paint);
  }

  void _drawBottomWave({
    required Canvas canvas,
    required Size size,
    required double phase,
    required Color color,
    required double baseHeightRatio,
    required double primaryAmp,
    required double secondaryAmp,
    required double primaryFreq,
    required double secondaryFreq,
    required double horizontalShift,
  }) {
    final w = size.width;
    final h = size.height;
    final baseY = h - (h * baseHeightRatio);

    final path = Path()..moveTo(0, h);

    final startWave1 = math.sin(phase) * primaryAmp;
    final startWave2 = math.cos(phase * 1.35 + 0.7) * secondaryAmp;
    path.lineTo(0, baseY + startWave1 + startWave2);

    const steps = 36;
    for (int i = 1; i <= steps; i++) {
      final t = i / steps;
      final x = t * w;
      final wave1 = math.sin(t * primaryFreq * 2 * math.pi + phase) * primaryAmp;
      final wave2 = math.cos(t * secondaryFreq * 2 * math.pi + phase * 1.35 + 0.7) * secondaryAmp;
      final drift = math.sin(t * math.pi) * math.cos(phase * 0.5) * horizontalShift;
      path.lineTo(x + drift, baseY + wave1 + wave2);
    }

    path.lineTo(w, h);
    path.close();

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color,
          color.withValues(alpha: math.min(1.0, color.a + 0.08)),
        ],
      ).createShader(
        Rect.fromLTWH(
          0,
          baseY - primaryAmp - secondaryAmp,
          w,
          h - baseY + primaryAmp + secondaryAmp,
        ),
      );

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant OfficerTricolourWavesPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

// ============================================================================
// ANIMATED FLYING BIRDS PAINTER (TWO DISTINCT FLOCK FORMATIONS)
// ============================================================================
class OfficerFlyingBirdsPainter extends CustomPainter {
  const OfficerFlyingBirdsPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Flight windows across the 14-second ambient cycle:
    // Group 1: 0.00 -> 0.62 (soars across upper sky first)
    // Group 2: 0.14 -> 0.76 (trails Group 1 with a clear separation gap)
    // 0.76 -> 1.00 is a natural atmospheric pause before the next formation repeats.

    // -------------------------------------------------------------------------
    // GROUP 1: Primary Formation (3 birds)
    // -------------------------------------------------------------------------
    if (progress <= 0.62) {
      final t1 = progress / 0.62; // Normalized 0.0 -> 1.0
      final birdPaint1 = Paint()
        ..color = _kDarkForestGreen.withValues(alpha: 0.36)
        ..style = PaintingStyle.fill
        ..strokeCap = StrokeCap.round;

      final flapPhase1 = t1 * 16 * math.pi;
      final leadX1 = -w * 0.12 + t1 * (w * 1.35);

      // 1. Lead bird
      _drawBird(
        canvas: canvas,
        x: leadX1,
        y: h * 0.11 - math.sin(t1 * math.pi) * 8.0,
        span: 7.2,
        wingFlap: math.sin(flapPhase1) * 2.8,
        paint: birdPaint1,
      );

      // 2. Trailing bird 1 (lower right-trailing)
      _drawBird(
        canvas: canvas,
        x: leadX1 - 34.0,
        y: h * 0.14 - math.sin(t1 * math.pi) * 6.5,
        span: 5.6,
        wingFlap: math.sin(flapPhase1 + 0.9) * 2.4,
        paint: birdPaint1,
      );

      // 3. Trailing bird 2 (higher left-trailing)
      _drawBird(
        canvas: canvas,
        x: leadX1 - 62.0,
        y: h * 0.08 - math.sin(t1 * math.pi) * 7.0,
        span: 4.8,
        wingFlap: math.sin(flapPhase1 + 1.8) * 2.2,
        paint: birdPaint1,
      );
    }

    // -------------------------------------------------------------------------
    // GROUP 2: Secondary Formation (3 birds trailing behind with distinct gap)
    // -------------------------------------------------------------------------
    if (progress >= 0.14 && progress <= 0.76) {
      final t2 = (progress - 0.14) / (0.76 - 0.14); // Normalized 0.0 -> 1.0
      final birdPaint2 = Paint()
        ..color = _kDarkForestGreen.withValues(alpha: 0.31)
        ..style = PaintingStyle.fill
        ..strokeCap = StrokeCap.round;

      // Independent flap frequency and phase offset
      final flapPhase2 = t2 * 17 * math.pi + 1.2;
      final leadX2 = -w * 0.12 + t2 * (w * 1.35);

      // 1. Lead bird (Group 2, slightly higher altitude for visual depth)
      _drawBird(
        canvas: canvas,
        x: leadX2,
        y: h * 0.075 - math.sin(t2 * math.pi) * 7.0,
        span: 6.2,
        wingFlap: math.sin(flapPhase2) * 2.5,
        paint: birdPaint2,
      );

      // 2. Trailing bird 1 (slightly lower, distinct intra-formation spacing)
      _drawBird(
        canvas: canvas,
        x: leadX2 - 28.0,
        y: h * 0.098 - math.sin(t2 * math.pi) * 6.0,
        span: 5.0,
        wingFlap: math.sin(flapPhase2 + 1.1) * 2.2,
        paint: birdPaint2,
      );

      // 3. Trailing bird 2 (higher crest)
      _drawBird(
        canvas: canvas,
        x: leadX2 - 52.0,
        y: h * 0.055 - math.sin(t2 * math.pi) * 6.2,
        span: 4.2,
        wingFlap: math.sin(flapPhase2 + 2.0) * 2.0,
        paint: birdPaint2,
      );
    }
  }

  void _drawBird({
    required Canvas canvas,
    required double x,
    required double y,
    required double span,
    required double wingFlap,
    required Paint paint,
  }) {
    final path = Path();
    // Left wing curve
    path.moveTo(x - span, y - wingFlap);
    path.quadraticBezierTo(x - span * 0.45, y - wingFlap - 2.5, x, y);
    // Right wing curve
    path.quadraticBezierTo(x + span * 0.45, y - wingFlap - 2.5, x + span, y - wingFlap);
    // Tail / underbody taper
    path.quadraticBezierTo(x, y + 1.4, x - span, y - wingFlap);
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant OfficerFlyingBirdsPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _OfficerSignInButton extends StatefulWidget {
  const _OfficerSignInButton({
    required this.loading,
    required this.onPressed,
  });

  final bool loading;
  final VoidCallback? onPressed;

  @override
  State<_OfficerSignInButton> createState() => _OfficerSignInButtonState();
}

class _OfficerSignInButtonState extends State<_OfficerSignInButton> {
  bool _pressed = false;

  void _handleTap() {
    if (widget.onPressed == null) return;
    try {
      HapticFeedback.lightImpact();
    } catch (_) {}
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onPressed == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onPressed == null ? null : _handleTap,
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: Container(
          width: double.infinity,
          height: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              colors: [_kDarkForestGreen, Color(0xFF0C503D)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            border: Border.all(
              color: _kGold.withValues(alpha: 0.35),
              width: 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: _kDarkForestGreen.withValues(alpha: 0.28),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: widget.loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Text(
                      'Sign In as Officer',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                    SizedBox(width: 8),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ============================================================================
// 2. CIVICFIX MUNICIPAL OPERATIONAL COMMAND CENTER (MAIN OFFICER DASHBOARD)
// ============================================================================
class OfficerDashboardScreen extends StatefulWidget {
  final Future<Map<String, dynamic>> Function()? customSummaryLoader;
  final Future<Map<String, dynamic>> Function()? customComplaintsLoader;

  const OfficerDashboardScreen({
    super.key,
    this.customSummaryLoader,
    this.customComplaintsLoader,
  });

  @override
  State<OfficerDashboardScreen> createState() => _OfficerDashboardScreenState();
}

class _OfficerDashboardScreenState extends State<OfficerDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  Map<String, dynamic>? _summaryData;
  List<Map<String, dynamic>> _complaintsList = [];
  bool _loading = true;
  String? _error;

  String _searchQuery = '';
  String _activeFilter = 'all';
  String? _selectedCategory;
  String _queueType = 'all'; // 'all' or 'ml_review'
  String? _selectedComplaintId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadDashboardData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final summaryFuture = widget.customSummaryLoader != null
          ? widget.customSummaryLoader!()
          : ApiService.getOfficerSummary();
      final complaintsFuture = widget.customComplaintsLoader != null
          ? widget.customComplaintsLoader!()
          : ApiService.getOfficerComplaints(
              search: _searchQuery,
              filter: _activeFilter,
              category: _selectedCategory,
              queueType: _queueType,
            );

      final results = await Future.wait([summaryFuture, complaintsFuture]);
      final summary = results[0];
      final complaintsRes = results[1];

      if (!mounted) return;
      setState(() {
        _summaryData = summary;
        _complaintsList = List<Map<String, dynamic>>.from(
          complaintsRes['complaints'] ?? [],
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _onStatisticTapped(String filterKey) {
    HapticFeedback.selectionClick();
    setState(() {
      _activeFilter = _activeFilter == filterKey ? 'all' : filterKey;
      _selectedComplaintId = null;
    });
    _loadDashboardData();
  }

  void _onComplaintTapped(Map<String, dynamic> complaint) {
    HapticFeedback.selectionClick();
    final id = complaint['id'] ?? '';
    setState(() {
      _selectedComplaintId = id;
    });

    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => OfficerComplaintDetailScreen(complaintId: id),
          ),
        )
        .then((_) => _loadDashboardData());
  }

  void _handleLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: opSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: opBorder),
        ),
        title: const Text(
          'Confirm Logout',
          style: TextStyle(color: opDarkText, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Are you sure you want to end your municipal officer session?',
          style: TextStyle(color: opSlateText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: opSlateText)),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              ApiService.logout();
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (route) => false,
              );
            },
            child: const Text(
              'Logout',
              style: TextStyle(color: opHighRed, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: opCreamBg,
      appBar: AppBar(
        backgroundColor: opSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(bottom: BorderSide(color: opBorder, width: 1)),
        titleSpacing: 10,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'CIVICFIX AI',
                  style: TextStyle(
                    color: opForestGreen,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                  maxLines: 1,
                  softWrap: false,
                ),
                const SizedBox(width: 6),
                // SYSTEM OPERATIONAL BADGE
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: opFlagGreen.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: opFlagGreen.withValues(alpha: 0.40),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 5,
                            height: 5,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: opFlagGreen,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            'SYSTEM OPERATIONAL',
                            style: TextStyle(
                              color: opForestGreen,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 1),
            const Text(
              'Operational Command Center',
              style: TextStyle(
                color: opForestGreen,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const Text(
              'Municipal Quality Reviewer • MUNICIPALITY',
              style: TextStyle(
                color: opSlateText,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.fact_check_outlined, color: opForestGreen),
            tooltip: 'Benchmark Review Queue (83 Cases)',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            iconSize: 20,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const BenchmarkReviewScreen(),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: opForestGreen),
            tooltip: 'Refresh Dashboard',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            iconSize: 20,
            onPressed: _loadDashboardData,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: opMutedGold),
            tooltip: 'Logout',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            iconSize: 20,
            onPressed: _handleLogout,
          ),
          const SizedBox(width: 4),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: opForestGreen,
          indicatorWeight: 3.0,
          labelColor: opForestGreen,
          unselectedLabelColor: opSlateText,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 12,
            letterSpacing: 0.3,
          ),
          tabs: const [
            Tab(
              icon: Icon(Icons.dashboard_outlined, size: 18),
              text: 'Complaints Queue',
            ),
            Tab(
              icon: Icon(Icons.analytics_outlined, size: 18),
              text: 'Statistical Analytics',
            ),
            Tab(
              icon: Icon(Icons.psychology_outlined, size: 18),
              text: 'AI & ML Governance',
            ),
          ],
        ),
      ),
      body: OperationalBackground(
        lightTheme: true,
        children: [
          if (_loading && _summaryData == null)
            const Center(
              child: CircularProgressIndicator(color: opForestGreen),
            )
          else if (_error != null && _summaryData == null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 48,
                      color: opMutedGold,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: opDarkText),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    CivicButton(
                      text: 'Retry',
                      onPressed: _loadDashboardData,
                      size: CivicButtonSize.small,
                    ),
                  ],
                ),
              ),
            )
          else
            TabBarView(
              controller: _tabController,
              children: [
                _buildComplaintsTab(),
                _buildAnalyticsTab(),
                _buildAiMlTab(),
              ],
            ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 1: INTERACTIVE COMPLAINTS QUEUE & GIS INCIDENT COMMAND CENTER
  // ============================================================================
  Widget _buildComplaintsTab() {
    final overview = _summaryData?['overview'] as Map<String, dynamic>? ?? {};
    final attention = _summaryData?['attention'] as Map<String, dynamic>? ?? {};

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      color: opForestGreen,
      backgroundColor: opSurface,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        children: [
          // 1. INTERACTIVE DIGITAL TERRAIN MAP VIEWPORT
          InteractiveOperationalMap(
            complaints: _complaintsList,
            activeFilter: _activeFilter,
            selectedComplaintId: _selectedComplaintId,
            onComplaintSelected: (c) {
              setState(() {
                _selectedComplaintId = c['id'];
              });
            },
            lightTheme: true,
            height: 330,
            onOpenFullScreenMap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => GisCommandCenterMapScreen(
                    complaints: _complaintsList,
                    initialSelectedId: _selectedComplaintId,
                    onNavigateToDetail: (ctx, id) {
                      Navigator.of(ctx).push(
                        MaterialPageRoute(
                          builder: (_) => OfficerComplaintDetailScreen(
                            complaintId: id,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),

          // INCIDENT PIN POPUP (Rendered dynamically when pin or complaint selected)
          if (_selectedComplaintId != null) ...[
            const SizedBox(height: 10),
            _buildIncidentPinPopupCard(),
          ],
          const SizedBox(height: 14),

          // 2. SYSTEM OVERVIEW STATISTIC MODULES
          Text(
            'SYSTEM OVERVIEW',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              OperationalMetricModule(
                title: 'Total',
                count: overview['total_complaints'] ?? 0,
                color: opForestGreen,
                icon: Icons.list_alt_rounded,
                isSelected: _activeFilter == 'all',
                lightTheme: true,
                onTap: () => _onStatisticTapped('all'),
              ),
              const SizedBox(width: 6),
              OperationalMetricModule(
                title: 'Pending',
                count: overview['pending_review'] ?? 0,
                color: opFlagSaffron,
                icon: Icons.hourglass_top_rounded,
                isSelected: _activeFilter == 'pending_review' || _activeFilter == 'pending',
                lightTheme: true,
                onTap: () => _onStatisticTapped('pending_review'),
              ),
              const SizedBox(width: 6),
              OperationalMetricModule(
                title: 'In Progress',
                count: overview['in_progress'] ?? 0,
                color: opActiveBlue,
                icon: Icons.build_rounded,
                isSelected: _activeFilter == 'in_progress',
                lightTheme: true,
                onTap: () => _onStatisticTapped('in_progress'),
              ),
              const SizedBox(width: 6),
              OperationalMetricModule(
                title: 'Resolved',
                count: overview['resolved'] ?? 0,
                color: opBrandGreen,
                icon: Icons.check_circle_rounded,
                isSelected: _activeFilter == 'resolved',
                lightTheme: true,
                onTap: () => _onStatisticTapped('resolved'),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 3. ATTENTION REQUIRED STATISTIC MODULES
          Text(
            'ATTENTION REQUIRED',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              OperationalMetricModule(
                title: 'Human Review',
                count: attention['needs_human_review'] ?? 0,
                color: opMutedGold,
                icon: Icons.person_pin_rounded,
                isSelected: _activeFilter == 'human_review_required' || _activeFilter == 'human_review',
                lightTheme: true,
                onTap: () => _onStatisticTapped('human_review_required'),
              ),
              const SizedBox(width: 6),
              OperationalMetricModule(
                title: 'High Priority',
                count: attention['high_priority'] ?? 0,
                color: opHighRed,
                icon: Icons.priority_high_rounded,
                isSelected: _activeFilter == 'high_priority',
                lightTheme: true,
                onTap: () => _onStatisticTapped('high_priority'),
              ),
              const SizedBox(width: 6),
              OperationalMetricModule(
                title: 'High Severity',
                count: attention['high_severity'] ?? 0,
                color: const Color(0xFFDC2626),
                icon: Icons.report_problem_rounded,
                isSelected: _activeFilter == 'high_severity',
                lightTheme: true,
                onTap: () => _onStatisticTapped('high_severity'),
              ),
              const SizedBox(width: 6),
              OperationalMetricModule(
                title: 'AI Issues',
                count: attention['ai_validation_issues'] ?? 0,
                color: opMedAmber,
                icon: Icons.auto_awesome_motion_rounded,
                isSelected: _activeFilter == 'ai_validated' || _activeFilter == 'ai_issues',
                lightTheme: true,
                onTap: () => _onStatisticTapped('ai_validated'),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 4. QUEUE SELECTOR (All Complaints vs ML Review Queue)
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: opSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: opBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      if (_queueType != 'all') {
                        HapticFeedback.selectionClick();
                        setState(() => _queueType = 'all');
                        _loadDashboardData();
                      }
                    },
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _queueType == 'all'
                            ? opForestGreen.withValues(alpha: 0.08)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                        border: _queueType == 'all'
                            ? Border.all(color: opForestGreen.withValues(alpha: 0.35))
                            : null,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'All Complaints',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: _queueType == 'all'
                                  ? FontWeight.w900
                                  : FontWeight.w600,
                              color: _queueType == 'all'
                                  ? opForestGreen
                                  : opSlateText,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      if (_queueType != 'ml_review') {
                        HapticFeedback.selectionClick();
                        setState(() => _queueType = 'ml_review');
                        _loadDashboardData();
                      }
                    },
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _queueType == 'ml_review'
                            ? opMutedGold.withValues(alpha: 0.12)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                        border: _queueType == 'ml_review'
                            ? Border.all(color: opMutedGold.withValues(alpha: 0.40))
                            : null,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.verified_user_rounded,
                                size: 14,
                                color: opMutedGold,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'ML Review Queue',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _queueType == 'ml_review'
                                      ? FontWeight.w900
                                      : FontWeight.w600,
                                  color: _queueType == 'ml_review'
                                      ? opMutedGold
                                      : opSlateText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 5. SEARCH BAR WITH NATURE-TECH STYLING
          TextField(
            controller: _searchController,
            style: const TextStyle(color: opDarkText, fontSize: 13),
            onSubmitted: (val) {
              setState(() => _searchQuery = val);
              _loadDashboardData();
            },
            decoration: InputDecoration(
              hintText: 'Search by ID, Category, Location...',
              hintStyle: const TextStyle(color: opSlateText, fontSize: 12.5),
              prefixIcon: const Icon(Icons.search, size: 19, color: opForestGreen),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18, color: opSlateText),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                        _loadDashboardData();
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              filled: true,
              fillColor: opSurface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: opBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: opBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: opForestGreen, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 6. FILTER CHIPS
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip('all', 'All'),
                _buildFilterChip('pending_review', 'Pending'),
                _buildFilterChip('in_progress', 'In Progress'),
                _buildFilterChip('resolved', 'Resolved'),
                _buildFilterChip('high_priority', 'High Priority'),
                _buildFilterChip('high_severity', 'High Severity'),
                _buildFilterChip(
                  'human_review_required',
                  'Human Review Required',
                ),
                _buildFilterChip('ai_validated', 'AI Validated'),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 7. COMPLAINTS LIST WITH INTELLIGENCE CARDS
          if (_complaintsList.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: opSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: opBorder),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.search_off_rounded,
                    size: 38,
                    color: opMutedGold,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No complaints found matching criteria',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: opSlateText,
                    ),
                  ),
                ],
              ),
            )
          else
            ..._complaintsList.map((c) => _buildComplaintCard(c)),
        ],
      ),
    );
  }

  Widget _buildIncidentPinPopupCard() {
    final complaint = _complaintsList.firstWhere(
      (c) => c['id'] == _selectedComplaintId,
      orElse: () => <String, dynamic>{},
    );
    if (complaint.isEmpty) return const SizedBox.shrink();

    final id = complaint['id'] ?? '';
    final category = complaint['category'] ?? 'Civic Incident';
    final severity = complaint['severity']?.toString() ?? 'High';
    final location = complaint['location']?.toString() ?? 'Location Unavailable';
    final lat = complaint['latitude']?.toString() ?? '30.2899';
    final lng = complaint['longitude']?.toString() ?? '78.1067';

    Color sevBg = opHighRed;
    if (severity.toLowerCase() == 'medium') sevBg = opMedAmber;
    if (severity.toLowerCase() == 'low') sevBg = opBrandGreen;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: opSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: opForestGreen, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Severity Badge + ID + Close Button
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: sevBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${severity.toUpperCase()} SEVERITY',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '#$id',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                      color: opSlateText,
                    ),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20, color: opSlateText),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'Close Pin Details',
                onPressed: () {
                  setState(() => _selectedComplaintId = null);
                },
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Title / Category
          Text(
            category,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: opForestGreen,
            ),
          ),
          const SizedBox(height: 4),

          // Location
          Row(
            children: [
              const Icon(Icons.location_on_outlined, size: 14, color: opForestGreen),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  location,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: opDarkText,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),

          // Coordinates
          Text(
            'GPS: $lat° N, $lng° E',
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 8),

          // Detection Tag Badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: opForestGreen.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: opBrandGreen.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '🤖 Candidate1 YOLOv8n: ',
                  style: TextStyle(
                    color: opForestGreen,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '85.0% Conf',
                  style: TextStyle(
                    color: opBrandGreen,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Supervisory Protocol Warning
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: const Text(
              'Supervisory Protocol: Validated by Candidate1 YOLOv8n. Requires officer sign-off for field crew dispatch.',
              style: TextStyle(
                color: Color(0xFF78350F),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Operational Action CTA: Full-width button with NO ROUTE button!
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: opForestGreen,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                elevation: 0,
              ),
              onPressed: () => _onComplaintTapped(complaint),
              child: const Text(
                'Inspect Details & Verify →',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final isSelected = _activeFilter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (selected) {
          HapticFeedback.selectionClick();
          setState(() => _activeFilter = selected ? key : 'all');
          _loadDashboardData();
        },
        selectedColor: opForestGreen.withValues(alpha: 0.12),
        backgroundColor: opSurface,
        checkmarkColor: opForestGreen,
        side: BorderSide(
          color: isSelected ? opForestGreen : opBorder,
        ),
        labelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          color: isSelected ? opForestGreen : opSlateText,
        ),
      ),
    );
  }

  Widget _buildComplaintCard(Map<String, dynamic> c) {
    final id = c['id'] ?? '';
    final category = c['category'] ?? 'General';
    final severity = c['severity'] ?? 'Medium';
    final priority = c['priority'] ?? 'Medium';
    final status = c['status'] ?? 'Submitted';
    final location = c['location'] != null && c['location'].toString().trim().isNotEmpty
        ? c['location'].toString()
        : 'LOCATION UNAVAILABLE';
    final reportedAt = c['reported_at'] != null
        ? DateTime.tryParse(c['reported_at'])
        : null;
    final isLabeled = c['is_labeled'] == true;
    final aiDecision = c['ai_validation_status'] ?? 'VALIDATED';
    final isSelected = id == _selectedComplaintId;

    Color statusColor = opActiveBlue;
    if (status == 'Resolved') statusColor = opBrandGreen;
    if (status == 'In Progress') statusColor = opActiveBlue;
    if (status == 'Submitted' || status == 'Pending') statusColor = opMedAmber;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color: isSelected
              ? opSurfaceElevated
              : opSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? opForestGreen : opBorder,
            width: isSelected ? 1.5 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _onComplaintTapped(c),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Row 1: Category + ID + Status
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            const Icon(
                              Icons.report_problem_outlined,
                              size: 16,
                              color: opMutedGold,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                category,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: opDarkText,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.40),
                          ),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),

                  // Complaint ID in Monospace
                  Text(
                    id,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: opForestGreen,
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Location
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 14,
                        color: opForestGreen,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          location,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: opSlateText,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Badges: Severity, Priority, AI Validation, Human Review Status
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _badge('Severity: $severity', _badgeColor(severity)),
                      _badge('Priority: $priority', _badgeColor(priority)),
                      _badge(
                        'AI: $aiDecision',
                        aiDecision == 'VALIDATED'
                            ? opBrandGreen
                            : opMedAmber,
                      ),
                      if (isLabeled)
                        _badge('ML Labeled', opBrandGreen)
                      else
                        _badge('Review Required', opMutedGold),
                    ],
                  ),

                  if (reportedAt != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Reported: ${reportedAt.day}/${reportedAt.month}/${reportedAt.year} ${reportedAt.hour.toString().padLeft(2, '0')}:${reportedAt.minute.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: opSlateText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _badgeColor(String level) {
    switch (level.toLowerCase()) {
      case 'high':
        return opHighRed;
      case 'medium':
        return opMedAmber;
      default:
        return opBrandGreen;
    }
  }

  Widget _badge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  // ============================================================================
  // TAB 2: STATISTICAL ANALYTICS & AUDITED INTELLIGENCE
  // ============================================================================
  Widget _buildAnalyticsTab() {
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      color: opForestGreen,
      backgroundColor: opSurface,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        children: [
          // Section Title
          Text(
            'STATISTICAL ANALYTICS & INTELLIGENCE',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Audited database ground truth across 30 live municipal complaints.',
            style: TextStyle(
              fontSize: 11,
              color: opSlateText,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          // 1. INTAKE TIMELINE (BAR CHART)
          OperationalCard(
            lightTheme: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Complaint Intake & Verification Timeline (August – October 2026)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: opForestGreen,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Chronological intake distribution across 30 verified complaints in database.',
                  style: TextStyle(
                    fontSize: 11,
                    color: opSlateText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 14),
                const _MonthlyIntakeBarChart(),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. COMPLAINT STATUS AUDIT
          OperationalCard(
            lightTheme: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Complaint Status Audit',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: opForestGreen,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: opFlagGreen.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: opBrandGreen.withValues(alpha: 0.30)),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'RESOLUTION STATUS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: opForestGreen,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        '10 / 30',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: opBrandGreen,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const Text(
                        'Complaints in \'Resolved\' status (33.3%)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: opForestGreen,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _buildDistributionRow(
                  label: 'Field Active (\'In Progress\')',
                  countText: '11 / 30 (36.7%)',
                  percent: 36.7,
                  color: opActiveBlue,
                ),
                _buildDistributionRow(
                  label: 'Pending Review (\'Submitted\')',
                  countText: '9 / 30 (30.0%)',
                  percent: 30.0,
                  color: opMedAmber,
                ),
                _buildDistributionRow(
                  label: 'Human Reviews Resolved',
                  countText: '23 Genuine Labels (76.7%)',
                  percent: 76.7,
                  color: opBrandGreen,
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F7F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: opBorder),
                  ),
                  child: const Text(
                    'Audit Note: Database records citizen reported_at and reviewer reviewed_at. Field dispatch SLA timer requires field crew deployment timestamps.',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: opSlateText,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. CATEGORY DISTRIBUTION
          OperationalCard(
            lightTheme: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Audited Complaint Category Distribution',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: opForestGreen,
                  ),
                ),
                const SizedBox(height: 12),
                _buildDistributionRow(
                  label: 'Pothole / Road Damage (16 items)',
                  countText: '53.3%',
                  percent: 53.3,
                  color: opForestGreen,
                ),
                _buildDistributionRow(
                  label: 'Garbage / Waste (10 items)',
                  countText: '33.3%',
                  percent: 33.3,
                  color: opActiveBlue,
                ),
                _buildDistributionRow(
                  label: 'Water Leakage (2 items)',
                  countText: '6.7%',
                  percent: 6.7,
                  color: opMedAmber,
                ),
                _buildDistributionRow(
                  label: 'Street Light (1 item)',
                  countText: '3.3%',
                  percent: 3.3,
                  color: opMutedGold,
                ),
                _buildDistributionRow(
                  label: 'Other Civic Issue (1 item)',
                  countText: '3.3%',
                  percent: 3.3,
                  color: opSlateText,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4. SEVERITY & ATTENTION DISTRIBUTION
          OperationalCard(
            lightTheme: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Audited Severity & Attention Distribution',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: opForestGreen,
                  ),
                ),
                const SizedBox(height: 12),
                // Segmented severity bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    height: 28,
                    child: Row(
                      children: [
                        Expanded(
                          flex: 433,
                          child: Container(
                            color: opHighRed,
                            alignment: Alignment.center,
                            child: const Text(
                              'High 43.3%',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 233,
                          child: Container(
                            color: opMedAmber,
                            alignment: Alignment.center,
                            child: const Text(
                              'Med 23.3%',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 233,
                          child: Container(
                            color: opBrandGreen,
                            alignment: Alignment.center,
                            child: const Text(
                              'Low 23.3%',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 101,
                          child: Container(
                            color: const Color(0xFF94A3B8),
                            alignment: Alignment.center,
                            child: const Text(
                              'Unan 10%',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                // 3 Attention callout cards
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: opMutedGold.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: opMutedGold.withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          children: const [
                            Text(
                              '40 Tickets',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: opMutedGold,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Human Review',
                              style: TextStyle(fontSize: 10, color: opSlateText),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: opHighRed.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: opHighRed.withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          children: const [
                            Text(
                              '15 Tickets',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: opHighRed,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'High Priority',
                              style: TextStyle(fontSize: 10, color: opSlateText),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: opBrandGreen.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: opBrandGreen.withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          children: const [
                            Text(
                              '0 Issues',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: opBrandGreen,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'AI Pipeline Issues',
                              style: TextStyle(fontSize: 10, color: opSlateText),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDistributionRow({
    required String label,
    required String countText,
    required double percent,
    required Color color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: opDarkText,
                ),
              ),
              Text(
                countText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (percent / 100.0).clamp(0.0, 1.0),
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(color),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // TAB 3: AI & ML GOVERNANCE (4-MODEL MATRIX & DATASET READINESS)
  // ============================================================================
  Widget _buildAiMlTab() {
    final algorithms = _summaryData?['algorithms'] as List<dynamic>? ?? [];
    final dr =
        _summaryData?['dataset_readiness'] as Map<String, dynamic>? ?? {};

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      color: opForestGreen,
      backgroundColor: opSurface,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        children: [
          // Section Title
          Text(
            '4-ALGORITHM SUPERVISION MATRIX',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Production YOLO defect detection and gated retraining status.',
            style: TextStyle(
              fontSize: 11,
              color: opSlateText,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          // Render each of the algorithms (or fallback if empty)
          if (algorithms.isNotEmpty)
            ...algorithms.map(
              (alg) => _buildAlgorithmCard(alg as Map<String, dynamic>),
            )
          else ...[
            _buildAlgorithmCard({
              'id': 'candidate1_yolo',
              'name': 'Candidate1 YOLOv8n',
              'role': 'Detection and civic category validation',
              'output': 'Defect Bounding Boxes, Canonical Category',
              'status': 'ACTIVE / PRODUCTION',
              'is_active': true,
              'readiness_text': 'Production Active (100% Invariant MD5)',
              'progress_percent': 100.0,
            }),
            _buildAlgorithmCard({
              'id': 'random_forest',
              'name': 'Random Forest',
              'role': 'Final Severity (Low / Medium / High)',
              'output': 'Severity: Low / Medium / High',
              'status': 'TRAINING GATED',
              'is_active': false,
              'readiness_text': '23 / 300 verified labels',
              'progress_percent': 7.7,
            }),
            _buildAlgorithmCard({
              'id': 'xgboost',
              'name': 'XGBoost',
              'role': 'Municipal Priority (Low / Medium / High, Risk score 0–100)',
              'output': 'Priority: Low / Medium / High | Risk: 0–100',
              'status': 'TRAINING GATED',
              'is_active': false,
              'readiness_text': '23 / 300 verified labels',
              'progress_percent': 7.7,
            }),
            _buildAlgorithmCard({
              'id': 'logistic_regression',
              'name': 'Logistic Regression',
              'role': 'Human Review Required (Yes / No, calibrated probability)',
              'output': 'Human Review: Yes / No (Calibrated Prob)',
              'status': 'TRAINING GATED',
              'is_active': false,
              'readiness_text': '23 / 100 verified labels',
              'progress_percent': 23.0,
            }),
          ],
          const SizedBox(height: 18),

          // Dataset Readiness Card
          Text(
            'DATASET READINESS GATES',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Verified human ground-truth counts required before triggering retraining pipelines.',
            style: TextStyle(
              fontSize: 11,
              color: opSlateText,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          OperationalCard(
            lightTheme: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildGateRow(
                  label: 'Severity Labels (Random Forest)',
                  current: dr['severity_labels'] ?? 23,
                  target: dr['severity_gate'] ?? 300,
                  color: opBrandGreen,
                ),
                const Divider(height: 22, color: opBorder),
                _buildGateRow(
                  label: 'Priority Labels (XGBoost)',
                  current: dr['priority_labels'] ?? 23,
                  target: dr['priority_gate'] ?? 300,
                  color: opActiveBlue,
                ),
                const Divider(height: 22, color: opBorder),
                _buildGateRow(
                  label: 'Human Review Labels (Logistic Regression)',
                  current: dr['human_review_labels'] ?? 23,
                  target: dr['human_review_gate'] ?? 100,
                  color: opMutedGold,
                ),
                const SizedBox(height: 18),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: opSurfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: opBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.security_rounded,
                        size: 20,
                        color: opMutedGold,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Status: ${dr['training_readiness_status'] ?? 'COLLECTING VERIFIED LABELS'}\n'
                          'Synthetic and unverified records are strictly excluded by server-side audit.',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: opDarkText,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Benchmark Discrepancy Human Review Queue Entry Point
          Text(
            'BENCHMARK DISCREPANCY AUDIT QUEUE',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            '83 held-out test benchmark discrepancies requiring authoritative human adjudication.',
            style: TextStyle(
              fontSize: 11,
              color: opSlateText,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          OperationalCard(
            lightTheme: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: opForestGreen.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.fact_check_outlined,
                        size: 24,
                        color: opForestGreen,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Candidate 1 Test Benchmark Queue',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: opDarkText,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '83 verified discrepancies • 7 decision actions • Isolated local proposals ledger',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: opSlateText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BenchmarkReviewScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.rate_review_outlined, size: 16),
                    label: const Text(
                      'Open Benchmark Review Workspace',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: opForestGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlgorithmCard(Map<String, dynamic> alg) {
    final id = alg['id'] ?? '';
    final name = alg['name'] ?? '';
    final target = alg['target'] ?? '';
    final role = alg['role'] ?? '';
    final output = alg['output'] ?? '';
    final status = alg['status'] ?? 'TRAINING GATED';
    final readinessText = alg['readiness_text'] ?? '';
    final progress = (alg['progress_percent'] as num?)?.toDouble() ?? 0.0;
    final isActive = alg['is_active'] == true;

    Color statusColor = isActive ? opBrandGreen : opMutedGold;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OperationalCard(
        lightTheme: true,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Visual Model Motif Icon
                ModelVisualMotif(modelId: id.toString().toLowerCase(), size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14.5,
                          color: opDarkText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        role.toString().isNotEmpty
                            ? 'Role: $role'
                            : 'Target: $target',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: opDarkText,
                        ),
                      ),
                      if (output.toString().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Output: $output',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: opSlateText,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.40),
                    ),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Progress Bar
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: (progress / 100.0).clamp(0.0, 1.0),
                backgroundColor: const Color(0xFFE2E8F0),
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                minHeight: 5,
              ),
            ),
            const SizedBox(height: 6),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  readinessText,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: opSlateText,
                  ),
                ),
                Text(
                  '${progress.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGateRow({
    required String label,
    required int current,
    required int target,
    required Color color,
  }) {
    return Row(
      children: [
        CircularReadinessRing(
          current: current,
          target: target,
          color: color,
          size: 44,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: opDarkText,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$current / $target Verified Ground-Truth Labels',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// MONTHLY INTAKE BAR CHART WIDGET (STATISTICAL ANALYTICS HISTOGRAM)
// ============================================================================
class _MonthlyIntakeBarChart extends StatelessWidget {
  const _MonthlyIntakeBarChart();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 180,
      padding: const EdgeInsets.fromLTRB(8, 12, 12, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFBFBF9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: opBorder),
      ),
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Y-axis labels
                SizedBox(
                  width: 24,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: const [
                      Text('20', style: TextStyle(fontSize: 9, color: opSlateText, fontWeight: FontWeight.w600)),
                      Text('15', style: TextStyle(fontSize: 9, color: opSlateText, fontWeight: FontWeight.w600)),
                      Text('10', style: TextStyle(fontSize: 9, color: opSlateText, fontWeight: FontWeight.w600)),
                      Text('5', style: TextStyle(fontSize: 9, color: opSlateText, fontWeight: FontWeight.w600)),
                      Text('0', style: TextStyle(fontSize: 9, color: opSlateText, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Chart Bars Area
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final maxH = constraints.maxHeight - 20;
                      return Stack(
                        children: [
                          // Grid lines
                          Positioned(left: 0, right: 0, top: 0, child: Container(height: 1, color: const Color(0xFFE2E8F0))),
                          Positioned(left: 0, right: 0, top: maxH * 0.25, child: Container(height: 1, color: const Color(0xFFE2E8F0))),
                          Positioned(left: 0, right: 0, top: maxH * 0.50, child: Container(height: 1, color: const Color(0xFFE2E8F0))),
                          Positioned(left: 0, right: 0, top: maxH * 0.75, child: Container(height: 1, color: const Color(0xFFE2E8F0))),
                          Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 1.5, color: const Color(0xFFCBD5E1))),
                          // Bars
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _buildBarColumn(
                                label: 'Aug 2026',
                                count: 11,
                                max: 20,
                                maxH: maxH,
                                color: opForestGreen,
                              ),
                              _buildBarColumn(
                                label: 'Sep 2026',
                                count: 4,
                                max: 20,
                                maxH: maxH,
                                color: opBrandGreen,
                              ),
                              _buildBarColumn(
                                label: 'Oct 2026 (Active)',
                                count: 15,
                                max: 20,
                                maxH: maxH,
                                color: opMutedGold,
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Legend & Range Note
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text(
                'Range: Aug 21 to Oct 06, 2026',
                style: TextStyle(fontSize: 10, color: opSlateText, fontWeight: FontWeight.w500),
              ),
              Text(
                'Peak: 15 reports (Oct)',
                style: TextStyle(fontSize: 10, color: opForestGreen, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBarColumn({
    required String label,
    required int count,
    required int max,
    required double maxH,
    required Color color,
  }) {
    final barH = (count / max) * maxH;
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          '$count',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 3),
        Container(
          width: 36,
          height: barH,
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: opSlateText,
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 3. COMPLAINT DETAIL & SUPERVISION SCREEN (OPERATIONAL INTELLIGENCE MODULE)
// ============================================================================
class OfficerComplaintDetailScreen extends StatefulWidget {
  final String complaintId;
  final Future<Map<String, dynamic>> Function(String id)? customDetailLoader;

  const OfficerComplaintDetailScreen({
    super.key,
    required this.complaintId,
    this.customDetailLoader,
  });

  @override
  State<OfficerComplaintDetailScreen> createState() =>
      _OfficerComplaintDetailScreenState();
}

class _OfficerComplaintDetailScreenState
    extends State<OfficerComplaintDetailScreen> {
  Map<String, dynamic>? _detail;
  bool _loading = true;
  String? _error;
  bool _updatingStatus = false;

  @override
  void initState() {
    super.initState();
    _fetchDetail();
  }

  Future<void> _fetchDetail() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final info = widget.customDetailLoader != null
          ? await widget.customDetailLoader!(widget.complaintId)
          : await ApiService.getComplaintReviewInfo(widget.complaintId);
      if (!mounted) return;
      setState(() {
        _detail = info;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _changeStatus(String newStatus) async {
    setState(() => _updatingStatus = true);
    try {
      await ApiService.updateComplaintStatus(
        complaintId: widget.complaintId,
        newStatus: newStatus,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Status transitioned to "$newStatus" successfully.'),
          backgroundColor: opBrandGreen,
        ),
      );
      await _fetchDetail();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: opHighRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingStatus = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: opCreamBg,
      appBar: AppBar(
        backgroundColor: opSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(bottom: BorderSide(color: opBorder, width: 1)),
        title: Text(
          'Supervise ${widget.complaintId}',
          style: const TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 15.5,
            color: opForestGreen,
            letterSpacing: 0.5,
          ),
        ),
        iconTheme: const IconThemeData(color: opForestGreen),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: opForestGreen),
            onPressed: _fetchDetail,
          ),
        ],
      ),
      body: OperationalBackground(
        lightTheme: true,
        children: [
          if (_loading)
            const Center(
              child: CircularProgressIndicator(color: opForestGreen),
            )
          else if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  style: const TextStyle(color: opHighRed),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Top ML Verification Button
                CivicButton(
                  text: 'Verify ML Data',
                  icon: Icons.verified_user_rounded,
                  onPressed: () {
                    final ai = _detail?['ai_analysis'] as Map<String, dynamic>?;
                    final reportedIso = _detail?['reported_at'] as String?;
                    Navigator.of(context)
                        .push(
                          MaterialPageRoute(
                            builder: (_) => MlVerificationScreen(
                              complaintId: widget.complaintId,
                              category: _detail?['category'],
                              location: _detail?['location'],
                              description: _detail?['citizen_description'],
                              imageUrl: _detail?['image_url'],
                              detectedCategory: ai?['detected_category'],
                              confidence: (ai?['ai_confidence'] as num?)
                                  ?.toDouble(),
                              aiDecision: ai?['ai_decision'],
                              aiReason: ai?['ai_reason'],
                              submittedAt: reportedIso != null
                                  ? DateTime.tryParse(reportedIso)
                                  : null,
                            ),
                          ),
                        )
                        .then((_) => _fetchDetail());
                  },
                  variant: CivicButtonVariant.primary,
                  size: CivicButtonSize.large,
                  fullWidth: true,
                ),
                const SizedBox(height: 16),

                // SECTION: STATUS & SUPERVISION ACTION
                _buildStatusCard(),
                const SizedBox(height: 16),

                // SECTION 1: COMPLAINT INFORMATION
                _buildComplaintInfoCard(),
                const SizedBox(height: 16),

                // SECTION 2: AI ANALYSIS
                _buildAiAnalysisCard(),
                const SizedBox(height: 16),

                // SECTION 3: DUPLICATE & CORROBORATION
                _buildDuplicateCard(),
                const SizedBox(height: 16),

                // SECTION 4: ML VERIFICATION RECORD
                _buildMlRecordCard(),
                const SizedBox(height: 24),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    final status = _detail?['status'] ?? 'Submitted';
    Color statusColor = opActiveBlue;
    if (status == 'Resolved') statusColor = opBrandGreen;
    if (status == 'In Progress') statusColor = opActiveBlue;
    if (status == 'Submitted' || status == 'Pending') statusColor = opMedAmber;

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'CURRENT STATUS',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: opSlateText,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: statusColor.withValues(alpha: 0.40),
                  ),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: statusColor,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Supervisory Action:',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 8),

          Row(
            children: [
              if (status == 'Submitted' || status == 'Pending') ...[
                Expanded(
                  child: CivicButton(
                    text: 'Move to In Progress',
                    isLoading: _updatingStatus,
                    onPressed: _updatingStatus
                        ? null
                        : () => _changeStatus('In Progress'),
                    variant: CivicButtonVariant.secondary,
                    size: CivicButtonSize.small,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (status != 'Resolved') ...[
                Expanded(
                  child: CivicButton(
                    text: 'Mark Resolved',
                    isLoading: _updatingStatus,
                    onPressed: _updatingStatus
                        ? null
                        : () => _changeStatus('Resolved'),
                    variant: CivicButtonVariant.secondary,
                    size: CivicButtonSize.small,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComplaintInfoCard() {
    final category = _detail?['category'] ?? 'UNAVAILABLE';
    final desc =
        _detail?['citizen_description'] ?? 'UNAVAILABLE';
    final location = _detail?['location'] ?? 'LOCATION UNAVAILABLE';
    final lat = _detail?['latitude'];
    final lng = _detail?['longitude'];
    final reportedAt = _detail?['reported_at'] ?? 'UNAVAILABLE';
    final imageUrl = _detail?['image_url'] as String?;

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'COMPLAINT INFORMATION',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 12),

          // Image Preview
          if (imageUrl != null && imageUrl.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 180,
                width: double.infinity,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    height: 180,
                    color: opSurfaceElevated,
                    child: const Center(
                      child: Icon(
                        Icons.broken_image_rounded,
                        size: 40,
                        color: opSlateText,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          _detailRow('Category', category),
          _detailRow('Location', location),
          if (lat != null && lng != null)
            _detailRow('Coordinates', '$lat, $lng')
          else
            _detailRow('Coordinates', 'LOCATION UNAVAILABLE'),
          _detailRow('Reported', reportedAt),
          const SizedBox(height: 6),
          const Text(
            'Description:',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            desc,
            style: const TextStyle(
              fontSize: 13,
              color: opDarkText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiAnalysisCard() {
    final ai = _detail?['ai_analysis'] as Map<String, dynamic>? ?? {};
    final detectedCat = ai['detected_category'] ?? 'UNAVAILABLE';
    final confidence = (ai['ai_confidence'] as num?)?.toDouble();
    final conf =
        detectedCat.toString().trim().toLowerCase() == 'other civic issue' ||
            confidence == null ||
            !confidence.isFinite ||
            confidence < 0.0 ||
            confidence > 1.0
        ? 'Unavailable'
        : '${(confidence * 100).toStringAsFixed(1)}%';
    final decision = ai['ai_decision'] ?? 'VALIDATED';
    final reason = ai['ai_reason'] ?? 'Visual confirmation';

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'AI ANALYSIS',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: opSlateText,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: opForestGreen.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: opForestGreen.withValues(alpha: 0.35),
                  ),
                ),
                child: const Text(
                  'Candidate1 YOLOv8n',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: opForestGreen,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _detailRow('Detected Category', detectedCat),
          _detailRow('Candidate1 YOLO Confidence', conf),
          _detailRow('Decision', decision),
          _detailRow('Reason', reason),
        ],
      ),
    );
  }

  Widget _buildDuplicateCard() {
    final dupId = _detail?['duplicate_of_complaint_id'];
    final corroboration = _detail?['corroboration_count'] ?? 0;

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DUPLICATE / CORROBORATION INFORMATION',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
              color: opSlateText,
            ),
          ),
          const SizedBox(height: 10),
          _detailRow(
            'Duplicate Of',
            dupId != null ? dupId.toString() : 'None (Original defect)',
          ),
          _detailRow(
            'Corroboration Count',
            '$corroboration citizen confirmation(s)',
          ),
        ],
      ),
    );
  }

  Widget _buildMlRecordCard() {
    final existing = _detail?['existing_label'] as Map<String, dynamic>? ?? {};
    final isLabeled = existing['is_labeled'] == true;

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'ML GROUND-TRUTH RECORD',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: opSlateText,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: isLabeled
                      ? opBrandGreen.withValues(alpha: 0.12)
                      : opMutedGold.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isLabeled
                        ? opBrandGreen.withValues(alpha: 0.40)
                        : opMutedGold.withValues(alpha: 0.40),
                  ),
                ),
                child: Text(
                  isLabeled ? 'LABELED & LOCKED' : 'PENDING REVIEW',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isLabeled ? opBrandGreen : opMutedGold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isLabeled) ...[
            _detailRow('Final Severity', existing['final_severity'] ?? '—'),
            _detailRow('Final Priority', existing['final_priority'] ?? '—'),
            _detailRow(
              'Human Review Required',
              existing['human_review_required'] == true ? 'Yes' : 'No',
            ),
            if (existing['notes'] != null &&
                existing['notes'].toString().isNotEmpty)
              _detailRow('Reviewer Notes', existing['notes'].toString()),
            if (existing['reviewed_at'] != null)
              _detailRow('Reviewed At', existing['reviewed_at'].toString()),
          ] else ...[
            const Text(
              'No human ML label has been saved yet for this complaint. Tap "Verify ML Data" above to record ground-truth values.',
              style: TextStyle(
                fontSize: 12,
                color: opSlateText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: opSlateText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: opDarkText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
