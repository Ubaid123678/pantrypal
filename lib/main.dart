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
import 'local_store.dart';
import 'models.dart';
import 'shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!FirebaseConfig.enabled) {
    runApp(PantryPalApp(localStore: LocalStore(SharedPreferencesAsync())));
    return;
  }
  try {
    await Firebase.initializeApp(options: FirebaseConfig.options);
    final auth = FirebaseAuth.instance;
    final firestore = FirebaseFirestore.instance;
    final functions = FirebaseFunctions.instanceFor(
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
    this.startupFailed = false,
  });

  final FirebaseAuth? auth;
  final PantryStore? localStore;
  final CloudStore Function(String uid)? cloudStore;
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
                if (store == null) return const SizedBox.shrink();
                return PantryShell(
                  store: store,
                  email: user.email,
                  signOut: auth?.signOut,
                  prepare: () async {
                    await user.getIdToken(true);
                    String zone;
                    try {
                      zone =
                          (await FlutterTimezone.getLocalTimezone()).identifier;
                    } catch (_) {
                      zone = 'UTC';
                    }
                    await store.call('ensureProfile', {'timeZone': zone});
                  },
                );
              },
              preview: local == null
                  ? const SizedBox.shrink()
                  : PantryShell(store: local),
            ),
    );
  }
}
