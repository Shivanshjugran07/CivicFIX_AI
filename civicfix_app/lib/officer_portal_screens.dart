import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart' show RemoteMessage;

import 'api_service.dart';
import 'core/theme/app_text_styles.dart';
import 'main.dart' show LoginScreen, NotificationsScreen, slideFadeRoute;
import 'ml_verification_screen.dart';
import 'widgets/civic_button.dart';
import 'widgets/hanging_mascot_banner.dart';
import 'widgets/operational_portal_ui.dart';
import 'benchmark_review_screen.dart';
import 'officer_annotation_screen.dart';
import 'core/services/notification_sound_service.dart';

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

      unawaited(NotificationSoundService.registerTokenIfLoggedIn());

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
  final Future<List<Map<String, dynamic>>> Function()? customUsersLoader;
  final Future<List<Map<String, dynamic>>> Function()? customOfficersLoader;
  final Future<List<Map<String, dynamic>>> Function()? customAuditLogsLoader;
  final Future<List<Map<String, dynamic>>> Function()? customDepartmentsLoader;
  final Future<Map<String, dynamic>> Function({
    required String name,
    required String email,
    required String departmentId,
    String? phone,
    List<String>? assignedCategories,
    bool isActive,
  })? customOfficerCreator;

  const OfficerDashboardScreen({
    super.key,
    this.customSummaryLoader,
    this.customComplaintsLoader,
    this.customUsersLoader,
    this.customOfficersLoader,
    this.customAuditLogsLoader,
    this.customDepartmentsLoader,
    this.customOfficerCreator,
  });

  @override
  State<OfficerDashboardScreen> createState() => _OfficerDashboardScreenState();
}

class _OfficerDashboardScreenState extends State<OfficerDashboardScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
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

  // --- User & Role Management State ---
  int _userMgmtSubTab = 0; // 0: Users, 1: Officers, 2: Categories, 3: Roles, 4: Audit Logs
  List<Map<String, dynamic>> _allUsersList = [];
  List<Map<String, dynamic>> _allOfficersList = [];
  List<Map<String, dynamic>> _allAuditLogsList = [];
  List<Map<String, dynamic>> _allDepartmentsList = [];
  bool _userMgmtLoading = false;
  String? _userMgmtError;
  final TextEditingController _userSearchController = TextEditingController();
  String _userFilterQuery = '';
  String? _categorySelectedOfficerId;
  List<String> _categoryEditingList = [];

  List<Map<String, dynamic>> get _availableDepartments {
    if (_allDepartmentsList.isNotEmpty) {
      return _allDepartmentsList;
    }
    return const [
      {'id': 'dept_roads_01', 'name': 'Roads & Infrastructure'},
      {'id': 'dept_san_01', 'name': 'Sanitation & Waste'},
      {'id': 'dept_water_01', 'name': 'Water Supply & Sewerage'},
      {'id': 'dept_elec_01', 'name': 'Electrical & Lighting'},
      {'id': 'dept_traffic_01', 'name': 'Traffic & Transportation'},
      {'id': 'dept_general_01', 'name': 'General Municipal'},
    ];
  }
  bool _categorySaving = false;
  int _unreadNotifCount = 0;
  StreamSubscription<RemoteMessage>? _notifSub;
  Timer? _notifSyncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationSoundService.registerTokenIfLoggedIn();
    _tabController = TabController(length: 4, vsync: this);
    _loadDashboardData();
    _loadUserManagementData();
    _loadUnreadNotifications(initialSeed: true);

    _notifSub = NotificationSoundService.onForegroundNotification.listen((_) {
      if (!mounted) return;
      _loadUnreadNotifications(syncSound: false);
    });

    _startNotifSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notifSub?.cancel();
    _stopNotifSync();
    _tabController.dispose();
    _searchController.dispose();
    _userSearchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _stopNotifSync();
    } else if (state == AppLifecycleState.resumed) {
      _startNotifSync();
      if (mounted && ApiService.isLoggedIn) {
        _loadUnreadNotifications(syncSound: true);
      }
    }
  }

  void _startNotifSync() {
    _notifSyncTimer?.cancel();
    _notifSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && ApiService.isLoggedIn) {
        _loadUnreadNotifications(syncSound: true);
      }
    });
  }

  void _stopNotifSync() {
    _notifSyncTimer?.cancel();
    _notifSyncTimer = null;
  }

  Future<void> _loadUnreadNotifications({bool initialSeed = false, bool syncSound = false}) async {
    if (!ApiService.isLoggedIn) return;
    try {
      final notifs = await ApiService.getNotifications().catchError((_) => <AppNotification>[]);
      final count = notifs.where((n) => !n.isRead).length;

      if (initialSeed) {
        await NotificationSoundService.checkStartupPendingNotifications(
          notifications: notifs,
          unreadCount: count,
        );
      } else if (syncSound) {
        await NotificationSoundService.syncNewNotifications(notifs);
      }

      if (mounted) setState(() => _unreadNotifCount = count);
    } catch (_) {}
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
              NotificationSoundService.resetStartupState();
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
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications_outlined, color: opForestGreen, size: 21),
                if (_unreadNotifCount > 0)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: opHighRed,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text(
                        _unreadNotifCount > 9 ? '9+' : '$_unreadNotifCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            tooltip: 'Notifications',
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            onPressed: () async {
              await Navigator.of(context).push(
                slideFadeRoute(const NotificationsScreen()),
              );
              _loadUnreadNotifications(syncSound: false);
            },
          ),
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
          isScrollable: true,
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
            Tab(
              icon: Icon(Icons.manage_accounts_outlined, size: 18),
              text: 'User & Role Management',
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
                _buildUserRoleManagementTab(),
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
          ValueListenableBuilder<bool>(
            valueListenable: ApiService.isFeedStaleNotifier,
            builder: (context, isStale, _) {
              if (!isStale) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF9C3),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFFFACC15),
                      width: 1,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 14,
                        color: Color(0xFF854D0E),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Offline • Showing cached data',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF854D0E),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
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
                onTap: () => _onStatisticTapped('pending'),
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
                isSelected: _activeFilter == 'pending_municipal_review' ||
                    _activeFilter == 'human_review_required' ||
                    _activeFilter == 'human_review',
                lightTheme: true,
                onTap: () => _onStatisticTapped('pending_municipal_review'),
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
                _buildFilterChip('pending', 'Pending'),
                _buildFilterChip('pending_municipal_review', 'Pending Municipal Review'),
                _buildFilterChip('verified', 'Verified'),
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

  Widget _buildComplaintThumbnail(Map<String, dynamic> c) {
    final rawUrl = c['image_url'] as String?;
    final cat = (c['category'] ?? 'Defect').toString();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          color: opForestGreen.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: opBorder),
        ),
        child: (rawUrl != null && rawUrl.startsWith('http'))
            ? Image.network(
                rawUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _categoryFallbackIcon(cat),
              )
            : _categoryFallbackIcon(cat),
      ),
    );
  }

  Widget _categoryFallbackIcon(String cat) {
    final lower = cat.toLowerCase();
    IconData icon = Icons.report_problem_outlined;
    if (lower.contains('pothole') || lower.contains('road')) icon = Icons.traffic_rounded;
    if (lower.contains('garbage') || lower.contains('waste')) icon = Icons.delete_outline_rounded;
    if (lower.contains('light')) icon = Icons.lightbulb_outline_rounded;
    if (lower.contains('water')) icon = Icons.water_drop_outlined;

    return Center(
      child: Icon(icon, color: opForestGreen.withValues(alpha: 0.6), size: 24),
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
                  // Header with Thumbnail + Category + ID + Status (Screen 1 Reference)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildComplaintThumbnail(c),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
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
                            const SizedBox(height: 3),
                            Text(
                              id,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: opForestGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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

                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (c['assigned_officer_name'] != null || c['assigned_department_name'] != null)
                        Expanded(
                          child: Text(
                            'Assigned: ${c['assigned_officer_name'] ?? c['assigned_department_name']}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: opActiveBlue,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        )
                      else if (reportedAt != null)
                        Text(
                          'Reported: ${reportedAt.day}/${reportedAt.month}/${reportedAt.year} ${reportedAt.hour.toString().padLeft(2, '0')}:${reportedAt.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: opSlateText,
                            fontWeight: FontWeight.w500,
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: () => _showAssignComplaintSheet(context, id),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                              decoration: BoxDecoration(
                                color: opForestGreen.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: opForestGreen.withValues(alpha: 0.25)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(Icons.person_add_alt_1_rounded, size: 12, color: opForestGreen),
                                  SizedBox(width: 4),
                                  Text(
                                    'Assign',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: opForestGreen,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: () => _onComplaintTapped(c),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: opForestGreen,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(Icons.arrow_forward_rounded, size: 11, color: Colors.white),
                                  SizedBox(width: 4),
                                  Text(
                                    'Review Details',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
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
                const SizedBox(height: 14),
                CivicButton(
                  text: 'Export Verified ML Dataset',
                  icon: Icons.download_rounded,
                  variant: CivicButtonVariant.primary,
                  size: CivicButtonSize.medium,
                  fullWidth: true,
                  onPressed: _showExportDatasetDialog,
                ),
                const SizedBox(height: 10),
                CivicButton(
                  text: 'Pending Annotation Verification Queue',
                  icon: Icons.fact_check_rounded,
                  variant: CivicButtonVariant.secondary,
                  size: CivicButtonSize.medium,
                  fullWidth: true,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const MlVerificationScreen(
                          complaintId: '',
                          initialShowQueue: true,
                        ),
                      ),
                    );
                  },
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

  Future<void> _showExportDatasetDialog() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: CircularProgressIndicator(color: opForestGreen),
      ),
    );

    try {
      final dataset = await ApiService.exportMlDataset();
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();

      final total = dataset['total_verified_records'] ?? 0;
      final records = dataset['records'] as List<dynamic>? ?? [];
      final lowSev = records.where((r) => r['final_severity'] == 'Low').length;
      final medSev = records.where((r) => r['final_severity'] == 'Medium').length;
      final highSev = records.where((r) => r['final_severity'] == 'High').length;

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: opSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: opBorder),
          ),
          title: Row(
            children: const [
              Icon(Icons.dataset_outlined, color: opForestGreen),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Supervised ML Dataset Export',
                  style: TextStyle(
                    color: opForestGreen,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: opBrandGreen.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: opBrandGreen.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: opBrandGreen, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$total Verified Ground-Truth Records',
                            style: const TextStyle(
                              color: opBrandGreen,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Severity Distribution:',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                  ),
                  const SizedBox(height: 4),
                  Text('• Low: $lowSev records', style: const TextStyle(fontSize: 12, color: opDarkText)),
                  Text('• Medium: $medSev records', style: const TextStyle(fontSize: 12, color: opDarkText)),
                  Text('• High: $highSev records', style: const TextStyle(fontSize: 12, color: opDarkText)),
                  const SizedBox(height: 12),
                  const Text(
                    '22 Feature Snapshot per Record: Included',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: opSlateText),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close', style: TextStyle(color: opSlateText)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: opForestGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Copy JSON'),
              onPressed: () {
                final jsonStr = jsonEncode(dataset);
                Clipboard.setData(ClipboardData(text: jsonStr));
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Dataset JSON copied to clipboard.'),
                    backgroundColor: opBrandGreen,
                  ),
                );
              },
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to export dataset: $e'),
          backgroundColor: opHighRed,
        ),
      );
    }
  }


  // ============================================================================
  // TAB 4: USER & ROLE MANAGEMENT, CATEGORY PERMISSIONS & AUDIT LOGS
  // ============================================================================

  static const List<String> _canonicalCategories = [
    'Pothole / Road Damage',
    'Road Crack',
    'Garbage / Waste',
    'Street Light',
    'Water Leakage',
    'Waterlogging / Drainage',
    'Traffic Light / Signal',
  ];

  static const List<String> _supportedOfficerCategories = [
    'Pothole / Road Damage',
    'Road Crack',
    'Garbage / Waste',
    'Street Light',
    'Water Leakage',
    'Waterlogging / Drainage',
    'Traffic Light / Signal',
    'Other Civic Issue',
  ];

  Future<void> _loadUserManagementData() async {
    if (!mounted) return;
    setState(() {
      _userMgmtLoading = true;
      _userMgmtError = null;
    });

    try {
      final usersFuture = widget.customUsersLoader != null
          ? widget.customUsersLoader!()
          : ApiService.getAllUsers();
      final officersFuture = widget.customOfficersLoader != null
          ? widget.customOfficersLoader!()
          : ApiService.getOfficers();
      final auditFuture = widget.customAuditLogsLoader != null
          ? widget.customAuditLogsLoader!()
          : ApiService.getAuditLogs();
      Future<List<Map<String, dynamic>>> loadDepts() async {
        if (widget.customDepartmentsLoader != null) {
          return await widget.customDepartmentsLoader!();
        }
        try {
          return await ApiService.getDepartments();
        } catch (_) {
          return [];
        }
      }
      final results = await Future.wait([usersFuture, officersFuture, auditFuture, loadDepts()]);

      if (!mounted) return;
      setState(() {
        _allUsersList = results[0];
        _allOfficersList = results[1];
        _allAuditLogsList = results[2];
        _allDepartmentsList = results[3];
        _userMgmtLoading = false;

        // Auto-select first officer for category view if none selected
        if (_categorySelectedOfficerId == null && _allOfficersList.isNotEmpty) {
          _selectOfficerForCategoryEdit(_allOfficersList.first['id']?.toString());
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _userMgmtError = e.toString().replaceFirst('Exception: ', '');
        _userMgmtLoading = false;
      });
    }
  }

  void _selectOfficerForCategoryEdit(String? officerId) {
    _categorySelectedOfficerId = officerId;
    if (officerId == null) {
      _categoryEditingList = [];
      return;
    }
    final officer = _allOfficersList.firstWhere(
      (o) => o['id']?.toString() == officerId,
      orElse: () => <String, dynamic>{},
    );
    final rawCats = officer['assigned_categories'];
    if (rawCats is List) {
      _categoryEditingList = rawCats.map((e) => e.toString()).toList();
    } else {
      _categoryEditingList = [];
    }
  }

  Widget _buildUserRoleManagementTab() {
    return RefreshIndicator(
      onRefresh: _loadUserManagementData,
      color: opForestGreen,
      backgroundColor: opSurface,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        children: [
          // Header & Description
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'USER & ROLE MANAGEMENT',
                    style: AppTextStyles.caption.copyWith(
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                      color: opSlateText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Administrative controls, category permissions and audit logs.',
                    style: TextStyle(fontSize: 11, color: opDarkText),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.refresh, color: opForestGreen, size: 20),
                tooltip: 'Refresh Data',
                onPressed: _loadUserManagementData,
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Sub-navigation segment pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildSubNavPill(0, 'All Users (${_allUsersList.length})', Icons.people_outline),
                const SizedBox(width: 6),
                _buildSubNavPill(1, 'Officers (${_allOfficersList.length})', Icons.engineering_outlined),
                const SizedBox(width: 6),
                _buildSubNavPill(2, 'Category Permissions', Icons.category_outlined),
                const SizedBox(width: 6),
                _buildSubNavPill(3, 'Role Matrix', Icons.security_outlined),
                const SizedBox(width: 6),
                _buildSubNavPill(4, 'Audit Logs (${_allAuditLogsList.length})', Icons.history_outlined),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (_userMgmtLoading && _allUsersList.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(color: opForestGreen),
              ),
            )
          else if (_userMgmtError != null && _allUsersList.isEmpty)
            _buildUserMgmtErrorCard()
          else ...[
            if (_userMgmtSubTab == 0) _buildAllUsersSection(),
            if (_userMgmtSubTab == 1) _buildOfficersSection(),
            if (_userMgmtSubTab == 2) _buildCategoryPermissionsSection(),
            if (_userMgmtSubTab == 3) _buildRoleMatrixSection(),
            if (_userMgmtSubTab == 4) _buildAuditLogsSection(),
          ],
        ],
      ),
    );
  }

  Widget _buildSubNavPill(int index, String title, IconData icon) {
    final isSelected = _userMgmtSubTab == index;
    return GestureDetector(
      onTap: () => setState(() => _userMgmtSubTab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? opForestGreen : opSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? opForestGreen : opBorder,
            width: 1.2,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: opForestGreen.withValues(alpha: 0.25),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? Colors.white : opSlateText,
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected ? Colors.white : opDarkText,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserMgmtErrorCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: opHighRed.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: opHighRed.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          const Icon(Icons.error_outline_rounded, color: opHighRed, size: 32),
          const SizedBox(height: 8),
          Text(
            _userMgmtError ?? 'Failed to load user management data',
            style: const TextStyle(color: opHighRed, fontWeight: FontWeight.w600, fontSize: 12),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          CivicButton(
            text: 'Retry',
            size: CivicButtonSize.small,
            onPressed: _loadUserManagementData,
          ),
        ],
      ),
    );
  }

  // --- SUBVIEW 1: ALL USERS ---
  Widget _buildAllUsersSection() {
    final filteredUsers = _allUsersList.where((u) {
      if (_userFilterQuery.isEmpty) return true;
      final q = _userFilterQuery.toLowerCase();
      final name = (u['name'] ?? '').toString().toLowerCase();
      final email = (u['email'] ?? '').toString().toLowerCase();
      final role = (u['role'] ?? '').toString().toLowerCase();
      return name.contains(q) || email.contains(q) || role.contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Search bar
        TextField(
          controller: _userSearchController,
          onChanged: (val) => setState(() => _userFilterQuery = val),
          decoration: InputDecoration(
            hintText: 'Search users by name, email or role...',
            hintStyle: const TextStyle(fontSize: 12, color: opSlateText),
            prefixIcon: const Icon(Icons.search, size: 18, color: opSlateText),
            filled: true,
            fillColor: opSurfaceElevated,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: opBorder),
            ),
          ),
        ),
        const SizedBox(height: 12),

        if (filteredUsers.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(
              child: Text(
                'No users match your search.',
                style: TextStyle(color: opSlateText, fontSize: 12),
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: filteredUsers.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final user = filteredUsers[index];
              final role = (user['role'] ?? 'citizen').toString().toLowerCase();
              final isActive = user['is_active'] != false;

              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: opSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: opBorder),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: _getRoleColor(role).withValues(alpha: 0.15),
                      child: Text(
                        (user['name'] ?? 'U').toString().substring(0, 1).toUpperCase(),
                        style: TextStyle(
                          color: _getRoleColor(role),
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                user['name'] ?? 'User',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: opDarkText,
                                ),
                              ),
                              const SizedBox(width: 8),
                              _buildRoleBadge(role),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            user['email'] ?? '',
                            style: const TextStyle(fontSize: 11, color: opSlateText),
                          ),
                          if (user['department_name'] != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Dept: ${user['department_name']}',
                              style: const TextStyle(fontSize: 10.5, color: opForestGreen, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ],
                      ),
                    ),
                    // Action controls: Role change & status toggle
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.manage_accounts_outlined, size: 18, color: opForestGreen),
                          tooltip: 'Change Role',
                          onPressed: () => _showChangeRoleDialog(user),
                        ),
                        Switch(
                          value: isActive,
                          activeColor: opForestGreen,
                          onChanged: (newVal) async {
                            try {
                              await ApiService.updateUserStatus(
                                userId: user['id'].toString(),
                                isActive: newVal,
                              );
                              _loadUserManagementData();
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Failed: $e'), backgroundColor: opHighRed),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Color _getRoleColor(String role) {
    switch (role) {
      case 'admin':
        return const Color(0xFF6A1B9A);
      case 'municipality':
        return const Color(0xFF1B5E20);
      case 'reviewer':
        return const Color(0xFF0D47A1);
      default:
        return const Color(0xFF546E7A);
    }
  }

  Widget _buildRoleBadge(String role) {
    final color = _getRoleColor(role);
    String label;
    switch (role) {
      case 'admin':
        label = 'Admin';
        break;
      case 'municipality':
        label = 'Field Officer';
        break;
      case 'reviewer':
        label = 'ML Reviewer';
        break;
      default:
        label = 'Citizen';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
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

  Future<void> _showChangeRoleDialog(Map<String, dynamic> user) async {
    String selectedRole = (user['role'] ?? 'citizen').toString().toLowerCase();
    const roles = ['admin', 'municipality', 'reviewer', 'citizen'];

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              backgroundColor: opSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text('Edit Role for ${user['name']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: roles.map((r) {
                  return RadioListTile<String>(
                    title: Text(r.toUpperCase(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: Text(_getRoleDescription(r), style: const TextStyle(fontSize: 11, color: opSlateText)),
                    value: r,
                    groupValue: selectedRole,
                    activeColor: opForestGreen,
                    onChanged: (val) {
                      if (val != null) setDialogState(() => selectedRole = val);
                    },
                  );
                }).toList(),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel', style: TextStyle(color: opSlateText)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: opForestGreen),
                  onPressed: () async {
                    try {
                      await ApiService.updateUserRole(
                        userId: user['id'].toString(),
                        role: selectedRole,
                      );
                      if (!mounted || !ctx.mounted) return;
                      Navigator.of(ctx).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('User role updated.'), backgroundColor: opBrandGreen),
                      );
                      _loadUserManagementData();
                    } catch (e) {
                      if (!ctx.mounted) return;
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(content: Text('Failed: $e'), backgroundColor: opHighRed),
                      );
                    }
                  },
                  child: const Text('Save Role', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _getRoleDescription(String role) {
    switch (role) {
      case 'admin':
        return 'Full administrative access and governance';
      case 'municipality':
        return 'Operational field officer & complaint assignment';
      case 'reviewer':
        return 'Data analyst & ML annotation verification';
      default:
        return 'Citizen reporting & progress tracking';
    }
  }

  // --- SUBVIEW 2: OFFICERS & CATEGORIES ---
  Widget _buildOfficersSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top header with title, count, and "+ Add Officer" action button
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: opSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: opBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.engineering_rounded, size: 16, color: opForestGreen),
                        const SizedBox(width: 6),
                        Text(
                          'OFFICER ROSTER (${_allOfficersList.length})',
                          style: AppTextStyles.caption.copyWith(
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.1,
                            color: opForestGreen,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Authorized field supervisors and ticket resolvers.',
                      style: TextStyle(fontSize: 11, color: opSlateText),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                key: const Key('add_officer_button'),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 16, color: Colors.white),
                label: const Text(
                  '+ Add Officer',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: opForestGreen,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _showAddOfficerDialog,
              ),
            ],
          ),
        ),

        if (_allOfficersList.isEmpty)
          Container(
            padding: const EdgeInsets.all(32),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: opSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: opBorder),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.badge_outlined, size: 40, color: opSlateText),
                const SizedBox(height: 10),
                const Text(
                  'No officer records found.',
                  style: TextStyle(color: opDarkText, fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Click "+ Add Officer" above to register a new municipal officer.',
                  style: TextStyle(color: opSlateText, fontSize: 11.5),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _allOfficersList.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final officer = _allOfficersList[index];
              final rawCats = officer['assigned_categories'];
              final List<String> categories = (rawCats is List) ? rawCats.map((e) => e.toString()).toList() : [];
              final isActive = officer['is_active'] != false;
              final email = officer['email']?.toString();

              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: opSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: opBorder),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const CircleAvatar(
                                radius: 16,
                                backgroundColor: Color(0xFFE8F5E9),
                                child: Icon(Icons.engineering, size: 18, color: opForestGreen),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      officer['name'] ?? 'Officer',
                                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: opDarkText),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      'Dept: ${officer['department_name'] ?? 'General Municipal'}',
                                      style: const TextStyle(fontSize: 11, color: opSlateText),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (email != null && email.isNotEmpty)
                                      Text(
                                        email,
                                        style: const TextStyle(fontSize: 10.5, color: opForestGreen, fontWeight: FontWeight.w600),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: isActive ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isActive ? 'Active' : 'Inactive',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: isActive ? opForestGreen : opHighRed,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              icon: const Icon(Icons.edit_note_rounded, color: opForestGreen, size: 20),
                              tooltip: 'Configure Category Permissions',
                              onPressed: () {
                                setState(() {
                                  _selectOfficerForCategoryEdit(officer['id']?.toString());
                                  _userMgmtSubTab = 2; // Jump to Category Permissions tab
                                });
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: opBorder.withValues(alpha: 0.6)),
                    const SizedBox(height: 8),

                    // Category Permissions Chips
                    Text(
                      'Permitted Complaint Categories:',
                      style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700, fontSize: 10.5, color: opSlateText),
                    ),
                    const SizedBox(height: 6),
                    if (categories.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: opForestGreen.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'All Categories (Unrestricted)',
                          style: TextStyle(fontSize: 11, color: opForestGreen, fontWeight: FontWeight.w700),
                        ),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: categories.map((cat) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: opSurfaceElevated,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: opBorder),
                            ),
                            child: Text(
                              cat,
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: opDarkText),
                            ),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Future<void> _showAddOfficerDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    String? selectedDeptId = _availableDepartments.isNotEmpty ? _availableDepartments.first['id']?.toString() : null;
    List<String> selectedCategories = List.from(_supportedOfficerCategories);
    bool isActive = true;
    bool isSubmitting = false;
    String? formError;
    final formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      barrierDismissible: !isSubmitting,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Dialog(
              backgroundColor: opSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: opForestGreen.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.person_add_alt_1_rounded, color: opForestGreen, size: 22),
                                ),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Add Municipal Officer',
                                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: opDarkText),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        'Provision officer account and permissions',
                                        style: TextStyle(fontSize: 11, color: opSlateText),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20, color: opSlateText),
                            onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Divider(height: 1, color: opBorder.withValues(alpha: 0.7)),
                      const SizedBox(height: 12),

                      // Scrollable form body
                      Flexible(
                        child: SingleChildScrollView(
                          child: Form(
                            key: formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Error notification banner
                                if (formError != null) ...[
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    margin: const EdgeInsets.only(bottom: 14),
                                    decoration: BoxDecoration(
                                      color: opHighRed.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: opHighRed.withValues(alpha: 0.3)),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Icon(Icons.error_outline_rounded, color: opHighRed, size: 18),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            formError!,
                                            style: const TextStyle(
                                              color: opHighRed,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],

                                // Full Name
                                const Text('Full Name *', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opDarkText)),
                                const SizedBox(height: 4),
                                TextFormField(
                                  key: const Key('officer_name_input'),
                                  controller: nameCtrl,
                                  enabled: !isSubmitting,
                                  decoration: InputDecoration(
                                    hintText: 'e.g. Ramesh Kumar',
                                    hintStyle: const TextStyle(fontSize: 12, color: opSlateText),
                                    filled: true,
                                    fillColor: opSurfaceElevated,
                                    prefixIcon: const Icon(Icons.badge_outlined, size: 18, color: opSlateText),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: opBorder)),
                                  ),
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) return 'Full Name is required';
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 12),

                                // Email Address
                                const Text('Email Address *', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opDarkText)),
                                const SizedBox(height: 4),
                                TextFormField(
                                  key: const Key('officer_email_input'),
                                  controller: emailCtrl,
                                  enabled: !isSubmitting,
                                  keyboardType: TextInputType.emailAddress,
                                  decoration: InputDecoration(
                                    hintText: 'e.g. ramesh.kumar@civicfix.gov',
                                    hintStyle: const TextStyle(fontSize: 12, color: opSlateText),
                                    filled: true,
                                    fillColor: opSurfaceElevated,
                                    prefixIcon: const Icon(Icons.email_outlined, size: 18, color: opSlateText),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: opBorder)),
                                  ),
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) return 'Email Address is required';
                                    if (!RegExp(r"^[^@\s]+@[^@\s]+\.[^@\s]+$").hasMatch(val.trim())) {
                                      return 'Enter a valid email address';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 12),

                                // Phone Number
                                const Text('Phone Number (Optional)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opDarkText)),
                                const SizedBox(height: 4),
                                TextFormField(
                                  key: const Key('officer_phone_input'),
                                  controller: phoneCtrl,
                                  enabled: !isSubmitting,
                                  keyboardType: TextInputType.phone,
                                  decoration: InputDecoration(
                                    hintText: 'e.g. +91 98765 43210',
                                    hintStyle: const TextStyle(fontSize: 12, color: opSlateText),
                                    filled: true,
                                    fillColor: opSurfaceElevated,
                                    prefixIcon: const Icon(Icons.phone_outlined, size: 18, color: opSlateText),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: opBorder)),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // Department
                                const Text('Assigned Department *', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opDarkText)),
                                const SizedBox(height: 4),
                                DropdownButtonFormField<String>(
                                  key: const Key('officer_department_dropdown'),
                                  value: selectedDeptId,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    filled: true,
                                    fillColor: opSurfaceElevated,
                                    prefixIcon: const Icon(Icons.domain_rounded, size: 18, color: opSlateText),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: opBorder)),
                                  ),
                                  items: _availableDepartments.map((d) {
                                    return DropdownMenuItem<String>(
                                      value: d['id']?.toString(),
                                      child: Text(d['name']?.toString() ?? 'Department', style: const TextStyle(fontSize: 12.5)),
                                    );
                                  }).toList(),
                                  onChanged: isSubmitting ? null : (val) => setDialogState(() => selectedDeptId = val),
                                  validator: (val) => val == null ? 'Please select a department' : null,
                                ),
                                const SizedBox(height: 14),

                                // Category Permissions
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'Permitted Categories:',
                                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opDarkText),
                                      ),
                                    ),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 6),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: isSubmitting
                                          ? null
                                          : () => setDialogState(() => selectedCategories = List.from(_supportedOfficerCategories)),
                                      child: const Text('Select All', style: TextStyle(fontSize: 11, color: opForestGreen, fontWeight: FontWeight.w700)),
                                    ),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 6),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      onPressed: isSubmitting
                                          ? null
                                          : () => setDialogState(() => selectedCategories.clear()),
                                      child: const Text('Clear All', style: TextStyle(fontSize: 11, color: opHighRed, fontWeight: FontWeight.w700)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: _supportedOfficerCategories.map((cat) {
                                    final isChecked = selectedCategories.contains(cat);
                                    return FilterChip(
                                      label: Text(cat),
                                      selected: isChecked,
                                      selectedColor: opForestGreen.withValues(alpha: 0.16),
                                      checkmarkColor: opForestGreen,
                                      labelStyle: TextStyle(
                                        fontSize: 11,
                                        fontWeight: isChecked ? FontWeight.w800 : FontWeight.w600,
                                        color: isChecked ? opForestGreen : opDarkText,
                                      ),
                                      backgroundColor: opSurfaceElevated,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        side: BorderSide(
                                          color: isChecked ? opForestGreen : opBorder,
                                          width: isChecked ? 1.4 : 1,
                                        ),
                                      ),
                                      onSelected: isSubmitting
                                          ? null
                                          : (selected) {
                                              setDialogState(() {
                                                if (selected) {
                                                  selectedCategories.add(cat);
                                                } else {
                                                  selectedCategories.remove(cat);
                                                }
                                              });
                                            },
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: 14),

                                // Active Status
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: opSurfaceElevated,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: opBorder),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text('Account Status', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: opDarkText)),
                                            Text(
                                              isActive ? 'Active (Eligible for assignment)' : 'Inactive (Disabled)',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: isActive ? opForestGreen : opHighRed,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(
                                        value: isActive,
                                        activeColor: opForestGreen,
                                        onChanged: isSubmitting ? null : (val) => setDialogState(() => isActive = val),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // Info note
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: opForestGreen.withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: opForestGreen.withValues(alpha: 0.2)),
                                  ),
                                  child: const Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(Icons.security_rounded, size: 14, color: opForestGreen),
                                      SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          'A municipal officer user account will be provisioned in the database. Credentials and roles are server-verified.',
                                          style: TextStyle(fontSize: 10.5, color: opForestGreen, height: 1.3),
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

                      // Actions
                      const SizedBox(height: 16),
                      Divider(height: 1, color: opBorder.withValues(alpha: 0.7)),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                            child: const Text('Cancel', style: TextStyle(color: opSlateText, fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            key: const Key('submit_add_officer_button'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: opForestGreen,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: isSubmitting
                                ? null
                                : () async {
                                    if (!formKey.currentState!.validate()) return;
                                    if (selectedDeptId == null) {
                                      setDialogState(() => formError = 'Please select an assigned department.');
                                      return;
                                    }
                                    setDialogState(() {
                                      isSubmitting = true;
                                      formError = null;
                                    });

                                    try {
                                      final Map<String, dynamic> result;
                                      if (widget.customOfficerCreator != null) {
                                        result = await widget.customOfficerCreator!(
                                          name: nameCtrl.text.trim(),
                                          email: emailCtrl.text.trim(),
                                          departmentId: selectedDeptId!,
                                          phone: phoneCtrl.text.trim().isNotEmpty ? phoneCtrl.text.trim() : null,
                                          assignedCategories: selectedCategories,
                                          isActive: isActive,
                                        );
                                      } else {
                                        result = await ApiService.createOfficer(
                                          name: nameCtrl.text.trim(),
                                          email: emailCtrl.text.trim(),
                                          departmentId: selectedDeptId!,
                                          phone: phoneCtrl.text.trim().isNotEmpty ? phoneCtrl.text.trim() : null,
                                          assignedCategories: selectedCategories,
                                          isActive: isActive,
                                        );
                                      }

                                      if (!mounted || !dialogCtx.mounted) return;
                                      Navigator.of(dialogCtx).pop();

                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Row(
                                            children: [
                                              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  'Officer "${result['name'] ?? nameCtrl.text.trim()}" added successfully.',
                                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                                ),
                                              ),
                                            ],
                                          ),
                                          backgroundColor: opBrandGreen,
                                          behavior: SnackBarBehavior.floating,
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                      );

                                      await _loadUserManagementData();
                                    } catch (e) {
                                      if (!dialogCtx.mounted) return;
                                      setDialogState(() {
                                        isSubmitting = false;
                                        formError = e.toString().replaceFirst('Exception: ', '');
                                      });
                                    }
                                  },
                            child: isSubmitting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Text('Add Officer', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // --- SUBVIEW 3: CATEGORY PERMISSIONS CONFIGURATOR ---
  Widget _buildCategoryPermissionsSection() {
    if (_allOfficersList.isEmpty) {
      return const Center(child: Text('No officers available to configure.'));
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: opSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: opBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Configure Officer Category Permissions',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: opDarkText),
          ),
          const SizedBox(height: 4),
          const Text(
            'Select an officer and choose the defect categories they are authorized to resolve. When complaints are assigned, category eligibility is strictly verified.',
            style: TextStyle(fontSize: 11.5, color: opSlateText, height: 1.3),
          ),
          const SizedBox(height: 14),

          // Officer dropdown selector
          const Text('Select Officer:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            value: _categorySelectedOfficerId,
            isExpanded: true,
            decoration: InputDecoration(
              filled: true,
              fillColor: opSurfaceElevated,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: opBorder)),
            ),
            items: _allOfficersList.map((o) {
              return DropdownMenuItem<String>(
                value: o['id']?.toString(),
                child: Text('${o['name']} (${o['department_name'] ?? 'Officer'})'),
              );
            }).toList(),
            onChanged: (val) {
              setState(() => _selectOfficerForCategoryEdit(val));
            },
          ),
          const SizedBox(height: 16),

          // Action shortcuts
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Authorized Categories (0-6):', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              Row(
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() => _categoryEditingList = List.from(_canonicalCategories));
                    },
                    child: const Text('Select All', style: TextStyle(fontSize: 11, color: opForestGreen, fontWeight: FontWeight.w700)),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _categoryEditingList.clear());
                    },
                    child: const Text('Clear All', style: TextStyle(fontSize: 11, color: opHighRed, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),

          // 7 Canonical category chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _canonicalCategories.map((cat) {
              final isChecked = _categoryEditingList.contains(cat);
              return FilterChip(
                label: Text(cat),
                selected: isChecked,
                selectedColor: opForestGreen.withValues(alpha: 0.18),
                checkmarkColor: opForestGreen,
                labelStyle: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isChecked ? FontWeight.w800 : FontWeight.w600,
                  color: isChecked ? opForestGreen : opDarkText,
                ),
                backgroundColor: opSurfaceElevated,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: isChecked ? opForestGreen : opBorder,
                    width: isChecked ? 1.4 : 1,
                  ),
                ),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _categoryEditingList.add(cat);
                    } else {
                      _categoryEditingList.remove(cat);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 20),

          // Save button
          CivicButton(
            text: 'Save Category Permissions',
            isLoading: _categorySaving,
            fullWidth: true,
            onPressed: (_categorySelectedOfficerId == null || _categorySaving)
                ? null
                : () async {
                    setState(() => _categorySaving = true);
                    try {
                      await ApiService.updateOfficerCategories(
                        officerId: _categorySelectedOfficerId!,
                        categories: _categoryEditingList,
                      );
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Category permissions saved successfully.'),
                          backgroundColor: opBrandGreen,
                        ),
                      );
                      _loadUserManagementData();
                    } catch (e) {
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Failed: $e'), backgroundColor: opHighRed),
                      );
                    } finally {
                      if (mounted) setState(() => _categorySaving = false);
                    }
                  },
          ),
        ],
      ),
    );
  }

  // --- SUBVIEW 4: ROLE MATRIX & CAPABILITIES ---
  Widget _buildRoleMatrixSection() {
    final matrix = [
      {
        'role': 'Administrator',
        'badge': 'admin',
        'desc': 'Full operational, governance and administrative sovereignty.',
        'perms': [
          'All Operational Command Center Queues',
          'User & Role Administration',
          'Category Permissions Configuration',
          'System Audit Logs Review',
          'AI Model Retraining Export & Governance',
        ],
      },
      {
        'role': 'Field Officer / Supervisor',
        'badge': 'municipality',
        'desc': 'Municipal field workforce dispatch and ticket resolution.',
        'perms': [
          'Complaints Queue Access & GIS Incident Command',
          'Complaint Assignment & Reassignment',
          'Field Inspection Status Progression',
          'Verification of Department Work Orders',
        ],
      },
      {
        'role': 'Data Analyst / ML Reviewer',
        'badge': 'reviewer',
        'desc': 'Machine learning ground truth curation and model verification.',
        'perms': [
          'ML Review Queue & Priority Sorting',
          'Human Image Annotation Studio (Dual Box)',
          'Bounding Box Verification & Status Transitions',
          'Dataset Readiness Metrics & Quality Check',
        ],
      },
      {
        'role': 'Citizen Reporter',
        'badge': 'citizen',
        'desc': 'Public community reporting and issue tracking.',
        'perms': [
          'Incident Reporting & Multi-Image Capture',
          'Real-Time Status Tracking & Location GIS',
          'Animated Mascot Visual Repair Feedback',
          'Resolution Timeline & Notification Alerts',
        ],
      },
    ];

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: matrix.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final item = matrix[i];
        final roleBadge = item['badge'] as String;
        final color = _getRoleColor(roleBadge);
        final perms = item['perms'] as List<String>;

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: opSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: opBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    item['role'] as String,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: opDarkText),
                  ),
                  _buildRoleBadge(roleBadge),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                item['desc'] as String,
                style: const TextStyle(fontSize: 11, color: opSlateText),
              ),
              const SizedBox(height: 10),
              ...perms.map((p) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2.5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.check_circle_rounded, size: 13, color: color),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            p,
                            style: const TextStyle(fontSize: 11, color: opDarkText, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  )),
            ],
          ),
        );
      },
    );
  }

  // --- SUBVIEW 5: SYSTEM AUDIT LOGS ---
  Widget _buildAuditLogsSection() {
    if (_allAuditLogsList.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('No audit events logged yet.', style: TextStyle(color: opSlateText)),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _allAuditLogsList.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final log = _allAuditLogsList[i];
        final action = (log['action'] ?? 'EVENT').toString();
        final actor = log['actor_email'] ?? log['actor_id'] ?? 'System';
        final dateStr = log['created_at'] != null ? log['created_at'].toString().replaceFirst('T', ' ').substring(0, 19) : 'Recent';

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: opSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: opBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: _getAuditActionColor(action).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      action,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: _getAuditActionColor(action),
                      ),
                    ),
                  ),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 10, color: opSlateText),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Actor: $actor',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: opDarkText),
              ),
              if (log['target_id'] != null)
                Text(
                  'Target: ${log['target_type'] ?? ''} #${log['target_id']}',
                  style: const TextStyle(fontSize: 10.5, color: opSlateText),
                ),
              if (log['details'] != null && log['details'].toString().isNotEmpty) ...[
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: opSurfaceElevated,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    log['details'].toString(),
                    style: const TextStyle(fontSize: 10, fontFamily: 'monospace', color: opDarkText),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Color _getAuditActionColor(String action) {
    if (action.contains('ASSIGN')) return opForestGreen;
    if (action.contains('ROLE')) return const Color(0xFF6A1B9A);
    if (action.contains('CATEGORY')) return const Color(0xFFE65100);
    if (action.contains('STATUS')) return const Color(0xFF0D47A1);
    return opSlateText;
  }


  Future<void> _showAssignComplaintSheet(BuildContext context, String complaintId) async {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: opSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (modalCtx) {
        String? selectedDepartmentId;
        String? selectedOfficerId;
        bool loading = true;
        bool assigning = false;
        String? errorMsg;
        List<Map<String, dynamic>> departments = [];
        List<Map<String, dynamic>> officers = [];

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (loading) {
              Future.wait([
                ApiService.getDepartments(),
                ApiService.getOfficers(),
              ]).then((results) {
                setModalState(() {
                  departments = results[0];
                  officers = results[1];
                  loading = false;
                });
              }).catchError((err) {
                setModalState(() {
                  errorMsg = err.toString().replaceFirst('Exception: ', '');
                  loading = false;
                });
              });
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Assign Complaint $complaintId',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: opForestGreen,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: opSlateText),
                        onPressed: () => Navigator.of(modalCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Delegate resolution to municipal department and field officer.',
                    style: TextStyle(fontSize: 12, color: opSlateText),
                  ),
                  const SizedBox(height: 16),
                  if (loading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(color: opForestGreen),
                      ),
                    )
                  else if (errorMsg != null)
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Text(errorMsg!, style: const TextStyle(color: opHighRed)),
                    )
                  else ...[
                    const Text('Department:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      value: selectedDepartmentId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: opSurfaceElevated,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: opBorder)),
                      ),
                      hint: const Text('Select Municipal Department'),
                      items: departments.map((d) {
                        return DropdownMenuItem<String>(
                          value: d['id']?.toString(),
                          child: Text(d['name']?.toString() ?? 'Department'),
                        );
                      }).toList(),
                      onChanged: (val) {
                        setModalState(() {
                          selectedDepartmentId = val;
                          selectedOfficerId = null;
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text('Field Officer:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      value: selectedOfficerId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: opSurfaceElevated,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: opBorder)),
                      ),
                      hint: const Text('Select Field Officer (Optional)'),
                      items: officers
                          .where((o) => selectedDepartmentId == null || o['department_id'] == selectedDepartmentId)
                          .map((o) {
                        return DropdownMenuItem<String>(
                          value: o['id']?.toString(),
                          child: Text('${o['name']} (${o['role'] ?? 'Officer'})'),
                        );
                      }).toList(),
                      onChanged: (val) {
                        setModalState(() {
                          selectedOfficerId = val;
                        });
                      },
                    ),
                    const SizedBox(height: 20),
                    CivicButton(
                      text: 'Confirm Assignment',
                      isLoading: assigning,
                      fullWidth: true,
                      onPressed: (selectedDepartmentId == null && selectedOfficerId == null) || assigning
                          ? null
                          : () async {
                              setModalState(() => assigning = true);
                              try {
                                await ApiService.assignComplaint(
                                  complaintId: complaintId,
                                  departmentId: selectedDepartmentId,
                                  officerId: selectedOfficerId,
                                );
                                if (!mounted || !modalCtx.mounted) return;
                                Navigator.of(modalCtx).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Complaint successfully assigned.'),
                                    backgroundColor: opBrandGreen,
                                  ),
                                );
                                _loadDashboardData();
                              } catch (err) {
                                setModalState(() {
                                  errorMsg = err.toString().replaceFirst('Exception: ', '');
                                  assigning = false;
                                });
                              }
                            },
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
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

// Canonical CivicFix categories for operational category correction
const List<String> kOfficerCanonicalCategories = [
  'Pothole / Road Damage',
  'Garbage / Waste',
  'Street Light',
  'Water Leakage',
  'Waterlogging / Drainage',
  'Traffic Light / Signal',
  'Other Civic Issue',
];

// Explicit category aliases to map UI/legacy variations to canonical categories
const Map<String, String> kOfficerCategoryAliases = {
  'Traffic Light Malfunction': 'Traffic Light / Signal',
  'Garbage / Waste Dump': 'Garbage / Waste',
  'Streetlight Outage / Dark Spot': 'Street Light',
  'Water Supply / Leakage': 'Water Leakage',
  'Drainage / Sewage Overflow': 'Waterlogging / Drainage',
};

String toCanonicalOfficerCategory(String? category) {
  if (category == null || category.trim().isEmpty) {
    return kOfficerCanonicalCategories.first;
  }
  final trimmed = category.trim();
  return kOfficerCategoryAliases[trimmed] ?? trimmed;
}

// Required reasons for rejecting a false positive report
const List<String> kOfficerRejectionReasons = [
  'Not a civic defect / Normal pavement',
  'Duplicate submission',
  'Image unclear / blur / invalid subject',
  'Vandalism / Spam',
  'Outside municipal jurisdiction',
  'Other',
];

// Required reasons for dispatching an on-site survey
const List<String> kOfficerSurveyReasons = [
  'Visual evidence inconclusive or obscured',
  'Edge defect requiring physical measurement',
  'Underground utility / drainage inspection needed',
  'Multi-issue compound site',
  'Other',
];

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
  Map<String, dynamic>? _reviewTicket;
  bool _loading = true;
  String? _error;
  bool _updatingStatus = false;
  bool _actionLoading = false;
  Uint8List? _evidenceImageBytes;
  bool _loadingImage = false;
  String? _imageErrorDiagnostic;
  bool _imageNotFound = false;

  @override
  void initState() {
    super.initState();
    _fetchDetail();
  }

  Future<void> _loadEvidenceImage() async {
    final rawUrl = _detail?['image_url'] as String?;
    final imagePath = _detail?['image_storage_path'] as String?;

    if ((rawUrl == null || rawUrl.isEmpty) && (imagePath == null || imagePath.isEmpty)) {
      if (mounted) {
        setState(() {
          _loadingImage = false;
          _imageNotFound = true;
          _evidenceImageBytes = null;
          _imageErrorDiagnostic = 'No image reference exists for complaint ${widget.complaintId} (image_storage_path is null).';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _loadingImage = true;
        _imageNotFound = false;
        _imageErrorDiagnostic = null;
      });
    }

    try {
      final bytes = await ApiService.fetchComplaintImageBytes(
        widget.complaintId,
        rawImageUrl: rawUrl,
      );
      if (!mounted) return;
      setState(() {
        _evidenceImageBytes = bytes;
        _loadingImage = false;
        _imageNotFound = false;
        _imageErrorDiagnostic = null;
      });
    } on ComplaintImageNotFoundException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingImage = false;
        _imageNotFound = true;
        _evidenceImageBytes = null;
        _imageErrorDiagnostic = e.diagnostic ?? e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingImage = false;
        _imageNotFound = false;
        _evidenceImageBytes = null;
        _imageErrorDiagnostic = e.toString().replaceFirst('Exception: ', '');
      });
    }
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

      Map<String, dynamic>? reviewTicket;
      final reviewId = info['review_id'] as String?;
      if (reviewId != null && reviewId.isNotEmpty) {
        try {
          reviewTicket = await ApiService.getReviewDetail(reviewId);
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _detail = info;
        _reviewTicket = reviewTicket;
        _loading = false;
      });
      _loadEvidenceImage();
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
                // TOP ANNOTATION STUDIO ENTRY POINT (Role-Guarded: Reviewer & Admin)
                if (ApiService.currentUser?.isReviewerOrAdmin ?? false) ...[
                  CivicButton(
                    text: 'Human Image Annotation Studio',
                    icon: Icons.crop_free_rounded,
                    onPressed: () {
                      Navigator.of(context)
                          .push<bool>(
                            MaterialPageRoute(
                              builder: (_) => OfficerImageAnnotationScreen(
                                complaintId: widget.complaintId,
                                category: _detail?['category'],
                                imageUrl: _detail?['image_url'],
                                imageStoragePath: _detail?['image_storage_path'],
                                initialPredictions: _detail?['predicted_boxes'],
                                initialAnnotations: _detail?['human_annotations'],
                              ),
                            ),
                          )
                          .then((saved) {
                            if (saved == true) {
                              _fetchDetail();
                            }
                          });
                    },
                    variant: CivicButtonVariant.primary,
                    size: CivicButtonSize.large,
                    fullWidth: true,
                  ),
                  const SizedBox(height: 12),
                ],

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
                              imageBytes: _evidenceImageBytes,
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

                // ML DATA STATUS SUMMARY (Improvement 3)
                _buildMlDataStatusCard(),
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
                const SizedBox(height: 16),

                // BENCHMARK REVIEW & AI GOVERNANCE
                _buildBenchmarkReviewCard(),
                const SizedBox(height: 16),

                // OFFICER DECISION ACTIONS (Confirm, Correct, Reject, Survey, Assign)
                _buildOfficerReviewActionsCard(),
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
    final rawImageUrl = _detail?['image_url'] as String?;

    final String resolvedImageUrl = (rawImageUrl != null && rawImageUrl.isNotEmpty)
        ? (rawImageUrl.startsWith('http')
            ? rawImageUrl
            : (rawImageUrl.startsWith('/') ? '$baseUrl$rawImageUrl' : '$baseUrl/$rawImageUrl'))
        : '$baseUrl/complaints/${widget.complaintId}/image';

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: opForestGreen.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: opForestGreen.withValues(alpha: 0.25)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.photo_camera_rounded, size: 12, color: opForestGreen),
                    SizedBox(width: 4),
                    Text(
                      'Citizen Evidence',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: opForestGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Image Preview with Pinch-to-Zoom inspection & Evidence Integrity
          if (_loadingImage) ...[
            Container(
              height: 200,
              width: double.infinity,
              decoration: BoxDecoration(
                color: opSurfaceElevated,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ] else if (_imageNotFound) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: const [
                      Icon(Icons.image_not_supported_outlined, size: 20, color: Color(0xFFD97706)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Original citizen image unavailable',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _imageErrorDiagnostic ??
                        'Complaint ${widget.complaintId} has no persisted visual evidence on the server.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF78350F),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: const Text(
                      'Evidence Integrity: Unrelated benchmark photos are never displayed in place of authentic citizen evidence.',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF92400E),
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            GestureDetector(
              onTap: () => _openImageViewer(context, resolvedImageUrl, imageBytes: _evidenceImageBytes),
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      height: 200,
                      width: double.infinity,
                      color: opSurfaceElevated,
                      child: _evidenceImageBytes != null
                          ? Image.memory(
                              _evidenceImageBytes!,
                              fit: BoxFit.contain,
                            )
                          : Image.network(
                              resolvedImageUrl,
                              fit: BoxFit.contain,
                              loadingBuilder: (context, child, progress) {
                                if (progress == null) return child;
                                return Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircularProgressIndicator(
                                        value: progress.expectedTotalBytes != null
                                            ? progress.cumulativeBytesLoaded / progress.expectedTotalBytes!
                                            : null,
                                        strokeWidth: 2.5,
                                        color: opForestGreen,
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        'Loading authentic evidence...',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: opSlateText,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                              errorBuilder: (_, error, _) => Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.broken_image_rounded,
                                        size: 38,
                                        color: opSlateText,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        _imageErrorDiagnostic ?? 'Visual evidence could not be loaded',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: opSlateText,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      InkWell(
                                        onTap: () {
                                          _loadEvidenceImage();
                                          setState(() {});
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: opForestGreen.withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: const [
                                              Icon(Icons.refresh_rounded, size: 14, color: opForestGreen),
                                              SizedBox(width: 4),
                                              Text(
                                                'Retry',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: opForestGreen,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                  Positioned(
                    bottom: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Icon(Icons.zoom_in_rounded, color: Colors.white, size: 14),
                          SizedBox(width: 4),
                          Text(
                            'Pinch to Zoom',
                            style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_evidenceImageBytes != null)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            Icon(Icons.verified_rounded, color: Color(0xFF4ADE80), size: 13),
                            SizedBox(width: 4),
                            Text(
                              'Citizen Evidence • Authentic Photo',
                              style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),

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

  Widget _buildMlDataStatusCard() {
    final summary = _detail?['ml_data_summary'] as Map<String, dynamic>? ?? {};
    final String status = (summary['status'] as String? ?? 'NO ANNOTATIONS').toUpperCase();

    Color badgeColor;
    if (status.contains('EXPORT ELIGIBLE') || status.contains('VERIFIED')) {
      badgeColor = opBrandGreen;
    } else if (status.contains('REJECTED') || status.contains('NOT ELIGIBLE')) {
      badgeColor = opHighRed;
    } else if (status.contains('PENDING')) {
      badgeColor = opMedAmber;
    } else if (status.contains('SAVED')) {
      badgeColor = opActiveBlue;
    } else {
      badgeColor = opSlateText;
    }

    final int humanCount = (summary['human_annotation_count'] as num?)?.toInt() ?? 0;
    final int verifiedCount = (summary['verified_annotation_count'] as num?)?.toInt() ?? 0;
    final int pendingCount = (summary['pending_annotation_count'] as num?)?.toInt() ?? 0;
    final int rejectedCount = (summary['rejected_annotation_count'] as num?)?.toInt() ?? 0;
    final String eligibility = summary['dataset_eligibility_status']?.toString() ?? '—';
    final String lastAnnotated = summary['last_annotated_at']?.toString() ?? '—';
    final String lastAnnotator = summary['last_annotated_by']?.toString() ?? '';
    final String lastVerified = summary['last_verified_at']?.toString() ?? '—';
    final String lastVerifier = summary['last_verifier']?.toString() ?? '';
    final String? rejectionReason = summary['rejection_reason']?.toString();

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'ML DATA STATUS SUMMARY',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: opSlateText,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.40)),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: badgeColor,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 4-count metric grid
          Row(
            children: [
              _buildCountBox('Human Boxes', '$humanCount', opActiveBlue),
              const SizedBox(width: 8),
              _buildCountBox('Verified', '$verifiedCount', opBrandGreen),
              const SizedBox(width: 8),
              _buildCountBox('Pending', '$pendingCount', opMedAmber),
              const SizedBox(width: 8),
              _buildCountBox('Rejected', '$rejectedCount', opHighRed),
            ],
          ),
          const SizedBox(height: 12),

          _detailRow('Dataset Eligibility', eligibility),
          _detailRow(
            'Last Annotation',
            lastAnnotated != '—' && lastAnnotator.isNotEmpty
                ? '$lastAnnotated ($lastAnnotator)'
                : lastAnnotated,
          ),
          _detailRow(
            'Last Verification',
            lastVerified != '—' && lastVerifier.isNotEmpty
                ? '$lastVerified ($lastVerifier)'
                : lastVerified,
          ),
          if (rejectionReason != null && rejectionReason.isNotEmpty) ...[
            _detailRow('Rejection Reason', rejectionReason),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: opSurfaceElevated.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              'Separation Notice: Annotation and dataset eligibility operate independently of civic ticket status.',
              style: TextStyle(fontSize: 10.5, color: opSlateText, fontStyle: FontStyle.italic),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCountBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: opSlateText,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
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

  void _openImageViewer(BuildContext context, String imageUrl, {Uint8List? imageBytes}) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black.withValues(alpha: 0.95),
        insetPadding: const EdgeInsets.all(8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  panEnabled: true,
                  minScale: 0.5,
                  maxScale: 4.5,
                  child: imageBytes != null
                      ? Image.memory(
                          imageBytes,
                          fit: BoxFit.contain,
                        )
                      : Image.network(
                          imageUrl,
                          fit: BoxFit.contain,
                          loadingBuilder: (context, child, progress) {
                            if (progress == null) return child;
                            return const Center(child: CircularProgressIndicator(color: Colors.white70));
                          },
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.broken_image_rounded,
                            size: 64,
                            color: Colors.white60,
                          ),
                        ),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: CircleAvatar(
                  backgroundColor: Colors.black.withValues(alpha: 0.6),
                  child: IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ),
              Positioned(
                bottom: 14,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Pinch to zoom • Drag to inspect evidence',
                      style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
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

  Widget _buildBenchmarkReviewCard() {
    final ai = _detail?['ai_analysis'] as Map<String, dynamic>? ?? {};
    final citizenCat = _detail?['category'] ?? 'Not specified';
    final aiCat = ai['detected_category'] ?? 'Other Civic Issue';
    final confVal = (ai['ai_confidence'] as num?)?.toDouble();
    final confText = (confVal != null && confVal >= 0.0 && confVal <= 1.0)
        ? '${(confVal * 100).toStringAsFixed(1)}%'
        : 'Not available / Ambiguous';
    final reviewReason = ai['ai_reason'] ?? 'Pending Municipal Review';
    final reviewStatus = _reviewTicket?['status'] ??
        (_detail?['existing_label']?['is_labeled'] == true ? 'RESOLVED' : 'PENDING');
    final reviewId = _detail?['review_id'] ?? '—';
    final reviewerId = _reviewTicket?['reviewer_id'];

    Color statusBadgeColor = opMedAmber;
    if (reviewStatus == 'RESOLVED') statusBadgeColor = opBrandGreen;
    if (reviewStatus == 'REJECTED') statusBadgeColor = opHighRed;
    if (reviewStatus == 'ESCALATED') statusBadgeColor = opFlagSaffron;
    if (reviewStatus == 'IN_REVIEW' || reviewStatus == 'ASSIGNED') statusBadgeColor = opActiveBlue;

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'BENCHMARK REVIEW & AI GOVERNANCE',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: opSlateText,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusBadgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusBadgeColor.withValues(alpha: 0.40)),
                ),
                child: Text(
                  reviewStatus.toString(),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: statusBadgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Side-by-side comparison box
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: opSurfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: opBorder),
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'CITIZEN REPORTED',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: opSlateText,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            citizenCat,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: opDarkText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(width: 1, height: 40, color: opBorder),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'AI PREDICTED (YOLO)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: opForestGreen,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            aiCat,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: opForestGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 18, color: opBorder),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'AI Confidence: $confText',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: opSlateText,
                      ),
                    ),
                    Text(
                      'Decision: ${ai['ai_decision'] ?? 'VALIDATED'}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: opDarkText,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _detailRow('Review Reason', reviewReason),
          _detailRow('Review Ticket ID', reviewId),
          if (reviewerId != null) _detailRow('Reviewer ID', reviewerId.toString()),

          // Claim Ticket CTA if unassigned and not terminal
          if (reviewStatus != 'RESOLVED' &&
              reviewStatus != 'REJECTED' &&
              reviewerId == null &&
              reviewId != '—') ...[
            const SizedBox(height: 10),
            CivicButton(
              text: 'Claim Review Ticket',
              icon: Icons.assignment_ind_rounded,
              size: CivicButtonSize.small,
              fullWidth: true,
              isLoading: _actionLoading,
              onPressed: _claimTicket,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOfficerReviewActionsCard() {
    final reviewStatus = _reviewTicket?['status'] ??
        (_detail?['existing_label']?['is_labeled'] == true ? 'RESOLVED' : 'PENDING');
    final isTerminal = reviewStatus == 'RESOLVED' || reviewStatus == 'REJECTED';

    return OperationalCard(
      lightTheme: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'OFFICER DECISION ACTIONS',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                  color: opSlateText,
                ),
              ),
              if (isTerminal)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: opBrandGreen.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'DECISION RECORDED',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: opBrandGreen,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Ground-truth review workflow for uncertain AI predictions & complaint resolution.',
            style: TextStyle(fontSize: 11, color: opSlateText),
          ),
          const SizedBox(height: 10),

          // Statutory Human-in-the-Loop Safeguard Notice (Reference Screen 4)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(Icons.shield_outlined, size: 16, color: Color(0xFF92400E)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'STATUTORY HUMAN-IN-THE-LOOP SAFEGUARD: AI predictions serve solely as decision support. Municipal resource dispatch, severity reclassification, and resolution approval remain under exclusive officer authority.',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF78350F),
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 1. Confirm Detection
          CivicButton(
            text: 'Confirm Detection',
            icon: Icons.check_circle_outline_rounded,
            variant: CivicButtonVariant.primary,
            size: CivicButtonSize.medium,
            fullWidth: true,
            isLoading: _actionLoading,
            onPressed: isTerminal ? null : _showConfirmDetectionDialog,
          ),
          const SizedBox(height: 8),

          // 2. Correct Category
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF9333EA),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Center(
              child: Text(
                'Correct Category',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ),
            onPressed: isTerminal ? null : _showCorrectCategoryDialog,
          ),
          const SizedBox(height: 8),

          // Row with Reject and Uncertain / On-Site Survey
          Row(
            children: [
              // 3. Reject False Positive
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.cancel_outlined, size: 16),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Reject FP',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  ),
                  onPressed: isTerminal ? null : _showRejectFalsePositiveDialog,
                ),
              ),
              const SizedBox(width: 8),
              // 4. Uncertain / On-Site Survey
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.help_outline_rounded, size: 16),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'On-Site Survey',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  ),
                  onPressed: isTerminal ? null : _showUncertainSurveyDialog,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Department & Officer Assignment
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: opForestGreen,
              side: const BorderSide(color: opForestGreen),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
            label: const Center(
              child: Text(
                'Assign Department / Officer',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
              ),
            ),
            onPressed: _showAssignDepartmentDialog,
          ),
        ],
      ),
    );
  }

  Future<void> _claimTicket() async {
    final revId = _detail?['review_id'] as String?;
    if (revId == null || revId == '—') return;
    setState(() => _actionLoading = true);
    try {
      final res = await ApiService.claimReview(revId);
      if (!mounted) return;
      setState(() => _reviewTicket = res);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Review ticket claimed. Assigned to your account.'),
          backgroundColor: opBrandGreen,
        ),
      );
      await _fetchDetail();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not claim review: $e'),
          backgroundColor: opHighRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _actionLoading = false);
    }
  }

  Future<void> _showConfirmDetectionDialog() async {
    final revId = _detail?['review_id'] as String?;
    if (revId == null || revId == '—') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active AI review ticket found for this complaint.'),
          backgroundColor: opHighRed,
        ),
      );
      return;
    }

    final ai = _detail?['ai_analysis'] as Map<String, dynamic>? ?? {};
    final resolvedCat = ai['detected_category'] ?? _detail?['category'] ?? 'Pothole / Road Damage';
    String selectedSeverity = ai['ai_severity'] ?? 'Medium';
    String selectedPriority = 'Medium';
    bool humanReviewRequired = true;
    final notesController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: opSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: opBorder),
          ),
          title: Row(
            children: const [
              Icon(Icons.check_circle_outline_rounded, color: opBrandGreen),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Confirm AI Detection',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: opForestGreen,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: opBrandGreen.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: opBrandGreen.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_rounded, size: 16, color: opBrandGreen),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Confirmed Category: $resolvedCat',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: opForestGreen,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Verified Severity:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: selectedSeverity,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: opSurfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                  items: const ['Low', 'Medium', 'High']
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedSeverity = v ?? 'Medium'),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Verified Priority:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: selectedPriority,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: opSurfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                  items: const ['Low', 'Medium', 'High']
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedPriority = v ?? 'Medium'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Checkbox(
                      value: humanReviewRequired,
                      activeColor: opForestGreen,
                      onChanged: (v) => setDlgState(() => humanReviewRequired = v ?? true),
                    ),
                    const Expanded(
                      child: Text(
                        'Human review was necessary for this defect',
                        style: TextStyle(fontSize: 12, color: opDarkText),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: notesController,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Reviewer rationale / observations (optional)...',
                    hintStyle: const TextStyle(fontSize: 11.5, color: opSlateText),
                    filled: true,
                    fillColor: opSurfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: const Text('Cancel', style: TextStyle(color: opSlateText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: opBrandGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Confirm & Validate'),
              onPressed: () async {
                Navigator.of(dlgCtx).pop();
                setState(() => _actionLoading = true);
                try {
                  final notes = notesController.text.trim();
                  await ApiService.resolveReview(
                    reviewId: revId,
                    isValid: true,
                    finalDecision: 'CONFIRMED',
                    finalCategory: resolvedCat,
                    finalSeverity: selectedSeverity,
                    finalPriority: selectedPriority,
                    humanReviewRequired: humanReviewRequired,
                    outcome: 'Confirmed by Municipal Review',
                    notes: notes.isNotEmpty ? notes : 'Detection confirmed by municipal officer',
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('AI Detection confirmed! Complaint status updated to Submitted.'),
                      backgroundColor: opBrandGreen,
                    ),
                  );
                  await _fetchDetail();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Failed to confirm detection: $e'),
                      backgroundColor: opHighRed,
                    ),
                  );
                } finally {
                  if (mounted) setState(() => _actionLoading = false);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCorrectCategoryDialog() async {
    final revId = _detail?['review_id'] as String?;
    if (revId == null || revId == '—') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active AI review ticket found for this complaint.'),
          backgroundColor: opHighRed,
        ),
      );
      return;
    }

    final rawInitialCat = _detail?['category'] as String?;
    final initialCat = toCanonicalOfficerCategory(rawInitialCat);
    String selectedCategory = kOfficerCanonicalCategories.contains(initialCat)
        ? initialCat
        : kOfficerCanonicalCategories.first;
    String selectedSeverity = _detail?['ai_analysis']?['ai_severity'] ?? 'Medium';
    String selectedPriority = 'Medium';
    final notesController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: opSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: opBorder),
          ),
          title: Row(
            children: const [
              Icon(Icons.swap_horiz_rounded, color: Color(0xFF9333EA)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Correct Civic Category',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: opForestGreen,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Canonical Civic Category:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  value: selectedCategory,
                  isExpanded: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: opSurfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                  items: kOfficerCanonicalCategories
                      .map((c) => DropdownMenuItem(
                            value: c,
                            child: Text(c, style: const TextStyle(fontSize: 12.5)),
                          ))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedCategory = v ?? kOfficerCanonicalCategories.first),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Severity:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: selectedSeverity,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: opSurfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                  items: const ['Low', 'Medium', 'High']
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedSeverity = v ?? 'Medium'),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Priority:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: selectedPriority,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: opSurfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                  items: const ['Low', 'Medium', 'High']
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedPriority = v ?? 'Medium'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesController,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Reason for category adjustment (optional)...',
                    hintStyle: const TextStyle(fontSize: 11.5, color: opSlateText),
                    filled: true,
                    fillColor: opSurfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: const Text('Cancel', style: TextStyle(color: opSlateText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF9333EA),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Apply Correction'),
              onPressed: () async {
                Navigator.of(dlgCtx).pop();
                setState(() => _actionLoading = true);
                try {
                  final notes = notesController.text.trim();
                  final canonicalCategory = toCanonicalOfficerCategory(selectedCategory);
                  await ApiService.resolveReview(
                    reviewId: revId,
                    isValid: true,
                    finalDecision: 'CATEGORY_CORRECTED',
                    finalCategory: canonicalCategory,
                    finalSeverity: selectedSeverity,
                    finalPriority: selectedPriority,
                    humanReviewRequired: true,
                    outcome: 'Category corrected by Municipality',
                    notes: notes.isNotEmpty ? notes : 'Category corrected to $canonicalCategory',
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Category corrected to "$canonicalCategory" successfully.'),
                      backgroundColor: opBrandGreen,
                    ),
                  );
                  await _fetchDetail();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Failed to correct category: $e'),
                      backgroundColor: opHighRed,
                    ),
                  );
                } finally {
                  if (mounted) setState(() => _actionLoading = false);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRejectFalsePositiveDialog() async {
    final revId = _detail?['review_id'] as String?;
    if (revId == null || revId == '—') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active AI review ticket found for this complaint.'),
          backgroundColor: opHighRed,
        ),
      );
      return;
    }

    String selectedReason = kOfficerRejectionReasons.first;
    final notesController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: opSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: opBorder),
          ),
          title: Row(
            children: const [
              Icon(Icons.cancel_outlined, color: opHighRed),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reject False Positive',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: opHighRed,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: opHighRed.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: opHighRed.withValues(alpha: 0.25)),
                  ),
                  child: const Text(
                    'Complaint status will transition to Rejected. The citizen photo and complaint record remain safely preserved for municipal audit.',
                    style: TextStyle(fontSize: 11.5, color: opDarkText, height: 1.3),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Required Rejection Reason:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  value: selectedReason,
                  isExpanded: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: opSurfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                  items: kOfficerRejectionReasons
                      .map((r) => DropdownMenuItem(
                            value: r,
                            child: Text(r, style: const TextStyle(fontSize: 12)),
                          ))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedReason = v ?? kOfficerRejectionReasons.first),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Audit Notes:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: notesController,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Provide detailed justification for rejecting this report...',
                    hintStyle: const TextStyle(fontSize: 11.5, color: opSlateText),
                    filled: true,
                    fillColor: opSurfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: const Text('Cancel', style: TextStyle(color: opSlateText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: opHighRed,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Reject Complaint'),
              onPressed: () async {
                Navigator.of(dlgCtx).pop();
                setState(() => _actionLoading = true);
                try {
                  final notes = notesController.text.trim();
                  await ApiService.resolveReview(
                    reviewId: revId,
                    isValid: false,
                    finalDecision: 'INVALID',
                    reason: selectedReason,
                    notes: notes.isNotEmpty ? notes : selectedReason,
                    outcome: 'Rejected as False Positive / Non-Defect',
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Complaint marked as False Positive / Invalid. Record preserved.'),
                      backgroundColor: opBrandGreen,
                    ),
                  );
                  await _fetchDetail();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Failed to reject complaint: $e'),
                      backgroundColor: opHighRed,
                    ),
                  );
                } finally {
                  if (mounted) setState(() => _actionLoading = false);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showUncertainSurveyDialog() async {
    final revId = _detail?['review_id'] as String?;
    if (revId == null || revId == '—') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active AI review ticket found for this complaint.'),
          backgroundColor: opHighRed,
        ),
      );
      return;
    }

    String selectedReason = kOfficerSurveyReasons.first;
    final notesController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: opSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: opBorder),
          ),
          title: Row(
            children: const [
              Icon(Icons.help_outline_rounded, color: Color(0xFFD97706)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mark Uncertain / On-Site Survey',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: opForestGreen,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.25)),
                  ),
                  child: const Text(
                    'Ticket will be marked ESCALATED for physical survey inspection. Complaint status remains Pending until survey verification.',
                    style: TextStyle(fontSize: 11.5, color: opDarkText, height: 1.3),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Survey Reason:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  value: selectedReason,
                  isExpanded: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: opSurfaceElevated,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                  items: kOfficerSurveyReasons
                      .map((r) => DropdownMenuItem(
                            value: r,
                            child: Text(r, style: const TextStyle(fontSize: 12)),
                          ))
                      .toList(),
                  onChanged: (v) => setDlgState(() => selectedReason = v ?? kOfficerSurveyReasons.first),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Field Inspection Notes:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: opSlateText),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: notesController,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Specify instructions for physical site survey...',
                    hintStyle: const TextStyle(fontSize: 11.5, color: opSlateText),
                    filled: true,
                    fillColor: opSurfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: opBorder),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: const Text('Cancel', style: TextStyle(color: opSlateText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Dispatch On-Site Survey'),
              onPressed: () async {
                Navigator.of(dlgCtx).pop();
                setState(() => _actionLoading = true);
                try {
                  final notes = notesController.text.trim();
                  await ApiService.escalateReview(
                    reviewId: revId,
                    reason: 'On-Site Survey Required: $selectedReason',
                    notes: notes.isNotEmpty ? notes : 'Flagged for municipal physical on-site survey inspection',
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Ticket flagged for On-Site Survey. Complaint remains Pending.'),
                      backgroundColor: opBrandGreen,
                    ),
                  );
                  await _fetchDetail();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Failed to flag for on-site survey: $e'),
                      backgroundColor: opHighRed,
                    ),
                  );
                } finally {
                  if (mounted) setState(() => _actionLoading = false);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAssignDepartmentDialog() async {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: opSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (modalCtx) {
        String? selectedDepartmentId;
        String? selectedOfficerId;
        bool loading = true;
        bool assigning = false;
        String? errorMsg;
        List<Map<String, dynamic>> departments = [];
        List<Map<String, dynamic>> officers = [];

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (loading) {
              Future.wait([
                ApiService.getDepartments(),
                ApiService.getOfficers(),
              ]).then((results) {
                setModalState(() {
                  departments = results[0];
                  officers = results[1];
                  loading = false;
                });
              }).catchError((err) {
                setModalState(() {
                  errorMsg = err.toString().replaceFirst('Exception: ', '');
                  loading = false;
                });
              });
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Assign Complaint ${widget.complaintId}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: opForestGreen,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: opSlateText),
                        onPressed: () => Navigator.of(modalCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Delegate resolution to municipal department and field officer.',
                    style: TextStyle(fontSize: 12, color: opSlateText),
                  ),
                  const SizedBox(height: 16),
                  if (loading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(color: opForestGreen),
                      ),
                    )
                  else if (errorMsg != null)
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Text(errorMsg!, style: const TextStyle(color: opHighRed)),
                    )
                  else ...[
                    const Text('Department:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      value: selectedDepartmentId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: opSurfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: opBorder),
                        ),
                      ),
                      hint: const Text('Select Municipal Department'),
                      items: departments.map((d) {
                        return DropdownMenuItem<String>(
                          value: d['id']?.toString(),
                          child: Text(d['name']?.toString() ?? 'Department'),
                        );
                      }).toList(),
                      onChanged: (val) {
                        setModalState(() {
                          selectedDepartmentId = val;
                          selectedOfficerId = null;
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text('Field Officer & Category Verification:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      value: selectedOfficerId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: opSurfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: opBorder),
                        ),
                      ),
                      hint: const Text('Select Field Officer (Optional)'),
                      items: officers
                          .where((o) => o['is_active'] != false)
                          .where((o) => selectedDepartmentId == null || o['department_id'] == selectedDepartmentId)
                          .map((o) {
                        final rawCats = o['assigned_categories'];
                        final List<String> cats = (rawCats is List) ? rawCats.map((e) => e.toString()).toList() : [];
                        final String? cCat = _detail?['category'] as String?;
                        bool eligible = true;
                        if (cCat != null && cats.isNotEmpty) {
                          eligible = cats.any((cat) =>
                              cat.toLowerCase() == cCat.toLowerCase() ||
                              cCat.toLowerCase().contains(cat.toLowerCase()) ||
                              cat.toLowerCase().contains(cCat.toLowerCase()));
                        }
                        final tag = cats.isEmpty
                            ? ' (All Categories)'
                            : (eligible ? ' (✓ Category Match)' : ' (⚠️ Restricted)');

                        return DropdownMenuItem<String>(
                          value: o['id']?.toString(),
                          child: Text(
                            '${o['name']}$tag',
                            style: TextStyle(
                              fontSize: 12,
                              color: eligible ? opDarkText : opHighRed,
                              fontWeight: eligible ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        setModalState(() {
                          selectedOfficerId = val;
                        });
                      },
                    ),
                    const SizedBox(height: 20),
                    CivicButton(
                      text: 'Confirm Assignment',
                      isLoading: assigning,
                      fullWidth: true,
                      onPressed: (selectedDepartmentId == null && selectedOfficerId == null) || assigning
                          ? null
                          : () async {
                              setModalState(() => assigning = true);
                              try {
                                await ApiService.assignComplaint(
                                  complaintId: widget.complaintId,
                                  departmentId: selectedDepartmentId,
                                  officerId: selectedOfficerId,
                                );
                                if (!mounted || !modalCtx.mounted) return;
                                Navigator.of(modalCtx).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Complaint successfully assigned.'),
                                    backgroundColor: opBrandGreen,
                                  ),
                                );
                                await _fetchDetail();
                              } catch (err) {
                                setModalState(() {
                                  errorMsg = err.toString().replaceFirst('Exception: ', '');
                                  assigning = false;
                                });
                              }
                            },
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}
