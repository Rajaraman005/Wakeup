/// ForgotPasswordSheet — Premium multi-step OTP password reset.
///
/// Three animated steps:
/// 1. Email input → sends 6-digit OTP via Resend
/// 2. OTP verification (custom pin input)
/// 3. New password + confirm → resets password
///
/// Uses Supabase RPC functions for secure server-side OTP
/// generation and password reset.
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:wakeup/core/result.dart';
import 'package:wakeup/providers/auth_provider.dart';
import 'package:wakeup/widgets/auth/auth_button.dart';
import 'package:wakeup/widgets/auth/auth_text_field.dart';
import 'package:wakeup/widgets/auth/otp_input_field.dart';
import 'package:wakeup/widgets/app_toast.dart';

enum _ResetStep { email, otp, newPassword }

class ForgotPasswordSheet extends ConsumerStatefulWidget {
  const ForgotPasswordSheet({super.key});

  @override
  ConsumerState<ForgotPasswordSheet> createState() =>
      _ForgotPasswordSheetState();

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const ForgotPasswordSheet(),
    );
  }
}

class _ForgotPasswordSheetState extends ConsumerState<ForgotPasswordSheet>
    with SingleTickerProviderStateMixin {
  // ── Controllers ──
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _otpKey = GlobalKey<OtpInputFieldState>();
  final _formKey = GlobalKey<FormState>();

  // ── State ──
  _ResetStep _currentStep = _ResetStep.email;
  bool _isLoading = false;
  String _email = '';
  String _otpCode = '';
  int _resendCooldown = 0;
  Timer? _cooldownTimer;

  // ── Animation ──
  late final AnimationController _stepAnimController;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _stepAnimController = AnimationController(
      duration: const Duration(milliseconds: 350),
      vsync: this,
    );
    _fadeAnim = CurvedAnimation(
      parent: _stepAnimController,
      curve: Curves.easeOut,
    );
    _slideAnim = Tween<Offset>(
      begin: const Offset(0.08, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _stepAnimController,
      curve: Curves.easeOutCubic,
    ));
    _stepAnimController.forward();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _stepAnimController.dispose();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  // ── Step transition ──
  void _goToStep(_ResetStep step) {
    _stepAnimController.reset();
    setState(() => _currentStep = step);
    _stepAnimController.forward();
  }

  // ── Cooldown timer for resend ──
  void _startResendCooldown() {
    _resendCooldown = 60;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _resendCooldown--;
        if (_resendCooldown <= 0) timer.cancel();
      });
    });
  }

  // ── Validators ──
  String? _validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) return 'Email is required';
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(value.trim())) return 'Enter a valid email';
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) return 'Password is required';
    if (value.length < 6) return 'At least 6 characters';
    return null;
  }

  String? _validateConfirmPassword(String? value) {
    if (value == null || value.isEmpty) return 'Please confirm your password';
    if (value != _passwordController.text) return 'Passwords do not match';
    return null;
  }

  // ══════════════════════════════════════════════════════════════════
  // Step 1: Send OTP
  // ══════════════════════════════════════════════════════════════════
  Future<void> _handleSendOtp() async {
    final emailError = _validateEmail(_emailController.text);
    if (emailError != null) {
      _formKey.currentState?.validate();
      return;
    }

    setState(() => _isLoading = true);
    _email = _emailController.text.trim();

    final authService = ref.read(authServiceProvider);
    final result = await authService.requestPasswordResetOtp(email: _email);

    if (!mounted) return;
    setState(() => _isLoading = false);

    switch (result) {
      case Success():
        _startResendCooldown();
        _goToStep(_ResetStep.otp);
      case Failure(:final error):
        _showError(error.message);
    }
  }

  // ══════════════════════════════════════════════════════════════════
  // Step 2: Verify OTP
  // ══════════════════════════════════════════════════════════════════
  void _onOtpCompleted(String code) {
    _otpCode = code;
    // Auto-advance to password step when 6 digits entered
    _goToStep(_ResetStep.newPassword);
  }

  Future<void> _handleResendOtp() async {
    if (_resendCooldown > 0) return;

    setState(() => _isLoading = true);

    final authService = ref.read(authServiceProvider);
    final result = await authService.requestPasswordResetOtp(email: _email);

    if (!mounted) return;
    setState(() => _isLoading = false);

    switch (result) {
      case Success():
        _startResendCooldown();
        _otpKey.currentState?.clear();
        _showSuccess('New OTP sent to $_email');
      case Failure(:final error):
        _showError(error.message);
    }
  }

  // ══════════════════════════════════════════════════════════════════
  // Step 3: Reset Password
  // ══════════════════════════════════════════════════════════════════
  Future<void> _handleResetPassword() async {
    final pwError = _validatePassword(_passwordController.text);
    final confirmError =
        _validateConfirmPassword(_confirmPasswordController.text);

    if (pwError != null || confirmError != null) {
      _formKey.currentState?.validate();
      return;
    }

    setState(() => _isLoading = true);

    final authService = ref.read(authServiceProvider);
    final result = await authService.verifyOtpAndResetPassword(
      email: _email,
      otp: _otpCode,
      newPassword: _passwordController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    switch (result) {
      case Success():
        Navigator.of(context).pop();
        _showSuccess('Password reset successful! You can now sign in.');
      case Failure(:final error):
        _showError(error.message);
    }
  }

  // ── Snackbars ──
  void _showError(String message) {
    AppToast.show(context, message, isError: true);
  }

  void _showSuccess(String message) {
    AppToast.show(context, message, isError: false);
  }

  // ══════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(28, 8, 28, bottomInset + 40),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Form(
        key: _formKey,
        child: FadeTransition(
          opacity: _fadeAnim,
          child: SlideTransition(
            position: _slideAnim,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Handle bar ──
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // ── Back button (steps 2 & 3) ──
                if (_currentStep != _ResetStep.email) ...[
                  GestureDetector(
                    onTap: () {
                      if (_currentStep == _ResetStep.newPassword) {
                        _goToStep(_ResetStep.otp);
                      } else {
                        _goToStep(_ResetStep.email);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.arrow_back_rounded,
                              size: 18,
                              color: Colors.black.withValues(alpha: 0.5)),
                          const SizedBox(width: 6),
                          Text(
                            'Back',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Colors.black.withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // ── Step content ──
                ..._buildStepContent(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStepContent() {
    switch (_currentStep) {
      case _ResetStep.email:
        return _buildEmailStep();
      case _ResetStep.otp:
        return _buildOtpStep();
      case _ResetStep.newPassword:
        return _buildPasswordStep();
    }
  }

  // ── Step 1: Email ──
  List<Widget> _buildEmailStep() {
    return [
      Text(
        'Reset Password',
        style: GoogleFonts.inter(
          fontSize: 24,
          fontWeight: FontWeight.w900,
          color: Colors.black,
          letterSpacing: -0.8,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Enter the email associated with your account. We\'ll send you a 6-digit verification code.',
        style: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.black.withValues(alpha: 0.5),
          height: 1.5,
        ),
      ),
      const SizedBox(height: 28),
      AuthTextField(
        controller: _emailController,
        label: 'Email',
        hint: 'you@example.com',
        prefixIcon: Icons.mail_outline_rounded,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.email],
        validator: _validateEmail,
        enabled: !_isLoading,
      ),
      const SizedBox(height: 28),
      AuthButton(
        label: 'SEND OTP',
        onPressed: _handleSendOtp,
        isLoading: _isLoading,
        enabled: !_isLoading,
      ),
    ];
  }

  // ── Step 2: OTP ──
  List<Widget> _buildOtpStep() {
    return [
      Center(
        child: Column(
          children: [
            Text(
              'Verify Code',
              style: GoogleFonts.inter(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: Colors.black,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Enter the 6-digit code sent to',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.5),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _email,
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Colors.black,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 32),
      OtpInputField(
        key: _otpKey,
        onCompleted: _onOtpCompleted,
        enabled: !_isLoading,
      ),
      const SizedBox(height: 24),

      // Resend link with cooldown
      Center(
        child: GestureDetector(
          onTap: _resendCooldown > 0 || _isLoading ? null : _handleResendOtp,
          child: Text.rich(
            TextSpan(
              text: 'Didn\'t receive the code? ',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.4),
              ),
              children: [
                TextSpan(
                  text: _resendCooldown > 0
                      ? 'Resend in ${_resendCooldown}s'
                      : 'Resend',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _resendCooldown > 0
                        ? Colors.black.withValues(alpha: 0.3)
                        : Colors.black.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  // ── Step 3: New Password ──
  List<Widget> _buildPasswordStep() {
    return [
      Text(
        'New Password',
        style: GoogleFonts.inter(
          fontSize: 24,
          fontWeight: FontWeight.w900,
          color: Colors.black,
          letterSpacing: -0.8,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Create a strong new password for your account.',
        style: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Colors.black.withValues(alpha: 0.5),
          height: 1.5,
        ),
      ),
      const SizedBox(height: 28),
      AuthTextField(
        controller: _passwordController,
        label: 'New Password',
        hint: '••••••••',
        prefixIcon: Icons.lock_outline_rounded,
        obscureText: true,
        textInputAction: TextInputAction.next,
        validator: _validatePassword,
        enabled: !_isLoading,
      ),
      const SizedBox(height: 18),
      AuthTextField(
        controller: _confirmPasswordController,
        label: 'Confirm Password',
        hint: '••••••••',
        prefixIcon: Icons.lock_outline_rounded,
        obscureText: true,
        textInputAction: TextInputAction.done,
        validator: _validateConfirmPassword,
        enabled: !_isLoading,
      ),
      const SizedBox(height: 28),
      AuthButton(
        label: 'RESET PASSWORD',
        onPressed: _handleResetPassword,
        isLoading: _isLoading,
        enabled: !_isLoading,
      ),
    ];
  }
}
