import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/widgets/cinematic_civic_scene.dart';
import 'package:civicfix_app/screens/civic_repair_experience_screen.dart';

void main() {
  group('CinematicCivicScene - Uniform Colors and 7 Categories', () {
    testWidgets('Category 0 (Pothole): Black uniform with silver reflective strips', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Pothole / Road Damage',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Pothole Repair Crew'), findsOneWidget);
      expect(find.text('Uniform: Black with Silver Reflective'), findsOneWidget);
      expect(find.text('IN PROGRESS'), findsOneWidget);
      expect(find.text('Cavity Compaction & Asphalt Filling'), findsOneWidget);
    });

    testWidgets('Category 1 (Road Crack): Grey uniform with silver reflective strips', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Road Crack',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Road Crack Sealing Unit'), findsOneWidget);
      expect(find.text('Uniform: Grey with Silver Reflective'), findsOneWidget);
    });

    testWidgets('Category 2 (Garbage / Waste): Green uniform with silver reflective strips', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Garbage / Waste',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Sanitation & Waste Squad'), findsOneWidget);
      expect(find.text('Uniform: Green with Silver Reflective'), findsOneWidget);
    });

    testWidgets('Category 3 (Street Light): Electric Yellow uniform', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Street Light',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Street Lighting Division'), findsOneWidget);
      expect(find.text('Uniform: Electric Yellow with Silver Reflective'), findsOneWidget);
    });

    testWidgets('Category 4 (Water Leakage): Cyan / Aqua uniform', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Water Leakage',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Water Pipeline Utility Team'), findsOneWidget);
      expect(find.text('Uniform: Cyan / Aqua with Silver Reflective'), findsOneWidget);
    });

    testWidgets('Category 5 (Drainage): Royal Purple uniform', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Waterlogging / Drainage',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Stormwater Drainage Fleet'), findsOneWidget);
      expect(find.text('Uniform: Royal Purple with Silver Reflective'), findsOneWidget);
    });

    testWidgets('Category 6 (Traffic Signal): Red & Amber uniform', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Traffic Light / Signal',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Traffic Signals Operations'), findsOneWidget);
      expect(find.text('Uniform: Red & Amber with Silver Reflective'), findsOneWidget);
    });

    testWidgets('Category 7 / Other Civic Issue: Teal uniform with silver reflective strips', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'In Progress',
            ),
          ),
        ),
      );

      expect(find.text('Specialized Civic Assessment Unit'), findsOneWidget);
      expect(find.text('Uniform: Teal with Silver Reflective'), findsOneWidget);
      expect(find.text('IN PROGRESS'), findsOneWidget);
    });
  });

  group('Category 7 (Other Civic Issue) Lifecycle States and Graceful Fallback', () {
    testWidgets('Submitted state: Worker documents reported issue using inspection tablet', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'Submitted',
            ),
          ),
        ),
      );

      expect(find.text('SUBMITTED'), findsOneWidget);
      expect(find.text('Civic Assessment & Documentation'), findsOneWidget);
      expect(
        find.text('Specialized Civic Assessment Unit examining reported issue and logging initial telemetry via inspection tablet.'),
        findsOneWidget,
      );
    });

    testWidgets('Assigned state: Worker prepares diagnostic tools & safety equipment', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'Assigned',
              assignedOfficerName: 'Priya Sharma',
              departmentName: 'Public Works Division',
            ),
          ),
        ),
      );

      expect(find.text('ASSIGNED'), findsOneWidget);
      expect(find.text('Dispatched to Public Works Division'), findsOneWidget);
      expect(
        find.text('Officer Priya Sharma acknowledged. Preparing diagnostic tools and safety equipment.'),
        findsOneWidget,
      );
    });

    testWidgets('Inspecting state: Worker checks reported issue and documents findings on site', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'Inspecting',
            ),
          ),
        ),
      );

      expect(find.text('INSPECTING'), findsOneWidget);
      expect(find.text('On-Site Technical Inspection'), findsOneWidget);
      expect(
        find.text('Worker is checking the reported issue and documenting findings directly on site.'),
        findsOneWidget,
      );
    });

    testWidgets('In Progress with generic or missing description: Displays general on-site assessment without inventing repairs', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'In Progress',
              issueDescription: null,
            ),
          ),
        ),
      );

      expect(find.text('IN PROGRESS'), findsOneWidget);
      expect(find.text('On-Site Technical Assessment'), findsOneWidget);
      expect(
        find.text('Specialized Civic Assessment Unit conducting on-site technical inspection and deploying appropriate civic maintenance protocols.'),
        findsOneWidget,
      );
      // Ensure no specific fictitious repair is invented
      expect(find.text('Cavity Compaction & Asphalt Filling'), findsNothing);
    });

    testWidgets('In Progress with specific description: Performs suitable maintenance action reflecting actual issue', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'In Progress',
              issueDescription: 'Damaged park bench and walkway railing',
            ),
          ),
        ),
      );

      expect(find.text('IN PROGRESS'), findsOneWidget);
      expect(find.text('Active Maintenance: Damaged park bench and walkway railing'), findsOneWidget);
      expect(
        find.text('Specialized Civic Assessment Unit addressing the verified civic issue with appropriate maintenance protocols.'),
        findsOneWidget,
      );
    });

    testWidgets('Resolved state: Displays completed restoration only when status is resolved', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'Resolved',
            ),
          ),
        ),
      );

      expect(find.text('RESOLVED'), findsOneWidget);
      expect(find.text('Civic Issue Resolved & Inspected'), findsOneWidget);
      expect(
        find.text('Field resolution completed and verified to municipal safety standards.'),
        findsOneWidget,
      );
    });

    testWidgets('Rejected state: Displays neutral documentation review scene and does NOT display completed repair', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Other Civic Issue',
              status: 'Rejected',
            ),
          ),
        ),
      );

      expect(find.text('CLOSED'), findsOneWidget);
      expect(find.text('Complaint Reviewed & Closed'), findsOneWidget);
      expect(
        find.text('Evaluated by Municipal Board. Technical documentation recorded without active field intervention.'),
        findsOneWidget,
      );
      expect(find.text('Civic Issue Resolved & Inspected'), findsNothing);
      expect(find.text('RESOLVED'), findsNothing);
    });
  });

  group('Pothole In Progress vs. Resolved & Rejected Verification', () {
    testWidgets('Resolved state displays completed restoration and celebratory banner', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Pothole',
              status: 'Resolved',
            ),
          ),
        ),
      );

      expect(find.text('RESOLVED'), findsOneWidget);
      expect(find.text('Road Restored & Inspected'), findsOneWidget);
      // Cavity progress indicator must NOT be shown in Resolved
      expect(find.text('Cavity Compaction & Asphalt Filling'), findsNothing);
    });

    testWidgets('Rejected state displays neutral closed inspection without false repair', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CinematicCivicScene(
              category: 'Pothole',
              status: 'Rejected',
            ),
          ),
        ),
      );

      expect(find.text('CLOSED'), findsOneWidget);
      expect(find.text('Complaint Reviewed & Closed'), findsOneWidget);
      expect(find.text('Road Restored & Inspected'), findsNothing);
      expect(find.text('Cavity Compaction & Asphalt Filling'), findsNothing);
    });

    testWidgets('Reduced motion mode functions cleanly without ticker exceptions', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: CinematicCivicScene(
                category: 'Pothole',
                status: 'In Progress',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Pothole Repair Crew'), findsOneWidget);
      expect(find.text('Uniform: Black with Silver Reflective'), findsOneWidget);
    });
  });

  group('CivicRepairExperienceScreen Full-Screen Integration Tests', () {
    testWidgets('Renders full-screen scene with complaint details and telemetry', (tester) async {
      final complaint = Complaint(
        id: 'CFX-3001',
        category: 'Pothole',
        severity: 'High',
        status: 'In Progress',
        location: 'MG Road Junction, Sector 4',
        createdAt: '2026-10-26T10:00:00Z',
        assignedOfficerName: 'Rajesh Kumar',
        assignedDepartmentName: 'Road Maintenance Dept',
        latitude: 12.9716,
        longitude: 77.5946,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CivicRepairExperienceScreen(
            complaintId: 'CFX-3001',
            initialComplaint: complaint,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Top Cinematic Scene elements
      expect(find.text('Pothole Repair Crew'), findsOneWidget);
      expect(find.text('Uniform: Black with Silver Reflective'), findsNWidgets(2)); // Scene + Header card
      expect(find.text('IN PROGRESS'), findsNWidgets(2)); // Scene pill + Header card status

      // Formal Complaint Details
      expect(find.text('Complaint ID: #CFX-3001'), findsOneWidget);
      expect(find.text('Assigned Officer: Rajesh Kumar'), findsOneWidget);
      expect(find.text('Resolution Progress'), findsOneWidget);
      expect(find.text('MG Road Junction, Sector 4'), findsOneWidget);
      expect(find.text('Inspect AI & Human Verification Telemetry'), findsOneWidget);
    });

    testWidgets('Phase 8 consistency: Resolved complaint without officer shows verified resolution', (tester) async {
      final complaint = Complaint(
        id: 'CFX-3002',
        category: 'Pothole',
        severity: 'Medium',
        status: 'Resolved',
        location: 'Brigade Road, Bengaluru',
        createdAt: '2026-10-26T08:00:00Z',
        assignedOfficerName: null, // Unassigned officer
        assignedDepartmentName: 'Municipal Works Department',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CivicRepairExperienceScreen(
            complaintId: 'CFX-3002',
            initialComplaint: complaint,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Field Resolution Verified'), findsOneWidget);
      expect(
        find.text('Handled by Municipal Works Department. All restoration targets verified.'),
        findsOneWidget,
      );
      expect(find.text('Awaiting Municipal Assignment'), findsNothing);
    });
  });
}
