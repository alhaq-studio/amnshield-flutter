import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../services/app_discovery_service.dart';
import '../../services/app_usage_service.dart';
import '../../services/system_apps_filter.dart';
import '../../widgets/app_icon_widget.dart';
import '../../widgets/interactive_screentime_donut.dart';

class UsageTabWidget extends StatefulWidget {
  final bool isUsageTrackerEnabled;
  final ValueChanged<bool> onToggleUsageTracker;

  const UsageTabWidget({
    super.key,
    required this.isUsageTrackerEnabled,
    required this.onToggleUsageTracker,
  });

  @override
  State<UsageTabWidget> createState() => _UsageTabWidgetState();
}

class _UsageTabWidgetState extends State<UsageTabWidget> with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  String _searchFilter = '';
  String? _selectedAppExe;
  UsageTimeframe _selectedTimeframe = UsageTimeframe.daily;
  DateTimeRange? _customDateRange;
  late TabController _subTabController;

  @override
  void initState() {
    super.initState();
    _subTabController = TabController(length: 2, vsync: this);
    _searchController.addListener(() {
      setState(() {
        _searchFilter = _searchController.text.trim().toLowerCase();
      });
    });
    AppUsageService.usageUpdateNotifier.addListener(_onUsageUpdated);
    SystemAppsFilter.ignoredListNotifier.addListener(_onUsageUpdated);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _subTabController.dispose();
    AppUsageService.usageUpdateNotifier.removeListener(_onUsageUpdated);
    SystemAppsFilter.ignoredListNotifier.removeListener(_onUsageUpdated);
    super.dispose();
  }

  void _onUsageUpdated() {
    if (mounted) setState(() {});
  }

  String _formatSeconds(int seconds) {
    if (seconds <= 0) return '0m';
    final hours = seconds ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }

  String _formatDateShort(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[d.month - 1]} ${d.day}';
  }

  String get _timeframeSubtitle {
    switch (_selectedTimeframe) {
      case UsageTimeframe.daily:
        return 'today';
      case UsageTimeframe.weekly:
        return 'last 7 days';
      case UsageTimeframe.monthly:
        return 'last 30 days';
      case UsageTimeframe.custom:
        if (_customDateRange == null) return 'custom range';
        return '${_formatDateShort(_customDateRange!.start)} - ${_formatDateShort(_customDateRange!.end)}';
    }
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final initialRange = _customDateRange ??
        DateTimeRange(
          start: now.subtract(const Duration(days: 6)),
          end: now,
        );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: now,
      initialDateRange: initialRange,
      helpText: 'Select Usage Date Range',
    );
    if (picked != null && mounted) {
      setState(() {
        _customDateRange = picked;
        _selectedTimeframe = UsageTimeframe.custom;
        _selectedAppExe = null;
      });
    }
  }

  Future<void> _showSetLimitDialog(String appExe) async {
    final TextEditingController customController = TextEditingController(text: '60');

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  const Icon(Icons.alarm_add, color: Colors.orange),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Set Daily Limit for $appExe', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'When daily screen time exceeds this limit, AmniShield will automatically block and close the app for the rest of the day.',
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [15, 30, 45, 60, 90, 120, 180].map((mins) {
                      return ActionChip(
                        label: Text('${mins}m'),
                        onPressed: () {
                          setDialogState(() {
                            customController.text = '$mins';
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: customController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Custom Limit (Minutes per day)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () async {
                    await AppUsageService.removeAppLimit(appExe);
                    if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                  },
                  child: const Text('Remove Limit', style: TextStyle(color: Colors.red)),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final mins = int.tryParse(customController.text.trim()) ?? 0;
                    if (mins > 0) {
                      await AppUsageService.setAppLimit(appExe, mins);
                    }
                    if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Save Limit'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _ignoreAppFromUsage(String executable) async {
    await AppUsageService.ignoreApp(executable, purgeExisting: true);
    if (!mounted) return;
    if (_selectedAppExe != null &&
        SystemAppsFilter.normalizeName(_selectedAppExe!) == SystemAppsFilter.normalizeName(executable)) {
      setState(() => _selectedAppExe = null);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Ignored "$executable" from usage stats and blocking.'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            AppUsageService.unignoreApp(executable);
          },
        ),
      ),
    );
  }

  Future<void> _showManageIgnoredDialog() async {
    final initialIgnored = await AppUsageService.getIgnoredApps();
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (_) => _ManageIgnoredDialog(initialIgnored: initialIgnored),
    );
  }

  Future<void> _showAppSelectorForLimit() async {
    final installed = await AppDiscoveryService.getInstalledApps();
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) {
        String filter = '';
        return StatefulBuilder(
          builder: (context, setModalState) {
            final filtered = installed.where((item) {
              if (filter.isEmpty) return true;
              return item.name.toLowerCase().contains(filter) ||
                  item.executable.toLowerCase().contains(filter);
            }).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Text('Select Application for Time Limit', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              content: SizedBox(
                width: 500,
                height: 400,
                child: Column(
                  children: [
                    TextField(
                      decoration: InputDecoration(
                        hintText: 'Search installed applications...',
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onChanged: (val) {
                        setModalState(() {
                          filter = val.trim().toLowerCase();
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          return ListTile(
                            leading: AppIconWidget(
                              executable: item.executable,
                              displayName: item.name,
                              path: item.path,
                            ),
                            title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(item.executable, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                            trailing: ElevatedButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                                _showSetLimitDialog(item.executable);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Theme.of(context).colorScheme.primary,
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Set Limit'),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final usageList = AppUsageService.getUsageForTimeframe(
      _selectedTimeframe,
      customRange: _customDateRange,
    );
    final webStats = AppUsageService.getWebUsageForTimeframe(
      _selectedTimeframe,
      customRange: _customDateRange,
    );
    final periodLabel = _timeframeSubtitle;

    int totalAppSeconds = 0;
    int totalWebSeconds = 0;
    int limitedAppsCount = 0;
    int exceededAppsCount = 0;

    for (final item in usageList) {
      totalAppSeconds += item.usedSeconds;
      if (item.limitMinutes > 0) limitedAppsCount++;
      if (item.isExceeded) exceededAppsCount++;
    }
    for (final w in webStats) {
      totalWebSeconds += w.usedSeconds;
    }

    final totalOverallSeconds = totalAppSeconds + totalWebSeconds;
    final donutSlices = <DonutSliceData>[];
    const colors = [
      Color(0xFF38BDF8),
      Color(0xFFFF7675),
      Color(0xFF34D399),
      Color(0xFFFBBF24),
      Color(0xFFC084FC),
      Color(0xFF818CF8),
    ];

    final sortedApps = List.of(usageList)..sort((a, b) => b.usedSeconds.compareTo(a.usedSeconds));
    final topApps = sortedApps.where((a) => a.usedSeconds > 0).take(4).toList();
    for (int i = 0; i < topApps.length; i++) {
      final app = topApps[i];
      if (totalOverallSeconds > 0) {
        donutSlices.add(DonutSliceData(
          id: app.executable,
          label: app.executable.replaceAll('.exe', ''),
          seconds: app.usedSeconds,
          ratio: (app.usedSeconds / totalOverallSeconds).clamp(0.01, 1.0),
          color: colors[i % colors.length],
        ));
      }
    }

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Master Switch Card — always fully visible and interactive
            Card(
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: widget.isUsageTrackerEnabled
                            ? Colors.purple.withValues(alpha: 0.12)
                            : Colors.grey.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.timer_outlined,
                        size: 32,
                        color: widget.isUsageTrackerEnabled ? Colors.purple : Colors.grey,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'App Usage Tracker & Time Limits Engine',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.isUsageTrackerEnabled
                                ? 'Monitoring active app screen time and enforcing daily usage time limits.'
                                : 'Usage tracking is paused. App limits will not be enforced.',
                            style: const TextStyle(color: Colors.grey, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: widget.isUsageTrackerEnabled,
                      activeThumbColor: theme.colorScheme.primary,
                      onChanged: widget.onToggleUsageTracker,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Everything below greyed out when tracker is off
            Opacity(
              opacity: widget.isUsageTrackerEnabled ? 1.0 : 0.45,
              child: AbsorbPointer(
                absorbing: !widget.isUsageTrackerEnabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Timeframe Filter Bar (Daily default, Weekly, Monthly, Custom)
                    Card(
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            SegmentedButton<UsageTimeframe>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(value: UsageTimeframe.daily, label: Text('Daily')),
                                ButtonSegment(value: UsageTimeframe.weekly, label: Text('Weekly')),
                                ButtonSegment(value: UsageTimeframe.monthly, label: Text('Monthly')),
                                ButtonSegment(value: UsageTimeframe.custom, label: Text('Custom')),
                              ],
                              selected: {_selectedTimeframe},
                              onSelectionChanged: (selection) {
                                final chosen = selection.first;
                                if (chosen == UsageTimeframe.custom) {
                                  _pickCustomDateRange();
                                } else {
                                  setState(() {
                                    _selectedTimeframe = chosen;
                                    _selectedAppExe = null;
                                  });
                                }
                              },
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_selectedTimeframe == UsageTimeframe.custom)
                                  OutlinedButton.icon(
                                    onPressed: _pickCustomDateRange,
                                    icon: const Icon(Icons.date_range, size: 16),
                                    label: Text(
                                      _customDateRange == null
                                          ? 'Pick Dates'
                                          : '${_formatDateShort(_customDateRange!.start)} - ${_formatDateShort(_customDateRange!.end)}',
                                    ),
                                  )
                                else
                                  Text(
                                    'Showing $periodLabel',
                                    style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.w500),
                                  ),
                                const SizedBox(width: 12),
                                OutlinedButton.icon(
                                  onPressed: _showManageIgnoredDialog,
                                  icon: const Icon(Icons.visibility_off_outlined, size: 16),
                                  label: Text(
                                    SystemAppsFilter.cachedUserIgnored.isEmpty
                                        ? 'Manage Ignored'
                                        : 'Ignored (${SystemAppsFilter.cachedUserIgnored.length})',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Interactive ScreenTime Donut Analytics Card
                    Card(
                      elevation: 2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24.0, horizontal: 20.0),
                        child: Center(
                          child: InteractiveScreenTimeDonut(
                            totalTimeFormatted: _formatSeconds(totalOverallSeconds),
                            totalSeconds: totalOverallSeconds,
                            slices: donutSlices,
                            selectedId: _selectedAppExe,
                            onSelected: (id) => setState(() => _selectedAppExe = id),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Daily Usage Overview Stats Row
                    Row(
                      children: [
                        Expanded(
                          child: _buildSummaryCard(
                            context,
                            title: 'App Screen Time',
                            value: _formatSeconds(totalAppSeconds),
                            subtitle: '${usageList.length} apps tracked ($periodLabel)',
                            icon: Icons.apps,
                            color: Colors.purple.shade700,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildSummaryCard(
                            context,
                            title: 'Web Browse Time',
                            value: _formatSeconds(totalWebSeconds),
                            subtitle: '${webStats.length} sites visited ($periodLabel)',
                            icon: Icons.language,
                            color: Colors.blue.shade700,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildSummaryCard(
                            context,
                            title: 'Limits Active',
                            value: '$limitedAppsCount / $exceededAppsCount',
                            subtitle: 'Active / Exceeded today',
                            icon: Icons.alarm,
                            color: exceededAppsCount > 0 ? Colors.red : Colors.orange.shade800,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 24),

                    // Sub TabBar: App Usage | Website Usage
                    Card(
                      elevation: 2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Column(
                        children: [
                          TabBar(
                            controller: _subTabController,
                            indicatorColor: theme.colorScheme.primary,
                            labelColor: theme.colorScheme.primary,
                            unselectedLabelColor: Colors.grey,
                            indicatorWeight: 3,
                            onTap: (_) => setState(() {}),
                            tabs: const [
                              Tab(icon: Icon(Icons.apps), text: 'App Screen Time'),
                              Tab(icon: Icon(Icons.language), text: 'Website Usage'),
                            ],
                          ),
                          const Divider(height: 1),
                          SizedBox(
                            height: _subTabController.index == 0
                                ? (usageList.isEmpty ? 200 : (usageList.length * 100.0).clamp(200, 600))
                                : (webStats.isEmpty ? 200 : (webStats.length * 80.0).clamp(200, 600)),
                            child: TabBarView(
                              controller: _subTabController,
                              children: [
                                // App Screen Time Tab
                                _buildAppUsageView(context, usageList, totalAppSeconds),
                                // Website Usage Tab
                                _buildWebUsageView(context, webStats, totalWebSeconds),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Add Limit Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _showAppSelectorForLimit,
                        icon: const Icon(Icons.add_alarm),
                        label: const Text('Add Custom App Time Limit'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAppUsageView(BuildContext context, List<AppUsageLimit> usageList, int totalSeconds) {
    final theme = Theme.of(context);
    final filteredList = usageList.where((item) {
      if (_searchFilter.isEmpty) return true;
      return item.executable.toLowerCase().contains(_searchFilter);
    }).toList();

    if (filteredList.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.hourglass_empty, size: 48, color: Colors.grey),
              SizedBox(height: 12),
              Text('No app usage recorded today yet.', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('Launch desktop apps to begin tracking.', style: TextStyle(color: Colors.grey, fontSize: 13)),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search bar
          if (usageList.length > 3)
            Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Search tracked apps (${usageList.length})...',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: filteredList.length,
              itemBuilder: (context, index) {
                final item = filteredList[index];
                final appName = item.executable.replaceAll('.exe', '');
                final fraction = totalSeconds > 0 ? item.usedSeconds / totalSeconds : 0.0;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10.0),
                  child: Row(
                    children: [
                      AppIconWidget(executable: item.executable, displayName: appName),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          item.executable,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (item.isExceeded)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.red,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: const Text('EXCEEDED', style: TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.bold)),
                                        )
                                      else if (item.limitMinutes > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: Colors.orange.withValues(alpha: 0.2),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text('${item.limitMinutes}m/day', style: const TextStyle(fontSize: 9, color: Colors.orange, fontWeight: FontWeight.bold)),
                                        ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    Text(
                                      _formatSeconds(item.usedSeconds),
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: theme.colorScheme.primary),
                                    ),
                                    Text(
                                      ' (${(fraction * 100).toStringAsFixed(0)}%)',
                                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: item.limitMinutes > 0 ? item.progress : fraction,
                                backgroundColor: Colors.grey.shade200,
                                color: item.isExceeded
                                    ? Colors.red
                                    : (item.limitMinutes > 0 && item.progress > 0.8
                                        ? Colors.orange
                                        : Colors.purple.shade400),
                                minHeight: 8,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.visibility_off_outlined, size: 18, color: Colors.grey),
                        tooltip: 'Ignore app (exclude from usage & blocking)',
                        onPressed: () => _ignoreAppFromUsage(item.executable),
                      ),
                      IconButton(
                        icon: Icon(item.limitMinutes > 0 ? Icons.edit : Icons.alarm_add, size: 18, color: Colors.grey),
                        tooltip: item.limitMinutes > 0 ? 'Edit Limit' : 'Set Limit',
                        onPressed: () => _showSetLimitDialog(item.executable),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWebUsageView(BuildContext context, List<WebUsageStat> webStats, int totalSeconds) {

    if (webStats.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.language, size: 48, color: Colors.grey),
              SizedBox(height: 12),
              Text('No web browsing data recorded today.', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('Website tracking updates from browser extension sync.', style: TextStyle(color: Colors.grey, fontSize: 13)),
            ],
          ),
        ),
      );
    }

    // Color palette for bar chart
    final barColors = [
      Colors.blue.shade600,
      Colors.teal.shade600,
      Colors.indigo.shade500,
      Colors.cyan.shade600,
      Colors.purple.shade400,
      Colors.green.shade600,
      Colors.orange.shade600,
      Colors.pink.shade400,
    ];

    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView.builder(
              itemCount: webStats.length,
              itemBuilder: (context, index) {
                final stat = webStats[index];
                final fraction = totalSeconds > 0 ? stat.usedSeconds / totalSeconds : 0.0;
                final barColor = barColors[index % barColors.length];

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12.0),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: barColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.language, color: barColor, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    stat.domain,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Row(
                                  children: [
                                    Text(
                                      _formatSeconds(stat.usedSeconds),
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: barColor),
                                    ),
                                    Text(
                                      ' (${(fraction * 100).toStringAsFixed(0)}%)',
                                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: fraction,
                                backgroundColor: Colors.grey.shade200,
                                color: barColor,
                                minHeight: 8,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(
    BuildContext context, {
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 28, color: color),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManageIgnoredDialog extends StatefulWidget {
  final List<String> initialIgnored;

  const _ManageIgnoredDialog({required this.initialIgnored});

  @override
  State<_ManageIgnoredDialog> createState() => _ManageIgnoredDialogState();
}

class _ManageIgnoredDialogState extends State<_ManageIgnoredDialog> with SingleTickerProviderStateMixin {
  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _pickerSearchController = TextEditingController();
  late TabController _tabController;

  late List<String> _ignored;
  List<AppItem> _runningApps = [];
  List<AppItem> _installedApps = [];
  bool _loadedRunning = false;
  bool _loadedInstalled = false;
  bool _loadingRunning = false;
  bool _loadingInstalled = false;
  String _pickerFilter = '';

  @override
  void initState() {
    super.initState();
    _ignored = List<String>.from(widget.initialIgnored);
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_onTabChanged);
    _pickerSearchController.addListener(() {
      if (mounted) {
        setState(() {
          _pickerFilter = _pickerSearchController.text.trim().toLowerCase();
        });
      }
    });
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _inputController.dispose();
    _pickerSearchController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    if (_tabController.index == 1 && !_loadedRunning && !_loadingRunning) {
      _loadRunningApps();
    } else if (_tabController.index == 2 && !_loadedInstalled && !_loadingInstalled) {
      _loadInstalledApps();
    }
  }

  Future<void> _loadRunningApps() async {
    setState(() => _loadingRunning = true);
    try {
      final list = await AppDiscoveryService.getRunningApps(includeUserIgnored: true);
      if (mounted) {
        setState(() {
          _runningApps = list;
          _loadedRunning = true;
          _loadingRunning = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingRunning = false);
    }
  }

  Future<void> _loadInstalledApps() async {
    setState(() => _loadingInstalled = true);
    try {
      final list = await AppDiscoveryService.getInstalledApps(includeUserIgnored: true);
      if (mounted) {
        setState(() {
          _installedApps = list;
          _loadedInstalled = true;
          _loadingInstalled = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingInstalled = false);
    }
  }

  bool _isItemIgnored(String executable) {
    final norm = SystemAppsFilter.normalizeName(executable);
    return _ignored.any((e) => SystemAppsFilter.normalizeName(e) == norm);
  }

  Future<void> _ignoreRaw(String raw) async {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    await AppUsageService.ignoreApp(clean, purgeExisting: true);
    final updated = await AppUsageService.getIgnoredApps();
    if (mounted) {
      setState(() => _ignored = updated);
    }
  }

  Future<void> _handleAdd() async {
    final raw = _inputController.text.trim();
    if (raw.isEmpty) return;
    await _ignoreRaw(raw);
    _inputController.clear();
  }

  Future<void> _handlePickFile() async {
    try {
      final isWindows = !kIsWeb && Platform.isWindows;
      final file = await FilePicker.pickFile(
        type: isWindows ? FileType.custom : FileType.any,
        allowedExtensions: isWindows ? ['exe'] : null,
        dialogTitle: 'Select Application Executable to Ignore',
      );
      if (file != null && file.name.isNotEmpty) {
        await _ignoreRaw(file.name);
      }
    } catch (e) {
      debugPrint('Error picking file to ignore: $e');
    }
  }

  Future<void> _handleRemove(String item) async {
    await AppUsageService.unignoreApp(item);
    final updated = await AppUsageService.getIgnoredApps();
    if (mounted) {
      setState(() => _ignored = updated);
    }
  }

  Widget _buildIgnoredListTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'OS system files, utilities, background daemons, and AmniShield processes are automatically hidden. Add or pick apps below to exclude them from Usage Tracking and protect them from blocking.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                decoration: InputDecoration(
                  hintText: 'e.g. ollama, docker, my_utility',
                  isDense: true,
                  prefixIcon: const Icon(Icons.add_circle_outline),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onSubmitted: (_) => _handleAdd(),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _handleAdd,
              child: const Text('Ignore'),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: _handlePickFile,
              icon: const Icon(Icons.folder_open, size: 16),
              label: Text((!kIsWeb && Platform.isWindows) ? 'Browse .exe' : 'Browse'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Ignored Items (${_ignored.length})',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _ignored.isEmpty
              ? const Center(
                  child: Text(
                    'No custom ignored apps yet. Switch tabs above to pick from Running or Installed apps.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                )
              : ListView.separated(
                  itemCount: _ignored.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final item = _ignored[idx];
                    return ListTile(
                      dense: true,
                      leading: AppIconWidget(
                        executable: item,
                        displayName: SystemAppsFilter.normalizeName(item),
                        isWhitelisted: true,
                        size: 28,
                      ),
                      title: Text(item, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: const Text(
                        'Excluded from usage tracking & blocker',
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      trailing: TextButton.icon(
                        icon: const Icon(Icons.restore, size: 16),
                        label: const Text('Restore'),
                        onPressed: () => _handleRemove(item),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAppPickerTab({
    required bool isLoading,
    required List<AppItem> items,
    required String emptyMessage,
    required VoidCallback onRefresh,
  }) {
    final filtered = _pickerFilter.isEmpty
        ? items
        : items.where((a) {
            return a.name.toLowerCase().contains(_pickerFilter) ||
                a.executable.toLowerCase().contains(_pickerFilter);
          }).toList();

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _pickerSearchController,
                decoration: InputDecoration(
                  hintText: 'Search applications...',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh list',
              onPressed: onRefresh,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: isLoading
              ? const Center(child: CircularProgressIndicator())
              : filtered.isEmpty
                  ? Center(child: Text(emptyMessage, style: const TextStyle(color: Colors.grey)))
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final app = filtered[idx];
                        final ignored = _isItemIgnored(app.executable);
                        return ListTile(
                          dense: true,
                          leading: AppIconWidget(
                            executable: app.executable,
                            displayName: app.name,
                            path: app.path,
                            isWhitelisted: ignored,
                            size: 32,
                          ),
                          title: Text(app.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            app.executable,
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          trailing: ignored
                              ? TextButton.icon(
                                  icon: const Icon(Icons.restore, size: 16),
                                  label: const Text('Restore'),
                                  onPressed: () => _handleRemove(app.executable),
                                )
                              : OutlinedButton.icon(
                                  icon: const Icon(Icons.visibility_off_outlined, size: 15),
                                  label: const Text('Ignore'),
                                  onPressed: () => _ignoreRaw(app.executable),
                                ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.visibility_off_outlined),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Manage Ignored Apps & Utilities',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TabBar(
            controller: _tabController,
            labelColor: Theme.of(context).colorScheme.primary,
            unselectedLabelColor: Colors.grey,
            indicatorColor: Theme.of(context).colorScheme.primary,
            tabs: [
              Tab(text: 'Ignored (${_ignored.length})'),
              Tab(text: _loadedRunning ? 'Pick Running (${_runningApps.length})' : 'Pick Running'),
              Tab(text: _loadedInstalled ? 'Pick Installed (${_installedApps.length})' : 'Pick Installed'),
            ],
          ),
        ],
      ),
      content: SizedBox(
        width: 580,
        height: 410,
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildIgnoredListTab(),
            _buildAppPickerTab(
              isLoading: _loadingRunning,
              items: _runningApps,
              emptyMessage: 'No active non-system apps found.',
              onRefresh: _loadRunningApps,
            ),
            _buildAppPickerTab(
              isLoading: _loadingInstalled,
              items: _installedApps,
              emptyMessage: 'No installed apps found.',
              onRefresh: _loadInstalledApps,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
