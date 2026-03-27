/// SignupScreen — Premium, enterprise-grade sign-up experience.
///
/// Design:
/// - Clean white canvas
/// - 2-Step Flow: Details → OTP Verification
/// - Uses custom Resend OTP instead of Supabase's default email
/// - Real-time password strength indicator
/// - Smooth animations and transitions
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

enum _SignupStep { details, otp }

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen>
    with SingleTickerProviderStateMixin {
  // ── Controllers ──
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _otpKey = GlobalKey<OtpInputFieldState>();
  final _formKey = GlobalKey<FormState>();

  // ── State ──
  _SignupStep _currentStep = _SignupStep.details;
  bool _isLoading = false;
  bool _agreedToTerms = false;
  double _passwordStrength = 0;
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
      duration: const Duration(milliseconds: 500),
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

    _passwordController.addListener(_updatePasswordStrength);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.removeListener(_updatePasswordStrength);
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _stepAnimController.dispose();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  // ── Step Transition ──
  void _goToStep(_SignupStep step) {
    _stepAnimController.reset();
    setState(() => _currentStep = step);
    _stepAnimController.forward();
  }

  // ── Password Strength ──
  void _updatePasswordStrength() {
    final password = _passwordController.text;
    double strength = 0;

    if (password.length >= 6) strength += 0.2;
    if (password.length >= 8) strength += 0.15;
    if (password.length >= 12) strength += 0.15;
    if (RegExp(r'[A-Z]').hasMatch(password)) strength += 0.15;
    if (RegExp(r'[a-z]').hasMatch(password)) strength += 0.1;
    if (RegExp(r'[0-9]').hasMatch(password)) strength += 0.15;
    if (RegExp(r'[!@#$%^&*(),.?":{}|<>]').hasMatch(password)) strength += 0.1;

    setState(() => _passwordStrength = strength.clamp(0, 1));
  }

  Color get _strengthColor {
    if (_passwordStrength < 0.3) return Colors.redAccent;
    if (_passwordStrength < 0.6) return Colors.orangeAccent;
    if (_passwordStrength < 0.8) return const Color(0xFFFFD600);
    return const Color(0xFF00C853);
  }

  String get _strengthLabel {
    if (_passwordStrength == 0) return '';
    if (_passwordStrength < 0.3) return 'Weak';
    if (_passwordStrength < 0.6) return 'Fair';
    if (_passwordStrength < 0.8) return 'Good';
    return 'Strong';
  }

  // ── Validators ──
  String? _validateName(String? value) {
    if (value == null || value.trim().isEmpty) return 'Name is required';
    if (value.trim().length < 2) return 'At least 2 characters';
    return null;
  }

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
  // Action Handlers
  // ══════════════════════════════════════════════════════════════════

  // ── 1. Request OTP ──
  Future<void> _handleRequestOtp() async {
    final nameError = _validateName(_nameController.text);
    final emailError = _validateEmail(_emailController.text);
    final passwordError = _validatePassword(_passwordController.text);
    final confirmError =
        _validateConfirmPassword(_confirmPasswordController.text);

    if (nameError != null ||
        emailError != null ||
        passwordError != null ||
        confirmError != null) {
      _formKey.currentState?.validate();
      return;
    }

    if (!_agreedToTerms) {
      _showError('Please accept the terms and conditions');
      return;
    }

    setState(() => _isLoading = true);

    final authService = ref.read(authServiceProvider);
    final result = await authService.requestSignupOtp(
      email: _emailController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    switch (result) {
      case Success():
        _startResendCooldown();
        _goToStep(_SignupStep.otp);
      case Failure(:final error):
        _showError(error.message);
    }
  }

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

  // ── 2. Verify OTP & Finalize Signup ──
  Future<void> _handleVerifyAndCreateAccount() async {
    if (_otpCode.length < 6) {
      _showError('Please enter the 6-digit code');
      return;
    }

    setState(() => _isLoading = true);
    final authService = ref.read(authServiceProvider);

    // First: Verify OTP server-side
    final verifyResult = await authService.verifySignupOtp(
      email: _emailController.text,
      otp: _otpCode,
    );

    if (!mounted) return;

    if (verifyResult is Failure) {
      setState(() => _isLoading = false);
      _showError(verifyResult.error.message);
      return;
    }

    // Second: Create the user via Supabase Auth
    // (Requires "Confirm Email" to be OFF in Supabase Dashboard)
    final createResult = await authService.signUp(
      email: _emailController.text,
      password: _passwordController.text,
      displayName: _nameController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    switch (createResult) {
      case Success():
        _showSuccess('Account created successfully!');
        Navigator.of(context).popUntil((route) => route.isFirst);
      case Failure(:final error):
        _showError(error.message);
    }
  }

  void _onOtpCompleted(String code) {
    _otpCode = code;
    _handleVerifyAndCreateAccount(); // Auto-verify when 6 digits entered
  }

  // ── Resend logic ──
  Future<void> _handleResendOtp() async {
    if (_resendCooldown > 0) return;

    setState(() => _isLoading = true);
    final authService = ref.read(authServiceProvider);
    final result = await authService.requestSignupOtp(
      email: _emailController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    switch (result) {
      case Success():
        _startResendCooldown();
        _otpKey.currentState?.clear();
        _otpCode = '';
        _showSuccess('New code sent to ${_emailController.text}');
      case Failure(:final error):
        _showError(error.message);
    }
  }

  // ══════════════════════════════════════════════════════════════════
  // Visual Helpers
  // ══════════════════════════════════════════════════════════════════

  void _showError(String message) {
    AppToast.show(context, message, isError: true);
  }

  void _showSuccess(String message) {
    AppToast.show(context, message, isError: false);
  }

  // ══════════════════════════════════════════════════════════════════
  // Builders
  // ══════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: FadeTransition(
          opacity: _fadeAnim,
          child: SlideTransition(
            position: _slideAnim,
            child: Stack(
              children: [
                // ── Main Content ──
                CustomScrollView(
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Push content down slightly more to clear back button cleanly
                              const SizedBox(height: 72), 

                              ..._currentStep == _SignupStep.details
                                  ? _buildDetailsFields()
                                  : _buildOtpFields(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // ── Back button ──
                Positioned(
                  top: 16,
                  left: 28,
                  child: GestureDetector(
                    onTap: () {
                      if (_currentStep == _SignupStep.otp) {
                        _goToStep(_SignupStep.details);
                      } else {
                        Navigator.of(context).pop();
                      }
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F5F7),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.black,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDetailsFields() {
    return [
      // ── Branding ──
      Center(
        child: Column(
          children: [
            Text(
              'Create Account',
              style: GoogleFonts.inter(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: Colors.black,
                letterSpacing: -1.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Start your journey with Wake up',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.45),
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
      ),

      const SizedBox(height: 36),

      // ── Name field ──
      AuthTextField(
        controller: _nameController,
        label: 'Display Name',
        hint: 'John Doe',
        prefixIcon: Icons.person_outline_rounded,
        keyboardType: TextInputType.name,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.name],
        validator: _validateName,
        enabled: !_isLoading,
      ),

      const SizedBox(height: 18),

      // ── Email field ──
      AuthTextField(
        controller: _emailController,
        label: 'Email',
        hint: 'you@example.com',
        prefixIcon: Icons.mail_outline_rounded,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.email],
        validator: _validateEmail,
        enabled: !_isLoading,
      ),

      const SizedBox(height: 18),

      // ── Password field ──
      AuthTextField(
        controller: _passwordController,
        label: 'Password',
        hint: '••••••••',
        prefixIcon: Icons.lock_outline_rounded,
        obscureText: true,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.newPassword],
        validator: _validatePassword,
        enabled: !_isLoading,
      ),

      // ── Password strength indicator ──
      if (_passwordController.text.isNotEmpty) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  height: 4,
                  child: LinearProgressIndicator(
                    value: _passwordStrength,
                    backgroundColor: Colors.black.withValues(alpha: 0.06),
                    valueColor: AlwaysStoppedAnimation<Color>(_strengthColor),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _strengthLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _strengthColor,
              ),
            ),
          ],
        ),
      ],

      const SizedBox(height: 18),

      // ── Confirm password field ──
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

      const SizedBox(height: 20),

      // ── Terms checkbox ──
      GestureDetector(
        onTap: _isLoading
            ? null
            : () => setState(() => _agreedToTerms = !_agreedToTerms),
        behavior: HitTestBehavior.opaque,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: _agreedToTerms ? Colors.black : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _agreedToTerms
                      ? Colors.black
                      : Colors.black.withValues(alpha: 0.2),
                  width: 1.5,
                ),
              ),
              child: _agreedToTerms
                  ? const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'I agree to the ',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Colors.black.withValues(alpha: 0.5),
                  ),
                  children: [
                    TextSpan(
                      text: 'Terms of Service',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.black.withValues(alpha: 0.8),
                      ),
                    ),
                    const TextSpan(text: ' and '),
                    TextSpan(
                      text: 'Privacy Policy',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.black.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),

      const SizedBox(height: 28),

      // ── Next button ──
      AuthButton(
        label: 'CONTINUE',
        onPressed: _handleRequestOtp,
        isLoading: _isLoading,
        enabled: !_isLoading,
      ),

      const SizedBox(height: 32),

      // ── Sign in link ──
      Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: AuthSecondaryButton(
          prefix: 'Already have an account?',
          action: 'Sign in',
          onTap: _isLoading ? () {} : () => Navigator.of(context).pop(),
        ),
      ),
    ];
  }

  List<Widget> _buildOtpFields() {
    return [
      Center(
        child: Column(
          children: [
            Text(
              'Verify Email',
              style: GoogleFonts.inter(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: Colors.black,
                letterSpacing: -1.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Enter the 6-digit code sent to',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.black.withValues(alpha: 0.5),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _emailController.text,
              style: GoogleFonts.inter(
                fontSize: 16,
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

      const SizedBox(height: 32),

      AuthButton(
        label: 'VERIFY & CREATE ACCOUNT',
        onPressed: _handleVerifyAndCreateAccount,
        isLoading: _isLoading,
        enabled: !_isLoading,
      ),

      const SizedBox(height: 32),
    ];
  }
}
