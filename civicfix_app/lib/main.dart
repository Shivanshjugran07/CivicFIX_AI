import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'report_flow.dart';
import 'more_screens.dart';
import 'api_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  runApp(const CivicFixApp());
}

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

Route<T> slideFadeRoute<T>(Widget page, {RouteSettings? settings}) {
  return PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class CivicFixApp extends StatelessWidget {
  const CivicFixApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CivicFix AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primaryColor: kPrimaryGreen,
        colorScheme: ColorScheme.fromSeed(seedColor: kPrimaryGreen),
        scaffoldBackgroundColor: kBackground,
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}

// ================= SPLASH SCREEN =================
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _logoDropAnimation;
  late Animation<double> _logoOpacityAnimation;
  late Animation<double> _buttonFadeAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );

    _logoDropAnimation = Tween<double>(begin: -220, end: 0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.65, curve: Curves.elasticOut),
      ),
    );
    _logoOpacityAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.25, curve: Curves.easeIn),
    );

    _buttonFadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.65, 1.0, curve: Curves.easeIn),
    );

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: Column(
            children: [
              const Spacer(flex: 2),
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(0, _logoDropAnimation.value),
                    child: Opacity(
                      opacity: _logoOpacityAnimation.value.clamp(0.0, 1.0),
                      child: child,
                    ),
                  );
                },
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 220,
                ),
              ),
              const Spacer(flex: 3),
              FadeTransition(
                opacity: _buttonFadeAnimation,
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: () => _goToLogin(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                          elevation: 0,
                        ),
                        child: const Text('Get Started',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: () => _goToLogin(context),
                      child: const Text('Login / Register',
                          style: TextStyle(
                              color: kPrimaryGreen,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  void _goToLogin(BuildContext context) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }
}

// ================= LOGIN / REGISTER SCREEN (REAL) =================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isRegisterMode = false;
  bool _loading = false;
  String? _errorText;

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();

    if (email.isEmpty || password.isEmpty || (_isRegisterMode && name.isEmpty)) {
      setState(() => _errorText = 'Please fill in all fields.');
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
    });

    try {
      if (_isRegisterMode) {
        await ApiService.register(name: name, email: email, password: password);
      } else {
        await ApiService.login(email: email, password: password);
      }
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => OtpVerificationScreen(email: email)),
      );
    } catch (e) {
      setState(() {
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 40),
              Text(_isRegisterMode ? 'Create Account' : 'Welcome Back!',
                  style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: kTextDark)),
              const SizedBox(height: 6),
              Text(
                  _isRegisterMode
                      ? 'Sign up to start reporting issues'
                      : 'Login to continue',
                  style: const TextStyle(fontSize: 15, color: kTextGrey)),
              const SizedBox(height: 32),

              if (_isRegisterMode) ...[
                _buildTextField(
                  controller: _nameController,
                  label: 'Full Name',
                  icon: Icons.person_outline,
                ),
                const SizedBox(height: 14),
              ],
              _buildTextField(
                controller: _emailController,
                label: 'Email',
                icon: Icons.email_outlined,
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 14),
              _buildTextField(
                controller: _passwordController,
                label: 'Password',
                icon: Icons.lock_outline,
                obscureText: true,
              ),
              if (!_isRegisterMode)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _loading
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ForgotPasswordScreen(),
                              ),
                            ),
                    child: const Text(
                      'Forgot Password?',
                      style: TextStyle(
                        color: kPrimaryGreen,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

              if (_errorText != null) ...[
                const SizedBox(height: 14),
                Text(_errorText!,
                    style: const TextStyle(color: Colors.red, fontSize: 13)),
              ],

              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _loading ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryGreen,
                    disabledBackgroundColor: kPrimaryGreen.withOpacity(0.6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2.5),
                        )
                      : Text(_isRegisterMode ? 'Register' : 'Login',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _isRegisterMode = !_isRegisterMode;
                            _errorText = null;
                          }),
                  child: Text(
                    _isRegisterMode
                        ? 'Already have an account? Login'
                        : "Don't have an account? Register",
                    style: const TextStyle(
                        color: kPrimaryGreen, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: _loading ? null : () => _goToHome(context),
                  child: const Text('Continue as Guest',
                      style: TextStyle(color: kTextGrey)),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool obscureText = false,
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: kTextGrey),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  void _goToHome(BuildContext context) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }
}

// ================= FORGOT PASSWORD =================
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  int _step = 0;
  bool _loading = false;
  String? _resetToken;
  String? _errorText;
  String? _infoText;

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _errorText = 'Enter your registered email address.');
      return;
    }
    setState(() {
      _loading = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final message = await ApiService.forgotPassword(email: email);
      if (!mounted) return;
      setState(() {
        _step = 1;
        _infoText = message;
      });
    } catch (e) {
      setState(() => _errorText = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      setState(() => _errorText = 'Enter the 6-digit code from your email.');
      return;
    }
    setState(() {
      _loading = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final token = await ApiService.verifyPasswordResetOtp(
        email: _emailController.text.trim(),
        otp: otp,
      );
      if (!mounted) return;
      setState(() {
        _resetToken = token;
        _step = 2;
      });
    } catch (e) {
      setState(() => _errorText = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setNewPassword() async {
    final password = _newPasswordController.text;
    if (password.length < 8) {
      setState(() => _errorText = 'Password must be at least 8 characters long.');
      return;
    }
    if (password != _confirmPasswordController.text) {
      setState(() => _errorText = 'Passwords do not match.');
      return;
    }
    if (_resetToken == null) {
      setState(() => _errorText = 'Your reset session expired. Please request a new code.');
      return;
    }
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final message = await ApiService.resetPassword(
        email: _emailController.text.trim(),
        resetToken: _resetToken!,
        newPassword: password,
      );
      if (!mounted) return;
      setState(() {
        _step = 3;
        _infoText = message;
      });
    } catch (e) {
      setState(() => _errorText = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['Reset Password', 'Verify Reset Code', 'Choose New Password', 'Password Updated'];
    final subtitles = [
      'Enter your email and we will send a reset code.',
      'Enter the 6-digit code sent to your email.',
      'Use at least 8 characters for your new password.',
      'Your password has been changed successfully.',
    ];
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 24),
              Icon(_step == 3 ? Icons.check_circle_outline : Icons.lock_reset_outlined,
                  color: kPrimaryGreen, size: 54),
              const SizedBox(height: 18),
              Text(titles[_step],
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kTextDark)),
              const SizedBox(height: 8),
              Text(subtitles[_step], style: const TextStyle(fontSize: 15, color: kTextGrey)),
              const SizedBox(height: 30),
              if (_step == 0) _emailField(),
              if (_step == 1) _otpField(),
              if (_step == 2) ...[_passwordField(_newPasswordController, 'New Password'), const SizedBox(height: 14), _passwordField(_confirmPasswordController, 'Confirm Password')],
              if (_infoText != null) ...[
                const SizedBox(height: 14),
                Text(_infoText!, style: const TextStyle(color: kPrimaryGreen, fontSize: 13)),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 14),
                Text(_errorText!, style: const TextStyle(color: Colors.red, fontSize: 13)),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _loading || _step == 3
                      ? (_step == 3 ? () => Navigator.of(context).popUntil((route) => route.isFirst) : null)
                      : (_step == 0 ? _sendOtp : _step == 1 ? _verifyOtp : _setNewPassword),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryGreen,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: kPrimaryGreen.withOpacity(0.6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: _loading
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                      : Text(_step == 0 ? 'Send Reset Code' : _step == 1 ? 'Verify Code' : _step == 2 ? 'Update Password' : 'Back to Login',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
              if (_step == 1)
                Center(
                  child: TextButton(
                    onPressed: _loading ? null : _sendOtp,
                    child: const Text('Resend code', style: TextStyle(color: kPrimaryGreen, fontWeight: FontWeight.w600)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emailField() => TextField(
        controller: _emailController,
        keyboardType: TextInputType.emailAddress,
        decoration: _decoration('Email', Icons.email_outlined),
      );

  Widget _otpField() => TextField(
        controller: _otpController,
        keyboardType: TextInputType.number,
        maxLength: 6,
        decoration: _decoration('6-digit reset code', Icons.pin_outlined),
      );

  Widget _passwordField(TextEditingController controller, String label) => TextField(
        controller: controller,
        obscureText: true,
        decoration: _decoration(label, Icons.lock_outline),
      );

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: kTextGrey),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      );
}

// ================= OTP VERIFICATION SCREEN =================
class OtpVerificationScreen extends StatefulWidget {
  final String email;
  const OtpVerificationScreen({super.key, required this.email});

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> {
  final _otpController = TextEditingController();
  bool _loading = false;
  bool _resending = false;
  String? _errorText;
  String? _infoText;

  @override
  void dispose() {
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final otp = _otpController.text.trim();
    if (otp.length != 6) {
      setState(() => _errorText = 'Please enter the 6-digit code.');
      return;
    }

    setState(() {
      _loading = true;
      _errorText = null;
      _infoText = null;
    });

    try {
      await ApiService.verifyOtp(email: widget.email, otp: otp);
      try {
        final messaging = FirebaseMessaging.instance;
        await messaging.requestPermission();
        final fcmToken = await messaging.getToken();
        if (fcmToken != null) {
          await ApiService.registerFcmToken(fcmToken);
        }
      } catch (_) {}

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    } catch (e) {
      setState(() {
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _errorText = null;
      _infoText = null;
    });
    try {
      final message = await ApiService.resendOtp(email: widget.email);
      setState(() => _infoText = message);
    } catch (e) {
      setState(() {
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      backgroundColor: kBackground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.mark_email_read_outlined,
                  color: kPrimaryGreen, size: 54),
              const SizedBox(height: 20),
              const Text('Verify Your Email',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: kTextDark)),
              const SizedBox(height: 8),
              Text(
                'Enter the 6-digit code sent to\n${widget.email}',
                style: const TextStyle(fontSize: 14, color: kTextGrey),
              ),
              const SizedBox(height: 28),
              TextField(
                controller: _otpController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: '000000',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(_errorText!,
                    style: const TextStyle(color: Colors.red, fontSize: 13)),
              ],
              if (_infoText != null) ...[
                const SizedBox(height: 12),
                Text(_infoText!,
                    style: const TextStyle(color: kPrimaryGreen, fontSize: 13)),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _loading ? null : _verify,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2.5),
                        )
                      : const Text('Verify',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: TextButton(
                  onPressed: _resending ? null : _resend,
                  child: Text(
                    _resending ? 'Resending...' : "Didn't get the code? Resend",
                    style: const TextStyle(
                        color: kPrimaryGreen, fontWeight: FontWeight.w600),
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

// ================= HOME SCREEN (with bottom nav) =================
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _navIndex = 0;

final List<Widget> _pages = const [
  HomeDashboardTab(),
  MapScreen(),
  ReportIssueScreen(),
  MyComplaintsScreen(),
  ProfileScreen(),
];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          child: KeyedSubtree(
            key: ValueKey<int>(_navIndex),
            child: _pages[_navIndex],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: kPrimaryGreen,
        onPressed: () => setState(() => _navIndex = 2),
        child: const Icon(Icons.add, color: Colors.white, size: 30),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        color: Colors.white,
        height: 72,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _navItem(Icons.home_rounded, 'Home', 0),
            _navItem(Icons.map_rounded, 'Map', 1),
            const SizedBox(width: 40), // space for FAB
            // Renamed from "Activity" to "Complaints" — this tab actually
            // opens MyComplaintsScreen, so the label now matches.
            _navItem(Icons.timeline_rounded, 'Complaints', 3),
            _navItem(Icons.person_rounded, 'Profile', 4),
          ],
        ),
      ),
    );
  }

  Widget _navItem(IconData icon, String label, int index) {
    final bool selected = _navIndex == index;
    return InkWell(
      onTap: () => setState(() => _navIndex = index),
      child: SizedBox(
        height: 60,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon,
                    color: selected ? kPrimaryGreen : Colors.grey, size: 22),
                const SizedBox(height: 2),
                Text(label,
                    style: TextStyle(
                      fontSize: 10,
                      color: selected ? kPrimaryGreen : Colors.grey,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.normal,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------- Home Dashboard Tab (the real Screen 3) ----------------
class HomeDashboardTab extends StatefulWidget {
  const HomeDashboardTab({super.key});

  @override
  State<HomeDashboardTab> createState() => _HomeDashboardTabState();
}

class _HomeDashboardTabState extends State<HomeDashboardTab>
    with SingleTickerProviderStateMixin {
  int _unreadCount = 0;

  late final AnimationController _entranceController;

  @override
  void initState() {
    super.initState();
    _loadUnreadCount();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();
  }

  @override
  void dispose() {
    _entranceController.dispose();
    super.dispose();
  }

  Future<void> _loadUnreadCount() async {
    if (!ApiService.isLoggedIn) return;
    final count = await ApiService.getUnreadNotificationCount();
    if (mounted) setState(() => _unreadCount = count);
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
      slideFadeRoute(const NotificationsScreen()),
    );
    _loadUnreadCount();
  }

  @override
  Widget build(BuildContext context) {
    final displayName = ApiService.currentUser?.name ?? 'Guest';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Greeting row
          _StaggerIn(
            controller: _entranceController,
            interval: const Interval(0.0, 0.55, curve: Curves.easeOutCubic),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hello, $displayName 👋',
                          style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: kTextDark)),
                      const SizedBox(height: 2),
                      const Text("Let's make our city better",
                          style: TextStyle(fontSize: 13, color: kTextGrey)),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: _openNotifications,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                                color: Colors.black.withOpacity(0.05),
                                blurRadius: 6,
                                offset: const Offset(0, 2)),
                          ],
                        ),
                        child: const Icon(Icons.notifications_outlined,
                            color: kTextDark),
                      ),
                      if (_unreadCount > 0)
                        Positioned(
                          top: -4,
                          right: -4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _unreadCount > 9 ? '9+' : '$_unreadCount',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Active complaints stat card
          _StaggerIn(
            controller: _entranceController,
            interval: const Interval(0.12, 0.65, curve: Curves.easeOutCubic),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: kPrimaryGreen,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Active Complaints',
                          style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w500)),
                      SizedBox(height: 6),
                      Text('04',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 32,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                  TextButton(
                    onPressed: () {},
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white.withOpacity(0.15),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                    child: const Text('View All',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Quick actions grid
          _StaggerIn(
            controller: _entranceController,
            interval: const Interval(0.24, 0.8, curve: Curves.easeOutCubic),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Quick Actions',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700, color: kTextDark)),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.95,
                  children: [
                    _QuickAction(
                      icon: Icons.add_a_photo_outlined,
                      label: 'Report Issue',
                      onTap: () => Navigator.of(context).push(
                        slideFadeRoute(
                          const ReportIssueScreen(),
                          settings: const RouteSettings(name: 'ReportIssue'),
                        ),
                      ),
                    ),
                    _QuickAction(
                      icon: Icons.near_me_outlined,
                      label: 'Nearby Issues',
                      onTap: () => Navigator.of(context)
                          .push(slideFadeRoute(const NearbyIssuesScreen())),
                    ),
                    _QuickAction(
                      icon: Icons.list_alt_outlined,
                      label: 'My Complaints',
                      onTap: () => Navigator.of(context)
                          .push(slideFadeRoute(const MyComplaintsScreen())),
                    ),
                    const _QuickAction(
                      icon: Icons.alt_route_outlined,
                      label: 'Smart Route',
                      comingSoon: true,
                    ),
                    _QuickAction(
                      icon: Icons.emoji_events_outlined,
                      label: 'Rewards',
                      onTap: () => Navigator.of(context)
                          .push(slideFadeRoute(const RewardsScreen())),
                    ),
                    _QuickAction(
                      icon: Icons.person_outline,
                      label: 'Profile',
                      onTap: () => Navigator.of(context)
                          .push(slideFadeRoute(const ProfileScreen())),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Recent activity
          _StaggerIn(
            controller: _entranceController,
            interval: const Interval(0.36, 1.0, curve: Curves.easeOutCubic),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Recent Activity',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700, color: kTextDark)),
                const SizedBox(height: 12),
                const _ActivityTile(
                  icon: Icons.warning_amber_rounded,
                  title: 'Pothole reported',
                  subtitle: '2 hours ago',
                  status: 'In Progress',
                  statusColor: Color(0xFFE08E1D),
                ),
                const SizedBox(height: 10),
                const _ActivityTile(
                  icon: Icons.delete_outline_rounded,
                  title: 'Garbage overflow reported',
                  subtitle: '1 day ago',
                  status: 'Resolved',
                  statusColor: kPrimaryGreen,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StaggerIn extends StatelessWidget {
  final AnimationController controller;
  final Interval interval;
  final Widget child;

  const _StaggerIn({
    required this.controller,
    required this.interval,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final animation = CurvedAnimation(parent: controller, curve: interval);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final value = animation.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 22),
            child: child,
          ),
        );
      },
    );
  }
}

class _QuickAction extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool comingSoon;
  const _QuickAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.comingSoon = false,
  });

  @override
  State<_QuickAction> createState() => _QuickActionState();
}

class _QuickActionState extends State<_QuickAction> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = widget.comingSoon || widget.onTap == null;
    return GestureDetector(
      onTap: disabled ? null : widget.onTap,
      onTapDown: disabled ? null : (_) => _setPressed(true),
      onTapUp: disabled ? null : (_) => _setPressed(false),
      onTapCancel: disabled ? null : () => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.93 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
           Container(
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    boxShadow: [
      BoxShadow(
          color: Colors.black.withOpacity(widget.comingSoon ? 0.03 : 0.04),
          blurRadius: 8,
          offset: const Offset(0, 2)),
    ],
  ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(widget.icon,
                      color: widget.comingSoon ? Colors.grey.shade400 : kPrimaryGreen,
                      size: 26),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 11.5,
                          color: widget.comingSoon ? Colors.grey.shade500 : kTextDark,
                          fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.comingSoon)
              Positioned(
                top: -6,
                right: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('Soon',
                      style: TextStyle(
                          fontSize: 9,
                          color: Colors.white,
                          fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String status;
  final Color statusColor;

  const _ActivityTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 2)),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: kBackground,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: kPrimaryGreen, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: kTextDark)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: const TextStyle(fontSize: 12, color: kTextGrey)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: statusColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              status,
              style: TextStyle(
                  fontSize: 11, color: statusColor, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Notifications ----------------
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late Future<List<AppNotification>> _notificationsFuture;

  @override
  void initState() {
    super.initState();
    _notificationsFuture = _loadAndMarkRead();
  }

  Future<List<AppNotification>> _loadAndMarkRead() async {
    final notifications = await ApiService.getNotifications();
    await ApiService.markAllNotificationsRead();
    return notifications;
  }

  String _timeAgo(String isoString) {
    final time = DateTime.tryParse(isoString);
    if (time == null) return '';
    final diff = DateTime.now().toUtc().difference(time.toUtc());
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text('Notifications',
            style: TextStyle(color: kTextDark, fontWeight: FontWeight.w700, fontSize: 18)),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: FutureBuilder<List<AppNotification>>(
        future: _notificationsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: kPrimaryGreen));
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  ApiService.isLoggedIn
                      ? 'Could not load notifications.\n${snapshot.error}'
                      : 'Log in to see your notifications.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kTextGrey),
                ),
              ),
            );
          }
          final notifications = snapshot.data ?? [];
          if (notifications.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.notifications_none_rounded,
                        color: Colors.grey.shade400, size: 54),
                    const SizedBox(height: 14),
                    const Text('No notifications yet',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600, color: kTextDark)),
                    const SizedBox(height: 6),
                    const Text(
                      "You'll see updates here when your\nreported issues change status.",
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: kTextGrey),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: notifications.length,
            itemBuilder: (context, index) {
              final n = notifications[index];
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: Duration(milliseconds: 300 + (index * 60)),
                curve: Curves.easeOut,
                builder: (context, value, child) => Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, (1 - value) * 16),
                    child: child,
                  ),
                ),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2)),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: kBackground,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.campaign_outlined,
                            color: kPrimaryGreen, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(n.message,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600, color: kTextDark)),
                            const SizedBox(height: 4),
                            Text(_timeAgo(n.createdAt),
                                style: const TextStyle(fontSize: 11.5, color: kTextGrey)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
// ================= MAP SCREEN =================

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();

  double? _latitude;
  double? _longitude;

  bool _loadingLocation = true;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    _loadCurrentLocation();
  }

  Future<void> _loadCurrentLocation() async {
    setState(() {
      _loadingLocation = true;
      _locationError = null;
    });

    try {
      final result = await ApiService.getCurrentLocation();

      if (!mounted) return;

      setState(() {
        _latitude = result.latitude;
        _longitude = result.longitude;
        _loadingLocation = false;
      });

      _mapController.move(
        LatLng(result.latitude, result.longitude),
        15,
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loadingLocation = false;
        _locationError =
            e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _goToCurrentLocation() {
    if (_latitude == null || _longitude == null) {
      _loadCurrentLocation();
      return;
    }

    _mapController.move(
      LatLng(_latitude!, _longitude!),
      16,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasLocation =
        _latitude != null && _longitude != null;

    return Scaffold(
      backgroundColor: kBackground,

      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text(
          'Map',
          style: TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 20,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _loadCurrentLocation,
            icon: const Icon(
              Icons.refresh_rounded,
              color: kTextDark,
            ),
          ),
        ],
      ),

      body: Stack(
        children: [

          // ================= REAL MAP =================

          FlutterMap(
            mapController: _mapController,

            options: MapOptions(
              initialCenter: hasLocation
                  ? LatLng(_latitude!, _longitude!)
                  : const LatLng(30.3165, 78.0322),
              initialZoom: hasLocation ? 15 : 12,
              minZoom: 5,
              maxZoom: 19,
            ),

            children: [

              TileLayer(
                urlTemplate:
                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName:
                    'com.civicfix.civicfix_app',
              ),

              // Current GPS location
              if (hasLocation)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: LatLng(
                        _latitude!,
                        _longitude!,
                      ),
                      width: 54,
                      height: 54,
                      child: Container(
                        decoration: BoxDecoration(
                          color: kPrimaryGreen,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white,
                            width: 4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.20),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.my_location_rounded,
                          color: Colors.white,
                          size: 25,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),

          // ================= LOADING =================

          if (_loadingLocation)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.08),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: const Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: kPrimaryGreen,
                      ),
                    ),
                    SizedBox(width: 12),
                    Text(
                      'Finding your location...',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: kTextDark,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // ================= ERROR =================

          if (_locationError != null)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.location_off_outlined,
                      color: Colors.red,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _locationError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: kTextGrey,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // ================= CURRENT LOCATION BUTTON =================

          Positioned(
            right: 16,
            bottom: 24,
            child: FloatingActionButton(
              heroTag: 'map_location_button',
              backgroundColor: Colors.white,
              elevation: 4,
              onPressed: _goToCurrentLocation,
              child: const Icon(
                Icons.my_location_rounded,
                color: kPrimaryGreen,
              ),
            ),
          ),

          // ================= LEGEND =================

          Positioned(
            left: 16,
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.location_on_rounded,
                    color: kPrimaryGreen,
                    size: 20,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Your Location',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: kTextDark,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
class PlaceholderTab extends StatelessWidget {
  final String title;
  const PlaceholderTab({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        '$title screen\n(coming next)',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 16, color: kTextGrey),
      ),
    );
  }
}
