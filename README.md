# PantryPal

PantryPal is a Flutter app for managing grocery batches, expiry dates, shopping, and household food waste. The [product requirements](docs/PRD.md) describe the 16-screen MVP and its core workflows.

## Run on your device

Install Flutter 3.50.3 or a compatible SDK with Dart 3.14.3. Start an Android emulator or connect an Android device, then run:

```sh
flutter pub get
flutter run
```

Choose **Open local pantry** to try the grocery workflow with data stored on the device and a small sample recipe catalog.

If Flutter reports a Windows desktop symlink error while preparing an Android build, set `$env:FLUTTER_WINDOWS = 'false'` in the current PowerShell session and rerun `flutter pub get` before launching the app. This lets Flutter finish generating the Android plugin registrant.

## Semester demo on Spark

The master Firebase project is `pantrypal-849b6`. It uses the free Spark plan with Email/Password authentication and a Standard Firestore database in `us-central1`.

Download the configuration for Android package `io.compiledtech.pantrypal` and save it as `android/app/google-services.json`. Open the Android virtual device in Android Studio, then run `flutter run`. Choose **Open local pantry** for a demo without an account. Choose **Create account** or **Sign in** to demonstrate Firebase Authentication. Verified accounts on this build have their own pantry data on the device.

The Spark app uses local pantry data and sample recipes. To demonstrate Firestore writes, account isolation, and callable functions without paid infrastructure, use the Firebase Emulator Suite below. The cloud deployment described later requires billing.

The Google Services Gradle plugin reads the local configuration. FlutterFire supplies the Firebase SDK dependencies. For an Android app configured this way, enable the cloud pantry with `--dart-define=FIREBASE_CLOUD_PANTRY=true` after deploying the backend. Builds that pass Firebase options through Dart defines can set `FIREBASE_AUTH_ONLY=true` to use email accounts with local pantry data.

## Run Firebase locally

Install Node 22, Java 21 or newer, and the Firebase CLI. On Windows, run these commands in PowerShell from the repository root.

```powershell
npm.cmd ci --prefix functions
npm.cmd run build --prefix functions
if (-not (Test-Path 'functions/.secret.local')) {
  Set-Content 'functions/.secret.local' 'GEMINI_API_KEY=emulator-placeholder' -Encoding ascii
}
firebase.cmd emulators:start --project demo-pantrypal --only 'auth,firestore,functions'
```

On macOS and Linux, use `npm` and `firebase` and create `functions/.secret.local` with the same placeholder line.

In another terminal:

```sh
flutter run --dart-define=FIREBASE_EMULATOR=true
```

The Android emulator connects via `10.0.2.2`. Set `FIREBASE_EMULATOR_HOST` with a Dart define for other device setups. Chrome can run the emulator build with `flutter run -d chrome --dart-define=FIREBASE_EMULATOR=true`. For email verification, open the action link printed by the Auth emulator, then select **Check verification** in PantryPal. The Firebase emulator UI runs on port 4000.

Use an actual Gemini key in `functions/.secret.local` and set the model ID in `functions/.env.local` only when you intend to call the live Gemini API. The placeholder supports the backend smoke test. Use the local pantry for a demo with sample recipes. The Firebase Emulator Suite uses test accounts and local Firestore data. FCM device delivery requires a deployed Firebase backend.

## Configure a cloud environment

1. Create separate Firebase staging and production projects. Register the Android and Apple apps using the application identifier `io.compiledtech.pantrypal`. Enable email/password Authentication and set up its verification and reset email templates.
2. Create Firestore and enable Functions, Scheduler, Secret Manager, and Firebase Cloud Messaging. Choose a Functions region close to the Firestore location and set `PANTRYPAL_REGION` in the Functions environment. Use the same region in the Flutter configuration.
3. Run `firebase functions:secrets:set GEMINI_API_KEY --project <project-id>`. Set `GEMINI_MODEL` to the enabled Gemini model ID in `functions/.env.<project-id>`. Optionally set `GEMINI_DAILY_QUOTA` (default 10 requests per account per day). Set project-level usage and billing alerts.
4. Run `npm ci --prefix functions` and deploy with `firebase deploy --project <project-id> --only firestore,functions`. Deploy Firestore indexes before relying on scheduled reminder delivery.
5. Give the app per-platform Firebase options through Dart defines or a private `--dart-define-from-file` config. Set `FIREBASE_PROJECT_ID`, `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, and `FIREBASE_REGION`. Include `FIREBASE_IOS_BUNDLE_ID` for Apple builds. Keep the Gemini API key, Apple push key, service account credentials, and signing credentials out of app configurations and Git.
6. For iOS, configure the Push Notifications and Remote notifications capabilities in Xcode and upload an APNs key to Firebase. Register Play Integrity and App Attest or DeviceCheck in Firebase App Check. Enable `FIREBASE_APP_CHECK=true` for the mobile release and enforce `ENFORCE_APP_CHECK=true` for callable Functions after validating attestation in staging. Test notification permissions, tap routing, foreground handling, and sign-out on physical devices.
7. Set up Android release signing in `android/key.properties` with `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`. Configure iOS provisioning before distributing store builds. See [Flutter’s Firebase setup](https://firebase.google.com/docs/flutter/setup) and [FCM configuration for Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/get-started).

## Verify

```sh
flutter analyze
flutter test --concurrency=1
npm run build --prefix functions
firebase emulators:exec --project demo-pantrypal --only auth,firestore,functions \
  "node scripts/firebase-smoke.mjs"
```

The emulator smoke test covers email verification, cross-account restrictions, atomic stock and activity changes, repeat-safe purchase transfer, shopping deduplication, reminder preferences, and account deletion. The PRD lists the remaining staging and device checks.
