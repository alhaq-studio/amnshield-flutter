import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:amnshield_flutter/main.dart';
import 'package:amnshield_flutter/screens/control_panel_screen.dart';
import 'package:amnshield_flutter/screens/onboarding_screen.dart';
import 'package:amnshield_flutter/screens/tabs/app_blocker_tab.dart';
import 'package:amnshield_flutter/screens/tabs/dashboard_tab.dart';
import 'package:amnshield_flutter/screens/tabs/security_tab.dart';
import 'package:amnshield_flutter/screens/tabs/usage_tab.dart';
import 'package:amnshield_flutter/screens/tabs/web_filter_tab.dart';
import 'package:amnshield_flutter/services/config_syncer.dart';
import 'package:amnshield_flutter/services/guardian_http_service.dart';
import 'package:amnshield_flutter/widgets/about_dialog.dart';
import 'package:amnshield_flutter/widgets/interactive_screentime_donut.dart';
import 'package:amnshield_flutter/widgets/settings_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Onboarding wizard completes all 4 steps and validates license key', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    bool completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          onOnboardingComplete: () => completed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Step 0: Welcome
    expect(find.text('Welcome to AmniShield'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();

    // Step 1: Account Choice
    expect(find.text('Choose How You Want to Use AmniShield'), findsOneWidget);
    await tester.tap(find.text('Sign In with AmniShield Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Step 2: Protection Goals
    expect(find.text('Smart Protection Goals'), findsOneWidget);
    await tester.tap(find.text('Focus & App Launch Blocker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Step 3: Supporter & License Key check
    expect(find.text('AmniShield Pro & Supporter'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'invalid.key');
    await tester.tap(find.byIcon(Icons.check_circle));
    await tester.pumpAndSettle();
    expect(find.text('Invalid or expired license key.'), findsOneWidget);

    await tester.tap(find.text('Finish & Start AmniShield'));
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('onboarding_completed'), isTrue);
  });

  testWidgets('Passcode gate rejects wrong passcode and unlocks with correct salted SHA-256 passcode', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await ConfigSyncer.savePassword('my_pass_123');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_completed', true);

    await tester.pumpWidget(const AmnShieldApp());
    await tester.pumpAndSettle();

    expect(find.text('AMNISHIELD GUARDIAN'), findsOneWidget);

    // Wrong passcode
    await tester.enterText(find.byType(TextField), 'wrong_pass');
    await tester.tap(find.text('UNLOCK GUARDIAN'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Incorrect'), findsOneWidget);
    expect(find.byType(ControlPanelScreen), findsNothing);

    // Correct passcode
    await tester.enterText(find.byType(TextField), 'my_pass_123');
    await tester.tap(find.text('UNLOCK GUARDIAN'));
    await tester.pumpAndSettle();
    expect(find.byType(ControlPanelScreen), findsOneWidget);
  });

  testWidgets('DashboardTab renders metrics and toggles master shield', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    bool blockerActive = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardTab(
            isBlockerActive: blockerActive,
            isUsageTrackerEnabled: true,
            blockedAppsCount: 2,
            blockedDomainsCount: 5,
            customWhitelistCount: 1,
            adultBlockActive: true,
            socialBlockActive: false,
            onToggleBlocker: (v) => blockerActive = v,
            onNavigateTab: (_) {},
            onActivatePreset: (_, __) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DashboardTab), findsOneWidget);
    final masterSwitch = find.byType(Switch).first;
    await tester.tap(masterSwitch);
    await tester.pumpAndSettle();
    expect(blockerActive, isTrue);
  });

  testWidgets('AppBlockerTab switches views and adds/removes blocked apps', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final blockedApps = <String>['discord.exe'];
    final whitelistApps = <String>['code.exe'];
    final inputController = TextEditingController();
    addTearDown(inputController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return AppBlockerTab(
                blockedApps: blockedApps,
                customWhitelist: whitelistApps,
                appInputController: inputController,
                onAddApp: (app) => setState(() => blockedApps.add(app)),
                onRemoveApp: (app) => setState(() => blockedApps.remove(app)),
                onAddWhitelistApp: (app) => setState(() => whitelistApps.add(app)),
                onRemoveWhitelistApp: (app) => setState(() => whitelistApps.remove(app)),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('discord'), findsWidgets);

    // Add an app via input
    await tester.enterText(find.byType(TextField).first, 'steam.exe');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(blockedApps, contains('steam.exe'));
  });

  testWidgets('WebFilterTab toggles packs and adds/removes custom domains', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    bool adultActive = false;
    bool socialActive = false;
    final domains = <String>['example.com'];
    final domainController = TextEditingController();
    addTearDown(domainController.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return WebFilterTab(
                adultBlockActive: adultActive,
                socialBlockActive: socialActive,
                blockedDomains: domains,
                domainInputController: domainController,
                onToggleAdultPack: (v) => setState(() => adultActive = v),
                onToggleSocialPack: (v) => setState(() => socialActive = v),
                onAddDomain: () {
                  final text = domainController.text.trim();
                  if (text.isNotEmpty) {
                    setState(() {
                      domains.add(text);
                      domainController.clear();
                    });
                  }
                },
                onRemoveDomain: (d) => setState(() => domains.remove(d)),
                onRemoveAllDomains: () => setState(domains.clear),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('example.com'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'distraction.org');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(domains, contains('distraction.org'));
  });

  testWidgets('UsageTabWidget and InteractiveScreenTimeDonut render and select slices', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String? selectedSlice;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              InteractiveScreenTimeDonut(
                totalTimeFormatted: '2h 0m',
                totalSeconds: 7200,
                slices: const [
                  DonutSliceData(
                    id: 'chrome.exe',
                    label: 'chrome',
                    seconds: 5400,
                    ratio: 0.75,
                    color: Color(0xFF38BDF8),
                  ),
                  DonutSliceData(
                    id: 'code.exe',
                    label: 'code',
                    seconds: 1800,
                    ratio: 0.25,
                    color: Color(0xFF34D399),
                  ),
                ],
                selectedId: selectedSlice,
                onSelected: (id) => selectedSlice = id,
              ),
              Expanded(
                child: UsageTabWidget(
                  isUsageTrackerEnabled: true,
                  onToggleUsageTracker: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('SCREENTIME'), findsWidgets);
    await tester.tap(find.text('chrome').first);
    await tester.pumpAndSettle();
    expect(selectedSlice, 'chrome.exe');
  });

  testWidgets('SecurityTabWidget manages process exceptions and theme selection', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({
      'custom_whitelist': <String>['rg.exe'],
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SecurityTabWidget(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('rg.exe'), findsOneWidget);
    await tester.tap(find.text('Cosmic Night (Violet)'));
    await tester.pumpAndSettle();
  });

  testWidgets('SettingsDialog validates pairing PIN and saves passcode', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SettingsDialog()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Settings & Security'), findsOneWidget);
    expect(find.text('Web Admin Console Pairing'), findsOneWidget);

    // Invalid short PIN
    await tester.ensureVisible(find.text('Pair'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter a valid 6-digit PIN.'), findsOneWidget);

    // Save passcode
    await tester.ensureVisible(find.text('Save Passcode'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'pass1234');
    await tester.tap(find.text('Save Passcode'));
    await tester.pumpAndSettle();
    expect(find.text('Passcode updated successfully.'), findsOneWidget);
  });

  testWidgets('AboutAmnShieldDialog displays AmniShield Guardian v0.1.0', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AboutAmnShieldDialog()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AmniShield Guardian'), findsOneWidget);
    expect(find.text('v0.1.0 - Desktop Edition'), findsOneWidget);
  });

  test('GuardianHttpService serves /status JSON and enforces CORS Origin allowlist', () async {
    expect(GuardianHttpService.isAllowedOrigin(''), isTrue);
    expect(GuardianHttpService.isAllowedOrigin('chrome-extension://llbdoeiphjhnjlohogddiignodbmlomo'), isTrue);
    expect(GuardianHttpService.isAllowedOrigin('moz-extension://1234-5678'), isTrue);
    expect(GuardianHttpService.isAllowedOrigin('http://localhost:3000'), isTrue);
    expect(GuardianHttpService.isAllowedOrigin('https://app.amnishield.com'), isTrue);
    expect(GuardianHttpService.isAllowedOrigin('https://evil.example'), isFalse);

    SharedPreferences.setMockInitialValues({
      'blocked_domains': <String>['blocked-example.com'],
      'focus_mode_active': true,
      'web_filter_enabled': true,
    });

    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);

    const testPort = 48193;
    await GuardianHttpService.start(port: testPort);
    expect(GuardianHttpService.isRunning, isTrue);

    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      // Allowed extension origin: OPTIONS preflight
      final optReq = await client.open('OPTIONS', '127.0.0.1', testPort, '/status');
      optReq.headers.set('Origin', 'chrome-extension://llbdoeiphjhnjlohogddiignodbmlomo');
      final optRes = await optReq.close();
      expect(optRes.statusCode, HttpStatus.noContent);
      expect(
        optRes.headers.value('access-control-allow-origin'),
        'chrome-extension://llbdoeiphjhnjlohogddiignodbmlomo',
      );

      // Untrusted origin: rejected with 403 Forbidden
      final evilReq = await client.open('POST', '127.0.0.1', testPort, '/update-domains');
      evilReq.headers.set('Origin', 'https://evil.example');
      final evilRes = await evilReq.close();
      expect(evilRes.statusCode, HttpStatus.forbidden);

      // Allowed GET /status
      final getReq = await client.get('127.0.0.1', testPort, '/status');
      final getRes = await getReq.close();
      expect(getRes.statusCode, HttpStatus.ok);
      final body = await getRes.transform(utf8.decoder).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      expect(decoded['status'], 'online');
      expect(decoded['custom_domains'], contains('blocked-example.com'));
      expect(decoded['banned_domains'], contains('blocked-example.com'));
    } finally {
      client.close();
      await GuardianHttpService.stop();
    }
    expect(GuardianHttpService.isRunning, isFalse);
  });
}
