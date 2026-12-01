import 'package:flutter/material.dart';
import '../../routes/app_routes.dart';
import '../../services/auth_api_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import 'widgets/auth_glass_layout.dart';

/// Step 3 of the password reset: choose and confirm the new password.
///
/// Goes to the login screen once the password is changed. Pops with the
/// server's message (a String) when it refused the OTP, so
/// [OtpVerificationScreen] can ask for the code again.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({
    super.key,
    required this.email,
    required this.mobile,
    required this.otp,
    this.resetToken,
  });

  final String email;
  final String mobile;
  final String otp;

  /// Proof from `verify_otp` that the OTP was checked on the server.
  final String? resetToken;

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  // Same limits as `reset_password` on the server.
  static const _minLength = 6;
  static const _maxLength = 64;

  final _formKey = GlobalKey<FormState>();
  final _confirmFieldKey = GlobalKey<FormFieldState<String>>();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _loading = false;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _error;

  @override
  void dispose() {
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  /// Every message `reset_password` sends about the code mentions "OTP"
  /// (missing, not requested, expired, incorrect).
  static bool _isOtpError(String message) =>
      message.toLowerCase().contains('otp');

  String? _validateNew(String? v) {
    final p = v ?? '';
    if (p.isEmpty) return 'Enter a new password';
    if (p.length < _minLength) {
      return 'Password must be at least $_minLength characters';
    }
    if (p.length > _maxLength) {
      return 'Password must be at most $_maxLength characters';
    }
    return null;
  }

  String? _validateConfirm(String? v) {
    final p = v ?? '';
    if (p.isEmpty) return 'Confirm your new password';
    if (p != _newPasswordController.text) return 'Passwords do not match';
    return null;
  }

  void _onNewPasswordChanged(String _) {
    // Re-check the confirm box once it has been filled in, so "Passwords do
    // not match" clears as soon as they agree.
    if (_confirmPasswordController.text.isNotEmpty) {
      _confirmFieldKey.currentState?.validate();
    }
  }

  Future<void> _resetPassword() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await AuthApiService.instance.resetPassword(
        email: widget.email,
        mobile: widget.mobile,
        otp: widget.otp,
        resetToken: widget.resetToken,
        newPassword: _newPasswordController.text,
        confirmPassword: _confirmPasswordController.text,
      );
      if (!mounted) return;
      // Straight to sign-in, dropping the reset screens so Back can't
      // return to them.
      Navigator.of(context)
          .pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
      ToastService.show(
        title: 'Password updated',
        message: 'Please sign in with your new password.',
        type: ToastType.success,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_isOtpError(e.message)) {
        Navigator.of(context).pop(e.message);
        return;
      }
      setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _visibilityToggle(bool obscured, VoidCallback onPressed) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: IconButton(
        icon: Icon(
          obscured ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          color: AppColors.gold600,
          size: 22,
        ),
        onPressed: onPressed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthGlassScaffold(
      error: _error,
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AuthStepHeader(
              title: 'New Password',
              subtitle: 'Choose a new password for your account.',
            ),

            // New Password Field
            TextFormField(
              controller: _newPasswordController,
              obscureText: _obscureNew,
              maxLength: _maxLength,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              style: authFieldTextStyle,
              decoration: authInputDecoration(
                hintText: 'New password',
                icon: Icons.lock_outline_rounded,
                suffixIcon: _visibilityToggle(
                  _obscureNew,
                  () => setState(() => _obscureNew = !_obscureNew),
                ),
              ),
              onChanged: _onNewPasswordChanged,
              validator: _validateNew,
            ),
            const SizedBox(height: 16),

            // Confirm Password Field
            TextFormField(
              key: _confirmFieldKey,
              controller: _confirmPasswordController,
              obscureText: _obscureConfirm,
              maxLength: _maxLength,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.done,
              style: authFieldTextStyle,
              decoration: authInputDecoration(
                hintText: 'Confirm new password',
                icon: Icons.lock_outline_rounded,
                suffixIcon: _visibilityToggle(
                  _obscureConfirm,
                  () => setState(() => _obscureConfirm = !_obscureConfirm),
                ),
              ),
              validator: _validateConfirm,
              onFieldSubmitted: (_) => _resetPassword(),
            ),
            const SizedBox(height: 28),

            AuthPrimaryButton(
              label: 'RESET PASSWORD',
              loading: _loading,
              onPressed: _resetPassword,
            ),
          ],
        ),
      ),
    );
  }
}
