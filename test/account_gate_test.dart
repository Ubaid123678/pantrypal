import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pantrypal/account_gate.dart';
import 'package:pantrypal/theme.dart';

class _TestAuth extends Fake implements FirebaseAuth {
  final changes = StreamController<User?>();
  _TestUser? user;
  int registrations = 0;
  String? resetEmail;
  bool verifiedOnSignIn = false;
  String? verificationErrorOnSignIn;

  @override
  User? get currentUser => user;

  @override
  Stream<User?> userChanges() async* {
    yield user;
    yield* changes.stream;
  }

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    registrations++;
    final created = _TestUser(email, changes);
    user = created;
    changes.add(created);
    return _TestCredential(created);
  }

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final signedIn = _TestUser(email, changes)
      ..emailVerified = verifiedOnSignIn
      ..verificationError = verificationErrorOnSignIn;
    user = signedIn;
    changes.add(signedIn);
    return _TestCredential(signedIn);
  }

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    resetEmail = email;
  }
}

class _TestCredential extends Fake implements UserCredential {
  _TestCredential(this.user);

  @override
  final User user;
}

class _TestUser extends Fake implements User {
  _TestUser(this.email, this.changes);

  final StreamController<User?> changes;
  bool acceptVerification = false;
  int verificationEmails = 0;
  String? verificationError;

  @override
  final String email;

  @override
  final String uid = 'new-account';

  @override
  String? displayName;

  @override
  bool emailVerified = false;

  @override
  Future<void> updateDisplayName(String? name) async {
    displayName = name;
    changes.add(this);
  }

  @override
  Future<void> sendEmailVerification([ActionCodeSettings? settings]) async {
    verificationEmails++;
    if (verificationError case final code?) {
      throw FirebaseAuthException(code: code);
    }
  }

  @override
  Future<void> reload() async {
    emailVerified = acceptVerification;
    changes.add(this);
  }

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token';
}

void main() {
  Future<void> openWelcome(WidgetTester tester, _TestAuth auth) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() {
      unawaited(auth.changes.close());
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: pantryTheme(),
        home: AccountGate(
          auth: auth,
          preview: null,
          signedIn: (user) =>
              Scaffold(body: Text('Signed in as ${user.displayName}')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'registration validates confirmation and waits for verification',
    (tester) async {
      final auth = _TestAuth();
      await openWelcome(tester, auth);
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.text('Create your account'), findsOneWidget);

      final inputs = find.byType(TextFormField);
      const values = [
        '  Ada ',
        ' Lovelace  ',
        'ada@example.test',
        'password123',
        'different123',
      ];
      for (final (index, value) in values.indexed) {
        await tester.ensureVisible(inputs.at(index));
        await tester.enterText(inputs.at(index), value);
      }
      final submit = find.widgetWithText(FilledButton, 'Create account');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(auth.registrations, 0);
      expect(find.text('Passwords don’t match.'), findsOneWidget);

      await tester.enterText(inputs.at(4), 'password123');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(auth.registrations, 1);
      expect(auth.user!.displayName, 'Ada Lovelace');
      expect(auth.user!.verificationEmails, 1);
      expect(find.text('Check your inbox'), findsOneWidget);
      expect(
        find.text('Verification email sent. Check your inbox and Spam.'),
        findsOneWidget,
      );
      expect(find.text('Signed in as Ada Lovelace'), findsNothing);

      auth.user!.acceptVerification = true;
      await tester.tap(find.text('Check verification'));
      await tester.pumpAndSettle();
      expect(find.text('Signed in as Ada Lovelace'), findsOneWidget);
    },
  );

  Future<void> signIn(WidgetTester tester, _TestAuth auth) async {
    await openWelcome(tester, auth);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'ada@example.test',
    );
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'unverified sign-in requests email and can recover from a send failure',
    (tester) async {
      final auth = _TestAuth()
        ..verificationErrorOnSignIn = 'network-request-failed';
      await signIn(tester, auth);
      expect(auth.user!.verificationEmails, 1);
      expect(find.text('Check your inbox'), findsOneWidget);
      expect(
        find.textContaining('Could not send the verification email'),
        findsOneWidget,
      );

      auth.user!.verificationError = null;
      await tester.tap(find.text('Resend email'));
      await tester.pumpAndSettle();
      expect(auth.user!.verificationEmails, 2);
      expect(
        find.text('Verification email sent. Check your inbox and Spam.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('verified sign-in opens the pantry without requesting email', (
    tester,
  ) async {
    final auth = _TestAuth()..verifiedOnSignIn = true;
    await signIn(tester, auth);
    expect(auth.user!.verificationEmails, 0);
    expect(find.textContaining('Signed in as'), findsOneWidget);
  });

  testWidgets(
    'password reset keeps the entered email and confirms generically',
    (tester) async {
      final auth = _TestAuth();
      await openWelcome(tester, auth);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'ada@example.test',
      );
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      expect(find.text('Reset your password'), findsOneWidget);
      await tester.tap(find.text('Send reset link'));
      await tester.pumpAndSettle();
      expect(auth.resetEmail, 'ada@example.test');
      expect(
        find.text(
          'If this address has an account, a reset link is on its way.',
        ),
        findsOneWidget,
      );
    },
  );
}
