import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:amnshield_flutter/services/app_discovery_service.dart';
import 'package:amnshield_flutter/services/app_usage_service.dart';
import 'package:amnshield_flutter/services/system_apps_filter.dart';
import 'package:amnshield_flutter/screens/control_panel_screen.dart';
import 'package:amnshield_flutter/screens/tabs/usage_tab.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppUsageService.resetInMemoryStateForTesting();
  });

  group('SystemAppsFilter unit tests', () {
    test('normalizeName and formatForPlatform handle Linux and Windows consistently', () {
      expect(SystemAppsFilter.normalizeName(r'C:\Windows\System32\svchost.exe'), 'svchost');
      expect(SystemAppsFilter.normalizeName('/usr/bin/plasmashell'), 'plasmashell');
      expect(SystemAppsFilter.normalizeName('  FireFox.EXE '), 'firefox');

      expect(SystemAppsFilter.formatForPlatform('firefox', isWindows: false), 'firefox');
      expect(SystemAppsFilter.formatForPlatform('/usr/bin/discord', isWindows: false), 'discord');
      expect(SystemAppsFilter.formatForPlatform('firefox', isWindows: true), 'firefox.exe');
      expect(SystemAppsFilter.formatForPlatform('discord.exe', isWindows: true), 'discord.exe');
    });

    test('filters Windows, Linux, macOS utilities and self-processes while allowing user apps', () {
      // Protected Windows OS processes & paths
      expect(SystemAppsFilter.isSystemOrUtility('svchost.exe'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('dwm.exe'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('conhost.exe', path: r'C:\Windows\System32\conhost.exe'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('customhelper', path: r'C:\Windows\System32\customhelper.exe'), isTrue);

      // Protected Linux daemons, kernel/session helpers, and truncated comms
      expect(SystemAppsFilter.isSystemOrUtility('systemd'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('systemd-logind'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('kwin_wayland'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('plasmashell'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('pipewire'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('dbus-daemon'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('at-spi-bus-laun'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('xdg-desktop-por'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('gvfsd-metadata'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('kworker/u16:2'), isTrue);

      // AmniShield self-protection & dev tools
      expect(SystemAppsFilter.isSystemOrUtility('amnshield_flutter'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('amnishield'), isTrue);
      expect(SystemAppsFilter.isSystemOrUtility('amnshieldguardian.exe'), isTrue);

      // Normal user-facing desktop apps must NOT be filtered
      expect(SystemAppsFilter.isSystemOrUtility('firefox'), isFalse);
      expect(SystemAppsFilter.isSystemOrUtility('chrome.exe'), isFalse);
      expect(SystemAppsFilter.isSystemOrUtility('discord'), isFalse);
      expect(SystemAppsFilter.isSystemOrUtility('steam.exe'), isFalse);
      expect(SystemAppsFilter.isSystemOrUtility('code'), isFalse);
      expect(SystemAppsFilter.isSystemOrUtility('obsidian'), isFalse);
    });
  });

  group('Linux .desktop entry filtering', () {
    test('excludes NoDisplay, Hidden, and System/Settings entries while keeping user apps', () {
      const hiddenEntry = '''
[Desktop Entry]
Type=Application
Name=Hidden Background Helper
Exec=/usr/bin/mytool
NoDisplay=true
''';
      expect(AppDiscoveryService.parseLinuxDesktopEntryContent(hiddenEntry), isNull);

      const settingsApplet = '''
[Desktop Entry]
Type=Application
Name=Display Configuration
Exec=kscreen-console
Categories=Settings;DesktopSettings;
''';
      expect(AppDiscoveryService.parseLinuxDesktopEntryContent(settingsApplet), isNull);

      const validUserApp = '''
[Desktop Entry]
Type=Application
Name=Mozilla Firefox
Exec=env MOZ_ENABLE_WAYLAND=1 /usr/bin/firefox %u
Categories=Network;WebBrowser;

[Desktop Action new-window]
Name=Open a New Window
Exec=systemd-run --user /usr/bin/firefox --new-window
''';
      final parsed = AppDiscoveryService.parseLinuxDesktopEntryContent(validUserApp);
      expect(parsed, isNotNull);
      expect(parsed!.name, 'Mozilla Firefox');
      expect(parsed.executable, 'firefox');
    });
  });

  group('AppUsageService system & ignored app filtering', () {
    test('excludes system utilities and user-ignored apps from totals and top app', () async {
      final today = DateTime.now();
      await AppUsageService.recordAppUsageForDate('svchost.exe', 9000, today);
      await AppUsageService.recordAppUsageForDate('plasmashell', 5000, today);
      await AppUsageService.recordAppUsageForDate('obsidian', 1200, today);
      await AppUsageService.recordAppUsageForDate('firefox', 600, today);

      var stats = AppUsageService.getUsageForTimeframe(UsageTimeframe.daily, now: today);
      expect(stats.map((s) => s.executable).toList(), equals(['obsidian', 'firefox']));
      expect(AppUsageService.getTopApp()?.key, 'obsidian');

      // User ignores obsidian -> immediately purged and excluded
      await AppUsageService.ignoreApp('obsidian', purgeExisting: true);
      stats = AppUsageService.getUsageForTimeframe(UsageTimeframe.daily, now: today);
      expect(stats.map((s) => s.executable).toList(), equals(['firefox']));
      expect(AppUsageService.getTopApp()?.key, 'firefox');

      final storedIgnored = await AppUsageService.getIgnoredApps();
      expect(storedIgnored.map(SystemAppsFilter.normalizeName), contains('obsidian'));

      await AppUsageService.unignoreApp('obsidian');
      final afterRestore = await AppUsageService.getIgnoredApps();
      expect(afterRestore, isEmpty);
    });
  });

  group('UI integration for blocking protection & Ignored Manager', () {
    testWidgets('ControlPanelScreen prevents blocking system utilities', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'onboarding_completed': true,
        'blocked_apps': <String>[],
        'custom_whitelist': <String>[],
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: ControlPanelScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Navigate to App Blocker tab via Dashboard Quick Stats card
      await tester.tap(find.text('Banned Apps'));
      await tester.pumpAndSettle();

      // Try to block protected Linux daemon `systemd`
      await tester.enterText(find.byType(TextField).first, 'systemd');
      await tester.tap(find.text('Add Banned'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Protected system component or utility cannot be blocked'),
        findsOneWidget,
      );
      expect(find.text('Banned Execution'), findsNothing);
    });

    testWidgets('UsageTabWidget Manage Ignored dialog adds and restores ignored apps', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final today = DateTime.now();
      await AppUsageService.recordAppUsageForDate('spotify', 1200, today);
      await AppUsageService.recordAppUsageForDate('firefox', 600, today);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UsageTabWidget(
              isUsageTrackerEnabled: true,
              onToggleUsageTracker: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('spotify'), findsWidgets);
      expect(find.text('firefox'), findsWidgets);

      // Open Manage Ignored dialog
      await tester.tap(find.text('Manage Ignored'));
      await tester.pumpAndSettle();

      expect(find.text('Manage Ignored Apps & Utilities'), findsOneWidget);
      expect(find.text('Pick Running'), findsOneWidget);
      expect(find.text('Pick Installed'), findsOneWidget);

      // Ignore spotify via dialog
      final dialogInput = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(dialogInput, 'spotify');
      await tester.tap(find.text('Ignore'));
      await tester.pumpAndSettle();

      expect(find.text('Ignored Items (1)'), findsOneWidget);
      expect(find.text('Restore'), findsOneWidget);

      // Close dialog -> spotify is gone from Usage list while firefox stays
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(find.text('firefox'), findsWidgets);
      expect(find.text('spotify'), findsNothing);
      expect(find.text('Ignored (1)'), findsOneWidget);
    });
  });

  group('Running process snapshot micro-process filtering (Windows & Linux)', () {
    test('parseWindowsTasklistCsv excludes Session 0 services and per-user micro-processes', () {
      const sampleTasklist = '''
"System Idle Process","0","Services","0","8 K"
"svchost.exe","812","Services","0","24,000 K"
"lsass.exe","900","Services","0","18,000 K"
"RuntimeBroker.exe","4120","Console","1","32,000 K"
"conhost.exe","4220","Console","1","8,000 K"
"ServiceHub.Host.CLR.exe","5100","Console","1","45,000 K"
"crashpad_handler.exe","5200","Console","1","12,000 K"
"msedgewebview2.exe","5300","Console","1","80,000 K"
"GoogleUpdate.exe","5400","Console","1","10,000 K"
"firefox.exe","6100","Console","1","412,000 K"
"discord.exe","6200","Console","1","280,000 K"
"obsidian.exe","6300","Console","1","195,000 K"
''';
      final items = AppDiscoveryService.parseWindowsTasklistCsv(sampleTasklist);
      expect(
        items.map((a) => a.executable).toList(),
        equals(['discord.exe', 'firefox.exe', 'obsidian.exe']),
      );
    });

    test('parseLinuxPsOutput excludes kernel threads, session daemons, and IDE/browser micro-processes', () {
      const samplePs = '''
    2 kworker/0:0-events
    1 systemd
 3571 (sd-pam)
 3571 at-spi-bus-laun
 3571 gvfsd-metadata
 3571 xdg-desktop-por
 3571 akonadiserver
 3571 pipewire
 3571 plasmashell
 3571 agent
 3571 agy
 3571 pet
 3571 chrome-devtools
 3571 chrome_crashpad
 3571 msedge_crashpad
 3571 MainThread
36280 npm exec chrome-devtools-mcp
36540 dart:dartdev_ao
36711 dart:dart_mcp_s
38798 cat
38798 wb[NOTEBOOK]
 3571 Web Content
 3571 Isolated Web Co
 3571 GPU Process
 3571 chrome
 3571 code
 3571 dolphin
 3571 firefox
''';
      final items = AppDiscoveryService.parseLinuxPsOutput(samplePs);
      expect(
        items.map((a) => a.executable).toList(),
        equals(['chrome', 'code', 'dolphin', 'firefox']),
      );
    });
  });
}
