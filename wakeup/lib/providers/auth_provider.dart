/// Auth providers — Riverpod providers for reactive auth state.
///
/// [authStateProvider]: Streams the current user (null = unauthenticated).
/// [authServiceProvider]: Provides access to sign-in / sign-up / sign-out actions.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakeup/models/app_user.dart';
import 'package:wakeup/services/auth_service.dart';

/// Provides the [AuthService] singleton for calling auth actions.
final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService();
});

/// Streams the currently authenticated user.
///
/// - Emits `null` when no user is signed in.
/// - Emits an [AppUser] when a user authenticates.
/// - Automatically updates on sign-in, sign-out, and token refresh.
final authStateProvider = StreamProvider<AppUser?>((ref) {
  final authService = ref.watch(authServiceProvider);
  return authService.authStateChanges;
});
