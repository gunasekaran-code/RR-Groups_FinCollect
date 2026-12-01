import 'package:flutter/material.dart';
import '../../services/auth_api_service.dart';
import 'otp_verification_screen.dart';
import 'widgets/auth_glass_layout.dart';

/// Step 1 of the password reset: email + mobile → send an OTP, then hand over
/// to [OtpVerificationScreen].
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _mobileController = TextEditingController();

  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _mobileController.dispose();
    super.dispose();
  }

  Future<void> _requestOtp() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final email = _emailController.text.trim();
      final mobile = _mobileController.text.trim();
      final res = await AuthApiService.instance.requestOtp(
        email: email,
        mobile: mobile,
      );
      if (!mounted) return;
      setState(() => _loading = false);

      // On success the new-password screen goes to sign-in by itself.
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => OtpVerificationScreen(
            email: email,
            mobile: mobile,
            info: otpSentMessage(res),
          ),
        ),
      );
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthGlassScaffold(
      error: _error,
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AuthStepHeader(
              title: 'Reset Password',
              subtitle:
                  'Enter your registered email and mobile number to receive an OTP.',
            ),

            // Email Field
            TextFormField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              style: authFieldTextStyle,
              decoration: authInputDecoration(
                hintText: 'Email address',
                icon: Icons.mail_outline_rounded,
              ),
              validator: (v) => (v == null || v.trim().isEmpty || !v.contains('@'))
                  ? 'Enter a valid email'
                  : null,
            ),
            const SizedBox(height: 16),

            // Mobile Field
            TextFormField(
              controller: _mobileController,
              keyboardType: TextInputType.phone,
              style: authFieldTextStyle,
              decoration: authInputDecoration(
                hintText: 'Registered mobile number',
                icon: Icons.phone_outlined,
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Mobile number is required' : null,
            ),
            const SizedBox(height: 28),

            AuthPrimaryButton(
              label: 'SEND OTP',
              loading: _loading,
              onPressed: _requestOtp,
            ),
          ],
        ),
      ),
    );
  }
}

/// "We sent a 6-digit OTP to …" text for a `request_otp` response, including
/// the demo code the server returns when no email/SMS provider is configured.
String otpSentMessage(Map<String, dynamic> res) {
  final email = res['email_masked']?.toString();
  final to = (email == null || email.isEmpty)
      ? 'your registered email'
      : 'your email $email';
  var info = 'We sent a 6-digit OTP to $to. Enter it below to continue. '
      'It expires in 5 minutes.';
  if (res['demo_otp'] != null) {
    info = '$info\nDemo OTP (no SMS/email provider configured): ${res['demo_otp']}';
  }
  return info;
}
