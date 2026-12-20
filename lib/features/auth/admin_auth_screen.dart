import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth/auth_state.dart';
import '../../core/domain/validators.dart';
import '../../core/widgets/back_navigation.dart';
import '../../theme/design_tokens.dart';

bool demoEnabled = false;
const _demoEmail = 'admin@example.com';
const _demoPassword = 'password123';

enum AuthMode { signIn }

@immutable
class AuthFormData {
  const AuthFormData({
    this.mode = AuthMode.signIn,
    required this.email,
    required this.password,
  });

  final AuthMode mode;
  final String email;
  final String password;
}

class AdminAuthScreen extends StatefulWidget {
  const AdminAuthScreen({super.key, this.onSubmit});

  final FutureOr<void> Function(AuthFormData)? onSubmit;

  @override
  State<AdminAuthScreen> createState() => _AdminAuthScreenState();
}

class _AdminAuthScreenState extends State<AdminAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _demoSelected = false;

  void _useDemoAdmin() {
    if (_demoSelected) {
      _submit();
      return;
    }
    FocusScope.of(context).unfocus();
    _emailController.text = _demoEmail;
    _passwordController.text = _demoPassword;
    setState(() {
      _obscurePassword = false;
      _demoSelected = true;
    });
    _formKey.currentState?.validate();
  }
  bool get _demo => kDebugMode && demoEnabled;
  bool _loading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A1A),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.symmetric(
                horizontal: _demo && constraints.maxWidth > 528
                    ? (constraints.maxWidth - 480) / 2
                    : 24,
                vertical: 24,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 48)
                      .clamp(0.0, double.infinity)
                      .toDouble(),
                ),
                child: Form(
                  key: _formKey,
                  onChanged: () {
                    if (_demoSelected &&
                        (_emailController.text != _demoEmail ||
                            _passwordController.text != _demoPassword)) {
                      setState(() => _demoSelected = false);
                    }
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: AppBackButton(fallbackLocation: '/'),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Studio Admin',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontSize: 38),
                      ),
                      const SizedBox(height: 36),
                      Image.asset(
                        'assets/image/logo.png',
                        height: constraints.maxHeight < 700 ? 64 : 120,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            const _StudioWordmark(),
                      ),
                      SizedBox(height: constraints.maxHeight < 700 ? 16 : 40),
                      Text(
                        'Sign in to manage studio bookings & operations',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge
                            ?.copyWith(fontSize: 18),
                      ),
                      const SizedBox(height: 28),
                      _AuthField(
                        label: 'Email address',
                        hint: 'Enter your admin email',
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          FilteringTextInputFormatter.deny(RegExp(r'\s')),
                        ],
                        validator: StudioValidators.validateEmail,
                      ),
                      const SizedBox(height: 20),
                      _AuthField(
                        label: 'Password',
                        hint: 'Enter your password',
                        controller: _passwordController,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          tooltip: _obscurePassword
                              ? 'Show password'
                              : 'Hide password',
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: Colors.white70,
                          ),
                        ),
                        validator: (value) {
                          if ((value ?? '').length < 8) {
                            return 'Use at least 8 characters';
                          }
                          return null;
                        },
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        height: 56,
                        child: FilledButton(
                          onPressed: _loading ? null : _submit,
                          child: _loading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  'Login',
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                        ),
                      ),
                      if (_demo) ...[
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          style: ButtonStyle(
                            minimumSize: const WidgetStatePropertyAll(Size(0, 56)),
                            animationDuration: Duration.zero,
                            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                            foregroundColor: WidgetStateProperty.resolveWith(
                              (states) => _demoSelected || states.contains(WidgetState.pressed)
                                  ? Colors.white
                                  : Colors.black,
                            ),
                            backgroundColor: WidgetStateProperty.resolveWith(
                              (states) => _demoSelected || states.contains(WidgetState.pressed)
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.white,
                            ),
                            textStyle: const WidgetStatePropertyAll(
                              TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                          ),
                          icon: const Icon(Icons.person_outline),
                          label: const Text('Use demo admin'),
                          onPressed: _loading
                              ? null
                              : _useDemoAdmin,
                        ),
                      ],
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _loading = true);
    try {
      if (_demo &&
          (_emailController.text.trim().toLowerCase() != _demoEmail ||
              _passwordController.text != _demoPassword)) {
        throw const AuthFailure('Use the demo admin credentials.');
      }
      await widget.onSubmit?.call(
        AuthFormData(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        ),
      );
    } on AuthFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
}

class _StudioWordmark extends StatelessWidget {
  const _StudioWordmark();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'BLACKBOX',
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            fontSize: 38,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w900,
            letterSpacing: -1.5,
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'STUDIO',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontSize: 30,
                fontStyle: FontStyle.italic,
                color: DesignTokens.studioYellow,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.star, color: DesignTokens.studioYellow, size: 18),
          ],
        ),
      ],
    );
  }
}

class _AuthField extends StatelessWidget {
  const _AuthField({
    required this.label,
    required this.hint,
    required this.controller,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.obscureText = false,
    this.suffixIcon,
    this.validator,
    this.onFieldSubmitted,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final bool obscureText;
  final Widget? suffixIcon;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onFieldSubmitted;

  @override
  Widget build(BuildContext context) {
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFF77736A)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          inputFormatters: inputFormatters,
          obscureText: obscureText,
          validator: validator,
          onFieldSubmitted: onFieldSubmitted,
          style: Theme.of(context).textTheme.bodyLarge,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: Colors.white70, fontSize: 14),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 17,
            ),
            enabledBorder: outline,
            focusedBorder: outline.copyWith(
              borderSide: const BorderSide(
                color: DesignTokens.studioYellow,
                width: 1.5,
              ),
            ),
            errorBorder: outline.copyWith(
              borderSide: const BorderSide(color: DesignTokens.alertPink),
            ),
            focusedErrorBorder: outline.copyWith(
              borderSide: const BorderSide(color: DesignTokens.alertPink),
            ),
            suffixIcon: suffixIcon,
          ),
        ),
      ],
    );
  }
}
