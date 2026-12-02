import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'system_apps_filter.dart';

class AppItem {
  final String name;
  final String executable;
  final String? path;
  final String? iconBase64;

  const AppItem({
    required this.name,
    required this.executable,
    this.path,
    this.iconBase64,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppItem &&
          runtimeType == other.runtimeType &&
          executable.toLowerCase() == other.executable.toLowerCase();

  @override
  int get hashCode => executable.toLowerCase().hashCode;
}

class AppDiscoveryService {
  static Set<String> get systemWhitelist => SystemAppsFilter.systemProtectedNames;

  /// Cross-platform App Discovery engine (Windows, macOS, Linux, Web)
  static Future<List<AppItem>> getInstalledApps({bool includeUserIgnored = false}) async {
    if (!includeUserIgnored) {
      await SystemAppsFilter.loadUserIgnored();
    }

    if (kIsWeb) {
      return const [
        AppItem(name: 'Google Chrome', executable: 'chrome'),
        AppItem(name: 'Mozilla Firefox', executable: 'firefox'),
        AppItem(name: 'Brave Browser', executable: 'brave'),
        AppItem(name: 'Discord', executable: 'discord'),
        AppItem(name: 'Spotify', executable: 'spotify'),
        AppItem(name: 'VS Code', executable: 'code'),
      ];
    }

    if (Platform.isWindows) {
      return _getInstalledAppsWindows(includeUserIgnored: includeUserIgnored);
    } else if (Platform.isMacOS) {
      return _getInstalledAppsMac(includeUserIgnored: includeUserIgnored);
    } else if (Platform.isLinux) {
      return _getInstalledAppsLinux(includeUserIgnored: includeUserIgnored);
    }

    return [];
  }

  static Future<List<AppItem>> _getInstalledAppsWindows({bool includeUserIgnored = false}) async {
    final Map<String, AppItem> installedMap = {};

    try {
      const psScript = r'''
$apps = [System.Collections.Generic.List[PSCustomObject]]::new()

function Add-App ($name, $exePath) {
    if ([string]::IsNullOrWhiteSpace($name)) { return }

    $cleanPath = ""
    if (-not [string]::IsNullOrWhiteSpace($exePath)) {
        $cleanPath = $exePath.Split(',')[0].Trim('"').Trim()
    }

    $exeName = ""
    if ($cleanPath.EndsWith(".exe", [System.StringComparison]::OrdinalIgnoreCase)) {
        $exeName = [System.IO.Path]::GetFileName($cleanPath).ToLower()
    } elseif ($name -and -not $name.Contains(' ')) {
        $exeName = ($name.ToLower() + ".exe")
    }

    if ($exeName -and $exeName.EndsWith(".exe")) {
        if ($exeName -notmatch 'uninstall|setup|installer|unins000|helper|update|crash-reporter|elevate|vcredist|winpty|esbuild|tsgo|rcedit|compil32|iscc|islzma|storestub|redist|vc_redist|subagent') {
            $apps.Add([PSCustomObject]@{ Name = $name.Trim(); Executable = $exeName; Path = $cleanPath })
        }
    }
}

try {
    Get-AppxPackage | ForEach-Object {
        if (-not $_.IsFramework -and $_.NonRemovable -ne $true) {
            $rawName = $_.Name
            $displayName = if ($rawName.Contains('.')) { $rawName.Split('.')[-1] } else { $rawName }

            $manifest = Get-AppxPackageManifest $_ -ErrorAction SilentlyContinue
            if ($manifest -and $manifest.Package.Properties.DisplayName) {
                $propName = $manifest.Package.Properties.DisplayName
                if ($propName -and -not $propName.StartsWith("ms-resource:")) {
                    $displayName = $propName
                }
            }

            $exe = ($displayName.ToLower().Replace(' ', '') + ".exe")
            try {
                if ($manifest.Package.Applications.Application.Executable) {
                    $exe = [System.IO.Path]::GetFileName($manifest.Package.Applications.Application.Executable).ToLower()
                }
            } catch {}

            Add-App $displayName $exe
        }
    }
} catch {}

$regPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKCU:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)
foreach ($p in $regPaths) {
    Get-ItemProperty $p -ErrorAction SilentlyContinue | ForEach-Object {
        $name = $_.DisplayName
        if ($name) {
            if ($_.DisplayIcon) { Add-App $name $_.DisplayIcon }
            elseif ($_.InstallLocation -and (Test-Path $_.InstallLocation)) {
                $exes = Get-ChildItem -Path $_.InstallLocation -Filter '*.exe' -ErrorAction SilentlyContinue | Select-Object -First 2
                foreach ($e in $exes) { Add-App $name $e.FullName }
            }
        }
    }
}

$appPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\*",
    "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\*"
)
foreach ($ap in $appPaths) {
    Get-ItemProperty $ap -ErrorAction SilentlyContinue | ForEach-Object {
        $exeName = $_.PSChildName
        $target = $_.'(default)'
        if ($exeName -and $target) {
            $name = [System.IO.Path]::GetFileNameWithoutExtension($exeName)
            $name = (Get-Culture).TextInfo.ToTitleCase($name)
            Add-App $name $target
        }
    }
}

$shortcuts = Get-ChildItem -Path "$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs" -Recurse -Filter "*.lnk" -ErrorAction SilentlyContinue
foreach ($s in $shortcuts) {
    try {
        $sh = New-Object -ComObject WScript.Shell
        $target = $sh.CreateShortcut($s.FullName).TargetPath
        if ($target) { Add-App $s.BaseName $target }
    } catch {}
}

$userProgDirs = @(
    "$env:LOCALAPPDATA\Programs",
    "$env:APPDATA\Programs"
)
foreach ($dir in $userProgDirs) {
    if (Test-Path $dir) {
        Get-ChildItem -Path $dir -Recurse -Filter "*.exe" -ErrorAction SilentlyContinue | ForEach-Object {
            $n = $_.Directory.Name
            if (-not $n) { $n = $_.BaseName }
            Add-App $n $_.FullName
        }
    }
}

$apps | Group-Object Executable | ForEach-Object {
    $item = $_.Group[0]
    Write-Output "$($item.Name)||$($item.Executable)||$($item.Path)"
}
''';

      final result = await Process.run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', psScript]);
      if (result.exitCode == 0) {
        final lines = const LineSplitter().convert(result.stdout as String);
        for (final line in lines) {
          if (line.trim().isEmpty) continue;
          final parts = line.split('||');
          if (parts.length >= 2) {
            final name = parts[0].trim();
            final exe = parts[1].trim().toLowerCase();
            final pathVal = parts.length >= 3 ? parts[2].trim() : null;

            final isExcluded = includeUserIgnored
                ? SystemAppsFilter.isSystemOrUtility(exe, path: pathVal, displayName: name)
                : SystemAppsFilter.isProtectedOrIgnored(exe, path: pathVal, displayName: name);

            if (name.isNotEmpty && exe.endsWith('.exe') && !isExcluded) {
              if (!installedMap.containsKey(exe)) {
                installedMap[exe] = AppItem(
                  name: name,
                  executable: exe,
                  path: (pathVal != null && pathVal.isNotEmpty) ? pathVal : null,
                );
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error discovering installed apps on Windows: $e');
    }

    final list = installedMap.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  static Future<List<AppItem>> _getInstalledAppsMac({bool includeUserIgnored = false}) async {
    final Map<String, AppItem> installedMap = {};
    final dirs = [Directory('/Applications'), Directory('/System/Applications')];

    for (final dir in dirs) {
      if (dir.existsSync()) {
        try {
          final entities = dir.listSync();
          for (final entity in entities) {
            if (entity.path.endsWith('.app')) {
              final name = entity.path.split('/').last.replaceAll('.app', '');
              final cleanExe = name.toLowerCase().replaceAll(' ', '');
              final isExcluded = includeUserIgnored
                  ? SystemAppsFilter.isSystemOrUtility(cleanExe, path: entity.path, displayName: name)
                  : SystemAppsFilter.isProtectedOrIgnored(cleanExe, path: entity.path, displayName: name);
              if (!isExcluded) {
                installedMap[cleanExe] = AppItem(
                  name: name,
                  executable: cleanExe,
                  path: entity.path,
                );
              }
            }
          }
        } catch (e) {
          debugPrint('Error scanning Mac applications directory: $e');
        }
      }
    }

    final list = installedMap.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// Extracts a clean executable name & raw binary path from a Linux `.desktop` `Exec=` line.
  static ({String executable, String? execPath}) _parseDesktopExec(String rawExec) {
    var s = rawExec.trim();
    if (s.isEmpty) return (executable: '', execPath: null);

    // Strip leading `env VAR=val ...` wrappers commonly used in .desktop launchers
    if (s.startsWith('env ')) {
      final tokens = s.split(RegExp(r'\s+')).skip(1);
      final remaining = tokens.skipWhile((t) => t.contains('=') && !t.startsWith('/')).toList();
      s = remaining.join(' ');
    }

    String firstToken;
    if (s.startsWith('"')) {
      final endQuote = s.indexOf('"', 1);
      firstToken = endQuote > 1 ? s.substring(1, endQuote) : s.replaceAll('"', '');
    } else {
      firstToken = s.split(RegExp(r'\s+')).first;
    }

    final execPath = firstToken.startsWith('/') ? firstToken : null;
    final binaryName = SystemAppsFilter.normalizeName(firstToken);
    return (executable: binaryName, execPath: execPath);
  }

  /// Parses a Linux `.desktop` file's contents into an [AppItem], returning null
  /// if it represents a hidden launcher, non-application entry, OS utility, or ignored app.
  static AppItem? parseLinuxDesktopEntryContent(
    String content, {
    String? filePath,
    bool includeUserIgnored = false,
  }) {
    final lines = const LineSplitter().convert(content);
    bool inDesktopEntry = false;
    String? name;
    String? rawExec;
    String type = '';
    String categories = '';
    bool noDisplay = false;
    bool hidden = false;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('[') && line.endsWith(']')) {
        if (line == '[Desktop Entry]') {
          inDesktopEntry = true;
        } else if (inDesktopEntry) {
          break; // Stop before [Desktop Action ...] overrides
        }
        continue;
      }
      if (!inDesktopEntry) continue;

      if (line.startsWith('Name=') && name == null) {
        name = line.substring(5).trim();
      } else if (line.startsWith('Exec=') && rawExec == null) {
        rawExec = line.substring(5).trim();
      } else if (line.startsWith('Type=')) {
        type = line.substring(5).trim();
      } else if (line.startsWith('Categories=')) {
        categories = line.substring(11).trim();
      } else if (line.startsWith('NoDisplay=')) {
        noDisplay = line.substring(10).trim().toLowerCase() == 'true';
      } else if (line.startsWith('Hidden=')) {
        hidden = line.substring(7).trim().toLowerCase() == 'true';
      }
    }

    if (name == null || name.isEmpty || rawExec == null || rawExec.isEmpty) {
      return null;
    }

    final parsedExec = _parseDesktopExec(rawExec);
    final cleanExe = parsedExec.executable;
    if (cleanExe.isEmpty) return null;

    if (SystemAppsFilter.shouldExcludeLinuxDesktopEntry(
      type: type,
      noDisplay: noDisplay,
      hidden: hidden,
      categoriesRaw: categories,
      executable: cleanExe,
      execPath: parsedExec.execPath,
      displayName: name,
    )) {
      return null;
    }

    if (!includeUserIgnored && SystemAppsFilter.isUserIgnored(cleanExe)) {
      return null;
    }

    return AppItem(
      name: name,
      executable: cleanExe,
      path: filePath,
    );
  }

  static Future<List<AppItem>> _getInstalledAppsLinux({bool includeUserIgnored = false}) async {
    if (kIsWeb || !Platform.isLinux) return [];
    final Map<String, AppItem> installedMap = {};
    final home = Platform.environment['HOME'] ?? '';
    final dirs = [
      Directory('/usr/share/applications'),
      Directory('/usr/local/share/applications'),
      Directory('/var/lib/flatpak/exports/share/applications'),
      Directory('/var/lib/snapd/desktop/applications'),
      if (home.isNotEmpty) Directory('$home/.local/share/applications'),
      if (home.isNotEmpty) Directory('$home/.local/share/flatpak/exports/share/applications'),
    ];

    for (final dir in dirs) {
      if (dir.existsSync()) {
        try {
          final entities = dir.listSync();
          for (final entity in entities) {
            if (entity.path.endsWith('.desktop')) {
              try {
                final content = File(entity.path).readAsStringSync();
                final item = parseLinuxDesktopEntryContent(
                  content,
                  filePath: entity.path,
                  includeUserIgnored: includeUserIgnored,
                );
                if (item != null && !installedMap.containsKey(item.executable)) {
                  installedMap[item.executable] = item;
                }
              } catch (_) {}
            }
          }
        } catch (e) {
          debugPrint('Error scanning Linux applications directory: $e');
        }
      }
    }

    final list = installedMap.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  static String? _cachedLinuxUid;

  static Future<String?> _getLinuxUid() async {
    if (_cachedLinuxUid != null) return _cachedLinuxUid;
    try {
      final res = await Process.run('id', ['-u']);
      if (res.exitCode == 0) {
        final uid = (res.stdout as String).trim();
        if (uid.isNotEmpty && RegExp(r'^\d+$').hasMatch(uid)) {
          _cachedLinuxUid = uid;
        }
      }
    } catch (_) {}
    return _cachedLinuxUid;
  }

  /// Parses Windows `tasklist /FO CSV /NH` output, excluding Session 0 services,
  /// OS utilities, micro-processes, and optionally user-ignored apps.
  @visibleForTesting
  static List<AppItem> parseWindowsTasklistCsv(
    String stdoutText, {
    bool includeUserIgnored = false,
  }) {
    final Map<String, AppItem> runningMap = {};
    final lines = const LineSplitter().convert(stdoutText);

    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final parts = line.split('","');
      if (parts.isEmpty) continue;

      final exe = parts[0].replaceAll('"', '').trim().toLowerCase();
      if (!exe.endsWith('.exe')) continue;

      if (parts.length >= 4) {
        final sessionName = parts[2].replaceAll('"', '').trim().toLowerCase();
        final sessionNum = parts[3].replaceAll('"', '').trim();
        // Session 0 / Services exclusively contains OS kernel & background services
        if (sessionNum == '0' || sessionName == 'services') {
          continue;
        }
      }

      final cleanExe = SystemAppsFilter.normalizeName(exe);
      final isExcluded = includeUserIgnored
          ? SystemAppsFilter.isSystemOrUtility(exe)
          : SystemAppsFilter.isProtectedOrIgnored(exe);

      if (!isExcluded && !runningMap.containsKey(exe)) {
        final displayName = cleanExe.length > 1
            ? '${cleanExe[0].toUpperCase()}${cleanExe.substring(1)}'
            : cleanExe.toUpperCase();
        runningMap[exe] = AppItem(name: displayName, executable: exe);
      }
    }

    final list = runningMap.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// Parses Linux/macOS `ps -eo ppid=,comm=` output, excluding kernel threads,
  /// subprocess helpers, OS daemons, and optionally user-ignored apps.
  @visibleForTesting
  static List<AppItem> parseLinuxPsOutput(
    String stdoutText, {
    bool includeUserIgnored = false,
  }) {
    final Map<String, AppItem> runningMap = {};
    final lines = const LineSplitter().convert(stdoutText);

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      final match = RegExp(r'^(\d+)\s+(.+)$').firstMatch(trimmed);
      String rawProc = trimmed;
      if (match != null) {
        final ppid = int.tryParse(match.group(1)!) ?? -1;
        if (ppid == 0 || ppid == 2) continue; // Filter kernel threads
        rawProc = match.group(2)!.trim();
      }

      // Skip runtime thread/subprocess labels containing brackets, colons, or spaces
      if (rawProc.startsWith('(') ||
          rawProc.contains('[') ||
          rawProc.contains(':')) {
        continue;
      }

      final isRawExcluded = includeUserIgnored
          ? SystemAppsFilter.isSystemOrUtility(rawProc)
          : SystemAppsFilter.isProtectedOrIgnored(rawProc);
      if (isRawExcluded) continue;

      final cleanExe = SystemAppsFilter.normalizeName(rawProc);
      if (cleanExe.isEmpty) continue;

      final isCleanExcluded = includeUserIgnored
          ? SystemAppsFilter.isSystemOrUtility(cleanExe)
          : SystemAppsFilter.isProtectedOrIgnored(cleanExe);

      if (!isCleanExcluded && !runningMap.containsKey(cleanExe)) {
        final displayName = cleanExe.length > 1
            ? '${cleanExe[0].toUpperCase()}${cleanExe.substring(1)}'
            : cleanExe.toUpperCase();
        runningMap[cleanExe] = AppItem(name: displayName, executable: cleanExe);
      }
    }

    final list = runningMap.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// Discovers currently running non-system desktop processes across platforms.
  static Future<List<AppItem>> getRunningApps({bool includeUserIgnored = false}) async {
    if (!includeUserIgnored) {
      await SystemAppsFilter.loadUserIgnored();
    }

    if (kIsWeb) {
      return const [
        AppItem(name: 'Web Browser', executable: 'browser'),
      ];
    }

    try {
      if (Platform.isWindows) {
        final result = await Process.run('tasklist', ['/FO', 'CSV', '/NH']);
        if (result.exitCode == 0) {
          return parseWindowsTasklistCsv(
            result.stdout as String,
            includeUserIgnored: includeUserIgnored,
          );
        }
      } else if (Platform.isLinux) {
        final uid = await _getLinuxUid();
        final args = uid != null
            ? ['-u', uid, '-o', 'ppid=,comm=']
            : ['-eo', 'ppid=,comm='];
        final result = await Process.run('ps', args);
        if (result.exitCode == 0) {
          return parseLinuxPsOutput(
            result.stdout as String,
            includeUserIgnored: includeUserIgnored,
          );
        }
      } else if (Platform.isMacOS) {
        final result = await Process.run('ps', ['-eo', 'ppid=,comm=']);
        if (result.exitCode == 0) {
          return parseLinuxPsOutput(
            result.stdout as String,
            includeUserIgnored: includeUserIgnored,
          );
        }
      }
    } catch (e) {
      debugPrint('Error getting running apps: $e');
    }

    return const [];
  }
}
