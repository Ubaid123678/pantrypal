import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class FirebaseConfig {
  static const project = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const iosBundleId = String.fromEnvironment('FIREBASE_IOS_BUNDLE_ID');
  static const emulator = bool.fromEnvironment('FIREBASE_EMULATOR');
  static const region = String.fromEnvironment(
    'FIREBASE_REGION',
    defaultValue: 'us-central1',
  );

  static String get emulatorHost =>
      const String.fromEnvironment('FIREBASE_EMULATOR_HOST').isNotEmpty
      ? const String.fromEnvironment('FIREBASE_EMULATOR_HOST')
      : !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : '127.0.0.1';

  static bool get enabled =>
      emulator ||
      project.isNotEmpty ||
      appId.isNotEmpty ||
      apiKey.isNotEmpty ||
      sender.isNotEmpty;

  static FirebaseOptions get options {
    if (emulator) {
      final platform = kIsWeb
          ? 'web'
          : switch (defaultTargetPlatform) {
              TargetPlatform.android => 'android',
              TargetPlatform.iOS || TargetPlatform.macOS => 'ios',
              _ => 'web',
            };
      return FirebaseOptions(
        apiKey: 'demo-api-key',
        appId: '1:1234567890:$platform:1234567890abcdef',
        messagingSenderId: '1234567890',
        projectId: 'demo-pantrypal',
      );
    }
    if ([project, apiKey, appId, sender].any((value) => value.isEmpty)) {
      throw StateError('Firebase configuration is incomplete.');
    }
    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: sender,
      projectId: project,
      authDomain: '$project.firebaseapp.com',
      iosBundleId: iosBundleId.isEmpty ? null : iosBundleId,
    );
  }
}
