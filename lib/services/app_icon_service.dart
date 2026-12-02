import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'system_apps_filter.dart';

/// Resolves and caches native application icons (as Base64 PNG/raster images)
/// across Windows and Linux, with deduplicated in-flight lookups and negative caching.
class AppIconService {
  static final Map<String, String?> _iconCache = {};
  static final Map<String, Future<String?>> _inFlight = {};

  static bool _linuxIndexBuilt = false;
  static final Map<String, String> _linuxDesktopIconByKey = {};
  static final Map<String, String> _linuxDesktopIconByPath = {};

  static final RegExp _unsafeShellChars = RegExp(r'[;&|`$<>\"' '\'' r'\r\n]');

  static const Map<String, List<String>> _linuxProcessAliases = {
    'chrome': ['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser'],
    'chromium': ['chromium-browser', 'chromium'],
    'msedge': ['microsoft-edge', 'microsoft-edge-stable', 'microsoft-edge-beta'],
    'firefox': ['firefox', 'firefox-esr', 'org.mozilla.firefox'],
    'firefox-esr': ['firefox-esr', 'firefox', 'org.mozilla.firefox'],
    'code': ['vscode', 'visual-studio-code', 'code', 'com.microsoft.vscode'],
    'studio': ['studio', 'android-studio', 'asfp'],
    'soffice.bin': ['libreoffice-startcenter', 'libreoffice-writer'],
    'dolphin': ['org.kde.dolphin', 'dolphin', 'system-file-manager'],
  };

  @visibleForTesting
  static void clearCacheForTest() {
    _iconCache.clear();
    _inFlight.clear();
    _linuxIndexBuilt = false;
    _linuxDesktopIconByKey.clear();
    _linuxDesktopIconByPath.clear();
  }

  static bool _hasUnsafeChars(String value) => _unsafeShellChars.hasMatch(value);

  /// Asynchronously fetches native PNG/raster Base64 icon for an application across
  /// Windows and Linux, caching both hits and misses.
  static Future<String?> getIconBase64(String executable, [String? targetPath]) {
    if (kIsWeb) return Future.value(null);

    final rawExe = executable.trim();
    if (rawExe.isEmpty || _hasUnsafeChars(rawExe)) {
      return Future.value(null);
    }
    if (targetPath != null && targetPath.isNotEmpty && _hasUnsafeChars(targetPath)) {
      return Future.value(null);
    }

    final normExe = SystemAppsFilter.normalizeName(rawExe);
    if (normExe.isEmpty) return Future.value(null);

    final cleanPath = (targetPath ?? '').trim();
    final key = cleanPath.isNotEmpty ? '$normExe|${cleanPath.toLowerCase()}' : normExe;

    if (_iconCache.containsKey(key)) {
      return Future.value(_iconCache[key]);
    }
    if (cleanPath.isEmpty && _iconCache.containsKey(normExe)) {
      return Future.value(_iconCache[normExe]);
    }
    if (_inFlight.containsKey(key)) {
      return _inFlight[key]!;
    }

    final future = _resolveAndCache(
      key: key,
      normExe: normExe,
      rawExe: rawExe.toLowerCase(),
      targetPath: cleanPath.isEmpty ? null : cleanPath,
    );
    _inFlight[key] = future;
    return future;
  }

  static Future<String?> _resolveAndCache({
    required String key,
    required String normExe,
    required String rawExe,
    String? targetPath,
  }) async {
    try {
      String? b64;
      if (Platform.isWindows) {
        b64 = await _getWindowsIconBase64(rawExe, targetPath);
      } else if (Platform.isLinux) {
        b64 = await _getLinuxIconBase64(normExe, targetPath);
      }
      _iconCache[key] = b64;
      if (b64 != null && !_iconCache.containsKey(normExe)) {
        _iconCache[normExe] = b64;
      }
      return b64;
    } catch (e) {
      debugPrint('Error loading icon for $rawExe: $e');
      _iconCache[key] = null;
      return null;
    } finally {
      _inFlight.remove(key);
    }
  }

  /// Builds an in-memory map of Linux `.desktop` executables/names/paths -> `Icon=` entries.
  static void _ensureLinuxDesktopIndex({List<String>? customAppDirs}) {
    if (_linuxIndexBuilt && customAppDirs == null) return;
    if (customAppDirs == null) {
      _linuxIndexBuilt = true;
    }

    final home = Platform.environment['HOME'] ?? '';
    final appDirs = customAppDirs ??
        [
          '/usr/share/applications',
          '/usr/local/share/applications',
          '/var/lib/flatpak/exports/share/applications',
          '/var/lib/snapd/desktop/applications',
          if (home.isNotEmpty) '$home/.local/share/applications',
          if (home.isNotEmpty) '$home/.local/share/flatpak/exports/share/applications',
        ];

    for (final dirPath in appDirs) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;
      try {
        for (final entity in dir.listSync()) {
          if (!entity.path.endsWith('.desktop')) continue;
          try {
            final content = File(entity.path).readAsStringSync();
            final meta = _parseDesktopMeta(content);
            final icon = meta.icon;
            if (icon == null || icon.isEmpty) continue;

            _linuxDesktopIconByPath[entity.path.toLowerCase()] = icon;
            if (meta.execName != null && meta.execName!.isNotEmpty) {
              final eKey = SystemAppsFilter.normalizeName(meta.execName!);
              _linuxDesktopIconByKey.putIfAbsent(eKey, () => icon);
              for (final suffix in ['-stable', '-bin', '-esr']) {
                if (eKey.endsWith(suffix)) {
                  _linuxDesktopIconByKey.putIfAbsent(
                    eKey.substring(0, eKey.length - suffix.length),
                    () => icon,
                  );
                }
              }
            }
            if (meta.appName != null && meta.appName!.isNotEmpty) {
              _linuxDesktopIconByKey.putIfAbsent(meta.appName!.toLowerCase(), () => icon);
            }
          } catch (_) {}
        }
      } catch (_) {}
    }
  }

  static ({String? appName, String? execName, String? icon}) _parseDesktopMeta(String content) {
    final lines = const LineSplitter().convert(content);
    bool inDesktopEntry = false;
    String? appName;
    String? execLine;
    String? icon;

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('[') && line.endsWith(']')) {
        if (line == '[Desktop Entry]') {
          inDesktopEntry = true;
        } else if (inDesktopEntry) {
          break;
        }
        continue;
      }
      if (!inDesktopEntry) continue;

      if (line.startsWith('Name=') && appName == null) {
        appName = line.substring(5).trim();
      } else if (line.startsWith('Exec=') && execLine == null) {
        var s = line.substring(5).trim();
        if (s.startsWith('env ')) {
          s = s
              .split(RegExp(r'\s+'))
              .skip(1)
              .skipWhile((t) => t.contains('=') && !t.startsWith('/'))
              .join(' ');
        }
        execLine = s.startsWith('"')
            ? s.substring(1, s.indexOf('"', 1) > 1 ? s.indexOf('"', 1) : s.length)
            : s.split(RegExp(r'\s+')).first;
      } else if (line.startsWith('Icon=') && icon == null) {
        icon = line.substring(5).trim();
      }
    }
    return (appName: appName, execName: execLine, icon: icon);
  }

  static bool _isRasterImagePath(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.bmp');
  }

  static Future<String?> _getLinuxIconBase64(String normExe, String? targetPath) async {
    final resolvedPath = resolveLinuxIconFileSync(
      executable: normExe,
      desktopOrTargetPath: targetPath,
    );
    if (resolvedPath == null) return null;

    if (_isRasterImagePath(resolvedPath)) {
      final file = File(resolvedPath);
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        if (bytes.isNotEmpty) return base64Encode(bytes);
      }
      return null;
    }

    if (resolvedPath.toLowerCase().endsWith('.svg')) {
      return _rasterizeSvgToPngBase64(resolvedPath);
    }

    return null;
  }

  /// Resolves an icon file path on Linux (PNG/JPG/WebP preferred, SVG fallback)
  /// from explicit paths, `.desktop` `Icon=` metadata, XDG icon themes, and pixmaps.
  @visibleForTesting
  static Future<String?> resolveLinuxIconFile({
    required String executable,
    String? desktopOrTargetPath,
    List<String>? extraIconDirs,
    List<String>? customAppDirs,
  }) async {
    return resolveLinuxIconFileSync(
      executable: executable,
      desktopOrTargetPath: desktopOrTargetPath,
      extraIconDirs: extraIconDirs,
      customAppDirs: customAppDirs,
    );
  }

  static String? resolveLinuxIconFileSync({
    required String executable,
    String? desktopOrTargetPath,
    List<String>? extraIconDirs,
    List<String>? customAppDirs,
  }) {
    _ensureLinuxDesktopIndex(customAppDirs: customAppDirs);

    final normExe = SystemAppsFilter.normalizeName(executable);
    final candidates = <String>[];

    if (desktopOrTargetPath != null && desktopOrTargetPath.isNotEmpty) {
      final lowerTarget = desktopOrTargetPath.toLowerCase();
      if (_isRasterImagePath(lowerTarget) || lowerTarget.endsWith('.svg')) {
        if (File(desktopOrTargetPath).existsSync()) {
          return desktopOrTargetPath;
        }
      } else if (lowerTarget.endsWith('.desktop')) {
        var iconFromDesktop = _linuxDesktopIconByPath[lowerTarget];
        if (iconFromDesktop == null && File(desktopOrTargetPath).existsSync()) {
          try {
            iconFromDesktop = _parseDesktopMeta(File(desktopOrTargetPath).readAsStringSync()).icon;
          } catch (_) {}
        }
        if (iconFromDesktop != null && iconFromDesktop.isNotEmpty) {
          candidates.add(iconFromDesktop);
        }
      }
    }

    void addCandidate(String? val) {
      if (val != null && val.trim().isNotEmpty && !candidates.contains(val.trim())) {
        candidates.add(val.trim());
      }
    }

    addCandidate(_linuxDesktopIconByKey[normExe]);
    final aliases = _linuxProcessAliases[normExe] ?? const <String>[];
    for (final alias in aliases) {
      addCandidate(_linuxDesktopIconByKey[alias]);
    }
    addCandidate(normExe);
    for (final alias in aliases) {
      addCandidate(alias);
    }

    final home = Platform.environment['HOME'] ?? '';
    final iconThemeRoots = [
      ...?extraIconDirs,
      if (home.isNotEmpty) '$home/.local/share/icons',
      if (home.isNotEmpty) '$home/.icons',
      '/usr/share/icons',
      '/usr/local/share/icons',
      '/var/lib/flatpak/exports/share/icons',
      if (home.isNotEmpty) '$home/.local/share/flatpak/exports/share/icons',
      '/var/lib/snapd/desktop/icons',
    ];

    const themes = ['hicolor', 'breeze', 'Adwaita', 'Yaru', 'Papirus'];
    const sizes = ['128x128', '64x64', '256x256', '48x48', '32x32', '96x96', '512x512', '24x24', '16x16'];
    const categories = ['apps', 'categories', 'places'];
    const rasterExts = ['.png', '.webp', '.jpg', '.jpeg'];

    String? svgFallback;

    // 1. Check direct absolute path candidates (e.g. `Icon=/opt/.../studio.png`)
    for (final cand in candidates) {
      if (cand.startsWith('/')) {
        if (File(cand).existsSync()) {
          if (_isRasterImagePath(cand)) return cand;
          if (cand.toLowerCase().endsWith('.svg')) svgFallback ??= cand;
        }
      }
    }

    // 2. Prefer raster images across extra dirs, XDG icon themes, and /usr/share/pixmaps
    for (final cand in candidates) {
      if (cand.startsWith('/')) continue;

      if (extraIconDirs != null) {
        for (final dir in extraIconDirs) {
          for (final ext in rasterExts) {
            final direct = '$dir/$cand$ext';
            if (File(direct).existsSync()) return direct;
          }
          final directExact = '$dir/$cand';
          if (File(directExact).existsSync() && _isRasterImagePath(directExact)) {
            return directExact;
          }
        }
      }

      for (final root in iconThemeRoots) {
        if (!Directory(root).existsSync()) continue;
        for (final theme in themes) {
          final themeDir = '$root/$theme';
          if (!Directory(themeDir).existsSync()) continue;

          for (final size in sizes) {
            for (final cat in categories) {
              for (final ext in rasterExts) {
                final p = '$themeDir/$size/$cat/$cand$ext';
                if (File(p).existsSync()) return p;
              }
            }
          }
          final scalableSvg = '$themeDir/scalable/apps/$cand.svg';
          if (svgFallback == null && File(scalableSvg).existsSync()) {
            svgFallback = scalableSvg;
          }
        }
      }

      for (final pixDir in const ['/usr/share/pixmaps', '/var/lib/snapd/desktop/icons']) {
        if (!Directory(pixDir).existsSync()) continue;
        for (final ext in rasterExts) {
          final p = '$pixDir/$cand$ext';
          if (File(p).existsSync()) return p;
        }
        final svgP = '$pixDir/$cand.svg';
        if (svgFallback == null && File(svgP).existsSync()) {
          svgFallback = svgP;
        }
      }
    }

    // Check extraIconDirs SVG fallback if provided
    if (svgFallback == null && extraIconDirs != null) {
      for (final cand in candidates) {
        if (cand.startsWith('/')) continue;
        for (final dir in extraIconDirs) {
          final p = '$dir/$cand.svg';
          if (File(p).existsSync()) {
            svgFallback = p;
            break;
          }
        }
        if (svgFallback != null) break;
      }
    }

    return svgFallback;
  }

  static Future<String?> _rasterizeSvgToPngBase64(String svgPath) async {
    if (!File(svgPath).existsSync()) return null;
    Directory? tempDir;
    try {
      tempDir = await Directory.systemTemp.createTemp('amnishield_icon_');
      final outPng = '${tempDir.path}/icon.png';

      const tools = ['ksvgtopng', 'ksvgtopng5', 'rsvg-convert', 'magick', 'convert'];
      for (final tool in tools) {
        final whichRes = await Process.run('which', [tool]);
        if (whichRes.exitCode != 0) continue;

        late ProcessResult res;
        if (tool == 'ksvgtopng' || tool == 'ksvgtopng5') {
          res = await Process.run(tool, ['64', '64', svgPath, outPng]);
        } else if (tool == 'rsvg-convert') {
          res = await Process.run(tool, ['-w', '64', '-h', '64', svgPath, '-o', outPng]);
        } else {
          res = await Process.run(tool, ['-background', 'none', '-resize', '64x64', svgPath, outPng]);
        }

        final outFile = File(outPng);
        if (res.exitCode == 0 && outFile.existsSync()) {
          final bytes = await outFile.readAsBytes();
          if (bytes.isNotEmpty) return base64Encode(bytes);
        }
      }
    } catch (_) {
    } finally {
      try {
        tempDir?.deleteSync(recursive: true);
      } catch (_) {}
    }
    return null;
  }

  static Future<String?> _getWindowsIconBase64(String rawExe, String? targetPath) async {
    final inputTarget = (targetPath != null && targetPath.isNotEmpty) ? targetPath : rawExe;

    final psScript = r'''
param([string]$target)

Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue

function Resolve-ExePath ($exe) {
    if ([string]::IsNullOrWhiteSpace($exe)) { return $null }

    try {
        $clean = [System.IO.Path]::GetFileName($exe).Trim('"').Trim()
    } catch {
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($clean)) { return $null }
    if (Test-Path $exe -ErrorAction SilentlyContinue) { return $exe }

    $candidates = @($clean)
    if (-not $clean.EndsWith(".exe", [System.StringComparison]::OrdinalIgnoreCase)) {
        $candidates += "$clean.exe"
    }

    foreach ($cand in $candidates) {
        # 1. Registry App Paths (HKLM & HKCU)
        try {
            $reg = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$cand" -ErrorAction SilentlyContinue).'(default)'
            if ($reg) {
                $cReg = $reg.Split(',')[0].Trim('"').Trim()
                if (Test-Path $cReg -ErrorAction SilentlyContinue) { return $cReg }
            }
            $regCU = (Get-ItemProperty "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$cand" -ErrorAction SilentlyContinue).'(default)'
            if ($regCU) {
                $cRegCU = $regCU.Split(',')[0].Trim('"').Trim()
                if (Test-Path $cRegCU -ErrorAction SilentlyContinue) { return $cRegCU }
            }
        } catch {}

        # 2. LocalAppData Programs & Program Files
        $searchRoots = @(
            "$env:LOCALAPPDATA\Programs",
            "$env:ProgramFiles",
            "${env:ProgramFiles(x86)}"
        ) | Where-Object { $_ -and (Test-Path $_ -ErrorAction SilentlyContinue) }

        foreach ($root in $searchRoots) {
            try {
                $found = Get-ChildItem $root -Recurse -Depth 3 -Filter $cand -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($found) { return $found.FullName }
            } catch {}
        }

        # 3. Start Menu Shortcuts
        try {
            $sh = New-Object -ComObject WScript.Shell
            $shortcuts = Get-ChildItem "$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:APPDATA\Microsoft\Windows\Start Menu\Programs" -Recurse -Filter "*.lnk" -ErrorAction SilentlyContinue
            foreach ($s in $shortcuts) {
                $t = $sh.CreateShortcut($s.FullName).TargetPath
                if ($t) {
                    $cT = $t.Split(',')[0].Trim('"').Trim()
                    if ($cT.EndsWith(".exe", [System.StringComparison]::OrdinalIgnoreCase)) {
                        if ([System.IO.Path]::GetFileName($cT) -ieq $cand -and (Test-Path $cT -ErrorAction SilentlyContinue)) {
                            return $cT
                        }
                    }
                }
            }
        } catch {}

        # 4. Get-Command fallback
        try {
            $cmd = (Get-Command $cand -ErrorAction SilentlyContinue).Source
            if ($cmd -and (Test-Path $cmd -ErrorAction SilentlyContinue)) { return $cmd }
        } catch {}
    }

    return $null
}

function Get-ExeIconBase64 ($exe) {
    $resolvedPath = Resolve-ExePath $exe
    if ($resolvedPath -and (Test-Path $resolvedPath -ErrorAction SilentlyContinue)) {
        try {
            $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($resolvedPath)
            if ($icon) {
                $bmp = $icon.ToBitmap()
                $ms = New-Object System.IO.MemoryStream
                $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
                $b64 = [Convert]::ToBase64String($ms.ToArray())
                $ms.Dispose()
                $bmp.Dispose()
                $icon.Dispose()
                return $b64
            }
        } catch {}
    }
    return ""
}

Get-ExeIconBase64 $target
''';

    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      psScript,
      '-target',
      inputTarget,
    ]);

    if (result.exitCode == 0) {
      final b64 = (result.stdout as String).trim();
      if (b64.isNotEmpty) {
        return b64;
      }
    }
    return null;
  }
}
