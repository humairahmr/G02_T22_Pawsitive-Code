import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_state.dart';
import '../../core/auth/customer_session.dart';
import '../../core/domain/validators.dart';
import '../../core/router/app_router.dart';
import '../../theme/design_tokens.dart';

class CustomerAuthScreen extends StatefulWidget {
  const CustomerAuthScreen({super.key, required this.onSubmit, this.onBack});

  final VoidCallback onSubmit;
  final VoidCallback? onBack;

  @override
  State<CustomerAuthScreen> createState() => _CustomerAuthScreenState();
}

class _CustomerAuthScreenState extends State<CustomerAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _isSignUp = false;
  bool _obscure = true;
  bool _agreed = false;
  bool _loading = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    if (_isSignUp && !_agreed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please agree to the terms and policy.')),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final email = _emailCtrl.text.trim();
      final normalizedPhone = _isSignUp
          ? StudioValidators.normalizeMalaysianPhone(_phoneCtrl.text)
          : '';
      if (_isSignUp) {
        await authState.signUpCustomer(
          name: _nameCtrl.text.trim(),
          phone: normalizedPhone,
          email: email,
          password: _passCtrl.text,
        );
      } else {
        await authState.signInCustomer(
          email: email,
          password: _passCtrl.text,
        );
      }
      if (!mounted) return;
      final session = CustomerSession.instance;
      session.updateFromAuth(
        email: email,
        name: _isSignUp ? _nameCtrl.text.trim() : '',
        phone: normalizedPhone,
        isSignUp: _isSignUp,
      );
      session.isAuthenticated = true;
      widget.onSubmit();
    } on AuthFailure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final resetCtrl = TextEditingController(text: _emailCtrl.text.trim());
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text(
          'Reset password',
          style: TextStyle(
            color: DesignTokens.cardText,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: TextField(
          controller: resetCtrl,
          keyboardType: TextInputType.emailAddress,
          style: const TextStyle(color: DesignTokens.cardText),
          decoration: const InputDecoration(
            labelText: 'Email address',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: DesignTokens.studioYellow,
              foregroundColor: DesignTokens.cardText,
            ),
            onPressed: () {
              if (StudioValidators.validateEmail(resetCtrl.text) != null) {
                return;
              }
              Navigator.of(ctx).pop(true);
            },
            child: const Text('Send reset link'),
          ),
        ],
      ),
    );
    resetCtrl.dispose();
    if (sent == true && mounted) {
      try {
        await authState.sendPasswordReset(resetCtrl.text.trim());
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('If that email exists, a reset link has been sent.'),
            ),
          );
        }
      } on AuthFailure catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: widget.onBack == null
          ? null
          : AppBar(
              leading: IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: widget.onBack,
              ),
            ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 48)
                    .clamp(0.0, double.infinity)
                    .toDouble(),
                minWidth: (constraints.maxWidth - 48)
                    .clamp(0.0, double.infinity)
                    .toDouble(),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _isSignUp ? 'Get Started Now' : 'Welcome back!',
                      style: theme.textTheme.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Image.asset(
                      'assets/image/logo.png',
                      height: 120,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) {
                        return const SizedBox(height: 120);
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isSignUp
                          ? 'Sign up to book your photography session'
                          : 'Sign in to book your photography session',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    if (_isSignUp) ...[
                      TextFormField(
                        controller: _nameCtrl,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Name',
                          hintText: 'Enter your name',
                        ),
                        validator: StudioValidators.validateName,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Phone number (+60)',
                          hintText: 'e.g. 012-345 6789',
                        ),
                        validator: StudioValidators.validatePhone,
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        hintText: 'Enter your email',
                      ),
                      validator: StudioValidators.validateEmail,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passCtrl,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _loading ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        hintText: 'Enter your password',
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v == null || v.length < 8)
                          ? 'At least 8 characters'
                          : null,
                    ),
                    if (!_isSignUp)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _showForgotPasswordDialog,
                          child: const Text('Forgot password?'),
                        ),
                      ),
                    if (_isSignUp)
                      Row(
                        children: [
                          Checkbox(
                            value: _agreed,
                            onChanged: (v) =>
                                setState(() => _agreed = v ?? false),
                          ),
                          Expanded(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text('I agree to the '),
                                InkWell(
                                  onTap: () =>
                                      context.push('/customer/legal/terms'),
                                  child: const Text(
                                    'terms',
                                    style: TextStyle(
                                      color: DesignTokens.studioYellow,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                                const Text(' & '),
                                InkWell(
                                  onTap: () =>
                                      context.push('/customer/legal/privacy'),
                                  child: const Text(
                                    'privacy policy',
                                    style: TextStyle(
                                      color: DesignTokens.studioYellow,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _loading ? null : _submit,
                      child: _loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_isSignUp ? 'Signup' : 'Login'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => setState(() => _isSignUp = !_isSignUp),
                      child: Text(
                        _isSignUp
                            ? 'Have an account? Sign In'
                            : 'Don’t have an account? Sign Up',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
