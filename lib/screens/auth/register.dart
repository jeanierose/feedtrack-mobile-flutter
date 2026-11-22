
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/theme.dart';
import '../../providers/auth_provider.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordConfirmationController = TextEditingController();

  String _firstName = '';
  String _lastName = '';
  String _email = '';
  String _phone = '';
  String _address = '';
  String _password = '';
  String _passwordConfirmation = '';
  bool _isPasswordVisible = false;
  bool _isPasswordConfirmationVisible = false;
  String? _formError;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _passwordController.dispose();
    _passwordConfirmationController.dispose();
    super.dispose();
  }

  void _clearFeedback() {
    if (_formError == null) return;

    setState(() {
      _formError = null;
    });
  }

  bool _isGmailAddress(String value) {
    return RegExp(
      r'^[A-Za-z0-9._%+\-]+@gmail\.com$',
      caseSensitive: false,
    ).hasMatch(value.trim());
  }

  Future<void> _showRegistrationSuccessDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          contentPadding: const EdgeInsets.fromLTRB(24, 28, 24, 12),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppTheme.seaGreen,
                size: 65,
              ),
              const SizedBox(height: 16),
              const Text(
                'Registration Successful!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppTheme.darkTeal,
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Your registration has been successfully submitted. Thank you for registering with FeedTrack!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.black87,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
            ],
          ),
          actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.seaGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'Continue to Login',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    if (!mounted) return;

    context.go(AppRoutes.login);
  }

  Future<void> _submitRegistration() async {
    if (_password != _passwordConfirmation) {
      setState(() {
        _formError = 'Passwords do not match.';
      });
      return;
    }

    if (!_isGmailAddress(_email)) {
      setState(() {
        _formError = 'Use a valid Gmail address.';
      });
      return;
    }

    final authProvider = context.read<AuthProvider>();

    setState(() {
      _formError = null;
    });

    try {
      await authProvider.registerCustomer(
        firstName: _firstName.trim(),
        lastName: _lastName.trim(),
        email: _email.trim(),
        phone: _phone.trim(),
        address: _address.trim(),
        password: _password,
        passwordConfirmation: _passwordConfirmation,
      );

      if (!mounted) return;

      await _showRegistrationSuccessDialog();
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _formError =
            context.read<AuthProvider>().error ??
            error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final bool canSubmit =
        _firstName.trim().isNotEmpty &&
        _lastName.trim().isNotEmpty &&
        _email.trim().isNotEmpty &&
        _phone.trim().isNotEmpty &&
        _address.trim().isNotEmpty &&
        !authProvider.isSubmitting &&
        _password.isNotEmpty &&
        _passwordConfirmation.isNotEmpty;

    return Scaffold(
      backgroundColor: AppTheme.blackForest,
      body: SafeArea(
        child: Stack(
          children: [
            // Top Glow
            Positioned(
              top: 20,
              right: -90,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  color: AppTheme.yellowGreen.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
              ),
            ),

            // Bottom Glow
            Positioned(
              bottom: -120,
              left: -110,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  color: AppTheme.seaGreen.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
              ),
            ),

            // Main Content Stage
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20.0,
                  vertical: 16.0,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Card Wrapper
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.mutedSurface),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Header Block
                          const Text(
                            'Create customer account',
                            style: TextStyle(
                              color: AppTheme.darkTeal,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Accounts are submitted here and approved through the FeedTrack web dashboard.',
                            style: TextStyle(
                              color: AppTheme.darkTeal,
                              fontSize: 15,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 20),

                          // Form Inputs
                          TextField(
                            controller: _firstNameController,
                            onChanged: (val) {
                              _clearFeedback();
                              setState(() => _firstName = val);
                            },
                            decoration: const InputDecoration(
                              labelText: 'First name',
                              hintText: 'Juan',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          TextField(
                            controller: _lastNameController,
                            onChanged: (val) {
                              _clearFeedback();
                              setState(() => _lastName = val);
                            },
                            decoration: const InputDecoration(
                              labelText: 'Last name',
                              hintText: 'Dela Cruz',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          TextField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            onChanged: (val) {
                              _clearFeedback();
                              setState(() => _email = val);
                            },
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              hintText: 'customer@gmail.com',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          TextField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            onChanged: (val) {
                              _clearFeedback();
                              setState(() => _phone = val);
                            },
                            decoration: const InputDecoration(
                              labelText: 'Phone Number',
                              hintText: '09XXXXXXXXX',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          TextField(
                            controller: _addressController,
                            onChanged: (val) {
                              _clearFeedback();
                              setState(() => _address = val);
                            },
                            decoration: const InputDecoration(
                              labelText: 'Address',
                              hintText: 'Barangay, Municipality, Province',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          TextField(
                            controller: _passwordController,
                            obscureText: !_isPasswordVisible,
                            onChanged: (val) {
                              _clearFeedback();
                              setState(() => _password = val);
                            },
                            decoration: InputDecoration(
                              labelText: 'Password',
                              hintText: 'Create a password',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: _isPasswordVisible
                                    ? 'Hide password'
                                    : 'Show password',
                                onPressed: () {
                                  setState(() {
                                    _isPasswordVisible = !_isPasswordVisible;
                                  });
                                },
                                icon: Icon(
                                  _isPasswordVisible
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          TextField(
                            controller: _passwordConfirmationController,
                            obscureText: !_isPasswordConfirmationVisible,
                            onChanged: (val) {
                              _clearFeedback();
                              setState(() => _passwordConfirmation = val);
                            },
                            decoration: InputDecoration(
                              labelText: 'Confirm password',
                              hintText: 'Confirm your password',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: _isPasswordConfirmationVisible
                                    ? 'Hide confirm password'
                                    : 'Show confirm password',
                                onPressed: () {
                                  setState(() {
                                    _isPasswordConfirmationVisible =
                                        !_isPasswordConfirmationVisible;
                                  });
                                },
                                icon: Icon(
                                  _isPasswordConfirmationVisible
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),

                          const SizedBox(height: 20),

                          if (_formError != null) ...[
                            _buildFeedbackCard(
                              icon: Icons.error_outline,
                              message: _formError!,
                              color: Colors.red.shade700,
                              background: Colors.red.shade50,
                            ),
                            const SizedBox(height: 12),
                          ],

                          // Primary Submit Button
                          ElevatedButton(
                            onPressed: canSubmit ? _submitRegistration : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.seaGreen,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Colors.grey.shade300,
                              disabledForegroundColor: Colors.grey.shade600,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                            ),
                            child: Text(
                              authProvider.isSubmitting
                                  ? 'Submitting...'
                                  : 'Submit registration',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),

                          const SizedBox(height: 8),

                          // Ghost / Back Button
                          TextButton(
                            onPressed: () {
                              context.go(AppRoutes.login);
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.seaGreen,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: const Text(
                              'Back to sign in',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedbackCard({
    required IconData icon,
    required String message,
    required Color color,
    required Color background,
    String? title,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
