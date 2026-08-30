import 'package:flutter/material.dart';
import 'api_service.dart';
import 'main.dart';
import 'core/theme/theme_controller.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_shadows.dart';

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

// ============================================================
// NEARBY ISSUES SCREEN
// ============================================================
class NearbyIssuesScreen extends StatelessWidget {
  const NearbyIssuesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final issues = [
      {'title': 'Pothole', 'loc': 'MG Road, 0.4 km away', 'severity': 'High', 'color': isDark ? AppDarkColors.error : Colors.red},
      {'title': 'Garbage Overflow', 'loc': 'Park Street, 0.8 km away', 'severity': 'Medium', 'color': isDark ? AppDarkColors.warning : const Color(0xFFE08E1D)},
      {'title': 'Broken Street Light', 'loc': 'Sector 12, 1.2 km away', 'severity': 'Low', 'color': isDark ? AppDarkColors.primary : kPrimaryGreen},
      {'title': 'Water Leakage', 'loc': 'Sector 21, 1.5 km away', 'severity': 'High', 'color': isDark ? AppDarkColors.error : Colors.red},
    ];

    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final iconBgColor = isDark ? AppDarkColors.primaryTint : kBackground;
    final iconFgColor = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Nearby Issues',
          style: TextStyle(color: titleColor, fontWeight: FontWeight.w700, fontSize: 18),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: issues.length,
        itemBuilder: (context, index) {
          final issue = issues[index];
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(14),
              border: isDark ? Border.all(color: AppDarkColors.border, width: 1) : null,
              boxShadow: isDark
                  ? AppShadows.darkCard
                  : [
                      BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
                    ],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: iconBgColor, borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.location_on_rounded, color: iconFgColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(issue['title'] as String,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: titleColor)),
                      const SizedBox(height: 2),
                      Text(issue['loc'] as String, style: TextStyle(fontSize: 12, color: subColor)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (issue['color'] as Color).withOpacity(isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    issue['severity'] as String,
                    style: TextStyle(fontSize: 11, color: issue['color'] as Color, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ============================================================
// MY COMPLAINTS SCREEN (connected to backend)
// ============================================================
class MyComplaintsScreen extends StatefulWidget {
  const MyComplaintsScreen({super.key});

  @override
  State<MyComplaintsScreen> createState() => _MyComplaintsScreenState();
}

class _MyComplaintsScreenState extends State<MyComplaintsScreen> {
  late Future<List<Complaint>> _complaintsFuture;

  @override
  void initState() {
    super.initState();
    _complaintsFuture = ApiService.getComplaints();
  }

  Color _statusColor(String status, bool isDark) {
    switch (status) {
      case 'Resolved':
        return isDark ? AppDarkColors.success : kPrimaryGreen;
      case 'In Progress':
        return isDark ? AppDarkColors.warning : const Color(0xFFE08E1D);
      default:
        return isDark ? AppDarkColors.info : Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final cardColor = isDark ? AppDarkColors.surface : Colors.white;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subColor = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final spinnerColor = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'My Complaints',
          style: TextStyle(color: titleColor, fontWeight: FontWeight.w700, fontSize: 18),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: FutureBuilder<List<Complaint>>(
        future: _complaintsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Center(child: CircularProgressIndicator(color: spinnerColor));
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Could not connect to backend.\nMake sure uvicorn is running.\n\n${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subColor),
                ),
              ),
            );
          }
          final complaints = snapshot.data ?? [];
          return ListView.builder(
            padding: const EdgeInsets.all(20),
            itemCount: complaints.length,
            itemBuilder: (context, index) {
              final c = complaints[index];
              final sColor = _statusColor(c.status, isDark);
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: isDark ? Border.all(color: AppDarkColors.border, width: 1) : null,
                  boxShadow: isDark
                      ? AppShadows.darkCard
                      : [
                          BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
                        ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.category,
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: titleColor)),
                          const SizedBox(height: 2),
                          Text(c.id, style: TextStyle(fontSize: 11.5, color: subColor)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: sColor.withOpacity(isDark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        c.status,
                        style: TextStyle(fontSize: 11, color: sColor, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ============================================================
// REWARDS SCREEN
// ============================================================
class RewardsScreen extends StatelessWidget {
  const RewardsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final titleColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final cardBannerColor = isDark ? const Color(0xFF102A4A) : kPrimaryGreen;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'Rewards & Reputation',
          style: TextStyle(color: titleColor, fontWeight: FontWeight.w700, fontSize: 18),
        ),
        iconTheme: IconThemeData(color: titleColor),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardBannerColor,
                borderRadius: BorderRadius.circular(20),
                border: isDark ? Border.all(color: AppDarkColors.border, width: 1) : null,
                boxShadow: isDark ? AppShadows.darkPrimaryGlow : null,
              ),
              child: Column(
                children: [
                  const Icon(Icons.emoji_events_rounded, color: Colors.white, size: 44),
                  const SizedBox(height: 10),
                  const Text('Civic Guardian', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  const Text('Reputation Score: 92/100', style: TextStyle(color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _statColumn('34', 'Valid'),
                      _statColumn('0', 'False'),
                      _statColumn('120', 'Points'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('Badges', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: titleColor)),
            const SizedBox(height: 12),
            Row(
              children: [
                _badge(context, '🥉', 'Civic Helper', true, isDark),
                const SizedBox(width: 12),
                _badge(context, '🥈', 'Civic Guardian', true, isDark),
                const SizedBox(width: 12),
                _badge(context, '🥇', 'Civic Champion', false, isDark),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statColumn(String value, String label) {
    return Column(
      children: [
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
    );
  }

  Widget _badge(BuildContext context, String emoji, String label, bool earned, bool isDark) {
    final borderCol = earned
        ? (isDark ? AppDarkColors.primary : kPrimaryGreen)
        : (isDark ? const Color(0xFF1E334D) : Colors.grey.shade300);
    final cardCol = isDark ? AppDarkColors.surface : Colors.white;
    final textCol = earned
        ? (isDark ? AppDarkColors.textPrimary : kTextDark)
        : (isDark ? AppDarkColors.textMuted : Colors.grey);

    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: cardCol,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderCol, width: 1.4),
          boxShadow: isDark ? AppShadows.darkCard : null,
        ),
        child: Column(
          children: [
            Opacity(
              opacity: earned ? 1.0 : 0.3,
              child: Text(emoji, style: const TextStyle(fontSize: 28)),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: textCol,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// PROFILE SCREEN (REAL — shows logged-in user, Theme Mode toggle, real Log Out)
// ============================================================
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _logout(BuildContext context) {
    ApiService.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ApiService.currentUser;
    final displayName = user?.name ?? 'Guest';
    final displayEmail = user?.email ?? 'Not logged in';

    final bgColor = isDark ? AppDarkColors.background : kBackground;
    final avatarBgColor = isDark ? AppDarkColors.primary : kPrimaryGreen;
    final nameColor = isDark ? AppDarkColors.textPrimary : kTextDark;
    final emailColor = isDark ? AppDarkColors.textSecondary : kTextGrey;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Column(
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: avatarBgColor,
                        shape: BoxShape.circle,
                        boxShadow: isDark ? AppShadows.darkFabGlow : null,
                      ),
                      child: const Icon(Icons.person, color: Colors.white, size: 44),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      displayName,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: nameColor),
                    ),
                    Text(
                      displayEmail,
                      style: TextStyle(fontSize: 12, color: emailColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),

              // THEME MODE TOGGLE
              _themeToggleTile(context, isDark),

              // NAVIGATION TILES (Identical destinations & callbacks)
              _profileTile(
                context,
                Icons.list_alt_outlined,
                'My Complaints',
                isDark: isDark,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MyComplaintsScreen()),
                ),
              ),
              _profileTile(
                context,
                Icons.emoji_events_outlined,
                'Rewards & Badges',
                isDark: isDark,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RewardsScreen()),
                ),
              ),
              _profileTile(
                context,
                Icons.notifications_outlined,
                'Notification Settings',
                isDark: isDark,
              ),
              _profileTile(
                context,
                Icons.privacy_tip_outlined,
                'Privacy & Security',
                isDark: isDark,
              ),
              _profileTile(
                context,
                Icons.help_outline_rounded,
                'Help & Support',
                isDark: isDark,
              ),
              _profileTile(
                context,
                Icons.logout_rounded,
                user == null ? 'Continue to Login' : 'Log Out',
                isDestructive: true,
                isDark: isDark,
                onTap: () => _logout(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _themeToggleTile(BuildContext context, bool isDark) {
    final tileBg = isDark ? AppDarkColors.surface : Colors.white;
    final tileBorder = isDark ? AppDarkColors.border : Colors.transparent;
    final titleCol = isDark ? AppDarkColors.textPrimary : kTextDark;
    final subCol = isDark ? AppDarkColors.textSecondary : kTextGrey;
    final iconCol = isDark ? AppDarkColors.primary : kPrimaryGreen;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tileBorder, width: 1.0),
        boxShadow: isDark
            ? AppShadows.darkCard
            : [
                BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
              ],
      ),
      child: Row(
        children: [
          Icon(
            isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
            color: iconCol,
            size: 22,
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Theme Mode',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: titleCol),
              ),
              Text(
                isDark ? 'Dark (Night City)' : 'Light (Nature)',
                style: TextStyle(fontSize: 11.5, color: subCol),
              ),
            ],
          ),
          const Spacer(),
          Switch.adaptive(
            value: isDark,
            activeColor: AppDarkColors.primary,
            activeTrackColor: AppDarkColors.primaryLight,
            inactiveThumbColor: kPrimaryGreen,
            inactiveTrackColor: const Color(0xFFC7EAC5),
            onChanged: (bool val) {
              CivicThemeController.setThemeMode(val ? ThemeMode.dark : ThemeMode.light);
            },
          ),
        ],
      ),
    );
  }

  Widget _profileTile(
    BuildContext context,
    IconData icon,
    String label, {
    bool isDestructive = false,
    bool isDark = false,
    VoidCallback? onTap,
  }) {
    final tileBg = isDark ? AppDarkColors.surface : Colors.white;
    final tileBorder = isDark ? AppDarkColors.border : Colors.transparent;
    final textCol = isDestructive
        ? (isDark ? AppDarkColors.error : Colors.red)
        : (isDark ? AppDarkColors.textPrimary : kTextDark);
    final iconCol = isDestructive
        ? (isDark ? AppDarkColors.error : Colors.red)
        : (isDark ? AppDarkColors.primary : kPrimaryGreen);
    final chevronCol = isDark ? AppDarkColors.textMuted : kTextGrey;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: tileBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tileBorder, width: 1.0),
          boxShadow: isDark
              ? AppShadows.darkCard
              : [
                  BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
                ],
        ),
        child: Row(
          children: [
            Icon(icon, color: iconCol, size: 22),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: textCol,
              ),
            ),
            const Spacer(),
            Icon(Icons.chevron_right_rounded, color: chevronCol),
          ],
        ),
      ),
    );
  }
}