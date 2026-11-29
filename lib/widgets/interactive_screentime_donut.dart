import 'dart:math';
import 'package:flutter/material.dart';

class DonutSliceData {
  final String id;
  final String label;
  final int seconds;
  final double ratio;
  final Color color;
  final IconData? icon;

  const DonutSliceData({
    required this.id,
    required this.label,
    required this.seconds,
    required this.ratio,
    required this.color,
    this.icon,
  });
}

class InteractiveScreenTimeDonut extends StatefulWidget {
  final String totalTimeFormatted;
  final int totalSeconds;
  final List<DonutSliceData> slices;
  final String? selectedId;
  final ValueChanged<String?>? onSelected;

  const InteractiveScreenTimeDonut({
    super.key,
    required this.totalTimeFormatted,
    required this.totalSeconds,
    required this.slices,
    this.selectedId,
    this.onSelected,
  });

  @override
  State<InteractiveScreenTimeDonut> createState() => _InteractiveScreenTimeDonutState();
}

class _InteractiveScreenTimeDonutState extends State<InteractiveScreenTimeDonut> {
  String? _hoveredId;

  String _formatSeconds(int seconds) {
    if (seconds <= 0) return '0m';
    final hours = seconds ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeId = _hoveredId ?? widget.selectedId;

    DonutSliceData? activeSlice;
    if (activeId != null) {
      for (final s in widget.slices) {
        if (s.id == activeId) {
          activeSlice = s;
          break;
        }
      }
    }

    final centerLabel = activeSlice?.label.toUpperCase() ?? 'SCREENTIME';
    final centerTime = activeSlice != null ? _formatSeconds(activeSlice.seconds) : widget.totalTimeFormatted;
    final centerSub = activeSlice != null ? '${(activeSlice.ratio * 100).toInt()}% of total' : '${widget.slices.length} Tracked';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 220,
          height: 220,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Custom Painter for Interactive Donut
              MouseRegion(
                onHover: (event) {
                  const center = Offset(110, 110);
                  final dx = event.localPosition.dx - center.dx;
                  final dy = event.localPosition.dy - center.dy;
                  final dist = sqrt(dx * dx + dy * dy);

                  if (dist < 40 || dist > 105) {
                    if (_hoveredId != null) setState(() => _hoveredId = null);
                    return;
                  }

                  // Angle in radians from top (-pi/2)
                  var angle = atan2(dy, dx) + pi / 2;
                  if (angle < 0) angle += 2 * pi;

                  double currentOffset = 0;
                  String? hitId;

                  for (final slice in widget.slices) {
                    final sweep = slice.ratio * 2 * pi;
                    if (angle >= currentOffset && angle <= currentOffset + sweep) {
                      hitId = slice.id;
                      break;
                    }
                    currentOffset += sweep;
                  }

                  if (_hoveredId != hitId) {
                    setState(() => _hoveredId = hitId);
                  }
                },
                onExit: (_) {
                  if (_hoveredId != null) setState(() => _hoveredId = null);
                },
                child: GestureDetector(
                  onTap: () {
                    widget.onSelected?.call(activeId == widget.selectedId ? null : activeId);
                  },
                  child: CustomPaint(
                    size: const Size(220, 220),
                    painter: _DonutChartPainter(
                      slices: widget.slices,
                      activeId: activeId,
                      trackColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
              ),

              // Center Analytics Content
              IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        centerLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        centerTime,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : Colors.black87,
                          letterSpacing: -0.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        centerSub,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.primary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Interactive Legend Pills
        if (widget.slices.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: widget.slices.map((slice) {
              final isSelected = activeId == slice.id;
              return InkWell(
                onTap: () {
                  final newSel = widget.selectedId == slice.id ? null : slice.id;
                  widget.onSelected?.call(newSel);
                },
                borderRadius: BorderRadius.circular(999),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? theme.colorScheme.primary.withValues(alpha: 0.15)
                        : (isDark ? const Color(0xFF1E293B).withValues(alpha: 0.6) : Colors.grey.shade100),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: isSelected ? theme.colorScheme.primary : Colors.transparent,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: slice.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        slice.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _formatSeconds(slice.seconds),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _DonutChartPainter extends CustomPainter {
  final List<DonutSliceData> slices;
  final String? activeId;
  final Color trackColor;

  _DonutChartPainter({
    required this.slices,
    required this.activeId,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 16.0;
    final radius = (size.width - strokeWidth) / 2;

    // Draw background track ring
    final trackPaint = Paint()
      ..color = trackColor.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    if (slices.isEmpty) return;

    var startAngle = -pi / 2;
    const gapAngle = 0.05; // Gap between segments in radians

    for (final slice in slices) {
      final sweepAngle = max(0.02, slice.ratio * 2 * pi - (slices.length > 1 ? gapAngle : 0));
      final isActive = slice.id == activeId;

      final slicePaint = Paint()
        ..color = slice.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isActive ? strokeWidth + 6.0 : strokeWidth
        ..strokeCap = StrokeCap.round;

      if (isActive) {
        slicePaint.maskFilter = const MaskFilter.blur(BlurStyle.solid, 4.0);
      }

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        false,
        slicePaint,
      );

      startAngle += slice.ratio * 2 * pi;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    return oldDelegate.activeId != activeId || oldDelegate.slices != slices;
  }
}
