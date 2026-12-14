import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'account_gate.dart';
import 'firebase_config.dart';
import 'shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!FirebaseConfig.enabled) {
    runApp(const PantryPalApp());
    return;
  }
  try {
    await Firebase.initializeApp(options: FirebaseConfig.options);
    final auth = FirebaseAuth.instance;
    if (FirebaseConfig.emulator) {
      await auth.useAuthEmulator(
        FirebaseConfig.emulatorHost,
        9099,
        automaticHostMapping: false,
      );
    }
    runApp(PantryPalApp(auth: auth));
  } catch (error) {
    debugPrint('PantryPal initialization failed: $error');
    runApp(const PantryPalApp(startupFailed: true));
  }
}

class PantryPalApp extends StatelessWidget {
  const PantryPalApp({super.key, this.auth, this.startupFailed = false});

  final FirebaseAuth? auth;
  final bool startupFailed;

  @override
  Widget build(BuildContext context) {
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
              signedIn: (_) => const PantryShell(),
              preview: const PantryShell(),
            ),
    );
  }
}
