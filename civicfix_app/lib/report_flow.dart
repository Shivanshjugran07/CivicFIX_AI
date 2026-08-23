import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'api_service.dart';
import 'main.dart';

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

// ---------------- Small reusable entrance animation wrapper ----------------
// Fades and slides a child up into place after an optional delay. Used to
// stagger sections in one after another (matches the pattern used on Home).
class _EntranceFade extends StatefulWidget {
  final Widget child;
  final Duration delay;
  const _EntranceFade({required this.child, this.delay = Duration.zero});

  @override
  State<_EntranceFade> createState() => _EntranceFadeState();
}

class _EntranceFadeState extends State<_EntranceFade>
    with TickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacity;
  late Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _offset = Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}

// ---------------- Small reusable press-to-scale wrapper ----------------
class _Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Pressable({required this.child, this.onTap});

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;
  void _set(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

// ============================================================
// SCREEN 4: REPORT ISSUE (Capture/Upload)
// ============================================================
class ReportIssueScreen extends StatefulWidget {
  const ReportIssueScreen({super.key});

  @override
  State<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

class _ReportIssueScreenState extends State<ReportIssueScreen> {
  XFile? _imageFile;
  Uint8List? _imageBytes;
  bool _submitting = false;

  // NEW: real GPS state — loading while we fetch it, an error message if
  // it fails, and the resolved coordinates/address once we have them.
  bool _locating = true;
  String? _locationError;
  double? _latitude;
  double? _longitude;
  String _locationText = 'Fetching your location…';
bool _loadingNearbyRoads = false;
String? _nearbyRoadsError;
List<NearbyRoad> _nearbyRoads = [];
NearbyRoad? _selectedRoad;
  @override
  void initState() {
    super.initState();
    _fetchLocation();
  }

  Future<void> _fetchLocation() async {
  setState(() {
    _locating = true;
    _locationError = null;
    _loadingNearbyRoads = false;
    _nearbyRoadsError = null;
    _nearbyRoads = [];
    _selectedRoad = null;
  });

  try {
    final result = await ApiService.getCurrentLocation();

    if (!mounted) return;

    setState(() {
      _latitude = result.latitude;
      _longitude = result.longitude;
      _locationText = result.address;
      _locating = false;
    });

    // GPS milne ke baad nearby roads dhundo
    await _fetchNearbyRoads();
  } catch (e) {
    if (!mounted) return;

    setState(() {
      _locationError =
          e.toString().replaceFirst('Exception: ', '');
      _locating = false;
    });
  }
}
Future<void> _fetchNearbyRoads() async {
  if (_latitude == null || _longitude == null) return;

  setState(() {
    _loadingNearbyRoads = true;
    _nearbyRoadsError = null;
    _nearbyRoads = [];
    _selectedRoad = null;
  });

  try {
    final roads = await ApiService.getNearbyRoads(
      latitude: _latitude!,
      longitude: _longitude!,
    );

    if (!mounted) return;

    setState(() {
      _nearbyRoads = roads;
      _loadingNearbyRoads = false;
      if (roads.isEmpty) {
        _nearbyRoadsError =
            'No nearby roads were found. Please try again.';
      }
    });
  } catch (e) {
    if (!mounted) return;

    setState(() {
      _loadingNearbyRoads = false;
      _nearbyRoadsError =
          'Could not load nearby roads. Please try again.';
    });
  }
}
  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: source, imageQuality: 85);
    if (picked != null) {
      final bytes = await picked.readAsBytes();
      setState(() {
        _imageFile = picked;
        _imageBytes = bytes;
      });
    }
  }

  Future<void> _submitReport() async {
    if (_imageFile == null || _selectedRoad == null) return;
    setState(() => _submitting = true);
    try {
      if (!mounted) return;
      final imageFile = _imageFile!;
      final selectedRoad = _selectedRoad!;
      setState(() => _submitting = false);
      Navigator.of(context).push(
        slideFadeRoute(
          AIDetectionScreen(
            imageFile: imageFile,
            latitude: selectedRoad.latitude,
            longitude: selectedRoad.longitude,
            location: selectedRoad.name,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Something went wrong: $e')),
      );
      setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photoTaken = _imageBytes != null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text(
          'Report an Issue',
          style: TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      backgroundColor: kBackground,
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _EntranceFade(
                    child: const Text(
                      'Capture or upload image',
                      style: TextStyle(fontSize: 13, color: kTextGrey),
                    ),
                  ),
                  const SizedBox(height: 14),

                  _EntranceFade(
                    delay: const Duration(milliseconds: 60),
                    child: _Pressable(
                      onTap: () => _pickImage(ImageSource.gallery),
                      child: Container(
                        height: 220,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: photoTaken
                                ? Colors.transparent
                                : const Color(0xFFD8D8D8),
                            width: 1.4,
                          ),
                        ),
                        child: photoTaken
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: Stack(
                                  alignment: Alignment.center,
                                  fit: StackFit.expand,
                                  children: [
                                    Image.memory(
                                      _imageBytes!,
                                      fit: BoxFit.cover,
                                    ),
                                    Positioned(
                                      bottom: 10,
                                      right: 10,
                                      child: TweenAnimationBuilder<double>(
                                        tween: Tween(begin: 0.0, end: 1.0),
                                        duration:
                                            const Duration(milliseconds: 350),
                                        curve: Curves.elasticOut,
                                        builder: (context, value, child) =>
                                            Transform.scale(
                                          scale: value,
                                          child: child,
                                        ),
                                        child: CircleAvatar(
                                          backgroundColor: Colors.white,
                                          radius: 16,
                                          child: Icon(
                                            Icons.check,
                                            color: kPrimaryGreen,
                                            size: 18,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.camera_alt_outlined,
                                    size: 44,
                                    color: Colors.grey.shade400,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Tap to capture photo',
                                    style: TextStyle(
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  _EntranceFade(
                    delay: const Duration(milliseconds: 120),
                    child: Row(
                      children: [
                        Expanded(
                          child: _sourceButton(
                            icon: Icons.camera_alt_rounded,
                            label: 'Camera',
                            onTap: () => _pickImage(ImageSource.camera),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _sourceButton(
                            icon: Icons.photo_library_rounded,
                            label: 'Gallery',
                            onTap: () => _pickImage(ImageSource.gallery),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  _EntranceFade(
                    delay: const Duration(milliseconds: 180),
                    child: const Text(
                      'Auto Location (GPS)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: kTextDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  _EntranceFade(
                    delay: const Duration(milliseconds: 220),
                    child: _buildLocationCard(),
                  ),

                  // Extra bottom space so the scroll view never places
                  // important content underneath a parent bottom navigation bar.
                  const SizedBox(height: 12),

_EntranceFade(
  delay: const Duration(milliseconds: 260),
  child: _buildNearbyRoadsCard(),
),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),

          // ------------------------------------------------------------
          // FIX: Persistent action button.
          //
          // Previously this button was inside the SingleChildScrollView,
          // below the GPS card. On the phone it was effectively hidden
          // below the visible content/bottom navigation area.
          //
          // The button now stays visible whenever an image is selected.
          // It moves to the AI Detection screen; the actual complaint
          // creation happens after AI detection in AIDetectionScreen.
          // ------------------------------------------------------------
          if (photoTaken)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                decoration: BoxDecoration(
                  color: kBackground,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.06),
                      blurRadius: 10,
                      offset: const Offset(0, -3),
                    ),
                  ],
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: (_submitting || _selectedRoad == null)
    ? null
    : _submitReport,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimaryGreen,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey.shade300,
disabledForegroundColor: Colors.grey.shade600,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.auto_awesome_rounded, size: 20),
                              SizedBox(width: 8),
                              Text(
                                'Analyze Issue',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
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
    );
  }

  // NEW: shows a loading spinner while GPS resolves, a retry prompt if it
  // failed (e.g. permission denied), or the real address/coordinates.
  Widget _buildLocationCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _locationError != null
                    ? Icons.location_off_rounded
                    : Icons.location_on_rounded,
                color: _locationError != null ? Colors.red : kPrimaryGreen,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _locating
                    ? Row(
                        children: const [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: kPrimaryGreen),
                          ),
                          SizedBox(width: 10),
                          Text('Fetching your location…',
                              style:
                                  TextStyle(fontSize: 13, color: kTextGrey)),
                        ],
                      )
                    : (_locationError != null
                        ? Text(_locationError!,
                            style: const TextStyle(
                                fontSize: 12.5, color: Colors.red))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_locationText,
                                  style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: kTextDark)),
                              if (_latitude != null && _longitude != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                    '${_latitude!.toStringAsFixed(4)}° N, ${_longitude!.toStringAsFixed(4)}° E',
                                    style: const TextStyle(
                                        fontSize: 11.5, color: kTextGrey)),
                              ],
                            ],
                          )),
              ),
            ],
          ),
          if (_locationError != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _fetchLocation,
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: kPrimaryGreen),
                  foregroundColor: kPrimaryGreen,
                ),
                child: const Text('Retry'),
              ),
            ),
          ],
        ],
      ),
    );
  }
// NEW: Shows nearby-road candidates from GET /nearby-roads as a
// tappable list — loading state, error + retry, empty state, and a
// clear check/highlight on the selected road.
Widget _buildNearbyRoadsCard() {
  if (_loadingNearbyRoads) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: const [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: kPrimaryGreen),
          ),
          SizedBox(width: 10),
          Text('Finding nearby roads…',
              style: TextStyle(fontSize: 13, color: kTextGrey)),
        ],
      ),
    );
  }

  if (_nearbyRoadsError != null) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.red.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.location_off_rounded, color: Colors.red, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(_nearbyRoadsError!,
                    style: const TextStyle(fontSize: 12.5, color: Colors.red)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _fetchNearbyRoads,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: kPrimaryGreen),
                foregroundColor: kPrimaryGreen,
              ),
              child: const Text('Retry'),
            ),
          ),
        ],
      ),
    );
  }

  if (_nearbyRoads.isEmpty) {
    // GPS not resolved yet, or hasn't been searched — nothing to show.
    return const SizedBox.shrink();
  }

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Select the exact road/location',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: kTextDark,
          ),
        ),
        const SizedBox(height: 10),
        ...List.generate(_nearbyRoads.length, (index) {
          final road = _nearbyRoads[index];
          final isSelected = identical(_selectedRoad, road);
          return Padding(
            padding: EdgeInsets.only(
              bottom: index == _nearbyRoads.length - 1 ? 0 : 8,
            ),
            child: _Pressable(
              onTap: () => setState(() => _selectedRoad = road),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? kPrimaryGreen.withOpacity(0.08)
                      : kBackground,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected ? kPrimaryGreen : Colors.transparent,
                    width: 1.4,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: isSelected ? kPrimaryGreen : Colors.grey.shade400,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            road.name,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: kTextDark,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${road.distanceMeters.toStringAsFixed(1)} m away',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: kTextGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    ),
  );
}
  Widget _sourceButton(
      {required IconData icon,
      required String label,
      required VoidCallback onTap}) {
    return _Pressable(
      onTap: onTap,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, color: kPrimaryGreen, size: 20),
        label: Text(label, style: const TextStyle(color: kTextDark)),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 14),
          backgroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFFD8D8D8)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}

// ============================================================
// SCREEN 5: AI DETECTION (REAL — calls /detect endpoint)
// ============================================================
class AIDetectionScreen extends StatefulWidget {
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String location;

  const AIDetectionScreen({
    super.key,
    required this.imageFile,
    this.latitude = 28.7041,
    this.longitude = 77.1025,
    this.location = '123, MG Road, Sector 15, City',
  });

  @override
  State<AIDetectionScreen> createState() => _AIDetectionScreenState();
}

class _AIDetectionScreenState extends State<AIDetectionScreen>
    with TickerProviderStateMixin {
  bool _detecting = true;
  bool _error = false;
  late AnimationController _spinController;
  late AnimationController _pulseController;

  String _category = '';
  String _severity = '';
  double _confidence = 0.0;
  int _roadDamageScore = 0;
  bool _detected = false;
  bool _isDuplicate = false;
  String _complaintId = '';

  @override
  void initState() {
    super.initState();
    _spinController =
        AnimationController(vsync: this, duration: const Duration(seconds: 1))
          ..repeat();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _runDetection();
  }

  Future<void> _runDetection() async {
    try {
      final result = await ApiService.detectPothole(widget.imageFile);

      final detected = result['detected'] as bool? ?? false;
      final category = result['category'] as String? ?? 'Unknown';
      final confidence = (result['confidence'] as num?)?.toDouble() ?? 0.0;
      final severity = result['severity'] as String? ?? 'Low';
      final roadDamageScore = (result['road_damage_score'] as num?)?.toInt() ?? 0;

      String complaintId = '';
      bool isDuplicate = false;
      if (detected) {
        final result2 = await ApiService.checkAndCreateComplaint(
          imageFile: widget.imageFile,
          category: category,
          severity: severity,
          roadDamageScore: roadDamageScore,
          latitude: widget.latitude,
          longitude: widget.longitude,
          location: widget.location,
        );
        isDuplicate = result2['duplicate'] as bool? ?? false;
        complaintId = (result2['complaint']?['id'] as String?) ?? '';
      }

      if (!mounted) return;
      setState(() {
        _detected = detected;
        _isDuplicate = isDuplicate;
        _category = category;
        _confidence = confidence;
        _severity = severity;
        _roadDamageScore = roadDamageScore;
        _complaintId = complaintId;
        _detecting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _detecting = false;
      });
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          _detecting
              ? 'AI Detection in Progress'
              : (_detected
                  ? (_isDuplicate ? 'Already Reported' : 'Complaint Confirmed!')
                  : 'Complaint Confirmed!'),
          style: const TextStyle(
              color: kTextDark, fontWeight: FontWeight.w700, fontSize: 18),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28.0),
        child: _detecting
            ? _buildDetecting()
            : (_error
                ? _buildError()
                : (_detected ? _buildResult(context) : _buildNoIssue(context))),
      ),
    );
  }

  Widget _buildDetecting() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedBuilder(
          animation: _pulseController,
          builder: (context, child) {
            final scale = 1.0 + (_pulseController.value * 0.08);
            return Transform.scale(scale: scale, child: child);
          },
          child: RotationTransition(
            turns: _spinController,
            child: Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: kPrimaryGreen, width: 4),
              ),
              child: const Icon(Icons.autorenew_rounded,
                  color: kPrimaryGreen, size: 36),
            ),
          ),
        ),
        const SizedBox(height: 28),
        const Text('Detecting Issue...',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, color: kTextDark)),
        const SizedBox(height: 8),
        const Text(
          'Our AI is analyzing the image to identify\nthe defect and calculate severity.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: kTextGrey),
        ),
      ],
    );
  }

  Widget _buildError() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.error_outline_rounded, color: Colors.red, size: 60),
        const SizedBox(height: 20),
        const Text('Could not reach the AI server',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w600, color: kTextDark)),
        const SizedBox(height: 8),
        const Text(
          'Make sure the backend is running and try again.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: kTextGrey),
        ),
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: ElevatedButton.styleFrom(
            backgroundColor: kPrimaryGreen,
            foregroundColor: Colors.white,
          ),
          child: const Text('Go Back'),
        ),
      ],
    );
  }

  Widget _buildNoIssue(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.check_circle_outline_rounded,
            color: kPrimaryGreen, size: 60),
        const SizedBox(height: 20),
        const Text('No Issue Detected',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w700, color: kTextDark)),
        const SizedBox(height: 8),
        const Text(
          'The AI could not find a pothole or civic issue\nin this image. Try a clearer photo.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: kTextGrey),
        ),
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: ElevatedButton.styleFrom(
            backgroundColor: kPrimaryGreen,
            foregroundColor: Colors.white,
          ),
          child: const Text('Try Again'),
        ),
      ],
    );
  }

  Widget _buildResult(BuildContext context) {
    final severityColor = _severity == 'High'
        ? Colors.red
        : (_severity == 'Medium' ? Colors.orange : Colors.green);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 10),
          Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 500),
              curve: Curves.elasticOut,
              builder: (context, value, child) =>
                  Transform.scale(scale: value, child: child),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                    color: _isDuplicate ? Colors.orange : kPrimaryGreen,
                    shape: BoxShape.circle),
                child: Icon(
                    _isDuplicate ? Icons.report_gmailerrorred_rounded : Icons.check_rounded,
                    color: Colors.white, size: 34),
              ),
            ),
          ),
          if (_isDuplicate) ...[
            const SizedBox(height: 16),
            _EntranceFade(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.orange.withOpacity(0.4)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: Colors.orange, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'This issue was already reported nearby! Your report has been linked to the existing complaint instead of creating a duplicate.',
                        style: TextStyle(fontSize: 12.5, color: kTextDark),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          _EntranceFade(
            delay: const Duration(milliseconds: 80),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: kBackground,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.warning_amber_rounded,
                        color: kPrimaryGreen, size: 26),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_category,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: kTextDark)),
                        const SizedBox(height: 2),
                        Text(
                            '$_severity Severity  •  ${(_confidence * 100).toStringAsFixed(1)}% confidence',
                            style: const TextStyle(fontSize: 12, color: kTextGrey)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _EntranceFade(
            delay: const Duration(milliseconds: 140),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _infoRow('Complaint ID', _complaintId),
                  const Divider(height: 20),
                  _infoRow('Location', widget.location),
                  const Divider(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Road Damage Score',
                          style: TextStyle(fontSize: 13, color: kTextGrey)),
                      Row(
                        children: [
                          Text('$_roadDamageScore / 100',
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: kTextDark)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: severityColor.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(_severity,
                                style: TextStyle(
                                    fontSize: 11,
                                    color: severityColor,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 26),
          _EntranceFade(
            delay: const Duration(milliseconds: 200),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    slideFadeRoute(
                      TimelineScreen(complaintId: _complaintId),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimaryGreen,
                  foregroundColor: Colors.white,
                  shape:
                      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                child: const Text('View Details',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: kTextGrey)),
        Flexible(
          child: Text(value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w600, color: kTextDark)),
        ),
      ],
    );
  }
}

// ============================================================
// SCREEN 7: COMPLAINT TIMELINE TRACKER (REAL — built from the
// complaint's actual status instead of a fixed fake schedule)
// ============================================================
class TimelineScreen extends StatefulWidget {
  final String complaintId;
  const TimelineScreen({super.key, required this.complaintId});

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  late Future<Complaint> _complaintFuture;

  // Canonical step order. We infer which ones are "done" from the
  // complaint's current status/assignment fields, since the backend
  // doesn't (yet) expose a full per-step timestamp history.
  static const _stepOrder = [
    'Submitted',
    'AI Verified',
    'Department Assigned',
    'Officer Accepted',
    'In Progress',
    'Resolved',
  ];

  @override
  void initState() {
    super.initState();
    _complaintFuture = ApiService.getComplaintById(widget.complaintId);
  }

  int _doneStepCount(Complaint c) {
    // Every complaint that exists has at least been Submitted + AI Verified.
    int done = 2;
    if (c.assignedDepartmentName != null) done = 3;
    if (c.assignedOfficerName != null) done = 4;
    if (c.status == 'In Progress') done = 5;
    if (c.status == 'Resolved') done = 6;
    return done;
  }

  String _formatDate(String? iso) {
    if (iso == null) return '—';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '—';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $ampm, ${dt.day} ${months[dt.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        iconTheme: const IconThemeData(color: kTextDark),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Track Complaint',
                style: TextStyle(
                    color: kTextDark, fontWeight: FontWeight.w700, fontSize: 17)),
            Text('ID: ${widget.complaintId}',
                style: const TextStyle(color: kTextGrey, fontSize: 11.5)),
          ],
        ),
      ),
      body: FutureBuilder<Complaint>(
        future: _complaintFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: kPrimaryGreen));
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Could not load this complaint.\n${snapshot.error ?? ''}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kTextGrey),
                ),
              ),
            );
          }

          final complaint = snapshot.data!;
          final doneCount = _doneStepCount(complaint);
          final submittedTime = _formatDate(complaint.createdAt);

          final steps = List.generate(_stepOrder.length, (i) {
            final done = i < doneCount;
            String time;
            if (!done) {
              time = '—';
            } else if (i == 0) {
              time = submittedTime;
            } else if (complaint.createdAt != null) {
              time = submittedTime; // best info we have without a history log
            } else {
              time = 'Completed';
            }
            return _TimelineStep(_stepOrder[i], time, done);
          });

          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: ListView.builder(
              itemCount: steps.length,
              itemBuilder: (context, index) {
                final step = steps[index];
                final isLast = index == steps.length - 1;
                return _EntranceFade(
                  delay: Duration(milliseconds: 70 * index),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          children: [
                            TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0.0, end: 1.0),
                              duration: const Duration(milliseconds: 350),
                              curve: Curves.elasticOut,
                              builder: (context, value, child) => Transform.scale(
                                scale: step.done ? value : 1.0,
                                child: child,
                              ),
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: step.done
                                      ? kPrimaryGreen
                                      : Colors.grey.shade300,
                                ),
                                child: Icon(
                                  step.done ? Icons.check : Icons.circle,
                                  color: Colors.white,
                                  size: step.done ? 16 : 8,
                                ),
                              ),
                            ),
                            if (!isLast)
                              Expanded(
                                child: Container(
                                  width: 2,
                                  color: step.done
                                      ? kPrimaryGreen
                                      : Colors.grey.shade300,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 26),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(step.title,
                                    style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color:
                                            step.done ? kTextDark : Colors.grey)),
                                const SizedBox(height: 2),
                                Text(step.time,
                                    style: const TextStyle(
                                        fontSize: 12, color: kTextGrey)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _TimelineStep {
  final String title;
  final String time;
  final bool done;
  _TimelineStep(this.title, this.time, this.done);
}