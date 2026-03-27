/// AuthGate — Reactive auth-aware root widget.
///
/// Watches [authStateProvider] and renders either:
/// - [LoginScreen] when the user is unauthenticated
/// - [HomeScreen] when authenticated
///
/// Handles loading and error states gracefully with
/// smooth cross-fade transitions between states.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakeup/config/supabase_config.dart';
import 'package:wakeup/providers/auth_provider.dart';
import 'package:wakeup/screens/auth/login_screen.dart';
import 'package:wakeup/screens/home_screen.dart';

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // If Supabase is not configured, skip auth entirely (dev mode)
    if (!SupabaseConfig.isConfigured) {
      return const HomeScreen();
    }

    final authState = ref.watch(authStateProvider);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: authState.when(
        data: (user) {
          if (user != null) {
            return const HomeScreen(key: ValueKey('home'));
          }
          return const LoginScreen(key: ValueKey('login'));
        },
        loading: () => const Scaffold(
          key: ValueKey('loading'),
          backgroundColor: Colors.white,
          body: Center(
            child: SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                color: Colors.black,
                strokeWidth: 2.5,
              ),
            ),
          ),
        ),
        error: (_, __) => const LoginScreen(key: ValueKey('login-error')),
      ),
    );
  }
}
