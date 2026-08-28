import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'api_service.dart';
import 'main.dart';

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

// ============================================================
// Reusable animation helpers
// ============================================================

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
    _offset = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );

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

class _Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Pressable({required this.child, this.onTap});

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

// ============================================================
// Civic categories
// ============================================================

class CivicCategory {
  final String id;
  final String title;
  final IconData icon;

  const CivicCategory(this.id, this.title, this.icon);

  static CivicCategory forId(String id) {
    return kCivicCategories.firstWhere(
      (c) => c.id == id,
      orElse: () => kCivicCategories.last,
    );
  }
}

const kCivicCategories = [
  CivicCategory('pothole', 'Pothole / Road Damage', Icons.construction_rounded),
  CivicCategory('garbage', 'Garbage / Waste', Icons.delete_rounded),
  CivicCategory('street_light', 'Street Light', Icons.lightbulb_rounded),
  CivicCategory('water_leakage', 'Water Leakage', Icons.water_drop_rounded),
  CivicCategory('waterlogging', 'Waterlogging / Drainage', Icons.flood_rounded),
  CivicCategory('traffic_signal', 'Traffic Light / Signal', Icons.traffic_rounded),
  CivicCategory('other', 'Other Civic Issue', Icons.description_rounded),
];

const _categories = kCivicCategories;

// ============================================================
// Shared complaint draft
// ============================================================

class _ComplaintDraft {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String location;
  final NearbyRoad road;
  final String issueType;
  final String details;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;

  const _ComplaintDraft({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.location,
    required this.road,
    required this.issueType,
    required this.details,
    this.severity,
    this.confidence,
    this.roadDamageScore,
  });
}

List<String> _issueTypes(String category) {
  switch (category) {
    case 'pothole':
      return const [
        'Pothole',
        'Damaged road surface',
        'Road cracks',
        'Broken road edge',
        'Other',
      ];
    case 'garbage':
      return const [
        'Garbage pile / heap',
        'Overflowing bin',
        'Illegal dumping',
        'Scattered waste',
        'Other',
      ];
    case 'street_light':
      return const [
        'Light not working',
        'Flickering light',
        'Damaged pole',
        'Exposed wiring',
        'Other',
      ];
    case 'water_leakage':
      return const [
        'Pipe leakage',
        'Road water leak',
        'Broken water pipe',
        'Sewage / dirty water leak',
        'Other',
      ];
    case 'waterlogging':
      return const [
        'Heavy waterlogging',
        'Blocked drain',
        'Drain overflow',
        'Stagnant water',
        'Other',
      ];
    case 'traffic_signal':
      return const [
        'Signal not working',
        'Stuck on red / green',
        'Damaged signal',
        'Timer problem',
        'Other',
      ];
    default:
      return const [
        'Other civic issue',
        'Public infrastructure damage',
        'Cleanliness issue',
        'Safety issue',
        'Other',
      ];
  }
}

// ============================================================
// STEP 1 — Select Category
// ============================================================

class ReportIssueScreen extends StatelessWidget {
  const ReportIssueScreen({super.key});

  void _openCategory(BuildContext context, CivicCategory category) {
    Navigator.of(context).push(
      slideFadeRoute(
        _PhotoStepScreen(category: category),
        settings: const RouteSettings(name: 'PhotoStep'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text(
          'Report Issue',
          style: TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'What do you want to report?',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: kTextDark,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Select the type of civic issue',
              style: TextStyle(fontSize: 13, color: kTextGrey),
            ),
            const SizedBox(height: 18),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _categories.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.18,
              ),
              itemBuilder: (context, index) {
                final category = _categories[index];
                return _EntranceFade(
                  delay: Duration(milliseconds: 50 * index),
                  child: _Pressable(
                    onTap: () => _openCategory(context, category),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: category.id == 'pothole'
                              ? const Color(0xFFD8D8D8)
                              : const Color(0xFFD8D8D8),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            category.icon,
                            color: kPrimaryGreen,
                            size: 31,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            category.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: kTextDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// STEP 2 — Upload Photo
// ============================================================

class _PhotoStepScreen extends StatefulWidget {
  final CivicCategory category;
  const _PhotoStepScreen({required this.category});

  @override
  State<_PhotoStepScreen> createState() => _PhotoStepScreenState();
}

class _PhotoStepScreenState extends State<_PhotoStepScreen> {
  XFile? _imageFile;
  Uint8List? _imageBytes;

  Future<void> _pickImage(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      imageQuality: 85,
    );
    if (picked == null) return;

    final bytes = await picked.readAsBytes();
    if (!mounted) return;

    setState(() {
      _imageFile = picked;
      _imageBytes = bytes;
    });
  }

  void _continue() {
    if (_imageFile == null) return;

    Navigator.of(context).push(
      slideFadeRoute(
        _AIProcessingStepScreen(
          category: widget.category,
          imageFile: _imageFile!,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = _imageBytes != null;

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: const TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Add Photo',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Upload a clear photo of the ${widget.category.title.toLowerCase()} issue',
                    style: const TextStyle(fontSize: 13, color: kTextGrey),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 240,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: hasPhoto
                            ? Colors.transparent
                            : const Color(0xFFD8D8D8),
                        width: 1.4,
                      ),
                    ),
                    child: hasPhoto
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.memory(_imageBytes!, fit: BoxFit.cover),
                                Positioned(
                                  right: 10,
                                  bottom: 10,
                                  child: CircleAvatar(
                                    backgroundColor: Colors.white,
                                    radius: 17,
                                    child: Icon(
                                      Icons.check,
                                      color: kPrimaryGreen,
                                      size: 19,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_a_photo_outlined,
                                size: 46,
                                color: Colors.grey,
                              ),
                              SizedBox(height: 10),
                              Text(
                                'Capture or upload a photo',
                                style: TextStyle(color: kTextGrey),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 16),
                  Row(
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
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _primaryButton(
                label: 'Continue',
                enabled: hasPhoto,
                onPressed: _continue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 3 — Current Location
// ============================================================

class _LocationStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;

  const _LocationStepScreen({
    required this.category,
    required this.imageFile,
    this.severity,
    this.confidence,
    this.roadDamageScore,
  });

  @override
  State<_LocationStepScreen> createState() => _LocationStepScreenState();
}

class _LocationStepScreenState extends State<_LocationStepScreen> {
  bool _loading = true;
  String? _error;
  double? _latitude;
  double? _longitude;
  String _address = 'Fetching your current location…';

  @override
  void initState() {
    super.initState();
    _loadLocation();
  }

  Future<void> _loadLocation() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await ApiService.getCurrentLocation();
      if (!mounted) return;

      setState(() {
        _latitude = result.latitude;
        _longitude = result.longitude;
        _address = result.address;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _continue() {
    if (_latitude == null || _longitude == null) return;

    Navigator.of(context).push(
      slideFadeRoute(
        _ExactLocationStepScreen(
          category: widget.category,
          imageFile: widget.imageFile,
          latitude: _latitude!,
          longitude: _longitude!,
          currentAddress: _address,
          severity: widget.severity,
          confidence: widget.confidence,
          roadDamageScore: widget.roadDamageScore,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loading && _error == null && _latitude != null;

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: const TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Your Location',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'We automatically detect your current location',
                    style: TextStyle(fontSize: 13, color: kTextGrey),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: _loading
                        ? const Row(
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
                                'Fetching your location…',
                                style: TextStyle(color: kTextGrey),
                              ),
                            ],
                          )
                        : (_error != null
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.location_off_rounded,
                                    color: Colors.red,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    _error!,
                                    style: const TextStyle(
                                      color: Colors.red,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton(
                                    onPressed: _loadLocation,
                                    child: const Text('Retry'),
                                  ),
                                ],
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.location_on_rounded,
                                    color: kPrimaryGreen,
                                    size: 25,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _address,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: kTextDark,
                                          ),
                                        ),
                                        if (_latitude != null &&
                                            _longitude != null) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            '${_latitude!.toStringAsFixed(4)}° N, ${_longitude!.toStringAsFixed(4)}° E',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: kTextGrey,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              )),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _primaryButton(
                label: 'Continue',
                enabled: ready,
                onPressed: _continue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 4 — Exact Location
// Existing real nearby-roads / Geoapify-independent road flow is reused.
// ============================================================

class _ExactLocationStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String currentAddress;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;

  const _ExactLocationStepScreen({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.currentAddress,
    this.severity,
    this.confidence,
    this.roadDamageScore,
  });

  @override
  State<_ExactLocationStepScreen> createState() =>
      _ExactLocationStepScreenState();
}

class _ExactLocationStepScreenState extends State<_ExactLocationStepScreen> {
  final MapController _mapController = MapController();

  bool _loading = true;
  String? _error;
  List<NearbyRoad> _roads = [];
  List<NearbyPlace> _places = [];
  NearbyRoad? _selectedRoad;

  @override
  void initState() {
    super.initState();
    _loadRoads();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _loadRoads() async {
    setState(() {
      _loading = true;
      _error = null;
      _roads = [];
      _places = [];
      _selectedRoad = null;
    });

    try {
      final result = await ApiService.getNearbyRoads(
        latitude: widget.latitude,
        longitude: widget.longitude,
      );

      if (!mounted) return;

      setState(() {
        _roads = result.roads;
        _places = result.places;
        _loading = false;
        if (_roads.isNotEmpty) {
          _selectedRoad = _roads.first;
        }
      });
      
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _fitMap();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _selectRoad(NearbyRoad road) {
    setState(() => _selectedRoad = road);
    try {
      _mapController.move(
        LatLng(road.latitude, road.longitude),
        _mapController.camera.zoom,
      );
    } catch (_) {}
  }

  void _fitMap() {
    if (!mounted || _roads.isEmpty) return;

    try {
      final points = <LatLng>[
        LatLng(widget.latitude, widget.longitude),
        ..._roads.map((r) => LatLng(r.latitude, r.longitude)),
        ..._places.map((p) => LatLng(p.latitude, p.longitude)),
      ];

      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(36),
          maxZoom: 18,
        ),
      );
    } catch (_) {}
  }

  void _continue() {
    final road = _selectedRoad;
    if (road == null) return;

    Navigator.of(context).push(
      slideFadeRoute(
        _IssueTypeStepScreen(
          category: widget.category,
          imageFile: widget.imageFile,
          latitude: road.latitude,
          longitude: road.longitude,
          location: road.name,
          road: road,
          severity: widget.severity,
          confidence: widget.confidence,
          roadDamageScore: widget.roadDamageScore,
        ),
      ),
    );
  }

  Widget _mapCard() {
    if (_loading || _roads.isEmpty) return const SizedBox.shrink();

    final current = LatLng(widget.latitude, widget.longitude);

    final markers = <Marker>[
      ..._places.map(
        (place) {
          final style = _placeMarkerStyle(place.category);
          return Marker(
            point: LatLng(place.latitude, place.longitude),
            width: 28,
            height: 28,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: style.color, width: 2),
              ),
              child: Icon(style.icon, color: style.color, size: 15),
            ),
          );
        },
      ),
      Marker(
        point: current,
        width: 36,
        height: 36,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.blue.withValues(alpha: .14),
            border: Border.all(color: Colors.blue, width: 2),
          ),
          child: const Icon(
            Icons.my_location_rounded,
            color: Colors.blue,
            size: 19,
          ),
        ),
      ),
      ..._roads.asMap().entries.map(
        (entry) {
          final index = entry.key;
          final road = entry.value;
          final selected = identical(_selectedRoad, road);

          return Marker(
            point: LatLng(road.latitude, road.longitude),
            width: selected ? 46 : 34,
            height: selected ? 46 : 34,
            child: GestureDetector(
              onTap: () => _selectRoad(road),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? kPrimaryGreen : Colors.white,
                  border: Border.all(
                    color: selected
                        ? kPrimaryGreen
                        : Colors.orange.shade700,
                    width: selected ? 3 : 2,
                  ),
                ),
                child: Center(
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 22,
                        )
                      : Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: Colors.orange.shade800,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ),
          );
        },
      ),
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 210,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: current,
                initialZoom: 17,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onMapReady: _fitMap,
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.civicfix.app',
                ),
                MarkerLayer(markers: markers),
              ],
            ),
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .92),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Tap a marker to select the location',
                  style: TextStyle(fontSize: 10.5, color: kTextGrey),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: const TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select Exact Location',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Select the exact road / place where the issue exists',
                    style: TextStyle(fontSize: 13, color: kTextGrey),
                  ),
                  const SizedBox(height: 14),
                  if (_loading)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Row(
                        children: [
                          SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kPrimaryGreen,
                            ),
                          ),
                          SizedBox(width: 10),
                          Text(
                            'Finding nearby roads…',
                            style: TextStyle(color: kTextGrey),
                          ),
                        ],
                      ),
                    )
                  else if (_error != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton(
                            onPressed: _loadRoads,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    _mapCard(),
                    const SizedBox(height: 14),
                    Container(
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
                            'Select the exact road / location',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: kTextDark,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ..._roads.map(
                            (road) {
                              final selected = identical(
                                _selectedRoad,
                                road,
                              );
                              return Padding(
                                padding:
                                    const EdgeInsets.only(bottom: 8),
                                child: _Pressable(
                                  onTap: () => _selectRoad(road),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? kPrimaryGreen.withValues(alpha: .08)
                                          : kBackground,
                                      borderRadius:
                                          BorderRadius.circular(10),
                                      border: Border.all(
                                        color: selected
                                            ? kPrimaryGreen
                                            : Colors.transparent,
                                        width: 1.4,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          selected
                                              ? Icons.check_circle_rounded
                                              : Icons.radio_button_unchecked,
                                          color: selected
                                              ? kPrimaryGreen
                                              : Colors.grey,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                road.name,
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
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
                                              if (road.placeContext != null)
                                                Text(
                                                  'near ${road.placeContext}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: kPrimaryGreen
                                                        .withValues(alpha: .85),
                                                    fontWeight:
                                                        FontWeight.w600,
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
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _primaryButton(
                label: 'Continue',
                enabled: _selectedRoad != null,
                onPressed: _continue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 5 — Issue Type
// ============================================================

class _IssueTypeStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String location;
  final NearbyRoad road;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;

  const _IssueTypeStepScreen({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.location,
    required this.road,
    this.severity,
    this.confidence,
    this.roadDamageScore,
  });

  @override
  State<_IssueTypeStepScreen> createState() => _IssueTypeStepScreenState();
}

class _IssueTypeStepScreenState extends State<_IssueTypeStepScreen> {
  late String _selected;

  @override
  void initState() {
    super.initState();
    _selected = _issueTypes(widget.category.id).first;
  }

  void _continue() {
    Navigator.of(context).push(
      slideFadeRoute(
        _DetailsStepScreen(
          category: widget.category,
          imageFile: widget.imageFile,
          latitude: widget.latitude,
          longitude: widget.longitude,
          location: widget.location,
          road: widget.road,
          issueType: _selected,
          severity: widget.severity,
          confidence: widget.confidence,
          roadDamageScore: widget.roadDamageScore,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final types = _issueTypes(widget.category.id);

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: const TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              children: [
                const Text(
                  'What is the issue?',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: kTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Select the most accurate issue type',
                  style: TextStyle(fontSize: 13, color: kTextGrey),
                ),
                const SizedBox(height: 16),
                ...types.map(
                  (type) {
                    final selected = type == _selected;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: _Pressable(
                        onTap: () => setState(() => _selected = type),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? kPrimaryGreen.withValues(alpha: .08)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? kPrimaryGreen
                                  : const Color(0xFFE0E0E0),
                              width: selected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                selected
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                color: selected
                                    ? kPrimaryGreen
                                    : Colors.grey,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  type,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: kTextDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _primaryButton(
                label: 'Continue',
                enabled: true,
                onPressed: _continue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 6 — AI Verification & Category Validation
//
// 1. Pothole / Road Damage:
//    Runs real YOLO detection model on backend. Preserves genuine severity,
//    confidence, and road damage score. Rejects non-pothole photos.
//
// 2. Category Mismatch Detection (All 7 categories):
//    Cross-validates uploaded image across category detectors. If a mismatch
//    is detected (e.g. a pothole photo selected under Garbage / Street Light /
//    Water Leakage / Waterlogging / Traffic Light), a Category Mismatch warning
//    is shown and complaint submission is blocked.
//
// 3. Other Civic Issue:
//    Flexible civic issue category that is not force-matched.
//
// 4. Extensible Detector Architecture:
//    Pluggable CategoryDetector interface and registry ready for future
//    trained models without fabricating fake AI results.
// ============================================================

class CategoryValidationResult {
  final bool isValid;
  final String? detectedCategoryTitle;
  final String? message;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;

  const CategoryValidationResult({
    required this.isValid,
    this.detectedCategoryTitle,
    this.message,
    this.severity,
    this.confidence,
    this.roadDamageScore,
  });

  factory CategoryValidationResult.valid({
    String? severity,
    double? confidence,
    int? roadDamageScore,
  }) {
    return CategoryValidationResult(
      isValid: true,
      severity: severity,
      confidence: confidence,
      roadDamageScore: roadDamageScore,
    );
  }

  factory CategoryValidationResult.mismatch({
    required String detectedCategoryTitle,
    required String message,
  }) {
    return CategoryValidationResult(
      isValid: false,
      detectedCategoryTitle: detectedCategoryTitle,
      message: message,
    );
  }
}

class DetectionOutput {
  final String categoryId;
  final String categoryTitle;
  final bool detected;
  final double? confidence;
  final String? severity;
  final int? roadDamageScore;

  const DetectionOutput({
    required this.categoryId,
    required this.categoryTitle,
    required this.detected,
    this.confidence,
    this.severity,
    this.roadDamageScore,
  });
}

/// Abstract detector interface for category-specific AI classifiers.
abstract class CategoryDetector {
  String get categoryId;
  String get categoryTitle;
  bool get hasTrainedModel;
  Future<DetectionOutput?> detect(XFile imageFile);
}

/// Genuine YOLO pothole detection model integration.
class PotholeCategoryDetector implements CategoryDetector {
  @override
  String get categoryId => 'pothole';

  @override
  String get categoryTitle => 'Pothole / Road Damage';

  @override
  bool get hasTrainedModel => true;

  @override
  Future<DetectionOutput?> detect(XFile imageFile) async {
    final result = await ApiService.detectPothole(imageFile);
    final detected = result['detected'] as bool? ?? false;
    final category = result['category'] as String? ?? '';
    final confidence = (result['confidence'] as num?)?.toDouble() ?? 0.0;
    final severity = result['severity'] as String?;
    final roadDamageScore = (result['road_damage_score'] as num?)?.toInt() ?? 0;

    final isPositivePothole = detected &&
        category != 'No issue detected' &&
        confidence >= 0.40 &&
        roadDamageScore > 0;

    if (!isPositivePothole) {
      return DetectionOutput(
        categoryId: categoryId,
        categoryTitle: categoryTitle,
        detected: false,
        confidence: null,
        severity: null,
        roadDamageScore: null,
      );
    }

    return DetectionOutput(
      categoryId: categoryId,
      categoryTitle: categoryTitle,
      detected: true,
      confidence: confidence,
      severity: severity ?? 'Low',
      roadDamageScore: roadDamageScore,
    );
  }
}

class CategoryValidator {
  static final Map<String, CategoryDetector> _detectors = {
    'pothole': PotholeCategoryDetector(),
  };

  /// Optional delegate for Gemini category validation (allows unit/integration tests to mock/override API responses).
  static Future<Map<String, dynamic>> Function({
    required XFile imageFile,
    required String selectedCategory,
  })? categoryValidatorOverride;

  /// Registers a category-specific detector (e.g. for testing or future models).
  static void registerDetector(CategoryDetector detector) {
    _detectors[detector.categoryId] = detector;
  }

  /// Resets detectors to the default configuration.
  static void resetDetectors() {
    _detectors.clear();
    _detectors['pothole'] = PotholeCategoryDetector();
    categoryValidatorOverride = null;
  }

  /// Validates the uploaded photo against the selected civic category using real Gemini category validation
  /// and YOLO pothole detection for pothole metrics.
  static Future<CategoryValidationResult> validate({
    required CivicCategory selectedCategory,
    required XFile imageFile,
  }) async {
    // 1. Other Civic Issue: Flexible category.
    if (selectedCategory.id == 'other') {
      try {
        final geminiResult = categoryValidatorOverride != null
            ? await categoryValidatorOverride!(
                imageFile: imageFile,
                selectedCategory: selectedCategory.title,
              )
            : await ApiService.validateCategory(
                imageFile: imageFile,
                selectedCategory: selectedCategory.title,
              );

        final bool matched = geminiResult['matched'] as bool? ?? false;
        final String detectedCat =
            geminiResult['detected_category'] as String? ?? 'Other Civic Issue';
        final String? reason = geminiResult['reason'] as String?;

        if (!matched && detectedCat == 'Unclear / Unsupported') {
          return CategoryValidationResult.mismatch(
            detectedCategoryTitle: detectedCat,
            message: reason ??
                'This image could not be verified as a valid civic issue.',
          );
        }
      } on CategoryValidationException {
        rethrow;
      } catch (e) {
        throw CategoryValidationException(
          'AI category validation failed. Please try again.',
        );
      }
      return CategoryValidationResult.valid();
    }

    // 2. Pothole / Road Damage:
    // Requires Gemini validation to verify that it is NOT garbage / street light / etc.
    // AND YOLO for genuine severity, confidence, and Road Damage score.
    if (selectedCategory.id == 'pothole') {
      Map<String, dynamic> geminiResult;
      try {
        geminiResult = categoryValidatorOverride != null
            ? await categoryValidatorOverride!(
                imageFile: imageFile,
                selectedCategory: selectedCategory.title,
              )
            : await ApiService.validateCategory(
                imageFile: imageFile,
                selectedCategory: selectedCategory.title,
              );
      } on CategoryValidationException {
        rethrow;
      } catch (e) {
        throw CategoryValidationException(
          'AI category validation failed. Please try again.',
        );
      }

      final bool geminiMatched = geminiResult['matched'] as bool? ?? false;
      final String geminiDetected =
          geminiResult['detected_category'] as String? ?? 'Unclear / Unsupported';
      final String? geminiReason = geminiResult['reason'] as String?;

      if (!geminiMatched || geminiDetected != 'Pothole / Road Damage') {
        return CategoryValidationResult.mismatch(
          detectedCategoryTitle: geminiDetected,
          message: geminiReason ??
              'This image appears to show $geminiDetected, not ${selectedCategory.title}.',
        );
      }

      // Gemini confirms Pothole / Road Damage. Now run YOLO detector for genuine pothole metrics.
      final potholeDetector =
          _detectors['pothole'] ?? PotholeCategoryDetector();
      final output = await potholeDetector.detect(imageFile);

      if (output != null && output.detected) {
        return CategoryValidationResult.valid(
          severity: output.severity,
          confidence: output.confidence,
          roadDamageScore: output.roadDamageScore,
        );
      } else {
        return CategoryValidationResult.mismatch(
          detectedCategoryTitle: 'Non-Pothole / Unsupported Issue',
          message:
              'This image does not appear to show clear road damage or potholes.',
        );
      }
    }

    // 3. For other categories (Garbage / Waste, Street Light, Water Leakage, Waterlogging / Drainage, Traffic Light / Signal):
    Map<String, dynamic> geminiResult;
    try {
      geminiResult = categoryValidatorOverride != null
          ? await categoryValidatorOverride!(
              imageFile: imageFile,
              selectedCategory: selectedCategory.title,
            )
          : await ApiService.validateCategory(
              imageFile: imageFile,
              selectedCategory: selectedCategory.title,
            );
    } on CategoryValidationException {
      rethrow;
    } catch (e) {
      throw CategoryValidationException(
        'AI category validation failed. Please try again.',
      );
    }

    final bool geminiMatched = geminiResult['matched'] as bool? ?? false;
    final String geminiDetected =
        geminiResult['detected_category'] as String? ?? 'Unclear / Unsupported';
    final String? geminiReason = geminiResult['reason'] as String?;

    if (!geminiMatched) {
      return CategoryValidationResult.mismatch(
        detectedCategoryTitle: geminiDetected,
        message: geminiReason ??
            'This image appears to show $geminiDetected, not ${selectedCategory.title}.',
      );
    }

    return CategoryValidationResult.valid();
  }
}

class _AIProcessingStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;

  const _AIProcessingStepScreen({
    required this.category,
    required this.imageFile,
  });

  @override
  State<_AIProcessingStepScreen> createState() =>
      _AIProcessingStepScreenState();
}

class _AIProcessingStepScreenState extends State<_AIProcessingStepScreen>
    with TickerProviderStateMixin {
  late AnimationController _spinController;
  late AnimationController _pulseController;

  bool _error = false;
  String _errorText = '';

  @override
  void initState() {
    super.initState();

    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _run();
  }

  Future<void> _run() async {
    try {
      final validation = await CategoryValidator.validate(
        selectedCategory: widget.category,
        imageFile: widget.imageFile,
      );

      if (!mounted) return;

      // Handle category mismatch: Block complaint submission and navigate to Mismatch screen
      if (!validation.isValid) {
        Navigator.of(context).pushReplacement(
          slideFadeRoute(
            _CategoryMismatchScreen(
              category: widget.category,
              detectedCategoryTitle:
                  validation.detectedCategoryTitle ?? 'Wrong Issue Category',
              message: validation.message ??
                  'This image does not appear to match ${widget.category.title}.',
            ),
          ),
        );
        return;
      }

      // Valid: Proceed to Step 3 (Location)
      Navigator.of(context).pushReplacement(
        slideFadeRoute(
          _LocationStepScreen(
            category: widget.category,
            imageFile: widget.imageFile,
            severity: validation.severity,
            confidence: validation.confidence,
            roadDamageScore: validation.roadDamageScore,
          ),
        ),
      );
    } on CategoryValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _errorText = e.message;
      });
    } on DetectException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _errorText = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _errorText = 'AI verification failed. Please try again.';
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
    final isPothole = widget.category.id == 'pothole';

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          isPothole ? 'AI Detection in Progress' : 'Category Validation',
          style: const TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: _error
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Colors.red,
                    size: 60,
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Could not verify the issue',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _errorText,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: kTextGrey,
                    ),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () {
                      setState(() {
                        _error = false;
                        _errorText = '';
                      });
                      _run();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimaryGreen,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Try Again'),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _pulseController,
                    builder: (context, child) {
                      final scale =
                          1 + (_pulseController.value * .08);
                      return Transform.scale(
                        scale: scale,
                        child: child,
                      );
                    },
                    child: RotationTransition(
                      turns: _spinController,
                      child: Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: kPrimaryGreen,
                            width: 4,
                          ),
                        ),
                        child: const Icon(
                          Icons.autorenew_rounded,
                          color: kPrimaryGreen,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    isPothole ? 'Analyzing image...' : 'Checking your image...',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isPothole
                        ? 'Our AI is analyzing the image to identify\nthe defect and calculate severity.'
                        : 'Verifying that the photo matches the selected civic issue.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: kTextGrey,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isPothole
                        ? 'AI analysis may take up to 2 minutes.'
                        : 'Validation takes only a moment.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: kTextGrey.withValues(alpha: .85),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

// ============================================================
// CATEGORY MISMATCH SCREEN
// Shown when the uploaded image does not match the chosen category.
// Blocks complaint submission completely.
// Provides:
// - Change Category -> Navigates to Step 1 (Select Category)
// - Upload Another Photo -> Navigates to Step 2 (Upload Photo)
// ============================================================

class _CategoryMismatchScreen extends StatelessWidget {
  final CivicCategory category;
  final String detectedCategoryTitle;
  final String message;

  const _CategoryMismatchScreen({
    required this.category,
    required this.detectedCategoryTitle,
    required this.message,
  });

  void _changeCategory(BuildContext context) {
    // Step 1 navigation: Unwind back to category selection
    Navigator.of(context).popUntil(
      (route) => route.settings.name == 'ReportIssue' || route.isFirst,
    );
  }

  void _uploadAnotherPhoto(BuildContext context) {
    // Step 2 navigation: Unwind back to photo selection for this category
    bool foundPhotoStep = false;
    Navigator.of(context).popUntil((route) {
      if (route.settings.name == 'PhotoStep') {
        foundPhotoStep = true;
        return true;
      }
      return route.isFirst;
    });

    if (!foundPhotoStep) {
      Navigator.of(context).pushReplacement(
        slideFadeRoute(
          _PhotoStepScreen(category: category),
          settings: const RouteSettings(name: 'PhotoStep'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Text(
          'Category Validation',
          style: TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.amber.shade50,
                  border: Border.all(color: Colors.amber.shade600, width: 2.5),
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.amber.shade800,
                  size: 48,
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Wrong Issue Category',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: kTextDark,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE5E5E5)),
                ),
                child: Column(
                  children: [
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: kTextDark,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Divider(color: Colors.grey.shade200, height: 1),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(
                          Icons.close_rounded,
                          color: Colors.red.shade600,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Selected: ${category.title}',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey.shade800,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle_outline_rounded,
                          color: kPrimaryGreen,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Detected: $detectedCategoryTitle',
                            style: const TextStyle(
                              fontSize: 13,
                              color: kPrimaryGreen,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Please change your selected category or upload a photo matching ${category.title.toLowerCase()}.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: kTextGrey,
                ),
              ),
              const Spacer(),
              _primaryButton(
                label: 'Change Category',
                enabled: true,
                onPressed: () => _changeCategory(context),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed: () => _uploadAnotherPhoto(context),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: kPrimaryGreen, width: 1.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Upload Another Photo',
                    style: TextStyle(
                      color: kPrimaryGreen,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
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
}

// ============================================================
// STEP 7 — Additional Details
// ============================================================

class _DetailsStepScreen extends StatefulWidget {
  final CivicCategory category;
  final XFile imageFile;
  final double latitude;
  final double longitude;
  final String location;
  final NearbyRoad road;
  final String issueType;
  final String? severity;
  final double? confidence;
  final int? roadDamageScore;

  const _DetailsStepScreen({
    required this.category,
    required this.imageFile,
    required this.latitude,
    required this.longitude,
    required this.location,
    required this.road,
    required this.issueType,
    this.severity,
    this.confidence,
    this.roadDamageScore,
  });

  @override
  State<_DetailsStepScreen> createState() => _DetailsStepScreenState();
}

class _DetailsStepScreenState extends State<_DetailsStepScreen> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _continue() {
    Navigator.of(context).push(
      slideFadeRoute(
        _ReviewStepScreen(
          draft: _ComplaintDraft(
            category: widget.category,
            imageFile: widget.imageFile,
            latitude: widget.latitude,
            longitude: widget.longitude,
            location: widget.location,
            road: widget.road,
            issueType: widget.issueType,
            details: _controller.text.trim(),
            severity: widget.severity,
            confidence: widget.confidence,
            roadDamageScore: widget.roadDamageScore,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: Text(
          widget.category.title,
          style: const TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              children: [
                const Text(
                  'Any Additional Details?',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: kTextDark,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Optional but helpful',
                  style: TextStyle(fontSize: 13, color: kTextGrey),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  maxLines: 7,
                  maxLength: 200,
                  decoration: InputDecoration(
                    hintText:
                        'Describe the issue, duration, or anything the authority should know…',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(
                        color: Color(0xFFE0E0E0),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _primaryButton(
                label: 'Continue',
                enabled: true,
                onPressed: _continue,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 8 — Review
// ============================================================

class _ReviewStepScreen extends StatefulWidget {
  final _ComplaintDraft draft;
  const _ReviewStepScreen({required this.draft});

  @override
  State<_ReviewStepScreen> createState() => _ReviewStepScreenState();
}

class _ReviewStepScreenState extends State<_ReviewStepScreen> {
  bool _submitting = false;
  String? _error;

  Future<void> _submit() async {
    if (_submitting) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final result = await ApiService.checkAndCreateComplaint(
        imageFile: widget.draft.imageFile,
        category: widget.draft.category.title,
        severity: widget.draft.severity,
        roadDamageScore: widget.draft.roadDamageScore,
        latitude: widget.draft.latitude,
        longitude: widget.draft.longitude,
        location: widget.draft.location,
      );

      final complaint = result['complaint'] as Map<String, dynamic>?;
      final id = complaint?['id'] as String? ?? '';

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        slideFadeRoute(
          _ComplaintSuccessStepScreen(
            draft: widget.draft,
            complaintId: id,
            duplicate: result['duplicate'] as bool? ?? false,
          ),
        ),
      );
    } on ComplaintSubmissionException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
    } on TimeoutException catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Submission is taking longer than expected. Please try again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Could not submit the complaint. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final imageBytesFuture = widget.draft.imageFile.readAsBytes();

    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        title: const Text(
          'Review Complaint',
          style: TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      body: Column(
        children: [
          Expanded(
            child: FutureBuilder<Uint8List>(
              future: imageBytesFuture,
              builder: (context, snapshot) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  children: [
                    const Text(
                      'Review Your Complaint',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: kTextDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Please review all details before submitting',
                      style: TextStyle(fontSize: 13, color: kTextGrey),
                    ),
                    const SizedBox(height: 16),
                    if (snapshot.hasData)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(
                          snapshot.data!,
                          height: 190,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                    const SizedBox(height: 14),
                    _reviewCard([
                      _reviewRow(
                        'Category',
                        widget.draft.category.title,
                      ),
                      _reviewRow(
                        'Issue Type',
                        widget.draft.issueType,
                      ),
                      _reviewRow(
                        'Location',
                        widget.draft.location,
                      ),
                      if (widget.draft.category.id == 'pothole' &&
                          widget.draft.severity != null)
                        _reviewRow(
                          'Severity',
                          widget.draft.severity!,
                        ),
                      if (widget.draft.category.id == 'pothole' &&
                          widget.draft.confidence != null)
                        _reviewRow(
                          'AI Confidence',
                          '${(widget.draft.confidence! * 100).toStringAsFixed(1)}%',
                        ),
                      if (widget.draft.details.isNotEmpty)
                        _reviewRow(
                          'Details',
                          widget.draft.details,
                        ),
                      if (widget.draft.category.id == 'pothole' &&
                          widget.draft.roadDamageScore != null)
                        _reviewRow(
                          'Road Damage Score',
                          '${widget.draft.roadDamageScore} / 100',
                        ),
                    ]),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: _primaryButton(
                label: _submitting ? 'Submitting…' : 'Submit Complaint',
                enabled: !_submitting,
                onPressed: _submit,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// STEP 9 — Success / Track
// ============================================================

class _ComplaintSuccessStepScreen extends StatelessWidget {
  final _ComplaintDraft draft;
  final String complaintId;
  final bool duplicate;

  const _ComplaintSuccessStepScreen({
    required this.draft,
    required this.complaintId,
    required this.duplicate,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBackground,
      appBar: AppBar(
        backgroundColor: kBackground,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Text(
          'Complaint Submitted',
          style: TextStyle(
            color: kTextDark,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(24, 30, 24, 20),
        child: Column(
          children: [
            Container(
              width: 82,
              height: 82,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: kPrimaryGreen,
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 48,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              duplicate ? 'Issue Already Reported' : 'Complaint Submitted!',
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: kTextDark,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              duplicate
                  ? 'Your report was linked to the existing complaint nearby.'
                  : 'Your complaint has been successfully reported to the civic system.',
              style: const TextStyle(
                fontSize: 13,
                color: kTextGrey,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Column(
                children: [
                  const Text(
                    'Complaint ID',
                    style: TextStyle(
                      fontSize: 12,
                      color: kTextGrey,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    complaintId.isEmpty ? 'Created' : complaintId,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kTextDark,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    draft.category.title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: kPrimaryGreen,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    draft.location,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: kTextGrey,
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: complaintId.isEmpty
                    ? null
                    : () {
                        Navigator.of(context).push(
                          slideFadeRoute(
                            TimelineScreen(complaintId: complaintId),
                          ),
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimaryGreen,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Track Complaint',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => Navigator.of(context).popUntil(
                (route) => route.isFirst,
              ),
              child: const Text(
                'Back to Home',
                style: TextStyle(color: kPrimaryGreen),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// Shared UI helpers
// ============================================================

Widget _primaryButton({
  required String label,
  required bool enabled,
  required VoidCallback onPressed,
}) {
  return SizedBox(
    width: double.infinity,
    height: 52,
    child: ElevatedButton(
      onPressed: enabled ? onPressed : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: kPrimaryGreen,
        foregroundColor: Colors.white,
        disabledBackgroundColor: Colors.grey.shade300,
        disabledForegroundColor: Colors.grey.shade600,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

Widget _sourceButton({
  required IconData icon,
  required String label,
  required VoidCallback onTap,
}) {
  return _Pressable(
    onTap: onTap,
    child: OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, color: kPrimaryGreen, size: 20),
      label: Text(
        label,
        style: const TextStyle(color: kTextDark),
      ),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
        backgroundColor: Colors.white,
        side: const BorderSide(color: Color(0xFFD8D8D8)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    ),
  );
}

Widget _reviewCard(List<Widget> children) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

Widget _reviewRow(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 95,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: kTextGrey,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: kTextDark,
            ),
          ),
        ),
      ],
    ),
  );
}


// NEW (landmark-naming feature): maps a place category (sent by the
// backend, sourced from real OSM tags — never invented client-side) to
// an icon/color for the map marker. A category not in this list falls
// back to a plain generic marker rather than guessing.
// FIX: this class was previously (incorrectly) declared right before
// _buildLiveMapCard() while still INSIDE _ReportIssueScreenState's body
// — Dart doesn't allow a class declared inside another class ("Classes
// can't be declared inside other classes"), which caused the reported
// compile errors. Moved here, after _ReportIssueScreenState's closing
// brace, so it's a proper top-level declaration. No logic changed.
class _PlaceMarkerStyle {
  final IconData icon;
  final Color color;
  const _PlaceMarkerStyle(this.icon, this.color);
}

_PlaceMarkerStyle _placeMarkerStyle(String category) {
  switch (category) {
    case 'university':
      return const _PlaceMarkerStyle(Icons.school_rounded, Colors.deepPurple);
    case 'hospital':
      return const _PlaceMarkerStyle(Icons.local_hospital_rounded, Colors.red);
    case 'school':
      return const _PlaceMarkerStyle(Icons.school_outlined, Colors.indigo);
    case 'transport':
      return const _PlaceMarkerStyle(Icons.directions_bus_rounded, Colors.blue);
    case 'market':
      return const _PlaceMarkerStyle(Icons.storefront_rounded, Colors.orange);
    case 'mall':
      return const _PlaceMarkerStyle(Icons.shopping_bag_rounded, Colors.pink);
    case 'fuel':
      return _PlaceMarkerStyle(Icons.local_gas_station_rounded, Colors.green.shade800);
    case 'restaurant':
      return _PlaceMarkerStyle(Icons.restaurant_rounded, Colors.red.shade700);
    default:
      return const _PlaceMarkerStyle(Icons.place_rounded, Colors.grey);
  }
}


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