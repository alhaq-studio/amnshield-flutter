import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Centralized cross-platform (Linux, Windows, macOS) filter for OS components,
/// background utilities, sensitive system processes, dev toolchains, and
/// user-managed ignored apps/processes.
class SystemAppsFilter {
  static const String _keyCustomWhitelist = 'custom_whitelist';

  static final Set<String> _cachedUserIgnored = <String>{};
  static final ValueNotifier<int> ignoredListNotifier = ValueNotifier<int>(0);

  /// Normalized (lowercase, no `.exe`) executables that belong to the OS,
  /// desktop environment, core system services, hardware daemons, dev runtimes,
  /// or AmniShield self-protection.
  static const Set<String> systemProtectedNames = {
    // AmniShield Self-Protection & Dev Toolchains
    'amnshield_flutter',
    'amnishield_flutter',
    'amnishield',
    'amnshieldguardian',
    'amnishieldguardian',
    'amnishield-desktop',
    'guardian',
    'guardianservice',
    'flutter',
    'dart',
    'dartaotruntime',
    'dartvm',
    'dart:dartdev_ao',
    'dart:dart_mcp_s',
    'dart.sh',
    'node',
    'npm',
    'npx',
    'git',
    'adb',
    'python',
    'python3',
    'language_server',
    'language_server_windows_x64',
    'language_server_linux_x64',
    'elevation_service',
    'identity_helper',

    // Windows Core Kernel, Shell, Services, Admin & OEM Utilities
    'system',
    'idle',
    'registry',
    'memcompression',
    'smss',
    'csrss',
    'wininit',
    'services',
    'lsass',
    'lsm',
    'svchost',
    'winlogon',
    'explorer',
    'dwm',
    'sihost',
    'taskhostw',
    'runtimebroker',
    'searchhost',
    'searchapp',
    'searchindexer',
    'searchprotocolhost',
    'searchfilterhost',
    'startmenuexperiencehost',
    'shellexperiencehost',
    'applicationframehost',
    'systemsettings',
    'lockapp',
    'logonui',
    'userinit',
    'ctfmon',
    'conhost',
    'openconsole',
    'windowsterminal',
    'wt',
    'dllhost',
    'taskmgr',
    'cmd',
    'powershell',
    'pwsh',
    'spoolsv',
    'audiodg',
    'fontdrvhost',
    'aggregatorhost',
    'dashost',
    'wudfhost',
    'upfc',
    'trustedinstaller',
    'tiworker',
    'wuauclt',
    'usoclient',
    'musnotification',
    'musnotificationux',
    'compattelrunner',
    'devicecensus',
    'wbem',
    'wmiprvse',
    'wmiapsrv',
    'vmmem',
    'vmmemwsl',
    'wsl',
    'wslservice',
    'wslhost',
    'msiexec',
    'regedit',
    'mmc',
    'control',
    'perfmon',
    'resmon',
    'msconfig',
    'dxdiag',
    'diskpart',
    'cleanmgr',
    'chkdsk',
    'defrag',
    'sfc',
    'dism',
    'netsh',
    'sc',
    'schtasks',
    'werfault',
    'wermgr',
    'smartscreen',
    'securityhealthservice',
    'securityhealthsystray',
    'msmpeng',
    'nissrv',
    'mpcmdrun',
    'mpdefendercoreservice',
    'textinputhost',
    'widgetservice',
    'widgets',
    'phoneexperiencehost',
    'yourphone',
    'gamebar',
    'gamebarpresencewriter',
    'onedrive',
    'filecoauth',
    'backgroundtaskhost',
    'mousocoreworker',
    'nvcontainer',
    'nvdisplay.container',
    'nvcplui',
    'igfxtray',
    'igfxem',
    'igfxcuiservice',
    'rtkauduservice64',
    'ravbg64',
    'realtek',
    'amdrsserv',
    'radeonsoftware',
    'msedgewebview2',
    'webviewhost',
    'memory compression',
    'secure system',
    'tokenbroker',
    'webaccountmanager',
    'msa',
    'credprov',
    'microsoftaccount',
    'accountsd',
    'widgetboard',
    'vmcompute',
    'vmms',
    'winget',
    'windowspackagemanagerserver',
    'winstore.app',
    'winappruntime',
    'storedesktopextension',
    'storeexperiencehost',
    'purchasedesktopextension',
    'useroobebroker',
    'shellhost',
    'tabtip',
    'unsecapp',
    'wlanext',
    'wmiregistrationservice',
    'lsaiso',
    'ngciso',
    'taskhost',
    'crossdeviceservice',
    'crossdeviceresume',
    'crossdevicesettingshost',
    'crossdevicestreaminghost',
    'crossdevicefileshost',
    'crossdevicesharehost',
    'filesynchelper',
    'onedrive.sync.service',
    'offloaditemservice',
    'sechealthui',
    'sense',
    'dfrgui',
    'mdsched',
    'iscsicpl',
    'odbcad32',
    'recoverydrive',
    'osrecoveryagent',
    'postonce',
    'msinfo32',
    'psr',
    'mstsc',
    'charmap',
    'magnify',
    'narrator',
    'osk',
    'voiceaccess',
    'livecaptions',
    'appverif',
    'appcertui',
    'gpuview',
    'wpa',
    'wprui',
    'dell.coreservices.client',
    'dell.remediation.agent',
    'dell.techhub',
    'dell.techhub.analytics.subagent',
    'dell.techhub.datamanager.subagent',
    'dell.techhub.diagnostics.subagent',
    'dell.techhub.instrumentation.subagent',
    'dell.techhub.instrumentation.userprocess',
    'dell.uca.manager',
    'dell.update.subagent',
    'dellsupportassistremediationservice',
    'supportassistagent',
    'dcu-cli',
    'bootpartitionmgmt',
    'deployer',
    'dellsupportassistcontrolpanel',
    'intelaudioservice',
    'inteldisplayumservice',
    'intelgraphicssoftware.service',
    'ipf_helper',
    'ipf_uf',
    'ipfsvc',
    'wavesaudioservice',
    'wavessysvc64',
    'rtkngui64',
    'rtkaudioservice',
    'igfxhk',
    'hkcmd',
    'gameinputsvc',
    'gameinputredistservice',
    'winpty-agent',
    'vsce-sign',
    'rg',
    'ripgrep',

    // Linux Core, Init, Shells, Display Servers, Compositors & Desktop Daemons
    // Includes 15-char `/proc/<pid>/comm` truncations commonly returned by `ps`.
    'systemd',
    'init',
    'bash',
    'zsh',
    'fish',
    'sh',
    'dash',
    'awk',
    'sed',
    'grep',
    'sort',
    'cat',
    'ps',
    'xorg',
    'xwayland',
    'wayland',
    'kwin',
    'kwin_x11',
    'kwin_wayland',
    'plasmashell',
    'plasma',
    'startplasma-x11',
    'startplasma-wayland',
    'kded',
    'kded5',
    'kded6',
    'ksmserver',
    'kglobalacceld',
    'kaccess',
    'krunner',
    'kwalletd',
    'kwalletd5',
    'kwalletd6',
    'kactivitymanage',
    'kactivitymanagerd',
    'kscreen_backend',
    'ksystemstats',
    'kdeconnectd',
    'kalendarac',
    'baloorunner',
    'baloo_file',
    'org_kde_powerde',
    'polkit-kde-auth',
    'discovernotifie',
    'akonadiserver',
    'gnome-shell',
    'gnome-session',
    'gnome-keyring-d',
    'gnome-keyring-daemon',
    'gdm',
    'gdm3',
    'sddm',
    'sddm-helper',
    'lightdm',
    'mutter',
    'sway',
    'hyprland',
    'waybar',
    'rofi',
    'xfce4-session',
    'xfwm4',
    'xfdesktop',
    'cinnamon',
    'mate-session',
    'pipewire',
    'pipewire-pulse',
    'wireplumber',
    'pulseaudio',
    'alsa',
    'dbus',
    'dbus-daemon',
    'dbus-broker',
    'dconf',
    'dconf-service',
    'gvfsd',
    'gvfsd-fuse',
    'gvfsd-http',
    'gvfsd-metadata',
    'gvfsd-trash',
    'xdg-desktop-por',
    'xdg-desktop-portal',
    'xdg-document-po',
    'xdg-permission-',
    'at-spi-bus-laun',
    'at-spi-bus-launcher',
    'at-spi2-registr',
    'at-spi2-registryd',
    'ibus-daemon',
    'fcitx',
    'fcitx5',
    'polkitd',
    'accounts-daemon',
    'avahi-daemon',
    'bluetoothd',
    'obexd',
    'boltd',
    'cupsd',
    'cups-browsed',
    'networkmanager',
    'nm-applet',
    'nm-openvpn-serv',
    'wpa_supplicant',
    'modemmanager',
    'udisksd',
    'upowerd',
    'fwupd',
    'rtkit-daemon',
    'earlyoom',
    'smartd',
    'cron',
    'anacron',
    'rsyslogd',
    'syslog',
    'syslogd',
    'journald',
    'udevd',
    'snapd',
    'flatpak',
    'packagekitd',
    'dockerd',
    'containerd',
    'virtlockd',
    'virtlogd',
    'libvirtd',
    'pcscd',
    'switcheroo-cont',
    'power-profiles-',
    'low-memory-moni',
    'iio-sensor-prox',
    'goa-daemon',
    'goa-identity-se',
    'gcr-ssh-agent',
    'gmenudbusmenupr',
    'xembedsniproxy',
    'xsettingsd',
    'ssh-agent',
    'gpg-agent',
    'mpris-proxy',
    'mount.ntfs-3g',
    'fusermount',
    'fusermount3',
    'fluidsynth',
    'nmbd',
    'smbd',
    'winbindd',
    'wb-idmap',
    'mainthread',
    '(sd-pam)',
    'sd-pam',
    'copilot-runtime',
    'antigravity-ide',
    'agent',
    'agy',
    'pet',
    'chrome-devtools',
    'chrome_crashpad',
    'msedge_crashpad',
    'crashpad_handler',
    'chrome-sandbox',
    'nacl_helper',
    'zygote',
    'forkserver',
    'qtwebengineproc',
    'web content',
    'isolated web co',
    'rdd process',
    'socket process',
    'utility process',
    'gpu process',
    'privileged cont',
    'wb[notebook]',
    'ls',
    'cp',
    'mv',
    'rm',
    'mkdir',
    'rmdir',
    'touch',
    'chmod',
    'chown',
    'ln',
    'readlink',
    'dirname',
    'basename',
    'head',
    'tail',
    'tee',
    'xargs',
    'find',
    'which',
    'whereis',
    'id',
    'whoami',
    'uname',
    'env',
    'printenv',
    'sleep',
    'true',
    'false',
    'test',
    'expr',
    'wc',
    'cut',
    'tr',
    'uniq',
    'diff',
    'patch',
    'tar',
    'gzip',
    'gunzip',
    'bzip2',
    'xz',
    'zip',
    'unzip',
    'curl',
    'wget',
    'jq',
    'fd',
    'fzf',
    'bat',
    'make',
    'cmake',
    'ninja',
    'gcc',
    'g++',
    'clang',
    'clang++',
    'ld',
    'ar',
    'strip',
    'pkg-config',
    'meson',
    'cargo',
    'rustc',
    'go',
    'java',
    'javac',
    'gradle',
    'gradlew',
    'mvn',
    'pip',
    'pip3',
    'uv',
    'yarn',
    'pnpm',
    'bun',
    'deno',
    'tsc',
    'vite',
    'webpack',
    'klauncher',
    'kconf_update',
    'kbuildsycoca5',
    'kbuildsycoca6',
    'kioworker',
    'kioslave',
    'kioslave5',
    'orca',
    'seahorse',
    'pinentry',
    'geoclue',
    'xdg-user-dirs',
    'dbus-launch',
    'dbus-send',
    'ssh',
    'scp',
    'gpg',
    'servicehub',
    'perfwatson2',
    'vcpkgsrv',
    'scriptedsandbox64',
    'msvsmon',
    'msbuild',
    'vbcscompiler',
    'mspdbsrv',
    'testhost',
    'officeclicktorun',
    'msoia',
    'appvshnotify',
    'onedrive.standaloneupdater',
    'googleupdate',
    'googlecrashhandler',
    'googlecrashhandler64',
    'microsoftedgeupdate',
    'edgeupdate',
    'mozilla_maintenance_service',
    'maintenanceservice',
    'software_reporter_tool',
    'chrmstp',
    'crashhandler',
    'crashhandler64',
    'breakpad',
    'comppkgsrv',
    'credentialuibroker',
    'pickerhost',
    'wwahost',
    'mobsync',
    'pacjsworker',
    'prevhost',
    'sdiagnhost',
    'consent',
    'slui',
    'sppsvc',
    'regsvr32',
    'rundll32',
    'net',
    'net1',
    'arp',
    'ipconfig',
    'ping',
    'tracert',
    'nslookup',
    'tasklist',
    'taskkill',
    'wmic',
    'wevtutil',
    'bcdedit',
    'timeout',
    'where',
    'hostname',
    'attrib',
    'xcopy',
    'robocopy',
    'icacls',
    'takeown',
    'findstr',
    'more',
    'clip',
    'certutil',

    // macOS Core & System Daemons
    'dock',
    'finder',
    'launchd',
    'windowserver',
    'loginwindow',
    'spotlight',
    'mds',
    'mds_stores',
    'cfprefsd',
    'distnoted',
    'notifyd',
    'trustd',
    'securityd',
    'coreaudiod',
    'airportd',
    'controlcenter',
    'notificationcenter',
    'systemuiserver',
    'uiserver',
  };

  /// Patterns matching OS background utilities, kernel threads, updaters,
  /// installers, crash reporters, browser/IDE micro-processes, and desktop session daemons.
  static final RegExp _utilityAndNoisePattern = RegExp(
    r'uninstall|setup|installer|unins000|crashpad|crashhandler|crash-reporter|breakpad|elevate|vcredist|winpty|esbuild|tsgo|rcedit|compil32|iscc|islzma|iediag|msoadfsb|msoasb|msoxmled|wabmig|pad\.|storestub|framework|redist|vc_redist|subagent|driver|ripgrep|^rg$|^systemd-|^gvfs|^xdg-|^gsd-|^at-spi|^ibus-|^fcitx|^akonadi|^evolution-|^kworker|^ksoftirqd|^cpuhp/|^card\d+-|^migration/|^rcu_|^irq/|^smbd-|^org\.freedesktop\.|^dart:|^npm(\s|$)|^node(\s|$)|^python\d*(\s|$)|^pool-|^kio_|^kioworker|^kioslave|^kconf_|^kbuildsycoca|^tracker-|^localsearch|^tinysparql|^pinentry|^p11-kit|^servicehub\.|^chrome-devtools|webview|telemetry|^\(.*\)$|\[.*\]$|^isolated web|^web content$|^socket process$|^utility process$|^gpu process$|^rdd process$|^privileged cont|-daemon$|-helper$|helper$|broker$|worker$|service$|^update$|updater$',
    caseSensitive: false,
  );

  /// Extracts a normalized executable/process identifier for comparison:
  /// strips file path directories when [raw] is a path, lowercases, and drops `.exe`.
  /// Preserves slash-containing Linux `comm` names such as `kworker/u16:2` or `cpuhp/0`.
  static String normalizeName(String raw) {
    var trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return '';

    final looksLikePath = trimmed.startsWith('/') ||
        trimmed.startsWith('~/') ||
        trimmed.startsWith('./') ||
        trimmed.contains(r'\') ||
        RegExp(r'^[a-z]:[/\\]').hasMatch(trimmed);

    if (looksLikePath) {
      final slashIdx = trimmed.lastIndexOf('/');
      final backslashIdx = trimmed.lastIndexOf(r'\');
      final cut = slashIdx > backslashIdx ? slashIdx : backslashIdx;
      if (cut >= 0 && cut + 1 < trimmed.length) {
        trimmed = trimmed.substring(cut + 1);
      }
    }

    if (trimmed.endsWith('.exe')) {
      trimmed = trimmed.substring(0, trimmed.length - 4);
    }
    return trimmed.trim();
  }

  /// Formats an application identifier for display and platform rule storage.
  /// Only appends `.exe` on Windows (`isWindows == true`), keeping clean
  /// binary names on Linux and macOS.
  static String formatForPlatform(String raw, {bool? isWindows}) {
    var trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    final looksLikePath = trimmed.startsWith('/') ||
        trimmed.startsWith('~/') ||
        trimmed.startsWith('./') ||
        trimmed.contains(r'\') ||
        RegExp(r'^[a-z]:[/\\]').hasMatch(trimmed);
    if (looksLikePath) {
      final slashIdx = trimmed.lastIndexOf('/');
      final backslashIdx = trimmed.lastIndexOf(r'\');
      final cut = slashIdx > backslashIdx ? slashIdx : backslashIdx;
      if (cut >= 0 && cut + 1 < trimmed.length) {
        trimmed = trimmed.substring(cut + 1);
      }
    }
    final windowsTarget = isWindows ?? (!kIsWeb && Platform.isWindows);
    if (windowsTarget) {
      if (!trimmed.endsWith('.exe')) {
        return '$trimmed.exe';
      }
      return trimmed;
    }
    return trimmed;
  }

  /// Checks whether an executable path points inside protected OS directories.
  static bool isSystemPath(String? path) {
    if (path == null || path.trim().isEmpty) return false;
    final lower = path.trim().toLowerCase().replaceAll(r'\', '/');
    return lower.contains('/windows/system32/') ||
        lower.contains('/windows/syswow64/') ||
        lower.contains('/windows/servicing/') ||
        lower.contains('/windows/winsxs/') ||
        lower.contains('/windows/immersivecontrolpanel/') ||
        lower.startsWith('/sbin/') ||
        lower.startsWith('/usr/sbin/') ||
        lower.startsWith('/usr/libexec/') ||
        lower.startsWith('/usr/lib/systemd/') ||
        lower.startsWith('/system/library/');
  }

  /// Returns true if the process/application belongs to the operating system,
  /// hardware/session daemons, sensitive tools, or utility subprocesses.
  static bool isSystemOrUtility(
    String executableOrName, {
    String? path,
    String? displayName,
  }) {
    final rawLower = executableOrName.trim().toLowerCase();
    if (rawLower.isEmpty) return true;
    if (systemProtectedNames.contains(rawLower) ||
        _utilityAndNoisePattern.hasMatch(rawLower)) {
      return true;
    }

    final normalized = normalizeName(executableOrName);
    if (normalized.isEmpty) return true;
    if (systemProtectedNames.contains(normalized)) return true;
    if (_utilityAndNoisePattern.hasMatch(normalized)) return true;
    if (path != null && isSystemPath(path)) return true;

    if (displayName != null && displayName.trim().isNotEmpty) {
      final normDisplay = normalizeName(displayName);
      if (systemProtectedNames.contains(normDisplay) ||
          _utilityAndNoisePattern.hasMatch(normDisplay)) {
        return true;
      }
    }
    return false;
  }

  /// Updates the synchronous in-memory cache of user-ignored apps/utilities.
  static void setCachedUserIgnored(Iterable<String> entries) {
    _cachedUserIgnored
      ..clear()
      ..addAll(entries.map(normalizeName).where((e) => e.isNotEmpty));
  }

  /// Clears the in-memory ignored cache (intended for test isolation).
  static void clearCacheForTest() {
    _cachedUserIgnored.clear();
  }

  /// Loads user-ignored entries from SharedPreferences (`custom_whitelist`) and
  /// refreshes the synchronous cache.
  static Future<List<String>> loadUserIgnored() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = List<String>.from(prefs.getStringList(_keyCustomWhitelist) ?? []);
    setCachedUserIgnored(raw);
    return raw;
  }

  /// Returns the normalized set of currently cached user-ignored names.
  static Set<String> get cachedUserIgnored => Set<String>.unmodifiable(_cachedUserIgnored);

  /// Returns true if [executableOrName] matches an entry in [customIgnored]
  /// (or the cached user-ignored set if [customIgnored] is omitted).
  static bool isUserIgnored(
    String executableOrName, {
    Iterable<String>? customIgnored,
  }) {
    final normalized = normalizeName(executableOrName);
    if (normalized.isEmpty) return false;
    if (customIgnored != null) {
      for (final item in customIgnored) {
        if (normalizeName(item) == normalized) return true;
      }
      return false;
    }
    return _cachedUserIgnored.contains(normalized);
  }

  /// Combined check used across App Discovery, Process Blocker, and Usage
  /// Tracker: returns true when the app is either a protected system/utility
  /// component OR explicitly ignored/whitelisted by the user.
  static bool isProtectedOrIgnored(
    String executableOrName, {
    String? path,
    String? displayName,
    Iterable<String>? customIgnored,
  }) {
    if (isSystemOrUtility(executableOrName, path: path, displayName: displayName)) {
      return true;
    }
    return isUserIgnored(executableOrName, customIgnored: customIgnored);
  }

  /// Evaluates metadata from a Linux `.desktop` entry to determine whether it
  /// represents a hidden entry, non-application launcher, or OS settings/system
  /// utility that should be hidden from the App Selector and Usage Tracker.
  static bool shouldExcludeLinuxDesktopEntry({
    required String type,
    required bool noDisplay,
    required bool hidden,
    required String categoriesRaw,
    required String executable,
    String? execPath,
    String? displayName,
  }) {
    if (noDisplay || hidden) return true;
    if (type.isNotEmpty && type.toLowerCase() != 'application') return true;

    final cats = categoriesRaw
        .split(';')
        .map((c) => c.trim().toLowerCase())
        .where((c) => c.isNotEmpty)
        .toSet();

    // Exclude dedicated desktop environment settings/hardware panels
    if (cats.contains('x-gnome-settings-panel') ||
        cats.contains('x-kde-settings') ||
        cats.contains('desktopsettings') ||
        cats.contains('hardwaresettings') ||
        cats.contains('packagemanager')) {
      return true;
    }

    // Exclude entries whose only category is Settings/System/Core without a
    // user-facing category (e.g. Network, Office, Game, Development, AudioVideo).
    const userAppCategories = {
      'audiovideo',
      'audio',
      'video',
      'development',
      'education',
      'game',
      'graphics',
      'network',
      'office',
      'science',
    };
    final hasOnlySystemCats = (cats.contains('settings') || cats.contains('system')) &&
        cats.intersection(userAppCategories).isEmpty;
    if (hasOnlySystemCats) return true;

    return isSystemOrUtility(
      executable,
      path: execPath,
      displayName: displayName,
    );
  }
}
