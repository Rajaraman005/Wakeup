/// AuthService — Enterprise-grade authentication layer.
///
/// Singleton service wrapping Supabase Auth with the app's
/// [Result] pattern for type-safe error handling.
///
/// Handles:
/// - Email/password sign-up with display name metadata
/// - Email/password sign-in
/// - Sign-out with local state cleanup
/// - Auth state stream for reactive UI
/// - Session persistence (handled by Supabase SDK)
library;

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakeup/config/supabase_config.dart';
import 'package:wakeup/core/app_error.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/models/app_user.dart';
import 'package:wakeup/services/resend_service.dart';

class AuthService {
  AuthService._internal();
  factory AuthService() => _instance;
  static final AuthService _instance = AuthService._internal();

  // ─── Client accessors ────────────────────────────────────────

  /// Returns `null` when Supabase is not configured (dev mode).
  GoTrueClient? get _auth =>
      SupabaseConfig.isConfigured ? SupabaseConfig.client.auth : null;

  // ─── Current user ────────────────────────────────────────────

  /// Returns the currently authenticated user, or `null`.
  AppUser? get currentUser {
    final supabaseUser = _auth?.currentUser;
    if (supabaseUser == null) return null;
    return AppUser.fromSupabaseUser(supabaseUser);
  }

  /// Whether the user is currently authenticated.
  bool get isAuthenticated => currentUser != null;

  // ─── Auth state stream ───────────────────────────────────────

  /// Stream of auth state changes, mapped to [AppUser?].
  ///
  /// Emits `null` on sign-out, an [AppUser] on sign-in.
  /// Automatically handles session refresh and token expiry.
  Stream<AppUser?> get authStateChanges {
    if (_auth == null) return Stream.value(null);

    return _auth!.onAuthStateChange.map((event) {
      final user = event.session?.user;
      if (user == null) return null;
      
      return AppUser.fromSupabaseUser(user);
    });
  }

  // ─── Sign Up ─────────────────────────────────────────────────

  /// Create a new account with email, password, and optional display name.
  ///
  /// Returns [Success<AppUser>] on success, [Failure] with mapped error.
  Future<Result<AppUser>> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    if (_auth == null) {
      return Failure(AppError.apiFailure('Supabase not configured'));
    }

    try {
      AppLogger.info('📝 Signing up: $email');

      final response = await _auth!.signUp(
        email: email.trim(),
        password: password,
        data: {
          if (displayName != null && displayName.trim().isNotEmpty)
            'display_name': displayName.trim(),
        },
      );

      final user = response.user;
      if (user == null) {
        return Failure(AppError.apiFailure(
          'Sign-up succeeded but no user returned. Check email confirmation settings.',
        ));
      }

      final appUser = AppUser.fromSupabaseUser(user);
      AppLogger.info('✅ Sign-up successful: ${appUser.displayLabel}');
      return Success(appUser);
    } on AuthException catch (e) {
      AppLogger.warning('Sign-up failed: ${e.message}');
      return Failure(_mapAuthError(e));
    } catch (e, st) {
      AppLogger.error('Sign-up unexpected error', error: e, stackTrace: st);
      return Failure(AppError.unknown('Sign-up failed: $e', st));
    }
  }

  // ─── Custom Signup OTP Flow ──────────────────────────────────

  /// Step 1: Request a 6-digit OTP for a new signup.
  /// Generates the OTP globally via Supabase RPC, keeping state in DB.
  Future<Result<void>> requestSignupOtp({
    required String email,
  }) async {
    if (!SupabaseConfig.isConfigured) {
      return Failure(AppError.apiFailure('Supabase not configured'));
    }

    try {
      AppLogger.info('📧 Requesting Signup OTP for: $email');

      final response = await SupabaseConfig.client.rpc(
        'generate_signup_otp',
        params: {'user_email': email.trim().toLowerCase()},
      );

      final data = response as Map<String, dynamic>;

      if (data['success'] != true) {
        final errorMsg = data['error'] as String? ?? 'Failed to generate OTP';
        AppLogger.warning('Signup OTP failed: $errorMsg');
        return Failure(AppError.apiFailure(errorMsg));
      }

      final otp = data['otp'] as String;

      final emailResult = await ResendService().sendSignupOtpEmail(
        toEmail: email.trim(),
        otpCode: otp,
      );

      if (emailResult is Failure) return emailResult;

      AppLogger.info('✅ Signup OTP sent to $email');
      return const Success(null);
    } catch (e, st) {
      AppLogger.error('Signup OTP request failed', error: e, stackTrace: st);
      return Failure(AppError.unknown('Failed to send OTP: $e', st));
    }
  }

  /// Step 2: Verify the 6-digit OTP for signup.
  /// Does NOT create the user; only verifies the code is valid.
  Future<Result<void>> verifySignupOtp({
    required String email,
    required String otp,
  }) async {
    if (!SupabaseConfig.isConfigured) {
      return Failure(AppError.apiFailure('Supabase not configured'));
    }

    try {
      AppLogger.info('🔑 Verifying Signup OTP for: $email');

      final response = await SupabaseConfig.client.rpc(
        'verify_signup_otp',
        params: {
          'user_email': email.trim().toLowerCase(),
          'user_otp': otp,
        },
      );

      final data = response as Map<String, dynamic>;

      if (data['success'] != true) {
        final errorMsg = data['error'] as String? ?? 'Verification failed';
        AppLogger.warning('Signup OTP verify failed: $errorMsg');
        return Failure(AppError.apiFailure(errorMsg));
      }

      AppLogger.info('✅ Signup OTP verified for $email');
      return const Success(null);
    } catch (e, st) {
      AppLogger.error('Signup OTP verify error', error: e, stackTrace: st);
      return Failure(AppError.unknown('Verification failed: $e', st));
    }
  }

  // ─── Sign In ─────────────────────────────────────────────────

  /// Authenticate with email and password.
  ///
  /// Returns [Success<AppUser>] on success, [Failure] with mapped error.
  Future<Result<AppUser>> signIn({
    required String email,
    required String password,
  }) async {
    if (_auth == null) {
      return Failure(AppError.apiFailure('Supabase not configured'));
    }

    try {
      AppLogger.info('🔐 Signing in: $email');

      final response = await _auth!.signInWithPassword(
        email: email.trim(),
        password: password,
      );

      final user = response.user;
      if (user == null) {
        return Failure(AppError.apiFailure('No user in auth response'));
      }

      final appUser = AppUser.fromSupabaseUser(user);
      AppLogger.info('✅ Sign-in successful: ${appUser.displayLabel}');
      return Success(appUser);
    } on AuthException catch (e) {
      AppLogger.warning('Sign-in failed: ${e.message}');
      return Failure(_mapAuthError(e));
    } catch (e, st) {
      AppLogger.error('Sign-in unexpected error', error: e, stackTrace: st);
      return Failure(AppError.unknown('Sign-in failed: $e', st));
    }
  }

  // ─── Sign Out ────────────────────────────────────────────────

  /// Sign out the current user. Clears all local session data.
  Future<Result<void>> signOut() async {
    if (_auth == null) {
      return Failure(AppError.apiFailure('Supabase not configured'));
    }

    try {
      AppLogger.info('🚪 Signing out');
      await _auth!.signOut();
      AppLogger.info('✅ Sign-out successful');
      return const Success(null);
    } on AuthException catch (e) {
      AppLogger.warning('Sign-out failed: ${e.message}');
      return Failure(_mapAuthError(e));
    } catch (e, st) {
      AppLogger.error('Sign-out unexpected error', error: e, stackTrace: st);
      return Failure(AppError.unknown('Sign-out failed: $e', st));
    }
  }

  // ─── OTP Password Reset ───────────────────────────────────────

  /// Step 1: Generate a 6-digit OTP and send it via Resend email.
  ///
  /// Calls the `generate_password_reset_otp` Supabase RPC function,
  /// which generates and stores a bcrypt-hashed OTP server-side,
  /// then sends the plaintext OTP via [ResendService].
  Future<Result<void>> requestPasswordResetOtp({
    required String email,
  }) async {
    if (!SupabaseConfig.isConfigured) {
      return Failure(AppError.apiFailure('Supabase not configured'));
    }

    try {
      AppLogger.info('📧 Requesting OTP for: $email');

      // 1. Call Supabase RPC to generate OTP
      final response = await SupabaseConfig.client.rpc(
        'generate_password_reset_otp',
        params: {'user_email': email.trim().toLowerCase()},
      );

      final data = response as Map<String, dynamic>;

      if (data['success'] != true) {
        final errorMsg = data['error'] as String? ?? 'Failed to generate OTP';
        AppLogger.warning('OTP generation failed: $errorMsg');
        return Failure(AppError.apiFailure(errorMsg));
      }

      final otp = data['otp'] as String;

      // 2. Send OTP via Resend email
      final emailResult = await ResendService().sendOtpEmail(
        toEmail: email.trim(),
        otpCode: otp,
      );

      if (emailResult is Failure) {
        AppLogger.warning('OTP email send failed');
        return emailResult;
      }

      AppLogger.info('✅ OTP sent successfully to $email');
      return const Success(null);
    } catch (e, st) {
      AppLogger.error('OTP request failed', error: e, stackTrace: st);
      return Failure(AppError.unknown('Failed to send OTP: $e', st));
    }
  }

  /// Step 2: Verify the OTP and reset the password.
  ///
  /// Calls the `verify_otp_and_reset_password` Supabase RPC function,
  /// which verifies the OTP against the stored bcrypt hash and
  /// updates the user's password in auth.users.
  Future<Result<void>> verifyOtpAndResetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    if (!SupabaseConfig.isConfigured) {
      return Failure(AppError.apiFailure('Supabase not configured'));
    }

    try {
      AppLogger.info('🔑 Verifying OTP and resetting password for: $email');

      final response = await SupabaseConfig.client.rpc(
        'verify_otp_and_reset_password',
        params: {
          'user_email': email.trim().toLowerCase(),
          'user_otp': otp,
          'new_password': newPassword,
        },
      );

      final data = response as Map<String, dynamic>;

      if (data['success'] != true) {
        final errorMsg = data['error'] as String? ?? 'Password reset failed';
        AppLogger.warning('Password reset failed: $errorMsg');
        return Failure(AppError.apiFailure(errorMsg));
      }

      AppLogger.info('✅ Password reset successful for $email');
      return const Success(null);
    } catch (e, st) {
      AppLogger.error('Password reset error', error: e, stackTrace: st);
      return Failure(AppError.unknown('Password reset failed: $e', st));
    }
  }

  // ─── Error mapping ──────────────────────────────────────────

  /// Maps Supabase [AuthException] to our domain [AppError] with
  /// user-friendly messages.
  AppError _mapAuthError(AuthException e) {
    final msg = e.message.toLowerCase();

    // Invalid credentials
    if (msg.contains('invalid login') || msg.contains('invalid_credentials')) {
      return AppError.apiFailure('Invalid email or password');
    }

    // User already exists
    if (msg.contains('already registered') || msg.contains('user_already_exists')) {
      return AppError.apiFailure('An account with this email already exists');
    }

    // Weak password
    if (msg.contains('password') && (msg.contains('short') || msg.contains('weak'))) {
      return AppError.apiFailure('Password is too weak. Use at least 6 characters');
    }

    // Rate limited
    if (msg.contains('rate') || msg.contains('too many')) {
      return AppError.apiFailure('Too many attempts. Please wait and try again');
    }

    // Email not confirmed
    if (msg.contains('email not confirmed') || msg.contains('not confirmed')) {
      return AppError.apiFailure('Please confirm your email before signing in');
    }

    // Network / generic
    if (msg.contains('network') || msg.contains('socket') || msg.contains('timeout')) {
      return AppError.apiFailure('Network error. Check your internet connection');
    }

    // Fallback
    return AppError.apiFailure(e.message);
  }
}
