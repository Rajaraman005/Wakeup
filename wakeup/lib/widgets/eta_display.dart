/// EtaDisplay — Live ETA countdown card with glassmorphism.
library;

import 'package:flutter/material.dart';
import 'package:wakeup/theme/app_theme.dart';
import 'package:wakeup/widgets/glassmorphism_card.dart';

class EtaDisplay extends StatelessWidget {
  const EtaDisplay({
    super.key,
    required this.etaDisplay,
    required this.distanceDisplay,
    required this.speedKmh,
    required this.bufferMinutes,
    this.isOffline = false,
    this.minutesUntilAlarm,
    this.isDarkTheme = true,
  });

  final String etaDisplay;
  final String distanceDisplay;
  final double speedKmh;
  final int bufferMinutes;
  final bool isOffline;
  final int? minutesUntilAlarm;
  final bool isDarkTheme;

  @override
  Widget build(BuildContext context) {
    final textColor = isDarkTheme ? Colors.white : Colors.black;
    final mutedColor = isDarkTheme ? AppTheme.textMuted : Colors.black54;

    Widget content = Column(
      children: [
        // ETA
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.access_time_rounded,
              color: AppTheme.accentCyan,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'ETA',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: mutedColor,
                letterSpacing: 1.5,
              ),
            ),
            if (isOffline) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.warningYellow.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'OFFLINE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.warningYellow,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text(
          etaDisplay,
          style: TextStyle(
            fontSize: 36,
            fontWeight: FontWeight.w800,
            color: textColor,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 16),

        // Stats row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _StatItem(
              icon: Icons.straighten_rounded,
              label: 'Distance',
              value: distanceDisplay,
              isDarkTheme: isDarkTheme,
            ),
            Container(
              width: 1,
              height: 30,
              color: isDarkTheme ? Colors.white.withValues(alpha: 0.1) : Colors.black12,
            ),
            _StatItem(
              icon: Icons.speed_rounded,
              label: 'Speed',
              value: '${speedKmh.toStringAsFixed(0)} km/h',
              isDarkTheme: isDarkTheme,
            ),
            Container(
              width: 1,
              height: 30,
              color: isDarkTheme ? Colors.white.withValues(alpha: 0.1) : Colors.black12,
            ),
            _StatItem(
              icon: Icons.alarm_rounded,
              label: 'Alert in',
              value: minutesUntilAlarm != null
                  ? '$minutesUntilAlarm min'
                  : '--',
              valueColor: minutesUntilAlarm != null && minutesUntilAlarm! < 5
                  ? AppTheme.alarmRed
                  : null,
              isDarkTheme: isDarkTheme,
            ),
          ],
        ),
      ],
    );

    if (isDarkTheme) {
      return GlassmorphismCard(
        padding: const EdgeInsets.all(20),
        child: content,
      );
    } else {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: content,
      );
    }
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    required this.isDarkTheme,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final bool isDarkTheme;

  @override
  Widget build(BuildContext context) {
    final textColor = isDarkTheme ? Colors.white : Colors.black;
    final mutedColor = isDarkTheme ? AppTheme.textMuted : Colors.black54;

    return Column(
      children: [
        Icon(icon, color: mutedColor, size: 16),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: mutedColor,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: valueColor ?? textColor,
          ),
        ),
      ],
    );
  }
}
