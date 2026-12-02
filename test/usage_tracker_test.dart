import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:amnshield_flutter/screens/tabs/usage_tab.dart';
import 'package:amnshield_flutter/services/app_usage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppUsageService.resetInMemoryStateForTesting();
  });

  test('AppUsageService aggregates daily, weekly, monthly, and custom ranges accurately', () async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final threeDaysAgo = today.subtract(const Duration(days: 3));
    final fifteenDaysAgo = today.subtract(const Duration(days: 15));
    final fortyFiveDaysAgo = today.subtract(const Duration(days: 45));

    await AppUsageService.recordAppUsageForDate('code', 600, today); // 10m today
    await AppUsageService.recordAppUsageForDate('code', 1800, threeDaysAgo); // 30m 3d ago
    await AppUsageService.recordAppUsageForDate('code', 3600, fifteenDaysAgo); // 60m 15d ago
    await AppUsageService.recordAppUsageForDate('code', 7200, fortyFiveDaysAgo); // 120m 45d ago

    await AppUsageService.recordWebUsage('github.com', 300, date: today);
    await AppUsageService.recordWebUsage('github.com', 900, date: threeDaysAgo);
    await AppUsageService.recordWebUsage('docs.flutter.dev', 1200, date: fifteenDaysAgo);

    // Daily (default): only today
    final dailyApps = AppUsageService.getUsageForTimeframe(UsageTimeframe.daily);
    expect(dailyApps.single.usedSeconds, 600);
    expect(AppUsageService.getWebUsageForTimeframe(UsageTimeframe.daily).single.usedSeconds, 300);

    // Weekly: today + 3 days ago (last 7 days inclusive)
    final weeklyApps = AppUsageService.getUsageForTimeframe(UsageTimeframe.weekly);
    expect(weeklyApps.single.usedSeconds, 2400);
    expect(AppUsageService.getWebUsageForTimeframe(UsageTimeframe.weekly).single.usedSeconds, 1200);

    // Monthly: today + 3d + 15d (last 30 days inclusive)
    final monthlyApps = AppUsageService.getUsageForTimeframe(UsageTimeframe.monthly);
    expect(monthlyApps.single.usedSeconds, 6000);
    expect(AppUsageService.getWebUsageForTimeframe(UsageTimeframe.monthly).length, 2);

    // Custom: 46 days ago through 14 days ago -> 15d + 45d = 10800s
    final customApps = AppUsageService.getUsageForTimeframe(
      UsageTimeframe.custom,
      customRange: DateTimeRange(
        start: today.subtract(const Duration(days: 46)),
        end: today.subtract(const Duration(days: 14)),
      ),
    );
    expect(customApps.single.usedSeconds, 10800);
  });

  test('Daily limit isExceeded checks today usage only even when viewing monthly totals', () async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tenDaysAgo = today.subtract(const Duration(days: 10));

    await AppUsageService.setAppLimit('discord', 30); // 30m/day limit (1800s)
    await AppUsageService.recordAppUsageForDate('discord', 600, today); // 10m today (under limit)
    await AppUsageService.recordAppUsageForDate('discord', 3600, tenDaysAgo); // 60m earlier

    final monthly = AppUsageService.getUsageForTimeframe(UsageTimeframe.monthly).single;
    expect(monthly.usedSeconds, 4200); // 70m total in month
    expect(monthly.todayUsedSeconds, 600);
    expect(monthly.isExceeded, isFalse);
  });

  testWidgets('UsageTabWidget defaults to Daily and switches to Weekly and Monthly', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await AppUsageService.recordAppUsageForDate('firefox', 600, today); // 10m
    await AppUsageService.recordAppUsageForDate('firefox', 1800, today.subtract(const Duration(days: 3))); // 30m
    await AppUsageService.recordAppUsageForDate('firefox', 3600, today.subtract(const Duration(days: 14))); // 60m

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

    // Default is Daily
    expect(find.text('Showing today'), findsOneWidget);
    expect(find.text('10m'), findsWidgets);

    // Switch to Weekly
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    expect(find.text('Showing last 7 days'), findsOneWidget);
    expect(find.text('40m'), findsWidgets);

    // Switch to Monthly
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(find.text('Showing last 30 days'), findsOneWidget);
    expect(find.text('1h 40m'), findsWidgets);

    // Tapping Custom opens DateRangePicker
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.text('Select Usage Date Range'), findsOneWidget);
  });
}
