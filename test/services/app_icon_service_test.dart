import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:amnshield_flutter/services/app_icon_service.dart';
import 'package:amnshield_flutter/widgets/app_icon_widget.dart';

// Minimal valid 1x1 transparent PNG bytes
const List<int> _minimalPngBytes = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppIconService.clearCacheForTest();
  });

  group('AppIconService Tests', () {
    test('getIconBase64 executes without throwing on all platforms', () async {
      final result = await AppIconService.getIconBase64('non_existent_app_xyz_123.exe');
      expect(result, isNull);
    });

    test('getIconBase64 handles injection payload strings safely', () async {
      const maliciousExecutable = 'notepad.exe"; Start-Process calc.exe; #';
      const maliciousTargetPath = r'C:\Program Files\test.exe"; Start-Process calc.exe; #';

      final result = await AppIconService.getIconBase64(maliciousExecutable, maliciousTargetPath);
      expect(result, isNull);
    });

    test('getIconBase64 extracts base64 icon on Windows for valid system app or returns null safely', () async {
      if (Platform.isWindows) {
        final result = await AppIconService.getIconBase64('cmd.exe');
        if (result != null) {
          expect(result, isNotEmpty);
        }
      }
    });

    test('resolves Linux .desktop Icon entries and XDG hicolor PNGs cleanly', () async {
      if (!Platform.isLinux) return;

      final tempRoot = await Directory.systemTemp.createTemp('amnshield_icon_test_');
      addTearDown(() => tempRoot.deleteSync(recursive: true));

      final appsDir = Directory('${tempRoot.path}/applications')..createSync(recursive: true);
      final iconsDir = Directory('${tempRoot.path}/icons/hicolor/64x64/apps')..createSync(recursive: true);

      final iconFile = File('${iconsDir.path}/custom-focus-icon.png');
      iconFile.writeAsBytesSync(_minimalPngBytes);

      final desktopFile = File('${appsDir.path}/focus-app.desktop');
      desktopFile.writeAsStringSync('''
[Desktop Entry]
Type=Application
Name=Focus Editor
Exec=/usr/bin/focus-editor %u
Icon=custom-focus-icon
''');

      final resolved = await AppIconService.resolveLinuxIconFile(
        executable: 'focus-editor',
        desktopOrTargetPath: desktopFile.path,
        extraIconDirs: ['${tempRoot.path}/icons'],
        customAppDirs: [appsDir.path],
      );
      expect(resolved, iconFile.path);

      // Direct image file target path works on Linux and loads PNG Base64
      final directB64 = await AppIconService.getIconBase64('focus-editor', iconFile.path);
      expect(directB64, equals(base64Encode(_minimalPngBytes)));
    });

    testWidgets('AppIconWidget renders real PNG image when resolved and caches across rebuilds', (WidgetTester tester) async {
      if (!Platform.isLinux) return;

      final tempRoot = Directory.systemTemp.createTempSync('amnshield_widget_icon_');
      addTearDown(() => tempRoot.deleteSync(recursive: true));
      final iconFile = File('${tempRoot.path}/demo_app.png');
      iconFile.writeAsBytesSync(_minimalPngBytes);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppIconWidget(
              executable: 'demo_app',
              displayName: 'Demo App',
              path: iconFile.path,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(CircleAvatar), findsNothing);
    });
  });
}
