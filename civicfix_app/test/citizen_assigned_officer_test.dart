import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/widgets/civic_category_mascot.dart';

void main() {
  group('TimelineScreen Assigned Officer & Mascot Card Tests', () {
    testWidgets('Displays Assigned Officer card and Mascot when complaint has assigned officer', (tester) async {
      final assignedComplaint = Complaint(
        id: 'CFX-TEST-ASSIGNED-01',
        category: 'Pothole / Road Damage',
        severity: 'High',
        status: 'In Progress',
        location: 'MG Road, Connaught Place',
        createdAt: '2026-10-26T10:00:00Z',
        assignedOfficerName: 'Officer Vikram Sharma',
        assignedDepartmentName: 'Roads & Infrastructure',
        roadDamageScore: 88,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TimelineScreen(
            complaintId: assignedComplaint.id,
            customLoader: (id) async => assignedComplaint,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify Assigned Officer card elements
      expect(find.text('Assigned Officer & Field Dispatch'), findsOneWidget);
      expect(find.text('Officer Vikram Sharma'), findsOneWidget);
      expect(find.text('Roads & Infrastructure'), findsOneWidget);
      expect(find.text('Field Agent'), findsOneWidget);
      expect(find.text('Assigned'), findsWidgets);

      // Verify CivicCategoryMascot is present
      expect(find.byType(CivicCategoryMascot), findsOneWidget);
      expect(find.text('Active Road Repair'), findsOneWidget);
    });

    testWidgets('Displays Awaiting Officer banner when complaint is unassigned', (tester) async {
      final unassignedComplaint = Complaint(
        id: 'CFX-TEST-UNASSIGNED-01',
        category: 'Pothole / Road Damage',
        severity: 'Medium',
        status: 'Submitted',
        location: 'Sector 15, Outer Ring',
        createdAt: '2026-10-26T11:00:00Z',
        assignedOfficerName: null,
        assignedDepartmentName: 'Sanitation & Waste',
        roadDamageScore: 45,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TimelineScreen(
            complaintId: unassignedComplaint.id,
            customLoader: (id) async => unassignedComplaint,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Verify unassigned notice
      expect(find.text('Assigned Officer & Field Dispatch'), findsOneWidget);
      expect(find.text('Your complaint is awaiting officer assignment.'), findsOneWidget);
      expect(find.text('Awaiting Officer'), findsOneWidget);

      // Verify CivicCategoryMascot is present with Submitted status
      expect(find.byType(CivicCategoryMascot), findsOneWidget);
      expect(find.text('Awaiting Municipal Assignment'), findsOneWidget);
    });
  });
}
