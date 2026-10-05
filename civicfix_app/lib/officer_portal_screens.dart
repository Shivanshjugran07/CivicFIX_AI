import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'api_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_shadows.dart';
import 'core/theme/app_text_styles.dart';
import 'main.dart' show LoginScreen;
import 'ml_verification_screen.dart';
import 'widgets/civic_button.dart';

// ============================================================
// 1. AUTHORIZED OFFICER LOGIN SCREEN
// ============================================================
class OfficerLoginScreen extends StatefulWidget {
  const OfficerLoginScreen({super.key});

  @override
  State<OfficerLoginScreen> createState() => _OfficerLoginScreenState();
}

class _OfficerLoginScreenState extends State<OfficerLoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _loading = false;
  String? _errorText;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleOfficerLogin() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorText = 'Please enter your officer email and password.');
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
      final firebaseUser = credential.user;
      if (firebaseUser == null) {
        throw FirebaseAuthException(code: 'user-not-found');
      }
      firebaseSessionEstablished = true;

      final idToken = await firebaseUser.getIdToken();
      if (idToken == null || idToken.isEmpty) {
        throw FirebaseAuthException(code: 'invalid-user-token');
      }

      // The password stays within Firebase Auth. FastAPI receives only this ID token.
      final user = await ApiService.officerLogin(idToken: idToken);

      // Verify server-side authoritative role
      if (!user.isReviewerOrAdmin) {
        throw Exception('Access denied — This account is not authorized for municipal operations.');
      }

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const OfficerDashboardScreen()),
      );
    } on FirebaseAuthException catch (e) {
      if (firebaseSessionEstablished) await _signOutFirebaseQuietly();
      if (!mounted) return;
      setState(() => _errorText = _firebaseAuthErrorMessage(e.code));
    } catch (e) {
      if (firebaseSessionEstablished) await _signOutFirebaseQuietly();
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() => _errorText = msg);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOutFirebaseQuietly() async {
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      // Authorization already failed; do not replace its message with a sign-out error.
    }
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppDarkColors.background : AppColors.background,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // Background nature image
          Positioned.fill(
            child: Image.asset(
              'assets/images/login_bg.png',
              fit: BoxFit.cover,
              alignment: Alignment.center,
            ),
          ),
          // Gradient readability overlay
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: 0.25),
                    Colors.white.withValues(alpha: 0.15),
                    Colors.white.withValues(alpha: 0.35),
                    Colors.white.withValues(alpha: 0.65),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Official Badge Header
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.primary, width: 2),
                      ),
                      child: const Icon(Icons.shield_rounded, size: 40, color: AppColors.primary),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'CivicFix Municipal Officer Portal',
                      style: AppTextStyles.headingMedium.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        fontSize: 20,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Authorized Reviewer & Municipal Access Only',
                      style: AppTextStyles.bodySecondary.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),

                    // Login Card
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.2),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 20,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Municipal / Reviewer Login',
                            style: AppTextStyles.headingMedium.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Sign in with your registered municipal credentials.',
                            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 16),

                          // Email field
                          TextField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            style: AppTextStyles.bodyLarge,
                            decoration: InputDecoration(
                              labelText: 'Official Email',
                              prefixIcon: const Icon(Icons.badge_outlined, color: AppColors.primary, size: 20),
                              filled: true,
                              fillColor: AppColors.surfaceSubdued,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: AppColors.border),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Password field
                          TextField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            style: AppTextStyles.bodyLarge,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppColors.primary, size: 20),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                  size: 18,
                                  color: AppColors.textMuted,
                                ),
                                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                              ),
                              filled: true,
                              fillColor: AppColors.surfaceSubdued,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(color: AppColors.border),
                              ),
                            ),
                          ),

                          // Error text
                          if (_errorText != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: AppColors.errorContainer,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.error_outline, size: 16, color: AppColors.error),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _errorText!,
                                      style: AppTextStyles.caption.copyWith(
                                        color: AppColors.textOnError,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const SizedBox(height: 18),

                          CivicButton(
                            text: 'Sign In as Officer',
                            isLoading: _loading,
                            onPressed: _loading ? null : _handleOfficerLogin,
                            variant: CivicButtonVariant.primary,
                            size: CivicButtonSize.large,
                            fullWidth: true,
                          ),
                          const SizedBox(height: 12),

                          Center(
                            child: TextButton.icon(
                              onPressed: _loading ? null : () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.arrow_back_rounded, size: 16),
                              label: const Text('Back to Citizen Login'),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.textSecondary,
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
        ],
      ),
    );
  }
}

// ============================================================
// 2. CIVICFIX MUNICIPAL COMMAND CENTER (OFFICER DASHBOARD)
// ============================================================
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

class _OfficerDashboardScreenState extends State<OfficerDashboardScreen> with SingleTickerProviderStateMixin {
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

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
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
        _complaintsList = List<Map<String, dynamic>>.from(complaintsRes['complaints'] ?? []);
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

  void _handleLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Logout'),
        content: const Text('Are you sure you want to end your municipal officer session?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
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
            child: const Text('Logout', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ApiService.currentUser;
    final officerRole = (user?.role ?? 'reviewer').toUpperCase();

    return Scaffold(
      backgroundColor: isDark ? AppDarkColors.background : AppColors.background,
      appBar: AppBar(
        backgroundColor: isDark ? AppDarkColors.surface : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 1,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.shield_rounded, size: 18, color: AppColors.primary),
                const SizedBox(width: 6),
                Text(
                  'CivicFix Command Center',
                  style: AppTextStyles.cardTitle.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            if (user != null)
              Text(
                '${user.name} • $officerRole',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh Dashboard',
            onPressed: _loadDashboardData,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: AppColors.error),
            tooltip: 'Logout',
            onPressed: _handleLogout,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primary,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_outlined, size: 18), text: 'Complaints Queue'),
            Tab(icon: Icon(Icons.psychology_outlined, size: 18), text: 'AI & ML Governance'),
          ],
        ),
      ),
      body: _loading && _summaryData == null
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null && _summaryData == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, size: 48, color: AppColors.error),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: AppTextStyles.bodyMedium.copyWith(color: AppColors.error),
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
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildComplaintsTab(isDark),
                    _buildAiMlTab(isDark),
                  ],
                ),
    );
  }

  // ============================================================
  // TAB 1: COMPLAINTS & SUPERVISION QUEUE
  // ============================================================
  Widget _buildComplaintsTab(bool isDark) {
    final overview = _summaryData?['overview'] as Map<String, dynamic>? ?? {};
    final attention = _summaryData?['attention'] as Map<String, dynamic>? ?? {};

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      color: AppColors.primary,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          // 1. OVERVIEW METRICS SECTION
          Text(
            'SYSTEM OVERVIEW',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildOverviewCard(
                title: 'Total',
                count: overview['total_complaints'] ?? 0,
                color: AppColors.primary,
                icon: Icons.list_alt_rounded,
                isDark: isDark,
              ),
              const SizedBox(width: 8),
              _buildOverviewCard(
                title: 'Pending',
                count: overview['pending_review'] ?? 0,
                color: AppColors.warning,
                icon: Icons.hourglass_top_rounded,
                isDark: isDark,
              ),
              const SizedBox(width: 8),
              _buildOverviewCard(
                title: 'In Progress',
                count: overview['in_progress'] ?? 0,
                color: AppColors.info,
                icon: Icons.build_rounded,
                isDark: isDark,
              ),
              const SizedBox(width: 8),
              _buildOverviewCard(
                title: 'Resolved',
                count: overview['resolved'] ?? 0,
                color: AppColors.success,
                icon: Icons.check_circle_rounded,
                isDark: isDark,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. ATTENTION REQUIRED SECTION
          Text(
            'ATTENTION REQUIRED',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildAttentionCard(
                title: 'Human Review',
                count: attention['needs_human_review'] ?? 0,
                color: const Color(0xFFD97706),
                icon: Icons.person_pin_rounded,
                filterKey: 'human_review_required',
                isDark: isDark,
              ),
              const SizedBox(width: 8),
              _buildAttentionCard(
                title: 'High Priority',
                count: attention['high_priority'] ?? 0,
                color: AppColors.error,
                icon: Icons.priority_high_rounded,
                filterKey: 'high_priority',
                isDark: isDark,
              ),
              const SizedBox(width: 8),
              _buildAttentionCard(
                title: 'High Severity',
                count: attention['high_severity'] ?? 0,
                color: const Color(0xFFDC2626),
                icon: Icons.report_problem_rounded,
                filterKey: 'high_severity',
                isDark: isDark,
              ),
              const SizedBox(width: 8),
              _buildAttentionCard(
                title: 'AI Issues',
                count: attention['ai_validation_issues'] ?? 0,
                color: Colors.purple,
                icon: Icons.auto_awesome_motion_rounded,
                filterKey: 'ai_validated',
                isDark: isDark,
              ),
            ],
          ),
          const SizedBox(height: 18),

          // 3. QUEUE SELECTOR (All Complaints vs ML Review Queue)
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isDark ? AppDarkColors.surfaceSubdued : AppColors.surfaceSubdued,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      if (_queueType != 'all') {
                        setState(() => _queueType = 'all');
                        _loadDashboardData();
                      }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _queueType == 'all'
                            ? (isDark ? AppDarkColors.surface : Colors.white)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: _queueType == 'all' ? [AppShadows.card.first] : null,
                      ),
                      child: Center(
                        child: Text(
                          'All Complaints',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: _queueType == 'all' ? FontWeight.w800 : FontWeight.w600,
                            color: _queueType == 'all' ? AppColors.primary : AppColors.textSecondary,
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
                        setState(() => _queueType = 'ml_review');
                        _loadDashboardData();
                      }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: _queueType == 'ml_review'
                            ? (isDark ? AppDarkColors.surface : Colors.white)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: _queueType == 'ml_review' ? [AppShadows.card.first] : null,
                      ),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.verified_user_rounded, size: 14, color: AppColors.primary),
                            const SizedBox(width: 4),
                            Text(
                              'ML Review Queue',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _queueType == 'ml_review' ? FontWeight.w800 : FontWeight.w600,
                                color: _queueType == 'ml_review' ? AppColors.primary : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4. SEARCH BAR
          TextField(
            controller: _searchController,
            onSubmitted: (val) {
              setState(() => _searchQuery = val);
              _loadDashboardData();
            },
            decoration: InputDecoration(
              hintText: 'Search by ID, Category, Location...',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                        _loadDashboardData();
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              filled: true,
              fillColor: isDark ? AppDarkColors.surface : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: isDark ? AppDarkColors.border : AppColors.border),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 5. FILTER CHIPS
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
                _buildFilterChip('human_review_required', 'Human Review Required'),
                _buildFilterChip('ai_validated', 'AI Validated'),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 6. COMPLAINTS LIST
          if (_complaintsList.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: isDark ? AppDarkColors.surface : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
              ),
              child: Column(
                children: [
                  const Icon(Icons.search_off_rounded, size: 40, color: AppColors.textMuted),
                  const SizedBox(height: 8),
                  Text(
                    'No complaints found matching criteria',
                    style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            )
          else
            ..._complaintsList.map((c) => _buildComplaintCard(c, isDark)),
        ],
      ),
    );
  }

  Widget _buildOverviewCard({
    required String title,
    required int count,
    required Color color,
    required IconData icon,
    required bool isDark,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.surface : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 4),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
              ),
            ),
            Text(
              title,
              style: TextStyle(
                fontSize: 10.5,
                color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAttentionCard({
    required String title,
    required int count,
    required Color color,
    required IconData icon,
    required String filterKey,
    required bool isDark,
  }) {
    final isSelected = _activeFilter == filterKey;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _activeFilter = isSelected ? 'all' : filterKey;
          });
          _loadDashboardData();
        },
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.12)
                : (isDark ? AppDarkColors.surface : Colors.white),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? color : (isDark ? AppDarkColors.border : AppColors.border),
              width: isSelected ? 1.6 : 1.0,
            ),
            boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 4),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                title,
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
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
          setState(() => _activeFilter = selected ? key : 'all');
          _loadDashboardData();
        },
        selectedColor: AppColors.primary.withValues(alpha: 0.15),
        checkmarkColor: AppColors.primary,
        labelStyle: TextStyle(
          fontSize: 11.5,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: isSelected ? AppColors.primary : AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildComplaintCard(Map<String, dynamic> c, bool isDark) {
    final id = c['id'] ?? '';
    final category = c['category'] ?? 'General';
    final severity = c['severity'] ?? 'Medium';
    final priority = c['priority'] ?? 'Medium';
    final status = c['status'] ?? 'Submitted';
    final location = c['location'] ?? 'Location unavailable';
    final reportedAt = c['reported_at'] != null ? DateTime.tryParse(c['reported_at']) : null;
    final isLabeled = c['is_labeled'] == true;
    final aiDecision = c['ai_validation_status'] ?? 'VALIDATED';

    Color statusColor = AppColors.primary;
    if (status == 'In Progress') statusColor = AppColors.info;
    if (status == 'Resolved') statusColor = AppColors.success;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.surface : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => OfficerComplaintDetailScreen(complaintId: id),
                ),
              ).then((_) => _loadDashboardData());
            },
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
                            const Icon(Icons.report_problem_outlined, size: 16, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                category,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(color: statusColor, fontSize: 10.5, fontWeight: FontWeight.w700),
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
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Location
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 14, color: AppColors.textSecondary),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          location,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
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
                      _badge('AI: $aiDecision', aiDecision == 'VALIDATED' ? AppColors.success : AppColors.warning),
                      if (isLabeled)
                        _badge('ML Labeled', AppColors.primary)
                      else
                        _badge('Review Required', const Color(0xFFD97706)),
                    ],
                  ),

                  if (reportedAt != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Reported: ${reportedAt.day}/${reportedAt.month}/${reportedAt.year} ${reportedAt.hour.toString().padLeft(2, '0')}:${reportedAt.minute.toString().padLeft(2, '0')}',
                      style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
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
        return AppColors.error;
      case 'medium':
        return AppColors.warning;
      default:
        return AppColors.info;
    }
  }

  Widget _badge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 9.5, fontWeight: FontWeight.w700),
      ),
    );
  }

  // ============================================================
  // TAB 2: AI & ML DASHBOARD & DATASET READINESS
  // ============================================================
  Widget _buildAiMlTab(bool isDark) {
    final algorithms = _summaryData?['algorithms'] as List<dynamic>? ?? [];
    final dr = _summaryData?['dataset_readiness'] as Map<String, dynamic>? ?? {};

    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      color: AppColors.primary,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          // Section Title
          Text(
            '4-ALGORITHM SUPERVISION MATRIX',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Production YOLO defect detection and gated retraining status.',
            style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),

          // Render each of the 4 algorithms
          ...algorithms.map((alg) => _buildAlgorithmCard(alg as Map<String, dynamic>, isDark)),
          const SizedBox(height: 20),

          // Dataset Readiness Card
          Text(
            'DATASET READINESS GATES',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Verified human ground-truth counts required before triggering retraining pipelines.',
            style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),

          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? AppDarkColors.surface : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
              boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildGateRow(
                  label: 'Severity Labels (Random Forest)',
                  current: dr['severity_labels'] ?? 0,
                  target: dr['severity_gate'] ?? 300,
                  color: AppColors.primary,
                ),
                const Divider(height: 20),
                _buildGateRow(
                  label: 'Priority Labels (XGBoost)',
                  current: dr['priority_labels'] ?? 0,
                  target: dr['priority_gate'] ?? 300,
                  color: AppColors.info,
                ),
                const Divider(height: 20),
                _buildGateRow(
                  label: 'Human Review Labels (Logistic Regression)',
                  current: dr['human_review_labels'] ?? 0,
                  target: dr['human_review_gate'] ?? 100,
                  color: const Color(0xFFD97706),
                ),
                const SizedBox(height: 16),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Status: ${dr['training_readiness_status'] ?? 'COLLECTING VERIFIED LABELS'}\n'
                          'Synthetic and unverified records are strictly excluded by server-side audit.',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlgorithmCard(Map<String, dynamic> alg, bool isDark) {
    final name = alg['name'] ?? '';
    final target = alg['target'] ?? '';
    final role = alg['role'] ?? '';
    final output = alg['output'] ?? '';
    final status = alg['status'] ?? 'TRAINING GATED';
    final readinessText = alg['readiness_text'] ?? '';
    final progress = (alg['progress_percent'] as num?)?.toDouble() ?? 0.0;
    final isActive = alg['is_active'] == true;

    Color statusColor = isActive ? AppColors.success : const Color(0xFFD97706);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? AppDarkColors.surface : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? AppDarkColors.border : AppColors.border),
          boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        role.toString().isNotEmpty ? 'Role: $role' : 'Target: $target',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppDarkColors.textPrimary : AppColors.textPrimary,
                        ),
                      ),
                      if (output.toString().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Output: $output',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: isDark ? AppDarkColors.textSecondary : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Progress bar
            LinearProgressIndicator(
              value: (progress / 100.0).clamp(0.0, 1.0),
              backgroundColor: isDark ? AppDarkColors.surfaceSubdued : AppColors.surfaceSubdued,
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 6),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  readinessText,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                ),
                Text(
                  '${progress.toStringAsFixed(1)}%',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusColor),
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
    final double pct = (current / target).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            Text(
              '$current / $target',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: pct,
          backgroundColor: AppColors.surfaceSubdued,
          valueColor: AlwaysStoppedAnimation<Color>(color),
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
      ],
    );
  }
}

// ============================================================
// 3. COMPLAINT DETAIL & SUPERVISION SCREEN
// ============================================================
class OfficerComplaintDetailScreen extends StatefulWidget {
  final String complaintId;
  final Future<Map<String, dynamic>> Function(String id)? customDetailLoader;

  const OfficerComplaintDetailScreen({
    super.key,
    required this.complaintId,
    this.customDetailLoader,
  });

  @override
  State<OfficerComplaintDetailScreen> createState() => _OfficerComplaintDetailScreenState();
}

class _OfficerComplaintDetailScreenState extends State<OfficerComplaintDetailScreen> {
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
          backgroundColor: AppColors.success,
        ),
      );
      await _fetchDetail();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingStatus = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;

    return Scaffold(
      backgroundColor: isDark ? AppDarkColors.background : AppColors.background,
      appBar: AppBar(
        title: Text(
          'Supervise ${widget.complaintId}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchDetail,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: AppColors.error)))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Top ML Verification Button
                    CivicButton(
                      text: 'Verify ML Data',
                      icon: Icons.verified_user_rounded,
                      onPressed: () {
                        final ai = _detail?['ai_analysis'] as Map<String, dynamic>?;
                        final reportedIso = _detail?['reported_at'] as String?;
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MlVerificationScreen(
                              complaintId: widget.complaintId,
                              category: _detail?['category'],
                              location: _detail?['location'],
                              description: _detail?['citizen_description'],
                              imageUrl: _detail?['image_url'],
                              detectedCategory: ai?['detected_category'],
                              confidence: (ai?['ai_confidence'] as num?)?.toDouble(),
                              aiDecision: ai?['ai_decision'],
                              aiReason: ai?['ai_reason'],
                              submittedAt: reportedIso != null ? DateTime.tryParse(reportedIso) : null,
                            ),
                          ),
                        ).then((_) => _fetchDetail());
                      },
                      variant: CivicButtonVariant.primary,
                      size: CivicButtonSize.large,
                      fullWidth: true,
                    ),
                    const SizedBox(height: 16),

                    // SECTION: STATUS & SUPERVISION ACTION
                    _buildStatusCard(cardColor, borderColor, isDark),
                    const SizedBox(height: 16),

                    // SECTION 1: COMPLAINT INFORMATION
                    _buildComplaintInfoCard(cardColor, borderColor, isDark),
                    const SizedBox(height: 16),

                    // SECTION 2: AI ANALYSIS
                    _buildAiAnalysisCard(cardColor, borderColor, isDark),
                    const SizedBox(height: 16),

                    // SECTION 3: DUPLICATE & CORROBORATION
                    _buildDuplicateCard(cardColor, borderColor, isDark),
                    const SizedBox(height: 16),

                    // SECTION 4: ML VERIFICATION RECORD
                    _buildMlRecordCard(cardColor, borderColor, isDark),
                    const SizedBox(height: 24),
                  ],
                ),
    );
  }

  Widget _buildStatusCard(Color cardColor, Color borderColor, bool isDark) {
    final status = _detail?['status'] ?? 'Submitted';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('CURRENT STATUS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
                ),
                child: Text(status, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('Supervisory Action:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),

          Row(
            children: [
              if (status == 'Submitted' || status == 'Pending') ...[
                Expanded(
                  child: CivicButton(
                    text: 'Move to In Progress',
                    isLoading: _updatingStatus,
                    onPressed: _updatingStatus ? null : () => _changeStatus('In Progress'),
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
                    onPressed: _updatingStatus ? null : () => _changeStatus('Resolved'),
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

  Widget _buildComplaintInfoCard(Color cardColor, Color borderColor, bool isDark) {
    final category = _detail?['category'] ?? '—';
    final desc = _detail?['citizen_description'] ?? 'No citizen description provided.';
    final location = _detail?['location'] ?? '—';
    final lat = _detail?['latitude'];
    final lng = _detail?['longitude'];
    final reportedAt = _detail?['reported_at'] ?? '—';
    final imageUrl = _detail?['image_url'] as String?;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('COMPLAINT INFORMATION', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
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
                    color: AppColors.surfaceSubdued,
                    child: const Center(child: Icon(Icons.broken_image_rounded, size: 40, color: AppColors.textMuted)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          _detailRow('Category', category),
          _detailRow('Location', location),
          if (lat != null && lng != null)
            _detailRow('Coordinates', '$lat, $lng'),
          _detailRow('Reported', reportedAt),
          const SizedBox(height: 6),
          const Text('Description:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(desc, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  Widget _buildAiAnalysisCard(Color cardColor, Color borderColor, bool isDark) {
    final ai = _detail?['ai_analysis'] as Map<String, dynamic>? ?? {};
    final detectedCat = ai['detected_category'] ?? '—';
    final conf = (ai['ai_confidence'] as num?)?.toDouble() ?? 0.85;
    final decision = ai['ai_decision'] ?? 'VALIDATED';
    final reason = ai['ai_reason'] ?? 'Visual confirmation';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('AI ANALYSIS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('Candidate1 YOLOv8n', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primary)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _detailRow('Detected Category', detectedCat),
          _detailRow('Confidence', '${(conf * 100).toStringAsFixed(1)}%'),
          _detailRow('Decision', decision),
          _detailRow('Reason', reason),
        ],
      ),
    );
  }

  Widget _buildDuplicateCard(Color cardColor, Color borderColor, bool isDark) {
    final dupId = _detail?['duplicate_of_complaint_id'];
    final corroboration = _detail?['corroboration_count'] ?? 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('DUPLICATE / CORROBORATION INFORMATION', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
          const SizedBox(height: 10),
          _detailRow('Duplicate Of', dupId != null ? dupId.toString() : 'None (Original defect)'),
          _detailRow('Corroboration Count', '$corroboration citizen confirmation(s)'),
        ],
      ),
    );
  }

  Widget _buildMlRecordCard(Color cardColor, Color borderColor, bool isDark) {
    final existing = _detail?['existing_label'] as Map<String, dynamic>? ?? {};
    final isLabeled = existing['is_labeled'] == true;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: isDark ? AppShadows.darkCard : AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('ML GROUND-TRUTH RECORD', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isLabeled ? AppColors.success.withValues(alpha: 0.12) : const Color(0xFFD97706).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isLabeled ? 'LABELED & LOCKED' : 'PENDING REVIEW',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isLabeled ? AppColors.success : const Color(0xFFD97706),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isLabeled) ...[
            _detailRow('Final Severity', existing['final_severity'] ?? '—'),
            _detailRow('Final Priority', existing['final_priority'] ?? '—'),
            _detailRow('Human Review Required', existing['human_review_required'] == true ? 'Yes' : 'No'),
            if (existing['notes'] != null && existing['notes'].toString().isNotEmpty)
              _detailRow('Reviewer Notes', existing['notes'].toString()),
            if (existing['reviewed_at'] != null)
              _detailRow('Reviewed At', existing['reviewed_at'].toString()),
          ] else ...[
            const Text(
              'No human ML label has been saved yet for this complaint. Tap "Verify ML Data" above to record ground-truth values.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
