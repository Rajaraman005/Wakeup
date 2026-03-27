/// OtpInputField — Premium 6-digit OTP pin input.
///
/// Features:
/// - 6 individual digit boxes with auto-advance focus
/// - Paste-from-clipboard support (auto-fills all 6 digits)
/// - Backspace auto-retreat to previous field
/// - Matches the app's design language (Inter font, black/white)
/// - Callback fires when all 6 digits are entered
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class OtpInputField extends StatefulWidget {
  const OtpInputField({
    super.key,
    required this.onCompleted,
    this.enabled = true,
  });

  /// Called when all 6 digits are entered.
  final ValueChanged<String> onCompleted;

  /// Whether input is enabled.
  final bool enabled;

  @override
  State<OtpInputField> createState() => OtpInputFieldState();
}

class OtpInputFieldState extends State<OtpInputField> {
  static const int _length = 6;
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(_length, (_) => TextEditingController());
    _focusNodes = List.generate(_length, (_) => FocusNode());
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  /// Get the current OTP string.
  String get otp => _controllers.map((c) => c.text).join();

  /// Clear all fields.
  void clear() {
    for (final c in _controllers) {
      c.clear();
    }
    _focusNodes[0].requestFocus();
  }

  void _onChanged(int index, String value) {
    // Handle paste (multi-character input)
    if (value.length > 1) {
      _handlePaste(value);
      return;
    }

    if (value.isNotEmpty) {
      // Move to next field
      if (index < _length - 1) {
        _focusNodes[index + 1].requestFocus();
      } else {
        // Last digit entered — unfocus and fire callback
        _focusNodes[index].unfocus();
        _fireCompleted();
      }
    }
  }

  void _handlePaste(String pasted) {
    // Extract only digits
    final digits = pasted.replaceAll(RegExp(r'[^0-9]'), '');
    for (int i = 0; i < _length && i < digits.length; i++) {
      _controllers[i].text = digits[i];
    }
    if (digits.length >= _length) {
      _focusNodes.last.unfocus();
      _fireCompleted();
    } else if (digits.isNotEmpty) {
      final nextIndex = digits.length.clamp(0, _length - 1);
      _focusNodes[nextIndex].requestFocus();
    }
  }

  void _onKeyEvent(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_controllers[index].text.isEmpty && index > 0) {
        _controllers[index - 1].clear();
        _focusNodes[index - 1].requestFocus();
      }
    }
  }

  void _fireCompleted() {
    final code = otp;
    if (code.length == _length) {
      widget.onCompleted(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(_length, (index) {
          return Padding(
            padding: EdgeInsets.only(left: index == 0 ? 0 : 10),
            child: _buildDigitField(index),
          );
        }),
      ),
    );
  }

  Widget _buildDigitField(int index) {
    return SizedBox(
      width: 48,
      height: 56,
      child: KeyboardListener(
        focusNode: FocusNode(), // wrapper focus node for key events
        onKeyEvent: (event) => _onKeyEvent(index, event),
        child: TextField(
          controller: _controllers[index],
          focusNode: _focusNodes[index],
          enabled: widget.enabled,
          textAlign: TextAlign.center,
          maxLength: 1,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
          ],
          style: GoogleFonts.inter(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: Colors.black,
          ),
          decoration: InputDecoration(
            counterText: '',
            filled: true,
            fillColor: _focusNodes[index].hasFocus
                ? Colors.white
                : const Color(0xFFF5F5F7),
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: Colors.black.withValues(alpha: 0.08),
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: Colors.black.withValues(alpha: 0.08),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(
                color: Colors.black,
                width: 1.5,
              ),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: Colors.black.withValues(alpha: 0.04),
              ),
            ),
          ),
          onChanged: (value) => _onChanged(index, value),
        ),
      ),
    );
  }
}
