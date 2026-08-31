import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/api_service.dart';
import 'package:civicfix_app/report_flow.dart';
import 'package:civicfix_app/core/theme/theme_controller.dart';
import 'package:civicfix_app/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleComplaint = Complaint(
    id: 'CFX-2024-8888',
    category: 'Pothole',
    severity: 'High',
    status: 'In Progress',
    location: '45 MG Road, Near Metro Pillar 12',
    createdAt: '2026-08-31T10:00:00Z',
    assignedDepartmentName: 'Roads & Infrastructure',
    assignedOfficerName: 'Ramesh Kumar',
  );

  setUp(() {
    CivicThemeController.setThemeMode(ThemeMode.light);
  });

  group('TimelineScreen - Header & Hero Overview Card', () {
    testWidgets('Renders AppBar with Track Complaint title and complaint ID',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-2024-8888',
            initialComplaint: sampleComplaint,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Track Complaint'), findsOneWidget);
      expect(find.text('ID: CFX-2024-8888'), findsOneWidget);
      expect(find.byIcon(Icons.copy_rounded), findsWidgets);
    });

    testWidgets('Renders Hero Overview Card with category, status, severity, and assignments',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-2024-8888',
            initialComplaint: sampleComplaint,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Pothole'), findsWidgets);
      expect(find.text('#CFX-2024-8888'), findsOneWidget);
      expect(find.text('In Progress'), findsWidgets);
      expect(find.text('High'), findsWidgets);
      expect(find.text('Assigned Department: Roads & Infrastructure'), findsOneWidget);
    });
  });

  group('TimelineScreen - 6-Step Status Timeline & Progress Banner', () {
    testWidgets('Renders 6 canonical lifecycle steps correctly for In Progress complaint',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-2024-8888',
            initialComplaint: sampleComplaint,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Progress banner
      expect(find.text('Current Status'), findsOneWidget);
      expect(find.text('Step 5 of 6 (In Progress)'), findsOneWidget);

      // Timeline Section Header
      expect(find.text('Status Timeline'), findsOneWidget);

      // 6 Steps
      expect(find.text('Submitted'), findsOneWidget);
      expect(find.text('AI Verified'), findsOneWidget);
      expect(find.text('Department Assigned'), findsOneWidget);
      expect(find.text('Officer Accepted'), findsOneWidget);
      expect(find.text('In Progress'), findsWidgets);
      expect(find.text('Resolved'), findsOneWidget);
    });

    testWidgets('Renders all 6 steps completed for a Resolved complaint',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final resolvedComplaint = Complaint(
        id: 'CFX-RESOLVED-101',
        category: 'Broken Street Light',
        severity: 'Low',
        status: 'Resolved',
        location: 'Sector 14 Park',
        assignedDepartmentName: 'Electricity Dept',
        assignedOfficerName: 'Anil Verma',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-RESOLVED-101',
            initialComplaint: resolvedComplaint,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Step 6 of 6 (Resolved)'), findsOneWidget);
      expect(find.text('Resolved'), findsWidgets);
    });
  });

  group('TimelineScreen - Location & AI Intelligence Cards', () {
    testWidgets('Renders Reported Location and road proximity verification badge',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-2024-8888',
            initialComplaint: sampleComplaint,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Reported Location'), findsOneWidget);
      expect(find.text('45 MG Road, Near Metro Pillar 12'), findsOneWidget);
      expect(find.text('Road & GPS proximity verified'), findsOneWidget);
    });

    testWidgets('Renders AI Intelligence & Verification details',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-2024-8888',
            initialComplaint: sampleComplaint,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('AI Intelligence & Verification'), findsOneWidget);
      expect(find.text('Pothole (AI Confirmed)'), findsOneWidget);
      expect(find.text('Road Network Proximity & Duplicate Check Passed'), findsOneWidget);
    });
  });

  group('TimelineScreen - Loading and Error States', () {
    testWidgets('Displays loading skeleton indicator when data is loading',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completer = Completer<Complaint>();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-LOAD',
            customLoader: (_) => completer.future,
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(sampleComplaint);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Pothole'), findsOneWidget);
    });

    testWidgets('Displays error state with Try Again button and retries successfully',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int fetchCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: TimelineScreen(
            complaintId: 'CFX-ERR',
            customLoader: (_) async {
              fetchCount++;
              if (fetchCount == 1) {
                throw Exception('Server unreachable');
              }
              return sampleComplaint;
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Could not load this complaint.'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);

      // Tap Try Again
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();

      expect(fetchCount, 2);
      expect(find.text('Pothole'), findsOneWidget);
    });
  });

  group('TimelineScreen - Dark Mode Theme Support', () {
    testWidgets('Renders cleanly with Dark Mode theme styling',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      CivicThemeController.setThemeMode(ThemeMode.dark);

      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: CivicThemeController.modeNotifier,
          builder: (context, mode, child) {
            return MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: TimelineScreen(
                complaintId: 'CFX-2024-8888',
                initialComplaint: sampleComplaint,
              ),
            );
          },
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Track Complaint'), findsOneWidget);
      expect(find.text('Pothole'), findsOneWidget);
      expect(find.text('#CFX-2024-8888'), findsOneWidget);

      CivicThemeController.setThemeMode(ThemeMode.light);
      await tester.pumpAndSettle();
    });
  });
}
