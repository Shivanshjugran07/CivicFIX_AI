import 'package:flutter/material.dart';
import 'api_service.dart';
import 'main.dart';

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
    final issues = [
      {'title': 'Pothole', 'loc': 'MG Road, 0.4 km away', 'severity': 'High', 'color': Colors.red},
      {'title': 'Garbage Overflow', 'loc': 'Park Street, 0.8 km away', 'severity': 'Medium', 'color': const Color(0xFFE08E1D)},
      {'title': 'Broken Street Light', 'loc': 'Sector 12, 1.2 km away', 'severity': 'Low', 'color': kPrimaryGreen},
      {'title': 'Water Leakage', 'loc': 'Sector 21, 1.5 km away', 'severity': 'High', 'color': Colors.red},
    ];

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text('Nearby Issues',
            style: TextStyle(color: kTextDark, fontWeight: FontWeight.w700, fontSize: 18)),
        iconTheme: const IconThemeData(color: kTextDark),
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
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 8, offset: const Offset(0, 2)),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: kBackground, borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.location_on_rounded, color: kPrimaryGreen, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(issue['title'] as String,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kTextDark)),
                      const SizedBox(height: 2),
                      Text(issue['loc'] as String, style: const TextStyle(fontSize: 12, color: kTextGrey)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: (issue['color'] as Color).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(issue['severity'] as String,
                      style: TextStyle(fontSize: 11, color: issue['color'] as Color, fontWeight: FontWeight.w600)),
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

  Color _statusColor(String status) {
    switch (status) {
      case 'Resolved':
        return kPrimaryGreen;
      case 'In Progress':
        return const Color(0xFFE08E1D);
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text('My Complaints',
            style: TextStyle(color: kTextDark, fontWeight: FontWeight.w700, fontSize: 18)),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: FutureBuilder<List<Complaint>>(
        future: _complaintsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: kPrimaryGreen));
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Could not connect to backend.\nMake sure uvicorn is running.\n\n${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kTextGrey),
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
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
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
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kTextDark)),
                          const SizedBox(height: 2),
                          Text(c.id, style: const TextStyle(fontSize: 11.5, color: kTextGrey)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _statusColor(c.status).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(c.status,
                          style: TextStyle(fontSize: 11, color: _statusColor(c.status), fontWeight: FontWeight.w600)),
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
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text('Rewards & Reputation',
            style: TextStyle(color: kTextDark, fontWeight: FontWeight.w700, fontSize: 18)),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(color: kPrimaryGreen, borderRadius: BorderRadius.circular(20)),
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
            const Text('Badges', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kTextDark)),
            const SizedBox(height: 12),
            Row(
              children: [
                _badge('🥉', 'Civic Helper', true),
                const SizedBox(width: 12),
                _badge('🥈', 'Civic Guardian', true),
                const SizedBox(width: 12),
                _badge('🥇', 'Civic Champion', false),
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

  Widget _badge(String emoji, String label, bool earned) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: earned ? kPrimaryGreen : Colors.grey.shade300, width: 1.4),
        ),
        child: Column(
          children: [
            Opacity(
              opacity: earned ? 1.0 : 0.3,
              child: Text(emoji, style: const TextStyle(fontSize: 28)),
            ),
            const SizedBox(height: 6),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: earned ? kTextDark : Colors.grey)),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// PROFILE SCREEN (REAL — shows the logged-in user, real Log Out)
// ============================================================
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _logout(BuildContext context) {
    ApiService.logout();
    // Clear the whole navigation stack and go back to the Login screen,
    // so the user can't press "back" into a screen that needs a session.
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Show the real logged-in user, or a friendly guest placeholder.
    final user = ApiService.currentUser;
    final displayName = user?.name ?? 'Guest';
    final displayEmail = user?.email ?? 'Not logged in';

    return Scaffold(
      backgroundColor: kBackground,
      body: SafeArea(
        child: Padding(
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
                      decoration: const BoxDecoration(color: kPrimaryGreen, shape: BoxShape.circle),
                      child: const Icon(Icons.person, color: Colors.white, size: 44),
                    ),
                    const SizedBox(height: 12),
                    Text(displayName,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: kTextDark)),
                    Text(displayEmail, style: const TextStyle(fontSize: 12, color: kTextGrey)),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              _profileTile(
                Icons.list_alt_outlined,
                'My Complaints',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MyComplaintsScreen()),
                ),
              ),
              _profileTile(
                Icons.emoji_events_outlined,
                'Rewards & Badges',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RewardsScreen()),
                ),
              ),
              _profileTile(Icons.notifications_outlined, 'Notification Settings'),
              _profileTile(Icons.privacy_tip_outlined, 'Privacy & Security'),
              _profileTile(Icons.help_outline_rounded, 'Help & Support'),
              _profileTile(
                Icons.logout_rounded,
                user == null ? 'Continue to Login' : 'Log Out',
                isDestructive: true,
                onTap: () => _logout(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileTile(IconData icon, String label, {bool isDestructive = false, VoidCallback? onTap}) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(icon, color: isDestructive ? Colors.red : kPrimaryGreen, size: 22),
            const SizedBox(width: 14),
            Text(label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: isDestructive ? Colors.red : kTextDark)),
            const Spacer(),
            const Icon(Icons.chevron_right_rounded, color: kTextGrey),
          ],
        ),
      ),
    );
  }
}