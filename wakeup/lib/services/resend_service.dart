/// ResendService — Sends transactional emails via the Resend API.
///
/// Used for OTP password reset emails. Reads credentials
/// from the `.env` file (`RESEND_API_KEY`, `RESEND_FROM_EMAIL`).
///
/// Resend API docs: https://resend.com/docs/api-reference/emails/send-email
library;

import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:wakeup/core/app_error.dart';
import 'package:wakeup/core/app_logger.dart';
import 'package:wakeup/core/result.dart';

class ResendService {
  ResendService._internal();
  factory ResendService() => _instance;
  static final ResendService _instance = ResendService._internal();

  static const String _baseUrl = 'https://api.resend.com/emails';

  String get _apiKey => dotenv.env['RESEND_API_KEY'] ?? '';
  String get _fromEmail =>
      dotenv.env['RESEND_FROM_EMAIL'] ?? 'onboarding@resend.dev';

  bool get isConfigured => _apiKey.isNotEmpty;

  /// Sends a password reset OTP email.
  ///
  /// Returns [Success] if the email was accepted by Resend,
  /// [Failure] with a user-friendly error otherwise.
  Future<Result<void>> sendOtpEmail({
    required String toEmail,
    required String otpCode,
  }) async {
    if (!isConfigured) {
      AppLogger.warning('Resend API key not configured');
      return Failure(
        AppError.apiFailure('Email service not configured'),
      );
    }

    try {
      AppLogger.info('📧 Sending OTP email to $toEmail via Resend');

      final response = await http.post(
        Uri.parse(_baseUrl),
        headers: {
          'Authorization': 'Bearer $_apiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'from': 'Wake Up <$_fromEmail>',
          'to': [toEmail],
          'subject': 'Your Password Reset Code',
          'html': _buildHtmlTemplate(
            title: 'Wake up ❤️',
            subtitle: 'Password Reset Request',
            message: 'We received a request to reset your password. Use the verification code below to proceed:',
            otpCode: otpCode,
            footerMessage: 'If you didn\'t request this, you can safely ignore this email.',
          ),
        }),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        AppLogger.info('✅ OTP email sent successfully');
        return const Success(null);
      }

      // Parse error from Resend
      final body = jsonDecode(response.body);
      final errorMsg =
          body['message'] ?? 'Failed to send email (${response.statusCode})';
      AppLogger.warning('Resend API error: $errorMsg');
      return Failure(AppError.apiFailure(errorMsg));
    } catch (e, st) {
      AppLogger.error('Resend send failed', error: e, stackTrace: st);
      return Failure(AppError.unknown('Failed to send email: $e', st));
    }
  }

  /// Sends a signup verification OTP email.
  Future<Result<void>> sendSignupOtpEmail({
    required String toEmail,
    required String otpCode,
  }) async {
    if (!isConfigured) {
      AppLogger.warning('Resend API key not configured');
      return Failure(AppError.apiFailure('Email service not configured'));
    }

    try {
      AppLogger.info('📧 Sending Signup OTP to $toEmail');
      final response = await http.post(
        Uri.parse(_baseUrl),
        headers: {
          'Authorization': 'Bearer $_apiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'from': 'Wake Up <$_fromEmail>',
          'to': [toEmail],
          'subject': 'Welcome to Wake Up! Your Verification Code',
          'html': _buildHtmlTemplate(
            title: 'Welcome to Wake up ❤️',
            subtitle: 'Email Verification',
            message: 'To complete your registration, please enter the following 6-digit verification code:',
            otpCode: otpCode,
            footerMessage: 'If you did not request this email, please ignore it.',
          ),
        }),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        return const Success(null);
      }
      final body = jsonDecode(response.body);
      return Failure(AppError.apiFailure(body['message'] ?? 'Failed'));
    } catch (e, st) {
      return Failure(AppError.unknown('Email failed: $e', st));
    }
  }

  /// Builds a premium generic HTML template for any OTP context.
  String _buildHtmlTemplate({
    required String title,
    required String subtitle,
    required String message,
    required String otpCode,
    required String footerMessage,
  }) {
    // Split digits for the styled boxes
    final digits = otpCode.split('');

    final digitBoxes = digits
        .map((d) => '''
      <td style="
        width: 48px;
        height: 56px;
        background-color: #F5F5F7;
        border-radius: 12px;
        text-align: center;
        vertical-align: middle;
        font-family: 'SF Mono', 'Fira Code', 'Courier New', monospace;
        font-size: 28px;
        font-weight: 700;
        color: #000000;
        letter-spacing: 0;
        padding: 0;
      ">$d</td>
    ''')
        .join('<td style="width: 8px;"></td>');

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
</head>
<body style="
  margin: 0;
  padding: 0;
  background-color: #FFFFFF;
  font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif;
">
  <table width="100%" cellpadding="0" cellspacing="0" style="max-width: 480px; margin: 0 auto; padding: 48px 24px;">
    <tr>
      <td>
        <!-- Header -->
        <h1 style="
          font-size: 28px;
          font-weight: 900;
          color: #000000;
          margin: 0 0 8px 0;
          letter-spacing: -0.5px;
        ">$title</h1>

        <p style="
          font-size: 14px;
          color: #999999;
          margin: 0 0 40px 0;
          font-weight: 500;
        ">$subtitle</p>

        <!-- Message -->
        <p style="
          font-size: 16px;
          color: #333333;
          line-height: 1.6;
          margin: 0 0 32px 0;
        ">
          $message
        </p>

        <!-- OTP Code -->
        <table cellpadding="0" cellspacing="0" style="margin: 0 auto 32px auto;">
          <tr>$digitBoxes</tr>
        </table>

        <!-- Expiry notice -->
        <p style="
          font-size: 13px;
          color: #999999;
          text-align: center;
          margin: 0 0 40px 0;
        ">This code expires in <strong style="color: #666;">10 minutes</strong></p>

        <!-- Divider -->
        <hr style="border: none; border-top: 1px solid #F0F0F0; margin: 0 0 24px 0;">

        <!-- Footer -->
        <p style="
          font-size: 12px;
          color: #CCCCCC;
          line-height: 1.5;
          margin: 0;
        ">
          $footerMessage
          <br>— Wake Up Team
        </p>
      </td>
    </tr>
  </table>
</body>
</html>
''';
  }
}
