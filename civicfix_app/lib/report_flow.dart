import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'api_service.dart';

const kPrimaryGreen = Color(0xFF1B7A3E);
const kBackground = Color(0xFFEFF7EE);
const kTextDark = Color(0xFF1B1B1B);
const kTextGrey = Color(0xFF5A5A5A);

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

  @override
  void initState() {
    super.initState();
    _fetchLocation();
  }

  Future<void> _fetchLocation() async {
    setState(() {
      _locating = true;
      _locationError = null;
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _locationError = e.toString().replaceFirst('Exception: ', '');
        _locating = false;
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
    if (_imageFile == null) return;
    setState(() => _submitting = true);
    try {
      if (!mounted) return;
      final imageFile = _imageFile!;
      setState(() => _submitting = false);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AIDetectionScreen(
            imageFile: imageFile,
            latitude: _latitude ?? 28.7041,
            longitude: _longitude ?? 77.1025,
            location: _latitude != null
                ? _locationText
                : '123, MG Road, Sector 15, City',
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
        title: const Text('Report an Issue',
            style: TextStyle(
                color: kTextDark, fontWeight: FontWeight.w700, fontSize: 18)),
        iconTheme: const IconThemeData(color: kTextDark),
      ),
      backgroundColor: kBackground,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Capture or upload image',
                style: TextStyle(fontSize: 13, color: kTextGrey)),
            const SizedBox(height: 14),

            GestureDetector(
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
                            Image.memory(_imageBytes!, fit: BoxFit.cover),
                            Positioned(
                              bottom: 10,
                              right: 10,
                              child: CircleAvatar(
                                backgroundColor: Colors.white,
                                radius: 16,
                                child: Icon(Icons.check,
                                    color: kPrimaryGreen, size: 18),
                              ),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.camera_alt_outlined,
                              size: 44, color: Colors.grey.shade400),
                          const SizedBox(height: 10),
                          Text('Tap to capture photo',
                              style: TextStyle(color: Colors.grey.shade500)),
                        ],
                      ),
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
            const SizedBox(height: 24),

            const Text('Auto Location (GPS)',
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, color: kTextDark)),
            const SizedBox(height: 10),
            _buildLocationCard(),
          ],
        ),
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

  Widget _sourceButton(
      {required IconData icon,
      required String label,
      required VoidCallback onTap}) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, color: kPrimaryGreen, size: 20),
      label: Text(label, style: const TextStyle(color: kTextDark)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
        backgroundColor: Colors.white,
        side: const BorderSide(color: Color(0xFFD8D8D8)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
    with SingleTickerProviderStateMixin {
  bool _detecting = true;
  bool _error = false;
  late AnimationController _spinController;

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
        RotationTransition(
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
          if (_isDuplicate) ...[
            const SizedBox(height: 16),
            Container(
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
          ],
          const SizedBox(height: 20),
          Container(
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
          const SizedBox(height: 14),
          Container(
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
          const SizedBox(height: 26),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TimelineScreen(complaintId: _complaintId),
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
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        children: [
                          Container(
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