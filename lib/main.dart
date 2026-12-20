import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_gate.dart';
import 'cloud_store.dart';
import 'firebase_config.dart';
import 'firestore_pantry.dart';
import 'local_store.dart';
import 'kitchen_ai.dart';
import 'models.dart';
import 'notifications.dart';
import 'shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  Future<void> openLocalPantry() async {
    runApp(
      PantryPalApp(
        localStore: LocalStore(
          SharedPreferencesAsync(),
          timeZone: await deviceZone(),
        ),
      ),
    );
  }

  final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  if (!FirebaseConfig.enabled && !isAndroid) {
    await openLocalPantry();
    return;
  }
  try {
    final FirebaseApp app;
    if (FirebaseConfig.enabled) {
      app = await Firebase.initializeApp(
        name: FirebaseConfig.emulator && isAndroid
            ? 'pantrypal-emulator'
            : null,
        options: FirebaseConfig.options,
      );
    } else {
      try {
        app = await Firebase.initializeApp();
      } on PlatformException catch (error) {
        if (error.message?.contains(
              'Failed to load FirebaseOptions from resource',
            ) !=
            true) {
          rethrow;
        }
        await openLocalPantry();
        return;
      }
    }
    final auth = FirebaseAuth.instanceFor(app: app);
    if (!FirebaseConfig.emulator &&
        const bool.fromEnvironment('FIREBASE_APP_CHECK')) {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: const AndroidPlayIntegrityProvider(),
        providerApple: const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );
    }
    final firestore = FirebaseFirestore.instanceFor(app: app);
    const authOnly = bool.fromEnvironment('FIREBASE_AUTH_ONLY');
    const enableNativeCloud = bool.fromEnvironment('FIREBASE_CLOUD_PANTRY');
    if (isAndroid &&
        !authOnly &&
        !enableNativeCloud &&
        !FirebaseConfig.emulator &&
        KitchenAI.enabled &&
        !const bool.fromEnvironment('FIREBASE_APP_CHECK')) {
      try {
        await KitchenAI.activate().timeout(const Duration(seconds: 6));
      } catch (_) {
        debugPrint('AI device verification unavailable.');
      }
    }
    if (!FirebaseConfig.emulator && (authOnly || !enableNativeCloud)) {
      final timeZone = await deviceZone();
      final preferences = SharedPreferencesAsync();
      final accountStores = <String, LocalStore>{};
      runApp(
        PantryPalApp(
          auth: auth,
          localStore: LocalStore(preferences, timeZone: timeZone),
          accountStore: (uid) => accountStores.putIfAbsent(
            uid,
            () => authOnly
                ? LocalStore(
                    preferences,
                    timeZone: timeZone,
                    accountId: '${app.options.projectId}.$uid',
                  )
                : SyncedStore(
                    preferences,
                    timeZone: timeZone,
                    accountId: '${app.options.projectId}.$uid',
                    document: FirestorePantry(firestore, uid),
                  ),
          ),
        ),
      );
      return;
    }
    final functions = FirebaseFunctions.instanceFor(
      app: app,
      region: FirebaseConfig.region,
    );
    if (FirebaseConfig.emulator) {
      final host = FirebaseConfig.emulatorHost;
      await auth.useAuthEmulator(host, 9099, automaticHostMapping: false);
      firestore.useFirestoreEmulator(host, 8080, automaticHostMapping: false);
      functions.useFunctionsEmulator(host, 5001, automaticHostMapping: false);
    }
    runApp(
      PantryPalApp(
        auth: auth,
        cloudStore: (uid) =>
            CloudStore(uid: uid, firestore: firestore, functions: functions),
      ),
    );
  } catch (error) {
    debugPrint('PantryPal initialization failed: $error');
    runApp(const PantryPalApp(startupFailed: true));
  }
}

class PantryPalApp extends StatelessWidget {
  const PantryPalApp({
    super.key,
    this.auth,
    this.localStore,
    this.cloudStore,
    this.accountStore,
    this.startupFailed = false,
  });

  final FirebaseAuth? auth;
  final PantryStore? localStore;
  final CloudStore Function(String uid)? cloudStore;
  final PantryStore Function(String uid)? accountStore;
  final bool startupFailed;

  @override
  Widget build(BuildContext context) {
    final local = localStore;
    return MaterialApp(
      title: 'PantryPal',
      debugShowCheckedModeBanner: false,
      theme: pantryTheme(),
      home: startupFailed
          ? const Scaffold(
              body: Center(
                child: Text(
                  'PantryPal could not connect. Check Firebase configuration and restart.',
                ),
              ),
            )
          : AccountGate(
              auth: auth,
              signedIn: (user) {
                final store = cloudStore?.call(user.uid);
                if (store == null) {
                  final account = accountStore?.call(user.uid);
                  if (account == null) return const SizedBox.shrink();
                  return PantryShell(
                    store: account,
                    profileUid: account is SyncedStore ? user.uid : null,
                    prepare: account is SyncedStore ? account.prepare : null,
                    email: user.email,
                    displayName: user.displayName,
                    signOut: auth?.signOut,
                    local: true,
                  );
                }
                return PantryShell(
                  store: store,
                  email: user.email,
                  displayName: user.displayName,
                  signOut: auth?.signOut,
                  notifications:
                      !kIsWeb &&
                          !FirebaseConfig.emulator &&
                          [
                            TargetPlatform.android,
                            TargetPlatform.iOS,
                          ].contains(defaultTargetPlatform)
                      ? () =>
                            NotificationSession(store, SharedPreferencesAsync())
                      : null,
                  prepare: () async {
                    try {
                      await user
                          .getIdToken(true)
                          .timeout(const Duration(seconds: 5));
                    } catch (_) {
                      // The cached pantry stays available during connectivity loss.
                    }
                    await store.prepare(await deviceZone());
                  },
                  deleteAccount: (password) async {
                    final email = user.email;
                    if (email == null) {
                      throw const PantryFailure(
                        'Could not verify your account.',
                      );
                    }
                    await user.reauthenticateWithCredential(
                      EmailAuthProvider.credential(
                        email: email,
                        password: password,
                      ),
                    );
                    await user.getIdToken(true);
                    await store.call('deleteAccount', {});
                    await auth?.signOut();
                  },
                );
              },
              preview: local == null ? null : PantryShell(store: local),
            ),
    );
  }
}

Future<String> deviceZone() async {
  try {
    return (await FlutterTimezone.getLocalTimezone()).identifier;
  } catch (_) {
    return 'UTC';
  }
}
