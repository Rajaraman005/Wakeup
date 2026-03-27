/// Error state widgets — Graceful UI for all failure scenarios.
library;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakeup/theme/app_theme.dart';
import 'package:wakeup/widgets/glassmorphism_card.dart';

/// No GPS signal state.
class NoGpsWidget extends StatelessWidget {
  const NoGpsWidget({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return _ErrorCard(
      icon: Icons.location_off_rounded,
      iconColor: AppTheme.alarmOrange,
      title: 'GPS Not Available',
      message: 'Please enable location services to start tracking.',
      actionLabel: 'Enable GPS',
      onAction: onRetry,
    );
  }
}

/// No internet connection state.
class NoInternetWidget extends StatelessWidget {
  const NoInternetWidget({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return _ErrorCard(
      icon: Icons.wifi_off_rounded,
      iconColor: AppTheme.warningYellow,
      title: 'No Internet',
      message: 'Using cached route for tracking. ETA may be less accurate.',
      actionLabel: 'Retry',
      onAction: onRetry,
      isWarning: true,
    );
  }
}

/// Location permission denied state.
class PermissionDeniedWidget extends StatelessWidget {
  const PermissionDeniedWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return _ErrorCard(
      icon: Icons.lock_rounded,
      iconColor: AppTheme.alarmRed,
      title: 'Permission Required',
      message: 'Location access is needed to track your journey and trigger alarms.',
      actionLabel: 'Open Settings',
      onAction: () => openAppSettings(),
    );
  }
}

/// Loading state with shimmer.
class LoadingWidget extends StatelessWidget {
  const LoadingWidget({super.key, this.message = 'Loading...'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return GlassmorphismCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(
              color: AppTheme.accentBlue,
              strokeWidth: 3,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Internal shared error card widget.
class _ErrorCard extends StatelessWidget {
  const _ErrorCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.isWarning = false,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    return GlassmorphismCard(
      borderColor: iconColor.withValues(alpha: 0.3),
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 28),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 14,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 20),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                backgroundColor: iconColor.withValues(alpha: 0.15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                actionLabel!,
                style: TextStyle(
                  color: iconColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
