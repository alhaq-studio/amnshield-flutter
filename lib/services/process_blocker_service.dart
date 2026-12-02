import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'system_apps_filter.dart';

class ProcessBlockerService {
  static Timer? _timer;
  static bool _isActive = false;
  static List<String> _blockedApps = [];
  static DateTime? _lastNotificationTime;

  static Set<String> _customWhitelist = <String>{};
  static final ValueNotifier<String?> lastBlockedNotifier = ValueNotifier<String?>(null);

  /// Starts or updates active process blocking loop.
  static void updateRules({
    required bool isBlockerActive,
    required List<String> blockedApps,
    List<String>? customWhitelist,
  }) {
    _isActive = isBlockerActive;
    _blockedApps = List<String>.from(blockedApps);
    if (customWhitelist != null) {
      _customWhitelist = customWhitelist
          .map(SystemAppsFilter.normalizeName)
          .where((e) => e.isNotEmpty)
          .toSet();
      SystemAppsFilter.setCachedUserIgnored(customWhitelist);
    }

    if (!_isActive || _blockedApps.isEmpty) {
      _timer?.cancel();
      _timer = null;
      return;
    }

    if (_timer == null || !_timer!.isActive) {
      // Run lightweight process enforcement check every 2.5 seconds
      _timer = Timer.periodic(const Duration(milliseconds: 2500), (_) => _enforceBlocking());
      // Run immediate check
      _enforceBlocking();
    }
  }

  static void _notifyBlocked(String cleanName) {
    final now = DateTime.now();
    if (_lastNotificationTime != null && now.difference(_lastNotificationTime!) < const Duration(seconds: 5)) {
      return; // 5-second cooldown to prevent notification spam
    }
    _lastNotificationTime = now;
    lastBlockedNotifier.value = cleanName;
  }

  /// Executes process termination ONLY for apps currently running in RAM.
  static Future<void> _enforceBlocking() async {
    if (kIsWeb || !_isActive || _blockedApps.isEmpty) return;

    try {
      final runningProcessNames = <String>{};

      if (Platform.isWindows) {
        // 1. Snapshot active interactive-session processes on Windows
        final res = await Process.run('tasklist', ['/FO', 'CSV', '/NH']);
        if (res.exitCode == 0) {
          final outputLines = res.stdout.toString().split('\n');
          for (final line in outputLines) {
            if (line.trim().isEmpty) continue;
            final parts = line.split('","');
            if (parts.isNotEmpty) {
              if (parts.length >= 4) {
                final sessionName = parts[2].replaceAll('"', '').trim().toLowerCase();
                final sessionNum = parts[3].replaceAll('"', '').trim();
                if (sessionNum == '0' || sessionName == 'services') continue;
              }
              final procName = parts[0].replaceAll('"', '').trim().toLowerCase();
              if (procName.isNotEmpty) {
                runningProcessNames.add(procName);
              }
            }
          }
        }
      } else if (Platform.isLinux || Platform.isMacOS) {
        // 1. Snapshot active non-kernel processes on macOS / Linux
        final args = Platform.isLinux
            ? ['-u', (await Process.run('id', ['-u'])).stdout.toString().trim(), '-o', 'ppid=,comm=']
            : ['-eo', 'ppid=,comm='];
        final finalArgs = (args[0] == '-u' && args[1].isEmpty) ? ['-eo', 'ppid=,comm='] : args;
        final res = await Process.run('ps', finalArgs);
        if (res.exitCode == 0) {
          final outputLines = res.stdout.toString().split('\n');
          for (final line in outputLines) {
            final trimmed = line.trim();
            if (trimmed.isEmpty) continue;
            final match = RegExp(r'^(\d+)\s+(.+)$').firstMatch(trimmed);
            String rawProc = trimmed;
            if (match != null) {
              final ppid = int.tryParse(match.group(1)!) ?? -1;
              if (ppid == 0 || ppid == 2) continue; // Skip kernel threads
              rawProc = match.group(2)!.trim();
            }
            final proc = SystemAppsFilter.normalizeName(rawProc);
            if (proc.isNotEmpty) {
              runningProcessNames.add(proc);
            }
          }
        }
      }

      // 2. Cross-reference blocked apps against active running process names
      for (final rawApp in _blockedApps) {
        final app = rawApp.trim().toLowerCase();
        if (app.isEmpty) continue;

        final cleanName = SystemAppsFilter.normalizeName(app);
        final targetExe = app.endsWith('.exe') ? app : '$app.exe';

        // Guard against OS components, utilities, sensitive processes, and user exceptions
        if (cleanName.isEmpty ||
            SystemAppsFilter.isProtectedOrIgnored(
              cleanName,
              customIgnored: _customWhitelist,
            )) {
          continue;
        }

        // ONLY execute process kill IF running in RAM!
        if (runningProcessNames.contains(targetExe) || runningProcessNames.contains(cleanName)) {
          bool killed = false;
          if (Platform.isWindows) {
            final killRes = await Process.run('taskkill', ['/F', '/IM', targetExe]);
            killed = killRes.exitCode == 0;
          } else if (Platform.isLinux || Platform.isMacOS) {
            final pkillRes = await Process.run('pkill', ['-9', '-x', cleanName]);
            killed = pkillRes.exitCode == 0;
            if (!killed) {
              final killRes = await Process.run('killall', ['-9', cleanName]);
              killed = killRes.exitCode == 0;
            }
          }

          if (killed) {
            _notifyBlocked(cleanName);
          }
        }
      }
    } catch (e) {
      debugPrint('[ProcessBlocker] Enforcement error: $e');
    }
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
