# Food Aid — Mobile App

Food Aid is a Flutter mobile app for Android and iOS. The screens are Flutter/Dart mobile screens; the app calls a separate local Dart API, which stores shared app data in SQLite. There is no web app target in this project.

## Technologies

- **Mobile UI:** Flutter and Dart.
- **State and navigation:** Provider and `go_router`.
- **App-to-server connection:** REST requests with JSON over HTTP using the Dart `http` package.
- **Backend:** Dart with Shelf and `shelf_router`.
- **Database:** SQLite through `sqlite3`. The Dart server creates `backend/data/food_aid.sqlite` from `database/schema.sql`.
- **Passwords and delivery codes:** PBKDF2-SHA256 password hashes; HMAC-SHA256 OTP hashes with `crypto`.
- **Login session:** the app keeps a random bearer token in `SharedPreferences`; SQLite stores only a hash of that token.
- **SMS/OTP demo:** a simulated inbox inside the NGO mobile account; no message is sent to a phone.
- **Email:** no SMTP/email provider or email verification is configured. Email is the login name.
- **In-app notifications:** records from the local API, refreshed by polling; no push service is connected.
- **Mobile location and maps:** `geolocator`, `geocoding`, `flutter_map`, and `latlong2`.

## Run the Android app locally on Windows

### 1. Install mobile development tools

Install the [Flutter SDK](https://docs.flutter.dev/install) and add its `bin` folder to Windows `Path`. Install [Android Studio and the Android toolchain](https://docs.flutter.dev/platform-integration/android/setup), then create a phone emulator in Android Studio's Device Manager or connect an Android phone with USB debugging enabled.

Open PowerShell again after updating `Path`, then check:

```powershell
flutter doctor
flutter devices
```

Complete any Android SDK or license steps reported by `flutter doctor`. This computer currently has Dart but did not have the `flutter` command available, so the Android interface still needs the Flutter SDK installed before it can launch.

### 2. Start the local backend

Open a PowerShell window in the backend folder:

```powershell
Set-Location 'C:\Users\mahmoud rabie\Downloads\Food-Aid-main\Food-Aid-main\backend'
dart pub get
dart run bin/seed_demo.dart
dart run bin/server.dart
```

The seed command is safe to repeat; it creates the demo users if missing. Keep this window open. The API health address is `http://127.0.0.1:8765/api/health`; SQLite is stored in `backend/data/food_aid.sqlite`.

### 3. Launch on an Android emulator

Open a second PowerShell window in the project root:

```powershell
Set-Location 'C:\Users\mahmoud rabie\Downloads\Food-Aid-main\Food-Aid-main'
flutter pub get
flutter devices
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8765/api
```

Start the emulator first. `10.0.2.2` is the Android emulator's route to the computer running the Dart backend. If Flutter lists several devices, add `-d <device-id>` to `flutter run` using the ID shown by `flutter devices`.

For a **physical Android phone**, restart the backend after setting `$env:HOST='0.0.0.0'` in its PowerShell window, then use the computer's Wi-Fi/LAN IP instead of `10.0.2.2`, for example:

```powershell
flutter run -d <device-id> --dart-define=API_BASE_URL=http://192.168.1.20:8765/api
```

Replace the example IP with the computer's actual LAN IP. The phone and computer need to be on the same network. iOS builds require macOS and Xcode; Windows can run the Android build.

## Demo accounts

The seed command creates these accounts. All three use password `demo1234`.

| Role | Email |
| --- | --- |
| Donor | `donor@foodaid.local` |
| NGO | `ngo@foodaid.local` |
| Admin | `admin@foodaid.local` |

## Main app workflows

- **Automatic matching:** open emergency requests are matched by food category, meal type, remaining quantity, and distance. If no emergency request matches, a donation goes to the nearest approved NGO within 50 km.
- **Donor delivery:** the donor takes the food to the matched NGO. Tapping **Arrived** adds a simulated SMS to the NGO inbox. The NGO tells the donor the code, and the donor enters it in the app.
- **OTP limits:** each code expires after 5 minutes and allows 5 attempts. There is a 60-second resend cooldown and a limit of 3 codes in 15 minutes.
- **Emergency requests:** an NGO can close or transfer an open or matched request. Requests default to a 2-hour expiry; the running server expires old records every 30 seconds.

## Deployment

This project is configured for local Android/iOS development. No Android APK or hosted backend deployment has been built. The local SQLite file belongs to the computer running the Dart server; it is not a shared cloud database.
