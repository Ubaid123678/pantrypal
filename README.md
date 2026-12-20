# PantryPal

PantryPal is a Flutter app for managing grocery batches, expiry dates, shopping, and household food waste. The [product requirements](docs/PRD.md) describe the 16-screen MVP and its core workflows.

## Kitchen assistant, grocery map and profile

See the [feature guide](docs/SMART_FEATURES.md) for provider setup and acceptance checks. Recipes → **Plan with PantryPal AI** requests fresh ideas from current, unexpired ingredients after a server refresh. Generation requires a verified account, internet, device verification and available free quota. There is no offline recipe catalog. On Recipes, tap the floating **AI chat** button to use the selected ingredients. Try “What do I have?”, “How many eggs do I have?” or “I used 2 eggs”. These commands run locally. Stock changes open a confirmation form. Confirmed changes in signed-in mode need internet.

For AI cooking advice, configure Firebase AI Logic with Gemini Developer API in the Spark project. Register each debug installation with App Check. Use Play Integrity for release. The Android build defaults to `gemini-3.5-flash-lite`. Select another eligible free model using `--dart-define=GEMINI_MODEL=...` or disable Gemini with `--dart-define=ENABLE_GEMINI=false`. Never include a Gemini API key in Flutter.

If Android logs show a rejected debug token with HTTP 403, open Firebase Console → App Check → Apps → io.compiledtech.pantrypal → Manage debug tokens. Register that installation’s debug token privately, then restart the app. A phone and an emulator have separate tokens. Reinstalling after uninstall or clearing app data may require a new registration. Keep debug tokens out of source control, screenshots and shared logs. Verify a live request by asking for a recipe and opening the recipe card in the PantryPal AI reply.

### Testing on another Android phone

The debug APK needs its own App Check registration on each installation. Never distribute a shared debug token. The release build selects Play Integrity automatically. To support other compatible phones, configure release signing as described below, register the signing certificate’s SHA-256 fingerprint in Firebase App Check and follow the [Play Integrity setup guide](https://firebase.google.com/docs/app-check/android/play-integrity-provider) for the intended distribution channel. For APK-only distribution outside Google Play, Firebase recommends device integrity without requiring Play recognition or licensing. Test on a separate eligible device with a verified account before distribution. A release APK with a different signing certificate cannot update the existing debug installation in place.

Build with `flutter build apk --release` after configuring signing. Leave the private demo map key out of shared APKs. Confirm the release signature with Android SDK `apksigner verify --print-certs`. On a clean installation, open Recipes → AI chat, choose a sample ingredient and request a meal. Check that the response opens a recipe detail page. Local pantry commands remain available if generation fails. The signed APK supports Android 7+ on ARMv7, ARM64 and x86-64. Compatible Google Play services and a passing device integrity verdict are required for release AI. Keep the release keystore and signing properties backed up privately. A debug installation must be removed before switching signatures, which erases device-only data.

### Inbox and conversations

Home’s bell shows current expiry alerts. Open it for past dates, items due today or within the reminder window, shopping tasks and recent use or waste activity. These are in-app updates while PantryPal is open. Use **New chat** or **Chat history** in the assistant to start, restore or delete a conversation. The last 15 chats (up to 40 messages each) stay on this device, separated by account. Restoring a conversation never repeats a stock change.

### Grocery maps and profile photos

The floating **Map** button in Shopping opens Google Maps grocery search by default. For the embedded map, place a provider-approved, restricted client key in a local JSON file under the ignored build directory with the property `GEOAPIFY_KEY`. Append `--dart-define-from-file=build/maps.json` to the build command. Client keys are recoverable from the APK. Do not use privileged or paid credentials. Without this key the app opens external search and directions.

For a private Android demo, run `flutter build apk --debug --dart-define-from-file=build/maps.json`. Recreate the local file after `flutter clean`. Keep the APK private when using an unrestricted demo key. The Geoapify Free project shares its daily credits across tiles, place searches and routes.

To check the map, open it from Home or Shopping. Pan to a town and search the area, select a store and compare walking and driving routes from a test GPS location. Deny location access on a second run to check manual search. Results indicate nearby stores and do not establish product availability.

For profile photos, publish the owner-only `avatars/{uid}` rules in `firestore.rules`. The Home profile button opens Settings. Choose a photo, review the square crop and save the thumbnail. Use the same account on the other device to verify synchronization. Keep the existing pantry rules in place.

## Run on your device

Install Flutter 3.50.3 or a compatible SDK with Dart 3.14.3. Start an Android emulator or connect an Android device, then run:

```sh
flutter pub get
flutter run
```

Choose **Open local pantry** to try the grocery workflow with data stored on the device.

If Flutter reports a Windows desktop symlink error while preparing an Android build, set `$env:FLUTTER_WINDOWS = 'false'` in the current PowerShell session and rerun `flutter pub get` before launching the app. This lets Flutter finish generating the Android plugin registrant.

## Semester demo on Spark

The master Firebase project is `pantrypal-849b6`. It uses the free Spark plan with Email/Password authentication and a Standard Firestore database in `us-central1`.

Download the configuration for Android package `io.compiledtech.pantrypal` and save it as `android/app/google-services.json`. Publish the repository's `firestore.rules` in the default database before connecting a new Firebase project. Open the Android virtual device in Android Studio, then run `flutter run`. Sign in with the same verified account on both devices. **Open local pantry** uses a separate device-only guest pantry.

### Automatic sync

In the [Firestore Data tab](https://console.firebase.google.com/project/pantrypal-849b6/firestore/databases/-default-/data/~2Fpantries), open `pantries` and select the UID shown in Firebase Authentication. Each verified user can read and update only their own document. The app listens for inventory, shopping, activity and time zone changes. PantryPal AI uses the synced ingredients. Generated conversations stay on the device. Insights use the activity history. Neither screen needs a paid service. The older `sampleSnapshots` collection is separate.

Install the update over the previous build without uninstalling or clearing storage. On first verified launch, each device imports its existing account records once. The server keeps its version for matching IDs. Distinct batches of the same food remain separate. The original local data remains on the device. First sync and edits require internet. Previously synced records can be viewed from Firestore's cache. Concurrent changes use transactions and stale item edits must be reopened.

This small-project design keeps one document per account and limits the serialized data to 900,000 bytes. Plan to partition history before reaching that limit. Spark quotas apply. To check isolation locally, start the Firebase Auth and Firestore emulators for `demo-pantrypal` and run `node scripts/firebase-smoke.mjs --spark` in another terminal.

To test on a physical Android device, build an APK with Flutter engines for both phone and emulator architectures.

```sh
flutter build apk --debug --target-platform=android-arm,android-arm64,android-x64
```

Install `build/app/outputs/flutter-apk/app-debug.apk` on the phone. Use an APK produced by this command for sharing, since `flutter run` can build the Flutter engine only for the device it launched on.

The default Android build uses direct Firestore sync. The optional Functions backend uses separate `users` data and requires `--dart-define=FIREBASE_CLOUD_PANTRY=true` after deployment. `--dart-define=FIREBASE_AUTH_ONLY=true` disables sync and uses the old device-only account store. Leave both flags unset for the Spark demo.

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

## Optional Functions deployment with billing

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
