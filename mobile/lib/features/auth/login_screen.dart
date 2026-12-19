import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/config.dart';
import 'package:ride_tracking_app/core/theme.dart';
import 'package:ride_tracking_app/features/auth/auth_cubit.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creatingAccount = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final auth = context.read<AuthCubit>();
    if (_creatingAccount) {
      auth.register(name: _name.text.trim(), email: _email.text.trim(), password: _password.text);
    } else {
      auth.signIn(email: _email.text.trim(), password: _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.rideColors;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: BlocBuilder<AuthCubit, AuthState>(
                builder: (context, state) => Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _RoadSign(),
                      const SizedBox(height: 28),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Text(
                          _creatingAccount ? 'Create your rider account' : 'Sign in to track your rides',
                          key: ValueKey(_creatingAccount),
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(height: 16),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: _creatingAccount
                            ? Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: TextFormField(
                                  controller: _name,
                                  decoration: const InputDecoration(labelText: 'Name'),
                                  textCapitalization: TextCapitalization.words,
                                  textInputAction: TextInputAction.next,
                                  validator: (value) => (value ?? '').trim().isEmpty ? 'Enter your name' : null,
                                ),
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(labelText: 'Email'),
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        validator: (value) => (value ?? '').contains('@') ? null : 'Enter a valid email',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        autofillHints: [_creatingAccount ? AutofillHints.newPassword : AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Password',
                          helperText: _creatingAccount ? 'At least 8 characters, not only numbers' : null,
                        ),
                        onFieldSubmitted: (_) => _submit(),
                        validator: (value) => (value ?? '').length < 8 ? 'At least 8 characters' : null,
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        alignment: Alignment.topCenter,
                        child: state.error == null
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.error_outline, size: 20, color: colors.stop),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        state.error!,
                                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.stop),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: state.busy ? null : _submit,
                        child: state.busy
                            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : Text(_creatingAccount ? 'Create account' : 'Sign in'),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: state.busy ? null : () => setState(() => _creatingAccount = !_creatingAccount),
                        child: Text(_creatingAccount ? 'I already have an account' : 'Create an account'),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'Server: ${AppConfig.apiBaseUrl}',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The app's name set like a blue road sign: white border inset from the edge.
class _RoadSign extends StatelessWidget {
  const _RoadSign();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      label: 'Ride Tracker',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(color: AppTheme.signBlue, borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 2.5),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.pedal_bike, color: Colors.white, size: 40),
                  SizedBox(width: 14),
                  Text(
                    'Ride Tracker',
                    style: TextStyle(
                      fontFamily: AppTheme.condensed,
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
