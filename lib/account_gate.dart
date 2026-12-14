import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

enum AccountPage { welcome, signIn, register, reset }

class AccountGate extends StatefulWidget {
  const AccountGate({
    super.key,
    required this.auth,
    required this.signedIn,
    required this.preview,
  });

  final FirebaseAuth? auth;
  final Widget Function(User user) signedIn;
  final Widget preview;

  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  AccountPage _page = AccountPage.welcome;
  late final _users = widget.auth?.userChanges();
  bool _preview = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _navigate(AccountPage page) {
    setState(() {
      _page = page;
      _message = null;
      _password.clear();
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _message = switch (error.code) {
          'invalid-credential' ||
          'wrong-password' ||
          'user-not-found' => 'Check your email and password and try again.',
          'email-already-in-use' => 'This email already has an account.',
          'weak-password' => 'Choose a stronger password.',
          'too-many-requests' => 'Too many attempts. Try again later.',
          'network-request-failed' => 'Check your internet connection.',
          _ => 'The request could not be completed. Try again.',
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit(FirebaseAuth auth) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final email = _email.text.trim();
    final password = _password.text;
    await _run(() async {
      switch (_page) {
        case AccountPage.signIn:
          await auth.signInWithEmailAndPassword(
            email: email,
            password: password,
          );
        case AccountPage.register:
          final credentials = await auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
          await credentials.user?.sendEmailVerification();
        case AccountPage.reset:
          try {
            await auth.sendPasswordResetEmail(email: email);
          } on FirebaseAuthException catch (error) {
            if (error.code != 'user-not-found') rethrow;
          }
          if (mounted) {
            setState(
              () => _message =
                  'If this address has an account, a reset link is on its way.',
            );
          }
        case AccountPage.welcome:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    if (_preview) return widget.preview;
    if (auth == null) return _welcome(preview: true);

    return StreamBuilder<User?>(
      stream: _users,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final user = snapshot.data;
        if (user == null) {
          return _page == AccountPage.welcome ? _welcome() : _formPage(auth);
        }
        if (user.emailVerified) {
          return KeyedSubtree(
            key: ValueKey(user.uid),
            child: widget.signedIn(user),
          );
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Verify email')),
          body: PageBody(
            children: [
              Text(
                'Check your inbox',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              Text(
                'Open the verification link sent to ${user.email}, then check verification here.',
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await user.reload();
                        final current = auth.currentUser;
                        if (current?.emailVerified == true) {
                          await current?.getIdToken(true);
                        } else if (mounted) {
                          setState(
                            () => _message = 'The address is still waiting for verification.',
                          );
                        }
                      }),
                child: const Text('Check verification'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await user.sendEmailVerification();
                        if (mounted) {
                          setState(() => _message = 'Verification email sent.');
                        }
                      }),
                child: const Text('Resend email'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _run(auth.signOut),
                child: const Text('Sign out'),
              ),
              if (_message case final message?)
                Semantics(liveRegion: true, child: Text(message)),
            ],
          ),
        );
      },
    );
  }

  Widget _welcome({bool preview = false}) {
    return Scaffold(
      appBar: AppBar(title: const Text('PantryPal')),
      body: PageBody(
        children: [
          const WelcomeArtwork(),
          const SizedBox(height: 24),
          Text(
            'Use what you have.',
            style: Theme.of(context).textTheme.displaySmall,
          ),
          const SizedBox(height: 12),
          const Text(
            'Keep track of your groceries, find something to cook, and see what goes to waste.',
          ),
          const SizedBox(height: 24),
          if (preview)
            FilledButton(
              onPressed: () => setState(() => _preview = true),
              child: const Text('Open local pantry'),
            )
          else ...[
            FilledButton(
              onPressed: () => _navigate(AccountPage.register),
              child: const Text('Create account'),
            ),
            OutlinedButton(
              onPressed: () => _navigate(AccountPage.signIn),
              child: const Text('Sign in'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _formPage(FirebaseAuth auth) {
    final reset = _page == AccountPage.reset;
    final title = switch (_page) {
      AccountPage.signIn => 'Sign in',
      AccountPage.register => 'Create account',
      _ => 'Reset password',
    };
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () =>
              _navigate(reset ? AccountPage.signIn : AccountPage.welcome),
        ),
        title: Text(title),
      ),
      body: Form(
        key: _form,
        child: PageBody(
          children: [
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              validator: (value) => value != null && value.contains('@')
                  ? null
                  : 'Enter an email address.',
            ),
            if (!reset) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: !_showPassword,
                autofillHints: [
                  _page == AccountPage.register
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'Password',
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Hide password' : 'Show password',
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                    icon: Icon(
                      _showPassword ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
                validator: (value) => value == null || value.length < 6
                    ? 'Enter at least 6 characters.'
                    : null,
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : () => _submit(auth),
              child: Text(
                _busy ? 'Please wait…' : (reset ? 'Send reset link' : title),
              ),
            ),
            if (_page == AccountPage.signIn)
              TextButton(
                onPressed: () => _navigate(AccountPage.reset),
                child: const Text('Forgot password?'),
              ),
            if (_message case final message?)
              Semantics(liveRegion: true, child: Text(message)),
          ],
        ),
      ),
    );
  }
}

class WelcomeArtwork extends StatelessWidget {
  const WelcomeArtwork({super.key});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Image.asset(
        'assets/market-basket.webp',
        height: 210,
        width: double.infinity,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      ),
    );
  }
}
