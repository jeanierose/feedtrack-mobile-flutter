import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/routes.dart';
import '../../app/theme.dart';
import '../../config/app_config.dart';
import '../../providers/auth_provider.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isPasswordVisible = false;
  String? _emailError;
  String? _passwordError;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final authProvider = context.read<AuthProvider>();

    if (authProvider.isSubmitting || !_validateFields()) {
      return;
    }

    try {
      await authProvider.login(
        _emailController.text.trim(),
        _passwordController.text,
      );

      if (!mounted || authProvider.user == null) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Signed in successfully.')));
      context.go(AppRoutes.dashboardForRole(authProvider.user!.role));
    } catch (_) {}
  }

  bool _validateFields() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final nextEmailError = _emailErrorFor(email);
    final nextPasswordError = password.isEmpty ? 'Password is required.' : null;

    setState(() {
      _emailError = nextEmailError;
      _passwordError = nextPasswordError;
    });

    return nextEmailError == null && nextPasswordError == null;
  }

  String? _emailErrorFor(String email) {
    if (email.isEmpty) {
      return 'Email is required.';
    }

    final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    if (!emailPattern.hasMatch(email)) {
      return 'Enter a valid email address.';
    }

    return null;
  }

  void _clearEmailError(String value) {
    context.read<AuthProvider>().clearError();
    if (_emailError != null) {
      setState(() => _emailError = null);
    }
  }

  void _clearPasswordError(String value) {
    context.read<AuthProvider>().clearError();
    if (_passwordError != null) {
      setState(() => _passwordError = null);
    }
  }

  Future<void> _checkServerConnection() async {
    final authProvider = context.read<AuthProvider>();
    authProvider.clearConnectionMessage();
    await authProvider.checkServerConnection();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppTheme.blackForest,
      body: SafeArea(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: Opacity(
                opacity: 0.08,
                child: Image.asset(
                  'assets/images/mbrlc.png',
                  width: 320,
                  height: 320,
                  fit: BoxFit.contain,
                  color: AppTheme.white,
                  colorBlendMode: BlendMode.srcIn,
                  errorBuilder: (context, error, stackTrace) =>
                      const Icon(Icons.eco, size: 200, color: AppTheme.white),
                ),
              ),
            ),
            Center(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _BrandBlock(textTheme: textTheme),
                      const SizedBox(height: 16),
                      _LoginCard(
                        emailController: _emailController,
                        passwordController: _passwordController,
                        emailError: _emailError,
                        passwordError: _passwordError,
                        isPasswordVisible: _isPasswordVisible,
                        onEmailChanged: _clearEmailError,
                        onPasswordChanged: _clearPasswordError,
                        onTogglePassword: () {
                          setState(() {
                            _isPasswordVisible = !_isPasswordVisible;
                          });
                        },
                        onSubmit: _signIn,
                      ),
                      if (kDebugMode) ...[
                        const SizedBox(height: 12),
                        _DebugConnectionPanel(
                          onCheckConnection: _checkServerConnection,
                        ),
                      ],
                      const SizedBox(height: 16),
                      const _RegisterCard(),
                      const SizedBox(height: 24),
                      const _FooterBlock(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandBlock extends StatelessWidget {
  const _BrandBlock({required this.textTheme});

  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Image.asset(
          'assets/images/mbrlc.png',
          height: 92,
          width: 92,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) =>
              const Icon(Icons.eco, size: 70, color: AppTheme.white),
        ),
        const SizedBox(height: 8),
        Text(
          'FeedTrack',
          style: textTheme.headlineMedium?.copyWith(
            color: AppTheme.white,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Mindanao Baptist Rural Life Center, Inc.',
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium?.copyWith(
            color: AppTheme.white.withValues(alpha: 0.78),
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _LoginCard extends StatelessWidget {
  const _LoginCard({
    required this.emailController,
    required this.passwordController,
    required this.emailError,
    required this.passwordError,
    required this.isPasswordVisible,
    required this.onEmailChanged,
    required this.onPasswordChanged,
    required this.onTogglePassword,
    required this.onSubmit,
  });

  final TextEditingController emailController;
  final TextEditingController passwordController;
  final String? emailError;
  final String? passwordError;
  final bool isPasswordVisible;
  final ValueChanged<String> onEmailChanged;
  final ValueChanged<String> onPasswordChanged;
  final VoidCallback onTogglePassword;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.yellowGreen, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Welcome!',
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall?.copyWith(
              color: AppTheme.darkTeal,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Log in to access your dashboard.',
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              color: AppTheme.darkTeal.withValues(alpha: 0.7),
              height: 1.38,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            onChanged: onEmailChanged,
            decoration: InputDecoration(
              labelText: 'Email address',
              hintText: 'email@example.com',
              errorText: emailError,
              prefixIcon: const Icon(Icons.mail_outline),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: passwordController,
            obscureText: !isPasswordVisible,
            textInputAction: TextInputAction.done,
            onChanged: onPasswordChanged,
            onSubmitted: (_) => onSubmit(),
            decoration: InputDecoration(
              labelText: 'Password',
              hintText: 'Password',
              errorText: passwordError,
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: isPasswordVisible ? 'Hide password' : 'Show password',
                onPressed: onTogglePassword,
                icon: Icon(
                  isPasswordVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
          ),
          if (authProvider.notice case final String message) ...[
            const SizedBox(height: 12),
            _InlineMessage(
              message: message,
              icon: Icons.check_circle_outline,
              color: AppTheme.seaGreen,
              backgroundColor: AppTheme.yellowGreen.withValues(alpha: 0.14),
            ),
          ],
          if (authProvider.error != null) ...[
            const SizedBox(height: 12),
            _InlineMessage(
              message: authProvider.error!,
              icon: Icons.error_outline,
              color: Colors.red.shade700,
              backgroundColor: Colors.red.shade50,
            ),
          ],
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: authProvider.isSubmitting ? null : onSubmit,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.seaGreen,
              foregroundColor: AppTheme.white,
              disabledBackgroundColor: AppTheme.mutedSurface,
              disabledForegroundColor: AppTheme.darkTeal.withValues(
                alpha: 0.45,
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: authProvider.isSubmitting
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.darkTeal,
                        ),
                      ),
                      SizedBox(width: 10),
                      Text('Signing in...'),
                    ],
                  )
                : const Text(
                    'Sign in',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DebugConnectionPanel extends StatelessWidget {
  const _DebugConnectionPanel({required this.onCheckConnection});

  final VoidCallback onCheckConnection;

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final isHealthy = authProvider.isConnectionHealthy;
    final message = authProvider.connectionMessage;
    final color = isHealthy == true ? AppTheme.seaGreen : Colors.red.shade700;
    final backgroundColor = isHealthy == true
        ? AppTheme.yellowGreen.withValues(alpha: 0.14)
        : Colors.red.shade50;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.yellowGreen),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'API: ${AppConfig.apiBaseUrl}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppTheme.darkTeal,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: authProvider.isCheckingConnection
                ? null
                : onCheckConnection,
            icon: authProvider.isCheckingConnection
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wifi_tethering),
            label: Text(
              authProvider.isCheckingConnection
                  ? 'Checking...'
                  : 'Check server connection',
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.seaGreen,
              side: const BorderSide(color: AppTheme.seaGreen),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 8),
            _InlineMessage(
              message: message,
              icon: isHealthy == true
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              color: color,
              backgroundColor: backgroundColor,
            ),
          ],
        ],
      ),
    );
  }
}

class _RegisterCard extends StatelessWidget {
  const _RegisterCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.yellowGreen, width: 1.2),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NEW CUSTOMER?',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppTheme.darkTeal,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Register an account',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppTheme.darkTeal.withValues(alpha: 0.7),
                    height: 1.33,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () {
              context.push(AppRoutes.register);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.seaGreen,
              foregroundColor: AppTheme.white,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              elevation: 0,
            ),
            child: const Text('Create account'),
          ),
        ],
      ),
    );
  }
}

class _FooterBlock extends StatelessWidget {
  const _FooterBlock();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: AppTheme.white.withValues(alpha: 0.24),
            width: 1,
          ),
        ),
      ),
      child: Column(
        children: [
          Text(
            'Mindanao Baptist Rural Life Center, Inc.',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              color: AppTheme.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Feed Mill Department',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              color: AppTheme.white.withValues(alpha: 0.78),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineMessage extends StatelessWidget {
  const _InlineMessage({
    required this.message,
    required this.icon,
    required this.color,
    required this.backgroundColor,
  });

  final String message;
  final IconData icon;
  final Color color;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
