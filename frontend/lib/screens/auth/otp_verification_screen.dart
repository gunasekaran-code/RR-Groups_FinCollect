import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/auth_api_service.dart';
import '../../theme/app_theme.dart';
import 'forgot_password_screen.dart' show otpSentMessage;
import 'new_password_screen.dart';
import 'widgets/auth_glass_layout.dart';

/// Step 2 of the password reset: enter the 6-digit code from the email.
///
/// The code is checked with the server (`verify_otp`) before
/// [NewPasswordScreen] opens. The server checks it once more when the
/// password is saved; if it has expired by then, that screen comes back here
/// with the server's message and the user re-enters the code.
class OtpVerificationScreen extends StatefulWidget {
  const OtpVerificationScreen({
    super.key,
    required this.email,
    required this.mobile,
    this.info,
  });

  final String email;
  final String mobile;
  final String? info;

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> {
  static const _resendCooldown = 30;

  /// Wrong codes allowed per OTP before the user has to request a new one.
  /// Counted here in the app — the backend does not limit attempts itself.
  static const _maxAttempts = 5;

  final _formKey = GlobalKey<FormState>();
  final _otpController = TextEditingController();

  bool _resending = false;
  bool _verifying = false;
  String? _error;
  String? _info;
  int _secondsLeft = _resendCooldown;
  int _attemptsLeft = _maxAttempts;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _info = widget.info;
    _startCooldown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsLeft = _resendCooldown);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) t.cancel();
    });
  }

  Future<void> _verify() async {
    if (_attemptsLeft <= 0 || _verifying) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _verifying = true;
      _error = null;
    });

    // Only a code the server accepts opens the new-password screen.
    final String? resetToken;
    try {
      final res = await AuthApiService.instance.verifyOtp(
        email: widget.email,
        mobile: widget.mobile,
        otp: _otpController.text.trim(),
      );
      resetToken = res['reset_token']?.toString();
    } on ApiException catch (e) {
      if (!mounted) return;
      _otpController.clear();
      setState(() => _error = _rejectionMessage(e.message));
      return;
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Something went wrong. Please try again.');
      }
      return;
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
    if (!mounted) return;

    final result = await Navigator.of(context).push<Object>(
      MaterialPageRoute(
        builder: (_) => NewPasswordScreen(
          email: widget.email,
          mobile: widget.mobile,
          otp: _otpController.text.trim(),
          resetToken: resetToken,
        ),
      ),
    );
    if (!mounted) return;
    if (result is String) {
      // The code expired or was replaced while the password was being typed.
      _otpController.clear();
      setState(() => _error = _rejectionMessage(result));
    }
  }

  /// Adds the attempts count to an "Incorrect OTP" message from the server;
  /// other refusals (e.g. expired) are shown as they come.
  String _rejectionMessage(String message) {
    if (!message.toLowerCase().startsWith('incorrect otp')) return message;
    _attemptsLeft--;
    if (_attemptsLeft <= 0) {
      return 'Incorrect OTP. No attempts left — please request a new OTP.';
    }
    final base = message.trim().replaceFirst(RegExp(r'\.$'), '');
    final plural = _attemptsLeft == 1 ? 'attempt' : 'attempts';
    return '$base — $_attemptsLeft $plural left.';
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      final res = await AuthApiService.instance.requestOtp(
        email: widget.email,
        mobile: widget.mobile,
      );
      if (!mounted) return;
      _otpController.clear();
      setState(() {
        _info = otpSentMessage(res);
        _attemptsLeft = _maxAttempts;
      });
      _startCooldown();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canResend = !_resending && _secondsLeft <= 0;

    return AuthGlassScaffold(
      error: _error,
      info: _info,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AuthStepHeader(title: 'Verify OTP'),

            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'ONE-TIME PASSWORD (OTP)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.kTextMuted,
                  letterSpacing: 1.0,
                ),
              ),
            ),

            // OTP Field
            TextFormField(
              controller: _otpController,
              enabled: _attemptsLeft > 0,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textAlign: TextAlign.center,
              autofocus: true,
              style: const TextStyle(
                fontSize: 20,
                color: AppColors.kTextDark,
                fontWeight: FontWeight.bold,
                letterSpacing: 6.0,
              ),
              decoration: authInputDecoration(
                hintText: '000000',
                hintStyle: TextStyle(
                  color: AppColors.kTextMuted.withValues(alpha: 0.4),
                  fontSize: 20,
                  fontWeight: FontWeight.normal,
                  letterSpacing: 6.0,
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              ),
              validator: (v) => (v == null || !RegExp(r'^\d{6}$').hasMatch(v.trim()))
                  ? 'Enter the 6-digit code'
                  : null,
              onFieldSubmitted: (_) => _verify(),
            ),
            const SizedBox(height: 28),

            AuthPrimaryButton(
              label: 'VERIFY OTP',
              loading: _verifying,
              onPressed: _attemptsLeft > 0 ? _verify : null,
            ),
            const SizedBox(height: 12),

            AuthTextLink(
              label: _resending
                  ? 'Sending…'
                  : canResend
                      ? 'Resend OTP'
                      : 'Resend OTP in ${_secondsLeft}s',
              onPressed: canResend ? _resend : null,
            ),
            AuthTextLink(
              label: 'Change email or mobile number',
              onPressed: _resending ? null : () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
