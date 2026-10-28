import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:civicfix_app/widgets/cinematic_civic_scene.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final outDir = Directory('diagnostic_images/cinematic_qa');
  if (!outDir.existsSync()) {
    outDir.createSync(recursive: true);
  }

  Future<void> captureWidget({
    required WidgetTester tester,
    required Widget widget,
    required String filename,
  }) async {
    final key = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        home: Scaffold(
          backgroundColor: const Color(0xFF0F172A),
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 390,
                height: 520,
                child: widget,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));

    await tester.runAsync(() async {
      final RenderRepaintBoundary boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      final Uint8List pngBytes = byteData!.buffer.asUint8List();

      final file = File('${outDir.path}/$filename');
      file.writeAsBytesSync(pngBytes);
      debugPrint('Captured screenshot: ${file.path} (${pngBytes.length} bytes)');
    });

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  group('Capture Visual QA Screenshots', () {
    testWidgets('1. Pothole In Progress', (tester) async {
      await captureWidget(
        tester: tester,
        widget: const CinematicCivicScene(
          category: 'Pothole',
          status: 'In Progress',
          assignedOfficerName: 'Rajesh Kumar',
          departmentName: 'Road Maintenance Dept',
        ),
        filename: 'pothole_in_progress.png',
      );
    });

    testWidgets('2. Pothole Resolved', (tester) async {
      await captureWidget(
        tester: tester,
        widget: const CinematicCivicScene(
          category: 'Pothole',
          status: 'Resolved',
          departmentName: 'Road Maintenance Dept',
        ),
        filename: 'pothole_resolved.png',
      );
    });

    testWidgets('3. Garbage In Progress', (tester) async {
      await captureWidget(
        tester: tester,
        widget: const CinematicCivicScene(
          category: 'Garbage / Waste',
          status: 'In Progress',
          departmentName: 'Sanitation & Waste Squad',
        ),
        filename: 'garbage_in_progress.png',
      );
    });

    testWidgets('4. Street Light In Progress', (tester) async {
      await captureWidget(
        tester: tester,
        widget: const CinematicCivicScene(
          category: 'Street Light',
          status: 'In Progress',
          departmentName: 'Street Lighting Division',
        ),
        filename: 'street_light_in_progress.png',
      );
    });
  });
}
