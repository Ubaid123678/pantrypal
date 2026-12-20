import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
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
  final Widget? preview;

  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  final _form = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  AccountPage _page = AccountPage.welcome;
  late final _users = widget.auth?.userChanges();
  ({String uid, String name})? _pendingName;
  bool _preview = false;
  bool _busy = false;
  bool _showPassword = false;
  bool _showConfirmation = false;
  bool _success = false;
  String? _message;

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  AccountPage get _previous =>
      _page == AccountPage.reset ? AccountPage.signIn : AccountPage.welcome;

  void _navigate(AccountPage page) {
    setState(() {
      _page = page;
      _message = null;
      _showPassword = false;
      _showConfirmation = false;
      _password.clear();
      _confirmation.clear();
    });
  }

  void _showMessage(String message, {bool success = false}) {
    if (mounted) {
      setState(() {
        _message = message;
        _success = success;
      });
    }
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
      _showMessage(switch (error.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Check your email and password and try again.',
        'invalid-email' => 'Enter a valid email address.',
        'email-already-in-use' => 'This email already has an account.',
        'weak-password' => 'Choose a stronger password.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        'network-request-failed' =>
          'Check your internet connection and try again.',
        _ => 'The request could not be completed. Try again.',
      });
    } on PlatformException {
      _showMessage('The request could not be completed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePendingName(User user) async {
    final pending = _pendingName;
    if (pending == null || pending.uid != user.uid) return;
    await user.updateDisplayName(pending.name);
    _pendingName = null;
  }

  Future<void> _sendVerification(User user) async {
    try {
      await user.sendEmailVerification();
      _showMessage(
        'Verification email sent. Check your inbox and Spam.',
        success: true,
      );
    } on FirebaseAuthException catch (error) {
      _showMessage(switch (error.code) {
        'network-request-failed' => 'Could not send the verification email. Check your connection, then tap Resend email.',
        'too-many-requests' || 'quota-exceeded' => 'Firebase is limiting email requests. Wait a while before trying Resend email.',
        _ => 'Could not send the verification email. Tap Resend email to try again.',
      });
    } on PlatformException {
      _showMessage(
        'Could not send the verification email. Tap Resend email to try again.',
      );
    }
  }

  Future<void> _submit(FirebaseAuth auth) async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final email = _email.text.trim();
    final password = _password.text;
    final name = '${_firstName.text.trim()} ${_lastName.text.trim()}';
    FocusScope.of(context).unfocus();
    await _run(() async {
      switch (_page) {
        case AccountPage.signIn:
          final credentials = await auth.signInWithEmailAndPassword(
            email: email,
            password: password,
          );
          TextInput.finishAutofillContext();
          if (credentials.user case final user? when !user.emailVerified) {
            await _sendVerification(user);
          }
        case AccountPage.register:
          final credentials = await auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
          TextInput.finishAutofillContext();
          final user = credentials.user;
          if (user == null) return;
          _pendingName = (uid: user.uid, name: name);
          if (mounted) _navigate(AccountPage.signIn);
          await _sendVerification(user);
          try {
            await _savePendingName(user);
          } on FirebaseAuthException {
            // Checking verification retries the profile update.
          } on PlatformException {
            // Keep the email status visible if the profile update fails.
          }
        case AccountPage.reset:
          try {
            await auth.sendPasswordResetEmail(email: email);
          } on FirebaseAuthException catch (error) {
            if (error.code != 'user-not-found') rethrow;
          }
          _showMessage(
            'If this address has an account, a reset link is on its way.',
            success: true,
          );
        case AccountPage.welcome:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    if (widget.preview case final Widget preview when _preview) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _preview = false);
        },
        child: preview,
      );
    }
    if (auth == null) return _welcome(preview: true);

    return StreamBuilder<User?>(
      stream: _users,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _AccountFrame(
            children: [Center(child: CircularProgressIndicator())],
          );
        }
        final user = snapshot.data;
        if (user == null) {
          return _page == AccountPage.welcome ? _welcome() : _formPage(auth);
        }
        if (user.emailVerified && _pendingName?.uid != user.uid) {
          return KeyedSubtree(
            key: ValueKey(user.uid),
            child: widget.signedIn(user),
          );
        }
        return _verificationPage(auth, user);
      },
    );
  }

  Widget _welcome({bool preview = false}) => _AccountFrame(
    children: [
      const PantryArtwork(asset: 'assets/market-basket.webp', height: 224),
      const SizedBox(height: 26),
      const _AccountHeading(
        title: 'Welcome to PantryPal',
        description: 'Use groceries before they expire, plan what to cook, and keep your shopping list in one place.',
      ),
      const SizedBox(height: 24),
      if (!preview) ...[
        FilledButton(
          onPressed: () => _navigate(AccountPage.register),
          child: const Text('Create account'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => _navigate(AccountPage.signIn),
          child: const Text('Sign in'),
        ),
      ],
      if (preview)
        FilledButton(
          onPressed: () => setState(() => _preview = true),
          child: const Text('Open local pantry'),
        )
      else if (widget.preview != null) ...[
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => setState(() => _preview = true),
          child: const Text('Open local pantry'),
        ),
      ],
    ],
  );

  Widget _formPage(FirebaseAuth auth) {
    final register = _page == AccountPage.register;
    final reset = _page == AccountPage.reset;
    final (title, description, icon) = switch (_page) {
      AccountPage.register => (
        'Create your account',
        'Set up your profile and verify your email to get started.',
        Icons.person_add_alt_1_outlined,
      ),
      AccountPage.reset => (
        'Reset your password',
        'Enter your account email and we’ll send a reset link.',
        Icons.lock_reset_outlined,
      ),
      _ => (
        'Welcome back',
        'Sign in to open your pantry.',
        Icons.login_rounded,
      ),
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _navigate(_previous);
      },
      child: _AccountFrame(
        back: _busy ? null : () => _navigate(_previous),
        children: [
          _AccountHeading(title: title, description: description, icon: icon),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: AutofillGroup(
                onDisposeAction: AutofillContextAction.cancel,
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (register) ...[
                        _nameField(
                          _firstName,
                          'First name',
                          AutofillHints.givenName,
                        ),
                        const SizedBox(height: 12),
                        _nameField(
                          _lastName,
                          'Last name',
                          AutofillHints.familyName,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: reset
                            ? TextInputAction.done
                            : TextInputAction.next,
                        autofillHints: [
                          register || reset
                              ? AutofillHints.email
                              : AutofillHints.username,
                        ],
                        autocorrect: false,
                        onFieldSubmitted: reset ? (_) => _submit(auth) : null,
                        validator: (value) =>
                            RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(value?.trim() ?? '')
                            ? null
                            : 'Enter a valid email address.',
                      ),
                      if (!reset) ...[
                        const SizedBox(height: 12),
                        _passwordField(auth, register: register),
                      ],
                      if (register) ...[
                        const SizedBox(height: 12),
                        _passwordField(
                          auth,
                          register: true,
                          confirmation: true,
                        ),
                      ],
                      if (_page == AccountPage.signIn)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: _busy
                                ? null
                                : () => _navigate(AccountPage.reset),
                            child: const Text('Forgot password?'),
                          ),
                        ),
                      if (_message != null) ...[
                        const SizedBox(height: 12),
                        _feedback(),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : () => _submit(auth),
                        child: Text(
                          _busy
                              ? 'Please wait…'
                              : (reset
                                    ? 'Send reset link'
                                    : (register
                                          ? 'Create account'
                                          : 'Sign in')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _busy
                ? null
                : () => _navigate(
                    register || reset
                        ? AccountPage.signIn
                        : AccountPage.register,
                  ),
            child: Text(switch (_page) {
              AccountPage.register => 'Already have an account? Sign in',
              AccountPage.reset => 'Back to sign in',
              _ => 'New to PantryPal? Create an account',
            }),
          ),
        ],
      ),
    );
  }

  Widget _nameField(
    TextEditingController controller,
    String label,
    String hint,
  ) => TextFormField(
    controller: controller,
    enabled: !_busy,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: const Icon(Icons.person_outline),
    ),
    autofillHints: [hint],
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.next,
    validator: (value) {
      final name = value?.trim() ?? '';
      if (name.isEmpty) return 'Enter your ${label.toLowerCase()}.';
      if (name.characters.length > 80) return 'Use 80 characters or fewer.';
      return null;
    },
  );

  Widget _passwordField(
    FirebaseAuth auth, {
    required bool register,
    bool confirmation = false,
  }) {
    final visible = confirmation ? _showConfirmation : _showPassword;
    final label = confirmation ? 'Confirm password' : 'Password';
    final next = register && !confirmation;
    return TextFormField(
      controller: confirmation ? _confirmation : _password,
      enabled: !_busy,
      obscureText: !visible,
      enableSuggestions: false,
      autocorrect: false,
      autofillHints: [
        register ? AutofillHints.newPassword : AutofillHints.password,
      ],
      textInputAction: next ? TextInputAction.next : TextInputAction.done,
      onFieldSubmitted: next ? null : (_) => _submit(auth),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline),
        helperText: next ? 'At least 6 characters' : null,
        suffixIcon: IconButton(
          tooltip: '${visible ? 'Hide' : 'Show'} ${label.toLowerCase()}',
          onPressed: _busy
              ? null
              : () => setState(() {
                  if (confirmation) {
                    _showConfirmation = !visible;
                  } else {
                    _showPassword = !visible;
                  }
                }),
          icon: Icon(
            visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          ),
        ),
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return confirmation
              ? 'Re-enter your password.'
              : 'Enter your password.';
        }
        if (confirmation && value != _password.text) {
          return 'Passwords don’t match.';
        }
        if (next && value.length < 6) return 'Enter at least 6 characters.';
        return null;
      },
    );
  }

  Widget _verificationPage(FirebaseAuth auth, User user) {
    final verified = user.emailVerified;
    return _AccountFrame(
      children: [
        _AccountHeading(
          title: verified ? 'Finish setting up' : 'Check your inbox',
          description: verified
              ? 'Your email is verified. Save your profile to open your pantry.'
              : 'Open the verification link in your email, then return here and tap Check verification.',
          icon: Icons.mark_email_unread_outlined,
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (user.email case final email?) ...[
                  const Text('Email address'),
                  const SizedBox(height: 6),
                  SelectableText(
                    email,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 18),
                ],
                if (_message != null) ...[
                  _feedback(),
                  const SizedBox(height: 12),
                ],
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          await user.reload();
                          final current = auth.currentUser;
                          if (current == null || current.uid != user.uid) {
                            return;
                          }
                          if (current.emailVerified) {
                            await _savePendingName(current);
                            await current.getIdToken(true);
                          } else {
                            _showMessage(
                              'Your email is still waiting for verification.',
                            );
                          }
                        }),
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(
                    _busy
                        ? 'Please wait…'
                        : (verified ? 'Save profile' : 'Check verification'),
                  ),
                ),
                if (!verified) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => _sendVerification(user)),
                    child: const Text('Resend email'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                  await auth.signOut();
                  _pendingName = null;
                  if (mounted) _navigate(AccountPage.signIn);
                }),
          child: const Text('Sign out'),
        ),
      ],
    );
  }

  Widget _feedback() {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _success ? leafColor : colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            _message!,
            style: TextStyle(
              color: _success ? gardenColor : colors.onErrorContainer,
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountFrame extends StatelessWidget {
  const _AccountFrame({required this.children, this.back});

  final List<Widget> children;
  final VoidCallback? back;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      leading: back == null ? null : BackButton(onPressed: back),
      title: const PantryBrand(),
    ),
    body: PageBody(maxWidth: 500, children: children),
  );
}

class _AccountHeading extends StatelessWidget {
  const _AccountHeading({
    required this.title,
    required this.description,
    this.icon,
  });

  final String title;
  final String description;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon case final symbol?) ...[
          PantryIcon(symbol, size: 54),
          const SizedBox(height: 14),
        ],
        Semantics(
          header: true,
          child: Text(title, style: typography.displaySmall),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          style: typography.bodyLarge?.copyWith(color: mutedInkColor),
        ),
      ],
    );
  }
}
