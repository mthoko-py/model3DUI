// This is a basic Flutter widget test for the SAM 3D Body app.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Assuming the main file is still named 'main.dart' but the class changed.
// NOTE: You might need to adjust the package name 'model3d' if your project name is different.
import 'package:model3d/main.dart'; 

void main() {
  testWidgets('SAM 3D Body app smoke test', (WidgetTester tester) async {
    // Build our updated app (now Sam3DBodyApp) and trigger a frame.
    await tester.pumpWidget(Sam3DBodyApp());

    // Verify that the app title is present (new title)
    expect(find.text('SAM 3D Body Demo'), findsOneWidget);

    // Verify that the status message appears (checking API connection)
    expect(find.textContaining('API'), findsOneWidget);

    // Verify that the image picker buttons are present
    expect(find.text('Choose Image'), findsOneWidget);
    expect(find.text('Take Photo'), findsOneWidget);

    // Verify the welcome message/title appears when no image is selected (new welcome text)
    expect(find.text('SAM 3D Body Demo'), findsWidgets); // App title + Welcome title

    // Verify the refresh button is present in AppBar
    expect(find.byIcon(Icons.refresh), findsOneWidget);
  });

  testWidgets('UI elements and instructions are properly displayed', (WidgetTester tester) async {
    await tester.pumpWidget(Sam3DBodyApp());

    // Check for main action buttons
    expect(find.byIcon(Icons.photo_library), findsOneWidget);
    expect(find.byIcon(Icons.camera_alt), findsOneWidget);

    // Check for the human body icon in the instruction area (changed from Icons.view_in_ar)
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    
    // Check for the new instructional text
    expect(find.textContaining('Upload a photo of a person'), findsOneWidget);
  });
}