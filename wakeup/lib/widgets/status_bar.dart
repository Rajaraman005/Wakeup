/// StatusBar — Journey status indicator with animated dot.
library;

import 'package:flutter/material.dart';
import 'package:wakeup/models/journey.dart';
import 'package:wakeup/theme/app_theme.dart';

class StatusBar extends StatefulWidget {
  const StatusBar({
    super.key,
    required this.status,
    this.destinationName,
  });

  final JourneyStatus status;
  final String? destinationName;

  @override
  State<StatusBar> createState() => _StatusBarState();
}

class _StatusBarState extends State<StatusBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (color, icon, text) = _getStatusConfig();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Animated pulsing dot
          AnimatedBuilder(
            animation: _controller,
            builder: (_, __) {
              return Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(
                    alpha: 0.5 + (_controller.value * 0.5),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: _controller.value * 0.5),
                      blurRadius: 6,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 10),
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  (Color, IconData, String) _getStatusConfig() {
    return switch (widget.status) {
      JourneyStatus.idle => (
          AppTheme.textMuted,
          Icons.circle_outlined,
          'Ready to start',
        ),
      JourneyStatus.preparing => (
          AppTheme.accentBlue,
          Icons.route_rounded,
          'Calculating route...',
        ),
      JourneyStatus.tracking => (
          Colors.black,
          Icons.navigation_rounded,
          'Tracking → ${widget.destinationName ?? 'destination'}',
        ),
      JourneyStatus.approaching => (
          AppTheme.warningYellow,
          Icons.warning_amber_rounded,
          'Approaching destination!',
        ),
      JourneyStatus.alarming => (
          AppTheme.alarmRed,
          Icons.alarm_on_rounded,
          '🔔 WAKE UP!',
        ),
      JourneyStatus.arrived => (
          AppTheme.successGreen,
          Icons.check_circle_rounded,
          'Arrived at destination',
        ),
      JourneyStatus.cancelled => (
          AppTheme.textMuted,
          Icons.cancel_rounded,
          'Journey cancelled',
        ),
    };
  }
}
