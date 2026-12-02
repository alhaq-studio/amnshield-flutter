import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:shared_preferences/shared_preferences.dart';
import 'app_discovery_service.dart';
import 'process_blocker_service.dart';
import 'system_apps_filter.dart';

enum UsageTimeframe { daily, weekly, monthly, custom }

class AppUsageLimit {
  final String executable;
  final int limitMinutes;
  final int usedSeconds;
  final int todayUsedSeconds;

  AppUsageLimit({
    required this.executable,
    required this.limitMinutes,
    required this.usedSeconds,
    int? todayUsedSeconds,
  }) : todayUsedSeconds = todayUsedSeconds ?? usedSeconds;

  int get remainingSeconds {
    final allowedSecs = limitMinutes * 60;
    final rem = allowedSecs - todayUsedSeconds;
    return rem > 0 ? rem : 0;
  }

  bool get isExceeded => limitMinutes > 0 && todayUsedSeconds >= (limitMinutes * 60);

  double get progress {
    if (limitMinutes <= 0) return 0.0;
    final ratio = todayUsedSeconds / (limitMinutes * 60);
    return ratio > 1.0 ? 1.0 : ratio;
  }
}

class WebUsageStat {
  final String domain;
  final int usedSeconds;
  final int visitCount;

  WebUsageStat({
    required this.domain,
    required this.usedSeconds,
    required this.visitCount,
  });
}

class AppUsageService {
  static const String _keyAppLimits = 'app_limits_json';
  static const String _keyAppUsage = 'app_usage_json';
  static const String _keyWebUsage = 'web_usage_json';
  static const String _keyAppUsageHistory = 'app_usage_history_json';
  static const String _keyWebUsageHistory = 'web_usage_history_json';
  static const String _keyLastResetDate = 'app_usage_last_reset_date';

  static Timer? _trackerTimer;
  static bool _isEnabled = true;
  static Map<String, int> _appLimits = {}; // exe -> limit in minutes
  static Map<String, Map<String, int>> _appUsageHistory = {}; // yyyy-MM-dd -> {exe: seconds}
  static Map<String, Map<String, int>> _webUsageHistory = {}; // yyyy-MM-dd -> {domain: seconds}

  static final ValueNotifier<int> usageUpdateNotifier = ValueNotifier<int>(0);

  static String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime _dayStart(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  static Map<String, int> _todayAppMap([DateTime? now]) {
    final key = _dateKey(now ?? DateTime.now());
    return _appUsageHistory.putIfAbsent(key, () => <String, int>{});
  }

  static Map<String, int> _todayWebMap([DateTime? now]) {
    final key = _dateKey(now ?? DateTime.now());
    return _webUsageHistory.putIfAbsent(key, () => <String, int>{});
  }

  /// Initializes usage tracking loop and loads stored data
  static Future<void> initialize() async {
    await SystemAppsFilter.loadUserIgnored();
    await _loadData();
    await _checkDailyReset();
    startTracking();
  }

  static Map<String, Map<String, int>> _decodeHistory(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final result = <String, Map<String, int>>{};
    decoded.forEach((date, mapVal) {
      if (mapVal is Map<String, dynamic>) {
        result[date] = mapVal.map((k, v) => MapEntry(k.toLowerCase(), (v as num).toInt()));
      }
    });
    return result;
  }

  static Future<void> _loadData() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final limitsRaw = prefs.getString(_keyAppLimits) ?? '{}';
      final Map<String, dynamic> limitsMap = jsonDecode(limitsRaw);
      _appLimits = limitsMap.map((key, value) => MapEntry(key.toLowerCase(), (value as num).toInt()));

      final appHistRaw = prefs.getString(_keyAppUsageHistory);
      if (appHistRaw != null && appHistRaw.isNotEmpty) {
        _appUsageHistory = _decodeHistory(appHistRaw);
      } else {
        _appUsageHistory = {};
      }

      final webHistRaw = prefs.getString(_keyWebUsageHistory);
      if (webHistRaw != null && webHistRaw.isNotEmpty) {
        _webUsageHistory = _decodeHistory(webHistRaw);
      } else {
        _webUsageHistory = {};
      }

      // Migrate legacy flat daily maps if history lacks today's entry
      final todayKey = _dateKey(DateTime.now());
      if (!_appUsageHistory.containsKey(todayKey)) {
        final usageRaw = prefs.getString(_keyAppUsage) ?? '{}';
        final Map<String, dynamic> usageMap = jsonDecode(usageRaw);
        if (usageMap.isNotEmpty) {
          _appUsageHistory[todayKey] =
              usageMap.map((key, value) => MapEntry(key.toLowerCase(), (value as num).toInt()));
        }
      }
      if (!_webUsageHistory.containsKey(todayKey)) {
        final webRaw = prefs.getString(_keyWebUsage) ?? '{}';
        final Map<String, dynamic> webMap = jsonDecode(webRaw);
        if (webMap.isNotEmpty) {
          _webUsageHistory[todayKey] =
              webMap.map((key, value) => MapEntry(key.toLowerCase(), (value as num).toInt()));
        }
      }

      _pruneOldHistory();
      // Remove any previously persisted system utilities or micro-processes
      _appLimits.removeWhere((k, _) => SystemAppsFilter.isSystemOrUtility(k));
      for (final dayMap in _appUsageHistory.values) {
        dayMap.removeWhere((k, _) => SystemAppsFilter.isSystemOrUtility(k));
      }
    } catch (e) {
      debugPrint('Error loading app usage data: $e');
    }
  }

  static void _pruneOldHistory() {
    final cutoff = _dayStart(DateTime.now()).subtract(const Duration(days: 365));
    bool keepDate(String dateStr) {
      final parsed = DateTime.tryParse(dateStr);
      if (parsed == null) return false;
      return !parsed.isBefore(cutoff);
    }

    _appUsageHistory.removeWhere((k, _) => !keepDate(k));
    _webUsageHistory.removeWhere((k, _) => !keepDate(k));
  }

  static Future<void> _saveData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final todayKey = _dateKey(DateTime.now());
      await prefs.setString(_keyAppLimits, jsonEncode(_appLimits));
      await prefs.setString(_keyAppUsageHistory, jsonEncode(_appUsageHistory));
      await prefs.setString(_keyWebUsageHistory, jsonEncode(_webUsageHistory));
      await prefs.setString(_keyAppUsage, jsonEncode(_appUsageHistory[todayKey] ?? const {}));
      await prefs.setString(_keyWebUsage, jsonEncode(_webUsageHistory[todayKey] ?? const {}));
    } catch (e) {
      debugPrint('Error saving app usage data: $e');
    }
  }

  static Future<void> _checkDailyReset() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _dateKey(DateTime.now());
    final lastReset = prefs.getString(_keyLastResetDate) ?? '';

    if (lastReset != today) {
      _appUsageHistory.putIfAbsent(today, () => <String, int>{});
      _webUsageHistory.putIfAbsent(today, () => <String, int>{});
      _pruneOldHistory();
      await prefs.setString(_keyLastResetDate, today);
      await _saveData();
    }
  }

  static void updateStatus(bool enabled) {
    _isEnabled = enabled;
    if (!_isEnabled) {
      _trackerTimer?.cancel();
      _trackerTimer = null;
    } else {
      startTracking();
    }
  }

  static void startTracking() {
    if (!_isEnabled) return;

    _trackerTimer?.cancel();
    // Track running apps every 5 seconds
    _trackerTimer = Timer.periodic(const Duration(seconds: 5), (_) => _trackTick());
  }

  static Future<void> _trackTick() async {
    if (!_isEnabled) return;

    try {
      await _checkDailyReset();
      await SystemAppsFilter.loadUserIgnored();
      final runningApps = await AppDiscoveryService.getRunningApps();
      final todayApps = _todayAppMap();
      bool changed = false;

      for (final app in runningApps) {
        final exe = app.executable.toLowerCase();
        if (SystemAppsFilter.isProtectedOrIgnored(exe, path: app.path, displayName: app.name)) {
          continue;
        }
        final currentUsed = todayApps[exe] ?? 0;
        todayApps[exe] = currentUsed + 5; // Increment by 5 seconds
        changed = true;

        // Check if daily usage limit is exceeded
        final limitMin = _appLimits[exe] ?? 0;
        if (limitMin > 0) {
          final allowedSec = limitMin * 60;
          if (todayApps[exe]! >= allowedSec) {
            // Enforcement: Kill the process immediately (never protected/ignored)
            if (!kIsWeb) {
              if (Platform.isWindows) {
                Process.run('taskkill', ['/F', '/IM', exe]);
              } else if (Platform.isLinux || Platform.isMacOS) {
                final cleanName = SystemAppsFilter.normalizeName(exe);
                Process.run('pkill', ['-9', '-x', cleanName]).then((res) {
                  if (res.exitCode != 0) {
                    Process.run('killall', ['-9', cleanName]);
                  }
                });
              }
            }
            ProcessBlockerService.lastBlockedNotifier.value = '$exe (Daily Time Limit Reached)';
          }
        }
      }

      if (changed) {
        await _saveData();
        usageUpdateNotifier.value++;
      }
    } catch (e) {
      debugPrint('Error in app usage tracking tick: $e');
    }
  }

  /// Sets or updates a daily limit for an executable in minutes
  static Future<void> setAppLimit(String executable, int limitMinutes) async {
    final exe = executable.trim().toLowerCase();
    if (limitMinutes <= 0) {
      _appLimits.remove(exe);
    } else {
      _appLimits[exe] = limitMinutes;
    }
    await _saveData();
    usageUpdateNotifier.value++;
  }

  /// Removes limit for an executable
  static Future<void> removeAppLimit(String executable) async {
    final exe = executable.trim().toLowerCase();
    _appLimits.remove(exe);
    await _saveData();
    usageUpdateNotifier.value++;
  }

  /// Record website usage for today (or a specific date)
  static Future<void> recordWebUsage(String domain, int seconds, {DateTime? date}) async {
    final clean = domain.trim().toLowerCase();
    final map = date == null ? _todayWebMap() : _webUsageHistory.putIfAbsent(_dateKey(date), () => <String, int>{});
    map[clean] = (map[clean] ?? 0) + seconds;
    await _saveData();
    usageUpdateNotifier.value++;
  }

  /// Record app usage for a specific date (useful for tests & imports)
  static Future<void> recordAppUsageForDate(String executable, int seconds, DateTime date) async {
    final exe = executable.trim().toLowerCase();
    final map = _appUsageHistory.putIfAbsent(_dateKey(date), () => <String, int>{});
    map[exe] = (map[exe] ?? 0) + seconds;
    await _saveData();
    usageUpdateNotifier.value++;
  }

  /// Returns the current list of user-ignored apps/utilities from storage.
  static Future<List<String>> getIgnoredApps() => SystemAppsFilter.loadUserIgnored();

  /// Adds an app/utility to the user-ignored list (`custom_whitelist`),
  /// optionally purging its previously recorded usage and time limits so it
  /// stops appearing in usage totals and charts immediately.
  static Future<bool> ignoreApp(String rawApp, {bool purgeExisting = true}) async {
    final formatted = SystemAppsFilter.formatForPlatform(rawApp);
    final normalized = SystemAppsFilter.normalizeName(formatted);
    if (normalized.isEmpty) return false;

    final prefs = await SharedPreferences.getInstance();
    final existing = List<String>.from(prefs.getStringList('custom_whitelist') ?? []);
    bool added = false;
    if (!existing.any((e) => SystemAppsFilter.normalizeName(e) == normalized)) {
      existing.add(formatted);
      await prefs.setStringList('custom_whitelist', existing);
      added = true;
    }
    SystemAppsFilter.setCachedUserIgnored(existing);
    SystemAppsFilter.ignoredListNotifier.value++;

    // Ensure it is not left in blocked_apps if user marked it ignored
    final blocked = List<String>.from(prefs.getStringList('blocked_apps') ?? []);
    final beforeBlocked = blocked.length;
    blocked.removeWhere((b) => SystemAppsFilter.normalizeName(b) == normalized);
    if (blocked.length != beforeBlocked) {
      await prefs.setStringList('blocked_apps', blocked);
    }

    if (purgeExisting) {
      _appLimits.removeWhere((k, _) => SystemAppsFilter.normalizeName(k) == normalized);
      for (final dayMap in _appUsageHistory.values) {
        dayMap.removeWhere((k, _) => SystemAppsFilter.normalizeName(k) == normalized);
      }
      await _saveData();
    }

    usageUpdateNotifier.value++;
    return added;
  }

  /// Removes an app/utility from the user-ignored list (`custom_whitelist`).
  static Future<void> unignoreApp(String rawApp) async {
    final normalized = SystemAppsFilter.normalizeName(rawApp);
    if (normalized.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final existing = List<String>.from(prefs.getStringList('custom_whitelist') ?? []);
    existing.removeWhere((e) => SystemAppsFilter.normalizeName(e) == normalized);
    await prefs.setStringList('custom_whitelist', existing);
    SystemAppsFilter.setCachedUserIgnored(existing);
    SystemAppsFilter.ignoredListNotifier.value++;
    usageUpdateNotifier.value++;
  }

  /// Purges usage history and time limits for an app that was marked ignored.
  static Future<void> purgeAppUsage(String rawApp) async {
    final normalized = SystemAppsFilter.normalizeName(rawApp);
    if (normalized.isEmpty) return;

    _appLimits.removeWhere((k, _) => SystemAppsFilter.normalizeName(k) == normalized);
    for (final dayMap in _appUsageHistory.values) {
      dayMap.removeWhere((k, _) => SystemAppsFilter.normalizeName(k) == normalized);
    }
    await _saveData();
    usageUpdateNotifier.value++;
  }

  @visibleForTesting
  static Future<void> resetInMemoryStateForTesting() async {
    _trackerTimer?.cancel();
    _trackerTimer = null;
    _appLimits = {};
    _appUsageHistory = {};
    _webUsageHistory = {};
    SystemAppsFilter.clearCacheForTest();
  }

  /// Resolves inclusive start and end calendar dates for a timeframe
  static ({DateTime start, DateTime end}) resolveDateRange(
    UsageTimeframe timeframe, {
    DateTimeRange? customRange,
    DateTime? now,
  }) {
    final today = _dayStart(now ?? DateTime.now());
    switch (timeframe) {
      case UsageTimeframe.daily:
        return (start: today, end: today);
      case UsageTimeframe.weekly:
        return (start: today.subtract(const Duration(days: 6)), end: today);
      case UsageTimeframe.monthly:
        return (start: today.subtract(const Duration(days: 29)), end: today);
      case UsageTimeframe.custom:
        if (customRange == null) return (start: today, end: today);
        final start = _dayStart(customRange.start);
        final end = _dayStart(customRange.end);
        return start.isAfter(end) ? (start: end, end: start) : (start: start, end: end);
    }
  }

  static Map<String, int> _aggregateHistory(
    Map<String, Map<String, int>> history,
    DateTime start,
    DateTime end,
  ) {
    final aggregated = <String, int>{};
    final startDay = _dayStart(start);
    final endDay = _dayStart(end);

    history.forEach((dateStr, entries) {
      final parsed = DateTime.tryParse(dateStr);
      if (parsed == null) return;
      final day = _dayStart(parsed);
      if (day.isBefore(startDay) || day.isAfter(endDay)) return;

      entries.forEach((key, secs) {
        aggregated[key] = (aggregated[key] ?? 0) + secs;
      });
    });

    return aggregated;
  }

  /// Gets tracked apps with limits & aggregated usage for a timeframe (defaults to daily)
  static List<AppUsageLimit> getUsageForTimeframe(
    UsageTimeframe timeframe, {
    DateTimeRange? customRange,
    DateTime? now,
  }) {
    final range = resolveDateRange(timeframe, customRange: customRange, now: now);
    final aggregated = _aggregateHistory(_appUsageHistory, range.start, range.end);
    final todayApps = _appUsageHistory[_dateKey(now ?? DateTime.now())] ?? const <String, int>{};

    final Set<String> allExes = {..._appLimits.keys, ...aggregated.keys};
    final List<AppUsageLimit> list = [];

    for (final exe in allExes) {
      if (SystemAppsFilter.isProtectedOrIgnored(exe)) {
        continue;
      }
      list.add(AppUsageLimit(
        executable: exe,
        limitMinutes: _appLimits[exe] ?? 0,
        usedSeconds: aggregated[exe] ?? 0,
        todayUsedSeconds: todayApps[exe] ?? 0,
      ));
    }

    list.sort((a, b) => b.usedSeconds.compareTo(a.usedSeconds));
    return list;
  }

  /// Gets website usage statistics for a timeframe (defaults to daily)
  static List<WebUsageStat> getWebUsageForTimeframe(
    UsageTimeframe timeframe, {
    DateTimeRange? customRange,
    DateTime? now,
  }) {
    final range = resolveDateRange(timeframe, customRange: customRange, now: now);
    final aggregated = _aggregateHistory(_webUsageHistory, range.start, range.end);

    final List<WebUsageStat> list = [];
    aggregated.forEach((domain, secs) {
      list.add(WebUsageStat(
        domain: domain,
        usedSeconds: secs,
        visitCount: (secs / 180).ceil(),
      ));
    });

    list.sort((a, b) => b.usedSeconds.compareTo(a.usedSeconds));
    return list;
  }

  /// Gets all tracked apps with limits & today's usage data
  static List<AppUsageLimit> getAllUsageLimits() =>
      getUsageForTimeframe(UsageTimeframe.daily);

  /// Gets today's website usage statistics sorted by time spent
  static List<WebUsageStat> getWebUsageStats() =>
      getWebUsageForTimeframe(UsageTimeframe.daily);

  /// Get top used app executable and used seconds (today)
  static MapEntry<String, int>? getTopApp() {
    final todayApps = _appUsageHistory[_dateKey(DateTime.now())] ?? const <String, int>{};
    final filtered = todayApps.entries
        .where((e) => !SystemAppsFilter.isProtectedOrIgnored(e.key))
        .toList();
    if (filtered.isEmpty) return null;
    filtered.sort((a, b) => b.value.compareTo(a.value));
    return filtered.first;
  }

  /// Get top visited website domain and used seconds (today)
  static MapEntry<String, int>? getTopWebsite() {
    final todayWeb = _webUsageHistory[_dateKey(DateTime.now())] ?? const <String, int>{};
    if (todayWeb.isEmpty) return null;
    final sorted = todayWeb.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return sorted.first;
  }
}
