# Civic AI Nepal — Flutter MVP

A runnable starter app for a Nepal-focused civic information and reporting project.

## Included
- Material 3 home screen and bottom navigation
- Civic issue form with categories, optional gallery photo and GPS coordinates
- On-device report history using SharedPreferences
- Gemini-powered civic Q&A (API key supplied at run time)
- Starter emergency call shortcuts (100 police, 102 ambulance, 101 fire)
- Clear placeholders for verified ward, municipality and police-station directories

## Important limitations
This is a functional MVP scaffold, not a deployed government reporting service.
- Reports are saved only on the device. They are NOT submitted to a municipality or police department.
- The directory is deliberately incomplete. Do not invent or bulk-publish ward contacts. Import verified official data with source URLs and last-verified dates.
- Emergency numbers can change or have coverage limitations. Verify them with official Nepal government sources before release.
- The Gemini key passed with `--dart-define` is extractable from a client app. For production, move AI calls to a secured backend (for example Firebase Cloud Functions) and add rate limiting.
- Do not upload personal or sensitive information without a clear privacy notice and consent.

## Run on your Mac
Your Flutter SDK path from the earlier setup is:
`/Users/laxmisah/development/flutter`

```bash
cd civic_ai
flutter pub get
flutter run -d chrome
```

To run the Android app, connect an Android device or start an Android emulator:
```bash
flutter devices
flutter run -d <device-id>
```

## Enable Gemini
Create a Gemini API key in Google AI Studio. Do not commit the key to GitHub.

```bash
flutter run -d chrome --dart-define=GEMINI_API_KEY=YOUR_API_KEY
```

The app uses the Gemini REST API model `gemini-2.5-flash`. If Google changes model availability or API access, update `geminiModel` in `lib/main.dart`.

## Android permissions
Add the following inside `android/app/src/main/AndroidManifest.xml`, above the `<application>` element:

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
```

The image picker uses Android's system photo picker. Test permission behavior on a real device.

## iOS permissions
Add these keys inside `ios/Runner/Info.plist`:

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Your location is attached only when you choose to add it to a civic report.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Choose a photo to attach to a civic report.</string>
```

Then run `cd ios && pod install` on a Mac with CocoaPods installed.

## Next production steps
1. Create a Firebase project and configure FlutterFire (`flutterfire configure`).
2. Add Firebase Authentication, Firestore, Storage and Cloud Functions.
3. Store reports in Firestore with consent, timestamps, status, category, coarse location where possible, and abuse controls.
4. Put Gemini behind Cloud Functions; never ship a privileged API key in the app.
5. Build and verify an official Nepal directory for all 7 provinces, 77 districts and 753 local levels. Store source URL, office type, contact, address, coordinates and `verifiedAt` for each record.
6. Add an admin moderation dashboard and an auditable complaint hand-off process with participating local governments.
7. Complete privacy policy, Google Play Data Safety, account/data deletion, accessibility and security review before publishing.
